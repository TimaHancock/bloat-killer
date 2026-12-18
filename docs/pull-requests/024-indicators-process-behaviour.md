# PR 024: indicators, process behaviour

**Status:** 📝 Planned and self-reviewed (§11); not implemented yet
**Branch:** `pr/024-indicators-process-behaviour`, merging into `epic/03-indicators-verdicts`
**Phase:** 3 (Epic 03), wave 2 with PRs 022, 023, 025, 026
**Depends on:**
- PR 021 (planned against branch `pr/021-rule-files-loader`, not merged when this was written): `ConvertTo-BkIndicator -Id -Category -Severity -Reason [-Detail]`; `RuleSet.HelperNamePatterns` (`string[]`, wildcards such as `*updater*.exe`); `New-BkFakeRuleSet -HelperNamePatterns`; `New-BkFakeContext -Rules -InstalledPrograms` (context properties read: `Rules.HelperNamePatterns`, `InstalledPrograms`).
- Merged: the card (PR 016): `File` (`SignatureStatus`, `IsOSBinary`, `Exists`), `Origin`, `StartMethods` (`StartupItems[]` `Location`, `IsEnabled`; `ScheduledTasks[]` `IsEnabled`, `Triggers[]` `Type`, `Enabled`), `Processes[]` (`BloatKiller.RunningProcess`: `Process`, `Lineage { Ancestors[] (Name, CommandLine); ParentMissing }`, `Network { Listening[] (Protocol, Port, NetworkReachable); Connections[] (RemoteAddress, RemotePort, IsLoopback) }` or `$null`); the process row (PR 002: `ProcessId`, `Name`, `Path`, `CommandLine`, `Uptime`, `CpuAveragePercent`, `PrivateMB`).
**Parallel wave:** implemented in its own worktree at the same time as 022, 023, 025, 026. **No code or test file is shared with any other wave PR.** The tests/Shared builders are only read. Only the release chores overlap.
**Goal:** odd parents (the "spawner" case), network signs, and PLAN's two "runs all the time" bloat signs.

> **Read-only.** Nothing here reads your computer: each family looks at the running copies the card already lists. The AI runs only mocked tests on made-up cards.

---

## 1. Pieces

| Function | Reads | Returns (Ids) |
|---|---|---|
| `Get-BkParentIndicator` | `Card.Processes[]` (`Process`, `Lineage`) | `Parent.OfficeShell`, `Parent.BrowserShell`, `Parent.ServiceOutsideKnownFolders` |
| `Get-BkNetworkIndicator` | `Card.Processes[]` (`Process.ProcessId`, `Network`), `Card.File`, `Card.Origin`, `Context.InstalledPrograms` | `Network.UnsignedListener`, `Network.UnownedOutbound` |
| `Get-BkIdleIndicator` | `Card.StartMethods`, `Card.Processes[].Process`, `Card.File.IsOSBinary`, `Context.Rules.HelperNamePatterns` | `Idle.LogonIdle`, `Idle.HelperAlwaysRunning` |

**Family contract (identical in PRs 022-026; PR 027 calls every family the same way):**
- `Get-Bk<Family>Indicator -Card <BloatKiller.InfoCard> -Context <BloatKiller.IndicatorContext>`; both mandatory `[psobject]`; `[CmdletBinding()]`, `[OutputType('BloatKiller.Indicator')]`, in `Private/Enrich/Indicators/`. A family that doesn't read `-Context` suppresses `PSReviewUnusedParameter` for it, justification "Every indicator family takes -Card and -Context, so Get-BkIndicators (PR 027) calls them alike" (precedent: `Invoke-BloatScan`).
- Returns zero or more `BloatKiller.Indicator`, built only with `ConvertTo-BkIndicator`, `Id` prefixed with the family name, in the order of the table above. **At most one indicator per `Id` per card** (20 copies of one program give one indicator, the evidence in `Detail`), so PR 027's score can't grow with the copy count.
- A part that is missing (`$null`, not read) gives nothing for the checks that need it ("not checked" is derived by PR 027, PR 021 §2.5). An **empty `Context.InstalledPrograms` means the owner list wasn't read**: checks that need "no installed owner" give nothing.
- Reads only the card and the context: no adapter, no disk or registry, no `Get-Date` (`Context.Now` instead). Environment variables may be read, as `Get-BkOrigin` does.
- Trusts the card's real shape (PR 016); `Card.Kind` is `Process`, `Service`, `StartupItem` or `ScheduledTask`.
- Tests in `tests/Unit/Private/Enrich/Indicators/`; they dot-source `New-BkFakeScanItem.ps1`, `New-BkFakeCard.ps1`, `New-BkFakeRuleSet.ps1`, `New-BkFakeContext.ps1` and **never edit them**. `New-BkFakeCard`'s parts lack some real fields (`File.IsOSBinary`, `File.SignerSubject`, the process's `Path`, `StartTime`, `ParentProcessId`): a test adds what its family reads with `Add-Member -Force` in a small builder inside its own test file.

`Get-BkParentIndicator` doesn't read `-Context` (suppression as above).

## 2. Rules

Lines marked **(anchor)** are written verbatim: they are the gate-runner's mutation targets (§5). Names are compared ignoring case.

### 2.1 `Get-BkParentIndicator`
For each running copy: its **parent** is the last of `Lineage.Ancestors` (they run oldest first). A copy with no `Lineage` or no ancestors (parent exited: `ParentMissing`) is skipped: not a hit.
```powershell
$officeApps = @('winword.exe', 'excel.exe', 'powerpnt.exe', 'outlook.exe', 'msaccess.exe', 'mspub.exe', 'onenote.exe', 'visio.exe')
$browsers = @('chrome.exe', 'msedge.exe', 'firefox.exe', 'iexplore.exe', 'brave.exe', 'opera.exe')
$shells = @('cmd.exe', 'powershell.exe', 'pwsh.exe', 'wscript.exe', 'cscript.exe', 'mshta.exe')        # (anchor E1)
$parent = @($copy.Lineage.Ancestors)[-1]                                # (anchor E2)
```

| Id | When | Category, Severity | Reason |
|---|---|---|---|
| `Parent.OfficeShell` | parent in `$officeApps`, copy's `Process.Name` in `$shells` | Malicious, **High** | "An Office program started a command shell or script host, a common way documents run malicious code." |
| `Parent.BrowserShell` | parent in `$browsers`, copy in `$shells`, **except** `cmd.exe` whose command line holds `chrome-extension://` (Chrome and Edge start browser-extension helpers that way) | Malicious, Medium | "A web browser started a command shell or script host." |
| `Parent.ServiceOutsideKnownFolders` | parent is `services.exe` and the copy's `Process.Path` is set and not inside the Windows folder, Program Files (both) or `ProgramData\Microsoft\Windows Defender` | Malicious, Medium | "Started by Windows' service manager from a folder where services are not normally installed." |

```powershell
$nativeHost = $copy.Process.Name -eq 'cmd.exe' -and [string]$copy.Process.CommandLine -match 'chrome-extension://'    # (anchor E3)
$knownFolders = @($env:SystemRoot, $env:ProgramFiles, ${env:ProgramFiles(x86)}, (Join-Path -Path $env:ProgramData -ChildPath 'Microsoft\Windows Defender')) | Where-Object { $_ }
$inKnown = @($knownFolders | Where-Object { $path.StartsWith($_.TrimEnd('\') + '\', [System.StringComparison]::OrdinalIgnoreCase) }).Count -gt 0    # (anchor E4)
```
Detail of each: the copies (`<name> (PID n), started by <parent>`), joined by `; `.

### 2.2 `Get-BkNetworkIndicator`
Copies with `Network` `$null` (not read, or the scan's quick mode in PR 030) are skipped; when **every** copy is skipped the family returns nothing. The copy with process ID 4 (System) is skipped: ports opened through Windows' HTTP service (`http.sys`) belong to PID 4, shared by many programs, so they can't be pinned on this program (Epic 02 limit, kept; a program serving through `http.sys` shows no listener here).
```powershell
if ([int]$copy.Process.ProcessId -eq 4) { continue }                    # (anchor F1)
$listeners = @($copy.Network.Listening | Where-Object { $_.Protocol -eq 'TCP' -and $_.NetworkReachable })    # (anchor F2)
$outbound = @($copy.Network.Connections | Where-Object { -not $_.IsLoopback })                              # (anchor F3)
```
**UDP never counts**: every program doing a DNS lookup holds a UDP port (Epic 02 limit; outline §4).

| Id | When | Category, Severity | Reason |
|---|---|---|---|
| `Network.UnsignedListener` | any copy has a listener as above, and `Card.File.SignatureStatus` is set and not `Valid` | Malicious, Medium | "Not validly signed, yet listening for connections from the network." Detail: `TCP <port>` list |
| `Network.UnownedOutbound` | any copy has an outbound connection as above, `Card.File.Exists` is `$true`, `File.IsOSBinary` is not `$true`, `Card.Origin` is `$null`, and `Context.InstalledPrograms` is not empty | Malicious, Medium | "Connects out to the network and no installed program owns it." Detail: `<address>:<port>` list, at most 5 then "and n more" |

```powershell
$unowned = $null -eq $Card.Origin -and $Card.File.IsOSBinary -ne $true -and @($Context.InstalledPrograms).Count -gt 0    # (anchor F4)
```
`Card.File` `$null` (a host program) gives nothing for either: who the traffic is for can't be told.

### 2.3 `Get-BkIdleIndicator`
Thresholds come from the process row only (never a second sample):
```powershell
$settledMinutes = 30                                                    # (anchor G1)
$idleCpuPercent = 1.0                                                   # (anchor G2)
$heldMemoryMB = 50                                                      # (anchor G3)
$alwaysRunningHours = 1                                                 # (anchor G4)
```
A copy is **settled** when `Uptime` is set and at least 30 minutes, and `CpuAveragePercent` is set.

- **`Idle.LogonIdle`** (Bloat, Low): the card **starts at logon**, and its settled copies, **added together**, average under 1 % CPU while holding at least 50 MB private memory. Per card, not per copy: 20 browser copies of 5 MB each hold 100 MB. Starts at logon means an enabled (`IsEnabled -ne $false`) startup entry in `Run`, `RunOnce`, `PolicyRun`, `StartupFolder` or `PackagedApp`, or an enabled task with an enabled `AtLogon` trigger. Services (boot, not logon), IFEO, Winlogon and AppInit don't count. Reason: "Starts when you sign in, then sits idle holding memory." Detail: copies, total MB, total average CPU.
```powershell
$logonLocations = @('Run', 'RunOnce', 'PolicyRun', 'StartupFolder', 'PackagedApp')                      # (anchor G5)
$totalCpu = ($settled | Measure-Object -Property CpuAveragePercent -Sum).Sum                            # (anchor G6)
$logonStart = $logonEntries.Count -gt 0 -or $logonTasks.Count -gt 0                                     # (anchor G8)
```
- **`Idle.HelperAlwaysRunning`** (Bloat, Low): a copy's `Process.Name` matches any `HelperNamePatterns` (`-like`) and has run for at least 1 hour; not when `Card.File.IsOSBinary` is `$true` (Windows' own `SecurityHealthSystray.exe` matches `*tray*`). Reason: "An updater or helper kept running all the time." Detail: the copies and their uptime.
```powershell
$isWindowsFile = $null -ne $Card.File -and $Card.File.IsOSBinary -eq $true    # (anchor G7)
```

## 3. Files

| File | Change |
|---|---|
| `src/BloatKiller/Private/Enrich/Indicators/Get-BkParentIndicator.ps1` | new (new folder) |
| `src/BloatKiller/Private/Enrich/Indicators/Get-BkNetworkIndicator.ps1` | new |
| `src/BloatKiller/Private/Enrich/Indicators/Get-BkIdleIndicator.ps1` | new |
| `tests/Unit/Private/Enrich/Indicators/Get-BkParentIndicator.Tests.ps1` | new (new folder) |
| `tests/Unit/Private/Enrich/Indicators/Get-BkNetworkIndicator.Tests.ps1` | new |
| `tests/Unit/Private/Enrich/Indicators/Get-BkIdleIndicator.Tests.ps1` | new |

6 files, 3 new functions.

## 4. Out of scope
- "Respawns quickly after being stopped" (needs stopping a program; Q3 default: Phase 4).
- A second CPU sample, or watching over time.
- Firefox's way of starting extension helpers (a `cmd` child of Firefox for an extension helper reads as `Parent.BrowserShell` Medium; a known limit for the handoff).
- `rundll32` or `regsvr32` started by Office (PR 023's LOLBin rules cover their abusive arguments).

## 5. Tests, written first

Steps, in order:
1. `Get-BkParentIndicator` tests (local builder: a card whose `Processes` hold copies with lineage), then the function.
2. `Get-BkNetworkIndicator` tests, then the function.
3. `Get-BkIdleIndicator` tests, then the function.
4. Both shells, linter.

Folder-based test paths are built from `$env:SystemRoot`, `$env:ProgramFiles` and `$env:ProgramData`, so they hold on any test machine; nothing is read from disk.

| Area | Checks |
|---|---|
| Office parent | `winword.exe` → `cmd.exe`, `powershell.exe`, `wscript.exe`, `mshta.exe`: OfficeShell High; `WINWORD.EXE` → `CMD.EXE`: High (case); chain `explorer.exe` → `winword.exe` → `cmd.exe`: High (the parent, not the oldest ancestor); `winword.exe` → `splwow64.exe`: nothing |
| Browser parent | `chrome.exe` → `powershell.exe`: BrowserShell Medium; `msedge.exe` → `cmd.exe /d /c "C:\Fake\host.exe" chrome-extension://abc/`: nothing; `chrome.exe` → `cmd.exe /c whoami`: Medium |
| Service parent | `services.exe` → `$env:SystemRoot\System32\svchost.exe`, `$env:ProgramFiles\FakeVendor\svc.exe`, `$env:ProgramData\Microsoft\Windows Defender\Platform\4.18\MsMpEng.exe`: nothing; → `$env:ProgramData\FakeVendor\svc.exe`, `C:\Users\Public\svc.exe`: ServiceOutsideKnownFolders Medium; → `$env:SystemRoot` + `Fake\x.exe` (a sibling folder whose name starts like the Windows folder): Medium; `Path` `$null`: nothing |
| Parent, nothing to judge | `ParentMissing` with no ancestors; `Lineage` `$null`; no copies |
| Parent, per card | three copies started by `winword.exe` → one indicator, three copies in Detail |
| Network listening | TCP reachable + `NotSigned`: UnsignedListener; TCP loopback only: nothing; UDP reachable + unsigned: nothing; TCP reachable + `Valid`: nothing; `SignatureStatus` `$null`: nothing; listener only on the PID 4 copy: nothing |
| Network outbound | remote non-loopback, no `Origin`, `IsOSBinary` `$false`, programs listed: UnownedOutbound; with `Origin`: nothing; `IsOSBinary` `$true`: nothing; `InstalledPrograms` empty: nothing; loopback only: nothing; 7 connections → Detail lists 5 and "and 2 more" |
| Network not read | every copy `Network` `$null`: nothing; one read and one not: the read one decides |
| Logon idle | Run entry enabled, one settled copy 0.2 % CPU, 80 MB: LogonIdle; 20 settled copies of 5 MB and 0.01 % each: LogonIdle (per card); 2 % CPU: nothing; 30 MB: nothing; copy up 10 minutes: nothing; `CpuAveragePercent` `$null`: nothing; Run entry disabled (`IsEnabled` `$false`): nothing; only an Automatic service: nothing; enabled task with an enabled `AtLogon` trigger: LogonIdle; task with only a `Daily` trigger: nothing; IFEO entry: nothing |
| Helper always running | `fakeupdater.exe` up 2 h: HelperAlwaysRunning; up 20 minutes: nothing; `FakeTray.exe` with `IsOSBinary` `$true`: nothing; `fakeapp.exe`: nothing; patterns from `New-BkFakeRuleSet -HelperNamePatterns @('*widget*.exe')`: `fakewidget.exe` fires, `fakeupdater.exe` doesn't (the rule set is read, not a built-in list) |
| Contract | type, family prefix, no duplicate `Id` |

### Edge cases and the mutations the gate-runner should try
Pass or fail per mutation only. Code files under `src/BloatKiller/Private/Enrich/Indicators/`; tests under `tests/Unit/Private/Enrich/Indicators/`, same base name plus `.Tests.ps1`.

| # | Edge case | File | Exact text | Replacement | Caught by |
|---|---|---|---|---|---|
| 1 | The parent is the last ancestor | `Get-BkParentIndicator.ps1` | `$parent = @($copy.Lineage.Ancestors)[-1]` | `$parent = @($copy.Lineage.Ancestors)[0]` | `Get-BkParentIndicator.Tests.ps1` |
| 2 | Script hosts count as shells | same | `'wscript.exe', 'cscript.exe', 'mshta.exe')` | `'cscript.exe')` | same |
| 3 | Chrome's extension helpers via cmd are normal | same | `-match 'chrome-extension://'` | `-match 'chrome-extension-never://'` | same |
| 4 | Folder compare ends at a `\` | same | `$path.StartsWith($_.TrimEnd('\') + '\', ` | `$path.StartsWith($_.TrimEnd('\'), ` | same |
| 5 | http.sys ports under PID 4 aren't the program's | `Get-BkNetworkIndicator.ps1` | `if ([int]$copy.Process.ProcessId -eq 4) { continue }` | deleted | `Get-BkNetworkIndicator.Tests.ps1` |
| 6 | UDP doesn't count | same | `$_.Protocol -eq 'TCP' -and $_.NetworkReachable` | `$_.NetworkReachable` | same |
| 7 | Loopback connections don't count | same | `Where-Object { -not $_.IsLoopback }` | `Where-Object { $true }` | same |
| 8 | Owner list not read is "not checked" | same | `-and @($Context.InstalledPrograms).Count -gt 0` | (deleted) | same |
| 9 | Windows files are not "unowned" | same | `-and $Card.File.IsOSBinary -ne $true` | (deleted) | same |
| 10 | Just-started copies aren't judged idle | `Get-BkIdleIndicator.ps1` | `$settledMinutes = 30` | `$settledMinutes = 0` | `Get-BkIdleIndicator.Tests.ps1` |
| 11 | Idle is per card, not per copy | same | `$totalCpu = ($settled \| Measure-Object -Property CpuAveragePercent -Sum).Sum` and the matching `PrivateMB` sum | `-Maximum).Maximum` for both | same |
| 12 | Only logon starts count (not services, IFEO) | same | `$logonStart = $logonEntries.Count -gt 0 -or $logonTasks.Count -gt 0` | `$logonStart = $true` | same |
| 13 | Windows' own tray helpers are spared | same | `$isWindowsFile = $null -ne $Card.File -and $Card.File.IsOSBinary -eq $true` | `$isWindowsFile = $false` | same |
| 14 | Helper must be running a while | same | `$alwaysRunningHours = 1` | `$alwaysRunningHours = 0` | same |

## 6. Release chores (main session, at merge)
- `BloatKiller.psd1`: version per the wave's merge order. No export change.
- `CHANGELOG.md`: "Indicator checks for odd parents (Office or a browser starting a shell, services outside the usual folders), unsigned network listeners, unowned programs connecting out, programs idle after starting at sign-in, and helpers running all the time. Not used by any command yet (PR 027)."
- `README.md`, `PLAN.md`: nothing.

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Scope challenge
- **Already exists:** lineage with the parent's name and command line (PR 013), listening ports with `NetworkReachable` and connections with `IsLoopback` (PR 014), CPU average and private memory on the row (PR 002), `HelperNamePatterns` (PR 021). Nothing new is read.
- **Minimum:** the outline's three functions.
- **Size:** 6 files, 3 functions: under the 8-file line.
- **Distribution:** none.

### 1. Architecture
No new boundary beyond the family contract (PR 022 §11 compares its two shapes). The design question here is "services.exe starting something outside expected folders":

| | A (plan): a short folder list (Windows, Program Files, Defender platform) | B: "no installed owner and not a Windows file" (`Origin`, `IsOSBinary`) |
|---|---|---|
| OEM services in System32 (common, often unsigned by Windows) | fine | flagged Medium Malicious: many false hits |
| A service in `ProgramData\Vendor` | flagged Medium | flagged only if unowned |
| Reads | `Process.Path`, environment | `File`, `Origin` (the card's main file only, not each copy) |

**Pick: A**, as the outline wrote it; B misfires on OEM driver services.

**Red flags:**
- *Information leakage:* "is this path inside that folder" is a one-line `StartsWith` also inside `Get-BkOrigin` (`$isUnder`) and PR 025's vendor check. **Not extracted**: it is one call of a .NET method with a `\` appended; a helper would wrap one line (shallow) and, in wave 2, would make two parallel PRs share a file. Recorded so a third caller in PR 027 or later extracts it (`Test-BkPathUnder`).
- *Hand-synced list:* `$shells` overlaps `Test-BkHostProgram`'s list, which answers a different question (which files say nothing about what runs; it includes `svchost`, `java`, `node`). Not merged.
- Shallow module, temporal decomposition, pass-through, split ownership, two ways, importable internals: none.

**Security:** the spawner case is the one users can't see themselves; Office → shell is High so PR 027 calls it Suspicious. A false hit on browsers' extension helpers would teach the user to ignore the warning: the `chrome-extension://` exception has a test and a mutation.
**Realistic failure:** a quick-mode scan card (PR 030) has no network: every copy's `Network` is `$null`, the family gives nothing and PR 027 lists network as not checked, never "clean".

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| High | Chrome and Edge start extension helpers through `cmd.exe`: every password-manager user would get a "browser started a shell" hit | exception for `cmd.exe` with `chrome-extension://`; browser case Medium, Office High |
| High | UDP endpoints would make every DNS-using program a "listener" | TCP only |
| Medium | idle per copy misses 20 small browser copies | totals per card |
| Medium | Windows' tray helper matches `*tray*` | skip when `IsOSBinary` |
| Medium | services start at boot, not logon; counting them would flag most Windows services as idle bloat | logon starts only |
| Medium | "no owner" with the owner list unread | empty `InstalledPrograms` gives nothing |
| Low | the parent could be read as the oldest ancestor | last ancestor; anchor and mutation |

### 3. Tests
Every row of §2's tables has a test both ways; each anchor has a mutation. Thresholds are tested at values clearly either side (0.2 % vs 2 %, 80 MB vs 30 MB, 10 vs 45 minutes) so a later tuning doesn't need test rewrites beyond the constants. Folder tests use environment-built paths, not literal `C:\Windows`.

### 4. Performance
Per card: a loop over its running copies (1-30) with a few list checks each. Microseconds; the whole scan in PR 030 adds well under a second. No caching.

---

## Decisions made for you
| Decision | Why | Reverse at the epic test by |
|---|---|---|
| Indicators say how bad, never points (outline §1) | | |
| UDP ports don't count (outline §4) | DNS lookups hold UDP ports | |
| Office → shell High; browser → shell Medium, except Chrome/Edge extension helpers | browsers start helpers through `cmd` legitimately | |
| Expected service folders: Windows, Program Files (both), `ProgramData\Microsoft\Windows Defender` | the outline's rule; owner-based alternative misfires on OEM services | adding folders |
| Idle at logon: settled 30 min, under 1 % CPU in total, 50 MB+ private memory in total; logon starts only | measurable from one snapshot; services are boot starts | other numbers |
| Helper "always running": 1 hour of uptime | the only sign one snapshot gives | another number |
| PID 4's ports are skipped (http.sys) | they belong to many programs | |

## 12. PR review

(empty until the PR is reviewed)

---

**Usage:**
