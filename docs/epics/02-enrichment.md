# Epic 02: enrichment and the context card (Phase 2)

**Status:** 🔨 In progress. Branch `epic/02-enrichment` (merges into `main` only after you approve)
**Goal:** for any item the scan finds, answer "what is it, where did it come from, what is it doing?" (PLAN.md §4.1), and show it as a context card: in the console (`Get-BloatInfo`), as a local HTML page (`Show-BloatInfo`), and as redacted text you can choose to paste to the AI (`Export-BloatInfoCard -Redact`).

> **Read-only.** Nothing in this epic changes your computer. The AI runs only mocked tests on made-up data.

## Planned PRs
| PR | What | Card section (PLAN §4.1) |
|---|---|---|
| 010 | Split the scheduled-task timing into "query" and "reading", to find what makes that scan take 33 s | (Epic 01 follow-up) |
| 011 | File identity and trust: version info, signature, SHA-256, file dates; resolve bare program names (`powershell.exe`) to a full path | Identity, Trust |
| 012 | Origin: the installed program (Uninstall entries) or Store package that owns a file | Origin |
| 013 | Lineage (parent chain, children) and the svchost breakdown (which services share a process) | Lineage, For svchost |
| 014 | Network: listening ports and remote connections per process | Behaviour |
| 015 | `Get-BloatInfo`: the card, including every way the same program starts | all of the above, How it starts |
| 016 | `Show-BloatInfo` (HTML) and `Export-BloatInfoCard -Redact` | presentation |

The card's **Knowledge base** and **Verdict** sections come with Phase 3 (the bloat and protected lists, the verdict engine); in this epic they show "not assessed yet".

The handoff (test steps, decisions made for you, review summaries) is written here when the epic is ready for your test.
