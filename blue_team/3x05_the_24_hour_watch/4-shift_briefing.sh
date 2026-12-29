#!/bin/bash
# 4-shift_briefing.sh
#
# Builds a machine‑readable “shift briefing” that later triage scripts can join on.
# All data is extracted from the static assets and the baseline run report.
###############################################################################

set -euo pipefail

########################################
# 1. Required file list
########################################
ASSETS_DIR="$HOME/3x05_assets/capstone_pack/meta"
SHIFT_WORKSPACE="$HOME/bt/3x05/shift_pack"

declare -a FILES=(
    "$ASSETS_DIR/hc_red7_advisory.md"
    "$ASSETS_DIR/ioc_feed.json"
    "$ASSETS_DIR/change_tickets.json"
    "$ASSETS_DIR/prior_shift_notes.md"
    "$SHIFT_WORKSPACE/runtime/baseline_run.json"
)

for f in "${FILES[@]}"; do
    [[ -f $f ]] || { echo "[brief] ERROR: missing required file $f" >&2; exit 1; }
done

echo "[brief] checking input files... OK"

########################################
# 2. IOC feed – counts & flat list
########################################
IOC_JSON="$ASSETS_DIR/ioc_feed.json"
IOC_TOTAL=$(jq '.iocs | length' "$IOC_JSON")

declare -A IOC_BY_TYPE=( ["ip"]=0 ["domain"]=0 ["hash"]=0 ["account"]=0 ["service_name"]=0 ["port"]=0 )
# flat list of values (for quick lookup)
IOC_VALUES=()

while IFS=$'\t' read -r type value; do
    [[ ${IOC_BY_TYPE[$type]+_} ]] || continue
    IOC_BY_TYPE[$type]=$((${IOC_BY_TYPE[$type]}+1))
    IOC_VALUES+=("$value")
done < <(jq -r '.iocs[] | "\(.type)\t\(.value)"' "$IOC_JSON")


IOC_COUNT=$(jq -r '[.iocs[] |{type: .type, count: 1}] | group_by(.type) | map({id:.[0].type, cnt: map(.count)|add}) ' "$IOC_JSON")
echo $IOC_COUNT | jq -r '.[] |"\(.id)=\(.cnt)"'
# print summary
echo "[brief] IOCs: "
printf "  ip=%d domain=%d hash=%d account=%d service_name=%d port=%d total=%d\n" \
    ${IOC_BY_TYPE[ip]} ${IOC_BY_TYPE[domain]} ${IOC_BY_TYPE[hash]} ${IOC_BY_TYPE[account]} ${IOC_BY_TYPE[service_name]} ${IOC_BY_TYPE[port]} $IOC_TOTAL

########################################
# 3. Advisory – cluster ID, tactics, note count
########################################
ADVISORY="$ASSETS_DIR/hc_red7_advisory.md"

CLUSTER_ID=$(grep -Eo 'HC-RED7' "$ADVISORY" | head -n1)
if [[ -z $CLUSTER_ID ]]; then CLUSTER_ID="UNKNOWN"; fi

TACTICS=($(grep '| T1' "$ADVISORY"  | awk -F\| '{print $3}' |awk '{print $1}'))
echo "[brief] cluster $CLUSTER_ID loaded"
printf '[brief] tactics: %s\n' "$(IFS=' '; echo "${TACTICS[*]}")"

# note count – lines starting with "- "
NOTE_COUNT=$(grep '^-' "$ADVISORY" | wc -l)
echo "[brief] note count: $NOTE_COUNT"

########################################
# 4. Cross‑check cluster ID against baseline run
########################################
BASELINE_JSON="$SHIFT_WORKSPACE/runtime/baseline_run.json"
RUN_CLUSTER_ID=$(jq -r '.advisory_cluster_id // empty' "$BASELINE_JSON")

if [[ -n $RUN_CLUSTER_ID && "$CLUSTER_ID" != "$RUN_CLUSTER_ID" ]]; then
    echo "[brief] ERROR: cluster ID mismatch ($CLUSTER_ID vs $RUN_CLUSTER_ID)" >&2
    exit 1
fi
echo "[brief] cluster ID cross-check: OK"

########################################
# 5. Change tickets – approved windows
########################################
TICKETS_JSON="$ASSETS_DIR/change_tickets.json"
ACTIVE_TICKETS=$(jq -r '
    [.tickets[]  |
    {
        ticket_id: .ticket_id,
        window_start: (.window | split("/")[0]),
        window_end: (.window | split("/")[1]),
        hosts: (.hosts | join(", ")),
        owner: .owner,
        approved_activity: .approved_activity
    }]' "$TICKETS_JSON")

# Count active tickets (the number of lines in ACTIVE_TICKETS)
ACTIVE_COUNT=$(echo "$ACTIVE_TICKETS" | jq 'length')
echo "[brief] active change tickets in window: $ACTIVE_COUNT"

########################################
# 6. Prior shift open items
########################################
NOTES_MD="$ASSETS_DIR/prior_shift_notes.md"
IN_OPEN=0
OPEN_ITEMS=()
while read -r line; do
    if [[ $line == "## Open Items"* ]]; then IN_OPEN=1; continue; fi
    if (( IN_OPEN )); then
        if [[ $line =~ ^- ]]; then
            OPEN_ITEMS+=("${line#- }")
        elif [[ $line =~ ^## ]]; then
            break
        fi
    fi
done < "$NOTES_MD"

OPEN_COUNT=${#OPEN_ITEMS[@]}
echo "[brief] prior shift open items: $OPEN_COUNT"

########################################
# 7. Baseline hot hosts & dev count
########################################
HOT_HOSTS=$(jq -r '.hot_hosts[]' "$BASELINE_JSON")
HOSTS_WITH_DEVIATIONS=$(jq -r '.hosts_with_deviations |length' "$BASELINE_JSON")
echo "[brief] baseline hot hosts: $(echo "$HOT_HOSTS" | wc -w)"

########################################
# 8. Build shift_briefing.json
########################################
BRIEF_OUT="$SHIFT_WORKSPACE/alerts/shift_briefing.json"
mkdir -p "$(dirname "$BRIEF_OUT")"

jq -n \
   --arg cluster_id "$CLUSTER_ID" \
   --argjson tactics $(printf '%s' "${TACTICS[@]}" | jq -R . | jq -cs .) \
   --arg ioc_count "$IOC_TOTAL" \
   --argjson ioc_by_type "$IOC_COUNT" \
   --arg ioc_values "$(printf '%s,' "${IOC_VALUES[@]}")" \
   --arg active_count "$ACTIVE_COUNT" \
   --argjson active_tickets "$ACTIVE_TICKETS" \
   --argjson open_items "$(printf '%s' "${OPEN_ITEMS[@]}" | jq -R . | jq -cs .)" \
   --argjson hot_hosts "$(echo "$HOT_HOSTS" | jq -R . | jq -cs .)" \
   --arg hosts_with_devs "${HOSTS_WITH_DEVIATIONS:-"0"}" \
'{
  cluster_id: $cluster_id,
  cluster_tactics: $tactics,
  ioc_count: ($ioc_count|tonumber),
  ioc_by_type: $ioc_by_type,
  ioc_values: $ioc_values,
  active_change_tickets: $active_tickets,
  prior_shift_open_items: $open_items,
  baseline_hot_hosts: $hot_hosts,
  hosts_with_deviations: ($hosts_with_devs|tonumber)
}' > "$BRIEF_OUT"

echo "[brief] shift_briefing.json written"
exit 0
