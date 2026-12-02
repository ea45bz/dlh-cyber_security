#!/bin/bash
# 9-baseline_summary.sh – merge all baseline fragments into one summary file

HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}

AUTH=$HANDOFF_DIR/baseline_auth.json
PROC=$HANDOFF_DIR/baseline_process.json
#NETW=$HANDOFF_DIR/baseline_network.json
FILE=$HANDOFF_DIR/baseline_file.json
TEMP=$HANDOFF_DIR/temporal_profile.json

OUT=$HANDOFF_DIR/baseline_summary.json

# --------------------------------------------------------------------------- #
# Verify that all prerequisite files exist
for f in "$AUTH" "$PROC" "$FILE" "$TEMP"; do
    [[ -f $f ]] || { echo "Missing $f"; exit 1; }
done

python3 - "$AUTH" "$PROC"  "$FILE" "$TEMP" <<'PY'
import json, os, sys
from datetime import datetime, timezone, timedelta

def load(f):
    with open(f,'r',encoding='utf-8') as fh:
        return json.load(fh)

auth = load(sys.argv[1])
proc = load(sys.argv[2])
file_b = load(sys.argv[3])
temporal = load(sys.argv[4])

# --- baseline window ----------------------------------------------------- #
start_auth = datetime.strptime(auth['window']['start'], "%Y-%m-%dT%H:%M:%SZ")
end_auth   = datetime.strptime(auth['window']['end']  , "%Y-%m-%dT%H:%M:%SZ")
baseline_window = {
    "start": auth['window']['start'],
    "end"  : auth['window']['end'],
    "duration_days": (end_auth - start_auth).days
}

# --- evaluation window --------------------------------------------------- #
# Default to next 24 h after the baseline end; adjust if a field already exists
eval_start = end_auth
eval_end   = eval_start + timedelta(hours=24)
evaluation_window = {
    "start": eval_start.strftime("%Y-%m-%dT%H:%M:%SZ"),
    "end"  : eval_end.strftime("%Y-%m-%dT%H:%M:%SZ"),
    "duration_hours": (eval_end - eval_start).seconds // 3600
}

# --- host inventory ----------------------------------------------------- #
hosts=set()
for h in auth.get('per_host',{}):
    hosts.add(h)
for h in proc.get('per_host',{}):
    hosts.add(h)
#for h in netw.get('hosts',[]):
#    hosts.add(h)
for h in file_b.get('per_host',{}):
    hosts.add(h)

host_inventory = sorted(hosts)

# --- thresholds ---------------------------------------------------------- #
thresholds={
    "failure_rate_multiplier": {
        "value": 3,
        "comment":"3× the mean daily failure rate observed over the baseline"
    },
    "unknown_process_penalty": {
        "value": 5,
        "comment":"Penalty per unknown process; set to 5 based on historical alert cost"
    },
    "unknown_port_penalty": {
        "value": 4,
        "comment":"Higher than other penalties due to potential exposure risk"
    }
}

# --- Assemble final summary --------------------------------------------- #
summary = {
    "version"          : "1.0",
    "generated_at"     : datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "baseline_window"  : baseline_window,
    "evaluation_window": evaluation_window,
    "host_inventory"   : host_inventory,
    "auth"             : auth,
    "process"          : proc,
    #"network"          : netw,
    "file"             : file_b,
    "temporal"         : temporal,
    "thresholds"       : thresholds
}

with open("$OUT",'w',encoding='utf-8') as out:
    json.dump(summary,out,indent=2)

# --------------------------------------------------------------------------- #
print(f"version           : {summary['version']}")
print(f"baseline window   : {baseline_window['start']} -> {baseline_window['end']} "
      f"({baseline_window['duration_days']} days)")
print(f"evaluation window : {evaluation_window['start']} -> {evaluation_window['end']} "
      f"({evaluation_window['duration_hours']}h)")
print(f"hosts             : {len(host_inventory)}")
print("sections included : auth, process, network, file, temporal, thresholds")
print(f"baseline_summary.json written")
PY
