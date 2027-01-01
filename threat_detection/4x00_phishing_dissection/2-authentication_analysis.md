## Email 1 — healthcare-education-weekly.com

- **SPF:** pass – The sending IP (198.51.100.42) is listed in the domain’s SPF record.
- **DKIM:** pass – Message carries a valid DKIM signature from `healthcare‑education‑weekly.com`.
- **DMARC:** pass – DMARC policy accepts authenticated mail; the From: domain matches the signing domain.
- **Authentication verdict:** Supports legitimacy.
- **Investigation meaning:** The authentication chain is consistent with an authorized newsletter service. No red flags.

> **Final Verdict:** Likely legitimate marketing email (SPAM‑level bulk but authenticated).

---

## Email 2 — meddefense-portal.com

- **SPF:** fail – IP 91.234.99.107 is _not_ authorized by `meddefense-portal.com`’s SPF record.
- **DKIM:** none – No DKIM signature present.
- **DMARC:** fail – DMARC rejects or flags the message because authentication failed.
- **Authentication verdict:** Contradicts legitimacy.
- **Investigation meaning:** The sender’s infrastructure is not authorized and lacks cryptographic proof. Strong evidence of spoofing.

> **Final Verdict:** Suspicious (likely phishing).  
> **Priority:** P1‑URGENT – Diane Marsh clicked the link.

---

## Email 3 — outlook-protection.com

- **SPF:** pass – Sending IP 51.38.42.17 is allowed by `outlook‑protection.com`’s SPF record.
- **DKIM:** pass – The message is signed with a DKIM key from `outlook‑protection.com`.
- **DMARC:** pass – DMARC policy accepts mail authenticated as coming from `outlook‑protection.com`.
- **Authentication verdict:** Appears legitimate _for_ the domain `outlook‑protection.com`, but does not reflect Microsoft’s own domains.
- **Investigation meaning:**
  - Passing SPF/DKIM/DMARC indicates the message was sent via an authorized server for the claimed domain.
  - However, `outlook-protection.com` is _not_ a Microsoft-owned domain (`microsoft.com`, `outlook.com`, etc.). Therefore, while the mail passes authentication, it originates from a look‑alike domain designed to imitate Microsoft services. This is a common social‑engineering tactic.

> **Final Verdict:** Suspicious (phishing disguised as Microsoft).

---

## Email 4 — meddefense.com

- **SPF:** pass – IP 10.10.1.15 is authorized by the internal SPF record.
- **DKIM:** pass – DKIM signature from `meddefense.com`.
- **DMARC:** pass – DMARC accepts authenticated mail; From: domain matches.
- **Authentication verdict:** Supports legitimacy.
- **Investigation meaning:** All authentication checks align with an internal IT announcement.

> **Final Verdict:** Legitimate internal communication.

---

## Email 5 — medequip-supplies.net

- **SPF:** softfail – IP 185.176.43.22 is not fully authorized; SPF record does not list this address.
- **DKIM:** none – No DKIM signature present.
- **DMARC:** fail – DMARC policy rejects or flags mail due to authentication failure.
- **Authentication verdict:** Contradicts legitimacy.
- **Investigation meaning:** The sender’s infrastructure is not fully trusted for the claimed domain and lacks cryptographic signing, raising suspicion of a counterfeit invoice.

> **Final Verdict:** Suspicious (phishing or fraudulent invoice).

---

## Email 6 — canadian-pharma-discount.org

- **SPF:** softfail – Sending IP 203.0.113.228 is not listed in SPF.
- **DKIM:** none – No DKIM signature.
- **DMARC:** fail with action=quarantine – DMARC policy requests quarantine for unauthenticated mail.
- **Authentication verdict:** Contradicts legitimacy.
- **Investigation meaning:** Classic bulk spam; authentication failures plus high spam score confirm malicious intent.

> **Final Verdict:** Spam (high‑score bulk marketing).

---

## Email 7 — meddefense-benefits.org

- **SPF:** fail – IP 164.90.218.73 is not authorized for `meddefense-benefits.org`.
- **DKIM:** none – No DKIM signature.
- **DMARC:** fail – DMARC rejects or flags mail because of authentication failure.
- **Authentication verdict:** Contradicts legitimacy.
- **Investigation meaning:** The message claims to be from MedDefense HR but originates from an unauthorized server and is unsigned. Classic phishing targeting benefits enrollment.

> **Final Verdict:** Suspicious (HR spoof).

---

## Email 8 — hhs.gov

- **SPF:** pass – IP 134.174.47.82 is authorized by `hhs.gov`’s SPF record.
- **DKIM:** pass – DKIM signature from `hhs.gov`.
- **DMARC:** pass (action=none) – DMARC policy accepts authenticated mail; From: domain matches.
- **Authentication verdict:** Supports legitimacy.
- **Investigation meaning:** The email is a legitimate alert from the U.S. Department of Health and Human Services.

> **Final Verdict:** Legitimate informational alert.
