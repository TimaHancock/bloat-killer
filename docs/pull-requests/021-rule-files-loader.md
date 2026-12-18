# PR 021: rule files, the rule loader and the indicator shape

**Status:** 📝 Planned and self-reviewed (§11); not implemented yet
**Branch:** `pr/021-rule-files-loader`, merging into `epic/03-indicators-verdicts`
**Phase:** 3 (Epic 03), wave 1 with PR 020
**Depends on:** merged work only: `Get-BkFileText` (PR 009's adapter; the outline's "PR 017" is a slip; contract: text, `$null` when missing, throws when unreadable) and `ConvertTo-BkExpandedPath`, `ConvertTo-BkTextOrNull` (helpers). Nothing from PR 020.
**Parallel wave:** implemented in its own worktree at the same time as PR 020. The two PRs share **no code or test file**: 020 touches only the task collector, its test and its fixture; this PR adds new files and changes one line of `tests/Unit/Module.Tests.ps1`. Only the release chores overlap, and the main session applies those at merge.
**Goal:** the three rule files PLAN §3 names, with starter entries; one loader that checks them and turns them into one object; the one indicator shape; and the made-up rules and context every wave-2 test builds on. Wave 2 (PRs 022-026) is planned against what this PR merges, so its names and shapes are fixed here.

> **Read-only.** Nothing here reads your computer: the loader reads three files that ship with the module. The starter entries are general knowledge from PLAN §6's categories, nothing from your machine. The AI runs only mocked tests and reads the repo's own files.

---

## 1. Pieces

| Piece | Kind | Contract |
|---|---|---|
| `Data/known-bloat.json` | rule file, new | §2.1 |
| `Data/protected.json` | rule file, new | §2.2 |
| `Data/lolbins.json` | rule file, new | §2.3 |
| `Get-BkRuleSet` | Engine, new | Reads the three files from the module's `Data` folder (never the current folder) through `Get-BkFileText`, once each per call; checks every entry (§3); returns one `BloatKiller.RuleSet` (§2.4). A bad file or entry throws one message naming the file and the entry, and nothing is returned. No caching: PR 027's context reads it once per command |
| `ConvertTo-BkIndicator -Id -Category -Severity -Reason [-Detail]` | Helper, new | The one indicator shape, `BloatKiller.Indicator` (§2.5). Checks its inputs; every family in wave 2 builds its results with it |
| `tests/Shared/New-BkFakeRuleSet.ps1` | test helper, new | `New-BkFakeRuleSet [-KnownBloat] [-HelperNamePatterns] [-Protected] [-CoreProcesses] [-Lolbins]`: a made-up `BloatKiller.RuleSet` of the same shape as `Get-BkRuleSet`'s. Each parameter replaces that list; entries are given as hashtables with only the fields the test needs, the rest filled with defaults. Defaults (§2.6) are made-up names only |
| `tests/Shared/New-BkFakeContext.ps1` | test helper, new | `New-BkFakeContext [-Rules] [-Scan] [-InstalledPrograms] [-Detections] [-Now]`: a made-up `BloatKiller.IndicatorContext` (§2.6). Dot-source after `New-BkFakeRuleSet.ps1` |

Names settled here (the outline left the helper's name to the plan): `ConvertTo-BkIndicator` stays. It turns parameters into the shape, `ConvertTo` is an approved verb already used by the module's shape helpers (`ConvertTo-BkTextOrNull`), and `New-` would trip the linter's "changes the system" rule (as in PR 016).

## 2. Shapes

All rule files: one JSON object at the top (never a bare array: PowerShell 5.1's `ConvertFrom-Json` handles a top-level array differently), UTF-8, ASCII only as shipped. No comments (5.1 can't read them); an entry may carry a `_note` text, which the loader ignores.

**Match keys** (known-bloat and protected): each is a list of wildcard patterns (`-like`, case-insensitive). Within an entry the keys are **alternatives**: one key matching is enough to name the item (PR 026 says which key matched and ranks service name above company). Keys:

| Key | Compared with (by PR 026) |
|---|---|
| `ServiceName` | a service's name |
| `TaskPath` | a task's full name (`\Folder\Name`) |
| `FileName` | the file name of what runs (`spotify.exe`) |
| `Signer` | the signer's subject name |
| `Company` | the file's CompanyName |
| `Product` | the file's ProductName |

### 2.1 `known-bloat.json`
```json
{
  "HelperNamePatterns": [ "*updater*.exe", "*update*.exe", "*helper*.exe", "*agent*.exe", "*tray*.exe", "*notifier*.exe" ],
  "Entries": [
    {
      "Id": "adobe-acrobat-update-service",
      "Category": "Bloat",
      "Match": { "ServiceName": [ "AdobeARMservice" ], "FileName": [ "armsvc.exe" ] },
      "Description": "Keeps Adobe Acrobat and Reader up to date; runs all the time as a service.",
      "SafeToDisable": true,
      "Action": "Set the service to Manual. Acrobat still checks for updates when it starts.",
      "Notes": null
    }
  ]
}
```
- `Category`: `Bloat` or `Pup`. `SafeToDisable`: true/false. `Action`: plain English shown on the card (Phase 4 decides what it can do automatically). `Notes`: optional.
- **Starter entries, from PLAN §6 only** (general names, nothing from your machine): Adobe/Acrobat update service; Java update scheduler; Apple Software Update; the logon-launch parts of Google/Edge/Firefox updaters, **not** their scheduled update tasks (PLAN §6: keep those); Spotify, Steam, Discord, consumer Skype, iTunes helper, Xbox Game Bar, Phone Link at logon; Xbox services, Retail Demo, Fax, Maps broker. OEM suites and PUPs as **generic** patterns only (product names like `*driver updater*`, `*pc optimizer*`, `*toolbar*`, `*coupon*`): no real vendor is named as a PUP. About 20 entries; the Epic 03 handoff lists every one for you to strike (Q4).

### 2.2 `protected.json`
```json
{
  "Entries": [
    {
      "Id": "microsoft-defender",
      "Description": "Microsoft Defender Antivirus and Defender for Endpoint.",
      "Match": { "ServiceName": [ "WinDefend", "WdNisSvc", "Sense" ], "FileName": [ "MsMpEng.exe", "NisSrv.exe", "MsSense.exe" ] },
      "Proof": { "Signer": [ "Microsoft Windows*", "Microsoft Corporation" ], "Folder": [ "%ProgramData%\\Microsoft\\Windows Defender\\Platform\\*", "%ProgramFiles%\\Windows Defender*" ] }
    }
  ],
  "CoreProcesses": [
    { "Name": "svchost.exe", "Folders": [ "%SystemRoot%\\System32", "%SystemRoot%\\SysWOW64" ] },
    { "Name": "explorer.exe", "Folders": [ "%SystemRoot%" ] }
  ]
}
```
- `Match` keys: `ServiceName`, `TaskPath`, `FileName`, `Product` only. `Signer` and `Company` are proof, not names: an entry that "matches" by signer alone would protect anything that vendor signs.
- `Proof`: `Signer` and/or `Folder`, at least one non-empty. **Every kind listed must hold** (signer *and* folder when both are listed): a signed Defender binary copied to `%Temp%` is not protected. Folders are wildcard patterns; `%VARIABLES%` are expanded by the loader (§3), once.
- **Starter entries** (PLAN §6): Microsoft Defender; Windows Firewall; BitLocker and TPM services; Windows Update core (`wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`, `TrustedInstaller`); Intune management extension; SCCM client (`CcmExec`); Workspace ONE; and well-known EDR/AV and VPN clients by service and file name with their vendor signer as proof. You add your company's own agents locally (PLAN §6).
- `CoreProcesses`: `smss.exe`, `csrss.exe`, `wininit.exe`, `winlogon.exe`, `services.exe`, `lsass.exe`, `lsaiso.exe`, `svchost.exe`, `explorer.exe`, `taskhostw.exe`, `sihost.exe`, `dwm.exe`, `fontdrvhost.exe`, `spoolsv.exe`, `RuntimeBroker.exe`, each with its expected folders. `System` and `Registry` have no file and aren't listed. PR 023 checks names against this list; PR 026 treats each as protected with its folders as proof, so the core names are written once.

### 2.3 `lolbins.json`
```json
{
  "Entries": [
    { "Id": "powershell-encoded", "Binary": [ "powershell.exe", "pwsh.exe" ],
      "ArgumentPattern": "(^|\\s)[-/](ec|e|en|enc|enco|encod|encode|encoded|encodedc|encodedco|encodedcom|encodedcomm|encodedcomma|encodedcomman|encodedcommand)(\\s|:|$)",
      "Reason": "PowerShell running an encoded (hidden) command." }
  ]
}
```
- `Binary`: file names. `ArgumentPattern`: a .NET regular expression, matched ignoring case against the arguments. `Reason`: plain English for the card.
- **Starter entries** (PLAN §4.3): `powershell`/`pwsh` with `-enc` and its abbreviations; `mshta` with `http(s):`; `rundll32` with `javascript:` or a DLL under Temp, AppData or `Users\Public`; `regsvr32` with `/i:http` or `scrobj.dll`; `certutil` with `-urlcache`; `wscript`/`cscript` running a script from a Temp folder. PR 023 owns the tests that prove each pattern on real-shaped command lines and may tighten them; this PR proves only that each compiles.

### 2.4 `BloatKiller.RuleSet` (what `Get-BkRuleSet` returns)
| Property | Holds |
|---|---|
| `KnownBloat` | `BloatKiller.KnownBloatRule[]`: `Id; Category; Match; Description; SafeToDisable; Action; Notes` |
| `HelperNamePatterns` | `string[]` |
| `Protected` | `BloatKiller.ProtectedRule[]`: `Id; Description; Match; Signer; Folder` (`Signer`, `Folder`: `string[]`, empty when not listed; folders expanded) |
| `CoreProcesses` | `BloatKiller.CoreProcess[]`: `Name; Folders` (expanded) |
| `Lolbins` | `BloatKiller.LolbinRule[]`: `Id; Binary; ArgumentPattern; Reason`; `ArgumentPattern` is a ready `[regex]` (IgnoreCase, CultureInvariant) |

`Match` is always an object with **all six keys**, each a `string[]` (empty when the file didn't list it), so consumers can read any key under strict mode without checking it exists. The JSON is parsed into these shapes at the boundary; nothing downstream sees the raw JSON.

### 2.5 `BloatKiller.Indicator` (what `ConvertTo-BkIndicator` returns)
| Property | Rule |
|---|---|
| `Id` | `<Family>.<Name>`, PascalCase parts (`Location.Temp`, `Masquerade.NearMiss`): PR 027 can group by family, PR 029 checks reasons by `Id` |
| `Category` | `Malicious`, `Pup` or `Bloat`; given in any case, returned in this spelling |
| `Severity` | `Low`, `Medium` or `High`; same |
| `Reason` | plain English for the card, trimmed, not empty. May hold paths: redaction happens when the card is rendered (PR 017), not here |
| `Detail` | optional text (blank becomes `$null`) |

**"Not checked" is not an indicator.** A family whose input is missing returns nothing (outline §1); PR 027's engine lists the unchecked parts from the card itself, in one place rather than five.

### 2.6 `BloatKiller.IndicatorContext` and the fakes
| Property | Holds | `New-BkFakeContext` default |
|---|---|---|
| `Rules` | `BloatKiller.RuleSet` | `New-BkFakeRuleSet` |
| `Scan` | `BloatKiller.ScanResult` (PR 006) | an empty scan: every category requested, every list empty, `IsElevated` true |
| `InstalledPrograms` | `BloatKiller.InstalledProgram[]` (PR 012) | empty |
| `Detections` | Defender's detections (element shape: PR 026); **`$null` means not read** (not checked), empty means none | `$null` |
| `Now` | `[datetime]`: the time indicators compare against, never `Get-Date` inside a family | 2026-01-15 10:00 (fixed) |

The real context is built by PR 027 (`Get-BkIndicatorContext`), which must return this shape; its plan adds the matching contract test.

`New-BkFakeRuleSet` defaults: one known-bloat entry (`fake-vendor-updater`, `FakeVendor Update Service`), the six helper patterns, one protected entry (`fake-shield-av`, file `fakeshield.exe`, signer `FakeShield Security Ltd`), the core processes `smss.exe`, `lsass.exe`, `svchost.exe`, `explorer.exe` with literal `C:\Windows...` folders, one LOLBin entry (`fake-encoded`, `powershell.exe`, `-enc`).

## 3. What the loader checks (a boundary: the files can be edited by you)

Checks stop at the first problem and throw `Rule file '<file>', entry '<Id or #n>': <problem>`.

| Problem | Message names |
|---|---|
| File missing (`Get-BkFileText` returns `$null`) | the full path |
| File unreadable | the path and Windows' reason (the adapter's error) |
| Text holds U+FFFD (a file saved as ANSI and read as UTF-8) | the file, with "save it as UTF-8" |
| Not valid JSON, or empty | the file and the parser's message |
| No `Entries` list (and for known-bloat, no `HelperNamePatterns`) | the file and the missing property |
| Missing or blank required field | the entry and the field |
| `Category` not `Bloat`/`Pup`; `SafeToDisable` not true/false | the entry and the value |
| No match key with a pattern; an unknown match key (a typo like `FileNames` would otherwise match nothing, silently) | the entry and the key |
| Protected entry with no `Signer` and no `Folder` proof | the entry ("a protected entry needs a signer or folder, so a copy elsewhere isn't protected") |
| Bad wildcard (`[abc`) | the entry and the pattern |
| Bad regex | the entry and the regex error |
| Duplicate `Id` across all three files (ignoring case) | both files |
| `CoreProcesses` entry without `Name` or `Folders` | the entry |

Folders are expanded with `ConvertTo-BkExpandedPath` at load, so PRs 023 and 026 compare against ready paths and never expand themselves.

## 4. Files
| File | Change |
|---|---|
| `src/BloatKiller/Data/known-bloat.json` | new |
| `src/BloatKiller/Data/protected.json` | new |
| `src/BloatKiller/Data/lolbins.json` | new |
| `src/BloatKiller/Data/.gitkeep`, `src/BloatKiller/Private/Engine/.gitkeep` | deleted (both folders now hold files) |
| `src/BloatKiller/Private/Engine/Get-BkRuleSet.ps1` | new |
| `tests/Unit/Private/Engine/Get-BkRuleSet.Tests.ps1` | new (new folder) |
| `src/BloatKiller/Private/Helpers/ConvertTo-BkIndicator.ps1` | new |
| `tests/Unit/Private/Helpers/ConvertTo-BkIndicator.Tests.ps1` | new |
| `tests/Shared/New-BkFakeRuleSet.ps1` | new |
| `tests/Shared/New-BkFakeContext.ps1` | new |
| `tests/Unit/Module.Tests.ps1` | the ASCII check also covers `*.json` under `src` (one word in `-Include`) |

10 changed files (3 data, 4 tests or test helpers), 2 deleted placeholders, 2 new functions.

## 5. Out of scope
- Matching an item against the rules (PR 026), the indicator families (022-026), the context builder and engine (027).
- `user-overrides.json` (Phase 6, PLAN scope).
- Caching the rule set across commands: PR 027 reads it once per command; a user editing `protected.json` sees the change on the next command.
- An enum for `Action` (Phase 4 decides what it can automate).
- CSV export (outline §4).

## 6. Tests, written first

Steps, in order:
1. `ConvertTo-BkIndicator` tests, then the function.
2. `Get-BkRuleSet` tests against made-up file text (`Get-BkFileText` mocked per path), one failing case per row of §3, then the function.
3. The three rule files; the test "the shipped files load" goes green; the `Module.Tests.ps1` JSON line.
4. The two fakes; the contract test goes green.

| Area | Checks |
|---|---|
| `ConvertTo-BkIndicator` | the five properties in order and the type name; `Category`/`Severity` outside their sets refused; `high` returned as `High`; `Id` without a family part (`Temp`) or with spaces refused; blank `Reason` refused, `Reason` trimmed; blank `Detail` is `$null` |
| `Get-BkRuleSet`, paths (`Get-BkFileText` mocked) | reads exactly the three files, each once, from `<ModuleBase>\Data\`, also when the current folder is elsewhere (`Push-Location TestDrive:`) |
| `Get-BkRuleSet`, each §3 row | the throw names the file and the entry (or the path); for "unreadable", the adapter's error text is kept |
| `Get-BkRuleSet`, shapes | `Match` has all six keys, missing ones empty; a single pattern given as a string becomes a one-item list; `Proof` lists land in `Signer`/`Folder`; `%BK_TEST_ROOT%` in a folder is expanded (variable set by the test); `ArgumentPattern` is a `[regex]` that ignores case; `Notes` and `_note` optional; empty `Entries` allowed |
| Shipped files (the repo's own files, read for real: no system access) | they load without error; every protected entry has proof; every `Category` valid; `HelperNamePatterns` not empty; `CoreProcesses` includes `svchost.exe` with `System32` and `SysWOW64` and `lsass.exe`; no known-bloat entry matches a scheduled update task path of a browser (PLAN §6 keeps those) |
| ASCII | `Module.Tests.ps1` now covers the three JSON files |
| Fake contract | `New-BkFakeRuleSet`'s object has the same property names, at every level (rule set, each rule kind, `Match`), as `Get-BkRuleSet`'s on the shipped files; its `ArgumentPattern` is a `[regex]` too. `New-BkFakeContext` has the five properties of §2.6 with their defaults |

### Edge cases and the mutations the gate-runner should try
| Edge case | Mutation (each must fail a test) |
|---|---|
| Missing file gives a clear error | treat `$null` text as an empty rule file |
| Invalid JSON | drop the try/catch around `ConvertFrom-Json` (message no longer names the file) |
| Entry without a match key | skip the "at least one key" check |
| Unknown match key | skip the unknown-key check |
| Protected entry needs proof | skip the proof check |
| Bad wildcard | skip the wildcard check |
| Bad regex | skip the regex check |
| Duplicate `Id` | check duplicates within a file only (a duplicate across files must still fail) |
| Duplicate `Id` ignoring case | compare `Id` case-sensitively |
| ANSI-saved file | skip the U+FFFD check |
| Module folder, not the current folder | build the path from `(Get-Location)` |
| Folders expanded once | return folders as written |
| `Match` always has six keys | leave absent keys out |
| Indicator `Category`/`Severity` | remove a `ValidateSet`; return the input casing |
| Indicator `Id` shape | loosen the `Id` pattern to "not empty" |
| Fake shape in step with the real one | add a property to the real `KnownBloatRule` only |

## 7. Release chores (main session, at merge)
- `BloatKiller.psd1`: minor version (0.16.0, or the next minor after PR 020's patch). No export change; no `FileList` in the manifest, so the data files need no entry.
- `CHANGELOG.md`: "Rule files (`Data\known-bloat.json`, `protected.json`, `lolbins.json`) with starter entries, and the loader that checks them. Nothing uses them yet (Epic 03 PRs 022-027)."
- `README.md`: a short "Rule files" note: where they are, that you add your company's agents to `protected.json` with a signer or folder as proof, and that a bad entry stops the command with a message naming it.
- `PLAN.md`: nothing (Q4's default is recorded in the outline; the handoff lists the starter entries).

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Scope challenge
- **Already exists:** `Get-BkFileText` reads a file and tells missing from unreadable; `ConvertTo-BkExpandedPath` expands folders; `ConvertTo-BkTextOrNull` blanks. Nothing reads JSON rules yet; PowerShell's `ConvertFrom-Json` and `[WildcardPattern]`/`[regex]` do the parsing and checking.
- **Minimum:** the outline's list. Wave 2's five PRs need the rule shapes, the indicator shape and the fakes to exist before they start, so none of these can move to a later PR without making wave 2 serial.
- **Size:** 10 files and 2 new functions, past the 8-file line. Three are data and four are tests or test helpers; the code is two functions. A split (rule files and loader now, indicator shape and fakes in a second PR) would add a serial step before wave 2 for no reduction in work. **Kept as one PR** (scope decision recorded, as the workflow allows).
- **Distribution:** the data files ship inside the module folder; there is no `FileList`, so nothing else to register.

### 1. Architecture
New boundary: the rule files (you can edit them) and the loader every indicator depends on. Two shapes:

| | A (plan): one loader, typed rule set | B: each family reads the JSON it needs |
|---|---|---|
| Interface | `Get-BkRuleSet` (no parameters) returns one object with five typed lists | `Get-Content ... | ConvertFrom-Json` in five places, each with its own checks |
| Checks | once, at the boundary; a bad entry stops every command with one message | five partial checks, or none; a bad entry fails somewhere downstream |
| Defaults for missing keys, folder expansion, regex compile | once | five times |

```
B, sketched (not implemented):
  Get-BkMasqueradeIndicator -Card -RulePath <string>   # reads protected.json itself
  Get-BkLolbinIndicator     -Card -RulePath <string>   # reads lolbins.json itself
```
**Pick: A.** It hides the file format, the validation, the defaults and the expansion behind one call with no parameters; B spreads all four across five PRs built in parallel, which is exactly the leakage wave 2 can't coordinate.

**Red flags:**
- *Information leakage:* folder expansion and match-key defaults could each have landed in PRs 023 and 026. Fixed in the plan: the loader expands and fills them (§2.4, §3).
- *Hand-synced list:* (1) the core process names would be in `CoreProcesses` and again as protected entries. Fixed: written once; PR 026 derives protected-ness from `CoreProcesses`. (2) The fake rule set copies the real shape. Fixed: a contract test fails when they disagree. (3) The match-key names are in the loader's check and in PR 026's matcher: the loader's list is the reference and PR 026's plan must read the keys from `Match`'s properties, not list them again (noted for 026).
- *Two ways to do one task:* building an indicator by hand vs `ConvertTo-BkIndicator`. Wave-2 plans must use the helper; the PR 027 engine can check the type name.
- *Shallow module:* `ConvertTo-BkIndicator` is thin, but it owns the only copy of the shape's rules (sets, `Id` form, casing); without it five PRs would each spell the shape.
- *Temporal decomposition:* `Get-BkRuleSet` reads, checks and shapes in one function (one owner of the rule format), not three.
- Pass-through, split ownership, importable internals: none (everything is private; the module exports only `Public\`).

**Security:** the protected list is what stops Phase 4 acting on security tools. The worst failure is a protected entry that matches the wrong thing, or a malicious copy that inherits protection. Handled: name *and* proof, every listed proof kind required, signer and company not allowed as names, and the loader refuses a protected entry without proof. A protected entry that matches *too little* (a real agent not listed) falls through to the other verdicts, and Phase 4's protected check is still per item; you add your agents locally.

**Realistic failure:** you edit `protected.json` in Notepad, save it as ANSI with a vendor name like `Société`, or leave a trailing comma. Handled: U+FFFD and invalid JSON each stop with a message naming the file; nothing runs on a half-read rule set.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| High | protected entries that "match" by signer alone would protect anything that vendor signs | `Signer`/`Company` not allowed as protected match keys (§2.2) |
| Medium | proof semantics ambiguous when both signer and folder are listed | every listed kind must hold (§2.2); decision recorded |
| Medium | consumers reading a missing match key under strict mode would throw | `Match` always has all six keys (§2.4) |
| Medium | JSON can't hold comments on 5.1; editors of the file need somewhere to explain an entry | `_note` allowed and ignored |
| Medium | a typo'd match key silently matches nothing | unknown keys refused |
| Low | duplicate `Id`s across files would make a reason's entry ambiguous | unique across all three files, ignoring case |
| Low | starter PUP entries naming real vendors would be a claim the tool can't back | generic product patterns only (§2.1) |
| Low | duplicated code: none; reuses `Get-BkFileText`, `ConvertTo-BkExpandedPath`, `ConvertTo-BkTextOrNull` | none |

Error handling: one throw per problem with file and entry; the adapter's own error is kept for unreadable files; no empty `catch`.

### 3. Tests
Every §3 check has a failing test and a mutation; every shape rule in §2.4-2.6 has a test. The shipped files are tested for real (they are repo files, not the system), so a bad starter entry fails the suite, not your first command. The contract test is what keeps wave 2's fake rule set honest. Expected messages are checked by the file and entry they name, not full wording.

### 4. Performance
Three small files (tens of entries, a few KB), read once per command; about 100 wildcard and regex compilations at load, microseconds each. No caching needed (§5). Matching cost belongs to PR 026.

---

## Decisions made for you
| Decision | Why | Reverse at the epic test by |
|---|---|---|
| `ConvertTo-BkIndicator` is the helper's name, in `Private/Helpers` | approved verb, matches existing shape helpers; `New-` trips the linter | naming another |
| Match keys are alternatives within an entry | simple to write and to read; PR 026 ranks the key that matched | asking for "all keys must match" |
| Protected proof: every listed kind must hold; signer and company can't be names | a signed copy in the wrong folder must not be protected | asking for "signer or folder" |
| `Action` is plain text, not an enum | Phase 4 decides what it can automate | asking for an enum now |
| No rule caching across commands | an edited file takes effect on the next command | asking for a cache |
| Starter list: about 20 known-bloat entries, PUPs as generic patterns, no vendor named as a PUP | PLAN §6, Q4 default | striking entries at the handoff |
| Rule files ASCII as shipped; a file you save as UTF-8 with accents still loads; an ANSI-saved one is refused with a message | 5.1 rule and the Notepad case | |
| "Not checked" is derived by the engine (PR 027), not returned by families | one place, not five | |

## 12. PR review

- **Gates (first run):** 1051 tests on pwsh 7 and 5.1, lint clean, all 15 mutations caught. The gate-runner took 42 minutes: the 15 mutations ran three times (twice more only to get failing test names) and the shells ran one after another. The profile was changed afterwards (parallel gates, one in-process mutation script, pass/fail only).
- **standards-reviewer:** no hard violations. Judgement calls left: the entry-loop scaffold repeats four times in the loader; `CoreProcesses` errors named the same entry two ways; `ConvertTo-BkIndicator` has no caller until PR 022.
- **spec-reviewer:** nothing missing except that only the Google updater entry ships (Edge and Firefox cut: match keys cannot see arguments) - listed for the epic handoff. All five implementer deviations accepted.
- **code-review (medium):** two important and five nits, all fixed in e934be1 except the toolbar pattern (below): non-text list items are rejected; en dash, em dash and horizontal bar are accepted as parameter prefixes in `lolbins.json` (ASCII `\u` escapes); bare file names in every message; duplicate `CoreProcesses` names rejected; Id pattern ends in `\z`; a clear message when the module path is null. Left: the `*toolbar*`/`*coupon*` PUP patterns are broad (Q4 starter-list review).
- **Gates (after fixes):** 1066 tests on both shells, 6 new mutations all caught, lint clean on re-run (a PSScriptAnalyzer null-reference crash appeared once and also on the previous commit; it is intermittent, not the code). Gate time about 6 minutes.
- **blast-radius:** not needed; new files, plus one word in the ASCII check of `Module.Tests.ps1`.

---

**Usage:** implementer 114,874; implementer (fixes) 79,683; gate-runner 78,003 (first run, 42 min) and 61,673 (after fixes, about 6 min); standards-reviewer 57,270; spec-reviewer 67,547; planner 141,633 (shared with PR 020). Code-review ran in the main session (not metered here).
