#!/bin/bash
# 0-queue_assessment.sh – generate a concise, human‑readable briefing
# and the machine‑readable queue_assessment.json

set -euo pipefail

# --------------------------------------------------------------------------- #
# Directories (use defaults if unset)
CATALOG_DIR=${CATALOG_DIR:-"$HOME/3x02_package/detection_catalog"}
TRIAGE_PKG=${TRIAGE_PKG:-"$HOME/3x03_package/triage_package"}
ASSETS_DIR=${ASSETS_DIR:-"$HOME/3x03_assets"}

QUEUE_FILE=$CATALOG_DIR/alerts/alert_queue.json
SCHEMA_FILE=$CATALOG_DIR/alerts/alert_queue_schema.json
QUEUE_ASSESSMENT=$CATALOG_DIR/alerts/queue_assessment.json

if [[ ! -f $QUEUE_FILE ]]; then
    echo "❌  $QUEUE_FILE not found" >&2
    exit 1
fi
if [[ ! -f $SCHEMA_FILE ]]; then
    echo "❌  $SCHEMA_FILE not found" >&2
    exit 1
fi

# --------------------------------------------------------------------------- #
python3 - "$QUEUE_FILE" "$SCHEMA_FILE" "$QUEUE_ASSESSMENT" <<'PY'
import json, os, re, sys
from collections import Counter, defaultdict
from pathlib import Path

QUEUE = sys.argv[1]
SCHEMA = sys.argv[2]
QUEUE_ASSESSMENT = sys.argv[3]

with open(QUEUE) as f:
    alerts = json.load(f)

# --------- helpers --------------------------------------------------------
def snake_case(s: str) -> str:
    return "_".join(re.sub(r'[^a-zA-Z0-9]+', ' ', s).lower().split())

# --------------------------------------------------------------------------- #
queue_size = len(alerts)
validation_errors = []      # list of alert_id that failed minimal validation

by_rule_counts = Counter()
rule_titles     = {}          # rule_id -> title (for display)
by_hostname    = Counter()
by_tactic      = Counter()
top_scores_by_host = defaultdict(float)

priority_bands = {"critical":0, "high":0, "medium":0, "low":0}
first_ts=None
last_ts=None

for alert in alerts:
    # Very light JSON‑schema sanity – all required keys must exist
    required = {"alert_id","generated_at","rule_id","rule_title",
                "rule_level","priority_score","event_ref",
                "event_summary","asset_context","attack_techniques",
                "status","evidence_hash"}
    if not required.issubset(alert):
        validation_errors.append(alert.get("alert_id", f"idx{alerts.index(alert)}"))
        continue

    # Track priority bands
    prio = float(alert["priority_score"])
    if prio >= 20: priority_bands["critical"] += 1
    elif 10 <= prio < 20: priority_bands["high"] += 1
    elif 5 <= prio < 10: priority_bands["medium"] += 1
    elif 1 <= prio < 5: priority_bands["low"] += 1

    # Rule & title counters
    rid = alert["rule_id"]
    by_rule_counts[rid] += 1
    if rid not in rule_titles:
        rule_titles[rid] = alert["rule_title"]

    # Host
    host = alert["event_summary"].get("hostname", "unknown")
    by_hostname[host] += 1

    # Attack techniques
    for t in alert.get("attack_techniques", []):
        by_tactic[t] += 1

    # Top targets score
    top_scores_by_host[host] += prio

    # Time span
    ts = alert["event_summary"]["timestamp"]
    if first_ts is None or ts < first_ts: first_ts = ts
    if last_ts  is None or ts > last_ts : last_ts  = ts

# Assemble output
top_rules = sorted(by_rule_counts.items(), key=lambda x: -x[1])[:5]
top_hosts = sorted(top_scores_by_host.items(),
                   key=lambda x: -x[1])[:3]

assessment = {
    "queue_size": queue_size,
    "validation_errors": validation_errors,
    "time_span": {"first": first_ts, "last": last_ts},
    "priority_bands": priority_bands,
    "by_rule": dict(by_rule_counts),
    "by_hostname": dict(by_hostname),
    "by_attack_tactic": dict(by_tactic),
    "top_rules": [(rid, snake_case(rule_titles[rid]), cnt) for rid,cnt in top_rules],
    "top_hosts": [{"hostname":h,"score":s} for h,s in top_hosts],
    "attack_tactics_covered": len(by_tactic)
}

# write JSON
with open(QUEUE_ASSESSMENT, "w") as f:
    json.dump(assessment, f, indent=2)

PY

# --------------------------------------------------------------------------- #
# Pull bits for a quick human briefing (using jq)
ASS=$CATALOG_DIR/alerts/queue_assessment.json
DATE=$(date '+%Y-%m-%d')

queue_size=$(jq -r '.queue_size' "$ASS")
val_err_cnt=$(jq -r '.validation_errors | length' "$ASS")
first_ts=$(jq -r '.time_span.first' "$ASS")
last_ts=$(jq -r '.time_span.last' "$ASS")

crit=$(jq -r '.priority_bands.critical // 0' "$ASS")
high=$(jq -r '.priority_bands.high // 0' "$ASS")
med=$(jq -r '.priority_bands.medium // 0' "$ASS")
low=$(jq -r '.priority_bands.low // 0' "$ASS")

attack_tac_cnt=$(jq -r '.attack_tactics_covered' "$ASS")

echo "=== SHIFT BRIEFING $DATE ==="
printf "%-22s : %d alerts\n" "queue size" "$queue_size"
printf "%-22s : %d\n" "validation errors" "$val_err_cnt"
printf "%-22s : %s -> %s\n" "time span" "$first_ts" "$last_ts"

echo "priority bands"
printf "  %-8s : %d\n" "critical" $crit
printf "  %-8s : %d\n" "high" $high
printf "  %-8s : %d\n" "medium" $med
printf "  %-8s : %d\n" "low" $low

echo ""
echo "top rules (5)"
jq -r '.top_rules[] | "\t\(.[0]) \t\(.[1]) \t\(.[2])"' "$ASS"

echo ""
echo "top hosts (3 by cumulative score)"
jq -r '.top_hosts[] | "\t\(.hostname)   score \( .score )"' "$ASS"

echo ""
printf "%-22s : %d\n" "attack tactics covered" $attack_tac_cnt

echo "queue_assessment.json written"
