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

## Models (from 2026-12-17, to save credits)
| Stage | Who | Model |
|---|---|---|
| Plan and plan review (steps 1-2), epic review before the handoff | the `planner` agent | Opus |
| Implementing, gates, merging, orchestration (steps 3-5, 7) | the main session | Sonnet |
| PR review (step 6) | built-in `code-review` (runs as part of the main session); `standards-spec-review`'s two `reviewer` agents | Sonnet |

The agents are defined in claude-pack (`C:\dev\claude-pack\agents`).

## Per PR (no stop for you)
1. **Plan:** `docs/pull-requests/NNN-*.md`, written by the `planner` agent.
2. **Plan review** (also `planner`) with the `gstack-plan` skill: challenge the scope, sketch two design shapes, screen for its eight design red flags, then review architecture, code quality, tests and performance. Findings and resulting plan changes go in the plan's **Plan review** section.
3. **Decisions inside the approved scope** (PLAN.md): Claude picks the recommended option and records it under **Decisions made for you**. You can reverse any of them at the epic test.
4. **Implement** on `pr/NNN-*`, branched from the epic branch.
5. **Gates:** tests pass on PowerShell 5.1 and 7, the linter reports nothing, and a mutation check (deliberately breaking key logic) shows each edge case is caught by a test.
6. **PR review:**
   - the built-in `code-review` skill, for correctness bugs
   - `standards-spec-review`: two reviewers that each start with a fresh context, one checking the conventions in PR 001 §3.5 and the linter settings, the other checking the PR plan
   - `blast-radius`, when the change touches shared code (adapters, helpers, the module loader or manifest)

   Fixes and findings go in the plan's **PR review** section.
7. **Merge** the PR into the epic branch (`--no-ff`).

## Epic handoff (stop for you)
Written or checked by the `planner` agent (the epic review). A handoff document, `docs/epics/NN-*.md`, containing:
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
| **02 — Enrichment + context card (Phase 2)** | 010 (Epic 01 follow-up), 011–018, see the [epic outline](epics/02-enrichment.md) | 🔨 In progress |
| 03 — Indicators, verdicts, report (Phase 3) | to be planned | |
| 04 — Actions, restore, drift (Phase 4) | to be planned | |
