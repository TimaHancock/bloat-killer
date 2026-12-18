# PR 027: `Get-BkIndicator` and the verdict engine

**Status:** 📝 Planned and self-reviewed (§11); not implemented yet
**Branch:** `pr/027-indicators-verdict-engine`, merging into `epic/03-indicators-verdicts`
**Phase:** 3 (Epic 03), serial step 3 (after wave 2)
**Depends on** (planned while wave 2 is being built: the main session runs a **plan sync** (grep) against each name below when PRs 022-026 merge, before this PR is implemented):
- PR 022 (plan, not merged): `Get-BkSignatureIndicator`, `Get-BkLocationIndicator`, `Get-BkFootprintIndicator`.
- PR 023 (plan, not merged): `Get-BkMasqueradeIndicator`, `Get-BkLolbinIndicator`.
- PR 024 (plan, not merged): `Get-BkParentIndicator`, `Get-BkNetworkIndicator`, `Get-BkIdleIndicator`.
- PR 025 (plan, not merged): `Get-BkPersistenceIndicator`, `Get-BkVendorIndicator`.
- PR 026 (plan, not merged): `Get-BkDefenderIndicator`; `Get-BkKnowledgeEntry -Card -Rules` returning `$null` or `BloatKiller.KnowledgeEntry { List ('Protected'|'KnownBloat'); Id; Category ($null|'Bloat'|'Pup'); Description; SafeToDisable; Action; Notes; MatchedKey; MatchedValue; OtherMatches }`; `Get-BkThreatDetection` (no parameters) returning `BloatKiller.ThreatDetection[]` (empty array = none, kept as an array by `, [object[]]`) or `$null` (Defender can't be asked), never throwing.
- Wave 2's **family contract** (§1 of each plan): `Get-Bk<Family>Indicator -Card <psobject> -Context <psobject>`, both mandatory; returns zero or more `BloatKiller.Indicator`, at most one per `Id`, `Id` prefixed with the family name; a missing part gives nothing; an empty `Context.InstalledPrograms` means "owner list not read"; files in `Private/Enrich/Indicators/` named `Get-Bk<Family>Indicator.ps1`, and **no other file** in that folder.
- Indicator Ids used by this plan's tests and by PR 029 (from wave 2's §1 tables): `Signature.Unsigned`, `Masquerade.WrongFolder`, `Lolbin.KnownAbuse`, `Parent.OfficeShell`, `Idle.LogonIdle`, `Idle.HelperAlwaysRunning`, `Vendor.BeltAndBraces`, `Vendor.Bundled`, `Defender.Detected`. Their categories as planned: all `Malicious` except `Idle.*` and `Vendor.BeltAndBraces` (`Bloat`) and `Vendor.Bundled` (`Pup`).
- Merged: PR 021's `ConvertTo-BkIndicator` (`BloatKiller.Indicator { Id; Category; Severity; Reason; Detail }`), `Get-BkRuleSet` (no parameters, throws on a bad rule file), `BloatKiller.IndicatorContext { Rules; Scan; InstalledPrograms; Detections; Now }` (PR 021 §2.6) and `tests/Shared/New-BkFakeContext.ps1`, `New-BkFakeRuleSet.ps1`; the card (PR 016: `Kind`, `File` with `Exists`, `SignatureStatus`, `IsOSBinary`; `Origin`; `StartMethods.ViaHostProgram`; `Processes[]` with `Process`, `Lineage { Ancestors; ParentMissing }`, `Network`, `NetworkError`) and `tests/Shared/New-BkFakeCard.ps1`, `New-BkFakeScanItem.ps1`; `Get-BkInfoCard` (its notes code, §2.5); `BloatKiller.ScanResult { Categories; Errors }` (PR 006).

**Goal:** run every indicator family on a card, list what could not be checked, and turn the result into PLAN §4.2's verdict: category, score, reasons, summary and next step. This PR fixes the **verdict shape** (§2.4) that PRs 028-032 build on.

> **Read-only.** Nothing here reads your computer in the tests: the families, the knowledge base match, the rule loader and Defender's list are all replaced by fakes. When you run a command later (PR 028 on), the context builder reads the three rule files and Defender's existing detections (a list, no scan) once per command.

---

## 1. Pieces

| Piece | Kind | Contract |
|---|---|---|
| `Get-BkIndicatorContext -Scan -Program` | Engine, new | Builds the one `BloatKiller.IndicatorContext` per command (§2.1). Reads `Get-BkRuleSet` and `Get-BkThreatDetection` once each and `Get-Date` once; takes the installed programs from the caller, so they are **the same list the cards were built with** (outline candidate). A bad rule file throws (PR 021: it stops the command) |
| `Get-BkIndicator -Card -Context` | Enrich, new | Runs the 11 families in a fixed order, catching each family's failure; lists what wasn't checked. Returns `BloatKiller.IndicatorResult { Indicators; NotChecked }` (§2.2, §2.3) |
| `Get-BkVerdict -Card -Context` | Engine, new | Asks `Get-BkKnowledgeEntry` and `Get-BkIndicator`, then applies the rules of §2.4. Returns `BloatKiller.Verdict` (§2.4). Reads nothing beyond the card and context |
| `Get-BkMissingScanPart -Scan` | Helper, new | The scan's categories that weren't requested or failed: `string[]`, each once, in the order Process, Service, Startup, ScheduledTask, then error categories. Extracted from `Get-BkInfoCard`'s notes, which now call it (the second user is `Get-BkIndicator`; memory: extract on the repeat) |

**Names settled here (outline changes):**
- `Get-BkIndicator`, not PLAN §3's `Get-BkIndicators`: the linter's default rule `PSUseSingularNouns` fails a plural noun (a warning fails `Invoke-Lint.ps1`). Same precedent as PR 016's rename. It lives in `Private/Enrich/` (PLAN §3), **not** in `Private/Enrich/Indicators/`, so it is never mistaken for a family.
- The verdict's knowledge base entry is part of the verdict (`KnowledgeEntry`), so PR 028 fills the card's Knowledge base section from `$verdict.KnowledgeEntry` and doesn't call `Get-BkKnowledgeEntry` a second time (outline §2 PR 028's *Depends on* loses that function).

```
 caller (PR 028 Get-BloatInfo, PR 030 Invoke-BloatScan)
   │  $programs = Get-BkInstalledProgram          (once, already done today)
   │  $context  = Get-BkIndicatorContext -Scan $scan -Program $programs   (once)
   │  per item:  $card = Get-BkInfoCard ...;  $verdict = Get-BkVerdict -Card $card -Context $context
   ▼
 Get-BkVerdict ──► Get-BkKnowledgeEntry -Card -Rules $context.Rules   (PR 026)
        │     └──► Get-BkIndicator -Card -Context
        │               ├─ 11 × Get-Bk<Family>Indicator  (each in try/catch)
        │               └─ NotChecked: data gaps (card, context) + failed families
        ▼
   BloatKiller.Verdict { Category; Score; Summary; Reasons; NotChecked; NextStep; KnowledgeEntry }
```

## 2. Rules and shapes

Lines marked **(anchor)** are written verbatim: they are the gate-runner's mutation targets (§5, edge cases).

### 2.1 `Get-BkIndicatorContext`
```powershell
$rules = Get-BkRuleSet
$detections = Get-BkThreatDetection                                     # (anchor C1: never @(...): $null means "not read")
[pscustomobject]@{
    PSTypeName        = 'BloatKiller.IndicatorContext'
    Rules             = $rules
    Scan              = $Scan
    InstalledPrograms = $Program                                        # (anchor C2: the caller's list, not read again)
    Detections        = $detections
    Now               = Get-Date
}
```
- `-Scan` mandatory `[psobject]`; `-Program` mandatory `[AllowNull()] [AllowEmptyCollection()] [psobject[]]` (as `Get-BkInfoCard -Program`); `$null` becomes an empty array, which the families read as "owner list not read".
- Properties in this order, the same names as `New-BkFakeContext`'s (contract test, PR 021 §2.6).
- No `try` around `Get-BkRuleSet`: its message names the file and entry, and a command must not judge with half a rule set.

### 2.2 `Get-BkIndicator`
```powershell
$families = @('Signature', 'Location', 'Footprint', 'Masquerade', 'Lolbin', 'Parent', 'Network', 'Idle', 'Persistence', 'Vendor', 'Defender')    # (anchor N1)
foreach ($family in $families) {
    try {
        $indicators += @(& "Get-Bk$($family)Indicator" -Card $Card -Context $Context)    # (anchor N2)
    } catch {
        $failed += New-NotChecked "Failed.$family" "The $family check failed: $($_.Exception.Message)"    # (anchor N3)
    }
}
```
- A family that throws loses only its own results (all or nothing per family) and is listed as `Failed.<Family>`; the other families still run. Nothing is written to the error stream (the reason is on the card).
- Order of `Indicators`: family order above, then each family's own order. No re-checking of the family contract (type name, one per `Id`): inside the module the families are trusted; their own tests prove the contract.
- The list is explicit (order is fixed, no runtime file discovery); a test fails when the `Indicators` folder and the list disagree (§5).
- `New-NotChecked` is a local scriptblock, not a function (one user).

### 2.3 `BloatKiller.NotChecked` and the "not checked" rules
`BloatKiller.NotChecked { Part; Reason }`. `Part` is one of the fixed values below; `Reason` is plain English for the card. Listed in this order, data gaps first, then failed families in family order:

| Part | When | Reason |
|---|---|---|
| `Data.File` | `Card.File` is `$null`, or `File.Exists -ne $true` | `ViaHostProgram`: "It runs through a host program, so its own file wasn't checked (signature, version details, age)." Otherwise: "Its program file wasn't found or couldn't be read, so signature, version details and age weren't checked." |
| `Data.Signature` | the file exists but `SignatureStatus` is `$null` | "Its signature couldn't be read." |
| `Data.InstalledPrograms` | `Context.InstalledPrograms` is empty | "The list of installed programs couldn't be read, so checks that need 'no installed owner' were skipped." |
| `Data.Network` | at least one running copy, and no copy has `Network` | the first copy's `NetworkError` when set, else "Its network activity wasn't read." |
| `Data.Parent` | at least one running copy, and no copy has a known parent (`Lineage` `$null` or no `Ancestors`) | "Its parent process had exited or wasn't read, so the odd-parent checks were skipped." |
| `Data.Defender` | `Context.Detections` is `$null` (an empty list is a normal answer) | "Microsoft Defender's detections couldn't be read (Defender off, removed or replaced by another antivirus)." |
| `Data.Scan` | `Get-BkMissingScanPart -Scan $Context.Scan` returns anything | "The scan has no <parts>, so the checks across the scan (start places, belt and braces) may be incomplete." |
| `Failed.<Family>` | that family threw | "The <Family> check failed: <message>" |

```powershell
if ($null -eq $Card.File -or $Card.File.Exists -ne $true) {                                    # (anchor N4)
if (@($Context.InstalledPrograms).Count -eq 0) {                                              # (anchor N5)
$copies = @($Card.Processes | Where-Object { $null -ne $_ })
if ($copies.Count -gt 0 -and @($copies | Where-Object { $null -ne $_.Network }).Count -eq 0) {    # (anchor N6)
$withParent = @($copies | Where-Object { $null -ne $_.Lineage -and @($_.Lineage.Ancestors).Count -gt 0 })    # (anchor N7)
if ($null -eq $Context.Detections) {                                                          # (anchor N8)
```
An item that isn't running has no network or parent gap: nothing ran, so nothing was missed. Not running as administrator has no entry of its own: its effects show up as the gaps above (no path, so `Data.File`), and the card's notes already say it.

### 2.4 `Get-BkVerdict` and `BloatKiller.Verdict` (the shape PRs 028-032 depend on)

| Property | Type | Holds |
|---|---|---|
| `Category` | string | exactly one of `Protected`, `Necessary`, `Bloat`, `Pup`, `Suspicious`, `Unknown` (PLAN §4.2; display labels such as "PUP" or "Suspicious / possibly malicious" are PR 028's) |
| `Score` | int | the points of **all** reasons added up (Low 1, Medium 2, High 4); 0 when nothing was found. "How much the checks found against it", whatever the category |
| `Summary` | string | one sentence: why this category (below) |
| `Reasons` | `BloatKiller.Indicator[]` | every indicator, sorted most serious first: category (Malicious, Pup, Bloat), then severity (High, Medium, Low), then family order. Empty array when none. PR 029 checks them by `Id` |
| `NotChecked` | `BloatKiller.NotChecked[]` | §2.3; empty array when everything was checked |
| `NextStep` | string | per category (below) |
| `KnowledgeEntry` | `BloatKiller.KnowledgeEntry` or `$null` | the entry `Get-BkKnowledgeEntry` returned (PR 026 §2.2); the card's Knowledge base section |

Type name `BloatKiller.Verdict`; properties in this order. `Reasons` and `NotChecked` are always arrays, never `$null`.

**Category rules, first match wins:**
```powershell
$points = @{ Low = 1; Medium = 2; High = 4 }                                                  # (anchor P1)
$suspiciousPoints = 4                                                                          # (anchor P2)
$malicious = @($indicators | Where-Object { $_.Category -eq 'Malicious' })
$bloatSigns = @($indicators | Where-Object { $_.Category -eq 'Bloat' })
$maliciousPoints = [int](($malicious | ForEach-Object { $points[$_.Severity] } | Measure-Object -Sum).Sum)
$failed = @($notChecked | Where-Object { $_.Part -like 'Failed.*' })
$signedValid = $null -ne $Card.File -and $Card.File.SignatureStatus -eq 'Valid'
$category = if ($null -ne $entry -and $entry.List -eq 'Protected') { 'Protected' }                                        # (anchor P3)
elseif ($maliciousPoints -ge $suspiciousPoints) { 'Suspicious' }                                                          # (anchor P4)
elseif ($null -ne $entry -and $entry.Category -eq 'Pup') { 'Pup' }                                                        # (anchor P5)
elseif ($null -ne $entry -and $entry.Category -eq 'Bloat') { 'Bloat' }
elseif ($bloatSigns.Count -gt 0 -and $signedValid -and $malicious.Count -eq 0) { 'Bloat' }                               # (anchor P6)
elseif ($signedValid -and ($null -ne $Card.Origin -or $Card.File.IsOSBinary -eq $true) -and $indicators.Count -eq 0 -and $failed.Count -eq 0) { 'Necessary' }    # (anchor P7)
else { 'Unknown' }
```
(Layout per the linter: the `if`/`elseif` chain may be split over lines; the anchored conditions stay verbatim.)

| # | Category | Rule | Why |
|---|---|---|---|
| 1 | Protected | the knowledge entry is from the protected list (PR 026 already required name **and** proof) | PLAN §0 "protected always wins", whatever the score |
| 2 | Suspicious | malicious points ≥ 4: one High, two Medium, or Medium + two Low... | any High malicious sign is Suspicious, never Bloat (outline); two medium signs together (unsigned *and* in Temp) are too |
| 3 | Pup | known-bloat entry with `Category` `Pup` | listed; malicious signs below the line don't stop it (they are in the reasons) |
| 4 | Bloat | known-bloat entry with `Category` `Bloat` | listed |
| 5 | Bloat | a Bloat sign (idle at logon, helper always running, belt and braces), a **valid signature** and **no** malicious sign | PLAN: "a legitimate program you don't need running all the time": legitimate needs the signature |
| 6 | Necessary | valid signature, an installed owner **or** a Windows file (`IsOSBinary`), **no indicator at all**, and no family failed | PLAN §4.2; "nothing against it" includes a Pup sign; a failed family means something wasn't checked |
| 7 | Unknown | anything else | not enough evidence: review by hand |

A Pup **sign** alone (`Vendor.Bundled`, Low, "may mean bundled") never makes an item Pup: installing two programs on the same day is common (decision below). It still blocks Necessary.

**Summary** (plain English; tests check it is not empty and, where an entry is named, that it holds the entry's `Description`):
| Category | Summary |
|---|---|
| Protected | "Protected: <entry Description>" |
| Suspicious | "<n> sign(s) of malicious software. The most serious: <first reason's Reason>" |
| Pup | "Listed as a potentially unwanted program: <entry Description>" |
| Bloat (entry) | "Listed as known bloat: <entry Description>" |
| Bloat (signs) | "A signed program that doesn't need to run all the time: <first Bloat reason's Reason>" |
| Necessary | "Validly signed, belongs to <Origin.Name, or 'Windows' for a Windows file>, and nothing was found against it." |
| Unknown | "Not enough evidence to judge it." plus " <n> part(s) weren't checked." when `NotChecked` isn't empty |

**NextStep** (exact text; PLAN §4.2's default actions):
| Category | NextStep |
|---|---|
| Protected | "None: security, management or core Windows parts can't be acted on." plus, when there is any malicious reason, " Signs against it were found; if you didn't expect them, export the card (Export-BloatInfoCard) for your security team." |
| Necessary | "None needed." |
| Bloat | "Suggest disabling it." plus " <entry Action>" when the entry has one |
| Pup | "Suggest disabling it and uninstalling the program it came with." plus " <entry Action>" when the entry has one |
| Suspicious | "Escalate: export the card (Export-BloatInfoCard) for your security team. Don't stop or delete it yourself; nothing is done automatically." |
| Unknown | "Review it by hand. It is never pre-selected." |

**Sorting** must be the same on 5.1 and 7: `Sort-Object -Stable` is 7-only, so each indicator's family-order index is the last sort key.
```powershell
$categoryRank = @{ Malicious = 0; Pup = 1; Bloat = 2 }                                        # (anchor P8)
```

Reasons, summary and next step may hold paths (indicator `Detail`, reasons): redaction happens when the card is rendered (PR 017, PR 028), not here.

### 2.5 `Get-BkMissingScanPart`
```powershell
$missing = @('Process', 'Service', 'Startup', 'ScheduledTask' | Where-Object { @($Scan.Categories) -notcontains $_ })
$missing += @($Scan.Errors | Where-Object { $null -ne $_ } | ForEach-Object { $_.Category })    # (anchor H1)
```
Returns the unique values (`Select-Object -Unique`), an empty array when nothing is missing. `Get-BkInfoCard`'s notes use it in place of their two lines; the note's wording and the card's tests are unchanged.

### 2.6 What PRs 028-032 may rely on
- **028:** `Get-BkIndicatorContext -Scan $Scan -Program $programs` once per `Get-BloatInfo` call (after `$programs` is read); `Get-BkVerdict -Card $card -Context $context` per card; card `Verdict` = the verdict object, card `KnowledgeBase` = `$verdict.KnowledgeEntry`. `Get-BkVerdict` throws only on a bug (families are caught): 028 catches per card and shows the reason.
- **029:** the categories, the `Id`s in `Reasons`, the `Part`s in `NotChecked`; the done-test cases map to rules 1-7 (masquerade, LOLBin, spawner → rule 2; protected → 1; PUP → 3; bloat → 4; clean → 6; unknown → 7).
- **030:** `Category`, `Score`, `Summary` for the row; one context per scan.
- **031:** `Category -eq 'Protected'` left out, `'Suspicious'` shown but never returned.
- **032:** grouping by `Category`; `Summary`, `Reasons`, `NextStep`.

## 3. Files

| File | Change |
|---|---|
| `src/BloatKiller/Private/Engine/Get-BkIndicatorContext.ps1` | new |
| `src/BloatKiller/Private/Enrich/Get-BkIndicator.ps1` | new |
| `src/BloatKiller/Private/Engine/Get-BkVerdict.ps1` | new |
| `src/BloatKiller/Private/Helpers/Get-BkMissingScanPart.ps1` | new |
| `src/BloatKiller/Private/Enrich/Get-BkInfoCard.ps1` | its notes call `Get-BkMissingScanPart` (two lines replaced by one) |
| `tests/Unit/Private/Engine/Get-BkIndicatorContext.Tests.ps1` | new |
| `tests/Unit/Private/Enrich/Get-BkIndicator.Tests.ps1` | new |
| `tests/Unit/Private/Engine/Get-BkVerdict.Tests.ps1` | new |
| `tests/Unit/Private/Helpers/Get-BkMissingScanPart.Tests.ps1` | new |

9 files (4 tests), 4 new private functions. `Get-BkInfoCard.Tests.ps1` is unchanged and is the safety net for the notes change. PR 028 also edits `Get-BkInfoCard.ps1` (a different part: the two placeholders); serial, so no conflict, and its plan sync sees this change.

## 4. Out of scope
- Wiring into any command (PR 028 for cards, PR 030 for the scan); rendering (PR 028).
- **An indicator for a protected name without its proof** (a signed `fakeshield.exe` copied to Temp; wave-2 candidate from PR 026 §4 and PR 023 §4). It needs `Get-BkKnowledgeEntry` to report unproven name matches, so the matching stays in one place; that is a change to PR 026's function after it merges. Deferred to a follow-up PR or the epic review. Meanwhile an *unsigned* copy in Temp is already Suspicious here (Unsigned Medium + Temp Medium = 4 points); a *signed* copy in Temp is Unknown, never Protected.
- `Test-BkPathUnder` (PR 024 §11): this PR adds no folder `StartsWith`, so there is still no third caller.
- Tuning points against real data: your epic test does that; the points are two constants (P1, P2).
- `user-overrides.json` (Phase 6).

## 5. Tests, written first

Steps, in order (each ends in a state the implementer checks):
1. Plan sync done (main session). `Get-BkMissingScanPart` tests, then the helper; switch `Get-BkInfoCard`'s notes to it; `Get-BkInfoCard.Tests.ps1` still green.
2. `Get-BkIndicatorContext` tests, then the function.
3. `Get-BkIndicator` tests, then the function.
4. `Get-BkVerdict` tests, then the function.
5. Both shells, linter.

All tests run through `InModuleScope BloatKiller`, with fakes only. **No real family, knowledge match, rule loader or Defender call runs**: `Get-BkThreatDetection`, `Get-BkRuleSet`, `Get-BkInstalledProgram` are mocked with a default that throws ("Test asked the system"), overridden per test. Cards come from `New-BkFakeCard`, with `File.IsOSBinary` added by `Add-Member -Force` in a local builder (the shared builder lacks it; PR 028 completes it). Indicators are built with the real `ConvertTo-BkIndicator`. Results are checked by `Category`, `Id`, `Part` and counts, never by reason wording (except the exact `NextStep` texts, which are the contract).

| Area | Checks |
|---|---|
| `Get-BkMissingScanPart` | all four categories, no errors → empty; `-Category Service` scan → `Process, Startup, ScheduledTask`; full scan with an error for `ScheduledTask` → `ScheduledTask`; missing and failed `Service` → `Service` once |
| `Get-BkIndicatorContext` | the five properties in the order and names of `New-BkFakeContext` (contract test: compare `PSObject.Properties.Name`), type name; `Get-BkRuleSet`, `Get-BkThreatDetection` and `Get-Date` each called once; `InstalledPrograms` is the very list given and `Get-BkInstalledProgram` is never called; `-Program $null` → empty array; `Get-BkThreatDetection` → `$null` gives `Detections` `$null`; → empty array gives an empty array (not `$null`); → two detections gives both; `Get-BkRuleSet` throwing → the same message is thrown, `Get-BkThreatDetection` not called |
| `Get-BkIndicator`, running the families (each family mocked) | each of the 11 called exactly once with the same card and context; results joined in family order; **every `Get-Bk*Indicator.ps1` file in `src/BloatKiller/Private/Enrich/Indicators/` is called** (the test lists the folder: a repo file listing, not the system) and the folder holds nothing else; a family throwing → its `Failed.<Family>` entry with the message, the other ten's indicators all present; two families throwing → two entries, in family order; a family returning nothing → no entry |
| `Get-BkIndicator`, not checked | default fake card with `InstalledPrograms` set and `Detections @()` → `NotChecked` empty; `File` `$null` with `ViaHostProgram` → `Data.File` (host wording); `Exists` `$false` → `Data.File`; `SignatureStatus` `$null` → `Data.Signature` only; `InstalledPrograms` empty → `Data.InstalledPrograms`; every copy's `Network` `$null` with a `NetworkError` → `Data.Network` with that error; one of two copies has `Network` → no gap; no running copies → neither `Data.Network` nor `Data.Parent`; all copies with no ancestors (`ParentMissing`) → `Data.Parent`; one copy with a parent → no gap; `Detections` `$null` → `Data.Defender`, `@()` → none; scan without `Service` → `Data.Scan` naming Service; order of parts as §2.3 |
| `Get-BkVerdict`, categories (`Get-BkIndicator` and `Get-BkKnowledgeEntry` mocked) | protected entry, no signs → Protected; **protected entry with `Lolbin.KnownAbuse` High → Protected**, NextStep has the "signs against it" sentence; one High malicious (`Masquerade.WrongFolder`) → Suspicious; two Medium malicious → Suspicious; one Medium → not Suspicious; Medium + two Low → Suspicious; one Medium + one Low → not; **known Bloat entry with a High malicious → Suspicious**; known Pup entry, no signs → Pup; known Pup entry with one Medium malicious → Pup; known Bloat entry → Bloat; `Idle.LogonIdle`, signed Valid, no entry → Bloat; same unsigned → Unknown; same with a Medium malicious → Unknown; signed Valid + `Origin` + no signs → Necessary; signed Valid + `IsOSBinary` + no `Origin` → Necessary; signed Valid, no owner, not OS → Unknown; Necessary-shaped card with `Vendor.Bundled` → Unknown (and never Pup); Necessary-shaped card with a `Failed.Vendor` entry → Unknown; Necessary-shaped card with `Data.Defender` only → still Necessary; `File` `$null` (host program), no signs → Unknown |
| `Get-BkVerdict`, shape | the seven properties in order and the type name; `Reasons` and `NotChecked` are arrays when empty (`-is [array]`, count 0); `KnowledgeEntry` is the mocked entry, or `$null`; `Get-BkKnowledgeEntry` called once with `-Rules` being `$Context.Rules` |
| `Get-BkVerdict`, score and reasons | no signs → 0; Low + Medium + High → 7; a Bloat Low and a Malicious Medium are both counted; reasons sorted: a Bloat Low given first and a Malicious High given last come out High first; Malicious Low before Pup High (category first); two Malicious Medium from two families keep family order (on both shells) |
| `Get-BkVerdict`, texts | each category's `NextStep` exactly as §2.4; Bloat with an entry `Action` appends it; Summary not empty, holds the entry `Description` for Protected, Pup and Bloat-by-entry; Unknown with two gaps mentions 2 |

### Edge cases and the mutations the gate-runner should try
Pass or fail per mutation only. Code under `src/BloatKiller/Private/`, tests under `tests/Unit/Private/`.

| # | Edge case | File | Exact text | Replacement | Caught by |
|---|---|---|---|---|---|
| 1 | Defender not readable is "not checked", not "none" | `Engine/Get-BkIndicatorContext.ps1` | `$detections = Get-BkThreatDetection` | `$detections = @(Get-BkThreatDetection)` | `Engine/Get-BkIndicatorContext.Tests.ps1` |
| 2 | Cards and context share one installed-program list | `Engine/Get-BkIndicatorContext.ps1` | `InstalledPrograms = $Program` | `InstalledPrograms = @(Get-BkInstalledProgram)` | `Engine/Get-BkIndicatorContext.Tests.ps1` |
| 3 | Every family runs | `Enrich/Get-BkIndicator.ps1` | `'Vendor', 'Defender')` | `'Vendor')` | `Enrich/Get-BkIndicator.Tests.ps1` (folder test) |
| 4 | One family failing doesn't lose the others | `Enrich/Get-BkIndicator.ps1` | `$failed += New-NotChecked "Failed.$family" "The $family check failed: $($_.Exception.Message)"` | `throw` | `Enrich/Get-BkIndicator.Tests.ps1` |
| 5 | A missing file on disk is a gap | `Enrich/Get-BkIndicator.ps1` | `if ($null -eq $Card.File -or $Card.File.Exists -ne $true) {` | `if ($null -eq $Card.File) {` | `Enrich/Get-BkIndicator.Tests.ps1` |
| 6 | Empty owner list is a gap | `Enrich/Get-BkIndicator.ps1` | `if (@($Context.InstalledPrograms).Count -eq 0) {` | `if ($null -eq $Context.InstalledPrograms) {` | `Enrich/Get-BkIndicator.Tests.ps1` |
| 7 | Not running: no network gap | `Enrich/Get-BkIndicator.ps1` | `if ($copies.Count -gt 0 -and @($copies` | `if (@($copies` | `Enrich/Get-BkIndicator.Tests.ps1` |
| 8 | Parent exited is a gap | `Enrich/Get-BkIndicator.ps1` | `$null -ne $_.Lineage -and @($_.Lineage.Ancestors).Count -gt 0` | `$null -ne $_.Lineage` | `Enrich/Get-BkIndicator.Tests.ps1` |
| 9 | No detections is an answer, not a gap | `Enrich/Get-BkIndicator.ps1` | `if ($null -eq $Context.Detections) {` | `if (@($Context.Detections).Count -eq 0) {` | `Enrich/Get-BkIndicator.Tests.ps1` |
| 10 | Failed scan parts count as missing | `Helpers/Get-BkMissingScanPart.ps1` | `$missing += @($Scan.Errors \| Where-Object { $null -ne $_ } \| ForEach-Object { $_.Category })` | deleted | `Helpers/Get-BkMissingScanPart.Tests.ps1` |
| 11 | One High malicious sign is Suspicious | `Engine/Get-BkVerdict.ps1` | `$points = @{ Low = 1; Medium = 2; High = 4 }` | `$points = @{ Low = 1; Medium = 2; High = 3 }` | `Engine/Get-BkVerdict.Tests.ps1` |
| 12 | Two medium signs are Suspicious | `Engine/Get-BkVerdict.ps1` | `$suspiciousPoints = 4` | `$suspiciousPoints = 5` | `Engine/Get-BkVerdict.Tests.ps1` |
| 13 | Protected beats any score | `Engine/Get-BkVerdict.ps1` | `$entry.List -eq 'Protected') { 'Protected' }` | `$entry.List -eq 'Protected' -and $maliciousPoints -lt $suspiciousPoints) { 'Protected' }` | `Engine/Get-BkVerdict.Tests.ps1` |
| 14 | Threshold is inclusive | `Engine/Get-BkVerdict.ps1` | `elseif ($maliciousPoints -ge $suspiciousPoints)` | `elseif ($maliciousPoints -gt $suspiciousPoints)` | `Engine/Get-BkVerdict.Tests.ps1` |
| 15 | Known PUP is Pup | `Engine/Get-BkVerdict.ps1` | `$entry.Category -eq 'Pup') { 'Pup' }` | `$entry.Category -eq 'Pup') { 'Bloat' }` | `Engine/Get-BkVerdict.Tests.ps1` |
| 16 | Bloat by signs needs a valid signature | `Engine/Get-BkVerdict.ps1` | `$bloatSigns.Count -gt 0 -and $signedValid -and $malicious.Count -eq 0` | `$bloatSigns.Count -gt 0 -and $malicious.Count -eq 0` | `Engine/Get-BkVerdict.Tests.ps1` |
| 17 | Necessary needs an owner or a Windows file | `Engine/Get-BkVerdict.ps1` | `($null -ne $Card.Origin -or $Card.File.IsOSBinary -eq $true)` | `$true` | `Engine/Get-BkVerdict.Tests.ps1` |
| 18 | Necessary needs nothing against it (a Pup sign too) | `Engine/Get-BkVerdict.ps1` | `-and $indicators.Count -eq 0 -and` | `-and $malicious.Count -eq 0 -and` | `Engine/Get-BkVerdict.Tests.ps1` |
| 19 | A failed family blocks Necessary | `Engine/Get-BkVerdict.ps1` | ` -and $failed.Count -eq 0) { 'Necessary' }` | `) { 'Necessary' }` | `Engine/Get-BkVerdict.Tests.ps1` |
| 20 | Reasons most serious first | `Engine/Get-BkVerdict.ps1` | `$categoryRank = @{ Malicious = 0; Pup = 1; Bloat = 2 }` | `$categoryRank = @{ Malicious = 3; Pup = 1; Bloat = 2 }` | `Engine/Get-BkVerdict.Tests.ps1` |

(In #10 the `\|` is a table escape: the exact text has plain `|`.)

## 6. Release chores (main session, at merge)
- `BloatKiller.psd1`: minor version (next after wave 2). No export change (private functions only).
- `CHANGELOG.md`: "The verdict engine: runs every indicator check on a card, lists what couldn't be checked, and gives a verdict (Protected, Necessary, Bloat, PUP, Suspicious or Unknown) with a score, reasons, a summary and the next step. Not used by any command yet (PRs 028, 030)."
- `README.md`: nothing yet (PR 028 shows the verdict).
- `PLAN.md`: §3's tree names `Get-BkIndicators`; change it to `Get-BkIndicator` (lint rule, §1). No scope change.

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Scope challenge
- **Already exists:** the 11 families and the knowledge match (wave 2, planned), the rule loader and context shape (PR 021), Defender's adapter (PR 026), the installed-program list already read once per `Get-BloatInfo` call (PR 016). The scan-gap logic exists in `Get-BkInfoCard`'s notes: reused through the new helper, not rewritten.
- **Minimum:** the outline's three functions. The helper is the only addition; it exists because the "which scan parts are missing" rule would otherwise be written twice (memory: extract on the repeat).
- **Size:** 9 files (4 tests), 4 new private functions: past the 8-file line by the helper and its test. The smaller arrangement (6 files: no helper, copy the two lines into `Get-BkIndicator`) trades one file pair for a hand-synced rule. **Kept at 9** (scope decision recorded, as the workflow allows Claude to make it). Splitting the context builder into its own PR would add a serial step before waves 3 and 4 for no saving.
- **Distribution:** none (private functions inside the module).

### 1. Architecture
New boundaries: the verdict shape (§2.4), which five later PRs read, and the one context per command.

| | A (plan): `Get-BkVerdict -Card -Context` does it all | B: `Get-BkVerdict -Indicators -KnowledgeEntry -NotChecked -File -Origin`, a pure scorer; each caller runs the families and the match |
|---|---|---|
| Interface callers see | one call per card, two inputs | three calls per card (indicators, match, verdict) and five inputs |
| "Not checked" | derived once, inside | each caller (028, 030) must remember to pass it, or the verdict looks cleaner than it is |
| Testing the rules | mock `Get-BkIndicator` and `Get-BkKnowledgeEntry` (two mocks) | direct |

```
B, sketched (not implemented):
  Get-BkVerdict -Indicators <Indicator[]> -KnowledgeEntry <KnowledgeEntry> -NotChecked <NotChecked[]> -File <FileInfo> -Origin <Origin>   # not implemented
  # PR 028: $run = Get-BkIndicator ...; $entry = Get-BkKnowledgeEntry ...; Get-BkVerdict @all
  # PR 030: the same three calls again
```
**Pick: A.** It hides the order of work, the gap rules, the points and the category rules behind one call with the two objects every caller already has; B is easier to unit-test but leaks the orchestration into two callers, and a caller forgetting `-NotChecked` is exactly the "missing looks clean" failure the outline forbids. The two mocks A needs are cheap.

**Red flags:**
- *Hand-synced list:* (1) the family list in `Get-BkIndicator` and the files in `Private/Enrich/Indicators/`. Fixed: a test lists the folder and fails when a family is missing from the list or the folder holds anything else. (2) the scan-gap rule in `Get-BkInfoCard` and here. Fixed: `Get-BkMissingScanPart`. (3) PR 029 and this plan both name Ids: PR 029 reads them from wave 2's merged code, this PR only from tests.
- *Two ways to do one task:* PR 028 could fetch the knowledge entry itself *and* get one inside the verdict. Fixed: the verdict carries `KnowledgeEntry`; outline §2 PR 028 told (Decisions).
- *Information leakage:* points and thresholds live only in `Get-BkVerdict` (outline §1: indicators say how bad, the engine says how many points). Category strings are a contract (§2.4), not re-derived.
- *Pass-through:* `Get-BkIndicatorContext` mostly gathers; it earns its place by owning "read once per command", the `$null`-means-not-read rule for Defender, and the one-list rule for installed programs (mutations 1, 2).
- *Shallow module:* `Get-BkMissingScanPart` is small but owns a rule two places use; without it the card note and the verdict could disagree.
- Temporal decomposition, split ownership, importable internals: none (private functions; one owner each for context, indicator run, verdict).

**Security:** the verdict decides, from Phase 4 on, what can be acted on. Worst failures: a malicious item called Bloat (acted on, evidence lost) or Protected (hidden). Handled: Suspicious is checked before every Bloat/Pup rule (mutations 11-14); Protected needs PR 026's proof, so a masquerade copy can't reach rule 1; Bloat by signs needs a valid signature; Necessary needs every family to have run. The opposite risk, a protected tool with a real compromise, keeps Protected (PLAN §0) but its next step tells you to escalate when signs exist.

**Realistic failure:** a PC with another antivirus and `Get-BloatInfo` run without admin rights. Defender: `Data.Defender`; process paths missing: `Data.File`, so nothing can be Necessary and most items come out Unknown with their gaps listed, never "clean". Second: one family hits a bug on an odd card (a field the fake never had): `Failed.<Family>`, the rest still judged, Necessary withheld.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| High | `Get-BkIndicators` fails the linter's singular-noun rule | named `Get-BkIndicator`; PLAN §3 tree updated at merge |
| High | wrapping `Get-BkThreatDetection` in `@()` would turn "not read" into "none" | anchor C1 and mutation 1 |
| High | `Sort-Object` isn't stable on 5.1 | family-order index as the last sort key; tested on both shells |
| Medium | a Pup sign alone (same-day installs) would label ordinary programs PUP | Pup needs the list entry; the sign blocks Necessary only (decision) |
| Medium | a family failure could leave a card looking Necessary | `Failed.*` blocks Necessary (mutation 19) |
| Medium | Defender missing would block Necessary on every PC with another antivirus | data gaps don't block Necessary; only failed families do (test) |
| Medium | `$card.Verdict.Verdict` reads badly | the property is `Category` |
| Low | knowledge-match failure | not caught: `Get-BkKnowledgeEntry` reads only the card and rules, so a throw is a bug; `Get-BkVerdict` lets it through and PR 028/030 catch per card |
| Low | strict mode and `File.IsOSBinary` on fake cards | tests add the field (real cards always have it, PR 011) |
| Low | duplicated code: the scan-gap lines | extracted (above); nothing else in `Private/Helpers` does these jobs |

Error handling: one `try`/`catch` per family, nothing swallowed (each failure becomes a listed gap with its message); no `try` around the rule loader on purpose.

### 3. Tests
Every rule row of §2.4, every gap row of §2.3 and every branch of the context builder has a test in §5 and the key ones a mutation (20). Expected categories come from PLAN §4.2 and the outline's edge cases, not from the code: in particular "protected beats any score", "any High malicious is Suspicious, never Bloat", "known PUP is PUP", "Necessary needs signature and owner and nothing against it", "not checked listed", "reasons most serious first". The folder test protects against a sixth wave adding a family nobody runs. The real families are not run here; PR 029 runs them end to end on the done-test fixtures.

### 4. Performance
Per card: 11 family calls (microseconds each, wave 2 §4), one knowledge match (about a millisecond, PR 026 §4), a sort of a handful of reasons. Per command: three small rule files and one Defender list, once. For a whole scan (PR 030, about 600 rows) well under a second for this PR's part; the cost there is building cards, which PR 030 owns. No caching beyond the one context per command.

---

## Decisions made for you
| Decision | Why | Reverse at the epic test by |
|---|---|---|
| `Get-BkIndicator`, not `Get-BkIndicators` | the linter fails plural nouns (PR 016 precedent) | asking for a suppression instead |
| Points Low 1, Medium 2, High 4; Suspicious at 4 malicious points | one High, or two medium signs together, is enough to escalate; one medium sign (unsigned alone) is not | naming other numbers (two constants) |
| `Score` is the total of all reasons' points | one number meaning "how much was found against it", the same for every category | asking for per-category scores |
| Protected keeps Protected whatever is found, but the next step says to escalate when malicious signs exist | PLAN §0 "protected always wins"; management tools run `powershell -enc` (PR 023 §11) | asking for Suspicious to win |
| Malicious signs below the line don't stop Pup or Bloat from the list | the list entry is strong evidence; the signs are still in the reasons | asking for Unknown instead |
| Bloat from signs alone needs a valid signature and no malicious sign | PLAN: "a legitimate program" | |
| A Pup sign alone never makes Pup; it blocks Necessary | `Vendor.Bundled` only says "may mean bundled" | asking for PUP from the sign |
| Data gaps (Defender, network...) don't block Necessary; a failed family does | otherwise nothing is Necessary on a PC with another antivirus; a failed family is an unknown | |
| Verdict category spelled `Pup` (as indicator and list categories); PR 028 shows "PUP" | one spelling in data | |
| The verdict carries the knowledge entry; PR 028 doesn't call `Get-BkKnowledgeEntry` again | one match per card | |
| "Protected name without proof" indicator deferred (§4) | the matching must stay in PR 026's function; needs a change to it after merge | asking for it in a follow-up PR now |
| Scan-gap rule extracted to `Get-BkMissingScanPart` (9 files, not 6) | memory: extract on the repeat | |

## 12. PR review

(empty until the PR is reviewed)

---

**Usage:**
