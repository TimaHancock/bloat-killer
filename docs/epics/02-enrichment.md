# Epic 02: enrichment and the context card (Phase 2)

**Status:** 🔨 In progress. Branch `epic/02-enrichment` (merges into `main` only after you approve)
**Goal:** for any item the scan finds, answer "what is it, where did it come from, what is it doing?" (PLAN.md §4.1), and show it as a context card: in the console (`Get-BloatInfo`), as a local HTML page (`Show-BloatInfo`), and as redacted text you can choose to paste to the AI (`Export-BloatInfoCard -Redact`).

> **Read-only.** Nothing in this epic changes your computer. The AI runs only mocked tests on made-up data.

## Planned PRs
| PR | What | Card section (PLAN §4.1) |
|---|---|---|
| 010 | Split the scheduled-task timing into "query" and "reading", to find what makes that scan take 33 s | none: an Epic 01 follow-up |
| 011 | File identity and trust: version info, signature, SHA-256, file dates; resolve bare program names (`powershell.exe`) to a full path (deferred from Epic 01) | Identity, Trust |
| 012 | Origin: the installed program that owns a file (Uninstall entries, which include MSI products; machine-wide or per-user from where the entry is), or its Store package | Origin |
| 013 | Lineage: parent chain, children, command line, and the account a process runs as (deferred from PR 002). svchost breakdown: which services share a process, so a service's CPU and memory can be shown (deferred from PR 006) | Lineage, For svchost |
| 014 | Network: listening ports and remote connections per process. The rest of Behaviour (CPU now and average, memory, handles, threads, uptime) already comes from the process collector | Behaviour |
| 015 | How it starts: every way the same program starts that the collectors know (services, startup entries, scheduled tasks), and for a scheduled task its last run, last result and next run (deferred from PR 005) | How it starts |
| 016 | `Get-BloatInfo`: the card in the console, joining all of the above. Refuses 32-bit PowerShell on 64-bit Windows like `Invoke-BloatScan` (registry views would be redirected; PR 012 review) | all |
| 017 | `Export-BloatInfoCard -Redact`: the card as text you can paste or save, with your user name, computer name, domain, profile folders, SIDs and private addresses taken out. One section renderer for the console and every export | presentation |
| 018 | `Show-BloatInfo`: the card as a local HTML page | presentation |

The original PR 016 (HTML and redaction) was split into 017 and 018 the same way (about 17 files). The original PR 015 was split into 015 and 016 at its plan review: as one PR it was about 15 files and 6 new functions, past the size the plan review allows (8 files).

**Phase 2 is done when** (PLAN §7): a made-up item renders a complete card, and redaction removes the username, computer name and domain (not just profile paths).

**Not in this epic:**
- The card's **Knowledge base** and **Verdict** sections: Phase 3 (the bloat and protected lists, the verdict engine). Here they show "not assessed yet".
- **"Relaunched N times since boot":** a single scan can't see past restarts; Windows keeps that only in audit logs that are usually off. Phase 3's "respawns quickly" check will stop and watch instead.
- **WMI event subscriptions** stay deferred (your Epic 01 answer), so "every way it starts" means every way the collectors find; the card says WMI isn't checked.
- A task's raw XML (PR 005): nothing on the card needs it.
The handoff (test steps, decisions made for you, review summaries) is written here when the epic is ready for your test.
