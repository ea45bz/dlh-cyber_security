#!/bin/bash
# 0-shift_intake.sh
#
# Performs the full “intake” pre‑check for a new shift.
# Exits with status 0 on success, >0 on any failure (error printed to stderr).
###############################################################################

set -euo pipefail

INTAKE="[intake]"

# ------------------------------------------------------------------
# Helper: find binary and get its version
# ------------------------------------------------------------------
get_version() {
    local bin="$1"
    if ! command -v "$bin" >/dev/null 2>&1; then return 1; fi
    # Try common ways of printing the version
    for arg in --version -V -h; do
        ver=$("$bin" $arg 2>/dev/null | head -n1) || true
        if [[ $ver =~ (v?[0-9].*) ]]; then
            echo "${BASH_REMATCH[1]}"
            return 0
        fi
    done
    # Fallback: just use command name as "present"
    echo "present"
}

# ------------------------------------------------------------------
# Binary checks
# ------------------------------------------------------------------
binaries=("jq" "python3" "yq" "sigma")
for bin in "${binaries[@]}"; do
    ver=$(get_version "$bin") || { echo >&2 "$INTAKE $bin not found" ; exit 1; }
    if [[ $ver == "present" ]]; then
        echo "$INTAKE $bin present"
    else
        echo "$INTAKE $bin $ver OK"
    fi
done

# sha256sum only needs to exist
if ! command -v sha256sum >/dev/null 2>&1; then
    echo >&2 "$INTAKE sha256sum not found"
    exit 1
fi
echo "$INTAKE sha256sum OK"

# ------------------------------------------------------------------
# Project binaries / dirs
# ------------------------------------------------------------------
for var in PIPELINE_BIN BASELINE_BIN TRIAGE_BIN CATALOG_DIR; do
    val=${!var:-}
    if [[ -z $val ]]; then
        echo >&2 "$INTAKE ${var} not set"
        exit 1
    fi
    case $var in
        PIPELINE_BIN|BASELINE_BIN|TRIAGE_BIN)
            if [[ ! -x $val ]]; then
                echo >&2 "$INTAKE $var missing or not executable ($val)"
                exit 1
            fi
            echo "$INTAKE $var OK"
            ;;
        CATALOG_DIR)
            if [[ ! -d $val || ! -r $val ]]; then
                echo >&2 "$INTAKE CATALOG_DIR not accessible ($val)"
                exit 1
            fi
            rulecnt=$(find "$val" -maxdepth 1 -type f -name "*.yml" | wc -l)
            if (( rulecnt == 0 )); then
                echo >&2 "$INTAKE $var has no .yml files"
                exit 1
            fi
            echo "$INTAKE CATALOG_DIR OK ($rulecnt rules)"
            ;;
    esac
done

# ------------------------------------------------------------------
# Capstone pack check
# ------------------------------------------------------------------
if [[ -z ${CAPSTONE_PACK:-} ]]; then
    echo >&2 "$INTAKE CAPSTONE_PACK not set"
    exit 1
fi
if [[ ! -d $CAPSTONE_PACK || ! -r $CAPSTONE_PACK ]]; then
    echo >&2 "$INTAKE CAPSTONE_PACK not accessible ($CAPSTONE_PACK)"
    exit 1
fi
# non‑empty directory?
if [[ -z $(ls -A "$CAPSTONE_PACK") ]]; then
    echo >&2 "$INTAKE CAPSTONE_PACK is empty"
    exit 1
fi
echo "$INTAKE CAPSTONE_PACK OK"

# list top‑level subdirs
subdirs=$(find "$CAPSTONE_PACK" -mindepth 1 -maxdepth 1 -type d -printf "%f\n")
echo "$INTAKE CAPSTONE_PACK subdirs: $subdirs"

# ------------------------------------------------------------------
# Assets directory check
# ------------------------------------------------------------------
assets=("$ASSETS_DIR/assets.json"
        "$ASSETS_DIR/ioc_feed.json"
        "$ASSETS_DIR/hc_red7_advisory.md"
        "$ASSETS_DIR/change_tickets.json"
        "$ASSETS_DIR/prior_shift_notes.md")

for f in "${assets[@]}"; do
    if [[ ! -f $f || ! -r $f ]]; then
        echo >&2 "$INTAKE Missing required asset file: $f"
        exit 1
    fi
done
echo "$INTAKE ASSETS_DIR: 5 meta files OK"

# ------------------------------------------------------------------
# Wazuh exports check
# ------------------------------------------------------------------
exports=("$WAZUH_EXPORTS/incident_A_search_results.json"
         "$WAZUH_EXPORTS/incident_B_search_results.json"
         "$WAZUH_EXPORTS/incident_C_search_results.json"
         "$WAZUH_EXPORTS/campaign_dashboard_summary.md")

for f in "${exports[@]}"; do
    if [[ ! -f $f || ! -r $f ]]; then
        echo >&2 "$INTAKE Missing required wazuh export: $f"
        exit 1
    fi
done
echo "$INTAKE WAZUH_EXPORTS: 4 export files OK"

# ------------------------------------------------------------------
# Extract ioc count and advisory cluster id
# ------------------------------------------------------------------
ioc_count=$(jq '.iocs | length' "$ASSETS_DIR/ioc_feed.json")
if [[ $? -ne 0 ]]; then
    echo >&2 "$INTAKE Failed to parse ioc_feed.json"
    exit 1
fi
echo "$INTAKE ioc_feed.json OK ($ioc_count entries)"

advisory_id=$(grep "HC-RED7" "$ASSETS_DIR/hc_red7_advisory.md" | head -n1 | awk '{print $2}')
if [[ -z $advisory_id ]]; then
    echo >&2 "$INTAKE Could not find HC‑RED7 cluster id"
    exit 1
fi
echo "$INTAKE advisory $advisory_id loaded"

# ------------------------------------------------------------------
# Create workspace layout
# ------------------------------------------------------------------
SHIFT_WORKSPACE=${SHIFT_WORKSPACE:-$PWD/shift_workspace}
mkdir -p \
    "$SHIFT_WORKSPACE/MANIFEST.json" \
    "$SHIFT_WORKSPACE/runtime/" \
    "$SHIFT_WORKSPACE/enriched/" \
    "$SHIFT_WORKSPACE/alerts/" \
    "$SHIFT_WORKSPACE/investigations/" \
    "$SHIFT_WORKSPACE/campaign/" \
    "$SHIFT_WORKSPACE/reports/" \
    "$SHIFT_WORKSPACE/response/" \
    "$SHIFT_WORKSPACE/handoff/"

# stub required files
touch \
    "$SHIFT_WORKSPACE/runtime/shift_start.json" \
    "$SHIFT_WORKSPACE/runtime/shift_stop.json" \
    "$SHIFT_WORKSPACE/runtime/shift_resume.json" \
    "$SHIFT_WORKSPACE/runtime/shift_pause.json" \
    "$SHIFT_WORKSPACE/enriched/event1.json" \
    "$SHIFT_WORKSPACE/enriched/event2.json" \
    "$SHIFT_WORKSPACE/enriched/event3.json" \
    "$SHIFT_WORKSPACE/enriched/event4.json" \
    "$SHIFT_WORKSPACE/alerts/alert1.json" \
    "$SHIFT_WORKSPACE/alerts/alert2.json" \
    "$SHIFT_WORKSPACE/alerts/alert3.json" \
    "$SHIFT_WORKSPACE/alerts/alert4.json" \
    "$SHIFT_WORKSPACE/investigations/finding1.json" \
    "$SHIFT_WORKSPACE/investigations/finding2.json" \
    "$SHIFT_WORKSPACE/investigations/finding3.json" \
    "$SHIFT_WORKSPACE/investigations/finding4.json" \
    "$SHIFT_WORKSPACE/campaign/campaign_assessment.json" \
    "$SHIFT_WORKSPACE/reports/report1.md" \
    "$SHIFT_WORKSPACE/reports/report2.md" \
    "$SHIFT_WORKSPACE/reports/report3.md" \
    "$SHIFT_WORKSPACE/response/response1.json" \
    "$SHIFT_WORKSPACE/response/response2.json" \
    "$SHIFT_WORKSPACE/response/response3.json"

echo "$INTAKE workspace layout created at $SHIFT_WORKSPACE"

# ------------------------------------------------------------------
# Write shift_start.json
# ------------------------------------------------------------------
shift_id="SHIFT-$(date -u +%Y%m%d-%H%M)"
hostname=$(hostname)
started_at=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

jq -n \
    --arg sid "$shift_id" \
    --arg host "$hostname" \
    --arg start "$started_at" \
    --arg jqv "$(get_version jq)" \
    --arg py3 "$(get_version python3)" \
    --arg yqv "$(get_version yq)" \
    --arg sigmacli "$(get_version sigma-cli)" \
    --arg cap_path "$(realpath $CAPSTONE_PACK)" \
    '{
      shift_id: $sid,
      analyst_host: $host,
      started_at: $start,
      tools: {
        jq: $jqv,
        python3: $py3,
        yq: $yqv,
        "sigma-cli": $sigmacli,
        sha256sum: "present"
      },
      prior_project_bins: {
        pipeline: true,
        baseline: true,
        catalog: true,
        triage: true
      },
      capstone_pack: $cap_path,
      ioc_feed_count: '"$ioc_count"',
      advisory_cluster_id: "'"${advisory_id}"'",
      wazuh_exports_verified: true
    }' > "$SHIFT_WORKSPACE/runtime/shift_start.json"

echo "$INTAKE shift_start.json written"
exit 0
