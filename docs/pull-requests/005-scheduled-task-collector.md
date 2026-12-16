# PR 005 — Scheduled task collector

**Status:** 🟢 Implemented and PR-reviewed (§12); merging into `epic/01-collectors`. You test it at the Epic 01 handoff
**Branch:** `pr/005-scheduled-task-collector`, merging into `epic/01-collectors`
**Phase:** 1 (skeleton + collectors)
**Goal:** A read-only list of every scheduled task. For each one: where it sits in Task Scheduler, whether it is enabled or hidden, which account it runs as and with what rights, what makes it start (logon, boot, a schedule, an event), and which program or DLL it actually runs. Phase 3 needs this to spot vendors that re-enable themselves through a task; Phase 4 disables tasks by their full name.

> **Read-only.** Nothing is enabled, disabled, run or changed. The AI runs only mocked tests; you do the first real run (§8), at the Epic 01 handoff.

---

## 1. Data sources

### 1.1 CIM `MSFT_ScheduledTask` (one query)
The same data `Get-ScheduledTask` shows, read from the CIM namespace `Root/Microsoft/Windows/TaskScheduler` through the existing `Get-BkCimInstance` adapter.

| Property | Used for |
|---|---|
| `TaskName`, `TaskPath` | identity, e.g. `\FakeVendor\` + `FakeVendorUpdateTask` |
| `State` | Ready / Disabled / Running / Queued / Unknown |
| `Author`, `Description` | context (the author text is self-declared, so Phase 3 treats it as a hint only) |
| `Actions` | what runs: a program (`Execute`, `Arguments`, `WorkingDirectory`) or a COM handler (`ClassId`) |
| `Triggers` | what starts it; each trigger's kind comes from its CIM class name, e.g. `MSFT_TaskLogonTrigger` |
| `Principal` | `UserId` or `GroupId`, and `RunLevel` (Highest = runs with admin rights) |
| `Settings` | `Hidden` (not shown in Task Scheduler unless "Show hidden tasks" is on) |

**Adapter change:** `Get-BkCimInstance` gets an optional `-Namespace` parameter, passed to `Get-CimInstance` only when given. Existing callers don't change.

**Admin rights:** without elevation, Windows returns only the tasks this user may see, without an error. `Get-BloatEnvironment` (PR 001) already reports whether the session is elevated.

### 1.2 COM handler tasks: which DLL runs
Many tasks (Microsoft's especially) run a COM object instead of a program. The action holds only a class ID such as `{11111111-...}`. The DLL is found in the registry, read with the existing `Get-BkRegistryKey`:

`HKLM:\SOFTWARE\Classes\CLSID\{ClassId}\InprocServer32`, default value → normalised with `ConvertTo-BkExpandedPath`.

Each class ID is read once even if several tasks use it.

---

## 2. Translating CIM values

CIM returns some values as numbers. The collector maps them to names, and passes through values that are already names:

| Field | Numbers |
|---|---|
| `State` | 0 Unknown, 1 Disabled, 2 Queued, 3 Ready, 4 Running |
| `RunLevel` | 0 Limited, 1 Highest |

Trigger kinds, from the trigger's CIM class name:

| Class | `Type` |
|---|---|
| `MSFT_TaskLogonTrigger` | `AtLogon` |
| `MSFT_TaskBootTrigger` | `AtStartup` |
| `MSFT_TaskDailyTrigger` | `Daily` |
| `MSFT_TaskWeeklyTrigger` | `Weekly` |
| `MSFT_TaskTimeTrigger` | `Once` (may still repeat) |
| `MSFT_TaskEventTrigger` | `OnEvent` |
| `MSFT_TaskIdleTrigger` | `OnIdle` |
| `MSFT_TaskSessionStateChangeTrigger` | `OnSessionChange` (lock, unlock, connect, ...) |
| `MSFT_TaskRegistrationTrigger` | `OnRegistration` (when the task is created or changed) |
| anything else (e.g. monthly triggers, which CIM shows as the base class `MSFT_TaskTrigger`) | `Other` |

A trigger's `Repetition.Interval` (an ISO 8601 duration such as `PT1H`) becomes a `[timespan]` (`01:00:00`).

---

## 3. Output: one `BloatKiller.ScheduledTask` per task

| Property | Type | Example | Notes |
|---|---|---|---|
| `Name` | string | `FakeVendorUpdateTask` | |
| `Path` | string | `\FakeVendor\` | folder in Task Scheduler |
| `FullName` | string | `\FakeVendor\FakeVendorUpdateTask` | `Path` + `Name`: the identity Phase 4 uses |
| `State` | string | `Ready` | §2 |
| `IsEnabled` | bool | `True` | `State` isn't `Disabled` |
| `IsHidden` | bool | `False` | |
| `Author` | string | `FakeVendor Inc.` | may be `$null` |
| `Description` | string | | may be `$null` |
| `RunAs` | string | `SYSTEM` | `UserId`, or `GroupId` when there's no user (e.g. `Users`) |
| `RunsElevated` | bool | `True` | `RunLevel` is Highest |
| `Triggers` | object[] | `{ Type = AtLogon; Enabled = True; RepeatEvery = $null }` | empty when the task only runs on demand |
| `Actions` | object[] | see below | in task order |

Each action:

| Property | Exec action | COM handler action |
|---|---|---|
| `Type` | `Exec` | `ComHandler` (anything else: `Other`, whose `Command` is the CIM class name, e.g. `MSFT_TaskSendEmail`; §12) |
| `Command` | `Execute` and `Arguments` as stored, joined by a space | the class ID |
| `ExecutablePath` | `Execute` through `ConvertTo-BkExpandedPath` (variables expanded, quotes removed). Per-user variables (`%LOCALAPPDATA%` ...) stay as written unless the task runs as the current user, matched on domain and name; the rest is still expanded (§12) | the DLL from §1.2 (or the `LocalServer32` program, §12), or `$null` if not registered |
| `Arguments` | `Arguments`, or `$null` | `$null` |
| `WorkingDirectory` | as stored, or `$null` | `$null` |
| `ClassId` | `$null` | the class ID |

`Execute` holds only the program (the arguments are a separate field), so it isn't split on spaces.

---

## 4. Edge cases

| Case | Handling |
|---|---|
| No triggers (runs only on demand or from another program) | `Triggers` is empty |
| Disabled trigger on an enabled task | Listed with `Enabled = $false` |
| No `Principal` or `Settings` (seen on damaged task definitions) | `RunAs`/`RunsElevated`/`IsHidden` are `$null`/`$false`; the task is still listed |
| `Execute` with quotes or `%windir%` | Normalised (§3) |
| `Execute` blank (damaged action) | `ExecutablePath = $null` (added in §11) |
| Class ID with or without braces | Normalised to `{...}` before the registry lookup (added in §11) |
| Trigger without a repetition, or `Enabled` empty | `RepeatEvery = $null`; `Enabled = $true` (Windows' default) (added in §11) |
| COM class ID not registered, or its key unreadable | `ExecutablePath = $null`; unreadable keys get one `Write-Verbose` |
| COM class registered only as an out-of-process server (`LocalServer32`) | Its program is used (added in §12) |
| Empty COM class ID | `ClassId`/`Command` `$null`, no registry read (added in §12) |
| A task whose data can't be read | Skipped with a `Write-Verbose` naming it; the scan goes on (added in §12) |
| Repetition interval empty or malformed | `RepeatEvery = $null` |
| CIM query fails (for example the Task Scheduler service is stopped) | Throws `Could not query scheduled tasks: ...` |

---

## 5. Files

| File | Purpose |
|---|---|
| `src/BloatKiller/Private/Adapters/Get-BkCimInstance.ps1` | Optional `-Namespace` |
| `src/BloatKiller/Private/Collectors/Get-BkScheduledTask.ps1` | The collector |
| `tests/Fixtures/MSFT_ScheduledTask.json` | **Made-up** tasks, shaped like CIM output (nested `CimClass.CimClassName` on triggers and actions) |
| `tests/Unit/Private/Adapters/Get-BkCimInstance.Tests.ps1` | Tests for `-Namespace` passed / not passed |
| `tests/Unit/Private/Collectors/Get-BkScheduledTask.Tests.ps1` | Collector tests (the COM registry keys are faked inline) |
| `CHANGELOG.md`, `BloatKiller.psd1` (0.5.0) | Housekeeping |

### Fixture contents (all invented)
| Task | Shows |
|---|---|
| `\FakeVendor\FakeVendorUpdateTask` | Exec with quotes and arguments; logon trigger + daily trigger repeating every hour; SYSTEM, Highest |
| `\FakeVendor\FakeVendorTelemetry` | Disabled; hidden; a test-owned `%BK_TEST_ROOT%` path; boot trigger known only by its CIM type name |
| `\Microsoft\Windows\FakeMaintenance\FakeComTask` | COM handler with a registered class ID; idle trigger; group `Users` |
| `\FakeOrphanCom` | COM handler whose class ID isn't registered; Running (state 4); one-time trigger repeating every 15 minutes |
| `\FakeOnDemand` | no triggers; state and run level already names (`Queued`, `Highest`); blank arguments; an out-of-process COM handler with an empty `InprocServer32` (§12) |
| `\FakeEventTask` | event, disabled session-change, base-class (`Other`), weekly and registration triggers; three actions (Exec mixing `%BK_TEST_ROOT%` and the per-user `%USERNAME%`, COM with a bare class ID, e-mail); runs as `FAKEDOM\FakeUser` |
| `\FakeBroken` | no `Principal`, no `Settings`, malformed interval, a trigger with empty `Enabled` and no `Repetition`, blank program, empty COM class ID, a trigger type name without a namespace |

---

## 6. Out of scope
- **Last run time, last result and next run time.** CIM returns these only through a separate call per task, which could take many seconds on a few hundred tasks. Deferred to Phase 2 enrichment.
- **Per-user COM registrations** (`HKCU\Software\Classes\CLSID`), which can override the machine one: a "COM hijack" check for Phase 3.
- Task XML, file hashes and signatures (Phase 2); judging tasks (Phase 3); disabling (Phase 4).
- Tasks on other computers.
- **Bare program names** (`powershell.exe`, `rundll32`) stay bare in `ExecutablePath`. Services and startup items have the same case, so one shared resolver (System32, then `PATH`) belongs in Phase 2.
- **32-bit PowerShell** sees a redirected registry and `%ProgramFiles%`. This affects every collector, so `Invoke-BloatScan` (PR 006) will refuse to run in a 32-bit process on 64-bit Windows.

---

## 7. Tests (all mocked)

| Area | Checks |
|---|---|
| `Get-BkCimInstance` | `-Namespace` passed through when given, absent when not |
| Collector: query | One `MSFT_ScheduledTask` query in `Root/Microsoft/Windows/TaskScheduler`; CIM failure throws the clear message |
| Collector: identity | `Name`, `Path`, `FullName` |
| Collector: state | Numbers and names both map; `IsEnabled` follows `Disabled`; `IsHidden` |
| Collector: principal | `RunAs` from `UserId`, else `GroupId`; `RunsElevated` |
| Collector: triggers | Each §2 class → `Type`; unknown → `Other`; `Enabled`; `RepeatEvery` from `PT1H`; malformed → `$null`; no triggers → empty |
| Collector: actions | Exec normalised; arguments and working directory; COM resolved through the registry; unregistered → `$null`; two actions in order |
| Collector: registry | Each class ID read once; reads only under `HKLM:\SOFTWARE\Classes\CLSID\`; unreadable key logged |
| Output shape | Type name `BloatKiller.ScheduledTask`, properties in §3 order |
| Mutation check | Break the state map, the trigger class map, `GroupId` fallback and the COM lookup; a test must fail each time |

---

## 8. How you'll test it yourself (at the Epic 01 handoff)
```powershell
# fresh window, as admin, from c:\dev\bloat_killer
.\build\Invoke-Tests.ps1
Import-Module .\src\BloatKiller\BloatKiller.psd1 -Force
$tasks = & (Get-Module BloatKiller) { Get-BkScheduledTask }

$tasks.Count                                     # compare: (Get-ScheduledTask).Count
$tasks | Group-Object State | Select-Object Name, Count
$tasks | Where-Object { $_.Path -notlike '\Microsoft\*' } | Format-Table FullName, State, RunAs, RunsElevated
$tasks | Where-Object { $_.Triggers.Type -contains 'AtLogon' } | Select-Object FullName, @{ n = 'Runs'; e = { $_.Actions.ExecutablePath } }
```
Compare a few with **Task Scheduler** (`taskschd.msc`): the Triggers tab, the "Run with highest privileges" box, the account on the General tab, and the Actions tab (for a COM handler task the Actions tab shows only "Custom Handler"; `ExecutablePath` should show the DLL).

---

## 9. Questions (decided for you per docs/WORKFLOW.md; see §11)
1. Defer last/next run time and last result to Phase 2?
2. One object per task with nested `Triggers`/`Actions`, rather than one row per action?
3. Resolve COM handler DLLs now (HKLM only), rather than leave them for Phase 2?

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Decisions made for you (reversible at the epic test)
| Question (§9) | Decision | Why |
|---|---|---|
| 1. Last/next run time and last result | **Deferred to Phase 2** | One extra CIM call per task; nothing in Epic 01 needs them. Phase 2 can add them (see shape B below) |
| 2. One object per task | **Yes** | A task is what Phase 4 disables, and what Task Scheduler shows. Actions and triggers stay nested; the report can flatten them |
| 3. COM handler DLLs now, HKLM only | **Yes** | Without it, COM tasks have no file for Phase 2 to check. Per-user overrides are a Phase 3 hijack check (§6) |

### Scope challenge
- **Already exists:** `Get-BkCimInstance` (needs only `-Namespace`), `Get-BkRegistryKey`, `ConvertTo-BkExpandedPath`. No new adapter.
- **Minimum change:** COM resolution is the only optional part, and decision 3 keeps it. Last-run data is deferred.
- **Complexity check:** 6 files, 1 new function. Under the threshold.
- **Distribution:** not applicable.

### 1. Architecture
**Data flow:**
```
Get-BkCimInstance MSFT_ScheduledTask (TaskScheduler namespace) ──► one row per task
        │
        ├─► State / RunLevel numbers ──► names (§2)
        ├─► each trigger ──► class name ──► Type, Enabled, RepeatEvery
        └─► each action
               ├─ Exec ──► ConvertTo-BkExpandedPath(Execute)
               └─ ComHandler ──► Get-BkRegistryKey ...\CLSID\{id}\InprocServer32   (once per class ID)
```

**Two shapes:**
| | A (plan): CIM through the existing adapter, logic in the collector | B: a new adapter on the `Schedule.Service` COM object |
|---|---|---|
| Last-run data | not available without a call per task (deferred) | available on each task object at no extra cost |
| Testability | CIM rows are plain data; JSON fixtures fake them, so every rule is tested | the COM objects can't be faked as JSON; the adapter would have to flatten them, putting trigger/action logic where tests replace it |
| New code | one adapter parameter | a new adapter with real logic |

**Pick: A.** It keeps every rule in the tested collector, and reuses the one CIM seam. If Phase 2 wants last-run data, a small COM adapter returning only `{ FullName; LastRunTime; LastTaskResult; NextRunTime }` can be added then, with nothing to unpick.

**Red-flag screen:**
| # | Flag | Finding | Fix |
|---|---|---|---|
| 4 | Pass-through | `-Namespace` is forwarded unchanged | Accepted: the adapter is the CIM test seam |
| 8 | Hand-synced list | The trigger class map could be repeated in the report later | One table in the collector; later code reads `Type` |
| 1, 2, 3, 5, 6, 7 | — | None | — |

**Security:** read-only. One CIM query and registry reads. No CIM methods are invoked and nothing is written.

**Realistic failure (unverified data shape).** The plan assumes each trigger and action carries `CimClass.CimClassName`. I can't check real output on your machine. If it were missing, every trigger would read `Other`. **Added:** fall back to the class name at the end of the object's CIM type name (`...#Root/Microsoft/Windows/TaskScheduler/MSFT_TaskLogonTrigger`), and your epic test compares trigger types with Task Scheduler.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| Medium | A blank `Execute` would give an empty path | `ExecutablePath = $null` (§4) |
| Medium | Class IDs may come with or without braces | Normalise before the lookup (§4) |
| Low | `Command` joins `Execute` and `Arguments` without adding quotes, so it can look ambiguous | Keep it as stored; `ExecutablePath` is the field to trust. Say so in the help |
| Low | A trigger may have no `Repetition` object, or an empty `Enabled` | Handled (§4) |

### 3. Tests
| Severity | Finding | Change to plan |
|---|---|---|
| Medium | Strict mode fails on a property that doesn't exist. Real CIM objects always have every property (empty ones are `$null`) | Fixture objects carry every property, `$null` where absent, so tests match real shapes. The broken task uses `$null`, not missing properties |
| Medium | The class-name fallback is new | One fixture trigger has no `CimClass`, only a type name |
| Medium | "Each class ID read once" | Two fixture tasks share one class ID |
| Low | Braces normalisation | One fixture class ID without braces |

### 4. Performance
- One CIM query. A normal PC has a few hundred tasks; the query time on your machine is **unknown** (tests can't measure it).
- One registry read per distinct COM class ID (typically dozens).
- No per-task calls (last-run data deferred for exactly this reason).

### Revised build order
1. `Get-BkCimInstance -Namespace` and its tests
2. Fixture (every property present; shared class ID; brace-less class ID; type-name-only trigger)
3. `Get-BkScheduledTask` and its tests
4. Gates (5.1 + 7 tests, lint, mutation check), then PR review

**Not in scope:** unchanged from §6.

---

## 12. PR review (self-review, per docs/WORKFLOW.md)

Three passes ran on the code: the built-in `code-review`, then `standards-spec-review` (two fresh reviewers, one against the coding standards, one against this plan), then mutation checks. None of them ran anything against your machine.

### What the reviews changed
| # | Found by | Problem | Fix |
|---|---|---|---|
| 1 | code-review | The type-name fallback needed a `/` before the class name, so `...#MSFT_TaskLogonTrigger` (no namespace) read as `Other` | Matches `#` or `/` |
| 2 | code-review, spec review | A task running as another user with `%LOCALAPPDATA%` in its program expanded into *your* profile, so Phase 2 would check the wrong file. The first fix then skipped all normalisation; the spec review caught that, and that the user was matched by name only | Per-user variables stay as written unless the task runs as you, matched on **domain and name**; everything else (`%SystemDrive%`, quotes, `\??\`) is still normalised |
| 3 | code-review | One damaged task (a missing property under strict mode) would stop the whole scan | Each task is converted in its own `try`; a failure is skipped and named in a verbose message |
| 4 | code-review, spec review | COM handlers registered as an out-of-process `.exe` (`LocalServer32`) looked unregistered; an empty `InprocServer32` also stopped the lookup | Falls back to `LocalServer32` in both cases |
| 5 | code-review | An empty class ID became `{}` and was looked up | `ClassId`/`Command` are `$null`, no lookup |
| 6 | standards review | Six positional arguments to build an action | One hashtable of named fields (read by index, since strict mode throws on a missing key read with a dot; the tests caught that on the first run) |
| 7 | standards review | A malformed repeat interval was ignored silently | Logged with `Write-Verbose` |
| 8 | standards review | Redundant trims; a helper named like a value (`$trimmed`) | Removed; renamed `$textOrNull` |
| 9 | spec review | `Command` for e-mail/message actions was unspecified; the fixture table and CHANGELOG lagged | `Command` names the CIM class (§3, tested); table and CHANGELOG updated |

### Judgement calls kept as they are
- **Reading `$env:USERNAME`/`$env:USERDOMAIN` in the collector**, like PR 004 reads `%APPDATA%`. An adapter just for this would add a layer with nothing varying across it; the tests set and restore the variables.
- **"Read a registry key, log on failure" now exists in three collectors.** Worth one shared helper, but in its own small change, not this PR. Noted for after Epic 01.
- **Bare program names and 32-bit PowerShell** are handled outside this PR (§6): Phase 2's shared path resolver, and a 32-bit guard in `Invoke-BloatScan` (PR 006).

### Checks
- **Tests:** all pass on PowerShell 7.7.1 and 5.1 (Pester 5.7.1).
- **Lint:** no findings.
- **Mutation checks**, each caught by at least one failing test:
  - the state map (off by one)
  - a trigger class removed from the map
  - no `GroupId` fallback
  - COM lookup skipped
  - no type-name fallback
  - class ID not cached
  - braces not added
  - empty `Enabled` read as disabled
  - fallback needing a `/`
  - per-user variables always expanded
  - domain ignored
  - nothing expanded for other users
  - no `LocalServer32` fallback
  - an empty `InprocServer32` stopping the lookup
  - no per-task catch
  - empty class ID getting braces
  - interval error silent
- **Not verified:** anything on your real machine, including whether real trigger objects carry `CimClass` (the fallback covers it if not). That is your Epic 01 test (§8).
