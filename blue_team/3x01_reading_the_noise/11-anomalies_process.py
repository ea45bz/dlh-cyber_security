#!/usr/bin/python3

import json
import os
import sys
from collections import Counter, defaultdict
from datetime import datetime, timedelta

SUMMARY = sys.argv[1]
EVENTS = sys.argv[2]
OUTFILE = sys.argv[3]


# --------------------------------------------------------------------------- #
def load_json(f):
    with open(f, "r", encoding="utf-8") as fh:
        return json.load(fh)


summary = load_json(SUMMARY)

eval_start = datetime.strptime(
    summary["evaluation_window"]["start"], "%Y-%m-%dT%H:%M:%SZ"
)
eval_end = datetime.strptime(summary["evaluation_window"]["end"], "%Y-%m-%dT%H:%M:%SZ")

# baseline per‑host process info
base_proc = summary.get("process", {})
base_host_procs = {h: p for h in hl for p, hl in base_proc.get("per_process_name", {}).items()}

base_parent_child = {}
for h, data in base_proc.get("parent_child_pairs", {}).items():
    pc_set = set()
    for child, parent in data.get("parent_child_pairs", []):
        pc_set.add((child, parent))
    base_parent_child[h] = pc_set

# watchlist
watchlist = {
    "powershell.exe",
    "cmd.exe",
    "wscript.exe",
    "mshta.exe",
    "nc",
    "nmap",
    "wget",
    "curl",
    "python3",
    "bash",
}

severity_map = {
    "unknown_process_for_host": 5,
    "unknown_parent_child": 4,
    "rare_process_spike": 6,
    "high_risk_process": 7,
}

anomalies = []

# --------------------------------------------------------------------------- #
# Read evaluation events and index relevant ones
with open(EVENTS, "r", encoding="utf-8") as fh:
    for l in fh:
        if not l.strip():
            continue
        ev = json.loads(l)
        ts = datetime.strptime(ev["timestamp"], "%Y-%m-%dT%H:%M:%SZ")
        if not (eval_start <= ts < eval_end):
            continue

        # Only process start events are relevant
        if ev.get("canonical_label") != "process_start":
            continue

        host = ev.get("hostname")
        pname = ev.get("process_name")
        ppname = ev.get("parent_process_name")

        key = (host, pname, ppname)

        # 1. unknown_process_for_host
        if pname not in base_host_procs.get(host, set()):
            anomalies.append(
                {
                    "timestamp": ev["timestamp"],
                    "host": host,
                    "user": ev.get("user"),
                    "process_name": pname,
                    "parent_process_name": ppname,
                    "anomaly_type": "unknown_process_for_host",
                    "severity": severity_map["unknown_process_for_host"],
                    "event_refs": [ev.get("event_id")],
                }
            )
        # 2. unknown_parent_child
        if (pname, ppname) not in base_parent_child.get(host, set()):
            anomalies.append(
                {
                    "timestamp": ev["timestamp"],
                    "host": host,
                    "user": ev.get("user"),
                    "process_name": pname,
                    "parent_process_name": ppname,
                    "anomaly_type": "unknown_parent_child",
                    "severity": severity_map["unknown_parent_child"],
                    "event_refs": [ev.get("event_id")],
                }
            )
        # 3. rare_process_spike – need counts per host in eval window
        # will accumulate after reading all events

# --------------------------------------------------------------------------- #
# second pass to compute spike stats
eval_counts = defaultdict(lambda: Counter())
with open("$EVENTS", "r", encoding="utf-8") as fh:
    for l in fh:
        if not l.strip():
            continue
        ev = json.loads(l)
        ts = datetime.strptime(ev["timestamp"], "%Y-%m-%dT%H:%M:%SZ")
        if not (eval_start <= ts < eval_end):
            continue
        if ev.get("canonical_label") != "process_start":
            continue
        host = ev.get("hostname")
        pname = ev.get("process_name")
        eval_counts[host][pname] += 1

# total baseline counts per process (global)
baseline_total = {}
for h, data in base_proc.items():
    for proc, count in data.get("per_process_name", {}).items():
        baseline_total[proc] = baseline_total.get(proc, 0) + count

# 3. rare_process_spike
for host, counts in eval_counts.items():
    for pname, cnt in counts.items():
        if baseline_total.get(pname, 0) < 5 and cnt > 10:
            anomalies.append(
                {
                    "timestamp": None,
                    "host": host,
                    "user": None,
                    "process_name": pname,
                    "parent_process_name": None,
                    "anomaly_type": "rare_process_spike",
                    "severity": severity_map["rare_process_spike"],
                    "event_refs": [],  # no single event maps – aggregate
                }
            )

# 4. high_risk_process
for host, counts in eval_counts.items():
    for pname, cnt in counts.items():
        if pname.lower() in watchlist and pname not in base_host_procs.get(host, set()):
            anomalies.append(
                {
                    "timestamp": None,
                    "host": host,
                    "user": None,
                    "process_name": pname,
                    "parent_process_name": None,
                    "anomaly_type": "high_risk_process",
                    "severity": severity_map["high_risk_process"],
                    "event_refs": [],  # aggregated
                }
            )

# --------------------------------------------------------------------------- #
# Write output
with open(OUTFILE, "w", encoding="utf-8") as fh:
    json.dump(anomalies, fh, indent=2)

print(
    f"evaluation window : {summary['evaluation_window']['start']} -> {summary['evaluation_window']['end']}"
)
cnt1 = sum(1 for a in anomalies if a["anomaly_type"] == "unknown_process_for_host")
cnt2 = sum(1 for a in anomalies if a["anomaly_type"] == "unknown_parent_child")
cnt3 = sum(1 for a in anomalies if a["anomaly_type"] == "rare_process_spike")
cnt4 = sum(1 for a in anomalies if a["anomaly_type"] == "high_risk_process")

print(f"unknown_process_for_host : {cnt1}")
print(f"unknown_parent_child     : {cnt2}")
print(f"rare_process_spike       : {cnt3}")
print(f"high_risk_process        : {cnt4}")
print(f"total anomalies          : {len(anomalies)}")
print("anomalies_process.json written")
