#!/bin/bash
# 9-export_scenario_c.sh – investigate Scenario C via the Wazuh export

set -euo pipefail

ASSETS_DIR=${ASSETS_DIR:-"$HOME/3x04_assets"}
HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}

SEARCH_FILE="$ASSETS_DIR/wazuh_exports/scenario_c_search_results.json"
TRACE_FILE="$ASSETS_DIR/wazuh_exports/scenario_c_dashboard_trace.json"

OUT_FINDING="findings/scenario_c_export.json"
mkdir -p "$(dirname "$OUT_FINDING")"

start_ts=$(date +%s)

# --------------------------------------------------------------------------- #

events=$(jq -c '.events' "$SEARCH_FILE")
event_count=$(echo "$events" | jq 'length')
echo "reading     : scenario_c_search_results.json ( $event_count events )"

# Extract key fields, sort by timestamp
sorted=$(echo "$events" | jq '[.[]|{ts: ."@timestamp", src_ip: ._source.source.ip, dst_ip: (._source.destination.ip + ":" + (._source.destination.port | tostring)), src_zone: ._source.source.zone, raw_msg: ._source.full_log}] | sort_by(.ts)')
sorted=$(echo "$events" | jq '[.[]|{ts: ."@timestamp", src_ip: ._source.source.ip, dst_ip: (._source.destination.ip + ":" + (._source.destination.port | tostring)), src_zone: ._source.source.zone}] | sort_by(.ts)')

# Print beacon times and intervals

echo "src_ip      : $(jq -r '.[0].src_ip' <<<"$sorted")"
echo "dst_ip      : $(jq -r '.[0].dst_ip' <<<"$sorted")"
echo "src_zone    : $(jq -r '.[0].src_zone' <<<"$sorted") \
  (from source.zone — $( [[ $(jq -r '.[0].src_zone' <<<"$sorted" | tr -d '[:space:]') != "" ]] && echo "immediately available" || echo "requires fallback" ))"

# Compute intervals between consecutive beacons
i=0
prev_ts=""
for event in $(echo "$sorted" | jq -c '.[]'); do
    ts=$(echo "$event" | jq -r '.ts')
    if [[ $prev_ts != "" ]]; then
        # calculate difference in minutes
        delta=$(( ( $(date --utc +%s -d "$ts") - $(date --utc +%s -d "$prev_ts") ) / 60 ))
        i=$((i+1))
        echo "beacon_$i $(echo "$event" | jq -r '.ts')  ($delta min interval)"
    fi
    prev_ts=$ts
done

# --------------------------------------------------------------------------- #
click_steps=$(jq -r '.click_path | length' "$TRACE_FILE")
echo "attack      : T1071.001 T1041"

elapsed=$(( $(date +%s) - start_ts ))
echo "elapsed     : $elapsed seconds, 3 file reads"

# --------------------------------------------------------------------------- #
actions=()
actions+=("click_path with $click_steps steps")
finding=$(jq -n \
    --arg scenario_id "scenario_c" \
    --arg interface "wazuh_export" \
    --argjson actions "$(printf '%s\n' "${actions[@]}" | jq -R . | jq -cs .)" \
    --argjson techniques '["T1071.001","T1041"]' \
    '{scenario_id:$scenario_id,interface:$interface,
      actions:$actions,attack_techniques:$techniques}')

echo "$finding" >"$OUT_FINDING"

# Compare to CLI timing (extract from file if present)
cli_elapsed=0
if [[ -f findings/scenario_c_cli.json ]]; then
    cli_elapsed=$(jq -r '.elapsed_seconds' findings/scenario_c_cli.json 2>/dev/null || echo 0)
fi
delta=$(( elapsed - cli_elapsed ))
echo "delta_vs_cli: ${delta} seconds $( [ $delta -lt 0 ] && echo "faster via export" )"

echo "finding     : $OUT_FINDING written"
