# Initial Triage of Reported Emails

| Email  | From                                         | Subject                                                                        | SPF      | DKIM | DMARC | Class      | Priority  | Evidence                                                                                                               |
| ------ | -------------------------------------------- | ------------------------------------------------------------------------------ | -------- | ---- | ----- | ---------- | --------- | ---------------------------------------------------------------------------------------------------------------------- |
| **E1** | `newsletter@healthcare-education-weekly.com` | Your April newsletter: Medication reconciliation best practices                | pass     | pass | pass  | LEGITIMATE | P3-MEDIUM | SPF/DKIM/DMARC all pass; bulk‑newsletter content, no urgent language or links to unknown domains.                      |
| **E2** | `noreply@meddefense-portal.com`              | ACTION REQUIRED: Portal re-verification needed within 24 hours                 | fail     | none | fail  | SUSPICIOUS | P1-URGENT | SPF/DKIM/DMARC failure, urgent “within 24 hrs” pretext; link to external portal. Click confirmed by Diane Marsh.       |
| **E3** | `security@outlook-protection.com`            | Unusual sign‑in activity detected on your Microsoft 365 account                | pass     | pass | pass  | SUSPICIOUS | P2-HIGH   | Authenticated headers, but urgent call to verify and link to non‑microsoft domain. Typical social‑engineering pattern. |
| **E4** | `it-announcements@meddefense.com`            | Reminder: Quarterly password change window opens April 20                      | pass     | pass | pass  | LEGITIMATE | P3-MEDIUM | Internal sender, no urgency or suspicious links; standard IT notice.                                                   |
| **E5** | `invoices@medequip-supplies.net`             | Invoice INV‑2026‑04891 — Payment required within 7 days                        | softfail | none | fail  | SUSPICIOUS | P2-HIGH   | Soft‑SPF, missing DKIM/DMARC, payment link to external domain; invoice looks fabricated.                               |
| **E6** | `deals@canadian-pharma-discount.org`         | 90% OFF Viagra, Cialis, Xanax — No prescription needed!!!                      | softfail | none | fail  | SPAM       | P4-LOW    | Aggressive sales language, high spam‑score, no authentication; classic bulk phishing.                                  |
| **E7** | `hr-notifications@meddefense-benefits.org`   | Open Enrollment closes TOMORROW – action required                              | fail     | none | fail  | SUSPICIOUS | P2-HIGH   | SPF/DKIM/DMARC failure, urgent deadline, link to external domain; likely spoof.                                        |
| **E8** | `HC3@hhs.gov`                                | [HC3 ALERT — TLP:CLEAR] Active phishing campaign targeting regional healthcare | pass     | pass | pass  | LEGITIMATE | P3-MEDIUM | Authenticated HHS advisory; no malicious content, but urgent informational notice.                                     |

## Triage Summary

- **SPAM:** 1 (E6)
- **SUSPICIOUS:** 4 (E2, E3, E5, E7)
- **LEGITIMATE:** 3 (E1, E4, E8)

**Highest priority:** _E2 – P1‑URGENT_ (Diane Marsh clicked the link).
