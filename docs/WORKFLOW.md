# Workflow

How changes move from idea to `main`. Agreed 2026-12-15; replaces the earlier rule that you approved every plan and every PR.

## Roles
| Who | Does |
|---|---|
| **Claude** | Writes each PR plan, reviews it, implements it, reviews the code, and merges the PR into the epic branch |
| **You** | Test each **epic** hands-on, and approve every merge of an epic into `main` |

An **epic** is a feature set you can test as a whole. Each epic is made of small, single-purpose **PRs**.

## Branches
```
main ─────────────────────────────────────────●  (only after you approve the epic)
  └─ epic/01-collectors ──●────●────●────●───┘
       └─ pr/003-... ─────┘    │    │    │      (each PR branches off the epic branch)
```

## Models and agents (from 2026-12-17, to save credits; roles refined for Epic 03)
| Stage | Who | Model |
|---|---|---|
| Plan and plan review (steps 1-2), epic review before the handoff | `planner` agent | Opus |
| Orchestration, release chores, merging (steps 3, 7) | the main session | Sonnet |
| Implementing (step 4) | `implementer` agent, one per PR | Sonnet |
| Gates (step 5): both test shells, linter, mutations | `gate-runner` agent | Haiku |
| PR review (step 6) | built-in `code-review` (runs as part of the main session); `standards-reviewer` and `spec-reviewer` agents via `standards-spec-review` | Sonnet |

The agents are defined in claude-pack (`C:\dev\claude-pack\agents`). The main session stays small on purpose: long test and lint output, and code writing, happen in agents, and only their short reports come back.

### Standing brief (paste into every agent prompt)
The profiles are generic; this project's rules go in each brief:
- Repo `c:\dev\bloat_killer`. Read `CLAUDE.md`, this file, and the PR plan first. Conventions: PR 001 §3.5 and `PSScriptAnalyzerSettings.psd1`.
- **Never run the tool, a collector or any query against the live system** (processes, services, startup items, tasks). Mocked Pester tests and made-up fixtures only.
- Tests: `build\Invoke-Tests.ps1` (PowerShell 7: `pwsh -NoProfile -File`; 5.1: `powershell.exe -NoProfile -File`); lint: `build\Invoke-Lint.ps1`.
- Release chores are reserved for the main session: module version, `BloatKiller.psd1` export list, `CHANGELOG.md`, `README.md`, `PLAN.md`. The `implementer` lists what each needs; the main session applies it at merge.
- Never push, merge, or delete a branch. Commit only on the branch given.

## Per PR (no stop for you)
1. **Plan:** `docs/pull-requests/NNN-*.md`, written by the `planner` agent.
2. **Plan review** (also `planner`) with the `gstack-plan` skill: challenge the scope, sketch two design shapes, screen for its eight design red flags, then review architecture, code quality, tests and performance. Findings and resulting plan changes go in the plan's **Plan review** section.
3. **Decisions inside the approved scope** (PLAN.md): Claude picks the recommended option and records it under **Decisions made for you**. You can reverse any of them at the epic test.
4. **Implement** on `pr/NNN-*`, branched from the epic branch (the `implementer` agent).
5. **Gates** (the `gate-runner` agent; the main session names the mutations to try, from the plan's edge cases): tests pass on PowerShell 5.1 and 7, the linter reports nothing, and a mutation check (deliberately breaking key logic) shows each edge case is caught by a test.
   The brief asks for pass or fail per mutation, not the failing test's name: Epic 03 PR 021's gates took 42 minutes because the 15 mutations ran three times, once more for each request for names. The agent runs both shells and the linter in parallel and all mutations in one in-process script (profile in claude-pack). A mutation reported MISSED is spot-checked by the main session before it counts.
6. **PR review:**
   - the built-in `code-review` skill, for correctness bugs
   - `standards-spec-review`: two reviewers that each start with a fresh context, one checking the conventions in PR 001 §3.5 and the linter settings, the other checking the PR plan
   - `blast-radius`, when the change touches shared code (adapters, helpers, the module loader or manifest)

   Fixes and findings go in the plan's **PR review** section.
7. **Merge** the PR into the epic branch (`--no-ff`), then apply the release chores (version, manifest, changelog, README) and record the PR's usage (below).

### Overlapping stages (from Epic 03)
Plans are documents, so they can be written while the previous PR is being built:
- When PR N is in step 4 or later, the `planner` may plan PR N+1 (steps 1-2) against N's plan: its stated interfaces, files and decisions. The plan has a **Depends on** line naming N and the functions and shapes it uses from N.
- **Plan sync** when N merges, before N+1 is implemented: the main session checks each name in N+1's *Depends on* against the merged code (grep, no agent). A mismatch means a one-line plan edit, or the `planner` again if the design changes.
- Plan only one PR ahead, and not at all when N's own review might change an interface N+1 builds on (the main session judges this).

### Parallel waves (trial in Epic 03)
PRs that share no code, only release chores, may run as a wave:
- Wave membership is decided when the epic outline is written: PRs whose *Depends on* names only earlier merged work, and whose file lists (code and tests) don't overlap. One `planner` call writes and reviews the plans of the whole wave.
- Each wave PR is implemented by its own `implementer` in an `isolation: worktree` copy off the epic branch. Release chores are reserved, so the manifest, changelog and version never conflict.
- Gates and reviews run per PR as usual. The main session merges the PRs one at a time, applying the release chores each time; if a merge conflicts, it stops that PR and tells you rather than resolving it silently.
- **At most two agents at a time** (from 2026-12-17): five implementers in parallel, each running test suites, overloaded the CPU of the machine used for Epic 03. Split a bigger wave into pairs.
- PRs that depend on the wave wait for it. Whether it paid off is judged at the Epic 03 handoff from the usage log.

### Usage log (to measure what the changes save)
Each PR's plan ends with a **Usage** line: tokens for each agent run (from its completion notice: planner, implementer, gate-runner, reviewers) and a note on wall-clock time if known. The Epic 02 PRs have no such record, so Epic 03 is the baseline and the comparison is between its serial PRs and its wave.

## Epic handoff (stop for you)
Written or checked by the `planner` agent (the epic review), with its usage summarised from the log. A handoff document, `docs/epics/NN-*.md`, containing:
- what the epic adds, with links into the code
- **one consolidated set of test steps** for you to run on your machine
- every decision made on your behalf, so you can reverse any of them
- a summary of each PR's reviews, and known limitations

You test. Then either approve, and Claude merges the epic into `main`, or report findings, and they become fix PRs on the same epic.

## Claude still stops and asks when
- a change would alter PLAN.md's scope or its ground rules (§0)
- anything comes near the no-inspection rule: Claude never runs the tool against your live system
- an action is destructive or outward-facing (pushing, deleting your data, installing software)
- a blocker only you can resolve

Questions that don't block the work wait for the epic handoff, with the recommended default already applied.

## Epics
| Epic | PRs | Status |
|---|---|---|
| (Phase 1, first half) | 001 scaffold, 002 process collector | ✅ Tested by you, merged |
| **01 — Read-only collectors** | 003 services, 004 startup items, 005 scheduled tasks, 006 `Invoke-BloatScan`, 007 registry helper and timings, 008–009 Store-app startup entries | ✅ Tested by you, merged: [handoff](epics/01-collectors.md) |
| **02 — Enrichment + context card (Phase 2)** | 010 (Epic 01 follow-up), 011–019 | ✅ Tested by you, merged: [handoff](epics/02-enrichment.md) |
| 03 — Indicators, verdicts, report (Phase 3) | 020-021 merged; 022-026 in progress; 027-032 planned or outlined: [epic doc](epics/03-indicators-verdicts.md) | ⏸️ Paused (moving computers) |
| 04 — Actions, restore, drift (Phase 4) | to be planned | |
