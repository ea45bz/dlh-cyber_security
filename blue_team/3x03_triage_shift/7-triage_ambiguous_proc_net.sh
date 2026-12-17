#!/bin/bash
# 7-triage_ambiguous_proc_net.sh – generate tickets for ambiguous process/network alerts

set -euo pipefail

HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}
BASELINE_PKG=${BASELINE_PKG:-"$HOME/3x01_package/baselines"}
ASSETS_DIR=${ASSETS_DIR:-"$HOME/3x03_assets"}

QUEUE="enriched_queue.json"
EVENTS_PATH="$HANDOFF_DIR/data/enriched_events.json"
IOC_CTX_JSON="$ASSETS_DIR/ioc_context.json"

OUTPUT_FILE="tickets/batch5_proc_net.json"
TICKETS_DIR="tickets"

# Create tickets dir if missing
mkdir -p "$TICKETS_DIR"

python3 - "$QUEUE" "$EVENTS_PATH" "$IOC_CTX_JSON" "$TICKETS_DIR" "$OUTPUT_FILE" <<'PY'
import json
import pathlib
import sys
from collections import defaultdict

queue_path = pathlib.Path(sys.argv[1])
events_path = pathlib.Path(sys.argv[2])
ioc_ctx_path = pathlib.Path(sys.argv[3])
ticket_path = pathlib.Path(sys.argv[4])

with open(queue_path) as f:
    alerts = json.load(f)
events = []
with open(events_path) as f:
    for line in f:
        events.append(json.loads(line))
with open(ioc_ctx_path) as f:
    ioc_entries = json.loads(f.read())

# Load handled refs set from tickets
handled_refs_set = []
for ticket_file in ticket_path.iterdir():
    with open(ticket_file) as f:
        tickets = json.load(f)
        for ticket in tickets:
            handled_refs_set.append(ticket["ticket_id"])


def find_event(event_ref):
    return events[int(event_ref) - 1]


tickets = []
summary = []

for alert in alerts:
    ref = str(alert["event_ref"])
    if ref in handled_refs_set:
        continue
    category = alert.get("rule_category")
    asset = alert.get("asset", {})
    crit = asset.get("criticality", "low").lower()
    host = alert["event_summary"]["hostname"]

    # baseline profile for this host
    baseline_profile = alert.get("baseline_host_profile", {})

    if category == "process":
        event_rec = find_event(ref)
        proc_name = event_rec.get("process_name")
        parent = event_rec.get("parent_process_name")
        cmd_line = event_rec.get("command_line", "")
        # For process alerts we treat the 'process' field itself as the target
        targets = [proc_name]
    else:  # network category
        event_rec = find_event(ref)
        dst_ip = event_rec.get("dst_ip")
        dst_host = event_rec.get("hostname") or ""
        dst_port = str(event_rec.get("dst_port", ""))
        targets = [dst_ip, dst_host]

    ioc_hits = []
    for t in targets:
        if not t:
            continue
        for hit in ioc_entries["indicators"].get(t, {}):
            ioc_hits.append(hit)

    # Decision tree
    action = None
    classification = None
    fp_reason = None
    justification = None

    malicious_hit = any(h.get("reputation") == "malicious" for h in ioc_hits)
    suspicious_hits = [h for h in ioc_hits if h.get("reputation") == "suspicious"]

    baseline_deviation = False
    # check if any category in baseline_profile differs from event_rec (simple compare)
    for cat, val in baseline_profile.items():
        if isinstance(val, dict):
            ev_val = find_event(ref).get(cat, {})
            if ev_val and ev_val != val:
                baseline_deviation = True
                break
        else:
            ev_val = find_event(ref).get(cat)
            if ev_val and ev_val != val:
                baseline_deviation = True
                break

    # 1. malicious IOC
    if malicious_hit:
        classification = "true_positive"
        action = "escalate_tier2"
        justification = "Malicious IOC hit detected."
    # 2. suspicious with high/critical asset
    elif suspicious_hits and crit in ("critical", "high"):
        classification = "true_positive"
        action = "monitor"
        justification = "Suspicious IOC on critical/high asset."
    # 3. suspicious but baseline known elsewhere
    elif suspicious_hits and crit in ("medium", "low") and not baseline_deviation:
        classification = "false_positive"
        action = "tune_rule"
        fp_reason = "suspicious_but_baseline_known_elsewhere"
        justification = "Suspicious IOC, but host appears in baseline for other host."
    # 4. clean IOC with no deviation
    elif (
        all(h.get("reputation") == "clean" for h in ioc_hits) and not baseline_deviation
    ):
        classification = "false_positive"
        action = "tune_rule"
        fp_reason = "clean_ioc_no_deviation"
        justification = "Clean IOC and no baseline deviation."
    else:
        classification = "true_positive"
        action = "monitor"
        justification = (
            "Ambiguous state: checked asset criticality, IOC reputation, "
            "baseline deviation."
        )

    ticket = {
        "ticket_id": f"alert_{int(ref):05d}",
        "classification": classification,
        "recommended_action": action,
        "justification": justification,
        "event_ref": [ref],
    }
    if fp_reason:
        ticket["fp_reason"] = fp_reason

    tickets.append(ticket)
    summary.append((ref, alert.get("rule_id"), classification, action))

# Output
with open(sys.argv[5], "w", encoding="utf-8") as f:
    json.dump(tickets, f, indent=2)

print("batch 5 ambiguous process and network")
for ref, rid, c, a in summary:
    print(f"  {ref:<10} {rid:<30} {c:<15} {a}")
print(f"\nbatch size               : {len(tickets)}")
print("tickets written          : ", len(tickets))
print(sys.argv[5])
PY
