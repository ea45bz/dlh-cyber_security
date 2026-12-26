#!/bin/bash
# 8-export_scenario_b.sh – verify data classification presence in the Wazuh export

set -euo pipefail

ASSETS_DIR=${ASSETS_DIR:-"$HOME/3x04_assets"}
HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}

SEARCH_FILE="$ASSETS_DIR/wazuh_exports/scenario_b_search_results.json"
TRACE_FILE="$ASSETS_DIR/wazuh_exports/scenario_b_dashboard_trace.json"
INV_INVENTORY="$HANDOFF_DIR/context/asset_inventory.json"

OUT_FINDINGS="findings/scenario_b_export.json"
mkdir -p "$(dirname "$OUT_FINDINGS")"

start_ts=$(date +%s)

# --------------------------------------------------------------------------- #

events=$(jq -c '.events' "$SEARCH_FILE")
event_count=$(echo "$events" | jq 'length')
echo "reading     : scenario_b_search_results.json ( $event_count events )"

# Extract key fields from the first event
first=$(echo "$events" | jq '.[0]')
host=$(echo "$first" | jq -r '._source.agent.name // empty')
user=$(echo "$first" | jq -r '._source.user.name // "" ')
winlog_id=$(echo "$first" | jq -r '._source.winlog.event_id // empty')
labels=$(echo "$first" | jq -c '._source.agent.labels // {}')

# Determine data classification
data_class="none"
fallback_needed=false
if echo "$labels" | jq 'has("data_classification")' | grep true; then
    data_class=$(echo "$labels" | jq -r '.data_classification')
else
    fallback_needed=true
    # check inventory for the host
    data_class=$(jq -r --arg h "$host" '.assets |.[]  | select(.hostname==$h) | .data_classification' "$INV_INVENTORY")
fi

echo "host        : $host"
echo "user        : $user"
echo "data_class  : $data_class $( [ "$fallback_needed" = true ] && echo "(resolved via inventory)" )"

# Check time window for off‑hours (just using the timestamp of first event)
ts=$(echo "$first" | jq -r '."@timestamp"')
hour=${ts:11:2}
if ((10#$hour < 6 || 10#$hour >= 18)); then
    echo "off_hours   : $hour:00Z outside 06:00-18:00 window"
fi

# --------------------------------------------------------------------------- #
click_steps=$(jq -r '.click_path | length' "$TRACE_FILE")
echo "click_path  : $click_steps steps"

elapsed=$(( $(date +%s) - start_ts ))
echo "elapsed     : $elapsed seconds"

# --------------------------------------------------------------------------- #
actions=()
if [ "$fallback_needed" = true ]; then
    actions+=("data_classification required inventory lookup for host $host")
fi

finding_obj=$(jq -n \
    --arg scenario_id "scenario_b" \
    --arg interface "wazuh_export" \
    --arg host "$host" \
    --arg user "$user" \
    --arg data_class "$data_class" \
    --argjson actions "$(printf '%s\n' "${actions[@]}" | jq -R . | jq -cs .)" \
    '{scenario_id:$scenario_id,interface:$interface,
      host:$host,user:$user,data_classification:$data_class,actions:$actions}')

echo "$finding_obj" >"$OUT_FINDINGS"

echo "finding     : $OUT_FINDINGS written"
