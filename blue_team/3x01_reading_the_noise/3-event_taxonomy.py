#!/usr/bin/python3

import json
import sys
from collections import Counter

INFILE = "../3x00_handoff/evidence_handoff/data/enriched_events.json"
TAXONOMY_OUT = "../3x00_handoff/evidence_handoff/event_taxonomy.json"
LABELED_OUT = "../3x00_handoff/evidence_handoff/labeled_events.json"

# --------------------------------------------------------------------------- #
# Define the taxonomy – a list of rules.
#
# A rule is:
#   {"source_type":"…", "match":{field:value,...}, "label":"canonical_label"}
#   * value may be an exact match or a substring match when surrounded by '*'.
#   * An empty string in a value simply requires the field to exist and be truthy.
#
rules = [
    # Windows authentication
    {"source_type": "windows", "match": {"event_id": 4624}, "label": "login_success"},
    {"source_type": "windows", "match": {"event_id": 4625}, "label": "login_failure"},
    {"source_type": "windows", "match": {"event_id": 4647}, "label": "logout"},
    {"source_type": "windows", "match": {"event_id": 4740}, "label": "account_lockout"},
    {
        "source_type": "windows",
        "match": {"event_id": 4672},
        "label": "privilege_escalation",
    },
    # Windows process events
    {"source_type": "windows", "match": {"event_id": 4688}, "label": "process_start"},
    {"source_type": "windows", "match": {"event_id": 4689}, "label": "process_stop"},
    {
        "source_type": "windows",
        "match": {"event_id": 4688, "parent_process_name": ""},
        "label": "child_process_spawn",
    },
    # Linux authentication – simple text match in raw_message
    {
        "source_type": "linux",
        "match": {"raw_message": "*Accepted password*"},
        "label": "login_success",
    },
    {
        "source_type": "linux",
        "match": {"raw_message": "*Failed password*"},
        "label": "login_failure",
    },
    {
        "source_type": "linux",
        "match": {"raw_message": "*session closed for user*"},
        "label": "logout",
    },
    {
        "source_type": "linux",
        "match": {
            "raw_message": "*pam_unix(account:account): session opened for user *"
        },
        "label": "account_lockout",
    },
    # Linux privilege escalation – auditd key
    {
        "source_type": "linux",
        "match": {"audit_type": "USER_PRIVILEGE"},
        "label": "privilege_escalation",
    },
    # Linux process events
    {
        "source_type": "linux",
        "match": {"raw_message": "*execve*"},
        "label": "process_start",
    },
    {
        "source_type": "linux",
        "match": {"raw_message": "*exited with status*"},
        "label": "process_stop",
    },
    {
        "source_type": "linux",
        "match": {"parent_process_name": ""},
        "label": "child_process_spawn",
    },
    # Sensitive file I/O (very small example)
    {
        "source_type": "linux",
        "match": {"raw_message": "*open* /etc/shadow*"},
        "label": "file_read_sensitive",
    },
    {
        "source_type": "linux",
        "match": {"raw_message": "*write* /etc/shadow*"},
        "label": "file_write_sensitive",
    },
    {
        "source_type": "linux",
        "match": {"raw_message": "*chmod*"},
        "label": "file_permission_change",
    },
    # Network events – placeholders
    {
        "source_type": "windows",
        "match": {"event_id": 3},
        "label": "network_connection_outbound",
    },
    {
        "source_type": "suricata",
        "match": {"alert_signature": ""},
        "label": "network_alert",
    },
    {
        "source_type": "firewall",
        "match": {"action": "BLOCK"},
        "label": "network_blocked",
    },
]


# --------------------------------------------------------------------------- #
def match_rule(event, rule):
    """Return True if event matches the rule."""
    if event.get("source_type") != rule["source_type"]:
        return False
    for k, v in rule["match"].items():
        ev = event.get(k)
        # substring/contains test: "*foo*"
        if isinstance(v, str) and v.startswith("*") and v.endswith("*"):
            sub = v[1:-1]
            if not (ev and sub in str(ev)):
                return False
        elif v == "":
            if not ev:
                return False  # just require the field to exist / be truthy
        else:
            if str(ev) != str(v):
                return False
    return True


# --------------------------------------------------------------------------- #
label_counts = Counter()
total_events = 0
unlabeled = 0

with (
    open(INFILE, "r", encoding="utf-8") as fin,
    open(LABELED_OUT, "w", encoding="utf-8") as fout,
):
    for line in fin:
        if not line.strip():
            continue
        try:
            ev = json.loads(line)
        except Exception:
            continue  # skip malformed lines

        total_events += 1
        label = None
        for r in rules:
            if match_rule(ev, r):
                label = r["label"]
                break

        if not label:
            label = "unlabeled"
            unlabeled += 1
        else:
            label_counts[label] += 1

        ev["canonical_label"] = label
        fout.write(json.dumps(ev, separators=(",", ":"), ensure_ascii=False) + "\n")

# --------------------------------------------------------------------------- #
# Write taxonomy file
with open(TAXONOMY_OUT, "w", encoding="utf-8") as tf:
    json.dump(rules, tf, indent=2)

# --------------------------------------------------------------------------- #
print(f"taxonomy rules         : {len(rules)}")
print(f"records labeled        : {total_events - unlabeled}")
print(f"records unlabeled      : {unlabeled}")
print("canonical label distribution (top 10):")
for lbl, cnt in label_counts.most_common(10):
    print(f"  {lbl:<30} {cnt}")

print(f"event_taxonomy.json written")
print(f"labeled_events.json written")
