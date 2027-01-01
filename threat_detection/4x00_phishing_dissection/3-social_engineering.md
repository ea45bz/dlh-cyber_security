## Email 2 — Portal re‑verification

- **Psychological lever:** Urgency & Authority
- **Pretext:** MedDefense IT Security informs the staff member that a security policy update requires immediate portal re‑verification to avoid lockout from key systems.
- **Requested action:** Click the provided link to verify access within 24 hours.
- **Targeting level:** TARGETED (specific user – Diane Marsh).
- **Content red flags:**
  - Explicit 24‑hour deadline with threat of account suspension.
  - External HTTPS link that does not point to the corporate portal.
  - High priority headers and an automated tone typical of phishing.
- **Attacker knowledge required:** Recipient’s full name, email address, role (WS‑NURSE‑04), awareness of internal portal structure, and an understanding of policy change context.
- **Conclusion:** The message employs a high‑urgency pretext and impersonates IT security to coerce the user into clicking a malicious link, making it a classic targeted phishing attack.

---

## Email 3 — Microsoft account notification

- **Psychological lever:** Urgency & Authority (impersonation of Microsoft).
- **Pretext:** Notification of unusual sign‑in activity from an unknown device/location. Failure to verify results in account lockout within 48 hours.
- **Requested action:** Click the “Verify account” link to confirm the activity.
- **Targeting level:** TARGETED (specific user – Rafael Mendez).
- **Content red flags:**
  - Mention of a suspicious IP and location that are unrelated to MedDefense.
  - External domain `outlook‑protection.com` used in the From: header, not an official Microsoft domain.
  - High priority headers; PHPMailer signatures typical of bulk phishing campaigns.
- **Attacker knowledge required:** User’s email address, familiarity with Microsoft 365 login flows, and knowledge that the victim may respond to account‑lockout warnings.
- **Conclusion:** Although SPF/DKIM/DMARC pass for the spoofed domain, the email leverages authority impersonation and an urgent lockout threat to elicit credential disclosure or phishing click.

---

## Email 5 — Invoice lure

- **Psychological lever:** Financial pressure & Impersonation (vendor).
- **Pretext:** An invoice (INV‑2026‑04891) from MedEquip Supplies for medical supplies delivered on April 9, 2026, with payment due in seven days.
- **Requested action:** Pay via the provided portal link or download/view the attached PDF.
- **Targeting level:** SEMI‑TARGETED (sent to Angela Rivera of AP; generic “Accounts Payable” language).
- **Content red flags:**
  - Softfail SPF, no DKIM, DMARC fail – authentication gaps.
  - Payment link points to an external domain that is not the known MedEquip Supplies website.
  - Unusual amount and delivery date that may not match internal records.
  - Attachment includes a PDF that could contain malware or phishing credentials.
- **Attacker knowledge required:** Knowledge of vendor invoicing patterns, typical payment processes within AP, and an awareness that recipients expect timely invoice payments.
- **Conclusion:** The email is a typical “invoice” phishing attempt designed to coerce the recipient into completing a fraudulent payment transaction.

---

## Email 7 — HR benefits enrollment

- **Psychological lever:** Urgency & Authority (HR).
- **Pretext:** Final notice that open‑enrollment for benefits closes at midnight tomorrow, with potential loss of coverage if not completed.
- **Requested action:** Click the “COMPLETE ENROLLMENT” link to finalize benefits selection.
- **Targeting level:** TARGETED (specific user – Linda Patterson).
- **Content red flags:**
  - External domain `meddefense-benefits.org` is not authorized (SPF/DKIM/DMARC fail).
  - High‑priority headers, PHPMailer signature; no internal infrastructure.
  - Urgent deadline and threat of coverage lapse – classic social‑engineering pressure.
- **Attacker knowledge required:** Recipient’s name, email address, HR benefits process, and the fact that employees are accustomed to enrolling online.
- **Conclusion:** This is a targeted phishing campaign that exploits routine benefits enrollment to harvest credentials or personal data.
