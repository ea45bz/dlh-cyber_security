## Final Verdict Matrix

| Email | Initial Class | Final Class       | Confidence | Key Evidence                                                                                            | Recommended Action                                                           |
| ----- | ------------- | ----------------- | ---------- | ------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------- |
| E1    | SPAM          | LEGITIMATE        | Very High  | SPF/DKIM/DMARC all pass; bulk newsletter, no urgent language or links to unknown domains.               | Mark as legitimate; keep in user mailbox.                                    |
| E2    | SUSPICIOUS    | PHISHING‑TARGETED | Very High  | SPF fail, DKIM none, DMARC fail; single‑click portal verification link; Diane Marsh clicked (reported). | Reset user password, enable MFA, revoke sessions, isolate workstation.       |
| E3    | SUSPICIOUS    | PHISHING‑TARGETED | High       | SPF/DKIM/DMARC pass for spoofed domain `outlook-protection.com`; urgent lock‑out threat; user‑specific. | Block the domain, reset password, enforce MFA, monitor for further activity. |
| E4    | LEGITIMATE    | LEGITIMATE        | Very High  | Internal SPF/DKIM/DMARC pass; no suspicious URLs; standard IT announcement.                             | No action needed.                                                            |
| E5    | SUSPICIOUS    | PHISHING‑TARGETED | High       | Softfail SPF, DKIM none, DMARC fail; invoice link to `medequip-supplies.net`, attachment PDF.           | Reset password, MFA, block domain, isolate workstation if malware suspected. |
| E6    | SPAM          | SPAM              | Very High  | SPF softfail, no DKIM/DMARC, high spam score, generic bulk content.                                     | Add to global blocklist; no further action needed.                           |
| E7    | SUSPICIOUS    | PHISHING‑TARGETED | High       | SPF fail, DKIM none, DMARC fail; urgent HR enrollment link to `meddefense-benefits.org`.                | Reset password, MFA, block domain, isolate workstation if needed.            |
| E8    | LEGITIMATE    | LEGITIMATE        | Very High  | SPF/DKIM/DMARC pass for official HHS domain; no suspicious URLs or attachments.                         | No action needed.                                                            |

### What Deeper Analysis Revealed

| Email | Change                         | Deeper Insight                                                                                                                                                                        |
| ----- | ------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| E1    | SPAM → LEGITIMATE              | Authentication chain was fully valid and the content matched a legitimate newsletter format.                                                                                          |
| E2    | SUSPICIOUS → PHISHING‑TARGETED | The link led to an unauthorized domain, and the user reported clicking – indicating a credential harvest attempt.                                                                     |
| E3    | SUSPICIOUS → PHISHING‑TARGETED | Although SPF/DKIM/DMARC passed for `outlook-protection.com`, the domain is a look‑alike of Microsoft; targeted social engineering was confirmed by the personalized lock‑out warning. |
| E5    | SUSPICIOUS → PHISHING‑TARGETED | Authentication failures and the presence of a suspicious invoice link (non‑trusted domain) confirmed a targeted phishing attack.                                                      |
| E7    | SUSPICIOUS → PHISHING‑TARGETED | SPF/DKIM/DMARC fails, urgent HR deadline, and a spoofed `meddefense-benefits.org` domain proved it was a tailored spoof.                                                              |

### Triage Accuracy Assessment

- **Correct initial classifications:** 3 out of 8 (E4, E6, E8) → **37.5 % accuracy**
- **Misclassifications (initial vs. final):** 5 out of 8 (E1, E2, E3, E5, E7)

The rapid triage correctly identified the obvious spam and internal messages but missed the subtle authentication failures and targeted phishing cues in the other five emails.

### Action Summary

| Email | Immediate Mitigation                                                                        |
| ----- | ------------------------------------------------------------------------------------------- |
| E2    | Password reset, MFA enable, block domain `meddefense-portal.com`.                           |
| E3    | Block spoofed domain `outlook-protection.com`, enforce MFA.                                 |
| E5    | Block vendor domain `medequip-supplies.net`; isolate workstation; verify attachment safety. |
| E7    | Block domain `meddefense-benefits.org`; reset password, MFA; monitor for suspicious logins. |

All other emails are legitimate and require no further action beyond normal monitoring.
