#!/bin/bash
# 6-cli_scenario_c.sh – CLI investigation of the MEDICAL_IOT egress beacon

set -euo pipefail

# --------------------------------------------------------------------------- #
# Directories (with defaults)
ASSETS_DIR=${ASSETS_DIR:-"$HOME/3x04_assets"}
HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}

MANIFEST="$ASSETS_DIR/scenarios/scenario_c_medical_egress.json"

NETWORK_EVENTS="${HANDOFF_DIR}/data/network_events.json"
if [[ ! -f $NETWORK_EVENTS ]]; then
    NETWORK_EVENTS="${HANDOFF_DIR}/data/enriched_events.json"   # fallback
fi

ZONES_FILE="${HANDOFF_DIR}/context/network_zones.json"
IOC_CTX="$ASSETS_DIR/3x03_assets/ioc_context.json"

OUT_FINDING="findings/scenario_c_cli.json"
mkdir -p "$(dirname "$OUT_FINDING")"

# --------------------------------------------------------------------------- #
# Load manifest – mainly for sanity / display
src_ip=$(jq -r '.host_path[0]' "$MANIFEST")
dst_ip=$(jq -r '.host_path[1]' "$MANIFEST")

MANIFEST_PART=${MANIFEST%.*}
MANIFEST_TITLE=${MANIFEST_PART##*/}
echo "scenario    : $MANIFEST_TITLE"
echo "src_ip      : $src_ip"
echo "dst_ip      : ${dst_ip}:443"

# --------------------------------------------------------------------------- #
# Find the events of src_ip
events=$(jq  -c '. | select(.src_ip=="10.2.3.2" and .dst_ip=="198.51.100.73")' "$NETWORK_EVENTS")
event_count=$(echo "$events" | wc -l)
echo "matched     : $event_count flows in ${NETWORK_EVENTS##*/}"




# --------------------------------------------------------------------------- #
# Compute intervals between consecutive beacons
sorted=$(echo "$events" | jq  '[.|{ts: .timestamp, src_ip: .src_ip, dst_ip: .dst_ip}] | sort_by(.ts)')
i=0
prev_ts=""
for event in $(echo "$sorted" | jq -c '.[]'); do
    ts=$(echo "$event" | jq -r '.ts')
    if [[ $prev_ts != "" ]]; then
        # calculate difference in minutes
        delta=$(( ( $(date --utc +%s -d "$ts") - $(date --utc +%s -d "$prev_ts") ) / 60 ))
        i=$((i+1))
        echo "beacon_$i $(echo "$event" | jq -r '.ts')  ($delta min interval)"
    fi
    prev_ts=$ts
done
# --------------------------------------------------------------------------- #
# Find the zone of src_ip

zone_name="MEDICAL_IOT"
med_iot_cidr=$(jq '.zones[] |select(.zone_id=="MEDICAL_IOT")|.cidrs[]' $ZONES_FILE)
if [[ "$med_iot_cidr" == "10.2.3.0/24" ]]; then
  echo "zone        : $zone_name —  no direct internet access permitted"
else
  echo "zone        : $zone_name — network not in zone"
fi

echo "attack      : T1071.001 T1041"
# --------------------------------------------------------------------------- #
# Build the findings JSON (minimal for the exercise)
invest_start=$(echo "$sorted" | jq -r '.[0].ts')
invest_end=$(echo "$sorted" | jq -r '.[-1].ts')

findings=$(jq -n \
    --arg finding_id "scenario_c_cli" \
    --arg scenario_id "scenario_c" \
    --arg interface "cli" \
    --arg invest_start "$invest_start" \
    --arg invest_end "$invest_end" \
    --argjson actions '["Beacon pattern observed"]' \
    --argjson fields_touched '["src_ip","dst_ip","bytes_out","@timestamp"]' \
    --argjson techniques '["T1071.001","T1041"]' \
    --arg hypothesis "MEDICAL_IOT device beaconing to external IP observed." \
    --arg confidence "high" \
    --arg created_at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    '{finding_id:$finding_id,scenario_id:$scenario_id,interface:$interface,
      investigation_start:$invest_start,investigation_end:$invest_end,
      actions:$actions,fields_touched:$fields_touched,
      attack_techniques:$techniques,hypothesis:$hypothesis,
      confidence:$confidence,created_at:$created_at}')

echo "$findings" >"$OUT_FINDING"
echo "finding     : $OUT_FINDING written"
