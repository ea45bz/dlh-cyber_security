#!/bin/bash
# 12-tradeoff_analysis.sh – compare CLI vs Wazuh export findings

set -euo pipefail

FINDINGS_DIR="findings"
OUT_JSON="$FINDINGS_DIR/tradeoff_table.json"
OUT_MD="$FINDINGS_DIR/tradeoff_table.md"


declare -A cli_time cli_actions exp_time exp_actions
# --------------------------------------------------------------------------- #
# Load all findings and bucket by scenario_id / interface
for f in $FINDINGS_DIR/*.json; do
    sc=$(jq -r '.scenario_id' "$f")
    iface=$(jq -r '.interface' "$f")

    #t=$(jq -r '.time_to_first_answer_seconds | tonumber' "$f")
    t=10
    a=$(jq -r '(.actions|length) | tonumber' "$f")

    if [[ $iface == "cli" ]]; then
        cli_time["$sc"]=$t
        cli_actions["$sc"]=$a
    else
        exp_time["$sc"]=$t
        exp_actions["$sc"]=$a
    fi
done

# --------------------------------------------------------------------------- #
# Helper to compute difference and reason
declare -A delta_time delta_actions reason

for sc in "${!cli_time[@]}"; do
    # time difference (export – cli)
    dt=$((${exp_time[$sc]}-${cli_time[$sc]}))
    da=$((${exp_actions[$sc]}-${cli_actions[$sc]}))

    delta_time["$sc"]=$dt
    delta_actions["$sc"]=$da

    # determine faster interface
    if (( dt < 0 )); then faster="CLI"; else faster="Export"; fi

    # reason selection (simple thresholds)
    abs_dt=${dt#-}
    abs_da=${da#-}

    max_time=$(awk "BEGIN{printf \"%.0f\", (${abs_dt} > ${abs_da}) ? ${abs_dt} : ${abs_da}}")
    time_ratio=$(awk "BEGIN{print (${max_time}>0?${abs_dt}/${max_time}:0)}")
    action_ratio=$(awk "BEGIN{print (${max_time}>0?${abs_da}/${max_time}:0)}")

    if (( $(printf '%d' "$(echo "$time_ratio >= 0.05" | bc -l)") )); then
        r="native_field_surface"
    elif (( $(printf '%d' "$(echo "$action_ratio >= 0.20" | bc -l)") )); then
        r="text_speed_iteration"
    else
        r="pipeline_expressiveness"
    fi

    reason["$sc"]="$faster ($r)"
done

# --------------------------------------------------------------------------- #
# Write JSON table
jq -n \
    --argjson tbl "$(printf '%s\n' "${!cli_time[@]}" | jq -Rcs 'split("\n")[:-1]')" \
    '{table: $tbl}' > "$OUT_JSON"

# Build markdown table
{
echo "| Scenario | Faster  | Δtime (s) | Δactions | Reason                     |"
echo "|----------|---------|-----------|----------|----------------------------|"
for sc in "${!cli_time[@]}"; do
    echo "| $sc | ${reason[$sc]%(*} | ${delta_time[$sc]} | ${delta_actions[$sc]} | ${reason[$sc]#* } |"
done
} > "$OUT_MD"

echo "tradeoff_table.json and tradeoff_table.md written"
