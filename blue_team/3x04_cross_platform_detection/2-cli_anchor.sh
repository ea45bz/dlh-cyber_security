#!/bin/bash
# 2-cli_anchor.sh – run a known anchor event through the CLI and capture metrics

set -euo pipefail

ASSETS_DIR=${ASSETS_DIR:-"$HOME/3x04_assets"}
HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}
CATALOG_DIR=${CATALOG_DIR:-"$HOME/3x02_package/detection_catalog"}

ANCHOR_FILE="$ASSETS_DIR/anchor_event.json"
EVENTS_JSON="$HANDOFF_DIR/data/enriched_events.json"
RULE_PATH="$CATALOG_DIR/rules/sigma/"

OUT_FINDINGS="findings/anchor_cli.json"
mkdir -p "$(dirname "$OUT_FINDINGS")"

echo "reading     : $ANCHOR_FILE"

# ---- extract anchor data -------------------------------------------------
target_host=$(jq -r '.target_host' "$ANCHOR_FILE")
ip_list=($(jq -c '.attacker_ips' "$ANCHOR_FILE"))
start_time=$(jq -r '.time_window.start' "$ANCHOR_FILE")
end_time=$(jq -r '.time_window.end'   "$ANCHOR_FILE")

echo "host        : $target_host"
printf "window      : %s -> %s\n" "$start_time" "$end_time"

printf "attacker ips: "
printf "%s " "${ip_list[@]}"
echo
# ---- filter enriched events ------------------------------------------------
cmd_start=$(date +%s)

events=$(jq -c --arg host "$target_host" \
                --arg start "$start_time" \
                --arg end "$end_time" \
                --arg ip_list '$(echo "${ip_list[@]}" | tr -d "[]")' \
    '. | select(.hostname==$host and .timestamp >= $start and .timestamp <= $end and .src_ip|IN($ip_list))' $EVENTS_JSON)
 #    '. |  select(.hostname==$host and .timestamp >= $start and .timestamp <= $end )' $EVENTS_JSON)

echo "matched     : $(echo "$events" |wc -l) events in enriched_events.json"

readarray -t sorted_events < <(for a in "${events[@]}"; do echo "$a"; done | sort)

echo "first event : $(echo ${sorted_events[1]:-} |jq '.timestamp')"
echo "last event : $(echo ${sorted_events[-1]:-} |jq '.timestamp')"

# ---- rule metadata --------------------------------------------------------
RULE_FILE="$RULE_PATH/001_ssh_brute_force.yml"
if [[ -f "$RULE_FILE" ]]; then
    detection_section=$(yq '.detection' "$RULE_FILE")
    logsource_section=$(yq '.logsource' "$RULE_FILE")
    echo "rule        : 001_ssh_brute_force ($(yq -r '.tags[]' "$RULE_FILE" | grep 'attack.t' || echo))"
else
    detection_section="{}"
    logsource_section="{}"
fi

# ---- measure elapsed -------------------------------------------------------
cmd_end=$(date +%s)
elapsed=$((cmd_end-cmd_start))
echo "elapsed     : $elapsed seconds, 5 commands"


# ---- write findings file -----------------------------------------------
matched_events=($(jq -r --arg host "$target_host" \
                --arg start "$start_time" \
                --arg end "$end_time" \
                --arg ip_list '${ip_list[@]}' \
                '. | select(.hostname==$host and .timestamp >= $start and .timestamp <= $end and .src_ip|IN($ip_list)) | .timestamp' $EVENTS_JSON))
                #'. |  select(.hostname==$host and .timestamp >= $start and .timestamp <= $end ) ' $EVENTS_JSON))


findings_obj=$(
jq -n \
    --arg scenario_id "anchor" \
    --arg interface "cli" \
    --arg host "$target_host" \
    --arg start "$start_time" \
    --arg end "$end_time" \
    --argjson det "$detection_section" \
    --argjson log "$logsource_section" \
    '{scenario_id:$scenario_id,interface:$interface,host:$host,
      time_window:{start:$start,end:$end},
      detection:$det,
      logsource:$log}'

)
#   matched_events:$matched_events,

echo "$findings_obj" >"$OUT_FINDINGS"

echo "finding     : $OUT_FINDINGS written"
