#!/bin/bash
# 8-triage_correlation.sh – merge related alerts into incidents

set -euo pipefail

HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}

QUEUE="enriched_queue.json"
OUTPUT_FILE="tickets/batch6_incidents.json"

mkdir -p "$(dirname "$OUTPUT_FILE")"

python3 - "$QUEUE" "$OUTPUT_FILE" <<'PY'
import json, pathlib, sys
from collections import defaultdict

queue_path = pathlib.Path(sys.argv[1])

with open(queue_path) as f:
    alerts = json.load(f)

# Build index by hostname with timestamps sorted
host_to_alerts = defaultdict(list)
for a in alerts:
    host = a["event_summary"]["hostname"]
    ts   = a["event_summary"]["timestamp"]
    host_to_alerts[host].append((ts, a))

incidents=[]
regrouped=0

# Helper: convert ISO string to epoch
def epoch(ts):
    import datetime
    return int(datetime.datetime.fromisoformat(ts.replace('Z','+00:00')).timestamp())

for host, lst in host_to_alerts.items():
    # sort by timestamp
    lst.sort(key=lambda x: x[0])
    i=0
    while i < len(lst):
        cur_ts = epoch(lst[i][0])
        group=[lst[i][1]]
        j=i+1
        while j< len(lst) and epoch(lst[j][0]) - cur_ts <= 600:
            group.append(lst[j][1])
            j+=1

        if len(group)>=2:
            regrouped += len(group)-1   # those added beyond the first are grouped
            start = group[0]["event_summary"]["timestamp"]
            end   = group[-1]["event_summary"]["timestamp"]
            priority_scores=[a.get("priority_score",0) for a in group]
            max_prio=max(priority_scores)
            high_conf = len(group)>=3
            confidence = "high_confidence" if high_conf else "medium_confidence"
            # Determine classification
            tp_any= any(a.get("classification")=="true_positive" for a in group)
            if tp_any:
                classification="true_positive"
            else:
                classification="false_positive"  # but evaluate fresh by priority (not used further)

            techs=set()
            for a in group:
                techs.update(a.get("attack_techniques",[]))
            asset_crit = group[0]["asset"].get("criticality","low").lower()
            if high_conf and asset_crit in ("critical","high"):
                action="escalate_tier2"
            else:
                action="monitor"

            ticket_id=f"incident_{host}_{start}"
            inc={
                "ticket_id": ticket_id,
                "classification": classification,
                "contributing_alerts":[a["alert_id"] for a in group],
                "incident_window":{"start":start,"end":end},
                "attack_techniques":sorted(techs),
                "recommended_action":action
            }
            incidents.append(inc)

            # mark individual alerts as grouped
            for a in group:
                a["grouped"]=True

        i=j if j>i else i+1  # move forward

# Write incident tickets
with open(sys.argv[2], "w", encoding="utf-8") as f:
    json.dump(incidents, f, indent=2)

print("batch 6 correlated incidents")
for inc in incidents:
    alert_count=len(inc["contributing_alerts"])
    print(f"  {inc['ticket_id']}  alerts={alert_count}  {inc['recommended_action']}")
print(f"\nincidents assembled      : {len(incidents)}")
print(f"alerts regrouped         : {regrouped}")
print(sys.argv[2])
PY
