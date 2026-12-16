# PR 004 — Startup collector

**Status:** 🟢 Implemented and PR-reviewed (§12); merging into `epic/01-collectors`. You test it at the Epic 01 handoff
**Branch:** `pr/004-startup-collector`, merging into `epic/01-collectors`
**Phase:** 1 (skeleton + collectors)
**Goal:** A read-only list of everything set to start when Windows boots or you sign in, outside services and scheduled tasks. For each entry: where it is set up, what actually runs, and whether it is currently enabled. Task Manager's Startup tab shows only part of this. Phase 3 needs the unusual spots (Winlogon, IFEO, AppInit) to flag possible malware. Phase 4 needs the enabled flag to disable entries the same way Task Manager does.

> **Read-only.** Nothing is added, removed or disabled. The AI runs only mocked tests; you do the first real run (§8), at the Epic 01 handoff.

---

## 1. Locations

All registry reads go through the existing `Get-BkRegistryKey` adapter (PR 003). "User" means the **current user only** (`HKCU:`); other users' profiles are out of scope (§6).

| `Location` | Registry key or folder | Scope | Enabled flag (§2) |
|---|---|---|---|
| `Run` | `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run` | Machine | `HKLM:\...\Explorer\StartupApproved\Run` |
| `Run` (32-bit) | `HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run` | Machine | `HKLM:\...\Explorer\StartupApproved\Run32` |
| `Run` | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Run` | User | `HKCU:\...\Explorer\StartupApproved\Run` |
| `RunOnce` | the three `RunOnce` keys next to the `Run` keys above | as above | none: runs once at next sign-in, then Windows deletes it |
| `PolicyRun` | `HKLM:\` and `HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer\Run` | Machine / User | none (set by Group Policy, or by malware imitating it) |
| `StartupFolder` | `%ProgramData%\Microsoft\Windows\Start Menu\Programs\Startup` | Machine | `HKLM:\...\Explorer\StartupApproved\StartupFolder` |
| `StartupFolder` | `%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup` | User | `HKCU:\...\Explorer\StartupApproved\StartupFolder` |
| `Winlogon` | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon`, values `Shell` and `Userinit`; `HKCU:\...\Winlogon`, value `Shell` | Machine / User | none |
| `IFEO` | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\<program>.exe`, value `Debugger` (and the `WOW6432Node` copy) | Machine | none |
| `AppInit` | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Windows`, value `AppInit_DLLs` (and the `WOW6432Node` copy) | Machine | `LoadAppInit_DLLs` = 1 in the same key |

`...\Explorer` is short for `Software\Microsoft\Windows\CurrentVersion\Explorer`.

**What each unusual spot means**, in plain terms:
- **Winlogon `Shell`** is the program that draws your desktop (normally `explorer.exe`). **`Userinit`** runs at sign-in (normally `C:\Windows\system32\userinit.exe,`). Anything extra here runs for every sign-in.
- **IFEO `Debugger`** tells Windows "whenever `<program>.exe` starts, run this instead". Developers use it; malware uses it to hijack a program.
- **AppInit_DLLs** are loaded into almost every program that shows a window. Windows disables the feature when Secure Boot is on, but the entries can still be present.

**Startup folder files.** A shortcut (`.lnk`) is read for its target and arguments. Any other file (for example a `.bat` or `.exe` dropped in the folder) runs as itself. `desktop.ini` is skipped: Windows puts it there to name the folder.

**Two new adapters**, both read-only:
- `Get-BkFolderFile -Path`: the files in a folder, including hidden ones, as plain `{ Name; FullName }` data. A missing folder gives nothing.
- `Get-BkShortcut -Path`: a shortcut's `{ TargetPath; Arguments }`, read with the Windows Script Host shortcut object. It never calls `Save()`, so the file is not changed.

---

## 2. The enabled flag (`StartupApproved`)

When you disable an entry in Task Manager, Windows doesn't delete it. It writes a 12-byte value with the **same name** under the matching `StartupApproved` key. There is no official specification; this is the observed format, used by Autoruns and by Firefox's own code:

| Bytes | Meaning |
|---|---|
| 0 | **even** (e.g. `02`, `06`) = enabled; **odd** (e.g. `03`) = disabled |
| 1–3 | unused (zero) |
| 4–11 | when disabled: the time it was disabled (a Windows `FILETIME`); otherwise zero |

No value at all means enabled. A value with no matching entry is ignored.

**New helper: `ConvertFrom-BkStartupApprovedValue -Data <byte[]>`** returns `{ IsEnabled; DisabledAt }`. It's pure: no system access. It's a separate function because it is one piece of knowledge, the byte format, and Phase 4 will need to write the same format.

Because the format is unofficial, your epic test (§8) compares the result with Task Manager's Startup tab.

---

## 3. Output: one `BloatKiller.StartupItem` per entry

| Property | Type | Example | Notes |
|---|---|---|---|
| `Name` | string | `FakeVendorTray` | the registry value name, the file name (`FakeChat.lnk`), the IFEO program name or the Winlogon value name. Not unique on its own: an entry is identified by `Source` + `Name` + `Command` (list values such as `Userinit` share one `Name`; revised in §12). Exception added in PR 009: a `PackagedApp` entry is identified by `Source` alone |
| `Location` | string | `Run` | one of the §1 names |
| `Scope` | string | `User` | `Machine` or `User` |
| `Is32Bit` | bool | `False` | from a `WOW6432Node` key |
| `Source` | string | `HKCU:\Software\...\Run` | the key or folder it was found in |
| `Command` | string | `"C:\...\tray.exe" /min` | raw, as stored. For a shortcut: target and arguments joined |
| `ExecutablePath` | string | `C:\...\tray.exe` | through `Split-BkCommandLine`; for a shortcut, its target through `ConvertTo-BkExpandedPath` |
| `Arguments` | string | `/min` | |
| `IsQuoted` | bool | `True` | from `Split-BkCommandLine`; `$null` for shortcuts and AppInit DLLs (not command lines) |
| `IsEnabled` | bool | `False` | §2; `LoadAppInit_DLLs` for AppInit; `$true` where no flag exists; `$null` (unknown) when the flag key can't be read (added in §12) |
| `DisabledAt` | datetime | `2026-03-01 09:30` | local time; `$null` when enabled or unknown |
| `StartupApprovedPath` | string | `HKCU:\...\StartupApproved\Run` | the key that holds this entry's enabled flag (value name = `Name`); `$null` where §1 lists no flag. Added in §11 so Phase 4 doesn't work the mapping out a second time |

---

## 4. Edge cases

| Case | Handling |
|---|---|
| Key or folder missing | Skipped silently (most machines have no `RunOnce`, `PolicyRun` or IFEO `Debugger` entries) |
| Key unreadable (access denied) | Caught **per location**; a `Write-Verbose` names the key and the scan goes on |
| Value with blank data | Skipped: it runs nothing |
| Value that isn't text (for example a DWORD left by an installer) | Skipped with a `Write-Verbose` (added in §12) |
| `StartupApproved` key unreadable | Entries listed with `IsEnabled = $null` and a `Write-Verbose` (added in §12) |
| `LoadAppInit_DLLs` not a number | Treated as off (added in §12) |
| The key's unnamed default value | Listed as `(Default)` if it has data (Windows runs it like any other value) |
| `Shell` and `Userinit` are comma-separated lists (`C:\...\userinit.exe,`) | One entry per non-blank item, named after the value (`Shell` split too since §12) |
| `AppInit_DLLs` is separated by spaces or commas | One entry per DLL, normalised with `ConvertTo-BkExpandedPath` |
| IFEO subkey without `Debugger` (most of them only hold compatibility settings) | Not listed |
| Shortcut with an empty target (some installer "advertised" shortcuts) | Listed; `ExecutablePath` is `$null` |
| Shortcut that can't be read (corrupt file) | Listed with the file path as `Command`; a `Write-Verbose` names the file |
| `StartupApproved` value shorter than 12 bytes | First byte still decides `IsEnabled`; `DisabledAt` is `$null` |
| `%APPDATA%` or `%ProgramData%` not set | That folder is skipped |

---

## 5. Files

| File | Purpose |
|---|---|
| `src/BloatKiller/Private/Collectors/Get-BkStartup.ps1` | The collector |
| `src/BloatKiller/Private/Adapters/Get-BkFolderFile.ps1` | Lists a folder's files (read-only) |
| `src/BloatKiller/Private/Adapters/Get-BkShortcut.ps1` | Reads a shortcut's target and arguments (read-only) |
| `src/BloatKiller/Private/Helpers/ConvertFrom-BkStartupApprovedValue.ps1` | Decodes the §2 byte format (no system access) |
| `tests/Fixtures/StartupRegistry.json` | **Made-up** registry data, keyed by path |
| `tests/Shared/ConvertFrom-BkRegistryFixture.ps1` | Turns a registry fixture into fake adapter output. Today this code is inside the PR 003 test; both collector tests will use the shared copy |
| `tests/Unit/Private/Collectors/Get-BkStartup.Tests.ps1` | Collector tests (fake folder files are written inline) |
| `tests/Unit/Private/Adapters/Get-BkFolderFile.Tests.ps1`, `Get-BkShortcut.Tests.ps1` | Adapter tests in Pester's `TestDrive:`, a temporary folder Pester deletes afterwards (see note) |
| `tests/Unit/Private/Helpers/ConvertFrom-BkStartupApprovedValue.Tests.ps1` | One test per §2 rule |
| `tests/Unit/Private/Collectors/Get-BkService.Tests.ps1` | Uses the shared fixture loader |
| `CHANGELOG.md`, `BloatKiller.psd1` (0.4.0) | Housekeeping |

**Note on the adapter tests:** like PR 003's `TestRegistry:`, they never look at your real Startup folders. They create made-up files and a made-up shortcut in `TestDrive:` and read those back.

### Fixture contents (all invented)
| Entry | Shows |
|---|---|
| `FakeVendorTray` (HKCU Run) | quoted path with arguments; disabled in `StartupApproved` with a known time |
| `FakeUpdater` (HKLM Run) | unquoted path with spaces; enabled flag `06` |
| `FakeHelper32` (HKLM WOW6432Node Run) | 32-bit view; flag read from `Run32` |
| `FakeBlank` (HKCU Run) | blank data, so not listed |
| `(Default)` (HKCU Run) | the unnamed default value with data |
| `FakeOnce` (HKCU RunOnce) | `IsEnabled` is `$true`, no flag |
| `FakePolicy` (HKLM PolicyRun) | policy Run key |
| Winlogon `Shell`, `Userinit` | normal values, plus an extra `Userinit` item |
| IFEO `fakeapp.exe` with `Debugger`; `fakecompat.exe` without | only the first is listed |
| `AppInit_DLLs` with two DLLs, `LoadAppInit_DLLs` = 0 | two entries, both disabled |
| a locked key (`HKCU:\...\Policies\Explorer\Run`) | access denied; the scan goes on |
| `FakeOnce32`, per-user Winlogon `Shell`, 32-bit IFEO `fake32.exe` | the remaining §1 rows (added in §12) |
| `FakeDword` (Run), IFEO `fakedword.exe` with a DWORD `Debugger` | values that aren't text are skipped (added in §12) |
| Startup folders (inline in the test) | a shortcut, a disabled shortcut, a `.bat`, `desktop.ini`, an unreadable shortcut |

---

## 6. Out of scope
- **Other users' sign-in entries** (their `HKCU` lives in their own registry hive, loaded only when they sign in). Current user only.
- **WMI event subscriptions.** PLAN.md lists them as a persistence spot. Reading them needs a different source (CIM in `root\subscription`) and they are rare. Deferred; raised at the epic handoff.
- Services (PR 003) and scheduled tasks (PR 005).
- Rarer spots that Sysinternals **Autoruns** covers (Active Setup, shell extensions, `BootExecute`, LSA packages, Winsock providers, `RunOnceEx`). Autoruns stays the tool for a full sweep.
- Signature, publisher and file details go to Phase 2; judging entries goes to Phase 3; disabling goes to Phase 4.
- Whether AppInit DLLs really load: `IsEnabled` follows `LoadAppInit_DLLs` only. On Windows 8 and later, Secure Boot (and `RequireSignedAppInit_DLLs`) can block them even when it is 1. Phase 3 can weigh that.
- Running from 32-bit PowerShell, where Windows redirects the registry view. The module is meant for 64-bit PowerShell.

---

## 7. Tests (all mocked)

| Area | Checks |
|---|---|
| `ConvertFrom-BkStartupApprovedValue` | `02` and `06` enabled; `03` disabled with a known `FILETIME` (asserted as a literal UTC time); short value; `$null`/empty → enabled |
| `Get-BkFolderFile` | Lists files including hidden ones; no subfolders; missing folder gives nothing; access denied throws |
| `Get-BkShortcut` | Reads target and arguments of a shortcut made in `TestDrive:`; the file is unchanged afterwards (same bytes); a non-shortcut file throws |
| Collector: registry | Each §1 location produces entries with the right `Location`, `Scope`, `Is32Bit` and `Source`; blank data skipped; `(Default)` listed |
| Collector: enabled flag | Disabled entry has `IsEnabled = $false` and its `DisabledAt`; `Run32` is used for the 32-bit key; `RunOnce` is `$true` |
| Collector: unusual spots | `Userinit` split; IFEO only with `Debugger`; AppInit split and disabled by `LoadAppInit_DLLs` = 0 |
| Collector: startup folders | Shortcut resolved; `.bat` runs as itself; `desktop.ini` skipped; flag read from `StartupFolder`; unreadable shortcut still listed |
| Collector: failures | Locked key: Write-Verbose once, other locations still listed; missing env var skips its folder |
| Collector: reads | Registry reads only under the §1 keys; folder reads only for the two Startup folders |
| Output shape | Type name `BloatKiller.StartupItem`, properties in §3 order |
| Mutation check | Break the even/odd rule, the `Run32` mapping, the IFEO `Debugger` filter, and the `desktop.ini` skip; a test must fail each time |

---

## 8. How you'll test it yourself (at the Epic 01 handoff)
```powershell
# fresh window, from c:\dev\bloat_killer
.\build\Invoke-Tests.ps1
Import-Module .\src\BloatKiller\BloatKiller.psd1 -Force
$items = & (Get-Module BloatKiller) { Get-BkStartup }

$items | Group-Object Location | Select-Object Name, Count
$items | Where-Object Location -in 'Run', 'StartupFolder' | Format-Table Name, Scope, IsEnabled, DisabledAt, ExecutablePath
$items | Where-Object Location -in 'Winlogon', 'IFEO', 'AppInit' | Format-List *
```
Compare:
- **Task Manager → Startup apps:** the same names, and the same Enabled/Disabled status as `IsEnabled`. This checks the §2 format on your machine.
- **Autoruns** (Sysinternals, run without the VirusTotal options), "Logon" tab: every `Run`, `RunOnce` and Startup-folder row appears in `$items`.
- `Winlogon`: normally just `explorer.exe` and `userinit.exe`. Anything else deserves a closer look.

---

## 9. Questions (decided for you per docs/WORKFLOW.md; see §11)
1. Include the `PolicyRun` keys and the per-user Winlogon `Shell`? They aren't in PLAN.md's list, but each is one row in the location table and a common malware spot.
2. Defer WMI event subscriptions to after Epic 01?
3. Find Startup folders from `%APPDATA%` / `%ProgramData%`, rather than add an adapter for Windows' known-folder lookup?

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Decisions made for you (reversible at the epic test)
| Question (§9) | Decision | Why |
|---|---|---|
| 1. `PolicyRun` and per-user Winlogon `Shell` | **Include** | Each is one row in the location table, and both are classic malware spots that Task Manager doesn't show |
| 2. WMI event subscriptions | **Deferred; raised at the epic handoff** | A different data source (CIM `root\subscription`), rare on a normal PC, and nothing in Epic 01 depends on it. Deferring it is a scope change to PLAN.md's list, so you get the final say |
| 3. Startup folders from `%APPDATA%` / `%ProgramData%` | **Yes** | If your company redirects AppData, `%APPDATA%` already points at the redirected folder. Only a separately redirected Startup folder would be missed, which is rare. An extra adapter for that isn't worth it now |

### Scope challenge
- **Already exists:** `Get-BkRegistryKey` covers every registry location; `Split-BkCommandLine` and `ConvertTo-BkExpandedPath` cover commands and paths. New code is needed only for folder listing, shortcut reading and the `StartupApproved` format.
- **Minimum change:** every §1 location is one table row reusing the same code, so trimming rows saves little. The rarer spots are already deferred to Autoruns (§6).
- **Complexity check:** 4 new functions and about 12 changed files (4 code, 5 test, 1 fixture, 1 shared test file, plus housekeeping). That's over the 8-file threshold. The smaller arrangements considered:
  - Fold the byte decoder into the collector (−2 files). Rejected: Phase 4 writes the same format, and the format should live in one place.
  - Merge the two adapters into one "startup folder entries" adapter (−2 files). Rejected: the `.lnk`/`desktop.ini` rules would move into an adapter that tests replace, so they'd go untested. This is the same argument as PR 003's shape A.
  - Skip the shared fixture loader (−1 file). Rejected: it would be a second copy of the PR 003 loader, and PR 005 would make a third.
  - **Kept as is.**
- **Distribution:** not applicable (an internal function in a local module).

### 1. Architecture
**Data flow:**
```
location table (§1) ──► Get-BkRegistryKey(key) ──► one entry per value ──┐
                     └► Get-BkRegistryKey(StartupApproved key) ──► flags ─┤
Startup folders ─────► Get-BkFolderFile(folder) ──► per file:             │
                          .lnk ─► Get-BkShortcut ─► target + args         ├─► BloatKiller.StartupItem
Winlogon / AppInit ──► Get-BkRegistryKey ──► split lists ─────────────────┤
IFEO ────────────────► Get-BkRegistryKey(root) ─► each subkey ─► Debugger ┘
flags ──► ConvertFrom-BkStartupApprovedValue ──► IsEnabled, DisabledAt
```

**Two shapes:**
| | A (plan): one collector driven by a location table, on top of dumb adapters | B: one collector per kind (`Get-BkRunKey`, `Get-BkStartupFolder`, `Get-BkWinlogon`, ...) plus `Get-BkStartup` to combine them |
|---|---|---|
| Public surface | one call, no parameters | five or six functions, each of which `Invoke-BloatScan` could call directly |
| Where a new location goes | one table row | a new function, file and test |
| Depth | the location rules hide behind one interface | the same rules spread over shallow functions |

**Pick: A.** It hides more behind less: adding a Run-style location is one row, and the caller sees one function. To keep A readable, the collector is organised as the table plus one short block per kind (Run-style, folder, Winlogon, IFEO, AppInit).

**Red-flag screen:**
| # | Flag | Finding | Fix |
|---|---|---|---|
| 2 | Information leakage | **Medium.** Which `StartupApproved` key goes with which location (`Run`, `Run32`, `StartupFolder`, HKLM vs HKCU) would live in the collector *and* in Phase 4's disable code | The collector outputs `StartupApprovedPath`; Phase 4 writes to that key instead of re-deriving it (added to §3) |
| 4 | Pass-through | `Get-BkFolderFile` mostly wraps `Get-ChildItem` | Accepted: it is the test seam, like `Get-BkCimInstance` |
| 6 | Two ways to do one task | Shortcut targets use `ConvertTo-BkExpandedPath`, while commands use `Split-BkCommandLine` | Not a flag: they're different inputs (a plain path vs a command line), the same split PR 003 made for `ServiceDll` |
| 1, 3, 5, 7, 8 | — | None | — |

**Security:** read-only. Reading a shortcut with the Script Host object doesn't run it, and `Save()` is never called; a test checks the file's bytes are unchanged. There is no network access.

**Realistic failure:** company policy may block the Windows Script Host COM object. Then every shortcut read throws. The plan already catches this per file (the file is listed with its own path as `Command`), but that would mean one verbose message per shortcut. **Added:** the collector logs that failure once per folder rather than once per file.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| Medium | `Name` isn't unique (two `Userinit` items, the same program in HKLM and HKCU Run) | State in §3 that an entry is identified by `Source` + `Name`, not `Name` alone. Tests look entries up the same way |
| Medium | `StartupApproved` names must match regardless of case (Windows treats value names that way) | Decode flags into a hashtable keyed by value name. PowerShell hashtables ignore case. Add a test with a different-case flag name |
| Medium | Odd first byte with an all-zero time field | `IsEnabled = $false`, `DisabledAt = $null`. Add a helper test |
| Low | AppInit is split on spaces, so a path with spaces breaks | Matches Windows, which splits the same way (installers use short 8.3 names). Note it in the helper comment |
| Low | `IsQuoted` is `$null` for shortcuts and AppInit | Keep (these aren't command lines); documented in §3 |

### 3. Tests
| Severity | Finding | Change to plan |
|---|---|---|
| Medium | "Registry reads only under §1 keys" could pass even if a read were added | Assert the **exact set** of paths read (the fixture's paths plus the IFEO subkeys), not just a prefix |
| Medium | The shared fixture loader changes the PR 003 test | The Get-BkService suite must pass unchanged (same test count) after switching to the loader |
| Medium | `StartupApprovedPath` is new | Test it for one entry of each kind, including `Run32` and `$null` for `RunOnce` |
| Low | `DisabledAt` depends on the machine's time zone | Assert `.ToUniversalTime()` against a literal UTC time |
| Low | The folder tests change `$env:APPDATA` / `$env:ProgramData` | Set them to fake paths and restore them in `AfterAll`, as PR 003 did for `SystemRoot` |

Mutation list (§7), plus: the `StartupApprovedPath` mapping, and case-insensitive flag lookup.

### 4. Performance
- About 13 location keys plus 4 `StartupApproved` keys: one read each.
- IFEO: one read per subkey in each of two views. A normal PC has roughly dozens to a couple of hundred; the actual count on your machine is **unknown**. Each read is a local registry open, so expect well under a second, but mocked tests can't measure it.
- Shortcuts: one COM call per `.lnk`. Startup folders usually hold a handful.
- No network calls, no unbounded caches, nothing read twice.

### Revised build order
1. `ConvertFrom-BkStartupApprovedValue` and its tests (even/odd, time, short, zero time)
2. `Get-BkFolderFile` and `Get-BkShortcut` with `TestDrive:` tests (including "file unchanged")
3. Shared fixture loader; switch the Get-BkService tests to it; confirm the same count passes
4. Fixture, then `Get-BkStartup` and its tests (each §1 row, `StartupApprovedPath`, case-insensitive flags, exact read set, Script Host failure logged once)
5. Gates (5.1 + 7 tests, lint, mutation check), then PR review

**Not in scope:** unchanged from §6.

---

## 12. PR review (self-review, per docs/WORKFLOW.md)

Three passes ran on the code: the built-in `code-review`, then `standards-spec-review` (two fresh reviewers, one against the coding standards, one against this plan), then mutation checks. None of them ran anything against your machine.

### What the reviews changed
| # | Found by | Problem | Fix |
|---|---|---|---|
| 1 | code-review | Winlogon `Shell` wasn't split on commas, so `explorer.exe, C:\evil.exe` hid the second program inside one odd path | `Shell` is split like `Userinit` (MITRE ATT&CK T1547.004 documents both as comma lists) |
| 2 | code-review | `Source` + `Name` didn't identify list items (two `Userinit` items, several AppInit DLLs) | Identity is `Source` + `Name` + `Command` (§3) |
| 3 | code-review | An unreadable `StartupApproved` key made disabled entries look enabled | Those entries get `IsEnabled = $null` (unknown) and a verbose message |
| 4 | code-review | A non-numeric `LoadAppInit_DLLs` would stop the whole scan | Read with `-as [int]`; anything not 1 counts as off |
| 5 | code-review, spec review | A DWORD (or other non-text value) became a fake entry like `Command = "1"`, first in Run keys, then (spec review) in Winlogon, IFEO and AppInit too | One local helper, `$textOf`, skips non-text values everywhere with a verbose message |
| 6 | code-review | The shortcut COM object wasn't released | Released in `finally` |
| 7 | code-review | AppInit `IsEnabled` ignores Secure Boot | Documented (§6); Phase 3 can weigh it |
| 8 | spec review | Some §1 rows never produced an entry in tests (per-user Winlogon, 32-bit RunOnce and IFEO), `LoadAppInit_DLLs = 0` wasn't tested, nor `ProgramData` unset, nor `StartupApprovedPath = $null` for Winlogon/IFEO/AppInit | Fixture rows and tests added for each |
| 9 | standards review | The shared loader's help lacked `.OUTPUTS` and `.EXAMPLE` | Added |
| 10 | standards review | Unclear names (`$machine`, `$enabled`, the `Approved` key) and untyped local helpers | Renamed (`$hklmCv`, `$flagEnabled`, `StartupApprovedPath`); helper parameters typed; the flag object is tagged `BloatKiller.StartupFlag` |

### Judgement calls kept as they are
- **Two registry-read helpers** (`$readKey`, `$readFlags`) look alike, but differ on purpose: an unreadable flag key must become "unknown", while an unreadable location is simply skipped.
- **One function with five sections** (about 280 lines). It matches `Get-BkService`'s numbered-section style. If Phase 4 or a new location makes it grow, each section can become its own private function.
- **Two tests check calls rather than output** (exact registry keys read, the two folders listed). They prove the read-only, fixed scope; a comment in the test says so.
- **Environment variables** for the Startup folders are read directly, as `ConvertTo-BkExpandedPath` already does (§11 decision 3).

### Checks
- **Tests:** all pass on PowerShell 7.7.1 and 5.1 (Pester 5.7.1). The Get-BkService suite passes unchanged (32 tests) on the shared loader.
- **Lint:** no findings.
- **Mutation checks**, each caught by at least one failing test:
  - even/odd flag rule flipped
  - `Run32` mapped to `Run`
  - IFEO `Debugger` filter removed
  - `desktop.ini` not skipped
  - case-sensitive flag lookup
  - shortcut failure logged every time
  - `Userinit`, then `Shell`, not split
  - AppInit flag ignored
  - unreadable flags treated as enabled
  - non-text values kept
  - hard `[int]` cast on `LoadAppInit_DLLs`
- **Not verified:** anything on your real machine, including the unofficial `StartupApproved` format. That is your Epic 01 test (§8).
