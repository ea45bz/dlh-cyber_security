#!/bin/bash
# 3-triage_clearcut_tp.sh – automatically generate Tier‑2 escalation tickets for clear‑cut TP alerts

set -euo pipefail

ENRICHED_Q="enriched_queue.json"
OUTPUT_FILE="tickets/batch1_clearcut_tp.json"

mkdir -p "$(dirname "$OUTPUT_FILE")"

# --------------------------------------------------------------------------- #
# Python helper does the heavy lifting
python3 - "$ENRICHED_Q" "$OUTPUT_FILE" <<'PY'
import json, pathlib, sys

enq_path = pathlib.Path(sys.argv[1])
out_path  = pathlib.Path(sys.argv[2])

with open(enq_path) as f:
    alerts = json.load(f)

tickets = []

for alert in alerts:
    # Predicate 1: priority_band == critical
    if alert.get("priority_band") != "critical":
        continue

    # Predicate 2: at least one malicious IOC hit
    ioc_hits = [h for h in alert.get("ioc_hits", []) if h.get("reputation") == "malicious"]
    if not ioc_hits:
        continue

    # Predicate 3: baseline violation – compare each category field that exists both in
    #   baseline_host_profile and the event_record
    violated_fields = []
    host_prof = alert.get("baseline_host_profile", {})
    ev_rec = alert.get("event_record", {})

    for cat, prof_val in host_prof.items():
        if cat not in ev_rec:
            continue
        # for simplicity: if values differ (string or numeric) we flag a violation
        if isinstance(prof_val, dict):
            for k,v in prof_val.items():
                if ev_rec.get(cat, {}).get(k) != v:
                    violated_fields.append(f"{cat}.{k}")
        else:
            if ev_rec.get(cat) != prof_val:
                violated_fields.append(cat)

    if not violated_fields:
        continue

    # Build ticket
    ticket = {
        "ticket_id": f"alert_{alert['event_ref']:05d}",
        "classification": "true_positive",
        "recommended_action": "escalate_tier2",
        "justification": (
            f"IoC: {', '.join(set(h.get('ip_or_domain') for h in ioc_hits))} "
            f"violated baseline fields: {', '.join(violated_fields)}"
        ),
        "evidence_refs": [alert["event_ref"]]
    }
    # Add any correlation primitives if present
    if alert.get("correlation_info"):
        ticket["evidence_refs"].extend(alert["correlation_info"])

    tickets.append(ticket)

# Write output JSON
with open(out_path, "w", encoding="utf-8") as f:
    json.dump(tickets, f, indent=2)

# Summary table
print("batch 1 clear-cut true positives")
for t in tickets:
    ev = t["ticket_id"]
    rule = next(a["rule_title"] for a in alerts if a["alert_id"] == ev.replace('alert_',''))
    host = next(a["event_summary"]["hostname"] for a in alerts if a["alert_id"] == ev.replace('alert_',''))
    ioc_type = "malicious"
    print(f"  {ev:<10} {rule:<25} {host:<15} {ioc_type:<9} ESCALATE")

print(f"\nbatch size               : {len(tickets)}")
print("tickets written          : ", len(tickets))
print(out_path)
PY
