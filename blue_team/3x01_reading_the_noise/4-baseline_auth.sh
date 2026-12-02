#!/bin/bash
# 4-baseline_auth.sh – build an authentication baseline from the labeled events

HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}
INFILE=$HANDOFF_DIR/labeled_events.json
OUTFILE=$HANDOFF_DIR/baseline_auth.json

# Number of days to include in the baseline (default 7)
BASELINE_DAYS=${BASELINE_DAYS:-7}

python3 - "$INFILE" "$OUTFILE" "$BASELINE_DAYS" <<'PY'
import json, sys, os
from datetime import datetime, timedelta
from collections import defaultdict, Counter

INFILE = sys.argv[1]
OUTFILE = sys.argv[2]
BASELINE_DAYS = int(sys.argv[3])

# --------------------------------------------------------------------------- #
def iso_to_dt(ts):
    """Parse ISO‑8601 string to datetime (UTC)."""
    return datetime.strptime(ts, "%Y-%m-%dT%H:%M:%SZ")

# --------------------------------------------------------------------------- #
# 1. Load all events
events = []
with open(INFILE,'r',encoding='utf-8') as f:
    for line in f:
        if not line.strip(): continue
        try:
            ev = json.loads(line)
        except Exception:
            continue
        events.append(ev)

if not events:
    print("No events found", file=sys.stderr)
    sys.exit(1)

# 2. Determine baseline window
ts_list = [iso_to_dt(e['timestamp']) for e in events]
start = min(ts_list)
end   = start + timedelta(days=BASELINE_DAYS)

print(f"baseline window : {start.strftime('%Y-%m-%dT%H:%M:%SZ')} -> "
      f"{end.strftime('%Y-%m-%dT%H:%M:%SZ')}")
# --------------------------------------------------------------------------- #
# 3. Filter events that fall into the window
window_events = [e for e in events if start <= iso_to_dt(e['timestamp']) < end]

print(f"hosts           : {len(set(e.get('hostname') for e in window_events))}")

# --------------------------------------------------------------------------- #
# 4. Per‑host counters
labels_of_interest = {"login_success","login_failure","logout",
                      "account_lockout","privilege_escalation"}
per_host = defaultdict(lambda: Counter())
for e in window_events:
    if e.get('canonical_label') in labels_of_interest:
        per_host[e.get('hostname', 'unknown')][e['canonical_label']] += 1

# --------------------------------------------------------------------------- #
# 5. Per‑user success/failure
per_user = defaultdict(lambda: {'successes':0,'failures':0})
for e in window_events:
    if e.get('canonical_label') == "login_success":
        per_user[e.get('user', 'unknown')]['successes'] += 1
    elif e.get('canonical_label') == "login_failure":
        per_user[e.get('user', 'unknown')]['failures'] += 1

# --------------------------------------------------------------------------- #
# 6. Known accounts list
known_accounts = sorted({u for u in per_user.keys() if u != 'unknown'})
print(f"known accounts  : {len(known_accounts)}")

# --------------------------------------------------------------------------- #
# 7. Business/off‑hour averages
def hour_bucket(dt):
    return dt.replace(minute=0,second=0,microsecond=0)

# Build a mapping hour -> (successes, failures)
h_stats = defaultdict(lambda: {'succ':0,'fail':0})
for e in window_events:
    ts = iso_to_dt(e['timestamp'])
    h = hour_bucket(ts)
    if e.get('canonical_label') == 'login_success':
        h_stats[h]['succ'] += 1
    elif e.get('canonical_label') == 'login_failure':
        h_stats[h]['fail'] += 1

# Determine the range of hours in window (for division)
hours_in_window = set(h for h,_ in h_stats.items())
total_hours = len(hours_in_window)

if total_hours == 0:
    b_success_avg=b_fail_avg=o_success_avg=o_fail_avg=0
else:
    # Business: 06-17 inclusive
    business_hours = [h for h in hours_in_window if 6 <= h.hour <= 17]
    off_hours      = [h for h in hours_in_window if (18 <= h.hour <= 23) or (0 <= h.hour <= 5)]

    def avg_from_list(hour_list):
        succ=sum(h_stats[h]['succ'] for h in hour_list)
        fail=sum(h_stats[h]['fail'] for h in hour_list)
        hrs=len(hour_list)
        return (succ/hrs if hrs else 0, fail/hrs if hrs else 0)

    b_success_avg,b_fail_avg = avg_from_list(business_hours)
    o_success_avg,o_fail_avg = avg_from_list(off_hours)

print(f"business hours  : {b_success_avg:.1f} success/h  |  {b_fail_avg:.1f} failure/h")
print(f"off hours       : {o_success_avg:.1f} success/h  |  {o_fail_avg:.1f} failure/h")

# --------------------------------------------------------------------------- #
# 8. Max failures in any 1‑hour window from a single src_ip
failure_by_src_hour = defaultdict(int)
for e in window_events:
    if e.get('canonical_label') == 'login_failure':
        src_ip = e.get('src_ip')
        if not src_ip: continue
        ts = iso_to_dt(e['timestamp'])
        hour_start = ts.replace(minute=0,second=0,microsecond=0)
        key=(src_ip,hour_start)
        failure_by_src_hour[key] += 1

max_fail_1h = max(failure_by_src_hour.values()) if failure_by_src_hour else 0
print(f"max 1h src_ip failures : {max_fail_1h}")

# --------------------------------------------------------------------------- #
# 9. Assemble output JSON
output = {
    "window": {"start": start.strftime('%Y-%m-%dT%H:%M:%SZ'),
               "end": end.strftime('%Y-%m-%dT%H:%M:%SZ')},
    "per_host": {h: dict(cnt) for h,cnt in per_host.items()},
    "per_user": [{ "user":u, "successes":cnt['successes'], "failures":cnt['failures']}
                 for u,cnt in per_user.items()],
    "known_accounts": known_accounts,
    "business_hours_avg": {"success_per_hour": b_success_avg,
                           "failure_per_hour": b_fail_avg},
    "offhours_avg": {"success_per_hour": o_success_avg,
                     "failure_per_hour": o_fail_avg},
    "max_failures_1h_window": max_fail_1h
}

with open(OUTFILE,'w',encoding='utf-8') as f:
    json.dump(output,f,indent=2)

print(f"baseline_auth.json written")
PY

exit 0
