#!/usr/bin/env bash
# 10-anomalies_auth.sh – flag auth‑related anomalies in the evaluation window

HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}
SUMMARY=$HANDOFF_DIR/baseline_summary.json
EVENTS=$HANDOFF_DIR/labeled_events.json
OUTFILE=$HANDOFF_DIR/anomalies_auth.json

python3 - "$SUMMARY" "$EVENTS" "$OUTFILE" <<'PY'
import json, sys
from datetime import datetime, timedelta
from collections import defaultdict, Counter

SUMMARY=sys.argv[1]
EVENTS=sys.argv[2]
OUTFILE=sys.argv[3]

def load_json(f):
    with open(f,'r',encoding='utf-8') as fh:
        return json.load(fh)

# --------------------------------------------------------------------------- #
summary = load_json(SUMMARY)
events  = []
with open(EVENTS,'r',encoding='utf-8') as fh:
    for l in fh:
        if not l.strip(): continue
        events.append(json.loads(l))

# baseline window and evaluation period from summary
eval_start = datetime.strptime(summary['evaluation_window']['start'],
                               "%Y-%m-%dT%H:%M:%SZ")
eval_end   = datetime.strptime(summary['evaluation_window']['end']  ,
                               "%Y-%m-%dT%H:%M:%SZ")

# --------------------------------------------------------------------------- #
# thresholds from summary
multiplier = summary['thresholds']['failure_rate_multiplier']['value']

# baseline data
known_accounts = set(summary['auth'].get('known_accounts',[]))
max_fail_1h    = summary['auth'].get('max_failures_1h_window',0)

# --------------------------------------------------------------------------- #
anomalies=[]

def add_anomaly(ts,host,user,ip,atype,bval,o_val,sev,event_ids):
    anomalies.append({
        "timestamp": ts,
        "host"     : host,
        "user"     : user,
        "src_ip"   : ip,
        "anomaly_type"   : atype,
        "baseline_value" : bval,
        "observed_value" : o_val,
        "severity"       : sev,
        "event_refs"     : event_ids
    })

# --------------------------------------------------------------------------- #
# 1. unknown_account
for e in events:
    if not (eval_start <= datetime.strptime(e['timestamp'],
                                             "%Y-%m-%dT%H:%M:%SZ") < eval_end):
        continue
    if e.get('canonical_label') != 'login_success':
        continue
    user = e.get('user')
    if not user or user in known_accounts:
        continue
    add_anomaly(e['timestamp'],e.get('hostname'),user,e.get('src_ip'),
                "unknown_account", None, None, 5, [e['event_id']])

# --------------------------------------------------------------------------- #
# 2. failure_rate_burst – compute per‑ip hourly buckets
fail_by_ip_hour=defaultdict(Counter)
for e in events:
    if not (eval_start <= datetime.strptime(e['timestamp'],
                                             "%Y-%m-%dT%H:%M:%SZ") < eval_end):
        continue
    if e.get('canonical_label') != 'login_failure':
        continue
    ip=e.get('src_ip')
    hour= datetime.strptime(e['timestamp'],"%Y-%m-%dT%H:%M:%SZ").replace(minute=0,second=0,microsecond=0)
    fail_by_ip_hour[ip][hour] += 1

for ip,hours in fail_by_ip_hour.items():
    for hour,count in hours.items():
        if count > max_fail_1h * multiplier:
            add_anomaly(hour.strftime("%Y-%m-%dT%H:%M:%SZ"), None, None, ip,
                        "failure_rate_burst", max_fail_1h*multiplier, count,
                        4, [])
# --------------------------------------------------------------------------- #
# 3. offhours_login
# Build baseline login hours per user
baseline_login_hours=defaultdict(set)
for e in events:
    if not (eval_start <= datetime.strptime(e['timestamp'],
                                             "%Y-%m-%dT%H:%M:%SZ") < eval_end):
        continue
    # use baseline auth window for reference
    if e.get('canonical_label') == 'login_success':
        user=e.get('user')
        hour=datetime.strptime(e['timestamp'],"%Y-%m-%dT%H:%M:%SZ").hour
        baseline_login_hours[user].add(hour)

for e in events:
    if not (eval_start <= datetime.strptime(e['timestamp'],
                                             "%Y-%m-%dT%H:%M:%SZ") < eval_end):
        continue
    if e.get('canonical_label') != 'login_success':
        continue
    user=e.get('user')
    hour=datetime.strptime(e['timestamp'],"%Y-%m-%dT%H:%M:%SZ").hour
    # business 6‑17 inclusive
    is_business = 6 <= hour <= 17
    has_only_business = baseline_login_hours.get(user, set()).issubset(set(range(6,18)))
    if not is_business and has_only_business:
        add_anomaly(e['timestamp'], e.get('hostname'), user, e.get('src_ip'),
                    "offhours_login", None, None, 3, [e['event_id']])

# --------------------------------------------------------------------------- #
# 4. privilege_escalation_surge
baseline_pe = summary['auth'].get('per_host',{}).get(summary['evaluation_window']['start'],{}).get('privilege_escalation',0)
# Actually baseline had zero if key missing
for e in events:
    if not (eval_start <= datetime.strptime(e['timestamp'],
                                             "%Y-%m-%dT%H:%M:%SZ") < eval_end):
        continue
    if e.get('canonical_label') != 'privilege_escalation':
        continue
    host=e.get('hostname')
    # count per host in evaluation window
    key=(host,e['timestamp'])
# simpler: just check baseline had zero and event occurs => anomaly
baseline_pe = summary['auth'].get('per_host',{}).get(host,{}).get('privilege_escalation',0)
if baseline_pe == 0:
    add_anomaly(e['timestamp'], host, e.get('user'), e.get('src_ip'),
                "privilege_escalation_surge", 0, 1, 6, [e['event_id']])

# --------------------------------------------------------------------------- #
# Write output
with open(OUTFILE,'w',encoding='utf-8') as fh:
    json.dump(anomalies,fh,indent=2)

# Summary printout
print(f"evaluation window  : {summary['evaluation_window']['start']} -> "
      f"{summary['evaluation_window']['end']}")
cnt_unknown = sum(1 for a in anomalies if a['anomaly_type']=='unknown_account')
cnt_burst   = sum(1 for a in anomalies if a['anomaly_type']=='failure_rate_burst')
cnt_off     = sum(1 for a in anomalies if a['anomaly_type']=='offhours_login')
cnt_pe      = sum(1 for a in anomalies if a['anomaly_type']=='privilege_escalation_surge')
print(f"unknown_account           : {cnt_unknown}")
print(f"failure_rate_burst        : {cnt_burst}")
print(f"offhours_login            : {cnt_off}")
print(f"privilege_escalation_surge: {cnt_pe}")
print(f"total anomalies           : {len(anomalies)}")
print("anomalies_auth.json written")
PY
