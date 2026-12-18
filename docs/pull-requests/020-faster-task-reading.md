# PR 020: faster scheduled-task reading

**Status:** 📝 Planned and self-reviewed (§11); not implemented yet
**Branch:** `pr/020-faster-task-reading`, merging into `epic/03-indicators-verdicts`
**Phase:** 3 (Epic 03), wave 1 with PR 021
**Depends on:** merged work only: `Get-BkScheduledTask` (PRs 005, 010) and its tests and fixture. Nothing from PR 021.
**Parallel wave:** implemented in its own worktree at the same time as PR 021. The two PRs share **no code or test file** (021 adds only new files plus one line in `tests/Unit/Module.Tests.ps1`, which this PR doesn't touch). Only the release chores overlap, and the main session applies those at merge.
**Goal:** your Epic 02 timing was `the Windows query took 3.8 s; reading 334 tasks took 27.9 s`. Cut the **reading** time, with every output field unchanged.

> **Read-only, and verified without your computer.** The AI changes the code and proves with mocked tests on made-up tasks that every field is the same and that the slow step is gone. It cannot measure the time: that needs your tasks, so **you** measure it at the Epic 03 test (§7).

---

## 1. What is slow, from reading the code

27.9 s for 334 tasks is about 80 ms per task. Per task, [Get-BkScheduledTask.ps1](../../src/BloatKiller/Private/Collectors/Get-BkScheduledTask.ps1) does:

| Step | Cost |
|---|---|
| State, RunLevel, Principal, Settings: numbers to names, property reads | local; microseconds |
| Repetition interval to a timespan | local string parsing |
| Exec program: `ConvertTo-BkExpandedPath` (string work and `ExpandEnvironmentVariables`), `ConvertTo-BkTextOrNull` | local; well under 1 ms per call |
| COM handler DLL: one registry read **per class ID**, cached | a few dozen reads in all, not per task |
| **`$classOf` for every trigger and every action**: reads `CimClass.CimClassName` first | `CimClass` on a real CIM object builds a full class description (every property and qualifier), and may ask Windows for the class schema. This is the only per-object step that can leave the process |

Nothing else in the loop can plausibly cost tens of milliseconds per task, so the outline's hypothesis holds as far as the code can tell: the class lookup is the suspect. The same class name is in `CimSystemProperties.ClassName`, a plain field every CIM object carries, read locally.

## 2. The change

`$classOf` reads, in order:
1. `CimSystemProperties.ClassName` (every real CIM object has it; local)
2. the class at the end of the CIM type name (kept for made-up objects and as a safety net)

The `CimClass` read is **removed**, not kept as a third fallback: a real object always has (1), so `CimClass` would only ever be reached by a damaged object, and keeping it would keep the slow path reachable.

Nothing else changes: same trigger map, same `Other` for the monthly trigger (CIM gives it as the base class `MSFT_TaskTrigger`), same actions, same skip-and-verbose for a damaged task, same timing line.

## 3. Files

| File | Change |
|---|---|
| `src/BloatKiller/Private/Collectors/Get-BkScheduledTask.ps1` | `$classOf` as §2; its comment and the help's "trigger's kind comes from its CIM class name" line say where the name is read and why `CimClass` is avoided |
| `tests/Unit/Private/Collectors/Get-BkScheduledTask.Tests.ps1` | new tests (§5); one test renamed |
| `tests/Fixtures/MSFT_ScheduledTask.json` | the 23 `"CimClass": { "CimClassName": X }` become `"CimSystemProperties": { "ClassName": X }`, the shape the code now reads; `_note` updated. The two `_typeName` triggers stay as they are (the fallback) |

3 files. No new function, no new file.

## 4. Out of scope

- **Reading tasks through `Schedule.Service`** (the Task Scheduler's COM interface): the second design shape (§11), taken only if your re-test shows this fix doesn't help.
- Any change to the Windows query (3.8 s) or to the output shape.
- Extra timing lines: the existing line already splits query and reading, which is what your re-test needs.
- Swapping the two `Where-Object` pipelines per task for `.Where()`: under a second in all at most; not the 27.9 s. Left as is.

## 5. Tests, written first

Steps, in order (each ends in a state the implementer checks):
1. **Fixture first:** change the fixture to `CimSystemProperties`. Run the collector tests: the trigger-kind and action tests **fail** (every trigger reads `Other`, every action `Other`), proving the fixture now drives the new path.
2. **Trap test (fails before the fix):** a context where every fixture trigger and action also gets a `CimClass` script property that **throws** when read (`Add-Member -MemberType ScriptProperty`). Expect: all 7 tasks returned, trigger kinds and action types exactly as in the full snapshot, and no "Skipped task" verbose line. With the current code each task throws on `CimClass` and is skipped, so this fails.
3. **Real CIM object test:** one fixture trigger replaced by a genuine in-memory `Microsoft.Management.Infrastructure.CimInstance` built in the test (`[CimInstance]::new('MSFT_TaskLogonTrigger', 'Root/Microsoft/Windows/TaskScheduler')` with `Enabled` and `Repetition` added as properties). This builds an object in memory; **it queries nothing**. Expect `AtLogon`. It proves the code reads the real .NET property through PowerShell's real CIM adapter, not just a look-alike field. If the constructor isn't available on one of the shells, the implementer drops this test and records why in §12 (never a silent skip).
4. **Fix** `$classOf`. Steps 1-3 go green; every existing collector test stays green (the safety net for "every field unchanged").
5. Rename the test "reads the trigger kind from the CIM type name when CimClass is missing" to "... when CimSystemProperties is missing".

| Area | Checks |
|---|---|
| Class from `CimSystemProperties` | every trigger kind and action type in the full snapshot (existing tests, now fed by the new fixture shape) |
| `CimClass` never read | trap test (step 2) |
| Real CIM object | step 3 |
| Type-name fallback | existing test: a trigger without `CimSystemProperties`, type name with and without a namespace |
| Empty `ClassName`; no source at all | new in-test objects: empty name falls through to the type name; neither gives `Other` and the task is kept |
| Monthly trigger | existing: base class gives `Other` |
| Damaged task | existing: skipped, named in a verbose line, the others listed |
| Timing line | existing: exactly one line, same wording |
| Output shape | existing: property names and order for task, action, trigger |

### Edge cases and the mutations the gate-runner should try
| Edge case | Mutation (each must fail a test) |
|---|---|
| Real objects use `CimSystemProperties` | delete the `CimSystemProperties` branch |
| `CimClass` must never be read | put a `CimClass` read back in front of `CimSystemProperties` |
| Made-up objects without `CimSystemProperties` | delete the type-name fallback |
| Type name without a namespace | change the fallback regex `[#/]` to `/` |
| Unknown class is `Other` | make `$classOf` return the raw class name for unmapped triggers (drop the `Other` default) |
| `ClassName` present but empty falls through to the type name | treat an empty `ClassName` as found (return `''`). Caught by a new test: a trigger with an empty `ClassName` and a type name ending `MSFT_TaskDailyTrigger` reads `Daily` |
| Neither source present | make `$classOf` throw instead of returning `$null`. Caught by a new test: a trigger with neither reads `Other`, an action with neither is `Other` with an empty `Command`, and the task is not skipped |

## 6. Release chores (main session, at merge)
- `BloatKiller.psd1`: patch version (0.15.x; the exact number depends on merge order with PR 021). No export change.
- `CHANGELOG.md`: "Scheduled tasks are read faster: each trigger's and action's kind is taken from a field the object carries, instead of asking for its full CIM class. Output unchanged."
- `README.md`, `PLAN.md`: nothing.

## 7. How it is verified (no run against your computer)

| What | Who, how |
|---|---|
| Every output field unchanged | the AI: the existing collector suite (full snapshot of 7 made-up tasks, every field) runs unchanged against the new code |
| The slow step can no longer happen | the AI: the trap test fails the moment anything reads `CimClass` |
| The code reads real CIM objects correctly | the AI: an in-memory `CimInstance`, no query |
| **The time saved** | **you, at the Epic 03 test.** Steps for the handoff below |
| Same fields on your real tasks | **you, at the Epic 03 test** |

Test steps for the Epic 03 handoff (you run these; the files stay on your computer):
```powershell
# 1. On main (before), in a new elevated PowerShell:
Import-Module .\src\BloatKiller\BloatKiller.psd1 -Force
(Invoke-BloatScan -Category ScheduledTask -Verbose).ScheduledTasks |
    ConvertTo-Json -Depth 6 | Set-Content "$env:TEMP\bk-tasks-before.json"
# note the line "Scheduled tasks: the Windows query took ... reading 334 tasks took ..."

# 2. On the epic branch (after), in another new elevated PowerShell: the same, to bk-tasks-after.json

# 3. Compare
Compare-Object (Get-Content "$env:TEMP\bk-tasks-before.json") (Get-Content "$env:TEMP\bk-tasks-after.json")
```
Expected: the reading time well below 27.9 s; `Compare-Object` shows nothing, or only a `State` that changed between the runs (a task that started or finished). If the reading time hasn't dropped, the next step is the second shape (§11), as a fix PR on this epic.

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Scope challenge
- **Already exists:** the type-name fallback in `$classOf` already reads the class locally; the change reorders one lookup and drops another. The stopwatch line from PR 010 is the measuring tool; no new one needed.
- **Minimum change:** one scriptblock (about 10 lines), the fixture's shape, and three tests. Rewriting the data source is deferred until a measurement asks for it.
- **Size:** 3 files, no new function or class: well under the 8-file line.
- **Distribution:** no new artefact.

### 1. Architecture
No new module or boundary. The outline asks for the second shape anyway, as the fallback:

| | A (plan): fix the class lookup | B: read tasks through `Schedule.Service` |
|---|---|---|
| Change | one scriptblock; same CIM query, same fields | a new adapter (COM), every field read and named differently (`ITaskDefinition`, trigger type numbers, action type numbers), the conversion rewritten |
| Risk to the 7-task snapshot | none by design: the existing suite runs unchanged | every field re-derived; the suite would need a second fixture in COM shape |
| Addresses | the reading time (27.9 s), which is where your numbers put it | the query time (3.8 s) too, but that is not the problem |
| Files | 3 | about 6 (adapter + test, collector, fixture, test) |

```
B, sketched (not implemented):
  Get-BkTaskServiceFolder -Path <string>           # adapter: Schedule.Service, Connect(), GetFolder(), GetTasks(1)
      -> objects { Name; Path; State; Definition.Triggers[Type:int]; Definition.Actions[Type:int]; Principal }
  Get-BkScheduledTask                              # walks folders, maps COM type numbers to the same names
```
**Pick: A.** It hides the same behaviour behind the same interface (`Get-BkScheduledTask`, unchanged output) at a fraction of the change, and it targets the measured cost. B stays the recorded fallback.

**Red flags:**
- *Two ways to do one task:* the class name had three sources; it now has two, and the second exists only for objects that lack the first (tests, damaged objects). Not removed: the fixture's two `_typeName` triggers test it, and a damaged real object would otherwise read `Other` silently.
- *Hand-synced list:* the trigger map is unchanged and still the one place the class names are listed.
- Others (shallow module, leakage, temporal split, pass-through, split ownership, importable internals): not present; the change is inside one function.

**Security:** read-only; no new data read or written.
**Realistic failure:** the hypothesis is wrong and the time is spent elsewhere (for example in PowerShell's CIM adapter on every property read). Handled: the change is still correct and cheap, your re-test shows it (§7), and B is ready as the next step. A wrong class name can't slip through silently either: the before/after comparison in §7 catches any field that differs.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| Medium | The fixture said "exactly the properties of its CIM class, plus CimClass.CimClassName": after the change it would no longer be the shape the code reads, and the tests would pass through the fallback instead | fixture switched to `CimSystemProperties` (step 1 proves the switch) |
| Medium | an empty `ClassName` must fall through, not count as found | edge case and mutation added (§5) |
| Low | the help and the scriptblock comment describe `CimClass` | both updated to say where the name comes from and why `CimClass` is avoided |
| Low | duplicated code: none added; `$classOf` stays the single lookup | none |

Error handling: unchanged. A property read that throws still skips that task with its verbose line.

### 3. Tests
Every branch of the new `$classOf` has a test: `CimSystemProperties` present (snapshot), empty `ClassName` (new), absent with a type name (existing), neither (new: `Other`, task kept). The two new cases are added to the test file as in-test objects, not to the shared fixture, so the snapshot counts stay at 7. The trap test is the one that fails if the slow read comes back; the real-`CimInstance` test is the one that fails if real objects expose the name differently from the fakes. Expected values are the existing snapshot's, taken from the PR 005 plan, not recomputed.

### 4. Performance
- Per task: 1-6 trigger and action lookups, each now a property read instead of a class description (and possibly a call to Windows). Scale: 334 tasks, about 1,000 lookups on your machine.
- No new caching needed: the class name is per object.
- The gain is **not measured here** (no benchmark invented); §7 measures it on your computer.

---

## Decisions made for you
| Decision | Why | Reverse at the epic test by |
|---|---|---|
| `CimClass` is removed from the lookup, not kept as a last fallback | keeping it keeps the slow path reachable; a real object always has `CimSystemProperties` | asking for it back as a third fallback |
| No extra timing lines | PR 010's line already separates query and reading | asking for per-step timing |
| `Schedule.Service` only if your re-test shows no gain | your numbers put the time in reading, not the query (outline §4) | asking for B now |

## 12. PR review

- **Gates:** 982 tests pass on pwsh 7 and on 5.1; lint clean; all seven mutations caught. (The gate-runner reported mutation b as missed; the main session re-applied it correctly, 33 of 41 tests failed, so it is caught.)
- **standards-reviewer:** one hard finding, a `Context` line and `BeforeAll {` joined onto one line in the test file. Fixed in c64b722. Two judgement calls: a stray blank line removed (restored); near-identical task shells in two new contexts (left, two uses of four lines).
- **spec-reviewer:** nothing missing. The implementer's deviations (null `Repetition` on the in-memory object, 22 fixture entries not 23) are acceptable; the plan's 23 was a miscount (the 23rd match is the `_note`).
- **code-review (medium):** two nits, left. (1) A `CimSystemProperties` object with no `ClassName` member would make strict mode skip the task; real CIM objects always have it. (2) The live shape of nested instances can only be confirmed at your epic re-test (already in section 7).
- **blast-radius:** not needed; the change is inside one collector.

---

**Usage:** implementer 70,255; gate-runner 72,198 (plus 40,650 for an interim report); standards-reviewer 51,484; spec-reviewer 50,651; planner 141,633 (shared with PR 021; outline 135,860 is epic-level). Code-review ran in the main session (not metered here).
