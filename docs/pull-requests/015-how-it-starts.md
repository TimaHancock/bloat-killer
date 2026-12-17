# PR 015: every way a program starts, and when its tasks last ran

**Status:** 🔨 Being implemented
**Branch:** `pr/015-how-it-starts`, merging into `epic/02-enrichment`
**Phase:** 2 (Epic 02)
**Goal:** the card's **How it starts** section (PLAN §4.1). For any item the scan found (process, service, startup entry or scheduled task):
1. **Every start entry for the same program** that the collectors know about: services, startup entries (Run keys, Startup folder, packaged apps) and scheduled tasks. "Belt and braces" (a vendor's service plus task plus Run key) shows up here.
2. **For each scheduled task:** when it last ran, what that run returned, and when it runs next (deferred from PR 005).

WMI event subscriptions aren't collected (Epic 01 decision), so the result says WMI wasn't checked.

> **Read-only.** The AI runs only mocked tests on made-up items. Nothing is queried on your machine.

---

## 1. Pieces

| Piece | Kind | Contract |
|---|---|---|
| `Get-BkProgramFile -Item` | Helper, new | The full paths of the file(s) an item runs, cleaned up (`ConvertTo-BkWindowsPath`) and found (`Resolve-BkExecutablePath`, for bare names): process → `Path`; service → `ServiceDll` if it has one, else `ExecutablePath`; startup entry → `ExecutablePath`; scheduled task → every action's `ExecutablePath` (programs, and the DLL behind a COM-handler action). Unresolvable ones are left out; duplicates once. Any other object → thrown |
| `Get-BkStartMethod -Item -Scan` | Enrich, new, no system access of its own | `BloatKiller.StartMethods { ProgramFiles; ViaHostProgram; Services; StartupItems; ScheduledTasks; WmiChecked }`: the scan's services, startup entries and tasks whose program file is one of this item's |
| `Get-BkScheduledTaskRunInfo -TaskPath -TaskName` | Adapter, new | [`Get-ScheduledTaskInfo`](https://learn.microsoft.com/powershell/module/scheduledtasks/get-scheduledtaskinfo) for one task, as `BloatKiller.TaskRunInfo { LastRunTime; LastResult; LastResultHex; LastResultMeaning; NextRunTime; MissedRuns }`. Task gone → `$null`; other errors thrown |
| `Test-BkNotFoundError -ErrorRecord` | Helper, new (shared) | Is this a CIM cmdlet's own "not found" error (`CmdletizationQuery_NotFound*`)? Used by `Get-BkNetEndpoint` (PR 014) and the run-info adapter, so the rule lives once |

## 2. Rules

| Situation | Handling |
|---|---|
| Paths compared | after clean-up and resolving, ignoring case |
| A shared svchost service | matched by its DLL, so `svchost.exe` doesn't tie it to every other service |
| The program is a **host** that runs other code: `svchost`, `rundll32`, `dllhost`, `regsvr32`, `msiexec`, `wscript`, `cscript`, `mshta`, `powershell`, `pwsh`, `cmd`, `conhost`, `taskhostw`, `explorer` (by file name) | `ViaHostProgram $true`, and only the item itself is listed: every task that runs `rundll32` is not the same program. The arguments say what really runs; the card shows them |
| Item has no resolvable program file | only the item itself is listed |
| Item is itself a start entry | it is in its own list (the card shows the full set) |
| Item is a process | the lists are the entries that start that file; empty means "started by its parent or by hand" (the card shows the lineage) |
| WMI | `WmiChecked $false` always: not collected (Epic 01) |
| Task never run | `LastRunTime $null` (Windows reports a date in 1999, or none) |
| No next run (no time trigger, or disabled) | `NextRunTime $null` |
| Last result | the number, as hex (`0x00041303`), and a meaning for the common ones: success, ready, running, has not run yet, stopped by a user, already running. Others: `$null` meaning; the hex can be looked up |

## 4. Files
| File | Change |
|---|---|
| `src/BloatKiller/Private/Helpers/Get-BkProgramFile.ps1` + test | new |
| `src/BloatKiller/Private/Enrich/Get-BkStartMethod.ps1` + test | new |
| `src/BloatKiller/Private/Adapters/Get-BkScheduledTaskRunInfo.ps1` + test | new |
| `src/BloatKiller/Private/Helpers/Test-BkNotFoundError.ps1` + test | new; `Get-BkNetEndpoint` uses it |
| `CHANGELOG.md`, `BloatKiller.psd1` | 0.12.0 |

## 5. Out of scope
- **Matching by vendor** (same company, different files): Phase 3's "belt and braces" check, which has the vendor lists.
- **Matching host programs by their arguments** (`rundll32 x.dll,Entry`): arguments vary in quoting and order; a wrong match on the card would be worse than none. Noted on the card instead.
- **Run info in the scan:** one query per task would add seconds to a 33 s scan. The card asks for its tasks only.
- **WMI subscriptions:** deferred (Epic 01).

## 6. Tests
| Area | Checks |
|---|---|
| `Get-BkProgramFile` (`Resolve-BkExecutablePath` faked where a bare name is used) | each item kind; service DLL preferred; task with two actions and a COM handler; bare name resolved; unresolvable left out; duplicates once; `/` and `%VAR%` cleaned; unknown object throws |
| `Get-BkStartMethod` (made-up scan) | a process matched to its service, Run key and task; case-insensitive; shared svchost service matched by DLL only; host program → only the item; unresolvable → only the item; no match → empty lists; `WmiChecked $false` |
| `Get-BkScheduledTaskRunInfo` (`Get-ScheduledTaskInfo` faked; every test checks it ran) | asks for this task; fields; 1999 date and missing date → `$null`; hex and meaning; unknown code has no meaning; task gone → `$null`; other errors thrown |
| `Test-BkNotFoundError` | the cmdlet's not-found ID → true; a missing command, access denied, a plain exception → false |
| Mutation | DLL preference removed; host rule removed; case-sensitive compare; 1999 rule removed; not-found check inverted; meaning map off by one code |

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Scope challenge
- **Already exists:** every start entry is already in the scan with its program path (PRs 002–005, 008, 009). `Resolve-BkExecutablePath` and `ConvertTo-BkWindowsPath` (PRs 011, 012) clean up and find paths. The "not found" rule exists in `Get-BkNetEndpoint` (PR 014) and is now needed a second time, so it becomes a helper now (your proactive-helper rule).
- **Size:** 11 files, 4 new functions: past the 8-file line. Of the 11, 4 are tests and 3 are the usual changelog, manifest and doc. The earlier split already moved `Get-BloatInfo` out (epic outline). Splitting further (run info alone) would leave a 3-file PR whose adapter nothing calls until PR 016; not taken.
- **Distribution:** none. ScheduledTasks ships with Windows.

### 1. Architecture
**Two shapes:**

| | A (plan): match the item's program file against the scan's lists | B: query Windows for start entries of one file (services by path, Run keys, tasks) |
|---|---|---|
| Consistency | the card matches the scan the verdicts came from | can disagree with the scan |
| Speed | one pass over about 700 items | several system queries per card |
| Testing | made-up lists | fakes for every source |

**Pick: A.** The run info is the one live call, because the scan doesn't collect it (33 s already).

**Red flags:**
- *Two ways to do one task:* "what file does this item run" was answered separately inside collectors (each has `ExecutablePath`), but the service DLL and task actions rule is new. `Get-BkProgramFile` is the one place; Phase 3's "same binary in 3+ places" check will use it.
- *Hand-synced list:* the host program list lives only in `Get-BkStartMethod`.

**Security:** read-only. `Get-ScheduledTaskInfo` reads the task's status.

**Realistic failure:** a task deleted between the scan and the card. Handled: `$null`, the card says the task is gone.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| Medium | Matching by `svchost.exe` would tie every shared service together | DLL first, and svchost is a host program |
| Medium | `rundll32` and script hosts run anything | host rule (§2) |
| Low | Windows reports "never run" as a 1999 date | before 2000 → `$null` |
| Low | `LastTaskResult` is unsigned; codes such as `0x8004131F` overflow a signed int | kept as a 64-bit number, hex from it |

### 3. Tests
Every §6 row names a test. The adapter test checks the fake ran.

### 4. Performance
`Get-BkStartMethod` resolves the program file of each start entry in the scan once per call: about 700 entries, nearly all full paths (no file access). A bare name costs a few file checks. Well under a second per card. Run info: one query per matching task.
