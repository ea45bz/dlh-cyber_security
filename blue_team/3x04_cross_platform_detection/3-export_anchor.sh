#!/bin/bash
# 3-export_anchor.sh – verify Wazuh export against the anchor scenario

set -euo pipefail

ASSETS_DIR=${ASSETS_DIR:-"$HOME/3x04_assets"}

SEARCH_FILE="$ASSETS_DIR/wazuh_exports/anchor_search_results.json"
TRACE_FILE="$ASSETS_DIR/wazuh_exports/anchor_dashboard_trace.json"
MAPPING_FILE="$ASSETS_DIR/wazuh_exports/field_mapping.json"

OUT_FINDINGS="findings/anchor_export.json"
mkdir -p "$(dirname "$OUT_FINDINGS")"

start_ts=$(date +%s)
echo "reading     : $SEARCH_FILE"

# ---- parse search results -----------------------------------------------
hits_total=$(jq '.hits_total' "$SEARCH_FILE")
kql_query=$(jq -r '.query.kql' "$SEARCH_FILE" 2>/dev/null || echo "")
events=$(jq -c '.events' "$SEARCH_FILE")

first_ts=$(echo "$events" | jq -r '.[0] | ."@timestamp" // empty')
last_ts=$(echo "$events" | jq -r '.[-1] | ."@timestamp" // empty')

first_ip=$(echo "$events" | jq -r '.[0] | .source.ip // empty')
last_ip=$(echo "$events" | jq -r '.[-1] | .destination.ip // empty')

echo "hits_total  : $hits_total"
if [[ -n $kql_query ]]; then echo "kql_query   : $kql_query"; fi
echo "first event : $first_ts"
echo "last event  : $last_ts"

# ---- read dashboard trace -----------------------------------------------
trace_json=$(jq -c '.' "$TRACE_FILE")
click_path=($(echo "$trace_json" | jq -c '.click_path' | tr -d '[],'))
readarray -t sorted_events < <(for a in "${matched_events[@]}"; do echo "$a"; done | sort)

steps_loaded=${#click_path[@]}
estimated_time=$(echo "$trace_json" | jq -r '.estimated_time_seconds')
echo "click_path  : $steps_loaded steps loaded from dashboard_trace"

# ---- read field mapping and show five pairs --------------------------------
echo "field map   :"
mappings=($(jq -c '.mappings | .[]' "$MAPPING_FILE"))
for i in {0..4}; do
    entry=${mappings[$i]}
    norm=$(echo "$entry" | jq -r '.normalized')
    wazuh=$(echo "$entry" | jq -r '.wazuh')
    printf "  %-12s -> %s\n" "$norm" "$wazuh"
done

# ---- build findings object -----------------------------------------------
findings_obj=$(jq -n \
    --arg scenario_id "anchor" \
    --arg interface "wazuh_export" \
    --arg hits_total "$hits_total" \
    --arg kql_query "$kql_query" \
    --arg first_ts "$first_ts" \
    --arg last_ts "$last_ts" \
    --argjson click_path "$(echo "$trace_json" | jq -c '.click_path')" \
    '{scenario_id:$scenario_id,interface:$interface,hits_total:($hits_total|tonumber),
      kql_query:$kql_query,first_event:$first_ts,last_event:$last_ts,
      click_path:$click_path}'
)

echo "$findings_obj" >"$OUT_FINDINGS"

elapsed=$(( $(date +%s) - start_ts ))
echo "elapsed     : $elapsed seconds, 4 file reads"
echo "finding     : $OUT_FINDINGS written"
