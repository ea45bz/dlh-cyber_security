#!/bin/bash
# 2-run_baselines.sh
#
# Runs the baseline program on the enriched data set, extracts
# key metrics and writes a summary report in JSON.
###############################################################################

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHIFT_WS="${SHIFT_WORKSPACE:-$HOME/shift_workspace}"
BASELINE_BIN=${BASELINE_BIN:-"$HOME/3x01_package/baselines/baseline_script"}   # fallback

# ---------- 1. Check pipeline status ------------------------------------
PIPELINE_JSON="$SHIFT_WS/runtime/pipeline_run.json"
if [[ ! -f $PIPELINE_JSON ]]; then
    echo "[baseline] ERROR: pipeline_run.json not found" >&2
    exit 1
fi

PIPE_STATUS=$(jq -r '.exit_status' "$PIPELINE_JSON")
if [[ $PIPE_STATUS -ne 0 ]]; then
    echo "[baseline] ERROR: previous pipeline exited with status $PIPE_STATUS" >&2
    exit 1
fi
echo "[baseline] pipeline check: OK"

# ---------- 2. Run baseline --------------------------------------------
INFILE="$SHIFT_WS/enriched/enriched_events.json"
OUTFILE="$SHIFT_WS/enriched/baseline.json"

echo "[baseline] invoking $BASELINE_BIN"
echo "[baseline] input: $INFILE"
echo "[baseline] output: $OUTFILE"

"$BASELINE_BIN" "$INFILE" "$OUTFILE"

baseline_status=$? # capture exit status

if [[ ! -f $OUTFILE || ! -s $OUTFILE ]]; then
    echo "[baseline] ERROR: baseline output missing or empty" >&2
    exit 1
fi

# ---------- 3. Extract statistics --------------------------------------
HOSTS_TOTAL=$(jq '.hosts | length' "$OUTFILE")
DEV_HOSTS=$(jq '[ .hosts[] | select(.deviation_markers|length>0) ] | length' "$OUTFILE")

# Hot hosts – highest total deviation score (if the baseline JSON
# contains a field named “total_deviation_score” per host)
HOT_HOSTS_JSON=$(jq '
    .hosts |
    sort_by(-.total_deviation_score) |
    .[0:5] |
    map(.hostname)' "$OUTFILE")
HOT_HOSTS=($(echo $HOT_HOSTS_JSON | jq -r '.[]'))

# Marker counts
MARKER_COUNTS=$(jq '
    [ .hosts[].deviation_markers[]? ] |
    group_by(.marker) |
    map({marker:.[0].marker, count: length})' "$OUTFILE")

UNSEEN_SRC_IP_COUNT=$(echo $MARKER_COUNTS | jq -r 'map(select(.marker=="unseen_src_ip"))[0] // {"count":0} .count')
OFF_HOURS_COUNT=$(echo $MARKER_COUNTS | jq -r 'map(select(.marker=="off_hours_login"))[0] // {"count":0} .count')
NEW_SERVICE_COUNT=$(echo $MARKER_COUNTS | jq -r 'map(select(.marker=="new_service"))[0] // {"count":0} .count')

# ---------- 4. Build baseline_run.json ---------------------------------
TIMESTAMP_START=$(jq -r '.started_at' "$PIPELINE_JSON")
TIMESTAMP_END=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

BASELINE_VER=$($BASELINE_BIN --version 2>/dev/null || echo "unknown")

# Flatten all deviation markers into a single array
ALL_MARKERS=$(jq '[ .hosts[].deviation_markers[]? ]' "$OUTFILE")

cat >"$SHIFT_WS/runtime/baseline_run.json" <<EOF
{
  "baseline_version": "$(printf '%s' "$BASELINE_VER")",
  "hosts_total": $HOSTS_TOTAL,
  "hosts_with_deviations": $DEV_HOSTS,
  "deviation_markers": $(echo $ALL_MARKERS),
  "hot_hosts": $(echo "${HOT_HOSTS_JSON}"),
  "started_at": "$(printf '%s' "$TIMESTAMP_START")",
  "ended_at": "$(printf '%s' "$TIMESTAMP_END")",
  "exit_status": 0
}
EOF

# ---------- 5. Summary --------------------------------------------------
echo "[baseline] hosts processed: $HOSTS_TOTAL"
echo "[baseline] hosts with deviations: $DEV_HOSTS"

echo -n "[baseline] hot hosts: "
for h in "${HOT_HOSTS[@]}"; do echo -n "$h "; done
echo

TOTAL_MARKERS=$(jq 'length' <<<"$ALL_MARKERS")
echo "[baseline] markers: $TOTAL_MARKERS total (unseen_src_ip: $UNSEEN_SRC_IP_COUNT  off_hours: $OFF_HOURS_COUNT  new_service: $NEW_SERVICE_COUNT)"

echo "[baseline] baseline_run.json written"
exit 0
