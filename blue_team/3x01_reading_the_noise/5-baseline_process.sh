#!/bin/bash
# 5-baseline_process.sh – build a per‑host process baseline

HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}
INFILE=$HANDOFF_DIR/labeled_events.json
OUTFILE=$HANDOFF_DIR/baseline_process.json

BASELINE_DAYS=${BASELINE_DAYS:-7}   # default window length

python3 - "$INFILE" "$OUTFILE" "$BASELINE_DAYS" <<'PY'
import json, sys, os
from datetime import datetime, timedelta
from collections import defaultdict, Counter


INFILE = sys.argv[1]
OUTFILE = sys.argv[2]
BASELINE_DAYS = int(sys.argv[3])

# --------------------------------------------------------------------------- #
def iso_to_dt(ts):
    return datetime.strptime(ts,"%Y-%m-%dT%H:%M:%SZ")

# --------------------------------------------------------------------------- #
# 1. Load events
events=[]
with open(INFILE,'r',encoding='utf-8') as f:
    for l in f:
        if not l.strip(): continue
        try: e=json.loads(l)
        except Exception: continue
        events.append(e)

if not events:
    print("No events", file=sys.stderr); sys.exit(1)

# 2. Baseline window
ts_list=[iso_to_dt(e['timestamp']) for e in events]
start=min(ts_list)
end=start+timedelta(days=BASELINE_DAYS)
print(f"baseline window : {start.strftime('%Y-%m-%dT%H:%M:%SZ')} -> "
      f"{end.strftime('%Y-%m-%dT%H:%M:%SZ')}")

window_events=[e for e in events if start <= iso_to_dt(e['timestamp']) < end]
print(f"processes indexed by host: {len(set(e.get('hostname') for e in window_events))}")

# --------------------------------------------------------------------------- #
# 3. Per‑host process stats
per_host=defaultdict(lambda:{'total':0,'first':None,'last':None,'users':set()})
for e in window_events:
    if e.get('canonical_label') not in ('process_start','child_process_spawn'):
        continue
    pname=e.get('process_name')
    if not pname: continue
    h=e.get('hostname')
    t=iso_to_dt(e['timestamp'])
    u=e.get('user')
    host_stats=per_host[h]
    host_stats['total']+=1
    if host_stats['first'] is None or t<host_stats['first']:
        host_stats['first']=t
    if host_stats['last'] is None or t>host_stats['last']:
        host_stats['last']=t
    if u: host_stats['users'].add(u)

# Convert datetimes back to strings and sets to lists for JSON
for h,stats in per_host.items():
    stats['first']=stats['first'].strftime('%Y-%m-%dT%H:%M:%SZ') if stats['first'] else None
    stats['last']=stats['last'].strftime('%Y-%m-%dT%H:%M:%SZ')  if stats['last'] else None
    stats['users']=sorted(stats['users'])

# --------------------------------------------------------------------------- #
# 4. Global top 50 processes
global_counter=Counter()
for e in window_events:
    if e.get('canonical_label') not in ('process_start','child_process_spawn'): continue
    pname=e.get('process_name')
    if pname: global_counter[pname]+=1

global_top=[{'process':n,'executions':c} for n,c in global_counter.most_common(50)]

# --------------------------------------------------------------------------- #
# 5. Rare processes – only one host or <5 executions total
rare=[]
for pname, cnt in global_counter.items():
    if cnt<5:
        rare.append(pname)
        continue
    # count unique hosts that executed it
    hosts={e['hostname'] for e in window_events
           if e.get('canonical_label')!='child_process_spawn' and e.get('process_name')==pname}
    if len(hosts)==1:
        rare.append(pname)

print(f"rare processes        : {len(rare)}")

# --------------------------------------------------------------------------- #
# 6. Parent -> child pairs per host
parent_child=defaultdict(set)
for e in window_events:
    if e.get('canonical_label')!='child_process_spawn':
        continue
    h=e.get('hostname')
    parent=e.get('parent_process_name')
    child=e.get('process_name')
    if parent and child:
        parent_child[h].add((parent,child))

print(f"parent->child pairs   : {sum(len(v) for v in parent_child.values())}")

# --------------------------------------------------------------------------- #
output={
    "window":{"start":start.strftime('%Y-%m-%dT%H:%M:%SZ'),
              "end":end.strftime('%Y-%m-%dT%H:%M:%SZ')},
    "per_host":{h:stats for h,stats in per_host.items()},
    "global_top":global_top,
    "rare_processes":sorted(rare),
    "parent_child_pairs":{h:[{'parent':p,'child':c} for p,c in pairs]
                          for h,pairs in parent_child.items()}
}

with open(OUTFILE,'w',encoding='utf-8') as f:
    json.dump(output,f,indent=2)

print(f"baseline_process.json written")
PY
