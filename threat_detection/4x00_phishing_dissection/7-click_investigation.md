## Click Investigation — Diane Marsh / WS‑NURSE‑04

### Confirmed Facts

- **User:** Diane Marsh (dmarsh@meddefense.com)
- **Workstation:** WS‑NURSE‑04 (IP 10.10.2.15 per helpdesk ticket)
- **Email:** E2 – “ACTION REQUIRED: Portal re‑verification needed within 24 hours” from `noreply@meddefense-portal.com`
- **Clicked URL domain:** `meddefense-portal.com` (link to `https://meddefense-portal.com/verify/staff?id=dmarsh&token=a8f3e2d1`)
- **Click timestamp:** 2026‑04‑14 15:02:33 CDT (recorded by the end user)
- **External sending IP in SMTP chain:** 91.234.99.107 (unauthorized for `meddefense-portal.com`)

### Key Unknowns

| Area                               | Uncertainty                                                                                              |
| ---------------------------------- | -------------------------------------------------------------------------------------------------------- |
| Network request details            | Actual destination IP, HTTP referrer, TLS certificates, landing page content                             |
| Post‑click activity on workstation | Whether a malicious payload was downloaded or executed                                                   |
| Account changes after click        | Any unauthorized password resets, MFA enrollment status, new mailbox rules, group membership alterations |

### Endpoint Checks To Perform

1. **Browser history & cache**
   - Verify the exact URL visited, any redirects, cookies set, and local storage entries.
2. **Downloaded files / temporary folder**
   - Look for new executables, scripts (`*.exe`, `*.ps1`, `*.hta`) or Office documents that may have been downloaded from the phishing site.
3. **Process execution audit**
   - Check processes launched immediately after the click: `mshta.exe`, `powershell.exe`, `cmd.exe`, or suspicious third‑party binaries.
4. **PowerShell / CMD history**
   - Review commands executed; look for `Invoke-Expression`, `IEX`, or remote script execution patterns.
5. **File system activity**
   - Newly created files in `%TEMP%`, `AppData\LocalLow`, or other persistence locations.
6. **Registry changes**
   - New run keys, scheduled tasks, or service entries that could indicate lateral movement or persistence.

### Account Checks To Perform

1. **Login events**
   - Failed logons in the past 48 h; successful logons from non‑usual IPs or geographic locations.
2. **MFA & authentication status**
   - Has MFA been re‑enrolled after the incident? Any prompts for verification that were ignored?
3. **Password history**
   - Was the user’s password changed immediately after post‑click (possible credential theft)?
4. **Mailbox rules & forwarding**
   - New inbox or outbox rules that could forward mail externally.
5. **Group membership changes**
   - Any addition to privileged groups (e.g., Domain Admins) after the event.

### Decision Matrix

| Outcome                          | Indicators                                                                                                                                                                                      | Recommended Action                                                                                                                                                                                                                                   |
| -------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **No Compromise Found**          | • No new processes or downloads.<br>• No anomalous logons, MFA events, or group changes.<br>• User reports no credential disclosure.                                                            | • Continue monitoring.<br>• Educate user on phishing awareness.                                                                                                                                                                                      |
| **Possible Credential Exposure** | • Landing page loaded but no malicious payload.<br>• Any evidence of credential capture (e.g., form data transmission to unknown domain).<br>• Account password reset or MFA prompt post‑click. | • Force immediate password change.<br>• Enable MFA for the account.<br>• Conduct a brief user interview to confirm if credentials were entered.                                                                                                      |
| **Confirmed Compromise**         | • Malicious file executed (e.g., PowerShell script).<br>• New run key or scheduled task.<br>• Unusual logons from external IPs; evidence of lateral movement.                                   | • Isolate workstation from the network.<br>• Perform full malware scan and forensic imaging.<br>• Reset all associated passwords, revoke session tokens, and enforce MFA.<br>• Conduct a broader investigation for any compromised data or accounts. |

### Recommended Containment

1. **Password reset** – Force immediate change of Diane’s MedDefense account password (enforce complexity).
2. **MFA re‑enrollment** – If not already active, require multi‑factor authentication and verify prompt receipt.
3. **Session revocation** – Invalidate all active sessions for the user across portals and services.
4. **User interview** – Confirm what was done after clicking (e.g., entered credentials, downloaded a file).
5. **Monitor for suspicious logins** – Alert on any future sign‑ins from unfamiliar locations or devices.
6. **Isolate workstation** – If endpoint logs show malicious activity, disconnect WS‑NURSE‑04 and perform malware analysis.
7. **Update phishing awareness training** – Reinforce the risk of “portal re‑verification” links that appear urgent.

### Conclusion

The evidence confirms Diane Marsh clicked a credential‑harvesting link from an unauthorized domain. Even without verified credential theft, the click represents a high‑risk event because attackers can deliver malware or capture credentials via the landing page. The recommended checks and containment steps will determine whether a compromise occurred and prevent further damage.
