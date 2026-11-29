#!/usr/bin/env bash
# ------------------------------------------------------------------
# 8-data_quality.sh
#
# Reads:   normalized_events.json          (NDJSON)
# Produces:
#   cleaned_events.json   – NDJSON, all records that survived cleaning
#   cleaning_log.json     – JSON array of every correction
#
# ------------------------------------------------------------------

set -euo pipefail

INFILE="normalized_events.json"
OUT_CLEANED="cleaned_events.json"
OUT_LOG="cleaning_log.json"

if [[ ! -f $INFILE ]]; then
    echo "❌  File not found: $INFILE" >&2
    exit 1
fi

# ------------------------------------------------------------------
# Python cleaning script
python3 - "$INFILE" "$OUT_CLEANED" "$OUT_LOG" <<'PY'
import json, sys, datetime, re
from dateutil import parser
from collections import defaultdict

INFILE = sys.argv[1]
TMP_CLEANED = sys.argv[2]
TMP_LOG = sys.argv[3]

# Counters used for the final summary
stats = {
    "malformed_timestamps": {"detected":0,"repaired":0,"dropped":0},
    "duplicates":           {"detected":0,"removed":0},
    "hostname_case":        {"normalized":0},
    "encoding_errors":      {"detected":0,"repaired":0},
    "suspected_wrong_tz":   {"flagged":0}
}

cleaned = []
log_entries = []

# Helper: try parsing ISO‑8601; return datetime or None
def parse_ts(ts_str):
    try:
        dt = parser.isoparse(ts_str)
        # normalize to UTC for comparison
        if dt.tzinfo is not None:
            dt = dt.astimezone(datetime.timezone.utc)
        else:
            dt = dt.replace(tzinfo=datetime.timezone.utc)
        return dt
    except Exception:
        return None

# Fallback formats – extend as needed
fallback_formats = [
    "%Y-%m-%dT%H:%M:%S.%fZ",
    "%Y-%m-%dT%H:%M:%SZ",
    "%Y-%m-%d %H:%M:%S",
    "%d/%b/%Y:%H:%M:%S %z"
]

def try_fallback(ts_str):
    for fmt in fallback_formats:
        try:
            dt = datetime.datetime.strptime(ts_str, fmt)
            if dt.tzinfo is None:
                dt = dt.replace(tzinfo=datetime.timezone.utc)
            return dt
        except Exception:
            continue
    return None

# First pass – read all records to find min/max timestamps
records = []
with open(INFILE, 'r', encoding='utf-8') as f:
    for line_no, line in enumerate(f, 1):
        if not line.strip():
            continue
        try:
            rec = json.loads(line)
        except json.JSONDecodeError as e:
            # malformed JSON – drop silently
            continue
        records.append((line_no, rec))

# Determine expected date range (min & max after successful parse)
parsed_times = []
for ln, rec in records:
    ts_raw = rec.get('timestamp')
    dt = parse_ts(ts_raw)
    if dt is None:
        dt = try_fallback(ts_raw)
    if dt:
        parsed_times.append(dt)

if not parsed_times:
    # nothing to process
    sys.exit(0)

min_dt, max_dt = min(parsed_times), max(parsed_times)
twelve_hours = datetime.timedelta(hours=12)

# Keep track of duplicates
seen_keys = set()

for line_no, rec in records:
    original_rec = rec.copy()  # keep for logs

    # ------------------------------------------------------------------
    # Malformed timestamp – try repair
    ts_raw = rec.get('timestamp')
    dt_parsed = parse_ts(ts_raw)
    repaired_ts = None

    if not dt_parsed:
        stats["malformed_timestamps"]["detected"] += 1
        # attempt fallback formats
        dt_fallback = try_fallback(ts_raw)
        if dt_fallback:
            repaired_ts = dt_fallback.isoformat().replace('+00:00', 'Z')
            rec['timestamp'] = repaired_ts
            stats["malformed_timestamps"]["repaired"] += 1
            log_entries.append({
                "defect_type":"malformed timestamp",
                "original_value":ts_raw,
                "corrected_value":repaired_ts,
                "record_id":line_no,
                "reason":"fallback format repair"
            })
        else:
            # cannot repair – drop
            stats["malformed_timestamps"]["dropped"] += 1
            log_entries.append({
                "defect_type":"malformed timestamp",
                "original_value":ts_raw,
                "corrected_value":None,
                "record_id":line_no,
                "reason":"unrepairable"
            })
            continue  # skip to next record

    # ------------------------------------------------------------------
    # Duplicate detection – based on timestamp, hostname, source_type, raw_message
    key = (rec.get('timestamp'), rec.get('hostname'),
           rec.get('source_type'), rec.get('raw_message'))
    if key in seen_keys:
        stats["duplicates"]["detected"] += 1
        stats["duplicates"]["removed"] += 1
        log_entries.append({
            "defect_type":"duplicate",
            "original_value":json.dumps(rec, ensure_ascii=False),
            "corrected_value":None,
            "record_id":line_no,
            "reason":"duplicate event"
        })
        continue
    seen_keys.add(key)

    # ------------------------------------------------------------------
    # Hostname case normalization
    hostname = rec.get('hostname')
    if hostname and hostname != hostname.lower():
        stats["hostname_case"]["normalized"] += 1
        log_entries.append({
            "defect_type":"hostname case",
            "original_value":hostname,
            "corrected_value":hostname.lower(),
            "record_id":line_no,
            "reason":"normalised to lowercase"
        })
        rec['hostname'] = hostname.lower()

    # ------------------------------------------------------------------
    # Encoding error detection & repair
    raw_msg = rec.get('raw_message', '')
    if '\\ufffd' in raw_msg or any(ord(c) > 127 for c in raw_msg):
        stats["encoding_errors"]["detected"] += 1
        try:
            repaired = raw_msg.encode('latin-1').decode('utf-8')
            rec['raw_message'] = repaired
            stats["encoding_errors"]["repaired"] += 1
            log_entries.append({
                "defect_type":"encoding error",
                "original_value":raw_msg,
                "corrected_value":repaired,
                "record_id":line_no,
                "reason":"latin-1 → utf‑8 repair"
            })
        except Exception:
            # keep original but still log
            pass

    # ------------------------------------------------------------------
    # Time‑zone consistency – flag if out of expected range >12h
    dt_final = parse_ts(rec['timestamp'])
    if not dt_final:
        dt_final = try_fallback(rec['timestamp'])
    if dt_final and (dt_final < min_dt - twelve_hours or dt_final > max_dt + twelve_hours):
        stats["suspected_wrong_tz"]["flagged"] += 1
        log_entries.append({
            "defect_type":"suspected wrong timezone",
            "original_value":rec['timestamp'],
            "corrected_value":None,
            "record_id":line_no,
            "reason":"outside expected range (>12h)"
        })
        # keep record

    # ------------------------------------------------------------------
    cleaned.append(rec)

# Write outputs
with open(TMP_CLEANED, 'w', encoding='utf-8') as f:
    for rec in cleaned:
        json.dump(rec, f, ensure_ascii=False)
        f.write('\n')

with open(TMP_LOG, 'w', encoding='utf-8') as f:
    json.dump(log_entries, f, indent=2, ensure_ascii=False)

# Print statistics – used by the wrapper script
print("malformed timestamps   : detected {detected} repaired {repaired} dropped {dropped}".format( **stats['malformed_timestamps']))
print("duplicates             :  detected {detected}   removed  {removed}".format( **stats['duplicates']))
print("hostname case          :  normalized {normalized}".format( **stats['hostname_case']))
print("encoding errors        :  detected {detected}   repaired {repaired}".format( **stats['encoding_errors']))
print("suspected wrong tz     :  flagged    {flagged}".format( **stats['suspected_wrong_tz']))
print("cleaned_events.json    written")
print("cleaning_log.json      written")
PY
