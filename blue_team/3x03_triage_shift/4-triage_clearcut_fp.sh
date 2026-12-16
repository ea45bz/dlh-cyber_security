#!/bin/bash
# 4-triage_clearcut_fp.sh – create quick‑close tickets for clear false positives

set -euo pipefail

ENRICHED_Q="enriched_queue.json"
OUTPUT_FILE="tickets/batch2_clearcut_fp.json"
HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}
ASSET_INV="$HANDOFF_DIR/context/asset_inventory.json"


mkdir -p "$(dirname "$OUTPUT_FILE")"

python3 - "$ENRICHED_Q" "$ASSET_INV" "$OUTPUT_FILE" <<'PY'
import json, pathlib, sys
from ipaddress import ip_network, ip_address

enq_path = pathlib.Path(sys.argv[1])
asset_inv = json.loads(open(sys.argv[1]).read())
out_path  = pathlib.Path(sys.argv[3])

with open(enq_path) as f:
    alerts = json.load(f)

# load supporting data
service_acc_prefixes = [a["owner"] for a in asset_inv if a.get("owner","").startswith("svc_")]
man_subnets = []
for a in asset_inv:
    if "network_zone" in a and a["network_zone"].startswith("mgmt"):
        # assume each zone has a cidr field; fall back to empty list
        try:
            man_subnets.append(ip_network(a.get("cidr","0.0.0.0/32")))
        except ValueError:
            pass

def ip_in_subnets(ip, nets):
    return any(ip_address(ip) in net for net in nets)

tickets = []

for alert in alerts:
    # skip non‑critical priority – we only care about quick FP closing
    if alert.get("priority_band") not in ("high","medium"):
        continue

    rule_id   = alert["rule_id"]
    category  = alert.get("rule_category", "")
    host      = alert["event_summary"]["hostname"]
    user      = alert["event_summary"].get("user")
    src_ip    = alert["event_summary"].get("src_ip")
    proc_name = alert["event_record"].get("process_name")
    baseline  = alert.get("baseline_host_profile", {})
    ioc_hits  = alert.get("ioc_hits", [])

    # ---- three separate FP signatures ------------------------------------
    fp_reason = None

    # (1) service account activity – auth or process rule
    if category in ("auth","process") and user:
        for pref in service_acc_prefixes:
            if user.startswith(pref):
                fp_reason = "service_account_activity"
                break
    # (2) management subnet – network rule
    if not fp_reason and category == "network" and src_ip:
        if ip_in_subnets(src_ip, man_subnets):
            fp_reason = "management_subnet"
    # (3) baseline match – process name expected
    if not fp_reason and proc_name:
        exp_set = set(baseline.get("process", {}).get("expected", []))
        if proc_name in exp_set:
            fp_reason = "baseline_match"
    # (4) clean IOC with no deviation
    if not fp_reason:
        all_clean = all(h.get("reputation")=="clean" for h in ioc_hits)
        deviation_present = any(alert["event_record"].get(k)!=alert["baseline_host_profile"].get(k)
                               for k in ("auth","process","network","file"))
        if all_clean and not deviation_present:
            fp_reason = "clean_ioc_no_deviation"

    if fp_reason:
        ticket = {
            "ticket_id": f"alert_{int(alert['event_ref']):05d}",
            "classification":"false_positive",
            "recommended_action":"tune_rule",
            "justification": f"{fp_reason} detected; rule {rule_id}.",
            "fp_reason": fp_reason
        }
        tickets.append(ticket)

# Write tickets to file
with open(out_path, "w", encoding="utf-8") as f:
    json.dump(tickets, f, indent=2)

# Summary table
print("batch 2 clear-cut false positives")
for t in tickets:
    # find rule title for readability
    ref = int(t["ticket_id"].split("_")[1])
    rule_title = next(a["rule_title"] for a in alerts if a["event_ref"]==ref)
    print(f"  {t['ticket_id']:<10} {rule_title:<25} CLOSE  {t['fp_reason']}")

print(f"\nbatch size               : {len(tickets)}")
print("tickets written          : ", len(tickets))
print(out_path)
PY
