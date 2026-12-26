#!/bin/bash
# 7-export_scenario_a.sh – investigate Scenario A using the Wazuh export

set -euo pipefail

ASSETS_DIR=${ASSETS_DIR:-"$HOME/3x04_assets"}
HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}

SEARCH_FILE="$ASSETS_DIR/wazuh_exports/scenario_a_search_results.json"
TRACE_FILE="$ASSETS_DIR/wazuh_exports/scenario_a_dashboard_trace.json"
SUMMARY_MD="$ASSETS_DIR/dashboard_exports/scenario_a_dashboard_summary.md"

OUT_FINDING="findings/scenario_a_export.json"
mkdir -p "$(dirname "$OUT_FINDING")"

start_ts=$(date +%s)

# --------------------------------------------------------------------------- #

hits_total=$(jq '.hits_total' "$SEARCH_FILE")
kql_query=$(jq -r '.query.kql' "$SEARCH_FILE")

events=$(jq -c '.events' "$SEARCH_FILE")
event_count=$(echo "$events" | jq 'length')
echo "reading     : scenario_a_search_results.json ( $event_count events )"

# Filter EIDs 10,11,3
filtered=$(echo "$events" | jq -c '.[] | select(._source.winlog.event_id==10 or ._source.winlog.event_id==11 or ._source.winlog.event_id==3) |.')


echo "kql         : $kql_query"
printf "%s\n" "$(echo "$filtered" | while read -r e; do
    id=$(echo "$e" | jq -r '._source.winlog.event_id')
    ts=$(echo "$e" | jq -r '."@timestamp"')
    case $id in
        10) key="process.name"; val="$(echo "$e" | jq -r '._source.full_log // ._source.process.name')"
            echo "EID 10      : _source.$key present at $ts"
            ;;
        11) key="full_log"; val="$(echo "$e" | jq -r '._source.full_log')"
            echo "EID 11      : _source.$key at $ts (file created)"
            ;;
        3 ) key="destination.ip"; val="$(echo "$e" | jq -r '._source.destination.ip')"
            echo "EID 3       : _source.$key $val at $ts"
            ;;
    esac
done)"

# --------------------------------------------------------------------------- #
click_steps=$(jq -r '.click_path | length' "$TRACE_FILE")
field_map=$(jq -r '.field_name_translation | to_entries[] | .key + " -> " + .value' "$TRACE_FILE" | paste -sd', ' -)
echo "click_path  : $click_steps steps"
echo "field_map   : $(printf "%s\n" "$field_map")"

# --------------------------------------------------------------------------- #
# Pull ATT&CK mapping section from the markdown
attacks=$(grep "https://attack.mitre.org/techniques" "$SUMMARY_MD" | sed -n 's/.*\[\([^]]*\)\].*/\1/p')
echo "attack      : $attacks"

elapsed=$(( $(date +%s) - start_ts ))
echo "elapsed     : $elapsed seconds, 4 file reads"

# --------------------------------------------------------------------------- #
actions=()
actions+=("click_path with $click_steps steps")
finding=$(jq -n \
    --arg scenario_id "scenario_a" \
    --arg interface "wazuh_export" \
    --argjson actions "$(printf '%s\n' "${actions[@]}" | jq -R . | jq -cs .)" \
    --argjson techniques "$(echo "$attacks" | jq -R . | jq -cs .)" \
    '{scenario_id:$scenario_id,interface:$interface,actions:$actions,
      attack_techniques:$techniques}')

echo "$finding" >"$OUT_FINDING"

# Compare to CLI timing (extract from file if present)
cli_elapsed=0
if [[ -f findings/scenario_a_cli.json ]]; then
    cli_elapsed=$(jq -r '.elapsed_seconds' findings/scenario_a_cli.json 2>/dev/null || echo 0)
fi
delta=$(( elapsed - cli_elapsed ))
echo "delta_vs_cli: ${delta} seconds $( [ $delta -lt 0 ] && echo "faster via export" )"

echo "finding     : $OUT_FINDING written"
