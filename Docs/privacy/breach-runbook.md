# 72-hour breach reporting runbook

Fin Streak is designed so the company does not store user financial records. A breach still needs a written response path for DPDP.

## Scope

Treat any of the following as a potential personal data breach:

- Unauthorized access to a user's iCloud container caused by a Fin Streak defect
- Accidental upload of SMS text, bill images, or statement files off device
- Compromise of the grievance mailbox or App Store Connect account that exposes purchase history

## First 24 hours

1. Contain the issue: disable the faulty build path, rotate compromised credentials, and stop any unintended network transfer.
2. Record the time of discovery, systems involved, and categories of data that may have been affected.
3. Notify the founder and privacy counsel.

## Within 72 hours

1. Decide whether the incident is a personal data breach under the DPDP Act.
2. If yes, notify the Data Protection Board in the prescribed form.
3. Notify affected users in plain language: what happened, what data was involved, and what they should do.
4. Keep a written record of the incident, decisions, and notices.

## After notice

1. Patch the defect and add a regression test.
2. Review whether SMS, bill, or statement handling needs a tighter on-device guarantee.
3. Update this runbook if the response path was incomplete.

## Contact

Grievance officer: privacy@finstreak.app
