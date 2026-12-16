#!/bin/bash
# 6-triage_ambiguous_auth.sh – create tickets for ambiguous authentication alerts

set -euo pipefail

HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}
BASELINE_PKG=${BASELINE_PKG:-"$HOME/3x01_package/baselines"}

QUEUE="enriched_queue.json"
ENRICHED_EVENTS="$HANDOFF_DIR/data/enriched_events.json"
BASELINE_SUMMARY="$HANDOFF_DIR/baseline_summary.json"

OUTPUT_FILE="tickets/batch4_auth.json"
TICKETS_DIR="tickets"

# Create tickets dir if missing
mkdir -p "$TICKETS_DIR"

python3 - "$QUEUE" "$ENRICHED_EVENTS" "$BASELINE_SUMMARY" "$TICKETS_DIR" "$OUTPUT_FILE" <<'PY'
import json, pathlib, sys
from collections import defaultdict, Counter

queue_path   = pathlib.Path(sys.argv[1])
events_path  = pathlib.Path(sys.argv[2])
baseline_path= pathlib.Path(sys.argv[3])
ticket_path = pathlib.Path(sys.argv[4])
ticket_path = pathlib.Path('tickets')

with open(queue_path) as f:
    alerts = json.load(f)

events = []
with open(events_path) as f:
    for line in f:
        events.append(json.loads(line))
with open(baseline_path) as f:
    baseline = json.load(f)

# Load handled refs set from tickets
handled_refs_set=[]
for ticket_file in ticket_path.iterdir():
  with open(ticket_file) as f:
      tickets = json.load(f)
      for ticket in tickets:
        handled_refs_set.append(ticket["ticket_id"])

# Helpers
max_failures = baseline.get("auth", {}).get("max_failures_1h_window", 0)

# Build per‑user historic login sets from baseline (hostname, src_ip)
user_login_set = defaultdict(set)
for host, data in baseline.get("auth", {}).get("per_host", {}).items():
    for u in data.get("users", []):
        # we need mapping of user->list of (host, src_ip) – not present; mock with empty
        pass  # placeholder

# Since the actual format is unknown, we will infer from enriched events:
user_history = defaultdict(list)
for e in events:
    if e.get("canonical_label") in ("login_success","login_failure"):
        u = e.get("user")
        h = e.get("hostname")
        ip = e.get("src_ip")
        ts = e.get("timestamp")
        user_history[u].append({"host":h,"ip":ip,"ts":ts,"label":e["canonical_label"]})
for u in user_history:
    # keep only the latest 20 per user for burst calculation
    user_history[u] = sorted(user_history[u], key=lambda x:x["ts"], reverse=True)[:20]


tickets = []
summary_lines = []

def make_ticket(ref, rule_id, rule_title, classification,
                action, justification, fp_reason=None):
    ticket = {
        "ticket_id": f"alert_{int(ref):05d}",
        "classification": classification,
        "recommended_action": action,
        "justification": justification,
        "event_ref": [ref]
    }
    if fp_reason:
        ticket["fp_reason"] = fp_reason
    return ticket

for alert in alerts:
    ref = str(alert.get("event_ref"))
    # Skip already processed tickets
    if ref in handled_refs_set: continue

    label = alert["event_summary"].get("canonical_label")
    if label not in ("login_success","login_failure"): continue   # only auth events

    user  = alert["event_summary"].get("user")
    src_ip= alert["event_summary"].get("src_ip")
    host  = alert["event_summary"].get("hostname")
    asset_ctx = alert.get("asset", {})
    criticality = asset_ctx.get("criticality","low").lower()

    # Unknown source IP: compare against user_history for this host
    known_ips = set(entry["ip"] for entry in user_history[user] if entry["host"]==host)
    unknown_ip = src_ip not in known_ips

    # Baseline edge burst: count failures among last 20 events for same user
    failures_in_20 = sum(1 for e in user_history[user]
                         if e["label"]=="login_failure")
    baseline_edge_burst = (max_failures < failures_in_20 <= 2*max_failures)

    # Decision tree
    if unknown_ip and criticality in ("critical","high"):
        classification="true_positive"
        action="escalate_tier2"
        justification="Unknown source IP on high‑critical asset; baseline shows no prior login to host."
    elif unknown_ip and criticality in ("medium","low") and not alert.get("ioc_hits"):
        classification="false_positive"
        action="tune_rule"
        fp_reason="unknown_ip_low_asset"
        justification="Unknown source IP on medium/low asset with no malicious IOC hit."
    elif not unknown_ip and baseline_edge_burst:
        classification="false_positive"
        action="tune_rule"
        fp_reason="baseline_edge_burst"
        justification=f"Known source IP but failure burst ({failures_in_20}) falls between baseline thresholds."
    else:
        classification="true_positive"
        action="monitor"
        justification=("Ambiguous state: unknown or borderline metrics. "
                       "Fields checked: source_ip, criticality, IOC hits, failure burst.")

    ticket = make_ticket(ref,
                         alert["rule_id"],
                         alert.get("rule_title",""),
                         classification,
                         action,
                         justification,
                         fp_reason=fp_reason if 'fp_reason' in locals() else None)
    tickets.append(ticket)

    summary_lines.append((ref, alert["rule_id"], classification, action))

# Write JSON
with open(sys.argv[5], "w", encoding="utf-8") as f:
    json.dump(tickets, f, indent=2)

# Print brief table
print("batch 4 ambiguous authentication")
for ref,rid,c,a in summary_lines:
    print(f"  {ref:<10} {rid:<30} {c:<15} {a}")
print(f"\nbatch size               : {len(tickets)}")
print("tickets written          : ", len(tickets))
print(sys.argv[5])
PY
