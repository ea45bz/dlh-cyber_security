#!/bin/bash
# 10-fp_baseline.sh – run all Sigma rules over the clean baseline window and log FP counts

set -euo pipefail

HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}

RULES_DIR="rules/sigma"
OUT_JSON="$HANDOFF_DIR/fp_baseline.json"

SUMMARY="$HANDOFF_DIR/baseline_summary.json"

# --------------------------------------------------------------------------- #
# load baseline window from the summary
START=$(jq -r '.baseline_window.start' "$SUMMARY")
END=$(jq -r '.baseline_window.end'   "$SUMMARY")

echo "evaluating $(ls $RULES_DIR | wc -l) rules against baseline window $START -> $END"

# temporary file for runner output
tmp_output=$(mktemp)

#declare -A table
cat >"$OUT_JSON" <<JSON
{
  "baseline_window_start": "$START",
  "baseline_window_end":   "$END",
  "rules": [
JSON
first=1

# --------------------------------------------------------------------------- #
for r in "$RULES_DIR"/*.yml; do
    rule_id=$(yq '.id' <"$r")
    title=$(yq '.title' <"$r")
    level=$(yq '.level' <"$r")

    # run the rule over the baseline window
    out=$(
        ./3-sigma_runner.sh "$r" \
            --window "$START,$END" \
            --count-only 2>/dev/null || echo "0"
    )

    fp_count=$out

    # calculate per‑day rate (baseline is a week)
    fp_rate=$(awk -v fc="$fp_count" 'BEGIN{printf "%.1f", fc/7}')

    if [[ ! $first ]]; then
        echo , >> "$OUT_JSON"; fi
    first=false
    cat >>"$OUT_JSON" <<EOF
    {
      "rule_id": $rule_id,
      "rule_title": $title,
      "level": $level,
      "fp_count": $fp_count,
      "baseline_window_start":"$START",
      "baseline_window_end":"$END",
      "fp_rate_per_day": ${fp_rate}
    },
EOF

done

cat >>"$OUT_JSON" <<'JSON'
  ]
}
JSON
exit

# --------------------------------------------------------------------------- #
# sort and print summary
# 
# 


{
    printf "%-5s %-30s fp=%3d %8s\n" "Rule" "Title" "" ""
    for key in "${!table[@]}"; do
        IFS=$'\t' read -r title level fp _start _end fp_rate <<<"${table[$key]}"
        t=" "
        [[ $fp -gt 10 ]] && t=" [TUNE]"
        printf "%-30s fp=%3d %8s\n" "$title" "$fp" "$t"
    done
} | sort -k4,4nr

echo "fp_baseline.json written"
