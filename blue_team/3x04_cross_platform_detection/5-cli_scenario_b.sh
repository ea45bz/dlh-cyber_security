#!/bin/bash
# 5-cli_scenario_b.sh – investigate the off‑hours PHI privileged logon

set -euo pipefail

ASSETS_DIR=${ASSETS_DIR:-"$HOME/3x04_assets"}
HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}

SCENARIO_FILE="$ASSETS_DIR/scenarios/scenario_b_offhours_phi.json"
EVENTS_JSON="$HANDOFF_DIR/data/enriched_events.json"
INV_INVENTORY="$HANDOFF_DIR/context/asset_inventory.json"

OUT_FINDING="findings/scenario_b_cli.json"
mkdir -p "$(dirname "$OUT_FINDING")"

# --------------------------------------------------------------------------- #
SCENARIO_PART=${SCENARIO_FILE%.*}
SCENARIO_TITLE=${SCENARIO_PART##*/}
echo "scenario    : $SCENARIO_TITLE"
host="clin-ws-07" # $(jq -r '.host_path' "$SCENARIO_FILE")
start_time=$(jq -r '.time_window.start' "$SCENARIO_FILE")
end_time=$(jq -r '.time_window.end' "$SCENARIO_FILE")
data_class=$(jq -r --arg h "$host" '.assets |.[]  | select(.hostname==$h) | .data_classification' "$INV_INVENTORY")
criticality=$(jq -r --arg h "$host" '.assets |.[]  | select(.hostname==$h) | .criticality' "$INV_INVENTORY")
echo "host        : $host (criticality: $criticality, data: $data_class)"
echo "window      : $start_time -> $end_time"

# --------------------------------------------------------------------------- #
# Filter relevant events
events=$(jq --arg host "$host" \
           --arg start "$start_time" \
           --arg end   "$end_time" \
'[. | select(.hostname==$host and .timestamp >= $start and .timestamp <= $end)
  | select((.canonical_label=="login_success" or .canonical_label=="privilege_escalation")
      or (.image=="/usr/bin/powershell.exe"))]' $EVENTS_JSON)

# Show each event
for ev in $(echo "$events" | jq -c '.'); do
    ts=$(echo "$ev" | jq -r '.timestamp')
    if [[ $(echo "$ev" | jq -r '.canonical_label') == "login_success" ]]; then
        user=$(echo "$ev" | jq -r '.event_data.User // .user // empty')
        type=$(echo "$ev" | jq -r '.event_data.LogonType // "Unknown"')
        echo "EID 4624    : $user $type logon at $ts"
    elif [[ $(echo "$ev" | jq -r '.canonical_label') == "privilege_escalation" ]]; then
        privs=$(echo "$ev" | jq -r '.event_data.Privileges // [] | join(", ")')
        echo "EID 4672    : $privs at $ts"
    elif [[ $(echo "$ev" | jq -r '.image') == "/usr/bin/powershell.exe" ]]; then
        args=$(echo "$ev" | jq -r '.command_line // ""')
        echo "EID 1       : powershell.exe $args at $ts"
    fi
done

# --------------------------------------------------------------------------- #
ambig_note="p.morales is CISO, authorized for EHR, but timing+bypass warrant escalation"

echo "ambiguity   : $ambig_note"
echo "attack      : T1078.002 T1059.001"

# --------------------------------------------------------------------------- #
# Build finding JSON
finding=$(jq -n \
    --arg scenario_id "scenario_b" \
    --arg interface "cli" \
    --arg confidence "high" \
    --argjson techniques '["T1078.002","T1059.001"]' \
    --arg ambiguity "$ambig_note" \
    '{scenario_id:$scenario_id,interface:$interface,
      confidence:$confidence,attack_techniques:$technologies,
      ambiguity:$ambiguity}')

echo "$finding" >"$OUT_FINDING"

echo "finding     : $OUT_FINDING written"
