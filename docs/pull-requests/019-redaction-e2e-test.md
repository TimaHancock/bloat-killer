# PR 019: end-to-end redaction test (Epic 02 review follow-up)

**Branch:** `pr/019-redaction-e2e-test` · tests only, no module change, no version bump

The epic review found no committed test that runs a card holding identifying names through the real `Export-BloatInfoCard -Redact` and the real HTML builder: every other test fakes the redactor. This is PLAN §7's done test for Phase 2.

`tests/Unit/Public/Redaction.EndToEnd.Tests.ps1`: made-up user, computer, domain, DNS domain, domain service account, SID and private addresses (in the command line, paths, owner, service account, remote address). Checks: the unredacted text holds all eight (so the checks can fail), the redacted text and the redacted page hold none, the placeholders appear. Environment values are set for the test and restored.

**Gates:** 977 tests green on PowerShell 7 and 5.1, lint clean. Mutation: redaction switched off in `Get-BkReportSection` makes 2 of 3 tests fail.
**Reviews:** test-only; reviewed with the epic review (planner agent).
