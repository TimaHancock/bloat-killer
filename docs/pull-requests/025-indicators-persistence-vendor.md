# PR 025: indicators, persistence and vendor

**Status:** 📝 Planned and self-reviewed (§11); not implemented yet
**Branch:** `pr/025-indicators-persistence-vendor`, merging into `epic/03-indicators-verdicts`
**Phase:** 3 (Epic 03), wave 2 with PRs 022, 023, 024, 026
**Depends on:**
- PR 021 (planned against branch `pr/021-rule-files-loader`, not merged when this was written): `ConvertTo-BkIndicator -Id -Category -Severity -Reason [-Detail]`; `New-BkFakeContext -Scan -InstalledPrograms` (context properties read: `Scan`, `InstalledPrograms`; the default scan has every category and empty lists).
- Merged: the card (PR 016): `File` (`SignatureStatus`, `Signer`, `Company`), `Origin` (`Kind`, `Name`, `Publisher`, `InstallDate` `[datetime]`, `InstallLocation`), `StartMethods` (`Services[]` `Name`, `StartType`; `StartupItems[]` `Name`, `Location`, `IsEnabled`, `ExecutablePath`, `Command`; `ScheduledTasks[]` `FullName`, `IsEnabled`); the scan (`BloatKiller.ScanResult`: `Categories`, `Services`, `StartupItems`, `ScheduledTasks`); installed programs (`BloatKiller.InstalledProgram`: `Name`, `Publisher`, `InstallDate`, `IsHidden`); `Get-BkProgramFile` (helper, changed here), `Test-BkFullPath`, `ConvertTo-BkWindowsPath`.
**Parallel wave:** implemented in its own worktree at the same time as 022, 023, 024, 026. **No code or test file is shared with any other wave PR**; this is the only wave PR that touches `Get-BkProgramFile` and its test. The tests/Shared builders are only read. Only the release chores overlap.
**Goal:** unusual start spots, one program started in 3 or more places, "belt and braces" (one installed program's service, task and startup entry), bundled installs (matching InstallDate), and, moved here from PR 022, a signer that doesn't match the claimed CompanyName.

> **Read-only.** Nothing here reads your computer: the families look at the card and the scan the tool already made. The helper change *removes* a disk search for one caller. The AI runs only mocked tests on made-up data.

---

## 1. Pieces

| Function | Reads | Returns (Ids) |
|---|---|---|
| `Get-BkPersistenceIndicator` | `Card.StartMethods` | `Persistence.Ifeo`, `Persistence.WinlogonShell`, `Persistence.WinlogonUserinit`, `Persistence.AppInit`, `Persistence.ManyPlaces` |
| `Get-BkVendorIndicator` | `Card.File`, `Card.Origin`, `Context.Scan`, `Context.InstalledPrograms` | `Vendor.SignerMismatch`, `Vendor.BeltAndBraces`, `Vendor.Bundled` |
| `Get-BkProgramFile -Item [-NoSearch]` (Helper, **changed**) | a scan item | as today; with `-NoSearch`, only full paths: a bare name is left out instead of searched for, so nothing on disk or in the registry is read |

**Family contract (identical in PRs 022-026; PR 027 calls every family the same way):**
- `Get-Bk<Family>Indicator -Card <BloatKiller.InfoCard> -Context <BloatKiller.IndicatorContext>`; both mandatory `[psobject]`; `[CmdletBinding()]`, `[OutputType('BloatKiller.Indicator')]`, in `Private/Enrich/Indicators/`. A family that doesn't read `-Context` suppresses `PSReviewUnusedParameter` for it, justification "Every indicator family takes -Card and -Context, so Get-BkIndicators (PR 027) calls them alike" (precedent: `Invoke-BloatScan`).
- Returns zero or more `BloatKiller.Indicator`, built only with `ConvertTo-BkIndicator`, `Id` prefixed with the family name, in the order of the table above. **At most one indicator per `Id` per card** (20 copies of one program give one indicator, the evidence in `Detail`), so PR 027's score can't grow with the copy count.
- A part that is missing (`$null`, not read) gives nothing for the checks that need it ("not checked" is derived by PR 027, PR 021 §2.5). An **empty `Context.InstalledPrograms` means the owner list wasn't read**: checks that need "no installed owner" give nothing.
- Reads only the card and the context: no adapter, no disk or registry, no `Get-Date` (`Context.Now` instead). Environment variables may be read, as `Get-BkOrigin` does.
- Trusts the card's real shape (PR 016); `Card.Kind` is `Process`, `Service`, `StartupItem` or `ScheduledTask`.
- Tests in `tests/Unit/Private/Enrich/Indicators/`; they dot-source `New-BkFakeScanItem.ps1`, `New-BkFakeCard.ps1`, `New-BkFakeRuleSet.ps1`, `New-BkFakeContext.ps1` and **never edit them**. `New-BkFakeCard`'s parts lack some real fields (`File.IsOSBinary`, `File.SignerSubject`, the process's `Path`, `StartTime`, `ParentProcessId`): a test adds what its family reads with `Add-Member -Force` in a small builder inside its own test file.

`Get-BkPersistenceIndicator` doesn't read `-Context` (suppression as above).

## 2. Rules

Lines marked **(anchor)** are written verbatim: they are the gate-runner's mutation targets (§5). Names compared ignoring case.

### 2.1 `Get-BkPersistenceIndicator`
Entries: `Card.StartMethods.StartupItems` (the item itself is there when it is a startup entry), `.Services`, `.ScheduledTasks`. **Enabled** means: startup `IsEnabled -ne $false` (unknown counts), task `IsEnabled`, service `StartType -ne 'Disabled'`.

| Id | When | Category, Severity | Reason |
|---|---|---|---|
| `Persistence.Ifeo` | any startup entry with `Location` `IFEO` (a Debugger set for a program) | Malicious, Medium | "Set as the 'debugger' of another program, so it runs whenever that program starts." Detail: entry name and command |
| `Persistence.WinlogonShell` | a `Winlogon` entry named `Shell` that isn't `explorer.exe` in the Windows folder | Malicious, **High** | "Replaces or adds to the Windows desktop shell (Winlogon Shell)." |
| `Persistence.WinlogonUserinit` | a `Winlogon` entry named `Userinit` that isn't `userinit.exe` in System32 or SysWOW64 | Malicious, **High** | "Runs at every sign-in through Winlogon's Userinit setting." |
| `Persistence.AppInit` | any `AppInit` entry, **whatever `IsEnabled` says** | Malicious, Medium | "Listed in AppInit_DLLs, which loads a DLL into most programs. Windows blocks these when Secure Boot is on, so it may not load, but the setting itself is the sign." |
| `Persistence.ManyPlaces` | 3 or more **enabled start entries** (services + startup entries + tasks; distinct entries, never running copies) | Malicious, Low | "Set up to start in <n> places." Detail: the entries |

The collector already splits `Shell` and `Userinit` at commas (Windows' own `userinit.exe,` gives one entry, `userinit.exe`); the check also drops trailing commas itself, so a raw value reads the same. A bare name (`explorer.exe`) is fine; a full path must be in the expected folder:
```powershell
$expectedWinlogon = @{                                                  # (anchor I1)
    Shell    = @{ Leaf = 'explorer.exe'; Folders = @($env:SystemRoot) }
    Userinit = @{ Leaf = 'userinit.exe'; Folders = @("$env:SystemRoot\System32", "$env:SystemRoot\SysWOW64") }
}
$leaf = (($program -replace ',+$', '') -split '\\')[-1]                 # (anchor I2)
$fine = $leaf -eq $expected.Leaf -and ($null -eq $folder -or $expected.Folders -contains $folder)      # (anchor I3)
$appInit = @($startups | Where-Object { $_.Location -eq 'AppInit' })   # (anchor I4)
$manyPlaces = 3                                                         # (anchor I5)
if ($enabled.Count -ge $manyPlaces) {                                   # (anchor I6)
```
`$program` is the entry's `ExecutablePath`, else its `Command`; `$folder` is everything before the last `\` (`$null` for a bare name), cleaned with `ConvertTo-BkWindowsPath`. Host programs (a shared svchost, rundll32) never count as one program: `Get-BkStartMethod` lists only the item itself for them (PR 015), so a host's card has one entry.

### 2.2 `Get-BkVendorIndicator`
**Vendor key** (one rule, private to this function; this is the PR that owns "two names are the same vendor"):
```powershell
$legalWords = @('the', 'inc', 'incorporated', 'corp', 'corporation', 'co', 'company', 'ltd', 'limited', 'llc', 'gmbh', 'ag', 'sa', 'bv', 'plc', 'pty', 'srl', 'kk')    # (anchor J1)
$vendorKey = {
    param([AllowNull()][string] $Name)
    $words = @((([string]$Name).ToLowerInvariant() -replace '[^a-z0-9 ]', ' ') -split '\s+' | Where-Object { $_ -and $legalWords -notcontains $_ })
    if ($words.Count -gt 0) { $words[0] }                               # (anchor J2)
}
```
The first meaningful word: `Microsoft Windows` and `Microsoft Corporation` are `microsoft`; `Adobe Systems Incorporated` and `Adobe Inc.` are `adobe`. Loose on purpose (outline: "compared loosely").

**The card's vendor**: the signer when the signature is `Valid`, else the CompanyName; never a file name.
```powershell
$vendor = if ($file.SignatureStatus -eq 'Valid' -and $file.Signer) { $file.Signer } else { $file.Company }    # (anchor J3)
```

| Id | When | Category, Severity | Reason |
|---|---|---|---|
| `Vendor.SignerMismatch` | `File.SignatureStatus` `Valid`, `Signer` and `Company` both set, and their vendor keys differ | Malicious, Medium | "Signed by '<Signer>' but claims to be made by '<Company>'." |
| `Vendor.BeltAndBraces` | the card's vendor key is set and isn't `microsoft`; `Origin.Kind` is `Program` with an `InstallLocation`; the scan has all of `Service`, `Startup`, `ScheduledTask` in `Categories`; and among the scan's **enabled** entries whose program file is inside `InstallLocation` there is at least one service, one task and one startup entry | Bloat, Low | "<Origin.Name> starts itself three ways: a service, a scheduled task and a startup entry." Detail: the entries |
| `Vendor.Bundled` | `Origin.Kind` `Program` with an `InstallDate`; `InstalledPrograms` not empty; 1 to 3 other visible programs (not `IsHidden`, another name) were installed **the same day** by a different publisher (vendor keys differ, both set, neither `microsoft`); and that day is not the earliest install day of all programs | Pup, Low | "Installed the same day as <names>, which may mean it came bundled with them." |

```powershell
if ($signerKey -and $companyKey -and $signerKey -ne $companyKey) {      # (anchor J4)
if ($cardKey -and $cardKey -ne 'microsoft') {                           # (anchor J5)
$files = @(Get-BkProgramFile -Item $entry -NoSearch)                    # (anchor J6)
$inside = $file.StartsWith($Card.Origin.InstallLocation.TrimEnd('\') + '\', [System.StringComparison]::OrdinalIgnoreCase)    # (anchor J7)
$maxBundled = 3                                                         # (anchor J8)
if ($installDay -eq $firstDay) { return }                               # (anchor J9: day one of a new PC)
```
- **Belt and braces uses the installed program's folder, not the vendor name, to find the other entries**: scan rows carry no signer or company (Epic 02 kept file details out of the scan), and an indicator reads nothing new. The vendor key is used to leave Microsoft and vendor-less programs out and in the reason. A partial scan (`-Category Service`) can't show all three kinds: nothing.
- **Bundled** compares publishers (both from Uninstall entries), not signers. More than 3 others on the same day, or the first install day (a new PC, a mass deployment, a reimage) is a limit, not a hit: nothing.

### 2.3 `Get-BkProgramFile -NoSearch`
```powershell
if ($NoSearch) {
    $clean = ConvertTo-BkWindowsPath -Path $path
    $full = if (Test-BkFullPath $clean) { $clean }                      # (anchor H1)
} else {
    $full = Resolve-BkExecutablePath -Path $path
}
```
Everything else unchanged (field per kind, `%VARIABLE%` paths left out, each path once). Help updated: `-NoSearch` is for callers that must not read the disk (indicators); default behaviour and existing callers unchanged.

## 3. Files

| File | Change |
|---|---|
| `src/BloatKiller/Private/Enrich/Indicators/Get-BkPersistenceIndicator.ps1` | new (new folder) |
| `src/BloatKiller/Private/Enrich/Indicators/Get-BkVendorIndicator.ps1` | new |
| `src/BloatKiller/Private/Helpers/Get-BkProgramFile.ps1` | `-NoSearch` switch and help |
| `tests/Unit/Private/Enrich/Indicators/Get-BkPersistenceIndicator.Tests.ps1` | new (new folder) |
| `tests/Unit/Private/Enrich/Indicators/Get-BkVendorIndicator.Tests.ps1` | new |
| `tests/Unit/Private/Helpers/Get-BkProgramFile.Tests.ps1` | a `-NoSearch` context |

6 files, 2 new functions, 1 changed helper. The outline's optional vendor-key helper file is not needed: only `Get-BkVendorIndicator` uses the rule (the signer check moved here from PR 022 so it stays that way).

## 4. Out of scope
- WMI event subscriptions (Epic 01: deferred; the card's note says so).
- Belt and braces across different folders of one vendor (an HP updater and an HP tray app in two product folders): needs file details for every scan row (Q1, PR 030); a limit for the handoff.
- Kiosk or replacement shells chosen on purpose: they read as `Persistence.WinlogonShell` High; a protected entry (`protected.json`) is the way to accept one.

## 5. Tests, written first

Steps, in order:
1. `Get-BkProgramFile` `-NoSearch` tests (in its existing file; `Resolve-BkExecutablePath` mocked to throw in that context), then the switch.
2. `Get-BkPersistenceIndicator` tests (local builder of `StartMethods` with made-up entries), then the function.
3. `Get-BkVendorIndicator` tests (made-up scan and installed programs through `New-BkFakeContext -Scan -InstalledPrograms`; `Get-BkFileItem` and `Read-BkRegistryKey` mocked to throw, as the `Get-BkProgramFile` tests do), then the function.
4. Both shells, linter; the whole suite (other `Get-BkProgramFile` callers: `Get-BkStartMethod`, `Test-BkRunsAnyFile`) stays green.

| Area | Checks |
|---|---|
| `-NoSearch` | full paths for each kind give the same result as without it; a bare `fake.exe` is left out and `Resolve-BkExecutablePath` is never called; `C:/Fake/a.exe` gives `C:\Fake\a.exe`; a `%LOCALAPPDATA%` path still left out; two actions with the same path in another case give one |
| `-NoSearch` off | existing tests unchanged (bare names still searched) |
| IFEO, AppInit | an IFEO entry: Ifeo Medium; an AppInit entry with `IsEnabled` `$true` and one with `$false`: AppInit Medium both times, reason mentions Secure Boot |
| Winlogon Shell | `explorer.exe`: nothing; `$env:SystemRoot\explorer.exe`: nothing; `EXPLORER.EXE`: nothing; `C:\Users\Public\explorer.exe`: WinlogonShell High; `C:\Fake\kiosk.exe`: High |
| Winlogon Userinit | `$env:SystemRoot\System32\userinit.exe`: nothing; the same with a trailing `,` as raw `Command` and no `ExecutablePath`: nothing; a second entry `C:\Fake\evil.exe` (appended after the comma): High; `C:\Fake\userinit.exe`: High |
| Many places | 2 entries: nothing; service + task + Run entry, all enabled: ManyPlaces Low; 3 entries with one disabled: nothing; 2 entries and 5 running copies: nothing (copies aren't places); a host-program startup card (one entry): nothing |
| Vendor key (through the family) | `Microsoft Windows` vs `Microsoft Corporation`: no mismatch; `Adobe Systems Incorporated` vs `Adobe Inc.`: none; `FakeSigner Ltd` vs `Microsoft Corporation`: SignerMismatch; signature `NotSigned` with both names: nothing; `Company` `$null`: nothing |
| Belt and braces | `Origin` `C:\Program Files\FakeVendor`, signer `FakeVendor Inc`; scan with an enabled service, task and Run entry under that folder: BeltAndBraces; the task disabled: nothing; the Run entry under `C:\Program Files\FakeVendor2`: nothing (folder ends at `\`); signer `Microsoft Corporation`: nothing; `File` `$null` and no company: nothing; scan without `Startup` in `Categories`: nothing; a scan entry with a bare program name: no disk access (mocks would throw) |
| Bundled | card installed 2026-01-10 with one other program the same day from `OtherVendor`: Bundled; the other from `FakeVendor, Inc.` (same key): nothing; 4 others: nothing; the other `IsHidden`: nothing; 2026-01-10 is the earliest day: nothing; `InstalledPrograms` empty: nothing; `Origin.InstallDate` `$null`: nothing; Store package `Origin`: nothing |
| Contract | type, family prefix, no duplicate `Id` |

### Edge cases and the mutations the gate-runner should try
Pass or fail per mutation only. Indicator code under `src/BloatKiller/Private/Enrich/Indicators/`, tests under `tests/Unit/Private/Enrich/Indicators/`.

| # | Edge case | File | Exact text | Replacement | Caught by |
|---|---|---|---|---|---|
| 1 | `-NoSearch` never searches | `src/BloatKiller/Private/Helpers/Get-BkProgramFile.ps1` | `$full = if (Test-BkFullPath $clean) { $clean }` | `$full = Resolve-BkExecutablePath -Path $path` | `tests/Unit/Private/Helpers/Get-BkProgramFile.Tests.ps1` |
| 2 | Trailing comma in Userinit is normal | `Get-BkPersistenceIndicator.ps1` | `$leaf = (($program -replace ',+$', '') -split '\\')[-1]` | `$leaf = ($program -split '\\')[-1]` | `Get-BkPersistenceIndicator.Tests.ps1` |
| 3 | A Winlogon program must be in its folder | same | `($null -eq $folder -or $expected.Folders -contains $folder)` | `$true` | same |
| 4 | AppInit counts whatever `IsEnabled` says | same | `Where-Object { $_.Location -eq 'AppInit' }` | `Where-Object { $_.Location -eq 'AppInit' -and $_.IsEnabled }` | same |
| 5 | 3 or more places | same | `$manyPlaces = 3` | `$manyPlaces = 4` | same |
| 6 | Places are entries, not copies | same | `if ($enabled.Count -ge $manyPlaces) {` | `if (($enabled.Count + @($Card.Processes).Count) -ge $manyPlaces) {` | same |
| 7 | Vendor names compared loosely | `Get-BkVendorIndicator.ps1` | `if ($words.Count -gt 0) { $words[0] }` | `if ($words.Count -gt 0) { $words -join ' ' }` | `Get-BkVendorIndicator.Tests.ps1` |
| 8 | Microsoft left out of belt and braces | same | `if ($cardKey -and $cardKey -ne 'microsoft') {` | `if ($cardKey) {` | same |
| 9 | No disk access for scan rows | same | `Get-BkProgramFile -Item $entry -NoSearch` | `Get-BkProgramFile -Item $entry` | same |
| 10 | Install folder compare ends at a `\` | same | `.TrimEnd('\') + '\', [System.StringComparison]::OrdinalIgnoreCase)` | `.TrimEnd('\'), [System.StringComparison]::OrdinalIgnoreCase)` | same |
| 11 | Many programs on one day is not bundling | same | `$maxBundled = 3` | `$maxBundled = 99` | same |
| 12 | Day one of a new PC is not bundling | same | `if ($installDay -eq $firstDay) { return }` | deleted | same |

## 6. Release chores (main session, at merge)
- `BloatKiller.psd1`: version per the wave's merge order. No export change.
- `CHANGELOG.md`: "Indicator checks for unusual start spots (IFEO, Winlogon, AppInit), programs set up in 3 or more places, programs that start as a service, a task and a startup entry, likely bundled installs, and a signer that doesn't match the claimed company. Not used by any command yet (PR 027)."
- `README.md`, `PLAN.md`: nothing.

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Scope challenge
- **Already exists:** the collector already reports IFEO, Winlogon (split at commas) and AppInit entries (Epic 01); `Get-BkStartMethod` already lists every start entry of the same program with hosts excluded (PR 015); the scan and installed programs are in the context. `Get-BkProgramFile` already answers "which file does this row run", but searches disk for bare names.
- **Minimum:** two families plus one switch. The switch keeps one place for "which file does each kind of row run" instead of a second copy without the search.
- **Size:** 6 files, 2 new functions, 1 changed helper: under the 8-file line.
- **Distribution:** none.

### 1. Architecture
The new piece of knowledge is "two names are one vendor". Where it lives decides whether wave 2 is parallel:

| | A (plan): PR 025 owns the vendor rule, privately; the signer-vs-company check moves here from PR 022 | B: a `ConvertTo-BkVendorKey` helper in PR 022 (or 025), used by both |
|---|---|---|
| Wave | all five PRs parallel | 025 waits for 022 (or the reverse): the wave serialises |
| Interface | none outside the function | a public-to-the-module helper with one rule |
| Callers | one function | two families in two PRs |

```
B, sketched (not implemented):
  ConvertTo-BkVendorKey -Name <string>  -> [string] or $null      # Private/Helpers, owned by PR 022
  Get-BkSignatureIndicator  ... calls it for Signer vs Company     # PR 022
  Get-BkVendorIndicator     ... calls it for publishers            # PR 025, depends on 022
```
**Pick: A.** The same rule with one owner, no cross-PR dependency, and the signer check sits with the other vendor checks. If PR 027 or later needs the key, it is extracted then from one copy, not merged from two.

Second question, the "belt and braces" grouping: by vendor name (needs every row's signer: not in the scan) or by the installed program's folder (in the card and the scan). Picked the folder; recorded as a decision and a limit.

**Red flags:**
- *Two ways to do one task:* a local "which field holds the program" switch beside `Get-BkProgramFile` would be a second way. Fixed with `-NoSearch`.
- *Information leakage:* the Winlogon expected values (`explorer.exe`, `userinit.exe`) are Windows facts, only here. The Secure Boot wording for AppInit matches the collector's help (Epic 01); text only.
- *Hand-synced list:* the enabled rules (startup, task, service) are used by two checks in two functions here; written once per function. Noted; if PR 027 needs them, extract.
- *Duplicated code check:* the folder `StartsWith` also appears in `Get-BkOrigin` and PR 024 (one .NET call each; PR 024 §11 records why it isn't extracted yet).
- Shallow module: `-NoSearch` is one switch on an existing helper, not a new layer. Temporal decomposition, pass-through, split ownership, importable internals: none.

**Security:** Winlogon and IFEO are where malware hides from users; both are High or Medium and tested both ways. `-NoSearch` *reduces* what the code can read.
**Realistic failure:** a PC built from an image has 40 programs on one install day: day-one and the 3-program cap keep Bundled quiet; Google or Edge updaters (two tasks and a service) hit ManyPlaces, which is Low for that reason.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| High | signer vs company needed the vendor rule in two parallel PRs | moved here from PR 022 |
| High | scan rows have no signer: "same vendor" can't be found by name | grouping by the installed program's folder; vendor key for exclusions |
| Medium | calling `Get-BkProgramFile` on scan rows would search disk for bare names | `-NoSearch` |
| Medium | ManyPlaces fires on Google and Edge updaters | Low severity; disabled entries don't count |
| Medium | AppInit under Secure Boot may not load | flagged anyway, said in the reason (outline) |
| Low | `Userinit` raw value with a trailing comma | comma dropped before comparing |
| Low | partial scans hide kinds | belt and braces needs all three categories |

Error handling: none needed beyond early returns; `Get-BkProgramFile` keeps its contract.

### 3. Tests
Each table row in §2 has a both-ways test; each anchor a mutation. `-NoSearch` has a shared-contract test (same output as the default for full paths) and the existing tests guard the default path for `Get-BkStartMethod` and `Test-BkRunsAnyFile`. The vendor tests mock disk and registry to throw, so any search slips fail loudly.

### 4. Performance
Persistence: a few entries per card. Belt and braces: one `Get-BkProgramFile -NoSearch` per scan service, startup entry and task (~600 on a typical PC; no disk) for each card that has an installed owner: a few tens of milliseconds per card, fine for `Get-BloatInfo`. For the whole scan (PR 030) that is cards × rows, the same order as `Get-BkStartMethod` already costs per card; **PR 030 should index program files by row once per scan** (added to its outline entry). Bundled: one pass over installed programs (~200). No caching here.

---

## Decisions made for you
| Decision | Why | Reverse at the epic test by |
|---|---|---|
| Indicators say how bad, never points (outline §1) | | |
| Signer vs CompanyName lives here (`Vendor.SignerMismatch`), not in PR 022 | one owner for the vendor rule; wave 2 stays parallel | |
| Vendor key: first word after dropping punctuation and legal words | "loose" as the outline asks; testable | another rule |
| Belt and braces finds the other entries by the installed program's folder | the scan has no signer per row; nothing new is read | asking for file details per row (PR 030 territory) |
| Winlogon Shell/Userinit changes are High; IFEO and AppInit Medium; ManyPlaces Low | Process Explorer legitimately sets an IFEO debugger; updaters use 3+ places | other severities |
| Disabled entries don't count as places | they don't start | |
| Bundled: 1-3 other publishers the same day, not the first install day | a new PC installs everything on day one | other numbers |

## 12. PR review

(empty until the PR is reviewed)

---

**Usage:**
