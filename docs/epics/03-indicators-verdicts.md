# Epic 03: indicators, verdicts and report (Phase 3)

**Status:** 📋 Staged, not planned. Branch `epic/03-indicators-verdicts` (from `main` after Epic 02). Nothing here is decided yet.
**Goal (PLAN §7):** `Get-BkIndicators`, rule JSON files, the verdict engine, the HTML report and `Select-BloatItem`. Done when every fixture case (clean, bloat, PUP, masquerade, LOLBin, spawner, protected) gets the expected verdict and reasons. The card's Knowledge base and Verdict sections ("not assessed yet" today) get filled.

## Next steps, in order
1. **Start a fresh session** on branch `epic/03-indicators-verdicts` and say: "Plan Epic 03." Read first: this file, `docs/WORKFLOW.md` (including *Overlapping stages*, *Parallel waves (trial)*, the *Standing brief* and the *Usage log*), `PLAN.md` §4 and §7, `docs/epics/02-enrichment.md` §7.
2. **Epic outline** (`planner` agent, Opus): split Phase 3 into PRs, each small (the plan review's line is about 8 files). For every PR write its **Depends on** and its file list, then mark which PRs form a **wave** (depend only on merged work, no shared code or test files). Indicators are the likely wave; the verdict engine and report depend on them, so they stay serial.
3. **Ask you the open decision first** (it doesn't block planning): PLAN §2 lists `Get-BloatInfo -Id/-Service`, which PR 016 did not build. Recommended: change PLAN §2 to "by name or from the pipeline".
4. Per PR, follow WORKFLOW.md: `planner` plans the wave in one call; one `implementer` per PR (worktrees for the wave); `gate-runner` for gates; `standards-reviewer`, `spec-reviewer` and the built-in `code-review` for review; I apply the release chores at merge. Paste the standing brief into every agent prompt, and record each agent's tokens in the PR plan's **Usage** line. The Epic 03 handoff compares the serial PRs with the wave.

## Carried in from Epic 02
- **Scheduled-task reading takes 27.9 s of the 31.7 s task scan** (the Windows query is 3.8 s). Candidate first PR: read tasks through `Schedule.Service` (considered in PR 010), keeping every field the same; the existing collector tests are the safety net. Good wave candidate (touches only the task collector).
- **A card takes about 6 s** (`Get-BloatInfo OneDrive`). Measure with `-Verbose` before changing anything.
- **Open decision:** the `-Id`/`-Service` item above.
- Known limits from Epic 02 §5 that Phase 3 can weigh: short (8.3) paths, `http.sys` ports under the System process, UDP ports counted as listening, AppInit DLLs shown as enabled under Secure Boot (Epic 01).
- Reminder: the AI never runs the tool against your computer. Tests use mocks and made-up data only.
