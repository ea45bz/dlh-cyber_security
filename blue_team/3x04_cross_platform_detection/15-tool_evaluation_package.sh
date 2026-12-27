
#!/bin/bash
# 15-tool_evaluation_package.sh
#
# Builds the tool_evaluation/ bundle with a locked layout and a MANIFEST.json.
# Fails if any required file is missing or empty.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$SCRIPT_DIR"
OUTPUT_DIR="$BASE_DIR/tool_evaluation"

# ------------------------------------------------------------------
# Helper functions
# ------------------------------------------------------------------
die() { echo "ERROR: $*" >&2; exit 1; }

check_file() {
    local f=$1
    if [[ ! -f "$f" ]]; then
        die "Required file not found: $f"
    fi
    if [[ ! -s "$f" ]]; then
        die "File is empty: $f"
    fi
}

hash_sha256() {
    local f=$1
    shasum -a 256 "$f" | awk '{print $1}'
}

size_of() {
    stat -f%z "$1"
}

# ------------------------------------------------------------------
# List of required files (relative to BASE_DIR)
# ------------------------------------------------------------------
REQUIRED_FILES=(
    # findings
    "findings/anchor_cli.json"
    "findings/anchor_export.json"
    "findings/scenario_a_cli.json"
    "findings/scenario_a_export.json"
    "findings/scenario_b_cli.json"
    "findings/scenario_b_export.json"
    "findings/scenario_c_cli.json"
    "findings/scenario_c_export.json"

    # rules/wazuh
    "rules/wazuh/001_ssh_brute_force.xml"
    "rules/wazuh/003_interpreter_abuse.xml"
    "rules/wazuh/010_credential_theft_chain.xml"
    "rules/wazuh/translation_report.json"

    # comparison/questions
    "comparison/questions/q1.yml"
    "comparison/questions/q2.yml"
    "comparison/questions/q3.yml"
    "comparison/questions/q4.yml"

    # comparison
    "comparison/query_comparison.json"
    "comparison/tradeoff_table.json"
    "comparison/tradeoff_table.md"
    "comparison/workflow_comparison.json"

    # playbook
    "playbook/tool_agnostic_playbook.md"

    # brief
    "brief/vendor_brief.md"

    # workspace
    "workspace/workspace_init.json"

    # runtime scripts 0-13
    "runtime/0-tool_check.sh"
    "runtime/1-wazuh_workspace.sh"
    "runtime/2-cli_anchor.sh"
    "runtime/3-export_anchor.sh"
    "runtime/4-baseline_auth.sh"
    "runtime/5-baseline_process.sh"
    "runtime/6-triage_ambiguous_auth.sh"
    "runtime/7-triage_ambiguous_proc_net.sh"
    "runtime/8-export_scenario_b.sh"
    "runtime/9-export_scenario_c.sh"
    "runtime/10-fp_baseline.sh"
    "runtime/11-anomalies_process.sh"
    "runtime/12-tradeoff_analysis.sh"

    # Note: 13-workflow_comparison is already in comparison dir
)

# ------------------------------------------------------------------
# Validate all required files exist and are non‑empty
# ------------------------------------------------------------------
for f in "${REQUIRED_FILES[@]}"; do
    check_file "$BASE_DIR/$f"
done

# ------------------------------------------------------------------
# Create output directories
# ------------------------------------------------------------------
rm -rf "$OUTPUT_DIR" && mkdir -p "$OUTPUT_DIR"

# ------------------------------------------------------------------
# Copy files preserving structure
# ------------------------------------------------------------------
copy_section() {
    local src_dir=$1 dest_subdir=$2
    local count=0
    for file in "$BASE_DIR/$src_dir/"*; do
        [[ -f $file ]] || continue
        mkdir -p "$OUTPUT_DIR/${dest_subdir}"
        cp --preserve=timestamps "$file" "$OUTPUT_DIR/${dest_subdir}/"
        ((count++))
    done
    echo "copying ${src_dir} ... $count files"
}

copy_section "findings"          "findings"
copy_section "rules/wazuh"       "rules/wazuh"
copy_section "comparison/questions" "comparison/questions"
copy_section "comparison"         "comparison"  # all comparison files
copy_section "playbook"           "playbook"
copy_section "brief"              "brief"
copy_section "workspace"          "workspace"

# Copy runtime scripts (0-13)
runtime_files=( "${BASE_DIR}/runtime/0-tool_check.sh" \
                "${BASE_DIR}/runtime/1-wazuh_workspace.sh" \
                "${BASE_DIR}/runtime/2-cli_anchor.sh" \
                "${BASE_DIR}/runtime/3-export_anchor.sh" \
                "${BASE_DIR}/runtime/4-baseline_auth.sh" \
                "${BASE_DIR}/runtime/5-baseline_process.sh" \
                "${BASE_DIR}/runtime/6-triage_ambiguous_auth.sh" \
                "${BASE_DIR}/runtime/7-triage_ambiguous_proc_net.sh" \
                "${BASE_DIR}/runtime/8-export_scenario_b.sh" \
                "${BASE_DIR}/runtime/9-export_scenario_c.sh" \
                "${BASE_DIR}/runtime/10-fp_baseline.sh" \
                "${BASE_DIR}/runtime/11-anomalies_process.sh" \
                "${BASE_DIR}/runtime/12-tradeoff_analysis.sh" )
cnt=0
for f in "${runtime_files[@]}"; do
    cp --preserve=timestamps "$f" "$OUTPUT_DIR/runtime/"
    ((cnt++))
done
echo "copying runtime ... $cnt files"

# ------------------------------------------------------------------
# Generate MANIFEST.json
# ------------------------------------------------------------------
manifest_file="$OUTPUT_DIR/MANIFEST.json"
> "$manifest_file"
total_entries=0

add_to_manifest() {
    local rel_path=$1
    local abs_path="$BASE_DIR/$rel_path"
    local sz=$(size_of "$abs_path")
    local sha=$(hash_sha256 "$abs_path")
    printf '{"path":"%s","size":%d,"sha256":"%s"}\n' "$rel_path" "$sz" "$sha" >> "$manifest_file.tmp"
}

# Re‑create manifest from scratch
echo '[' > "$manifest_file.tmp"

for f in "${REQUIRED_FILES[@]}"; do
    add_to_manifest "$f"
    ((total_entries++))
done

# Add runtime scripts
for f in "${runtime_files[@]}"; do
    rel=${f#$BASE_DIR/}
    add_to_manifest "$rel"
    ((total_entries++))
done

# Remove trailing comma and close array
sed -i '$ s/,$//' "$manifest_file.tmp"
echo ']' >> "$manifest_file.tmp"

mv "$manifest_file.tmp" "$manifest_file"

echo "MANIFEST.json      : $total_entries entries"

# ------------------------------------------------------------------
# Sanity check – recompute hashes to confirm integrity
# ------------------------------------------------------------------
for f in "${REQUIRED_FILES[@]}"; do
    local hash1=$(hash_sha256 "$BASE_DIR/$f")
    # Find matching entry in manifest
    local hash2=$(grep -A1 "\"path\": \"$f\"" "$manifest_file" | grep '"sha256"' | awk -F\" '{print $4}')
    if [[ "$hash1" != "$hash2" ]]; then
        die "Hash mismatch for $f"
    fi
done

echo "sanity check       : ok"
echo "tool_evaluation/ ready"
