#!/bin/bash
# 11-incident_assembly.sh – build final Tier‑2 escalation packages

set -euo pipefail

HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}
ASSET_INV="$HANDOFF_DIR/context/asset_inventory.json"
ENRICHED_EVENTS="$HANDOFF_DIR/data/enriched_events.json"
OUTPUT_FILE="incidents.json"
TICKETS_DIR="tickets"

python3 -  "$TICKETS_DIR" "$ASSET_INV" "$ENRICHED_EVENTS" "$OUTPUT_FILE" <<'PY'
import json
import pathlib
import sys
from collections import defaultdict
from datetime import datetime

ticket_path = pathlib.Path(sys.argv[1])
asset_path = pathlib.Path(sys.argv[2])
events_path = pathlib.Path(sys.argv[3])
output_file = pathlib.Path(sys.argv[4])

# Load asset inventory
assets_raw = json.loads(asset_path.read_text())
asset_map = {a["hostname"]: a for a in assets_raw["assets"]}


# Helper to deterministically build incident_id
def incident_format(host, ts):
    # e.g., INC-YYYYMMDD-HHMMSS-XXXXX where XXXXX is first 4 chars of host hash
    prefix = datetime.strptime(ts, "%Y-%m-%dT%H:%M:%SZ").strftime("%Y%m%d-%H%M%S")
    return "INC-{}-{}".format(prefix, host[:4])


# Load all tickets and filter
tickets = []
for ticket_file in ticket_path.iterdir():
    with open(ticket_file) as f:
        tn = json.load(f)
        for t in tn:
            t["rule_title"] = "{}".format(ticket_file.name.split(".")[0])
            tickets.append(t)

# Build incidents
incidents = []
ioc_to_incident = defaultdict(set)
host_to_incident = defaultdict(set)

for t in tickets:
    # determine host – we get it from event_summary of the referenced alerts
    # but ticket itself doesn't store that, so need to fetch from enriched_queue
    # Load once globally
    break

# First load enriched queue to map alert_id -> event_record
events = []
with open(events_path) as f:
    for line in f:
        events.append(json.loads(line))


# Now build incidents
for t in tickets:
    # gather all referenced alerts
    alert_ids = t.get("contributing_alerts", t.get("event_ref", []))
    if not isinstance(alert_ids, list):
        alert_ids = [alert_ids]
    event_set = []
    ioc_set = set()
    tech_set = set()
    affected_hosts = set()

    for aid in alert_ids:
        # Event record by event_ref (line number)
        ref = int(t["event_ref"][0])
        ev = events[ref - 1] if 0 < ref <= len(events) else {}
        if not ev:
            continue
        event_set.append(
            {
                "timestamp": ev["timestamp"],
                "hostname": ev["hostname"],
                "event_category": ev["event_category"],
                "description": ev["source_origin"],
            }
        )
        # collect IOC from ioc_hits
        for h in ev.get("ioc_hits", []):
            key = h.get("ip_or_domain") or h.get("domain")
            if key:
                ioc_set.add(key)
        # process name and user
        if ev.get("process_name"):
            ioc_set.add(ev["process_name"])
        if ev.get("user"):
            ioc_set.add(ev["user"])

        tech_set.update(ev.get("attack_techniques", []))
        affected_hosts.add(ev["hostname"])

    # Determine incident target host (most frequent)
    host = max(
        affected_hosts,
        key=lambda h: sum(e["hostname"] == h for e in event_set),
        default=None,
    )
    # Build affected_assets list
    assets = []
    for h in affected_hosts:
        a = asset_map.get(h, {})
        assets.append(
            {
                "hostname": h,
                "criticality": a.get("criticality", "unknown"),
                "data_classification": a.get("data_classification", "unclassified"),
                "network_zone": a.get("zone", "unknown"),
            }
        )

    # summary: rule title + host
    summary = f"{t['rule_title']} on {host}"

    incident_id = incident_format(host, event_set[0]["timestamp"])

    # recommended containment mapping
    action_map = {
        "credential_theft_chain": "isolate_host",
        "ssh_brute_force": "block_source_ip",
        "interpreter_abuse": "isolate_host",
        "privileged_shift_violation": "disable_account",
        "patient_data_access": "disable_account",
        "medical_segment_egress": "block_ip_at_egress",
    }
    recommended = action_map.get(t["rule_title"], "escalate_tier2")

    inc = {
        "incident_id": incident_id,
        "summary": summary,
        "timeline": sorted(event_set, key=lambda e: e["timestamp"]),
        "affected_assets": assets,
        "iocs": sorted(ioc_set),
        "attack_techniques": sorted(tech_set),
        "recommended_containment": recommended,
    }

    # placeholder for related_incidents – will resolve after all built
    inc["_hosts"] = affected_hosts
    inc["_iocs"] = ioc_set
    incidents.append(inc)

# Resolve related_incidents
for inc in incidents:
    related = set()
    for other in incidents:
        if other["incident_id"] == inc["incident_id"]:
            continue
        # share host or ioc
        if inc["_hosts"] & other["_hosts"] or inc["_iocs"] & other["_iocs"]:
            related.add(other["incident_id"])
    inc["related_incidents"] = sorted(related)
    # del inc["_hosts"]
    # del inc["_iocs"]

# Write to output
with open(output_file, "w", encoding="utf-8") as f:
    for incident in incidents:
        del incident["_hosts"]
        del incident["_iocs"]
        f.write(json.dumps(incident) + "\n")

# Print one line per incident
for inc in incidents:
    print(
        f"{inc['incident_id']}  {next(a['hostname'] for a in inc['affected_assets'])}  "
        f"{inc['summary'].split(' on ')[0]}  {inc['recommended_containment']}"
    )

print("\ntotal incidents         : ", len(incidents))
print("incidents.json written")
PY
