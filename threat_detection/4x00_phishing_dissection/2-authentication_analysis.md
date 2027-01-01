## Email 1 — healthcare-education-weekly.com

- **SPF:** pass – The sending IP (198.51.100.42) is listed in the domain’s SPF record → _source likely authorized_
- **DKIM:** pass – Message carries a valid DKIM signature from `healthcare‑education‑weekly.com` → _message integrity verified for that domain_
- **DMARC:** pass – DMARC policy accepts authenticated mail; From: domain matches the signing domain → _policy compliance confirmed_
- **Authentication verdict:** Supports authenticity.
- **Investigation meaning:** The three authentication checks are all satisfied, which reduces uncertainty about whether the email originated from an authorized server for that marketing service. Authentication alone does not guarantee that the content is safe or intended for this user.
- **Final Verdict:** Likely legitimate (bulk newsletter).

---

## Email 2 — meddefense-portal.com

- **SPF:** fail – IP 91.234.99.107 is _not_ authorized by `meddefense‑portal.com` → _source not trusted_
- **DKIM:** none – No signature → _no cryptographic integrity proof_
- **DMARC:** fail – DMARC rejects or flags the message because authentication failed → _policy violation_
- **Authentication verdict:** Contradicts authenticity.
- **Investigation meaning:** The mail originates from an unapproved server, lacks cryptographic signing, and is explicitly rejected by the domain’s DMARC policy. These findings lower confidence in the claimed sender and suggest spoofing.
- **Final Verdict:** Suspicious (phishing); P1‑URGENT.

---

## Email 3 — outlook-protection.com

- **SPF:** pass – IP 51.38.42.17 is authorized by `outlook‑protection.com` → _source valid for the spoofed domain_
- **DKIM:** pass – DKIM signature from `outlook‑protection.com` → _integrity verified for that domain_
- **DMARC:** pass – DMARC accepts mail authenticated as coming from `outlook‑protection.com` → _policy compliant with that domain_
- **Authentication verdict:** Appears legitimate **for** the domain `outlook‑protection.com`, but not for Microsoft.
- **Investigation meaning:**
  - The message passes all authentication checks, yet the sender’s domain is a look‑alike of Microsoft’s (`microsoft.com` / `outlook.com`).
  - Because DMARC only enforces policy on the _From:_ domain, passing authentication does not prove that the mail actually originates from Microsoft.
  - The spoofed domain itself lacks authorization to represent Microsoft, so the message remains suspect.
- **Final Verdict:** Suspicious (phishing disguised as Microsoft).

---

## Email 4 — meddefense.com

- **SPF:** pass – Internal IP 10.10.1.15 is authorized → _trusted internal source_
- **DKIM:** pass – DKIM signature from `meddefense.com` → _integrity verified_
- **DMARC:** pass – Policy accepts authenticated mail → _policy compliance_
- **Authentication verdict:** Supports authenticity.
- **Investigation meaning:** Consistent authentication indicates that the email is likely sent by an internal, authorized system. The checks alone do not preclude malicious content, but they provide a solid baseline of legitimacy for this domain.
- **Final Verdict:** Legitimate.

---

## Email 5 — medequip-supplies.net

- **SPF:** softfail – IP 185.176.43.22 is not fully authorized; SPF record does not list this address → _source partially untrusted_
- **DKIM:** none – No signature → _no integrity proof_
- **DMARC:** fail – DMARC policy rejects or flags mail because of authentication failure → _policy violation_
- **Authentication verdict:** Contradicts authenticity.
- **Investigation meaning:** The lack of full SPF alignment and cryptographic signing, combined with a DMARC rejection, raises the likelihood that the message is forged or sent from an unauthorized server. Authentication results therefore reduce confidence in the claimed vendor identity.
- **Final Verdict:** Suspicious (phishing/fraudulent invoice).

---

## Email 6 — canadian-pharma-discount.org

- **SPF:** softfail – Sending IP 203.0.113.228 is not listed → _source untrusted_
- **DKIM:** none – No signature → _no integrity proof_
- **DMARC:** fail (action=quarantine) – Policy requests quarantine for unauthenticated mail → _policy violation_
- **Authentication verdict:** Contradicts authenticity.
- **Investigation meaning:** All authentication checks fail, and the DMARC policy explicitly calls for quarantine, which aligns with a bulk spam/marketing source.
- **Final Verdict:** Spam.

---

## Email 7 — meddefense-benefits.org

- **SPF:** fail – IP 164.90.218.73 is not authorized for `meddefense-benefits.org` → _unauthorized source_
- **DKIM:** none – No signature → _no integrity proof_
- **DMARC:** fail – Policy rejects or flags mail because of authentication failure → _policy violation_
- **Authentication verdict:** Contradicts authenticity.
- **Investigation meaning:** The message is sent from an unapproved server with no cryptographic signing, and DMARC explicitly penalises such messages. These findings lower confidence in the claimed HR sender.
- **Final Verdict:** Suspicious (HR spoof).

---

## Email 8 — hhs.gov

- **SPF:** pass – IP 134.174.47.82 is authorized by `hhs.gov` → _trusted source_
- **DKIM:** pass – DKIM signature from `hhs.gov` → _integrity verified_
- **DMARC:** pass (action=none) – Policy accepts authenticated mail → _policy compliance_
- **Authentication verdict:** Supports authenticity.
- **Investigation meaning:** The three authentication checks are all satisfied for an official government domain, which strengthens confidence that the message originates from the stated sender. Authentication does not guarantee content safety, but it is a strong indicator of legitimacy in this case.
- **Final Verdict:** Legitimate informational alert.
