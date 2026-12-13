# MedDefense Detection Engineering Specification

## Purpose

The MedDefense Detection Engine is the single source of truth for all security alerts generated against our endpoints and network assets. This specification defines how rules are authored, validated, and prioritized so that analysts can trust the catalog’s coverage and risk alignment.

## Inputs

| Path                                                        | Description                                      | Environment Variable |
| ----------------------------------------------------------- | ------------------------------------------------ | -------------------- |
| `~/3x00_handoff/evidence_handoff/data/enriched_events.json` | Normalized event stream (NDJSON).                | `HANDOFF_DIR`        |
| `~/3x01_package/baselines/baseline_summary.json`            | Baseline window and threat‑technique mapping.    | `BASELINE_PKG`       |
| `~/3x02_assets/risk_register.json`                          | Threat scenario risk scores + ATT&CK techniques. | `ASSETS_DIR`         |
| `rules/sigma/*/*.yml`                                       | Sigma rule catalog (authoring standard).         | –                    |

The runner assumes all inputs are available locally; no external services are required.

## Rule Authoring Standard

- **Format** – YAML compliant with the official Sigma schema v1.0.0.
- **Required fields**: `id`, `title`, `status`, `description`, `logsource`, `selection` (or `detection`), `level`.
- **Naming convention** – prefix rule file name with a three‑digit ordinal, underscore, and descriptive slug (e.g., `001_ssh_brute_force.yml`).
- **ATT&CK tagging** – every rule must contain at least one `tags:` entry that references an ATT&CK technique ID (`attack.tXXXX` or `attack.XXXX`).
- **Versioning** – include a `meta` block with `author`, `created_at`, and `updated_at`.

The catalog is version‑controlled in Git; any change triggers automated CI tests.

## Execution Model

- **Runner** – `3-sigma_runner.sh`; accepts rule path, optional `--window start,end`, and flags (`--dry-run`, `--count-only`).
- **Preprocessing primitives** – the handoff JSON is parsed once per run; only events that satisfy the Sigma selection are evaluated. Aggregation (e.g., count per src_ip) is implemented in Python using built‑in data structures.
- **Window semantics** – time ranges are ISO‑8601 UTC, inclusive of `start`, exclusive of `end`. The default window is the baseline period; during production runs it is set to the current evaluation cycle (e.g., day 8).

No state is persisted between invocations; the engine is stateless and deterministic.

## Quality Thresholds

A rule must satisfy all three gates before shipping:

| Metric                                | Threshold            |
| ------------------------------------- | -------------------- |
| Precision                             | ≥ 0.90               |
| Recall                                | ≥ 0.75               |
| F1                                    | ≥ 0.80               |
| False‑Positive Rate (baseline window) | ≤ 10 events per week |

All thresholds are enforced by the `T13` quality verification step, which compares run results against `fp_baseline.json`.

## Tuning Protocol

1. **Identify noise** – if any false positives are detected during testing, inspect the event fields that caused the match.
2. **Refine selection** – add additional constraints or drop low‑signal attributes (e.g., exclude known benign hostnames).
3. **Re‑run CI** – execute the rule against both baseline and evaluation windows; ensure all gates remain satisfied.
4. **Document changes** – update the `meta.updated_at` timestamp and append a short note in `description`.
5. **Peer review** – another engineer validates the changes via the Reviewer Checklist before merging.

## Risk Ranking Model

Priority is derived from two components:

1. **Risk Score** – sum of `(likelihood × impact)` for every risk scenario whose ATT&CK technique list intersects the rule’s tags.
2. **Performance Weight** – multiply the risk score by the rule’s F‑1 (floored at 10 % of the risk score if F‑1 = 0).

The resulting `priority_score` is what the board uses to decide deployment order; higher scores indicate both high threat relevance and solid detection performance.

## Outputs

All matched events are emitted to `alert_queue.json` with this schema:

```json
{
  "rule_id": "string",
  "timestamp": "ISO8601",
  "hostname": "string",
  "user": "string",
  "event_refs": ["int"],
  "f1": "float",
  "priority_score": "float"
}
```

`alert_queue.json` is consumed by the downstream triage pipeline (`3x03`) which normalizes alerts, triggers SOAR playbooks, and feeds them into the SIEM.

## Failure Modes

| Mode                      | Symptom                                                | Likely Cause                                                          |
| ------------------------- | ------------------------------------------------------ | --------------------------------------------------------------------- |
| Mis‑matched fields        | Zero matches for a rule that should trigger            | Schema drift – field names changed in source logs.                    |
| Excessive false positives | Baseline FP count > 10                                 | Overly generic selection (e.g., matching all `cmd.exe` launches).     |
| No outputs on production  | Runner exits with “no matches” despite visible attacks | Incorrect evaluation window or environment variable misconfiguration. |

Each mode is surfaced in the CI logs; alerts are escalated to a dedicated ops channel.

## Reviewer Checklist

- [ ] Rule follows Sigma schema and includes required fields.
- [ ] File name matches `NNN_slug.yml` convention.
- [ ] ATT&CK tags present and correctly formatted.
- [ ] F‑1, precision, recall all meet thresholds in CI.
- [ ] False‑positive count ≤ 10 per week.
- [ ] Documentation updated (`meta.updated_at`, brief change note).

A pass of this checklist is required before a rule can be merged into the main catalog branch.

---
