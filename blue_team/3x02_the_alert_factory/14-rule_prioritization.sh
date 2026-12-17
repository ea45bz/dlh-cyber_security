#!/usr/bin/env bash
# 14‑rule_prioritization.sh – rank Sigma rules by organizational risk

set -euo pipefail

ASSETS_DIR=${ASSETS_DIR:-"$HOME/3x02_assets"}
HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}

RISK_REG="$ASSETS_DIR/risk_register.json"
QUALITY  ="$HANDOFF_DIR/rule_quality.json"
COVERAGE ="$HANDOFF_DIR/attack_coverage.json"   # file that maps rule_id → list of attack.tXXXX tags
OUT_JSON="$HANDOFF_DIR/rule_prioritization.json"

python3 - <<'PY'
import json, sys

# --------------------------------------------------------------------------- #
risk_reg = json.load(open(sys.argv[1]))
rule_quality = json.load(open(sys.argv[2]))

# Optional coverage file – mapping rule_id → list of attack technique IDs
try:
    coverage_map = json.load(open(sys.argv[3]))
except FileNotFoundError:
    coverage_map = {}

# --------------------------------------------------------------------------- #
def risk_score_for_rule(rule_id: str) -> float:
    """Sum (likelihood * impact) for every scenario that includes one of the rule’s techniques."""
    techniques = set(coverage_map.get(rule_id, []))
    if not techniques:
        return 0.0

    score = 0.0
    for scen in risk_reg:
        if any(t in techniques for t in scen.get('techniques', [])):
            score += float(scen['likelihood']) * float(scen['impact'])
    return score

def priority(rule_id: str, f1: float) -> float:
    rs = risk_score_for_rule(rule_id)
    if f1 > 0.0:
        return rs * f1
    # floor of 10% of the risk score when no performance
    return max(rs * 0.1, 0.0)

# --------------------------------------------------------------------------- #
entries = []
orphan_count = 0

for rule in rule_quality:
    rid   = rule['rule_id']
    title = rule.get('rule_title', '')
    level = rule.get('level', '')
    f1    = float(rule.get('f1', 0.0))

    rs = risk_score_for_rule(rid)
    ps = priority(rid, f1)

    covering_scenarios = [sc['scenario_id'] for sc in risk_reg
                          if any(t in set(coverage_map.get(rid, []))
                                 for t in sc.get('techniques', []))]

    entries.append({
        "rule_id": rid,
        "rule_title": title,
        "risk_score": round(rs, 1),
        "f1": round(f1, 2),
        "priority_score": round(ps, 1),
        "covering_scenarios": covering_scenarios,
        "level": level
    })

    if ps == 0.0:
        orphan_count += 1

# --------------------------------------------------------------------------- #
# Sort by priority_score descending
entries.sort(key=lambda e: e["priority_score"], reverse=True)

# Write JSON output
with open(sys.argv[4], 'w', encoding='utf-8') as f:
    json.dump(entries, f, indent=2)

# Print top ten rules
print("top 10 rules by priority_score")
for i, rec in enumerate(entries[:10], start=1):
    print(f" {i}  {rec['priority_score']:<6.1f}  {rec['rule_id']}")

print(f"\norphan rules (no risk scenario covers) : {orphan_count}")
print("rule_prioritization.json written")
PY
"$RISK_REG" "$QUALITY" "$COVERAGE" "$OUT_JSON"
