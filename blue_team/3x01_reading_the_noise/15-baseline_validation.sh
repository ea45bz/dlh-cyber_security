#!/bin/bash
# 15-baseline_validation.sh – back‑test the baseline against itself and against day 8

set -euo pipefail

HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}
SUMM=$HANDOFF_DIR/baseline_summary.json
TMP_SUMM=$HANDOFF_DIR/.baseline_summary_tmp.json

# ---------- helpers ----------
count_entries() { wc -l < "$1" 2>/dev/null || echo 0; }

# ---------- step 1 – backup original summary ----------------------------
cp "$SUMM" "$TMP_SUMM"

# get baseline window dates
BASELINE_START=$(jq -r '.baseline_window.start' "$SUMM")
BASELINE_END=$(jq -r '.baseline_window.end'   "$SUMM")

# ---------- self‑check -------------------------------------------------
# replace evaluation_window with baseline window
jq ".evaluation_window = {start:\"$BASELINE_START\",end:\"$BASELINE_END\"}" \
    "$TMP_SUMM" > "$HANDOFF_DIR/baseline_summary.json"

# run each anomaly script and copy the output before it gets overwritten
./10-anomalies_auth.sh   >/dev/null 2>&1
mv "$HANDOFF_DIR/anomalies_auth.json"      "$HANDOFF_DIR/self_check_anomalies_auth.json"

./11-anomalies_process.sh >/dev/null 2>&1
mv "$HANDOFF_DIR/anomalies_process.json"   "$HANDOFF_DIR/self_check_anomalies_process.json"

# compute totals
SELF_AUTH=$(count_entries self_check_anomalies_auth.json)
SELF_PROC=$(count_entries self_check_anomalies_process.json)

self_check_total=$(( SELF_AUTH + SELF_PROC ))

# ---------- restore original summary ------------------------------------
mv "$TMP_SUMM" "$HANDOFF_DIR/baseline_summary.json"

# ---------- live‑check (normal evaluation window) ----------------------
./10-anomalies_auth.sh   >/dev/null 2>&1
mv "$HANDOFF_DIR/anomalies_auth.json"      "$HANDOFF_DIR/live_check_anomalies_auth.json"

./11-anomalies_process.sh >/dev/null 2>&1
mv "$HANDOFF_DIR/anomalies_process.json"  "$HANDOFF_DIR/live_check_anomalies_process.json"


# compute totals
LIVE_AUTH=$(count_entries live_check_anomalies_auth.json)
LIVE_PROC=$(count_entries live_check_anomalies_process.json)

live_check_total=$(( LIVE_AUTH + LIVE_PROC ))

# ---------- metrics ----------------------------------------------------
snr=0
if [ "$self_check_total" -gt 0 ]; then
    snr=$(awk "BEGIN{printf \"%.2f\", $live_check_total/$self_check_total}")
else
    snr="inf"
fi

# per‑type breakdown (for output only)
declare -A self_breakdown live_breakdown
self_breakdown[auth]=$SELF_AUTH
self_breakdown[process]=$SELF_PROC
self_breakdown[network]=$SELF_NET
live_breakdown[auth]=$LIVE_AUTH
live_breakdown[process]=$LIVE_PROC
live_breakdown[network]=$LIVE_NET

# ---------- verdict ----------------------------------------------------
THRESHOLD=5
PASS=yes
if [ "$self_check_total" -gt "$THRESHOLD" ] || [[ "$snr" == "inf" ]] || (( $(echo "$snr < 3.0" | bc -l) )); then
    PASS=no
fi

# ---------- output JSON -------------------------------------------------
cat > "$HANDOFF_DIR/baseline_validation.json" <<JSON
{
  "self_check_total": $self_check_total,
  "live_check_total": $live_check_total,
  "signal_to_noise_ratio": ${snr},
  "per_type_breakdown_self":
    {
      "auth": $SELF_AUTH,
      "process": $SELF_PROC,
      "network": $SELF_NET
    },
  "per_type_breakdown_live":
    {
      "auth": $LIVE_AUTH,
      "process": $LIVE_PROC,
      "network": $LIVE_NET
    },
  "verdict": "$PASS"
}
JSON

# ---------- summary ----------------------------------------------------
echo "self-check anomalies (baseline window): $self_check_total"
echo "live-check anomalies (evaluation win ): $live_check_total"
echo "signal-to-noise ratio                : $snr"
echo "verdict                              : $PASS"
echo "baseline_validation.json written"

[[ "$PASS" == "yes" ]] && exit 0 || exit 1
