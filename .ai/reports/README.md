# Milestone reports for Astra

Each dispatcher run writes a compact report here (`<timestamp>-<run-id>.md`) and
refreshes `latest.md`. Reports are limited to 200 words and contain only:
changes, test results, unresolved failures and decisions.

Pass `latest.md` (or a run report) to a manually invoked GPT-6.3 Astra session
for milestone planning or final review. The dispatcher never invokes Astra.
