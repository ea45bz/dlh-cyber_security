#!/bin/bash
# ------------------------------------------------------------------
# 9-enrich.sh
#
# Reads:
#   - cleaned_events.json                 (NDJSON)
#   - ~/evidence_pack_primary/context/asset_inventory.json
#   - ~/evidence_pack_primary/context/network_zones.json
#
# Produces:
#   enriched_events.json  – NDJSON, every record augmented with:
#        asset: {role, criticality, os, owner, zone}
#        src_zone (or "unknown") if src_ip is present
#        dst_zone (or "unknown") if dst_ip is present
#
# Reports enrichment coverage.
#
# Requires: python3 (ipaddress), jq for the final stats display.
# ------------------------------------------------------------------

set -euo pipefail

HOME="."
CLEANED="cleaned_events.json"
ASSET_INV="${HOME}/evidence_pack_primary/context/asset_inventory.json"
ZONES="${HOME}/evidence_pack_primary/context/network_zones.json"
OUT_ENRICH="enriched_events.json"

if [[ ! -f $CLEANED || ! -f $ASSET_INV || ! -f $ZONES ]]; then
    echo "❌  Missing required files" >&2
    exit 1
fi

python3 - "$CLEANED" "$ASSET_INV" "$ZONES" "$OUT_ENRICH" <<'PY'
import json, sys, ipaddress, os

CLEANED = sys.argv[1]
ASSET_INV_FILE = sys.argv[2]
ZONES_FILE     = sys.argv[3]
OUT_FILE       = sys.argv[4]

# Load inventory into dict keyed by hostname (lower‑case for robust lookup)
inventory_raw = json.load(open(ASSET_INV_FILE))
asset_lookup = {}
for a in inventory_raw["assets"]:
    asset_lookup[a["hostname"]] = {
        "role": a["role"],
        "criticality": a["criticality"],
        "os": a["os"],
        "owner": a["owner"],
        "zone": a["zone"],
    }
# Load zones into list of tuples (ip_network, zone_name)
zones_raw = json.load(open(ZONES_FILE))
net_table = {}
for z in zones_raw["zones"]:
    for cidr in z["cidrs"]:
        net_table[cidr] = z["name"]


def find_server(hostname):
    if hostname in asset_lookup:
        return asset_lookup[hostname]
    else:
        return None


def find_zone(ip_str):
    ip = ipaddress.ip_address(ip_str)
    for cidr, name in net_table.items():
        if ip in ipaddress.ip_network(cidr, strict=False):
            zone = name
            break
    if zone:
        return zone
    else:
        return "unknown"


stats = {
    "total": 0,
    "asset_added": 0,
    "src_zone_resolved": 0,
    "dst_zone_resolved": 0,
    "unknown_hosts": 0,
}

out_lines = []

with (
    open(CLEANED, "r", encoding="utf-8") as f_in,
    open(OUT_FILE, "w", encoding="utf-8") as f_out,
):
    for line in f_in:
        if not line.strip():
            continue
        rec = json.loads(line)
        stats["total"] += 1

        # ---------- Asset enrichment ----------
        host = rec.get("hostname")
        asset_obj = find_server(host)
        if asset_obj:
            rec["asset"] = asset_obj
            stats["asset_added"] += 1
        else:
            stats["unknown_hosts"] += 1

        # ---------- Zone enrichment ----------
        src_ip = rec.get("src_ip")
        dst_ip = rec.get("dst_ip")

        if src_ip:
            zone = find_zone(src_ip)
            rec["src_zone"] = zone
            if zone != "unknown":
                stats["src_zone_resolved"] += 1

        if dst_ip:
            zone = find_zone(dst_ip)
            rec["dst_zone"] = zone
            if zone != "unknown":
                stats["dst_zone_resolved"] += 1

        # Write enriched record
        f_out.write(json.dumps(rec, ensure_ascii=False) + "\n")

print("events processed    : {total}".format(**stats))
print(
    "asset context added : {} ( {:.2f} %)".format(
        stats["asset_added"], stats["asset_added"] * 100 / stats["total"]
    )
)
print(
    "src_zone resolved   : {} ( {:.2f} %)".format(
        stats["src_zone_resolved"], stats["src_zone_resolved"] * 100 / stats["total"]
    )
)
print(
    "dst_zone resolved   : {} ( {:.2f} %)".format(
        stats["dst_zone_resolved"], stats["dst_zone_resolved"] * 100 / stats["total"]
    )
)
print("unknown hosts       : {unknown_hosts}".format(**stats))
print("enriched_events.json written")

PY
