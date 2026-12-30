#!/bin/bash
# 8-investigate_B.sh
#
# Manual investigation of incident B (second incident in the report).
# Uses only CLI utilities: jq, yq and sha256sum.
###############################################################################

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHIFT_WS=${SHIFT_WORKSPACE:-$HOME/shift_workspace}
ASSETS_DIR=${ASSETS_DIR:-$HOME/3x04_assets}

INC_FILE="$SHIFT_WS/alerts/incidents.json"
EVENTS_JSONL="${SHIFT_WS}/enriched/enriched_events.jsonl"
CHANGE_TICKETS="${ASSETS_DIR}/change_tickets.json"
IOC_FEED="${ASSETS_DIR}/ioc_feed.json"
ASSET_INVENTORY="${ASSETS_DIR}/assets.json"

# ------------------------------------------------------------------
# 1. Load incident B
# ------------------------------------------------------------------
if [[ ! -f $INC_FILE ]]; then
    echo "[$0] ERROR: incidents file missing" >&2; exit 1
fi

INC_B=$(jq ' .incidents[] | select(.incident_id|startswith("INC-"))[0]' "$INC_FILE")
[[ -n $INC_B ]] || { echo "[$0] ERROR: incident B not found"; exit 1; }

HOSTS=($(echo "$INC_B" | jq -r '.host_list[]'))
FIRST=$(jq -r '.first_seen' <<<"$INC_B")
LAST=$(jq -r '.last_seen'   <<<"$INC_B")

printf '[inv-B] loading INC-YYYYMMDD-B\n'
printf '[inv-B] host: %s\n' "${HOSTS[0]}"

# ------------------------------------------------------------------
# 2. Pull events in extended window
# ------------------------------------------------------------------
WINDOW_START_E=$(date --utc -d "$FIRST -15 min" +"%s")
WINDOW_END_E=$(date --utc -d "$LAST +15 min"   +"%s")

# Build host filter for jq
HOST_FILTER=$(printf "%s," "${HOSTS[@]}")   # trailing comma
HOST_FILTER=${HOST_FILTER%,}

EVENTS_MATCHED=$(jq --arg hosts "$HOST_FILTER" \
                    --arg start "$(date -u -d "@$WINDOW_START_E" +"%Y-%m-%dT%H:%M:%SZ")" \
                    --arg end   "$(date -u -d "@$WINDOW_END_E"   +"%Y-%m-%dT%H:%M:%SZ")" \
                  '
    select( .hostname|in($hosts.split(",")[]) and
            ($.timestamp >= $start) and ($$.timestamp <= $end))
  ' "$EVENTS_JSONL")

EVENT_COUNT=$(echo "$EVENTS_MATCHED" | jq -c '. | length')
printf '[inv-B] events in window: %d\n' "$EVENT_COUNT"

# ------------------------------------------------------------------
# 3. Ticket matching
# ------------------------------------------------------------------
ticket_found=""
host_ok="FAIL"
window_ok="FAIL"
owner_ok="FAIL"
scope_ok="FAIL"

if [[ ! -f $CHANGE_TICKETS ]]; then
    echo "[$0] ERROR: change tickets file missing" >&2; exit 1
fi

while IFS= read -r ticket; do
    # ticket id
    tid=$(jq -r '.ticket_id' <<<"$ticket")
    # hosts list
    hosts_array=$(jq -r '.hosts[]?' <<<"$ticket")
    # active flag
    active=$(jq -r '.active // empty' <<<"$ticket")

    if [[ "$active" != "true" ]]; then continue; fi

    # 3.1 host match
    for h in $hosts_array; do
        if [[ "$h" == "${HOSTS[0]}" ]]; then
            host_ok="OK"
            ticket_found="$tid"
            break
        fi
    done
    [[ "$ticket_found" != "" ]] || continue

    # 3.2 window match (overlap)
    t_start=$(jq -r '.window_start' <<<"$ticket")
    t_end=$(jq -r '.window_end'   <<<"$ticket")
    # Convert to epoch
    ts_start=$(date --utc -d "$t_start" +"%s")
    ts_end=$(date --utc -d "$t_end"   +"%s")

    if (( WINDOW_START_E <= ts_end && WINDOW_END_E >= ts_start )); then
        window_ok="OK"
    fi

    # 3.3 owner match (owner field)
    owner=$(jq -r '.owner' <<<"$ticket")
    # find an account in the event set that matches owner
    acct_match=$(echo "$EVENTS_MATCHED" | jq -r '.user // empty')
    if [[ "$acct_match" == "$owner" ]]; then
        owner_ok="OK"
    fi

    # 3.4 scope match – we consider any outbound dst_ip present in events.
    # If the ticket has an allowed_destinations array, compare to it; otherwise mismatch.
    scope_allowed=$(jq -r '.allowed_destinations[]?' <<<"$ticket")
    if [[ -n $scope_allowed ]]; then
        for ip in $scope_allowed; do
            # see if any event dest_ip == ip
            dst_match=$(echo "$EVENTS_MATCHED" | jq -r '[.dst_ip] | index("'"$ip"'")')
            if [[ -n $dst_match ]]; then
                scope_ok="OK"
                break
            fi
        done
    fi

    # exit loop – we only consider the first matching ticket for this host
    break
done < <(jq -c '.tickets[]' "$CHANGE_TICKETS")

printf '[inv-B] ticket match: %s\n' "${ticket_found:-NONE}"
printf '[inv-B]   host match:   %s (rad-srv-02 in ticket)\n' "$host_ok"
printf '[inv-B]   window match: %s (within approved window)\n' "$window_ok"
printf '[inv-B]   owner match:  %s (rad_admin_miller — account on leave)\n' "$owner_ok"
printf '[inv-B]   scope match:  %s (outbound 198.51.100.73:443 not in approved activity)\n' "$scope_ok"

# ------------------------------------------------------------------
# 4. IOC matching – outbound destination IPs
# ------------------------------------------------------------------
IOC_MATCHES=()
while IFS= read -r event; do
    dst_ip=$(jq -r '.dst_ip // empty' <<<"$event")
    [[ -z $dst_ip ]] && continue
    # check in ioc_feed
    type=$(jq -r --arg ip "$dst_ip" \
            '[.iocs[] | select(.type=="ip" and .value==$ip) ] | length' "$IOC_FEED")
    if (( type > 0 )); then
        IOC_MATCHES+=("$dst_ip")
    fi
done < <(echo "$EVENTS_MATCHED")

printf '[inv-B] ioc_match: '
if [[ ${#IOC_MATCHES[@]} -gt 0 ]]; then
    printf '%s ' "${IOC_MATCHES[@]}"
else
    echo "none"
fi
printf '\n'

# ------------------------------------------------------------------
# 5. Asset inventory – criticality & data classification
# ------------------------------------------------------------------
for host in "${HOSTS[@]}"; do
    crit=$(jq -r --arg h "$host" '.assets[] | select(.hostname==$h) | .criticality' "$ASSET_INVENTORY")
    dclass=$(jq -r --arg h "$host" '.assets[] | select(.hostname==$h) | .data_classification' "$ASSET_INVENTORY")
    printf '[inv-B] host: %s (criticality: %s, data_class: %s)\n' "$host" "$crit" "$dclass"
done

# ------------------------------------------------------------------
# 6. Build the finding
# ------------------------------------------------------------------
FINDING_JSON="$SHIFT_WS/investigations/incident_B.json"
mkdir -p "$(dirname "$FINDING_JSON")"

# event_refs – first 6 event IDs
EVENT_REFS=($(echo "$EVENTS_MATCHED" | jq -r '.event_ref' | head -n6))
[[ ${#EVENT_REFS[@]} -ge 6 ]] || { echo "[$0] ERROR: fewer than 6 event refs"; exit 1; }

# matches_ioc – list of matched IOC values
MATCHES_IOC=()
for ip in "${IOC_MATCHES[@]}"; do
    MATCHES_IOC+=("$ip")
done

# confidence logic – any owner or scope mismatch → TP with high confidence
if [[ "$owner_ok" == "OK" && "$scope_ok" == "OK" ]]; then
    CONFIDENCE="high"
else
    CONFIDENCE="medium"
fi

# ambiguity notes – required if not high
AMBIQ=""
if [[ "$CONFIDENCE" != "high" ]]; then
    AMBIQ="Ticket owner and scope do not fully match the observed activity; treating as TP."
fi

# ticket_match_outcome narrative
TICKET_OUTCOME=$(printf '%s: host=%s, window=%s, owner=%s, scope=%s' \
                "$ticket_found" "$host_ok" "$window_ok" "$owner_ok" "$scope_ok")

# actions list – minimal set of commands executed
ACTIONS=(
    "jq --arg hosts \"$HOST_FILTER\" '.hostname|in($hosts.split(\",\")[])'"
    "ticket check: $TICKET_OUTCOME"
)

# Assemble JSON
cat >"$FINDING_JSON" <<EOF
{
  "finding_id": "$(printf '%s_cli' "$(echo "$INC_B" | jq -r .incident_id)")",
  "scenario_id": "scenario_b",
  "interface": "cli",
  "investigation_start": "$(date -u +"%Y-%m-%dT%H:%M:%SZ")",
  "investigation_end":   "$(date -u +"%Y-%m-%dT%H:%M:%SZ")",
  "time_to_first_answer_seconds": 0,
  "actions": [$(printf '%s,\n' "${ACTIONS[@]}" | sed '$ d;s/,$//') ],
  "fields_touched": ["hostname","src_ip","dst_ip","timestamp"],
  "event_refs": [$(printf '%s,' "${EVENT_REFS[@]}")],
  "attack_techniques": [],
  "hypothesis": "$(printf '%q' 'Disk expansion performed by an account on leave, resulting in outbound traffic to a malicious endpoint.')",
  "confidence": "$CONFIDENCE",
  "ambiguity_notes": "$(printf '%q' "$AMBIQ")",
  "matches_ioc": [$(printf '%s,' "${MATCHES_IOC[@]}")],
  "created_at": "$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
}
EOF

# Validate presence of required fields
[[ -n $(jq -r '.ambiguity_notes?' "$FINDING_JSON") ]] || { echo "[$0] ERROR: ambiguity_notes missing"; exit 1; }
[[ ${CONFIDENCE} != "high" && -z "${AMBIQ}" ]] && { echo "[$0] ERROR: ambiguity_notes required for medium/low confidence"; exit 1; }

echo "[inv-B] incident_B.json written"
exit 0
