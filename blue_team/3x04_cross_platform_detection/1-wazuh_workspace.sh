#!/usr/bin/env bash
# 1-wazuh_workspace.sh – validate Wazuh export artefacts and create a workspace record

set -euo pipefail

ASSETS_DIR=${ASSETS_DIR:-"$HOME/3x04_assets"}

INDEX_META="$ASSETS_DIR/wazuh_exports/index_metadata.json"
FIELD_MAP="$ASSETS_DIR/wazuh_exports/field_mapping.json"
CRED_FILE="$ASSETS_DIR/dashboard_credentials.json"

WORKSPACE_OUT="workspace/workspace_init.json"
mkdir -p "$(dirname "$WORKSPACE_OUT")"

# ---------- read index metadata ------------------------------------------
index_name=$(jq -r '.source_index' "$INDEX_META")
total_docs=$(jq -r '.total_documents' "$INDEX_META" | tr -d ',')
earliest=$(jq -r '.time_range.earliest' "$INDEX_META")
latest=$(jq -r '.time_range.latest'   "$INDEX_META")

# ---------- print summary -----------------------------------------------
printf "\nmode          : wazuh_export (no live dashboard required)\n"
printf "index         : %s\n" "$index_name"
printf "documents     : %'d\n" $total_docs
printf "time range    : %s to %s\n" "$earliest" "$latest"
# ---------- read credentials ---------------------------------------------
username=$(jq -r '.username' "$CRED_FILE")
echo "credentials   : $username (from dashboard_credentials.json)"

# ---------- read field mapping -------------------------------------------
mapping_count=$(jq -c '.mappings | .[]| .normalized' "$FIELD_MAP" | sort | uniq|wc -l)
echo "field mapping : loaded $mapping_count mappings)"

for key in "asset" "dst_ip" "event_category" "event_id" "hostname" "protocol" "severity" "source_origin" "src_ip" "timestamp";
 do
    val=$(jq -r --arg arg $key '.mappings | .[] | select(.normalized==$arg)|.wazuh' "$FIELD_MAP")
    printf "  %-10s -> %s\n" "$key" "$val"
done


# ---------- verify required export files -----------------------------------
required=(
    field_mapping.json index_metadata.json
)
missing=false
for f in "${required[@]}"; do
    for file in "$ASSETS_DIR/wazuh_exports/$f"; do
        if [[ ! -e $file ]]; then
            echo "missing export: $file"
            missing=true
        fi
    done
done

if $missing; then exit 1; fi
echo "export files  : all present ($(ls -1 "$ASSETS_DIR/wazuh_exports" | wc -l) files verified)"




# ---------- write workspace init ------------------------------------------
cat >"$WORKSPACE_OUT" <<JSON
{
  "mode": "wazuh_export",
  "source_index": "$index_name",
  "total_documents": $total_docs,
  "time_range": {
    "earliest": "$earliest",
    "latest": "$latest"
  },
  "export_files_verified": true,
  "field_mapping_loaded": true,
  "initialized_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}
JSON

echo "workspace_init.json written"
