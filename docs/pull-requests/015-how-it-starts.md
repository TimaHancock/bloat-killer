# PR 015: every way a program starts, and when its tasks last ran

**Status:** ✅ Implemented and self-reviewed (§11 plan, §12 PR); merged into `epic/02-enrichment`. You test it with Epic 02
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
| `Get-BkProgramFile -Item` | Helper, new | The full paths of the file(s) an item runs, cleaned up (`ConvertTo-BkWindowsPath`) and found (`Resolve-BkExecutablePath`, for bare names): process → `Path`; service → `ServiceDll` if it has one, else `ExecutablePath`; startup entry → `ExecutablePath`; scheduled task → every action's `ExecutablePath` (programs, and the DLL behind a COM-handler action). Unresolvable ones are left out, and so are paths still holding a `%VARIABLE%` (per-user ones the task collector keeps for another user's task, §12); duplicates once. Any other object → thrown |
| `Get-BkStartMethod -Item -Scan` | Enrich, new; reads nothing itself (`Get-BkProgramFile` searches disk for bare names) | `BloatKiller.StartMethods { ProgramFiles; ViaHostProgram; Services; StartupItems; ScheduledTasks; WmiChecked }`: the scan's services, startup entries and tasks whose program file is one of this item's |
| `Get-BkScheduledTaskRunInfo -TaskPath -TaskName` | Adapter, new | [`Get-ScheduledTaskInfo`](https://learn.microsoft.com/powershell/module/scheduledtasks/get-scheduledtaskinfo) for one task, as `BloatKiller.TaskRunInfo { LastRunTime; LastResult; LastResultHex; LastResultMeaning; NextRunTime; MissedRuns }`. Task or folder gone (Windows' "file/path not found", `HRESULT 0x80070002`/`0x80070003`) → `$null`; other errors thrown |

## 2. Rules

| Situation | Handling |
|---|---|
| Paths compared | after clean-up and resolving, ignoring case |
| A shared svchost service | matched by its DLL, so `svchost.exe` doesn't tie it to every other service |
| A program file is a **host** that runs other code: `svchost`, `rundll32`, `dllhost`, `regsvr32`, `msiexec`, `conhost`, `taskhostw`, `explorer`, `cmd`, `wmic`, `schtasks`, `forfiles`, `wscript`, `cscript`, `mshta`, `powershell`, `pwsh`, `java(w)`, `python(w)`, `py(w)`, `node` (by file name) | `ViaHostProgram $true` and that file is not matched: every task that runs `rundll32` is not the same program. The item's other files still are (§12); with none left, only the item itself is listed. The arguments say what really runs; the card shows them |
| Item has no resolvable program file | only the item itself is listed |
| Item is itself a start entry | it is in its own list (the card shows the full set) |
| Item is a process | the lists are the entries that start that file; empty means "started by its parent or by hand" (the card shows the lineage) |
| WMI | `WmiChecked $false` always: not collected (Epic 01) |
| Task never run, or no next run (no time trigger, or disabled) | `LastRunTime` / `NextRunTime $null` (Windows reports none, or an old date: 1999 or earlier) |
| Last result | the number, as hex (`0x00041303`), and a meaning for the common ones: success, ready, running, has not run yet, stopped by a user, already running. Others: `$null` meaning; the hex can be looked up |

## 4. Files
| File | Change |
|---|---|
| `src/BloatKiller/Private/Helpers/Get-BkProgramFile.ps1` + test | new |
| `src/BloatKiller/Private/Enrich/Get-BkStartMethod.ps1` + test | new |
| `src/BloatKiller/Private/Adapters/Get-BkScheduledTaskRunInfo.ps1` + test | new |
| `tests/Shared/New-BkFakeErrorRecord.ps1`, `tests/Shared/New-BkFakeScanItem.ps1` | new shared test builders (§12); `Get-BkNetEndpoint.Tests.ps1` uses the first |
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
| `Get-BkScheduledTaskRunInfo` (`Get-ScheduledTaskInfo` faked; every test checks it ran) | asks for this task; fields; 1999 date and missing date → `$null`; hex and meaning; unknown code has no meaning; task or folder gone (`HRESULT 0x80070002`/`0x80070003`) → `$null`; access denied and a missing command thrown |
| Mutation | DLL preference removed; host rule removed; case-sensitive compare; 1999 rule removed; "gone" codes rethrown; meaning map off by one code |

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

---

## 12. PR review (self-review, per docs/WORKFLOW.md)

Reviews run: built-in code review (high), then standards and spec review by two read-only sub-agents. Nothing was run against your machine. One fact was checked by reading the ScheduledTasks module's own definition file (`PS_ScheduledTask_v1.0.cdxml`), not by asking Windows about any task.

| Finding (review) | Fix |
|---|---|
| A task deleted since the scan would make the card fail: `Get-ScheduledTaskInfo` calls a method (`GetInfoByName`, confirmed in the module's definition), not a query, so a missing task is Windows' "file not found" (`HRESULT 0x80070002`), never the `CmdletizationQuery_NotFound` error the plan assumed (code, spec; **important**) | `0x80070002` and `0x80070003` (missing folder) mean gone; tests use those IDs. The shared `Test-BkNotFoundError` was left with one caller, so it was folded back into `Get-BkNetEndpoint` |
| Another user's task with a `%LOCALAPPDATA%` path, kept unexpanded by the collector on purpose, was expanded here into *your* profile and matched to your program (code, spec; **important**) | Paths still holding a `%VARIABLE%` are left out |
| One host action (`cmd.exe`) hid a task's real program, so its service and Run key were not found (code, spec; **important**) | Host files are dropped from the match; the rest still match |
| Java, Python, Node and other runtimes or launchers missing from the host list: two vendors' `javaw.exe` apps would be "the same program" (code; **important**) | Added `java(w)`, `python(w)`, `py(w)`, `node`, `wmic`, `schtasks`, `forfiles` |
| Windows might report "no next run" as an empty (1899) date (spec) | The "before 2000 means none" rule covers both dates; tested with 1899 |
| Test builders copied between files (`New-ErrorRecord` three times, scan-item builder twice; your helper rule) (standards) | `tests/Shared/New-BkFakeErrorRecord.ps1`, `tests/Shared/New-BkFakeScanItem.ps1` |
| The start-method tests relied on full paths to never touch disk (standards) | Disk and registry adapters faked to throw in those tests |
| The help said "no system access" though bare names are searched on disk (spec) | Reworded |
| The same filter written three times (standards) | One local `$pick` |
| `Get-BloatInfo` still promised "in PR 015" in the changelog and PR 011–013 docs (standards) | Now PR 016 |

**Not taken:**
- *Adapter holds the result meanings and the 1999 rule* (standards): these describe what Windows' own values mean, like the network adapter turning the state into text. They stay with the call they describe, and the tests check them there.
- *Short (8.3) paths and `..` don't match the long path* (code, spec): a limit. Windows stores both forms rarely in start entries; resolving short names needs a disk lookup per entry. Noted for Phase 3.
- *Each card works out every entry's program file again; many cards would be slow* (code): about 700 entries, nearly all full paths, so well under a second per card. If `Get-BloatInfo` (PR 016) builds many cards in one call, it builds one index first.
- *The host list will overlap `Data/lolbins.json` in Phase 3; Phase 3's "same binary in 3+ places" must skip hosts too* (standards, spec): one list today. Phase 3 moves it to the data file when a second user appears (your helper rule).

### Mutation testing (each broke at least one test)
service DLL preference removed; duplicates kept; host rule removed; host files matched anyway (needed a second `cmd.exe` entry in the fake scan); one host disqualifies the item (the original code); `javaw.exe` dropped from the list; unplaceable item not listed; case-sensitive comparison (two places); WMI flag flipped; 1999 rule removed (both dates); result code read as a negative number (found while writing: `0x8004131F` without `L` is a negative int in PowerShell); a meaning moved to the wrong code; "gone" codes rethrown; folder code dropped; error ID match not anchored; per-user variable rule removed.

### Not testable here (your Epic 02 test checks it)
- Real matches between your processes, services, startup entries and tasks.
- Real run info for a task.
- The "task gone" error ID: run the card's adapter on a made-up task name (step in the epic handoff). If the ID differs, you'll see an error instead of "gone", so nothing is hidden.