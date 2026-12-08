#!/usr/bin/env bash
# 0-detection_matrix.sh – generate a decision matrix for each source type

set -euo pipefail

HOME="/mnt/share"
HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}
BASELINE_PKG=${BASELINE_PKG:-"$HOME/3x01_package/baseline_package"}

EVENTS=$HANDOFF_DIR/data/enriched_events.json
SCHEMA=$HANDOFF_DIR/schema/event_schema.json

MATRIX=$HANDOFF_DIR/detection_matrix.json

# --------------------------------------------------------------------------- #
python3 - "$EVENTS" "$SCHEMA" "$MATRIX" <<'PY'
import json, sys
from collections import defaultdict, Counter

EVENTS = sys.argv[1]
SCHEMA = sys.argv[2]
MATRIX_OUT = sys.argv[3]

# load schema to know all possible fields
with open(SCHEMA) as f:
    schema_obj = json.load(f)
schema_fields = set(schema_obj.get('fields',[]))

# data structures per source_type
counts = Counter()
field_present_counts = defaultdict(lambda:Counter())
distinct_values = defaultdict(lambda:defaultdict(set))
numeric_fields_global = set()

# process the NDJSON stream once
with open(EVENTS) as f:
    for line in f:
        if not line.strip(): continue
        rec=json.loads(line)
        src=rec.get('source_type','unknown')
        counts[src]+=1

        for k,v in rec.items():
            if v is None or (isinstance(v,str) and v.strip()=='' ):
                continue
            field_present_counts[src][k] += 1
            distinct_values[src][k].add(json.dumps(v,sort_keys=True))
            # quick numeric test
            if isinstance(v,(int,float)):
                numeric_fields_global.add(k)

# helper to compute percentages
def perc(n,total): return n/total if total else 0

# mapping of recommended tactics per source (short example list)
tactics_map = {
    'windows':['T1078','T1086','T1055','T1040'],
    'linux'  :['T1078','T1086','T1055','T1040'],
    'suricata': ['T1566','T1190'],
    'firewall'      : ['T1040','T1557'],
    'pcap'     : ['T1040','T1041']
}

matrix_entries=[]

for src,rc in counts.items():
    stable=[]
    high_card=[]
    # stable if present >=95%
    for field,cnt in field_present_counts[src].items():
        if perc(cnt,rc)>=0.95:
            stable.append(field)
    # high cardinality
    for field,vals in distinct_values[src].items():
        if len(vals) > 0.5*rc:
            high_card.append(field)

    supported=[]
    rationale={}

    # signature – need at least one stable field
    if stable:
        supported.append('signature')
        rationale['signature']="Stable fields enable exact pattern matching."

    # anomaly – numeric metric present among stable fields
    num_in_stable = any(f in numeric_fields_global for f in stable)
    if num_in_stable:
        supported.append('anomaly')
        rationale['anomaly']="Numeric metrics allow threshold based anomalies."

    # behavioral – IP/host related fields
    ip_host_related = bool(set(['src_ip','dst_ip','hostname']).intersection(stable))
    if ip_host_related:
        supported.append('behavioral')
        rationale['behavioral']="Sequences of IPs or hosts provide behavioral patterns."

    # correlation – timestamp plus joinable field
    has_time = 'timestamp' in stable
    if has_time and (ip_host_related or 'hostname' in stable):
        supported.append('correlation')
        rationale['correlation']="Common fields allow cross source correlation."

    entry={
        "source_type":src,
        "record_count":rc,
        "stable_fields":sorted(stable),
        "high_cardinality_fields":sorted(high_card),
        "supported_detection_types":supported,
        "rationale":rationale,
        "recommended_attack_tactics":tactics_map.get(src,[])
    }
    matrix_entries.append(entry)

# write JSON
with open(MATRIX_OUT,"w") as f:
    json.dump(matrix_entries,f,indent=2)
PY

# --------------------------------------------------------------------------- #
jq -r '.[] |"\(.source_type)\t\t \(.supported_detection_types|length) types   \(.supported_detection_types)"' $HANDOFF_DIR/detection_matrix.json
echo "$(wc -l < "$HANDOFF_DIR/detection_matrix.json") source types analyzed"
echo "detection_matrix.json written"
