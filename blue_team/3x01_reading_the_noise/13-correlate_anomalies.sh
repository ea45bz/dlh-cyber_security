#!/bin/bash
# 13-correlate_anomalies.sh – merge single‑source anomaly feeds into high‑confidence findings

HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}
AUTH=$HANDOFF_DIR/anomalies_auth.json
PROC=$HANDOFF_DIR/anomalies_process.json
OUT=$HANDOFF_DIR/correlated_anomalies.json

CORR_WINDOW=${CORR_WINDOW:-300}   # seconds – default 5 min

# --------------------------------------------------------------------------- #
# Verify required files
for f in "$AUTH" "$PROC"; do [[ -f $f ]] || { echo "Missing $f"; exit 1; }; done

python3 - "$AUTH" "$PROC" "$CORR_WINDOW" <<'PY'
import json, sys, os, hashlib
from datetime import datetime, timedelta

def load_json(f):
    with open(f,'r',encoding='utf-8') as fh:
      return json.load(fh)

# --------------------------------------------------------------------------- #
auth = load_json(sys.argv[1])
proc = load_json(sys.argv[2])
CORR_WINDOW_SEC=int(sys.argv[3])


# Attach source tags and give each anomaly a deterministic id
all_anoms=[]
def add_source(lst,src):
    global all_anoms
    for i,r in enumerate(lst):
        r['source']=src
        # deterministic id: <src>-<idx>
        r['id'] = f"{src}-{i}"
        all_anoms.append(r)

add_source(auth,'auth')
add_source(proc,'process')

print(f"single-source anomalies  : {len(all_anoms)}")

# --------------------------------------------------------------------------- #
# Helper: parse ISO‑8601 UTC string
def ts_from_str(s):
    return datetime.strptime(s,"%Y-%m-%dT%H:%M:%SZ")


# Group by host, sort each list by timestamp
by_host={}
for a in all_anoms:
    h=a.get('hostname','unknown')
    ts=ts_from_str(a['timestamp'])
    a['_dt']=ts          # keep parsed dt for later
    by_host.setdefault(h,[]).append(a)

# --------------------------------------------------------------------------- #
def group_by_window(ev_list):
    """Return list of non‑overlapping clusters where span <= window."""
    ev_list.sort(key=lambda x:x['_dt'])
    groups=[]
    i=0
    n=len(ev_list)
    while i<n:
        j=i+1
        while j<n and (ev_list[j]['_dt']-ev_list[i]['_dt']).total_seconds() <= CORR_WINDOW_SEC:
            j+=1
        if j-i>=2:               # at least two anomalies
            groups.append(ev_list[i:j])
            i=j                   # skip to after cluster
        else:
            i+=1
    return groups

correlated=[]
multi_host=0
max_score=0

for host,evs in by_host.items():
    clusters = group_by_window(evs)
    for cl in clusters:
        window_start=min(e['_dt'] for e in cl)
        window_end=max(e['_dt'] for e in cl)

        sources=set(e['source'] for e in cl)
        types=set(e.get('anomaly_type') or '' for e in cl)
        refs=[e['id'] for e in cl]

        # deterministic correlation id: hash of host+window_start+window_end
        key=f"{host}_{window_start.isoformat()}_{window_end.isoformat()}"
        corr_id=hashlib.sha256(key.encode()).hexdigest()[:8]

        score = len(sources) + len(types) + 1   # asset multiplier default 1

        correlated.append({
            "correlation_id":corr_id,
            "host":host,
            "window_start":window_start.strftime("%Y-%m-%dT%H:%M:%SZ"),
            "window_end"  :window_end.strftime("%Y-%m-%dT%H:%M:%SZ"),
            "sources_involved":sorted(sources),
            "anomaly_types":sorted(types),
            "member_refs":refs,
            "score":score
        })

        max_score=max(max_score,score)

    if len(clusters)>0 and len(by_host)>1:
        multi_host+=len(clusters)  # counting clusters that appear in hosts with others

# --------------------------------------------------------------------------- #
# Write output
with open("$OUT",'w',encoding='utf-8') as fh:
    json.dump(correlated,fh,indent=2)

print(f"correlated findings      : {len(correlated)}")
print(f"multi-host findings      : {multi_host}")
print(f"max score                : {max_score}")
print("correlated_anomalies.json written")
PY
