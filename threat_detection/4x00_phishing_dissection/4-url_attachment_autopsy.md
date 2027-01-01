## Indicator 1 – MedDefense portal verification link

- **Source email:** E2
- **Original value:** `https://meddefense-portal.com/verify/staff?id=dmarsh&token=a8f3e2d1`
- **Defanged value:** `hxxps://meddefense[.]portal[.]com/verify/staff?id=dmarsh&token=a8f3e2d1`
- **Domain or IP:** `meddefense-portal.com` (external IP 91.234.99.107)
- **Indicator type:** URL
- **Evidence from email:** Authenticated‑Results show SPF fail; DKIM none; DMARC fail. Link is the sole user action requested.
- **Safe investigation method:**
  ```sh
  whois meddefense-portal.com
  dig +short meddefense-portal.com
  curl -I hxxps://meddefense[.]portal[.]com/verify
  ```
- **Finding:** The domain is not authorized for MedDefense, and the IP is not in any MedDefense whitelist. The link is the main attack vector used to trick Diane Marsh into clicking a malicious portal re‑verification page.
- **Risk rating:** **High** – spoofed domain, single-click phishing.

---

## Indicator 2 – Outlook‑Protection verification link

- **Source email:** E3
- **Original value:** `https://outlook-protection.com/verify`
- **Defanged value:** `hxxps://outlook[.]protection[.]com/verify`
- **Domain or IP:** `outlook-protection.com` (external IP 51.38.42.17)
- **Indicator type:** URL
- **Evidence from email:** SPF pass, DKIM pass, DMARC pass for the spoofed domain; no internal mailer; PHPMailer used.
- **Safe investigation method:**
  ```sh
  whois outlook-protection.com
  dig +short outlook-protection.com
  curl -I hxxps://outlook[.]protection[.]com/verify
  ```
- **Finding:** The domain is a look‑alike of Microsoft’s, but not owned by Microsoft. It uses legitimate authentication for itself, which can mislead users into believing it originates from Microsoft.
- **Risk rating:** **High** – brand impersonation with easy‑click link.

---

## Indicator 3 – MedEquip invoice payment link

- **Source email:** E5
- **Original value:** `https://medequip-supplies.net/invoices/pay?id=INV-2026-04891`
- **Defanged value:** `hxxps://medequip[.]supplies[.]net/invoices/pay?id=INV-2026-04891`
- **Domain or IP:** `medequip-supplies.net` (external IP 185.176.43.22)
- **Indicator type:** URL
- **Evidence from email:** SPF softfail, no DKIM, DMARC fail; payment link points to a domain that does not match the known vendor portal.
- **Safe investigation method:**
  ```sh
  whois medequip-supplies.net
  dig +short medequip-supplies.net
  curl -I hxxps://medequip[.]supplies[.]net/invoices/pay?id=INV-2026-04891
  ```
- **Finding:** The link is the primary vector for a fraudulent invoice attack. The domain’s authentication failures make it easy to masquerade as a vendor.
- **Risk rating:** **High** – financial phishing.

---

## Indicator 4 – MedDefense benefits enrollment link

- **Source email:** E7
- **Original value:** `https://meddefense-benefits.org/enroll`
- **Defanged value:** `hxxps://meddefense[.]benefits[.]org/enroll`
- **Domain or IP:** `meddefense-benefits.org` (external IP 164.90.218.73)
- **Indicator type:** URL
- **Evidence from email:** SPF fail, no DKIM, DMARC fail; urgent deadline to avoid coverage loss.
- **Safe investigation method:**
  ```sh
  whois meddefense-benefits.org
  dig +short meddefense-benefits.org
  curl -I hxxps://meddefense[.]benefits[.]org/enroll
  ```
- **Finding:** Classic HR‑spoof phishing with a single-click enrollment link.
- **Risk rating:** **High** – targeted credential harvesting.

---

## Indicator 5 – Invoice PDF attachment

- **Source email:** E5
- **Original value:** `INV-2026-04891.pdf` (attached in MIME part `----=_Part_INV_4891`)
- **Defanged value:** _(attachment name only; no URL)_
- **Domain or IP:** N/A – referenced within the attachment chain of E5.
- **Indicator type:** Attachment filename
- **Evidence from email:** PDF attached to a spoofed invoice; no cryptographic signing on the email, and authentication fails for the sender domain.
- **Safe investigation method:**
  ```sh
  # Do not open directly – instead analyze with an isolated sandbox or upload to VirusTotal via CLI
  vt scan INV-2026-04891.pdf
  ```
- **Finding:** The PDF could contain malicious macros, embedded URLs, or credential‑phishing forms. Its presence increases the attack surface for a victim who opens it.
- **Risk rating:** **High** – potential payload.

---

## Indicator 6 – Malicious IP 203.0.113.228

- **Source email:** Not present in E2–E7 (appears in E6's Received header). Included per instruction.
- **Original value:** `203.0.113.228`
- **Defanged value:** `20[.]30[.]11[.]32[.]28`
- **Domain or IP:** IPv4 address
- **Indicator type:** IP
- **Evidence from email:** Used by `bulk‑mail‑07.canadian-pharma-discount.org` in E6; associated with spam campaign.
- **Safe investigation method:**
  ```sh
  whois 203.0.113.228
  ping -c 3 203.0.113.228
  traceroute 203.0.113.228
  curl -I hxxps://203[.]0[.]113[.]228/
  ```
- **Finding:** This IP hosts bulk mail for a domain that is used in a high‑score phishing/spam campaign (`Canadian Pharma Discounts`). The IP likely belongs to a low‑cost hosting provider.
- **Risk rating:** **High** – associated with known malicious email campaigns.

---

## Summary of Findings

| Indicator                | Risk Rating |
| ------------------------ | ----------- |
| MedDefense portal link   | High        |
| Outlook‑Protection link  | High        |
| MedEquip invoice link    | High        |
| MedDefense benefits link | High        |
| Invoice PDF attachment   | High        |
| IP 203.0.113.228         | High        |

All identified indicators are high risk because they represent either a spoofed domain, an external untrusted host, or a malicious attachment that could compromise credentials or deliver malware.  
No defensive action is required at this stage; the indicators should be logged in the SOC ticketing system and, if possible, submitted to shared threat intel feeds (e.g., VirusTotal, URLScan.io).
