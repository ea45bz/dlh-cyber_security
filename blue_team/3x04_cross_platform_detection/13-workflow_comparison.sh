#!/bin/bash
# 13-workflow_comparison.sh
#
# Aggregates all findings (CLI + Wazuh export) and produces:
#   comparison/workflow_comparison.json
#   summary table on stdout
#

python3 -  <<'PY'
import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path
from statistics import median

SCRIPT_DIR = Path(__file__).parent.resolve()
FINDINGS_DIR = SCRIPT_DIR / "findings"
OUTPUT_FILE = SCRIPT_DIR.parent / "comparison" / "workflow_comparison.json"


# --------------------------------------------------------------------
# Helper: load all findings
# --------------------------------------------------------------------
def load_findings() -> list[dict]:
    files = sorted(FINDINGS_DIR.glob("*.json"))
    if not files:
        sys.exit(f"[ERROR] No finding JSONs in {FINDINGS_DIR}")
    data = []
    for f in files:
        try:
            with open(f, "r", encoding="utf-8") as fh:
                rec = json.load(fh)
                # Sanity check: required fields
                if not isinstance(rec.get("scenario_id"), str):
                    raise ValueError("Missing scenario_id")
                data.append(rec)
        except Exception as e:
            sys.exit(f"[ERROR] Cannot read {f}: {e}")
    return data


# --------------------------------------------------------------------
# Aggregation
# --------------------------------------------------------------------
def aggregate(data: list[dict]):
    per_interface = {}
    confidence_distribution = {}

    # per‑scenario dict of {'cli':time, 'wazuh_export':time}
    scenario_times = {}

    for rec in data:
        iface = rec["interface"]
        time_sec = int(rec.get("time_to_first_answer_seconds", 0))
        actions_cnt = len(rec.get("actions", []))
        fields_touched_cnt = len(rec.get("fields_touched", []))
        event_refs_cnt = len(rec.get("event_refs", []))

        # per_interface
        iface_data = per_interface.setdefault(
            iface,
            {
                "total_time": 0,
                "times": [],
                "action_total": 0,
                "fields_touched_total": 0,
                "event_refs_total": 0,
            },
        )
        iface_data["total_time"] += time_sec
        iface_data["times"].append(time_sec)
        iface_data["action_total"] += actions_cnt
        iface_data["fields_touched_total"] += fields_touched_cnt
        iface_data["event_refs_total"] += event_refs_cnt

        # confidence
        conf = rec.get("confidence", "unknown").lower()
        if conf not in ("low", "medium", "high"):
            conf = "unknown"
        conf_dist = confidence_distribution.setdefault(
            iface, {"low": 0, "medium": 0, "high": 0, "unknown": 0}
        )
        conf_dist[conf] += 1

        # scenario times
        sid = rec["scenario_id"]
        if sid not in scenario_times:
            scenario_times[sid] = {}
        scenario_times[sid][iface] = time_sec

    # finalize per_interface with avg, median
    per_if_res = {}
    for iface, d in per_interface.items():
        count = len(d["times"])
        avg_time = int(round(d["total_time"] / count)) if count else 0
        med_time = int(median(d["times"])) if count else 0
        per_if_res[iface] = {
            "total_time": d["total_time"],
            "avg_time": avg_time,
            "median_time": med_time,
            "actions_total": d["action_total"],
            "fields_touched_total": d["fields_touched_total"],
            "event_refs_total": d["event_refs_total"],
        }

    # per_scenario deltas (wazuh_export - cli)
    per_scen_res = {}
    for sid, times in scenario_times.items():
        cli_time = times.get("cli")
        exp_time = times.get("wazuh_export")
        if cli_time is None or exp_time is None:
            continue  # incomplete pair
        delta = exp_time - cli_time
        per_scen_res[sid] = delta

    return per_if_res, confidence_distribution, per_scen_res


# --------------------------------------------------------------------
# Write JSON output
# --------------------------------------------------------------------
def write_json(out_path: Path, obj: dict):
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as fh:
        json.dump(obj, fh, indent=2, sort_keys=True)


# --------------------------------------------------------------------
# Pretty table for brief
# --------------------------------------------------------------------
def print_summary(per_if, conf_dist, per_scen):
    # Per‑interface totals
    print("per interface totals:")
    for iface in sorted(per_if.keys()):
        d = per_if[iface]
        print(
            f"  {iface:12}: {d['total_time']}s total, avg {d['avg_time']}s, median {d['median_time']}s, "
            f"{d['actions_total']} actions"
        )

    # Confidence
    print("\nper interface confidence:")
    for iface in sorted(conf_dist.keys()):
        d = conf_dist[iface]
        print(
            f"  {iface:12}: high={d['high']} medium={d['medium']} low={d.get('low', 0)}"
        )

    # Scenario deltas
    print("\nper scenario deltas (wazuh_export - cli):")
    for sid in sorted(per_scen.keys()):
        delta = per_scen[sid]
        direction = (
            "wazuh_export faster"
            if delta < 0
            else ("cli faster" if delta > 0 else "same")
        )
        sign = "+" if delta >= 0 else ""
        print(f"  {sid:12}: {sign}{delta}s ({direction})")


# --------------------------------------------------------------------
# Main
# --------------------------------------------------------------------
findings = load_findings()
per_if, conf_dist, per_scen = aggregate(findings)

final_obj = {
    "per_interface": per_if,
    "confidence_distribution": conf_dist,
    "per_scenario": per_scen,
    "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
}

write_json(OUTPUT_FILE, final_obj)
print(f"{OUTPUT_FILE} written\n")

print_summary(per_if, conf_dist, per_scen)
PY
