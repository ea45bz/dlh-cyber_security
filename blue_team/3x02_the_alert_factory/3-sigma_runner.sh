#!/bin/bash
# 3-sigma_runner.sh – lightweight Sigma runner for the MedDefense hand‑off


python3 - $* << "PY"
import argparse
import json
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

import sigma
import yaml

parser = argparse.ArgumentParser(description="Sigma runner for the MedDefense hand‑off")
parser.add_argument("rule_file", type=Path, help="Sigma rule YAML file")
parser.add_argument("evid_path", nargs="?", type=Path, help="event file to parse")
parser.add_argument(
    "--dry-run",
    dest="dry_run",
    action="store_true",
    help="Only validate the YAML syntax",
)
parser.add_argument(
    "--count-only",
    dest="count_only",
    action="store_true",
    help="Return only the match count",
)
parser.add_argument("--window", dest="window", help="<start_iso,end_iso>")
args = parser.parse_args()

if not args.rule_file.exists():
    print(f"❌  Rule file {args.rule_file} does not exist.", file=sys.stderr)
    sys.exit(1)

rule_file = args.rule_file
if args.dry_run:
    try:
        with open(rule_file) as f:
            yaml.safe_load(f)
        print("VALID")
        sys.exit(0)
    except Exception as e:
        print("ERROR:", e, file=sys.stderr)
        sys.exit(1)

# Load rule
with open(rule_file) as f:
    rule = yaml.safe_load(f)

# Extract selection, aggregation and condition
selection = rule.get("selection", {})
aggregation = rule.get("aggregation")
detection = rule.get("condition") or ""


# Set time range
if args.window:
    window_start, window_end = args.window.split(",")
    start_ts = int(
        datetime.strptime(window_start, "%Y-%m-%dT%H:%M:%SZ")
        .replace(tzinfo=timezone.utc)
        .timestamp()
    )
    end_ts = int(
        datetime.strptime(window_end, "%Y-%m-%dT%H:%M:%SZ")
        .replace(tzinfo=timezone.utc)
        .timestamp()
    )


meta = {
    "rule_id": rule.get("id"),
    "rule_title": rule.get("title"),
    "level": rule.get("level", "unknown"),
    "evidence_path": str(args.evid_path),
}


# ------------------------------------------------------------------
# Helper: check if event matches the simple selection dict
def match_selection(ev, sel):
    for k, v in sel.items():
        ev_val = ev.get(k)
        if isinstance(v, list):
            if ev_val not in v:
                return False
        else:
            if ev_val != v:
                return False
    return True


matches = []
match_count = 0
line_no = 0

# Aggregation data structures
agg_data = {}  # key -> list of (timestamp, event_ref)

threshold = None
period_sec = None
by_fields = []

if aggregation:
    by_fields = (
        [aggregation.get("by")]
        if isinstance(aggregation.get("by"), str)
        else aggregation.get("by", [])
    )
    period_str = aggregation.get("period")
    if period_str and period_str.endswith("s"):
        period_sec = int(period_str[:-1])
    threshold = aggregation.get("count")

start_wall = time.time()


if args.evid_path:
    with open(args.evid_path, "r", encoding="utf-8") as f:
        for line in f:
            line_no += 1
            if not line.strip():
                continue
            try:
                ev = json.loads(line)
            except Exception:
                continue

            # time window filtering
            ts_str = ev.get("timestamp")
            if not ts_str:
                continue
            try:
                ev_ts = int(
                    datetime.strptime(ts_str, "%Y-%m-%dT%H:%M:%SZ")
                    .replace(tzinfo=timezone.utc)
                    .timestamp()
                )
            except Exception:
                continue

            if start_ts is not None and ev_ts < start_ts:
                continue
            if end_ts is not None and ev_ts > end_ts:
                continue

            # selection filter
            if not match_selection(ev, selection):
                continue

            # If there is no aggregation just count this event
            if not aggregation:
                match_count += 1
                matches.append(
                    {
                        "timestamp": ts_str,
                        "hostname": ev.get("hostname"),
                        "event_ref": line_no,
                    }
                )
                continue

            # For aggregated rule – compute key
            key_vals = []
            for fld in by_fields:
                if isinstance(fld, dict):
                    # e.g., {'src_ip':'ip'}
                    k, vfld = next(iter(fld.items()))
                    key_vals.append(ev.get(vfld))
                else:
                    key_vals.append(ev.get(fld))
            key = tuple(key_vals)

            lst = agg_data.setdefault(key, [])
            lst.append((ev_ts, line_no))

            # Prune old entries
            cutoff = ev_ts - period_sec
            while lst and lst[0][0] < cutoff:
                lst.pop(0)

            if threshold is not None and len(lst) >= threshold:
                # We count the group only once – when it first reaches the threshold
                if key not in [m.get("group_key") for m in matches]:
                    match_count += 1
                    matches.append(
                        {
                            "timestamp": ts_str,
                            "hostname": ev.get("hostname"),
                            "event_ref": line_no,
                            "group_key": key,
                        }
                    )

end_wall = time.time()
exec_ms = int((end_wall - start_wall) * 1000)

# ------------------------------------------------------------------
result = meta.copy()
result["match_count"] = match_count
result["matches"] = matches
result["execution_time_ms"] = exec_ms

if args.count_only:
    print(match_count)
else:
    print(json.dumps(result, indent=2))
PY
