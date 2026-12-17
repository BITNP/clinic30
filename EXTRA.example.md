# Extra Local Workflow Notes Template

`EXTRA.md` (gitignored, machine-local) stores additional workspace workflow
rules for this machine. Copy this template to `EXTRA.md` and fill in the rules;
do not commit the filled file.

Never record credentials, tokens, `.env` contents, database rows, or PII here.
Record workflow rules and structural facts only.

Suggested baseline rules:

- Push completed commits to Forgejo, the workspace source of truth, for every
  affected repository before reporting completion.
- Wait for the Forgejo CI/CD workflow runs for those commits to finish
  successfully before ending the session. Investigate or fix failures; do not
  finish while a run is pending or failed.
