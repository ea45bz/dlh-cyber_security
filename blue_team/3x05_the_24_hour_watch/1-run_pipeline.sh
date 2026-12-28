#!/bin/bash
# 1-run_pipeline.sh
#
# Runs the primary data‑pipeline for a shift, records progress,
# validates output and writes a concise run‑report.
###############################################################################

set -euo pipefail

SHIFT_WORKSPACE="$HOME/bt/3x05/shift_pack"
shift_start="$SHIFT_WORKSPACE/runtime/shift_start.json"
PIPELINE_BIN="$HOME/bt/3x00/pipeline/run_pipeline.sh"
CAPSTONE_PACK="$HOME/evidence_pack_secondary"
########################################
# 1. Intake check – shift_start.json
########################################
if [[ ! -f $shift_start || ! -s $shift_start ]]; then
    echo "[pipeline] intake check: FAILED (missing or empty shift_start.json)" >&2
    exit 1
fi
echo "[pipeline] intake check: OK"

########################################
# Environment sanity
########################################
for var in PIPELINE_BIN CAPSTONE_PACK SHIFT_WORKSPACE; do
    val=${!var:-}
    if [[ -z $val ]]; then
        echo "[pipeline] environment variable $var not set" >&2
        exit 1
    fi
done

if [[ ! -x $PIPELINE_BIN ]]; then
    echo "[pipeline] pipeline binary not executable: $PIPELINE_BIN" >&2
    exit 1
fi

OUTPUT_DIR="$SHIFT_WORKSPACE/enriched"
mkdir -p "$OUTPUT_DIR"

LOG_FILE="$SHIFT_WORKSPACE/runtime/pipeline_run.log"
> "$LOG_FILE"

echo "[pipeline] invoking $PIPELINE_BIN"
echo "[pipeline] input: $CAPSTONE_PACK"
echo "[pipeline] output: $OUTPUT_DIR"

########################################
# 2. Run pipeline, capture log & progress
########################################
start_ts=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

# Use stdbuf for line buffering so we can see progress in real time
stdbuf -oL "$PIPELINE_BIN" "$CAPSTONE_PACK" "$OUTPUT_DIR" 2>&1 | \
tee "$LOG_FILE" | awk '/stage/ {print "[pipeline] " $0}'

pipeline_status=${PIPELINE_BIN##*/}; pipeline_status=$?   # capture exit status

end_ts=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
duration_seconds=$(( $(date +%s -u -d "$end_ts") - $(date +%s -u -d "$start_ts") ))

########################################
# 3. Verify required output files exist
########################################

declare -a missing=()
enriched_file=$(find "$OUTPUT_DIR" -maxdepth 1 \( -name "enriched_events.json" -o -name "enriched_events.jsonl" \) | head -n1)
timeline_file=$(find "$OUTPUT_DIR" -maxdepth 1 \( -name "timeline.jsonl" -o -name "timeline_index.json" \) | head -n1)
source_stats_file="$OUTPUT_DIR/source_stats.json"

[[ -f $enriched_file && -s $enriched_file ]] || missing+=("enriched_events")
[[ -f $timeline_file && -s $timeline_file ]]   || missing+=("timeline")
[[ -f $source_stats_file && -s $source_stats_file ]] || missing+=("source_stats")

if [[ ${#missing[@]} -gt 0 ]]; then
    echo "[pipeline] missing required output: ${missing[*]}" >&2
    exit 1
fi

########################################
# 4. Source counts sanity check
########################################
declare -A source_counts
while IFS=$'\t' read -r name count; do
    source_counts["$name"]="$count"
done < <(jq -r '. | to_entries[] | "\(.key)\t\(.value)"' "$source_stats_file")

# Ensure at least four non‑zero sources
non_zero=0
for key in windows_json linux_text firewall suricata_alert pcap_flow; do
    val=${source_counts[$key]:-0}
    echo "  $key: $val"
    (( val > 0 )) && ((non_zero++))
done

if (( non_zero < 4 )); then
    echo "[pipeline] source_counts sanity failed – only $non_zero sources with events" >&2
    exit 1
fi

########################################
# 5. Gather pipeline metrics from log
########################################
events_in=$(grep -oP 'events_in:\s*\K\d+' "$LOG_FILE" | tail -n1 || echo "0")
events_out=$(grep -oP 'events_out:\s*\K\d+' "$LOG_FILE" | tail -n1 || echo "0")
events_dropped=$(grep -oP 'events_dropped:\s*\K\d+' "$LOG_FILE" | tail -n1 || echo "0")

# Detect dirty data – simple heuristic: any line containing “duplicate”, “gap” or “malformed”
dirty=()
while read -r line; do
    case "${line,,}" in
        *duplicate*|*gap*|*malformed*) dirty+=("$line");;
    esac
done < "$LOG_FILE"

########################################
# 6. Write pipeline_run.json
########################################

pipeline_version=$($PIPELINE_BIN --version 2>/dev/null | tr -d '\n' || echo "unknown")

cat > "$SHIFT_WORKSPACE/runtime/pipeline_run.json" <<EOF
{
  "pipeline_version": "$(printf '%s' "$pipeline_version")",
  "started_at": "$(printf '%s' "$start_ts")",
  "ended_at": "$(printf '%s' "$end_ts")",
  "duration_seconds": $duration_seconds,
  "input_pack": "$(printf '%q' "$CAPSTONE_PACK")",
  "events_in": $events_in,
  "events_out": $events_out,
  "events_dropped": $events_dropped,
  "source_counts": {
    "windows_json": ${source_counts[windows_json]:-0},
    "linux_text": ${source_counts[linux_text]:-0},
    "firewall": ${source_counts[firewall]:-0},
    "suricata_alert": ${source_counts[suricata_alert]:-0},
    "pcap_flow": ${source_counts[pcap_flow]:-0}
  },
  "dirty_data_detected": [$(printf '%s' "${dirty[@]}" | sed 's/^/"/; s/$/"/; s/ /", "/g")],
  "exit_status": $pipeline_status
}
EOF

echo "[pipeline] pipeline_run.json written"

########################################
# 7. Final exit status
########################################
if [[ $pipeline_status -ne 0 ]]; then
    echo "[pipeline] pipeline exited with non‑zero status: $pipeline_status" >&2
    exit $pipeline_status
fi

exit 0
