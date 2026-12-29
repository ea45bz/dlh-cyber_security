#!/bin/bash
# 3-run_detections.sh
#
# Runs the catalog against the enriched events, builds an alert queue,
# and emits a concise runtime report.
###############################################################################

SHIFT_WORKSPACE="${SHIFT_WORKSPACE:-$HOME/bt/3x05/shift_pack}"

RULE_DIR="$HOME/3x02_package/detection_catalog/rules/sigma"

set -euo pipefail

##########################
# 1. Check previous pipeline
##########################
PIPELINE_JSON="$SHIFT_WORKSPACE/runtime/pipeline_run.json"
if [[ ! -f $PIPELINE_JSON ]]; then
    echo "[detect] ERROR: pipeline_run.json not found" >&2
    exit 1
fi

PIPE_STATUS=$(jq -r '.exit_status' "$PIPELINE_JSON")
[[ $PIPE_STATUS -eq 0 ]] || {
    echo "[detect] ERROR: previous pipeline exited with status $PIPE_STATUS" >&2
    exit 1
}
echo "[detect] pipeline check: OK"

##########################
# 2. Count catalog rules
##########################
if [[ ! -d $RULE_DIR ]]; then
    echo "[detect] ERROR: rule directory not found: $RULE_DIR" >&2
    exit 1
fi

RULE_COUNT=$(find "$RULE_DIR" -maxdepth 1 -type f -name '*.yml' | wc -l)
echo "[detect] catalog loaded: $RULE_COUNT rules"

##########################
# 3. Detect runner location
##########################
if [[ -x "$HOME/3x02_the_alert_factory/3-sigma_runner" ]]; then
    RUNNER="$HOME/3x02_the_alert_factory/3-sigma_runner"
elif command -v sigma >/dev/null 2>&1; then
    RUNNER="sigma"
else
    echo "[detect] ERROR: no detection runner found" >&2
    exit 1
fi

##########################
# 4. Run detections
##########################
EVENTS="${SHIFT_WORKSPACE:-$HOME/shift_workspace}/enriched/labeled_events.json"
ALERTS_OUT="${SHIFT_WORKSPACE:-$HOME/shift_workspace}/alerts/alert_queue.json"
mkdir -p "$(dirname "$ALERTS_OUT")"

echo "[detect] invoking detection runner"
if [[ $RUNNER == "sigma" ]]; then
    # sigma‑cli can scan a whole catalog directory and emit one NDJSON file
    sigma match \
        -e "$EVENTS"   \
        --output "$ALERTS_OUT" \
        --output-format json \
        --ignore-logsource \
         "$RULE_DIR"
else
    # wrapper script that does the same thing
    "$RUNNER" "$EVENTS" "$ALERTS_OUT"
fi

# Ensure something was produced
if [[ ! -f $ALERTS_OUT || ! -s $ALERTS_OUT ]]; then
    echo "[detect] ERROR: alert_queue.json missing or empty" >&2
    exit 1
fi

##########################
# 5. Pull statistics from alert queue
##########################
TOTAL_ALERTS=$(jq 'length' "$ALERTS_OUT")
CRIT=$(jq '[ .[] | select(.rule.level=="critical") ] | length' "$ALERTS_OUT")
HIGH=$(jq '[ .[] | select(.rule.level=="high") ] | length' "$ALERTS_OUT")
MED=$(jq '[ .[] | select(.rule.level=="medium") ] | length' "$ALERTS_OUT")
LOW=$(jq '[ .[] | select(.rule.level=="low") ] | length' "$ALERTS_OUT")

# Alert counts per rule
TOP_RULES=$(jq  '
    [.[] | {rule: .rule.name, count: 1}] |
    group_by(.rule) |
    map({id:.[0].rule, cnt: map(.count)|add}) |
    sort_by(-.cnt)
' "$ALERTS_OUT")

echo "[detect] matched: $RULE_COUNT rules / $TOTAL_ALERTS alerts"
printf '[detect] severity critical=%d high=%d medium=%d low=%d\n' "$CRIT" "$HIGH" "$MED" "$LOW"

echo "[detect] top rules:"
echo $TOP_RULES | jq -r  '.[] |"   \(.id)     :  \(.cnt) alerts"'

##########################
# 6. Write catalog_run.json
##########################
START_TS=$(jq -r '.started_at' "$PIPELINE_JSON")
END_TS=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

cat >"${SHIFT_WORKSPACE:-$HOME/shift_workspace}/runtime/catalog_run.json" <<EOF
{
  "catalog_rules_total": $RULE_COUNT,
  "catalog_rules_fired": $(jq '[.[]|select(.rule.id!=null)]|length' "$ALERTS_OUT"),
  "alerts_total": $TOTAL_ALERTS,
  "alerts_by_severity": {
    "critical": $CRIT,
    "high": $HIGH,
    "medium": $MED,
    "low": $LOW
  },
  "alerts_by_rule": $(jq  '
      [.[] | {rule: .rule.name, count: 1}] |
      group_by(.rule) |
      map({id:.[0].rule, cnt: map(.count)|add}) |
      sort_by(-.cnt)
  ' "$ALERTS_OUT"),
  "started_at": "$(printf '%s' "$START_TS")",
  "ended_at": "$(printf '%s' "$END_TS")",
  "exit_status": 0
}
EOF

echo "[detect] alert_queue.json written"
echo "[detect] catalog_run.json written"

# Final sanity check – at least one alert must have fired
[[ $TOTAL_ALERTS -gt 0 ]] || {
    echo "[detect] ERROR: no alerts fired" >&2
    exit 1
}

exit 0
