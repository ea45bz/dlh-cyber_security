# MedDefense Tool-Agnostic Investigation Playbook v1

---

## Purpose

Guide Tier‑1 analysts through a consistent evidence‑collection and triage flow that works on any SIEM.  
Provide parallel CLI and dashboard paths so the same steps remain valid when platforms change.

---

## Scope

Covers **authentication, process, network, and file** incident investigations that follow the baseline‑driven workflow.  
Excludes threat‑intel research, reverse engineering, or post‑mortem forensics beyond the alert’s scope.

---

## Inputs

Analyst must have read access to:

1. `enriched_events.json` (normalized events)
2. Asset inventory (`asset_inventory.json`)
3. Baseline summary (`baseline_summary.json`)
4. Detection catalog (`rules/sigma/`, `rule_prioritization.json`)
5. Triage package (`alert_queue.json`, `ticketing_templates.md`)
6. IOC context (`ioc_context.json`)

All files are stored under the project’s root directories and are immutable during an investigation.

---

## Workflow Steps

| #                                                                                                             | CLI Action (jq / Sigma)                                                                         | Dashboard Path (KQL / Lucene)                                   |
| ------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------- | --------------------------------------------------------------- |
| 1                                                                                                             | **Identify scenario** – filter events by `scenario_id` or tags.                                 |
| &nbsp;&nbsp;`jq -c '.[]                                                                                       | select(.scenario_id=="scenario_a")' enriched_events.json`                                       | **Search** – `scenario:a OR alert:scenario_a` in the search bar |
| 2                                                                                                             | **Apply baseline window** – restrict to first 7 days (baseline) or eval window.                 |
| &nbsp;&nbsp;`jq -c '.[]                                                                                       | select(.timestamp >= "2026‑03‑18T00:00:00Z" and .timestamp < "2026‑03‑25T00:00:00Z")'`          | **Time picker** – set start/end timestamps                      |
| 3                                                                                                             | **Filter by event type** (e.g., Sysmon EID 10).                                                 |
| &nbsp;&nbsp;`jq -c '.[]                                                                                       | select(.event_id==10)'`                                                                         | **Field filter** – `event_id:10`                                |
| 4                                                                                                             | **Aggregate** to find key attributes (host, user, src_ip).                                      |
| &nbsp;&nbsp;`jq -s 'group_by(.hostname)                                                                       | map({host:first.hostname, count:length})'`                                                      | **Aggregation** – use the “Bar” or “Metric” visualisation       |
| 5                                                                                                             | **Cross‑reference IOC** – look up IP/hostname in `ioc_context.json`.                            |
| &nbsp;&nbsp;`jq -c 'select(.source.ip=="203.0.113.42")' ioc_context.json`                                     | **Threat‑intel panel** – add threat feed, click the IP                                          |
| 6                                                                                                             | **Validate against baseline** – compare counts/ratios to thresholds in `baseline_summary.json`. |
| &nbsp;&nbsp;`jq -c 'select(.login_failure / .login_success > 3)'`                                             | **Rule comparison** – use the “Event Details” pane                                              |
| 7                                                                                                             | **Create finding** – format according to locked schema.                                         |
| &nbsp;&nbsp;`jq --null-input '{finding_id:"scenario_a_cli", scenario_id:"scenario_a", interface:"cli", ...}'` | **Export JSON** – Save under `findings/`                                                        |
| 8                                                                                                             | **Review & close** – open the finding in triage queue, set status to “closed”, add notes.       | **Triage screen** – mark as “Resolved” and attach evidence      |

---

## Field Name Translation Table

| Normalized Field  | Wazuh Field (Linux) | Wazuh Field (Windows) |
| ----------------- | ------------------- | --------------------- |
| `timestamp`       | `@timestamp`        | `Timestamp`           |
| `hostname`        | `agent.name`        | `Hostname`            |
| `src_ip`          | `source.ip`         | `SourceIP`            |
| `dst_ip`          | `destination.ip`    | `DestinationIP`       |
| `event_category`  | `log.source`        | `EventID`             |
| `canonical_label` | `detected.label`    | `ThreatName`          |
| `user`            | `user.name`         | `Account`             |
| `process_name`    | `process.name`      | `ProcessName`         |
| `event_id`        | `log.id`            | `EventID`             |
| `fields_touched`  | –                   | –                     |

_Only the first ten common fields are shown; other mappings can be found in the project documentation._

---

## Query Decomposition Rule

A query is split into three parts: **Filter**, **Aggregation**, and **Time Window**. Expressed in four syntaxes:

| Part                   | jq example                                           | Sigma rule fragment              | KQL                                     | Lucene                                    |
| ---------------------- | ---------------------------------------------------- | -------------------------------- | --------------------------------------- | ----------------------------------------- |
| Filter (field = value) | `.[]                                                 | select(.src_ip=="203.0.113.42")` | `selection: src_ip = "203.0.113.42"`    | `source.ip:"203.0.113.42"`                | `source.ip:"203.0.113.42"` |
| Aggregation (group by) | `group_by(.hostname)`                                | `aggregation: group by hostname` | _use “by” clause_                       | _not directly supported – use field list_ |
| Time Window            | `select(.timestamp >= $start and .timestamp < $end)` | `timespan: $start to $end`       | `@timestamp:[2026-03-18 TO 2026-03-25]` | `@timestamp:[2026-03-18 TO 2026-03-25]`   |

Always chain the three in order: filter → aggregation → time window.

---

## Finding Schema

_All findings must include the following keys (short form):_

- `finding_id`
- `scenario_id`
- `interface` (`cli` | `wazuh_export`)
- `investigation_start`
- `investigation_end`
- `time_to_first_answer_seconds`
- `actions` (ordered list)
- `fields_touched` (list of field names)
- `event_refs` (array of event identifiers)
- `attack_techniques` (array of ATT&CK IDs)
- `hypothesis`
- `confidence` (`low` | `medium` | `high`)
- `created_at`

All timestamps are ISO 8601 UTC.

---

## Exit Criteria

The investigation is complete when:

1. A finding JSON that satisfies the schema is stored in `findings/`.
2. The finding’s confidence is at least **medium** (or higher if evidence warrants).
3. All required actions (`actions` list) have been performed or noted.

No further evidence will be gathered unless new alerts appear during the same evaluation window.

---

## Known Pitfalls

1. **Field mismatch** – Normalized fields may not map 1:1 to Wazuh names; always double‑check the translation table before querying.
2. **Time‑zone drift** – SIEM dashboards often default to local time; use UTC (`Z` suffix) when filtering.
3. **Baseline gaps** – Some hosts lack baseline data; in such cases treat any event as _unknown_ and flag for further review.

---
