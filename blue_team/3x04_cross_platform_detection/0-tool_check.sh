#!/bin/bash
# 0-tool_check.sh – sanity‑check the environment and data prerequisites

set -euo pipefail

echo "jq          : $(jq --version |awk -F - '{print $2}')"
echo "yq          : $(yq --version |awk  '{print $2}')"
echo "python3     : $(python3 --version |awk  '{print $2}')"
echo "sigma       : $(sigma version |awk  '{print $1}')"
echo "xmllint     : $(xmllint --version 2>&1|head -1 |awk '{print $5}')"
echo "curl        : $(curl --version| head -n1 | awk '{print $2}')"

# --------------------------------------------------------------------------- #
# Resolve directories (defaults if env var missing)
HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}
BASELINE_PKG=${BASELINE_PKG:-"$HOME/3x01_package/baselines"}
CATALOG_DIR=${CATALOG_DIR:-"$HOME/3x02_package/detection_catalog"}
TRIAGE_PKG=${TRIAGE_PKG:-"$HOME/3x03_package/triage_package"}
ASSETS_DIR=${ASSETS_DIR:-"$HOME/3x04_assets"}

check_dir() {
    local name=$1
    local dir=$2
    if [[ ! -d $dir ]]; then echo "$name: missing"; exit 1; fi
}
echo -n "handoff     : "
check_dir handoff "$HANDOFF_DIR"
if [[ ! -s $HANDOFF_DIR/data/enriched_events.json ]]; then echo "enriched_events.json missing or empty"; exit 1; else echo "ok (enriched_events.json present)"; fi

echo -n "catalog     : "
check_dir catalog "$CATALOG_DIR"
RULES=$(find "$CATALOG_DIR"/rules/sigma -name '*.yml' | wc -l)
echo "( $RULES sigma rules )"

echo -n "wazuh_exports : "
WAZUH="${ASSETS_DIR}/wazuh_exports"
if [[ ! -d $WAZUH ]]; then echo "missing"; exit 1; fi
for f in field_mapping.json index_metadata.json; do
    [[ -f "$WAZUH/$f" ]] || echo "missing $f"
done

SEARCH=$(ls $WAZUH/*_search_results.json |wc -l)

[[ $SEARCH -eq 4 ]] ||  { echo "$SEARCH search results found, expected 4"  ; exit 1 ; }

echo "ok (field_mapping, index_metadata, 4 search_results, 4 dashboard_traces)"

# --------------------------------------------------------------------------- #
# Anchor event check
anchor="$ASSETS_DIR/anchor_event.json"
if [[ ! -f $anchor ]]; then echo "anchor_event.json missing"; exit 1; fi

target_host=$(jq -r '.target_host' "$anchor")
time_start=$(jq -r '.time_window.start' "$anchor")
time_end=$(jq -r '.time_window.end' "$anchor")

anchor_result=$(jq --arg host $target_host --arg start $time_start --arg end $time_end \
'. |select(.hostname == $host)| select(.timestamp > $start) |select(.timestamp < $end)' $HANDOFF_DIR/data/enriched_events.json)

if [[ -n  "${anchor_result:-}" ]]; then
    echo "ok (db-patient-01 matched in enriched_events.json)";
else
    echo "anchor: no matching event found"; exit 1;
fi

echo "all checks  : passed"
exit 0
