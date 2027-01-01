## Email 1 — healthcare-education-weekly.com

- **SPF:** pass – The sending IP (198.51.100.42) is listed in the domain’s SPF record → _authentic source_
- **DKIM:** pass – Message carries a valid DKIM signature from `healthcare‑education‑weekly.com` → _cryptographic integrity_
- **DMARC:** pass – DMARC policy accepts authenticated mail; From: domain matches the signing domain → _policy compliance_
- **Authentication verdict:** Supports legitimacy.
- **Investigation meaning:** All three checks succeed, giving high confidence that the message is sent from an authorized server for a legitimate marketing service.
- **Final Verdict:** Likely legitimate (bulk newsletter).

---

## Email 2 — meddefense-portal.com

- **SPF:** fail – IP 91.234.99.107 is not authorized by `meddefense‑portal.com` → _unauthorized source_
- **DKIM:** none – No signature → _no integrity proof_
- **DMARC:** fail – DMARC rejects or flags the message because authentication failed → _policy violation_
- **Authentication verdict:** Contradicts legitimacy.
- **Investigation meaning:** The mail originates from an unapproved server, has no cryptographic signing and is explicitly rejected by the domain’s DMARC policy. This combination removes any trust in the claimed sender.
- **Final Verdict:** Suspicious (phishing); P1‑URGENT.

---

## Email 3 — outlook-protection.com

- **SPF:** pass – IP 51.38.42.17 is allowed by `outlook‑protection.com` → _authorized source for the spoofed domain_
- **DKIM:** pass – DKIM signature from `outlook‑protection.com` → _integrity verified for that domain_
- **DMARC:** pass – DMARC accepts mail authenticated as coming from `outlook‑protection.com` → _policy compliant with that domain_
- **Authentication verdict:** Appears legitimate **for** the domain `outlook‑protection.com`, but not for Microsoft.
- **Investigation meaning:**
  - The email passes all authentication checks, yet the sender’s domain is a look‑alike of Microsoft’s (`microsoft.com` / `outlook.com`).
  - Because DMARC only enforces policy on the _From:_ domain, passing authentication does not prove that the mail actually comes from Microsoft.
  - The spoofed domain itself lacks authorization to represent Microsoft, so the message is still suspect.
- **Final Verdict:** Suspicious (phishing disguised as Microsoft).

---

## Email 4 — meddefense.com

- **SPF:** pass – Internal IP 10.10.1.15 is authorized → _trusted source_
- **DKIM:** pass – DKIM signature from `meddefense.com` → _integrity verified_
- **DMARC:** pass – Policy accepts authenticated mail → _policy compliance_
- **Authentication verdict:** Supports legitimacy.
- **Investigation meaning:** Consistent authentication indicates an internal, authorized announcement.
- **Final Verdict:** Legitimate.

---

## Email 5 — medequip-supplies.net

- **SPF:** softfail – IP 185.176.43.22 is not fully authorized → _source not fully trusted_
- **DKIM:** none – No signature → _no integrity proof_
- **DMARC:** fail – DMARC rejects or flags mail because of authentication failure → _policy violation_
- **Authentication verdict:** Contradicts legitimacy.
- **Investigation meaning:** The absence of full SPF alignment and cryptographic signing, coupled with a DMARC rejection, indicates the message is likely forged or sent from an unauthorized server.
- **Final Verdict:** Suspicious (phishing/fraudulent invoice).

---

## Email 6 — canadian-pharma-discount.org

- **SPF:** softfail – IP 203.0.113.228 is not listed → _source untrusted_
- **DKIM:** none – No signature → _no integrity proof_
- **DMARC:** fail (action=quarantine) – Policy requests quarantine for unauthenticated mail → _policy violation_
- **Authentication verdict:** Contradicts legitimacy.
- **Investigation meaning:** All authentication checks fail, and the DMARC policy explicitly calls for quarantine, confirming a bulk spam/marketing source.
- **Final Verdict:** Spam.

---

## Email 7 — meddefense-benefits.org

- **SPF:** fail – IP 164.90.218.73 is not authorized → _unauthorized source_
- **DKIM:** none – No signature → _no integrity proof_
- **DMARC:** fail – Policy rejects or flags mail because of authentication failure → _policy violation_
- **Authentication verdict:** Contradicts legitimacy.
- **Investigation meaning:** The message is sent from an unapproved server with no cryptographic signing, and DMARC explicitly penalises such messages. This removes trust in the claimed HR sender.
- **Final Verdict:** Suspicious (HR spoof).

---

## Email 8 — hhs.gov

- **SPF:** pass – IP 134.174.47.82 is authorized → _trusted source_
- **DKIM:** pass – DKIM signature from `hhs.gov` → _integrity verified_
- **DMARC:** pass (action=none) – Policy accepts authenticated mail → _policy compliance_
- **Authentication verdict:** Supports legitimacy.
- **Investigation meaning:** All authentication checks succeed for an official government domain, confirming the email is genuine.
- **Final Verdict:** Legitimate informational alert.
