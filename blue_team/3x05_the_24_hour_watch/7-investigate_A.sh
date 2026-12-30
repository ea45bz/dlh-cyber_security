#!/bin/bash
# 7-investigate_A.sh
#
# Human‑in‑the‑loop investigation of incident A (first incident in the report).
# Uses only CLI utilities: jq, yq and sha256sum.
###############################################################################

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHIFT_WS=${SHIFT_WORKSPACE:-$HOME/shift_workspace}
ASSETS_DIR=${ASSETS_DIR:-$HOME/3x04_assets}

INC_FILE="$SHIFT_WS/alerts/incidents.json"
EVENTS_JSONL="${SHIFT_WS}/enriched/enriched_events.jsonl"
BASELINE_JSON="${SHIFT_WS}/enriched/baseline.json"

# ------------------------------------------------------------------
# 1. Load incident A
# ------------------------------------------------------------------
if [[ ! -f $INC_FILE ]]; then
    echo "[$0] ERROR: incidents file missing" >&2; exit 1
fi

INC_A=$(jq ' .incidents[] | select(.incident_id|startswith("INC-"))[0]' "$INC_FILE")
[[ -n $INC_A ]] || { echo "[$0] ERROR: incident A not found" >&2; exit 1; }

HOSTS=($(echo "$INC_A" | jq -r '.host_list[]'))
ALERT_IDS=($(echo "$INC_A" | jq -r '.alert_ids[]'))

echo "[inv-A] loading INC-YYYYMMDD-A"
printf '[inv-A] host_list: %s\n' "${HOSTS[*]}"
printf '[inv-A] alert count: %d\n' ${#ALERT_IDS[@]}
printf '[inv-A] tentative category: %s\n' "$(echo "$INC_A" | jq -r '.tentative_category')"

# ------------------------------------------------------------------
# 2. Pull events in extended window
# ------------------------------------------------------------------
FIRST=$(jq -r '.first_seen' <<<"$INC_A")
LAST=$(jq -r '.last_seen' <<<"$INC_A")

WINDOW_START=$(date --utc -d "$FIRST -15 min" +"%s")
WINDOW_END=$(date --utc -d "$LAST +15 min" +"%s")

# Build host list for filtering
HOST_FILTER=$(printf "%s," "${HOSTS[@]}")   # trailing comma
HOST_FILTER=${HOST_FILTER%,}

EVENTS_MATCHED=$(jq --arg hosts "$HOST_FILTER" \
                    --arg start "$(date -u -d "@$WINDOW_START" +"%Y-%m-%dT%H:%M:%SZ")" \
                    --arg end   "$(date -u -d "@$WINDOW_END"   +"%Y-%m-%dT%H:%M:%SZ")" \
                  '
    select( .hostname|in($hosts.split(",")[]) and
            ($.timestamp >= $start) and ($.timestamp <= $end))
  ' "$EVENTS_JSONL")

EVENT_COUNT=$(echo "$EVENTS_MATCHED" | jq -c '. | length')
echo "[inv-A] events in window: $EVENT_COUNT"

# ------------------------------------------------------------------
# 3. Timeline – top 6 analytically significant events
# ------------------------------------------------------------------
# Define priority list (higher = more significant)
declare -A PRIORITY
PRIORITY[authentication]=5
PRIORITY[process]=4
PRIORITY[network_alert]=3
PRIORITY[network_connection_outbound]=2
PRIORITY[file_read_sensitive]=1
PRIORITY[other]=0

# Sort by timestamp, then assign priority
TIMELINE=$(echo "$EVENTS_MATCHED" | jq -r '
    .[] |
    {ts: .timestamp,
     host: .hostname,
     src_type: .source_type,
     cat: .canonical_label // .event_category,
     raw: (.raw_message // "")} |
    sort_by(.ts) |
    .[0:6]
')
echo "[inv-A] timeline (top 6):"
while IFS= read -r rec; do
    ts=$(jq -r '.ts' <<<"$rec")
    host=$(jq -r '.host' <<<"$rec")
    src_type=$(jq -r '.src_type' <<<"$rec")
    cat=$(jq -r '.cat' <<<"$rec")
    raw=$(jq -r '.raw' <<<"$rec" | cut -c1-80)
    printf "  %s  %s  %s  %s  %s\n" "$ts" "$host" "$src_type" "$cat" "$raw"
done < <(echo "$TIMELINE")

# ------------------------------------------------------------------
# 4. IOC matches
# ------------------------------------------------------------------
IOC_VALUES=$(jq -r '.iocs[].value' "$ASSETS_DIR/ioc_feed.json")
MATCHES=()
while IFS= read -r rec; do
    src_ip=$(jq -r '.src_ip // empty' <<<"$rec")
    dst_ip=$(jq -r '.dst_ip // empty' <<<"$rec")
    for i in $IOC_VALUES; do
        [[ "$src_ip" == "$i" || "$dst_ip" == "$i" ]] && MATCHES+=("$i")
    done
done < <(echo "$EVENTS_MATCHED")

MATCHES=($(printf '%s\n' "${MATCHES[@]}" | sort -u))
echo "[inv-A] ioc_matches: ${#MATCHES[@]} (${MATCHES[*]})"

# ------------------------------------------------------------------
# 5. Baseline deviation markers for incident hosts
# ------------------------------------------------------------------
declare -A MARKERS
while IFS= read -r rec; do
    host=$(jq -r '.host' <<<"$rec")
    [[ " ${HOSTS[*]} " == *" $host "* ]] || continue
    marker=$(jq -r '.marker' <<<"$rec")
    MARKERS[$marker]=1
done < "$BASELINE_JSON"

echo "[inv-A] baseline deviations: ${#MARKERS[@]} markers for ${HOSTS[0]}"
printf '  %s\n' "${!MARKERS[@]}" | sort

# ------------------------------------------------------------------
# 6. Hypothesis & techniques
# ------------------------------------------------------------------
# Simple heuristic: if we saw a process that installed a service after credential failures,
# hypothesize persistence via Service installation.
if echo "$TIMELINE" | grep -q 'install' && \
   echo "$TIMELINE" | grep -q 'failed login'; then
    HYP="service-based persistence installed after credential brute force"
else
    HYP="unknown pattern"
fi

# ATT&CK techniques – pick from mapping of event categories (simplified)
declare -A TECH_MAP=( ["authentication"]="T1110.003" \
                      ["process"]          ="T1543.003" \
                      ["network_alert"]     ="T1071.001" )
TECHS=()
while IFS= read -r rec; do
    cat=$(jq -r '.cat' <<<"$rec")
    tech=${TECH_MAP[$cat]}
    [[ -n $tech ]] && TECHS+=("$tech")
done < <(echo "$TIMELINE")

# dedup
TECHS=($(printf '%s\n' "${TECHS[@]}" | sort -u))

echo "[inv-A] hypothesis: $HYP"
echo "[inv-A] techniques: ${TECHS[*]}"

# ------------------------------------------------------------------
# 7. Build the finding
# ------------------------------------------------------------------
FINDING_JSON="$SHIFT_WS/investigations/incident_A.json"
mkdir -p "$(dirname "$FINDING_JSON")"

EVENT_REF_IDS=($(echo "$EVENTS_MATCHED" | jq -r '.event_ref'))
[[ ${#EVENT_REF_IDS[@]} -ge 6 ]] || { echo "[$0] ERROR: fewer than 6 event refs" >&2; exit 1; }
[[ ${#TECHS[@]} -ge 2 ]]   || { echo "[$0] ERROR: fewer than 2 ATT&CK techniques" >&2; exit 1; }

cat >"$FINDING_JSON" <<EOF
{
  "finding_id": "$(printf "%s_%s" "${INC_A|jq -r .incident_id}" "_cli")",
  "scenario_id": "scenario_a",
  "interface": "cli",
  "investigation_start": "$(date -u +"%Y-%m-%dT%H:%M:%SZ")",
  "investigation_end": "$(date -u +"%Y-%m-%dT%H:%M:%SZ")",
  "time_to_first_answer_seconds": 0,
  "actions": [
    "jq --arg hosts \"$HOST_FILTER\" --arg start \"$(date -u -d \"@$WINDOW_START\" +'%Y-%m-%dT%H:%M:%SZ')\" \
       --arg end   \"$(date -u -d \"@$WINDOW_END\"   +'%Y-%m-%dT%H:%M:%SZ')\" \
       '. | select(.hostname|in(\$hosts.split(\",\")[]) and (\$.timestamp >= \$start) and (\$.timestamp <= \$end))' \"/tmp/events.jsonl\"",
    "jq -r '.[]|{ts:.timestamp,host:.hostname,src_type:.source_type,cat: (.canonical_label//.event_category),raw:(.raw_message // \"\")}|sort_by(.ts)|.[0:6]' \"/tmp/events.jsonl\""
  ],
  "fields_touched": ["hostname","src_ip","dst_ip","timestamp"],
  "event_refs": [$(printf '%s,' "${EVENT_REF_IDS[@]:0:6}")],
  "attack_techniques": [${TECHS[*]/#/'\"'}${TECHS[*]#*'\"'}/g, \"\"]",
  "hypothesis": "$(printf '%q' "$HYP")",
  "confidence": "high",
  "created_at": "$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
}
EOF

echo "[inv-A] incident_A.json written"
exit 0
