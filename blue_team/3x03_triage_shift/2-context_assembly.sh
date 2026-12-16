#!/bin/bash
# 2-context_assembly.sh – enrich the alert queue with all contextual data

set -euo pipefail

# --------------------------------------------------------------------------- #
# Resolve directories / files with defaults
HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}
BASELINE_PKG=${BASELINE_PKG:-"$HOME/3x01_package/baselines"}
ASSETS_DIR=${ASSETS_DIR:-"$HOME/3x03_assets"}
CATALOG_DIR=${CATALOG_DIR:-"$HOME/3x02_package/detection_catalog"}


ALERT_QUEUE="$CATALOG_DIR/alerts/alert_queue.json"
ASSET_INV="$HANDOFF_DIR/context/asset_inventory.json"
ENRICHED_EVENTS="$HANDOFF_DIR/data/enriched_events.json"
BASELINE_SUMMARY="$HANDOFF_DIR/baseline_summary.json"
IOC_CONTEXT="$ASSETS_DIR/ioc_context.json"

OUTPUT_JSON="enriched_queue.json"
TICKETS_DIR="tickets"

# Create tickets dir if missing
mkdir -p "$TICKETS_DIR"

# --------------------------------------------------------------------------- #
# Load all JSON data into memory

# Parse into python-friendly structures
python3 - "$ALERT_QUEUE" "$ASSET_INV" "$ENRICHED_EVENTS" "$BASELINE_SUMMARY" "$IOC_CONTEXT" "$OUTPUT_JSON" <<'PY'
import json, sys, pathlib
from typing import Dict, List


def load_json(path: pathlib.Path) -> Dict:
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)

# Input JSON blobs (passed via stdin)
alerts = load_json(sys.argv[1])
assets = load_json(sys.argv[2])
baseline = load_json(sys.argv[4])
ioc_ctx  = load_json(sys.argv[5])

events = []
with open(sys.argv[3], "r", encoding="utf-8") as f:
    for line in f:
        events.append(json.loads(line))

asset_map = {a["hostname"]: a for a in assets['assets']}

# helper to determine priority band
def priority_band(score):
    if score >= 20:
        return "critical"
    elif 10 <= score < 20:
        return "high"
    elif 5 <= score < 10:
        return "medium"
    else:
        return "low"

# Build enriched queue
enriched = []
missing_asset = 0

for a in alerts:
    # Asset context
    hostname = a["event_summary"]["hostname"]
    asset = asset_map.get(hostname, {})
    if not asset:
        missing_asset += 1

    # Baseline profile for this host & category
    host_profile = baseline.get("per_host", {}).get(hostname, {})
    baseline_slice = {}
    for cat in ("auth","process","network","file"):
        if cat in host_profile:
            baseline_slice[cat] = host_profile[cat]

    # Event record by event_ref (line number)
    ref = int(a["event_ref"])
    event_record = events[ref-1] if 0 < ref <= len(events) else {}

    # IOC hits – check src_ip, dst_ip, hostname
    ioc_hits = []
    fields_to_check = [
        a["event_summary"].get("src_ip"),
        a["event_summary"].get("dst_ip"),
        hostname
    ]
    for f in filter(None, fields_to_check):
        if f in ioc_ctx["indicators"]:
            hit=ioc_ctx["indicators"][f]
            if hit.get("reputation") != "clean":
                hit["ioc_flag"] = True
            else:
                hit["ioc_flag"] = False
            ioc_hits.append(hit)

    enriched_entry = {
        **a,
        "asset": asset,
        "baseline_host_profile": baseline_slice,
        "event_record": event_record,
        "ioc_hits": ioc_hits,
        "priority_band": priority_band(float(a.get("priority_score", 0)))
    }
    enriched.append(enriched_entry)

# Write output
output_path = pathlib.Path(sys.argv[6])
with open(output_path, "w", encoding="utf-8") as f:
    json.dump(enriched, f, indent=2)

# Summary for stdout
print(f"alerts processed          : {len(alerts)}")
print(f"assets joined             : {len([a for a in alerts if asset_map.get(a['event_summary']['hostname'])])}")
print(f"missing asset records     :  {missing_asset}")
print(f"alerts with IOC hits      : {sum(1 for e in enriched if e['ioc_hits'])}")
print("  malicious               : ", end="")
malicious = sum(1 for e in enriched if any(h.get('reputation')=='malicious' for h in e['ioc_hits']))
print(malicious)
print("  suspicious              : ", end="")
suspicious = sum(1 for e in enriched if any(h.get('reputation')=='suspicious' for h in e['ioc_hits']))
print(suspicious)
print("  unknown                 : ", end="")
unknown = sum(1 for e in enriched if any(h.get('reputation')=='unknown' for h in e['ioc_hits']))
print(unknown)
print(f"baseline profiles joined  : {len([e for e in enriched if e['baseline_host_profile']])}")
print(f"{output_path} written ({output_path.stat().st_size//1024} KB)")
PY
