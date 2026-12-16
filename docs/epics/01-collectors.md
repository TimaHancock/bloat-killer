# Epic 01: read-only collectors

**Status:** ✅ Tested and approved by you (2026-12-16); merged into `main`
**PRs:** [003 services](../pull-requests/003-service-collector.md), [004 startup items](../pull-requests/004-startup-collector.md), [005 scheduled tasks](../pull-requests/005-scheduled-task-collector.md), [006 `Invoke-BloatScan`](../pull-requests/006-invoke-bloatscan.md); after your first test: [007 registry helper and timings](../pull-requests/007-registry-helper-timings.md), [008 Store-app startup entries](../pull-requests/008-packaged-startup.md), [009 their names and programs](../pull-requests/009-packaged-startup-details.md)
**Module version:** 0.7.1

> **Read-only.** Nothing in this epic changes your computer. During development the tool was never run against your machine; every test used made-up data. Your run below is the first real one.
---

## 0. Re-test after your first test (about 10 minutes)

Your first test passed Steps 2, 4 and 5. Two things were open:
- **Step 1** took 47.9 s. PR 007 makes the scan report how long each category took, so we can see where the time goes.
- **Step 3** was missing startup apps that Task Manager shows. You confirmed they were all Store (packaged) apps. PR 008 now finds them, with their Enabled state, and PR 009 adds the name Task Manager shows and the program each one runs.

Same window as before: **64-bit, run as administrator**, either PowerShell version.

### Re-test Step 1: where the time goes
```powershell
cd c:\dev\bloat_killer
git checkout epic/01-collectors
git pull                                     # if you work from a clone
.\build\Invoke-Tests.ps1                     # all green
Import-Module .\src\BloatKiller\BloatKiller.psd1 -Force

$scan = Invoke-BloatScan -Verbose
```
Send me the four timing lines near the end, for example `VERBOSE: Service: 332 items in 3.1 s`. Those lines contain only counts and seconds. Leave out the rest of the verbose output unless you're happy to share it, because it can name things on your machine.

### Re-test Step 3: Store apps
```powershell
$items = $scan.StartupItems
$items | Group-Object Location | Select-Object Name, Count       # a new PackagedApp row
$items | Where-Object Location -eq 'PackagedApp' | Format-Table Name, IsEnabled, ExecutablePath -AutoSize
```
Compare with **Task Manager → Startup apps**:
1. **Every app** Task Manager lists now appears in `$items` (Run, StartupFolder or PackagedApp), and **Enabled/Disabled** matches `IsEnabled`.
2. **Names:** a Store app shows the same name as in Task Manager, not a technical name such as `Contoso.App`. If one still shows a technical name, re-run with `-Verbose` and look for its "Could not ..." line; the line says why.
3. **Programs:** a Store app's `ExecutablePath` is a real file under `C:\Program Files\WindowsApps\...`. You can check with `Test-Path`. This is the one part the tests could not check: it needs a real installed app. Blank is expected only for an app that runs from outside its package folder; `-Verbose` says "external location" for those.
4. **Leftovers:** no PackagedApp entry for an app you've uninstalled.

What to send: "OK", or for each difference the app name and what differed (missing, wrong state, technical name, no path, or a path that doesn't exist).

**A known gap to look for:** an app gets its On/Off record in the registry the first time Windows or you set it, so an app that has never been set might be missing. If any Store app in Task Manager is still missing, tell me its name and I'll add a manifest-based fallback.

### Your re-test results (2026-12-16)
- Timings: Process 372 items in 2.8 s, Service 332 in 6.2 s, Startup 39 in 8.4 s, **ScheduledTask 334 in 33.2 s**. Scheduled tasks take most of the time; taken up in Epic 02.
- Rule change below: **accepted**. Real-API adapter tests below: **kept**. Epic approved for `main`.

### One rule change for your approval
PLAN.md §3 used to say helpers never touch the system. PR 007's `Read-BkRegistryKey` helper reads the registry, though **only by calling an adapter** (still the one place system calls live, and still faked in tests). The rule now reads "they reach the system only through Adapters/". Approve, or say so and I'll move that helper into Adapters.

### Also for you to confirm
Two adapter tests (PR 009) call real Windows functions, but ask only about a **made-up** package name and a **made-up** resource string. Windows answers "not found", so nothing about your installed apps is looked up or revealed. Fine under your rule, or should those two tests be removed?
---

## 1. What this epic adds

One command, `Invoke-BloatScan`, that collects four kinds of things and returns them in a single result:

| Category | Collector | What each item tells you |
|---|---|---|
| Processes | [Get-BkProcess.ps1](../../src/BloatKiller/Private/Collectors/Get-BkProcess.ps1) (PR 002, already tested by you) | CPU, memory, path, command line |
| Services | [Get-BkService.ps1](../../src/BloatKiller/Private/Collectors/Get-BkService.ps1) | start type (incl. delayed and trigger start), account, path, ServiceDll, dependencies both ways, shared svchost group, per-user copies |
| Startup items | [Get-BkStartup.ps1](../../src/BloatKiller/Private/Collectors/Get-BkStartup.ps1) | Run/RunOnce/policy Run keys (64- and 32-bit), both Startup folders, Winlogon Shell/Userinit, IFEO debuggers, AppInit DLLs; enabled/disabled as Task Manager shows it |
| Scheduled tasks | [Get-BkScheduledTask.ps1](../../src/BloatKiller/Private/Collectors/Get-BkScheduledTask.ps1) | state, hidden, author, account, elevated, triggers, actions (program, arguments, COM handler DLL) |

The command itself is [Invoke-BloatScan.ps1](../../src/BloatKiller/Public/Invoke-BloatScan.ps1). It:
- refuses to run in 32-bit PowerShell on 64-bit Windows, where every path would be redirected and wrong;
- warns when not run as administrator and processes or tasks are scanned (those show less without admin rights);
- keeps going when one collector fails, and records the failure in `Errors`;
- shows a short summary (time, duration, counts, errors) instead of four long lists. The lists are on the result: `$scan.Services`, `$scan.StartupItems`, and so on.

Shared helpers: [Split-BkCommandLine.ps1](../../src/BloatKiller/Private/Helpers/Split-BkCommandLine.ps1) splits a command line into program and arguments; [ConvertTo-BkExpandedPath.ps1](../../src/BloatKiller/Private/Helpers/ConvertTo-BkExpandedPath.ps1) normalises a path (quotes, `%VAR%`, `\SystemRoot\`, `\??\`). Only files in [Private/Adapters](../../src/BloatKiller/Private/Adapters/) touch the system.

---

## 2. How to test it (about 20 minutes)

Use a **64-bit** PowerShell window **run as administrator**. Run each block in both **Windows PowerShell 5.1** and **PowerShell 7** if you can; one full pass in either is the minimum.

### Step 1: tests and the summary
```powershell
cd c:\dev\bloat_killer
git checkout epic/01-collectors
.\build\Invoke-Tests.ps1                     # all green
Import-Module .\src\BloatKiller\BloatKiller.psd1 -Force

$scan = Invoke-BloatScan
$scan                                        # summary: StartedAt, Duration, counts, Errors (should be empty)
```
Expect: no warnings, `IsElevated : True`, `Errors` empty, a duration of a few seconds. Tell me the duration; the plan could only guess it.

### Step 2: services (compare with `services.msc`)
```powershell
$svcs = $scan.Services
$svcs.Count                                  # compare: (Get-Service).Count, same number
$svcs | Group-Object StartType | Sort-Object Count -Descending | Select-Object Name, Count
$svcs | Where-Object StartType -eq 'AutomaticDelayed' | Select-Object -First 5 DisplayName
$svcs | Where-Object HasTriggers | Select-Object -First 5 DisplayName, StartType
$svcs | Where-Object IsSharedProcess | Group-Object SvchostGroup | Sort-Object Count -Descending | Select-Object -First 5 Name, Count
$svcs | Where-Object IsPerUserService | Select-Object -First 5 Name, DisplayName   # names end in _<hex>
```
Pick a few services in `services.msc` and compare:
- **Startup type**, incl. "(Delayed Start)" and "(Trigger Start)" → `StartType`, `HasTriggers`
- **Log On As** → `Account`
- **Dependencies tab** → `RequiredServices` / `DependentServices`
- **Path to executable** → `BinaryPath`

### Step 3: startup items (compare with Task Manager and Autoruns)
```powershell
$items = $scan.StartupItems
$items | Group-Object Location | Select-Object Name, Count
$items | Where-Object Location -in 'Run', 'StartupFolder' | Format-Table Name, Scope, IsEnabled, DisabledAt, ExecutablePath
$items | Where-Object Location -in 'Winlogon', 'IFEO', 'AppInit' | Format-List *
```
- **Task Manager → Startup apps:** same names, and Enabled/Disabled matches `IsEnabled`. This is the main check of the undocumented `StartupApproved` format.
- **Autoruns** (Sysinternals; leave the VirusTotal options off), Logon tab: every Run, RunOnce and Startup-folder row appears in `$items`.
- **Winlogon:** normally just `explorer.exe` and `userinit.exe`. Anything else deserves a closer look.

### Step 4: scheduled tasks (compare with `taskschd.msc`)
```powershell
$tasks = $scan.ScheduledTasks
$tasks.Count                                 # compare: (Get-ScheduledTask).Count, same number
$tasks | Group-Object State | Select-Object Name, Count
$tasks | Where-Object { $_.Path -notlike '\Microsoft\*' } | Format-Table FullName, State, RunAs, RunsElevated
$tasks | Where-Object { $_.Triggers.Type -contains 'AtLogon' } | Select-Object FullName, @{ n = 'Runs'; e = { $_.Actions.ExecutablePath } }
```
Compare a few in Task Scheduler: Triggers tab, "Run with highest privileges", the account on the General tab, and the Actions tab. For a COM handler task the Actions tab shows only "Custom Handler"; `ExecutablePath` should show the DLL.

### Step 5: the command's edges
```powershell
Invoke-BloatScan -Category Startup, ScheduledTask        # only those two counts are non-zero
Invoke-BloatScan -Category ScheduledTask -Verbose         # any skipped or damaged entries are named
Invoke-BloatScan                                          # press Ctrl+C during the scan: no progress bar should be left behind
```
Then:
- **Not elevated:** in a normal (not admin) 64-bit window, `Invoke-BloatScan` shows one warning about administrator rights; `Invoke-BloatScan -Category Service, Startup` shows none.
- **32-bit:** in "Windows PowerShell (x86)", `Invoke-BloatScan` refuses with a message telling you to open the 64-bit version.

### What to send me
For each step: OK, or what differed (the item's name and the two values is enough). For anything you'd rather not share, just say "step N differs" and I'll suggest what to check.

---

## 3. Questions from your first test (answered)

| # | Question | Your answer | Done |
|---|---|---|---|
| 1 | Keep **WMI event subscriptions** deferred? | Defer | Noted in PLAN.md §4.3 |
| 2 | Leave out **kernel drivers** permanently? | Leave them out | Ground rule in PLAN.md §0 |
| 3 | Merge the repeated "read a registry key, log on failure" code into one helper? | Yes, and be more proactive about helpers | PR 007 (`Read-BkRegistryKey`); PR 008 and 009 extracted their repeats in the same PR |

---

## 4. Decisions made for you (reversible)

| PR | Decision | Reason |
|---|---|---|
| 003 | A shared `Private/Helpers/` folder | Command-line splitting is needed by three collectors |
| 003 | Per-user services: list the template **and** each copy, the copy flagged | The template's start type controls whether new copies are made |
| 004 | Include policy Run keys and per-user Winlogon Shell | Classic malware spots that Task Manager doesn't show |
| 004 | Startup folders from `%APPDATA%` / `%ProgramData%` | Covers redirected AppData; only a separately redirected Startup folder would be missed |
| 005 | Last/next run time and last result deferred to Phase 2 | One extra call per task; nothing in this epic needs them |
| 005 | One object per task, triggers and actions nested | A task is what Phase 4 disables and what Task Scheduler shows |
| 005 | COM handler DLLs resolved now (HKLM only) | Otherwise COM tasks have no file for Phase 2 to check |
| 006 | One result object, not a stream of items | Phase 3 cross-references categories; the report needs all four together |
| 006 | Refuse 32-bit PowerShell rather than warn | A warning would still produce a scan full of wrong paths |
| 006 | A format file for the summary view | Without it, `$scan` prints four long lists |

---

## 5. Reviews, in short

Every PR went through a plan self-review, then the built-in code review, a standards review and a spec review by two fresh sub-agents, then mutation checks (break the code on purpose; a test must fail). Reviewers only read code and ran the mocked tests. Full detail is in each PR's §11 and §12.

| PR | Review fixes (highlights) | Mutation checks |
|---|---|---|
| [003](../pull-requests/003-service-collector.md#12-pr-review-self-review-per-docsworkflowmd) | 10: e.g. `DependOnGroup` dependencies were missing; per-user detection by name matched ordinary services, now uses the Windows flag; `ServiceDll` gets its own path normaliser | 8 caught; 1 survivor accepted (two equivalent ways to handle a ServiceDll path) |
| [004](../pull-requests/004-startup-collector.md#12-pr-review-self-review-per-docsworkflowmd) | 10: e.g. Winlogon `Shell` was not split on commas (hid a second program); unreadable enabled/disabled data now shows "unknown", not "enabled"; non-text registry values no longer make fake entries | 11 caught |
| [005](../pull-requests/005-scheduled-task-collector.md#12-pr-review-self-review-per-docsworkflowmd) | 9: e.g. another user's `%LOCALAPPDATA%` no longer expands into your profile; one damaged task no longer stops the scan; out-of-process COM handlers are found | 17 caught |
| [006](../pull-requests/006-invoke-bloatscan.md#12-pr-review-self-review-per-docsworkflowmd) | 6: admin warning scoped to process/task scans; duration in UTC; simpler empty lists; a real test for the 32-bit check | 8 caught; 1 survivor accepted (UTC duration: testing it depends on the machine's time zone) |
| [007](../pull-requests/007-registry-helper-timings.md) | A fall-through that could report the wrong program for a scheduled task was reverted; the per-category timing moved so a slow summary can't be blamed on a collector | 7 caught |
| [008](../pull-requests/008-packaged-startup.md) | A huge or text `State` value no longer crashes or counts as enabled (shows "unknown"); Store entries no longer show an empty command | 9 caught |
| [009](../pull-requests/009-packaged-startup-details.md#12-pr-review-self-review-per-docsworkflowmd) | Sparse packages get no path rather than a wrong one; app-tile name used when the task has none; a blocked `Add-Type` tried once; choice of package moved into a tested helper | 19 caught |

All tests pass on Windows PowerShell 5.1 and PowerShell 7.7.1 (Pester 5.7.1); lint is clean.

---

## 6. Known limitations

- **Not verified on a real machine** until your test, including the undocumented `StartupApproved` format (Step 3) and whether real task triggers carry the class name the code reads first (a fallback covers it). Store-app paths (PR 009) are checked only by your re-test.
- **Store apps never switched on or off** may have no registry record yet and so be missed (§0, the known gap).
- **Store-app enabled state** comes from an undocumented registry location (`SystemAppData`); your Step 3 comparison is what confirms it.
- **Bare program names** (`powershell.exe`, `rundll32`) stay bare in `ExecutablePath`. One shared resolver comes in Phase 2.
- **Group dependencies over-warn:** every member of a required service group is listed, though Windows needs only one. Safe side for a tool that will disable things.
- **AppInit DLLs** show as enabled even when Secure Boot blocks them. Phase 3 can weigh that.
- **Scan errors:** `Errors` records a collector that stops with an error. Smaller problems inside a collector (a locked key, one damaged task) appear only with `-Verbose`.
- **`ComputerName`** is the short Windows name (15 characters, upper case).
- Not collected yet, by plan: WMI subscriptions (deferred), drivers (left out for good), task last-run data (Phase 2), signatures and publishers (Phase 2), verdicts (Phase 3), disabling (Phase 4).

---

## 7. After your test

- **Approve:** I merge `epic/01-collectors` into `main` and start planning Epic 02 (enrichment and the context card).
- **Findings:** each becomes a fix PR on this epic, and you re-test only what changed.
