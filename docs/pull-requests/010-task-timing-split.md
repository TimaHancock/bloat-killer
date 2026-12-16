# PR 010: where the scheduled-task scan spends its 33 seconds

**Status:** 🔨 Being implemented
**Branch:** `pr/010-task-timing-split`, merging into `epic/02-enrichment`
**Phase:** 1 follow-up, first PR of Epic 02
**Goal:** your Epic 01 re-test timed the scan per category: `ScheduledTask: 334 items in 33.2 s`, two thirds of the whole scan. Before changing anything, find out **which part** is slow.

> **Read-only.** The AI runs only mocked tests. Timing the real scan would mean querying your tasks, so only your run can answer this.

---

## 1. The two parts

[Get-BkScheduledTask.ps1](../../src/BloatKiller/Private/Collectors/Get-BkScheduledTask.ps1) does:
1. **One Windows query**, `MSFT_ScheduledTask` (CIM, the data behind `Get-ScheduledTask`). Windows builds every task's full definition here.
2. **Reading each task:** turning numbers into names, normalising paths, and looking up COM handler DLLs (a registry read per handler, cached).

With `-Verbose` it now also writes:
```
VERBOSE: Scheduled tasks: the Windows query took 30.1 s; reading 334 tasks took 3.1 s
```

## 2. What each answer leads to
| If most time is in... | Then (a later PR, after your Epic 02 test) |
|---|---|
| the Windows query | read tasks through the Task Scheduler's own COM interface (`Schedule.Service`), which skips the CIM layer. Commonly much faster, but every field would be read differently, so it's a rewrite of the data source and needs its own tests |
| reading the tasks | profile and fix that code; no change of data source |

Expectation (general knowledge, **not measured here**): the CIM query, which is known to be slow.

## 4. Files
| File | Change |
|---|---|
| `src/BloatKiller/Private/Collectors/Get-BkScheduledTask.ps1` | A stopwatch around the query and the reading; one verbose line; help mentions it |
| `tests/Unit/Private/Collectors/Get-BkScheduledTask.Tests.ps1` | The line is written once, with both times and the task count |
| `CHANGELOG.md`, `BloatKiller.psd1` | 0.7.2 |

## 5. Out of scope
Changing the data source: waits for your numbers (§2).

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

**Scope challenge:** the smallest change that answers the question. 3 files, no new functions. The alternative, switching to `Schedule.Service` now, is a speculative rewrite of a tested collector for a cause that hasn't been measured: not taken.

**1. Architecture:** no new module or boundary (design-twice doesn't apply). A `[Diagnostics.Stopwatch]`, as in `Invoke-BloatScan` (PR 007): unaffected by clock changes and by the mocked `Get-Date`. Verbose only, so the result's shape (which later phases use) doesn't change. No red flags.

**2. Code quality:** the "reading" time is measured after the query returns, so the two don't overlap. A query failure throws before the line, so no line is written for a failed scan (the existing error message says why).

**3. Tests:** the line appears exactly once, with both times and the count of 7 fixture tasks. The number format allows a decimal comma, for other display languages.

**4. Performance:** two stopwatch reads; nothing measurable.
