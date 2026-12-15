# PR 002 — Process collector + .gitattributes

**Status:** 🔵 Plan approved; implemented on branch `pr/002-process-collector`; awaiting code review
**Branch:** `pr/002-process-collector`
**Phase:** 1 (skeleton + collectors)
**Goal:** A read-only function that takes a snapshot of every running process, with the facts later phases need: identity, parent, resource use, and current and average CPU. Plus line-ending housekeeping.

> **Read-only.** This PR only *reads* process information. Nothing is stopped or changed. The AI runs only the mocked tests; you do the first real run (§7).

---

## 1. Part A — `.gitattributes`

```gitattributes
# Store and check out every text file with Windows (CRLF) line endings.
# Windows-only project; also keeps PowerShell 5.1 and editors consistent.
* text=auto eol=crlf

# Never touch binary files.
*.png  binary
*.ico  binary
*.zip  binary
```
- `text=auto` lets Git detect text files, and `eol=crlf` fixes their line endings. This stops the "LF will be replaced by CRLF" warnings.
- In the same commit I run `git add --renormalize .` so the files already in the repo match the new rule. The diff for that is line endings only.

---

## 2. Part B — Process collector: design

### 2.1 One data source: CIM `Win32_Process`
A single query to `Win32_Process` returns everything except current CPU %. That includes the **parent PID** and **command line**, which `Get-Process` can't give in 5.1.

| Win32_Process property | Used for |
|---|---|
| `ProcessId`, `ParentProcessId`, `Name` | identity, lineage |
| `ExecutablePath`, `CommandLine` | where it lives, how it was launched |
| `CreationDate` | start time, uptime, **PID-reuse detection** (§2.4) |
| `SessionId` | 0 = services/system, 1+ = a signed-in user's desktop |
| `KernelModeTime`, `UserModeTime` | total CPU time (in 100-nanosecond units) |
| `WorkingSetSize`, `PrivatePageCount` | memory (bytes) |
| `HandleCount`, `ThreadCount` | resource use (a handle leak shows up here) |

Only these properties are requested (`-Property`), which keeps the query fast.

### 2.2 Current CPU % needs two snapshots
CPU time only ever goes up, so "current CPU %" means *how much it went up during a short interval*:

```
CpuPercent = (CpuSeconds_now - CpuSeconds_before) / (IntervalSeconds * LogicalProcessors) * 100
```
- Default interval: **1 second** (`-SampleSeconds`; `0` skips sampling for a quick run, and `CpuPercent` is then `$null`).
- The division by logical processors makes 100% mean "the whole machine". That's the same scale Task Manager uses.
- **Average CPU since start:** `CpuSeconds / UptimeSeconds / LogicalProcessors * 100`. Later, the "runs at logon but does nothing" heuristic will use this.

### 2.3 Adapters (the only code that touches the system)
| Adapter | Wraps | Why an adapter |
|---|---|---|
| `Get-BkCimInstance -ClassName -Property [-Filter]` | `Get-CimInstance -ErrorAction Stop` | Reused by the service and startup collectors (PR 003/004); one place to audit every CIM query |
| `Get-BkProcessorCount` | `[Environment]::ProcessorCount` | A .NET call, so it can't be mocked directly |

**Rule clarified for all PRs:** adapters wrap anything that **reads or changes system state**. Plain utilities (`Get-Date`, `Start-Sleep`) are cmdlets that Pester can mock directly, so they don't get adapters. As a result, searching `Private/Adapters/` lists *everything* the tool can touch.

### 2.4 Edge cases handled
| Case | Handling |
|---|---|
| **PID 0, "System Idle Process"** | Excluded. It's idle time, not a process, and would always top the CPU list |
| **Process exits between the two snapshots** | Dropped (it's gone) |
| **Process starts between the two snapshots** | Included, with `CpuPercent = $null` (no "before" to compare against) |
| **PID reuse** (a process exits and Windows gives its PID to a new one during the interval) | Snapshots are matched on **PID + CreationDate**, not PID alone. A reused PID gets `$null`, not a bogus number |
| **Child count and PID reuse** | A process only counts as a child if it started **after** its parent. Otherwise an old "orphan" whose parent PID was reused would be miscounted |
| **Access denied** (protected/system processes, or a non-elevated session) | `Path`/`CommandLine` come back `$null`. The process is still listed, with no error |
| **CIM query fails** | Error is raised with a clear message (`Could not query Win32_Process: ...`); nothing is half-returned |

### 2.5 Output: one `BloatKiller.Process` object per process

| Property | Type | Example | Notes |
|---|---|---|---|
| `ProcessId` | int | `4812` | |
| `ParentProcessId` | int | `1220` | |
| `Name` | string | `FakeVendorUpdater.exe` | |
| `Path` | string | `C:\Program Files\...` | `$null` if access is denied |
| `CommandLine` | string | `"...exe" /silent` | `$null` if access is denied |
| `SessionId` | int | `1` | |
| `StartTime` | datetime | | |
| `Uptime` | timespan | `02:14:09` | |
| `CpuSeconds` | double | `12.4` | total CPU time used, 1 dp |
| `CpuPercent` | double | `3.1` | current, over the sample interval, 1 dp; `$null` if not sampled |
| `CpuAveragePercent` | double | `0.2` | since start, 1 dp |
| `WorkingSetMB` | double | `85.3` | RAM currently in use, 1 dp |
| `PrivateMB` | double | `60.1` | memory used by this process alone (not shared), 1 dp |
| `HandleCount` | int | `412` | |
| `ThreadCount` | int | `18` | |
| `ChildCount` | int | `2` | live children in this snapshot |

**Deferred to Phase 2 (enrichment):** the process **owner** (user account). It needs one extra CIM call per process, which is too slow for a full scan, but fine for `Get-BloatInfo` on a single item.

---

## 3. Files

| File | Purpose |
|---|---|
| `.gitattributes` | Part A |
| `src/BloatKiller/Private/Adapters/Get-BkCimInstance.ps1` | CIM query adapter |
| `src/BloatKiller/Private/Adapters/Get-BkProcessorCount.ps1` | Logical processor count adapter |
| `src/BloatKiller/Private/Collectors/Get-BkProcess.ps1` | The collector |
| `tests/Fixtures/Win32_Process.before.json` | **Made-up** first snapshot |
| `tests/Fixtures/Win32_Process.after.json` | **Made-up** second snapshot, 1 s later |
| `tests/Unit/Private/Adapters/Get-BkCimInstance.Tests.ps1` | Adapter tests |
| `tests/Unit/Private/Collectors/Get-BkProcess.Tests.ps1` | Collector tests |
| `CHANGELOG.md`, `PLAN.md` | Changelog entry; adapter rule noted in §8 of the plan |

No public commands are added. `Get-BkProcess` stays private until `Invoke-BloatScan` (PR 006). §7 shows how you call a private function for testing.

### Fixture contents (all invented)
`System` (PID 4), `services.exe`, two `svchost.exe`, `FakeVendorUpdater.exe` with two `FakeVendorHelper.exe` children, an access-denied process (null path), one that **exits** between snapshots, one that **starts** between them, a **PID-reuse** case, and an **orphan** whose parent PID belongs to a newer process. CPU times are chosen so the expected percentages are round numbers (e.g. 0.5 s over 1 s on 2 cores = **25%**). That makes each test's arithmetic easy to check.

---

## 4. Tests (all mocked)

| Test | Checks |
|---|---|
| Adapter passes arguments | `Get-CimInstance` receives the same `ClassName`/`Property`/`Filter`, with `-ErrorAction Stop` |
| Field mapping | Bytes → MB (1 dp), 100-ns units → seconds, `CreationDate` → `StartTime`/`Uptime` (`Get-Date` mocked to a fixed time) |
| PID 0 excluded | The Idle process isn't in the output |
| CPU % maths | Fixture deltas produce the exact expected percentages |
| Average CPU maths | Matches the expected value for a fixed `Get-Date` |
| Exited process | Not in the output |
| New process | Present, `CpuPercent` is `$null` |
| PID reuse | `CpuPercent` is `$null`, not a large or negative number |
| Child count | Updater has 2 children; the orphan doesn't count toward the newer process that reused its parent's PID |
| Access denied | Null `Path`/`CommandLine` pass through without error |
| `-SampleSeconds 0` | One CIM query, `Start-Sleep` never called, `CpuPercent` is `$null` |
| Default sampling | Two CIM queries, `Start-Sleep` called once with 1 s |
| Minimal query | Only the properties from §2.1 are requested |
| CIM failure | Throws `Could not query Win32_Process: ...` |
| Output shape | Type name `BloatKiller.Process`, properties in the documented order |
| Conventions / ASCII | Covered automatically by the PR 001 module tests |

---

## 5. Code walkthrough you'll get
After implementation I'll link: the CIM adapter, the snapshot-matching key (PID + CreationDate), the CPU % formula, the child-count rule, and the matching tests.

## 6. Out of scope
- Owner, signature, file version and origin go to Phase 2 enrichment.
- Any classification or verdicts belong to Phase 3.
- Services, startup items and tasks are PRs 003–005.

## 7. How you'll test it yourself (after implementation)
```powershell
# fresh window, from c:\dev\bloat_killer
.\build\Invoke-Tests.ps1
.\build\Invoke-Lint.ps1

Import-Module .\src\BloatKiller\BloatKiller.psd1 -Force

# Get-BkProcess is private. "& (Get-Module BloatKiller) { ... }" runs the
# script block *inside* the module, where private functions are visible.
$procs = & (Get-Module BloatKiller) { Get-BkProcess }

$procs | Sort-Object CpuPercent -Descending | Select-Object -First 10 Name, ProcessId, CpuPercent, WorkingSetMB
$procs | Sort-Object WorkingSetMB -Descending | Select-Object -First 10 Name, WorkingSetMB, PrivateMB, ChildCount
($procs | Where-Object { -not $_.Path }).Count             # processes whose path Windows hides: fewer when elevated, never zero
$procs | Measure-Object -Property WorkingSetMB -Sum -Average -Maximum   # memory totals in MB
```
**Compare against Task Manager → Details tab.** Right-click a column header → *Select columns* → add **PID**, **Command line**, **Working set (memory)** and **CPU time**. `WorkingSetMB` ≈ the *Working set* column ÷ 1024. `CpuPercent` should roughly match the *CPU* column for busy processes. It won't match exactly, because the two are sampled at different moments.

---

## 8. Questions for the reviewer
1. Is **1 second** the right default sample interval? (Longer is smoother but slower. Task Manager uses about 1 s.)
2. Is it OK to defer the **owner** column to Phase 2 for speed?
3. Is it OK to **drop** processes that exit during sampling (rather than list them with partial data)?

## 9. Review checklist
- [x] `.gitattributes` approach OK (CRLF everywhere, renormalize commit)
- [x] Output properties in §2.5 are the right set
- [x] Edge cases in §2.4 are complete
- [x] Test list in §4 is enough
- [x] Questions in §8 answered (1 s default; owner deferred; exited processes dropped)

---

## 10. Implementation notes (deviations from the plan)

| # | Change | Why |
|---|---|---|
| 1 | Renormalize changed **no** files in the repo. Instead, the working tree was checked out again so files on disk are CRLF | Your global `core.autocrlf` already stored files with LF inside Git; only the copies on disk were LF. Git may still print the warning once for files I create (my editor writes LF), and they become CRLF on the next checkout |
| 2 | CPU % divides by the **measured** time between snapshots, falling back to `-SampleSeconds` if the clock didn't move forward | The queries themselves take time (around 100–300 ms), so assuming exactly 1 s would overstate CPU %. The fallback avoids dividing by zero after a clock adjustment |
| 3 | CPU % is `$null` if CPU time went *down* between snapshots | Shouldn't happen for the same process; a defensive check so it never reports negative CPU |
| 4 | An extra small test file for `Get-BkProcessorCount` | Every adapter gets a test |
| 5 | Adapter test uses `$PesterBoundParameters` instead of `$PSBoundParameters` | Inside a Pester parameter filter, `$PSBoundParameters` doesn't include common parameters like `-ErrorAction` |
| 6 | **Fixture fix found by mutation testing.** The old PID-5500 process now has *less* CPU than the new one | First version: deliberately breaking the PID+CreationDate match didn't fail any test, because the bogus difference was negative and the check in #3 hid it. Now a PID-only match would give a believable but wrong 10%, and the test catches it |
| 7 | Module version **0.1.0 → 0.2.0** | New behaviour (collector) |

### Mutation check
I broke the code on purpose, three times, to prove the tests catch each edge case. Each break was reverted afterwards:

| Deliberate bug | Test that failed |
|---|---|
| Match snapshots on PID only | `does not compare a reused PID with the old process` |
| Count all children regardless of start time | `does not count an older orphan as a child of the process that reused its parent PID` |
| Remove the negative-CPU check | `leaves CpuPercent empty instead of reporting a negative value` |

### Results
| Check | PowerShell 7.7.1 | Windows PowerShell 5.1 |
|---|---|---|
| `build\Invoke-Tests.ps1` | ✅ 75 / 75 | ✅ 75 / 75 |
| `build\Invoke-Lint.ps1` (`src`, `build`, `tests`) | ✅ no findings | n/a |

`Get-BkProcess` was **not** run against real processes by the AI. That's your step in §7.
