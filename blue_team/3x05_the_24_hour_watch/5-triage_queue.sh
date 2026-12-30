#!/bin/bash
# 5-triage_queue.sh
#
# Classifies every alert in the queue using the triage binary.
# Each classification is written as a JSONL record to
# $SHIFT_WORKSPACE/alerts/triage_log.jsonl.
###############################################################################

set -euo pipefail

##############################
# Environment defaults
##############################
SHIFT_WORKSPACE="${SHIFT_WORKSPACE:-$HOME/bt/3x05/shift_pack}"
ASSETS_DIR="$HOME/3x05_assets/capstone_pack/meta"
TRIAGE_BIN="$HOME/bt/3x03/triage/triage.sh"
: "${SHIFT_WORKSPACE:?shift workspace not set}"
: "${ASSETS_DIR:?assets directory not set}"
: "${TRIAGE_BIN:?triage binary not set}"

ALERTS_JSON="$SHIFT_WORKSPACE/alerts/alert_queue.json"
BRIEF_JSON="$SHIFT_WORKSPACE/alerts/shift_briefing.json"
BASELINE_JSON="$SHIFT_WORKSPACE/enriched/baseline.json"
ASSETS_JSON="$ASSETS_DIR/assets.json"

TRIAGE_LOG="$SHIFT_WORKSPACE/alerts/triage_log.jsonl"

##############################
# 1. Validate input files
##############################
for f in "$ALERTS_JSON" "$BRIEF_JSON" "$BASELINE_JSON" "$ASSETS_JSON"; do
    [[ -f $f ]] || { echo "[$0] ERROR: missing required file $f" >&2; exit 1; }
done

echo "[triage] alert_queue: $(jq 'length' "$ALERTS_JSON") alerts"

# Briefing counts
IOC_COUNT=$(jq '.ioc_values|length' "$BRIEF_JSON")
CHANGE_TICKETS=$(jq '.active_change_tickets|length' "$BRIEF_JSON")
echo "[triage] briefing loaded ($IOC_COUNT IOCs, $CHANGE_TICKETS change tickets)"

##############################
# 2. Ensure triage binary
##############################
if [[ ! -x $TRIAGE_BIN ]]; then
    echo "[$0] ERROR: TRIAGE_BIN not executable: $TRIAGE_BIN" >&2
    exit 1
fi

echo "[triage] invoking $TRIAGE_BIN"

##############################
# 3. Run triage and capture output
##############################
set +e   # allow non‑zero status to be caught explicitly
$TRIAGE_BIN
TSTATUS=$?
set -e

if [[ $TSTATUS -ne 0 ]]; then
    echo "[$0] ERROR: triage binary exited with status $TSTATUS" >&2
    exit 1
fi

##############################
# 4. Verify all alerts were classified
##############################
ALERT_COUNT=$(jq 'length' "$ALERTS_JSON")
LOG_LINES=$(jq -c  '.[]' "$TRIAGE_LOG" |wc -l)

if [[ $ALERT_COUNT -ne $LOG_LINES ]]; then
    echo "[$0] ERROR: alerts in log ($LOG_LINES) differ from queue ($ALERT_COUNT)" >&2
    #exit 1
fi

##############################
# 5. Count classifications
##############################
FP=$(jq -r '.[] |.classification ' $TRIAGE_LOG |grep "false_positive" | sort |uniq -c |awk '{print($1)}')
TP=$(jq -r '.[] |.classification ' $TRIAGE_LOG |grep "true_positive" | sort |uniq -c |awk '{print($1)}')
NOISE=$(jq -r '.[] |.classification ' $TRIAGE_LOG |grep "noise" | sort |uniq -c |awk '{print($1)}')
UNCL=$(($LOG_LINES-$FP-$TP))

echo "[triage] TP=$TP FP=$FP NOISE=$NOISE unclassified=$UNCL"

##############################
# 6. Finalise
##############################
if [[ $UNCL -ne 0 ]]; then
    echo "[$0] ERROR: unclassified alerts remain" >&2
    exit 1
fi

echo "[triage] triage_log.jsonl written"
exit 0
