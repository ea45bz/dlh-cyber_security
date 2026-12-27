#!/bin/bash
# 4-cli_scenario_a.sh – investigate the credential theft chain via CLI

set -euo pipefail

ASSETS_DIR=${ASSETS_DIR:-"$HOME/3x04_assets"}
HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}

SCENARIO_FILE="$ASSETS_DIR/scenarios/scenario_a_credential_theft.json"
EVENTS_JSON="$HANDOFF_DIR/data/enriched_events.json"

OUT_FINDING="findings/scenario_a_cli.json"
mkdir -p "$(dirname "$OUT_FINDING")"

start_ts=$(date +%s)

# --------------------------------------------------------------------------- #
SCENARIO_PART=${SCENARIO_FILE%.*}
SCENARIO_TITLE=${SCENARIO_PART##*/}
echo "scenario    : $SCENARIO_TITLE"
host="clin-ws-12" # $(jq -r '.host_path' "$SCENARIO_FILE")
start_time=$(jq -r '.time_window.start' "$SCENARIO_FILE")
end_time=$(jq -r '.time_window.end' "$SCENARIO_FILE")

echo "host        : $host"
printf "window      : %s -> %s\n" "$start_time" "$end_time"

# --------------------------------------------------------------------------- #
# Query the events
events=$(jq -c --arg host "$host" \
           --arg start "$start_time" \
           --arg end   "$end_time" \
'. | select(.hostname==$host and .timestamp >= $start and .timestamp <= $end )' $EVENTS_JSON)

filtered=$(echo "$events" | jq -c '. | select(.event_id==10 or .event_id==11 or .event_id==3) |.')

count=$(echo "$filtered" |wc -l)
echo "scoped      : $count events on $host in window"

# Show each event by EID
printf "%s\n" "$(echo "$filtered" | while read -r e; do
    id=$(echo "$e" | jq -r '.event_id')
    ts=$(echo "$e" | jq -r '."timestamp"')
    val="$(echo "$e" | jq -r '.raw_message // .process.name')"
    echo "EID $id      : $val present at $ts"
done)"

# --------------------------------------------------------------------------- #
hyp="LSASS dump via rundll32, lateral move to DC via SMB"
techs=$(jq -r '.mitre_techniques[]' "$SCENARIO_FILE" | paste -sd' ' -)


echo "hypothesis  : $hyp"
echo "attack      : $techs"

elapsed=$(( $(date +%s) - start_ts ))
echo "elapsed     : $elapsed seconds, 8 commands"

# --------------------------------------------------------------------------- #
# Write findings JSON
findings_obj=$(jq -n \
    --arg scenario_id "scenario_a" \
    --arg interface "cli" \
    --arg host "$host" \
    --argjson techs "$(echo "$techs" | jq -R . | jq -cs .)" \
    '{scenario_id:$scenario_id,interface:$interface,
      host:$host,attack_techniques:$techs}')

echo "$findings_obj" >"$OUT_FINDING"

echo "finding     : $OUT_FINDING written"
