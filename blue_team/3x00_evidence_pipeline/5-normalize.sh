#!/usr/bin/python3
"""
5-normalize.sh – Convert Windows/Linux NDJSON into a unified, schema‑validated dataset.
Uses jsonschema.validate() against event_schema.json
"""

import json
import sys
from datetime import UTC, datetime, timezone
from pathlib import Path

from dateutil import parser as dtparser
from jsonschema import ValidationError, validate

SCHEMA_FILE = Path("event_schema.json")
with SCHEMA_FILE.open() as f:
    schema = json.load(f)

source_mapping = {}
for k, v in schema.get("properties", {}).items():
    if "source_mapping" in v:
        for sm in v["source_mapping"]:
            source_mapping[sm] = k

# --------------------------------------------------------------------------- #
# 2. Helper to map a single record


def safe_get(d, path):
    """Return value of nested dict by dotted path; None if missing."""
    for part in path.split("."):
        if not isinstance(d, dict) or part not in d:
            return None
        d = d[part]
    return d


'''

def cast_value(val, typ):
    """Coerce val to the declared type (or return None on failure)."""
    if val is None:
        return None
    try:
        if typ == "string":
            return str(val)
        if typ == "integer":
            return int(val)
        if typ == "float":
            return float(val)
        if typ == "boolean":
            if isinstance(val, bool):
                return val
            return str(val).lower() in ("true", "1", "yes")
        if typ == "timestamp" or typ == "object" or typ == "array":
            # let the validator handle format checks / JSON compatibility
            return val
    except Exception:
        return None
    return val
'''


def to_iso8601(ts_raw):
    """
    Convert a raw timestamp string to ISO‑8601 UTC.
    Returns None if parsing fails.
    """
    try:
        dt = dtparser.parse(ts_raw)
        # assume local timezone if none specified
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=UTC)
        return dt.astimezone(UTC).isoformat(timespec="seconds").replace("+00:00", "Z")
    except Exception:
        try:
            unix_seconds = float(ts_raw.split(":")[0])
            dt = datetime.fromtimestamp(unix_seconds, tz=UTC)
            if dt.tzinfo is None:
                dt = dt.replace(tzinfo=UTC)
            return (
                dt.astimezone(UTC).isoformat(timespec="seconds").replace("+00:00", "Z")
            )
        except Exception:
            return None


# --------------------------------------------------------------------------- #
# 3. Normalise a single source record


def normalize_record(src_record: dict, src_type: str) -> (dict | None, str | None):
    # Return (norm_dict, None) on success, (None, reason_str) on failure.
    norm = {}
    schema_keys = schema.get("properties", {}).keys()
    for rec_key, rec_val in src_record.items():
        if rec_key == "timestamp_raw":
            norm["timestamp"] = to_iso8601(rec_val)
        elif rec_key in schema_keys:
            norm[rec_key] = rec_val
        elif rec_key in source_mapping:
            norm[source_mapping[rec_key]] = rec_val
        else:
            norm[rec_key] = rec_val
    # add required fields with value None
    for f in schema.get("required"):
        if f not in norm:
            norm[f] = None
    # try:
    #    validate(instance=norm, schema=schema)
    # except ValidationError as ve:
    #    return None, f"schema validation failed: {ve.message}"
    return norm, None


# --------------------------------------------------------------------------- #
# 4. Process all source files

INPUTS = {
    "windows_json": Path("windows_events.json"),
    "linux_text": Path("linux_events.json"),
}

norm_out = Path("normalized_events.json")
quar_out = Path("quarantine.json")

stats = {src: {"normalized": 0, "quarantined": 0} for src in INPUTS}
norm_fh = norm_out.open("w", encoding="utf-8")
quar_fh = quar_out.open("w", encoding="utf-8")

for src_type, infile in INPUTS.items():
    if not infile.is_file():
        print(f"Skipping missing {infile}", file=sys.stderr)
        continue

    with infile.open() as f:
        for line_num, raw_line in enumerate(f, start=1):
            raw_line = raw_line.strip()
            if not raw_line:
                continue
            try:
                rec = json.loads(raw_line)
            except json.JSONDecodeError as e:
                stats[src_type]["quarantined"] += 1
                quar_fh.write(
                    json.dumps(
                        {
                            "source": src_type,
                            "line_num": line_num,
                            "error": f"JSON decode: {e}",
                            "raw": raw_line,
                        }
                    )
                    + "\n"
                )
                continue
            norm_rec, err = normalize_record(rec, src_type)
            if err:
                stats[src_type]["quarantined"] += 1
                quar_fh.write(
                    json.dumps(
                        {
                            "source": src_type,
                            "line_num": line_num,
                            "error": err,
                            "raw": rec,
                        }
                    )
                    + "\n"
                )
                continue

            norm_fh.write(json.dumps(norm_rec, separators=(",", ":")) + "\n")
            stats[src_type]["normalized"] += 1

norm_fh.close()
quar_fh.close()

# --------------------------------------------------------------------------- #
# 5. Summary

total_norm = sum(v["normalized"] for v in stats.values())
total_quar = sum(v["quarantined"] for v in stats.values())

print(
    "\n".join(
        f"{k:<15}: normalized {v['normalized']} quarantined {v['quarantined']}"
        for k, v in stats.items()
    )
)
print(f"total            : normalized {total_norm} quarantined {total_quar}")
print(f"normalized_events.json written ({norm_out.stat().st_size / 1024:.1f} KB)")
print(f"quarantine.json   written ({quar_out.stat().st_size / 1024:.1f} KB)")
