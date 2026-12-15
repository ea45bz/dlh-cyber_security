# MedDefense SOC Triage Methodology

## Classification Taxonomy

| Class              | Operational Definition                                                               | Example                                                                                                                                                    |
| ------------------ | ------------------------------------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **true_positive**  | Alert that represents a confirmed malicious activity.                                | The `010 credential_theft_chain` rule matched an SSH session from a non‑trusted IP and was corroborated by a `login_success` on the same host within 30 s. |
| **false_positive** | Alert that meets rule criteria but is benign or known to be safe.                    | The `003 interpreter_abuse` rule triggered on a scheduled PowerShell job used for daily backups, identified as legitimate in asset inventory.              |
| **benign**         | Non‑malicious activity with no threat intent, e.g., normal operational logs.         | A routine `systeminfo` command run by a user during routine diagnostics.                                                                                   |
| **escalated**      | Alert that requires additional context or external data to resolve; moved to Tier 2. | A `001 ssh_brute_force` event where the source IP is unknown and there is no prior login record for that host.                                             |

## Priority Ordering Rule

1. Sort alerts by descending **priority_score** from the queue.
2. Apply _override conditions_ in order:
   - Alerts with a `critical` band must be examined first regardless of score.
   - If two alerts share the same priority_band, the one with the earlier `event_summary.timestamp` is processed first.
3. Skip any alert already marked as `escalated` until Tier 2 completes review.

## Evidence Requirement

For each classification, collect the following from the enriched event (field names shown exactly):

- **true_positive** – `priority_score`, `event_summary.src_ip`, `event_summary.dst_ip`, `asset_context.owner`, `attack_techniques`.
- **false_positive** – `asset_context.criticality`, `rule_title` explanation, `evidence_hash`.
- **benign** – `rule_level`, `event_summary.hostname`, any `canonical_label` that is not a known malicious indicator.
- **escalated** – All of the above plus a link to the related event in `alert_queue.json`.

All evidence must be stored in the incident ticket and referenced by ticket ID.

## Escalation Criteria

A Tier‑1 analyst escalates when **all** of the following are true:

- The alert’s `priority_band` is _high_ or _critical_ AND
- `event_summary.hostname` does not appear in the asset inventory’s _trusted_hosts_ list, OR
- The source IP (`src_ip`) has never been seen in any previous successful login event for that host, OR
- The `attack_techniques` list contains an `attack.t1110.*` (brute‑force) tag but the rule’s `count()` condition is < 5, indicating a partial match.

If any of these predicates are satisfied, create an **Escalation** ticket and move the alert to Tier 2.

## SLA

| Priority Band | Time Budget             |
| ------------- | ----------------------- |
| critical      | 15 minutes              |
| high          | 30 minutes              |
| medium        | 60 minutes              |
| low           | Same day (end of shift) |

If an alert is not processed within its band’s time budget, it is automatically escalated.

## Documentation Standard

All tickets must include the following mandatory fields:

- Ticket ID
- Alert ID(s) referenced
- Classification (`true_positive`, `false_positive`, etc.)
- Priority Band and Score
- Evidence Summary (JSON snippet of required fields)
- Analyst Notes & Decision Reasoning
- Timestamp of action (triage, escalation, closure)

Checklist:

1. [ ] Ticket ID present.
2. [ ] Alert IDs listed.
3. [ ] Classification set.
4. [ ] Priority band and score recorded.
5. [ ] Evidence JSON included.
6. [ ] Analyst notes added.
7. [ ] Timestamp logged.

This methodology ensures consistency, auditability, and a clear path for dispute resolution across the SOC team.
