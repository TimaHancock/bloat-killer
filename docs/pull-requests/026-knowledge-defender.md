# PR 026: knowledge base match and Defender detections

**Status:** 📝 Planned and self-reviewed (§11); not implemented yet
**Branch:** `pr/026-knowledge-defender`, merging into `epic/03-indicators-verdicts`
**Phase:** 3 (Epic 03), wave 2 with PRs 022, 023, 024, 025
**Depends on:**
- PR 021 (planned against branch `pr/021-rule-files-loader`, not merged when this was written): `ConvertTo-BkIndicator -Id -Category -Severity -Reason [-Detail]`; `Get-BkRuleSet` and its shapes: `RuleSet.KnownBloat` (`BloatKiller.KnownBloatRule { Id; Category; Match; Description; SafeToDisable; Action; Notes }`), `RuleSet.Protected` (`BloatKiller.ProtectedRule { Id; Description; Match; Signer (string[]); Folder (string[], expanded) }`), `RuleSet.CoreProcesses` (`{ Name; Folders }`); `Match` always has the six keys `ServiceName, TaskPath, FileName, Signer, Company, Product`, each `string[]` of wildcards; `New-BkFakeRuleSet -KnownBloat -Protected -CoreProcesses`; `New-BkFakeContext -Detections` (`$null` = not read, empty = none). PR 021 §2.6 leaves the **element shape of `Detections` to this PR** (§2.3).
- Merged: the card (PR 016): `Kind`, `Item` (`Name`, `FullName`, `Path`), `File` (`Path`, `FileName`, `Product`, `Company`, `Signer`, `SignatureStatus`), `StartMethods` (`Services[].Name`, `ScheduledTasks[].FullName`, `ProgramFiles`), `Processes[]` (`Process.Path`, `HostedServices[].Name`); `ConvertTo-BkWindowsPath` (helper).
**Parallel wave:** implemented in its own worktree at the same time as 022-025. **No code or test file is shared with any other wave PR.** The tests/Shared builders are only read. Only the release chores overlap.
**Goal:** which `known-bloat.json` or `protected.json` entry an item is, for the verdict (PR 027) and the card's Knowledge base section (PR 028); and Defender's existing detections for the item's files (PLAN §4.3).

> **Read-only.** `Get-MpThreatDetection` only *lists* what Defender already found; it starts no scan. It runs only when you run a command (PR 027 reads it once per command). **The tests never call it**: it is replaced by a fake in every test, and the fake's default throws, so a forgotten fake fails the test instead of asking your computer.

---

## 1. Pieces

| Function | Kind | Contract |
|---|---|---|
| `Get-BkKnowledgeEntry -Card -Rules` | Engine, new | The entry the card's item is, or `$null`. Protected (with proof) beats known-bloat; among several matches the most specific key wins (§2.1). Returns `BloatKiller.KnowledgeEntry` (§2.2). Reads only the card and the rule set |
| `Get-BkThreatDetection` | Adapter, new | Wraps `Get-MpThreatDetection`. Returns `BloatKiller.ThreatDetection[]` (§2.3): an empty array when there are none; **`$null` when Defender can't be asked** (cmdlet missing, Defender off or replaced by another antivirus, access refused), with a `Write-Verbose` line giving Windows' reason. Never throws |
| `Get-BkDefenderIndicator` | indicator family, new | `Defender.Detected` when a detection's file is one of the item's files |

`Get-BkDefenderIndicator` follows the **family contract (identical in PRs 022-026; PR 027 calls every family the same way):**
- `Get-Bk<Family>Indicator -Card <BloatKiller.InfoCard> -Context <BloatKiller.IndicatorContext>`; both mandatory `[psobject]`; `[CmdletBinding()]`, `[OutputType('BloatKiller.Indicator')]`, in `Private/Enrich/Indicators/`. A family that doesn't read `-Context` suppresses `PSReviewUnusedParameter` for it, justification "Every indicator family takes -Card and -Context, so Get-BkIndicators (PR 027) calls them alike" (precedent: `Invoke-BloatScan`).
- Returns zero or more `BloatKiller.Indicator`, built only with `ConvertTo-BkIndicator`, `Id` prefixed with the family name. **At most one indicator per `Id` per card** (the evidence in `Detail`), so PR 027's score can't grow with the copy count.
- A part that is missing (`$null`, not read) gives nothing for the checks that need it ("not checked" is derived by PR 027, PR 021 §2.5). An **empty `Context.InstalledPrograms` means the owner list wasn't read**: checks that need "no installed owner" give nothing.
- Reads only the card and the context: no adapter, no disk or registry, no `Get-Date` (`Context.Now` instead). Environment variables may be read, as `Get-BkOrigin` does.
- Trusts the card's real shape (PR 016); `Card.Kind` is `Process`, `Service`, `StartupItem` or `ScheduledTask`.
- Tests in `tests/Unit/Private/Enrich/Indicators/`; they dot-source `New-BkFakeScanItem.ps1`, `New-BkFakeCard.ps1`, `New-BkFakeRuleSet.ps1`, `New-BkFakeContext.ps1` and **never edit them**. `New-BkFakeCard`'s parts lack some real fields (`File.IsOSBinary`, `File.SignerSubject`, the process's `Path`, `StartTime`, `ParentProcessId`): a test adds what its family reads with `Add-Member -Force` in a small builder inside its own test file.

`Get-BkKnowledgeEntry` is not a family (it returns an entry, not indicators): `-Rules` takes the `BloatKiller.RuleSet` (PR 027 and PR 028 pass `$context.Rules`).

## 2. Rules and shapes

Lines marked **(anchor)** are written verbatim: they are the gate-runner's mutation targets (§5).

### 2.1 `Get-BkKnowledgeEntry`
**Card values per match key** (PR 021 §2's "compared with" table, made concrete). Every value is compared with each pattern by `-like` (ignores case); `$null` values are skipped.

| Key | Card values |
|---|---|
| `ServiceName` | `Item.Name` when `Kind` is `Service`; `StartMethods.Services[].Name`; `Processes[].HostedServices[].Name` |
| `TaskPath` | `Item.FullName` when `Kind` is `ScheduledTask`; `StartMethods.ScheduledTasks[].FullName` |
| `FileName` | `File.FileName` |
| `Product` | `File.Product` |
| `Signer` | `File.Signer` (known-bloat only: PR 021 refuses it as a protected name) |
| `Company` | `File.Company` (known-bloat only) |

The keys tried are **read from each rule's `Match` properties** (PR 021 §11: not listed again); the only list here is the specificity order, and a test fails if it and the loader's keys ever differ:
```powershell
$keyRank = @('ServiceName', 'TaskPath', 'FileName', 'Product', 'Signer', 'Company')    # (anchor K1)
```

**Order of decision:**
1. **Core process** (Kind `Process` only, so a task that runs `explorer.exe <url>` is never protected): `Item.Path`, cleaned, equals `<folder>\<Name>` for one of a `CoreProcesses` entry's `Folders`. A core name anywhere else is *not* protected and falls through (PR 023 flags it).
```powershell
if ($Card.Kind -eq 'Process') {                                         # (anchor K2)
```
2. **Protected entry**: its name matches (any key) **and its proof holds on `Card.File`**: every listed proof kind must hold (PR 021 §2.2). Signer proof needs a `Valid` signature. Folder proof: the file is inside the folder pattern or below it. No `File` (a host program) means no proof.
```powershell
$signerOk = $rule.Signer.Count -eq 0 -or ($file.SignatureStatus -eq 'Valid' -and @($rule.Signer | Where-Object { $file.Signer -like $_ }).Count -gt 0)    # (anchor K3)
$folderOk = $rule.Folder.Count -eq 0 -or @($rule.Folder | Where-Object { $file.Path -like ($_.TrimEnd('\') + '\*') }).Count -gt 0                      # (anchor K4)
$proven = $null -ne $file -and $signerOk -and $folderOk                # (anchor K5)
```
   A name match without proof (a signed Defender binary copied to Temp, an unsigned `fakeshield.exe`) is **not** protected and falls through to step 3 and to the other families.
3. **Known-bloat entry**: any key matches.

Within step 2 and within step 3, every matching entry is ranked by its best (most specific) matching key, then by its place in the file; the first wins and the others are listed:
```powershell
$ranked = @($found | Sort-Object -Property Rank, Order)                 # (anchor K6)
```
Protected (steps 1-2) always beats known-bloat (step 3), whatever the keys:
```powershell
if ($protectedMatches.Count -gt 0) { return (New-Entry 'Protected' $protectedMatches) }    # (anchor K7)
```

### 2.2 `BloatKiller.KnowledgeEntry`
| Property | Protected | Known-bloat |
|---|---|---|
| `List` | `Protected` | `KnownBloat` |
| `Id` | rule `Id`; for a core process its `Name` (`lsass.exe`) | rule `Id` |
| `Category` | `$null` | `Bloat` or `Pup` |
| `Description` | rule's; core process: "A core Windows process." | rule's |
| `SafeToDisable` | `$false` | rule's |
| `Action` | `$null` | rule's |
| `Notes` | `$null` | rule's |
| `MatchedKey` | the key (`CoreProcess` for step 1) | the key |
| `MatchedValue` | the card value that matched | same |
| `OtherMatches` | `string[]`: Ids of lower-ranked matches in the same list (empty when none) | same |

### 2.3 `Get-BkThreatDetection` and `BloatKiller.ThreatDetection`
```powershell
try {
    $raw = @(Get-MpThreatDetection -ErrorAction Stop)                   # (anchor L1)
} catch {
    Write-Verbose "Defender's detections could not be read: $($_.Exception.Message)"
    return $null
}
```
Each detection becomes `BloatKiller.ThreatDetection { ThreatId; Paths; DetectedAt; ActionSuccess }`: `ThreatId` from `ThreatID`, `DetectedAt` from `InitialDetectionTime`, `ActionSuccess` from `ActionSuccess` (`[bool]`), and `Paths` (`string[]`) from the `Resources` entries that name a file (`file:_C:\...`, `containerfile:_C:\...`), cleaned with `ConvertTo-BkWindowsPath`; registry, process and other resources are left out.
```powershell
$paths = @($detection.Resources | ForEach-Object { if ([string]$_ -match '^(file|containerfile):_(.+)$') { ConvertTo-BkWindowsPath -Path $Matches[2] } })    # (anchor L2)
, [object[]]@($detections)                                              # (anchor L3: an empty list stays a list, not $null)
```
The `Resources` text format is Defender's documented one; **your epic test confirms it** on your own detections, if any (step in the handoff: `Get-MpThreatDetection | Select-Object -First 1 Resources`, run by you).

### 2.4 `Get-BkDefenderIndicator`
Nothing when `Context.Detections` is `$null` (not read: "not checked", never "clean"). The item's files: `Card.File.Path`, `Card.StartMethods.ProgramFiles` and `Card.Processes[].Process.Path`, cleaned with `ConvertTo-BkWindowsPath`, compared ignoring case with each detection's `Paths` (cleaned the same way).
```powershell
$itemFiles = @{}    # ignores case
foreach ($path in @($Card.StartMethods.ProgramFiles) + @($Card.File.Path) + @($Card.Processes | ForEach-Object { $_.Process.Path })) {    # (anchor M1; ForEach-Object, not member access, which strict mode refuses on an empty list)
$hit = @($detection.Paths | Where-Object { $itemFiles.ContainsKey((ConvertTo-BkWindowsPath -Path $_)) })          # (anchor M2)
```
`Defender.Detected` (Malicious, **High**), one per card. Reason: "Microsoft Defender has detected this file before." Detail per detection: `Threat <id>, first detected <yyyy-MM-dd>, Defender's action succeeded: <yes/no>: <path>`; joined by `; `. Whether Defender's action succeeded doesn't lower the severity: the file is there now.

## 3. Files

| File | Change |
|---|---|
| `src/BloatKiller/Private/Engine/Get-BkKnowledgeEntry.ps1` | new |
| `src/BloatKiller/Private/Adapters/Get-BkThreatDetection.ps1` | new |
| `src/BloatKiller/Private/Enrich/Indicators/Get-BkDefenderIndicator.ps1` | new (new folder) |
| `tests/Unit/Private/Engine/Get-BkKnowledgeEntry.Tests.ps1` | new (folder made by PR 021) |
| `tests/Unit/Private/Adapters/Get-BkThreatDetection.Tests.ps1` | new |
| `tests/Unit/Private/Enrich/Indicators/Get-BkDefenderIndicator.Tests.ps1` | new (new folder) |

6 files, 3 new functions (one adapter).

## 4. Out of scope
- Starting a Defender scan (`Start-MpScan`: Phase 5); threat names (`Get-MpThreat`, a second call): the Detail gives the threat ID.
- An indicator for "a protected name without its proof" (for example `fakeshield.exe` unsigned in Temp): a strong masquerade sign for non-core names; proposed for PR 027's plan, which owns the engine-level signals. Core names are PR 023's.
- Reading detections once per command (PR 027's `Get-BkIndicatorContext` calls the adapter once and assigns the result).
- Rendering the entry on the card (PR 028).

## 5. Tests, written first

Steps, in order:
1. `Get-BkKnowledgeEntry` tests (fake rule sets and local card builder), then the function.
2. `Get-BkThreatDetection` tests: in `BeforeAll`, if `Get-MpThreatDetection` isn't available on the test machine, a stub function of that name is defined so it can be faked; then `Mock -CommandName Get-MpThreatDetection -ModuleName BloatKiller` **in a `BeforeEach` whose default throws 'Test asked Defender'**, overridden per test with made-up objects. Then the adapter.
3. `Get-BkDefenderIndicator` tests with made-up detections through `New-BkFakeContext -Detections`, then the function.
4. Both shells, linter.

| Area | Checks |
|---|---|
| Key contract | `$keyRank` holds exactly the property names of `Match` on the shipped rule set (real `Get-BkRuleSet`, repo files only), in any order |
| Core process | process `C:\Windows\System32\lsass.exe` (fake `CoreProcesses`) → Protected, `MatchedKey` `CoreProcess`, `Id` `lsass.exe`; `C:\WINDOWS\system32\LSASS.EXE` → Protected; `C:\Users\Public\lsass.exe` → not protected (`$null` with the default rules); a **task** whose program file is `C:\Windows\explorer.exe` → not protected |
| Protected proof | `fakeshield.exe` signed `FakeShield Security Ltd`, `Valid` → Protected; same name signed by someone else → not; same signer but `HashMismatch` → not; entry with signer and folder: right signer in the wrong folder → not; right signer in `C:\Program Files\FakeShield\bin\x.exe` with folder `C:\Program Files\FakeShield` → Protected; `File` `$null` with a matching service name → not; entry with folder only → folder decides |
| Protected names | by `ServiceName` (service item), by `TaskPath`, by `Product`, by a hosted service name of a running copy |
| Both lists | a card matching a protected entry (with proof) and a known-bloat entry → Protected |
| Known-bloat ranking | a card matching entry A by `Company` and entry B by `ServiceName` → B, `OtherMatches` `A`; two entries by the same key → the earlier one in the file; wildcard `*driver updater*` against Product `Fake Driver Updater Pro` → match; no match → `$null` |
| Entry shape | every property of §2.2 in order, for each list |
| Adapter | two made-up detections → two `ThreatDetection` objects with the fields mapped; `Resources` `file:_C:\Fake\a.exe`, `containerfile:_C:\Fake\b.zip`, `regkey:HKLM\...` → `Paths` `C:\Fake\a.exe`, `C:\Fake\b.zip`; no detections → an **empty array, not `$null`**; the fake throws `CommandNotFoundException` → `$null` and a verbose line; the fake throws another error (Defender off) → `$null` |
| Defender indicator | `Detections` `$null` → nothing; `@()` → nothing; a detection of `File.Path` → `Defender.Detected` High; detection `C:/USERS/PUBLIC/X.EXE` vs `File.Path` `C:\Users\Public\x.exe` → hit (slashes, case); a host-program card (`File` `$null`) whose `ProgramFiles` path is detected → hit; a running copy's path detected → hit; two detections of the item → one indicator, both in Detail; a detection of another file → nothing |

### Edge cases and the mutations the gate-runner should try
Pass or fail per mutation only.

| # | Edge case | File | Exact text | Replacement | Caught by |
|---|---|---|---|---|---|
| 1 | Core processes protected only as running processes | `src/BloatKiller/Private/Engine/Get-BkKnowledgeEntry.ps1` | `if ($Card.Kind -eq 'Process') {` | `if ($true) {` | `tests/Unit/Private/Engine/Get-BkKnowledgeEntry.Tests.ps1` |
| 2 | Signer proof needs a valid signature | same | `($file.SignatureStatus -eq 'Valid' -and ` | `($true -and ` | same |
| 3 | Folder proof (a signed copy elsewhere isn't protected) | same | `$folderOk = $rule.Folder.Count -eq 0 -or` | `$folderOk = $true -or` | same |
| 4 | Name without proof falls through | same | `$proven = $null -ne $file -and $signerOk -and $folderOk` | `$proven = $true` | same |
| 5 | Most specific key wins | same | `Sort-Object -Property Rank, Order` | `Sort-Object -Property Order` | same |
| 6 | Protected beats known-bloat | same | `if ($protectedMatches.Count -gt 0) { return (New-Entry 'Protected' $protectedMatches) }` | moved after the known-bloat return | same |
| 7 | Defender missing or off is "not checked" | `src/BloatKiller/Private/Adapters/Get-BkThreatDetection.ps1` | `return $null` (in the `catch`) | `throw` | `tests/Unit/Private/Adapters/Get-BkThreatDetection.Tests.ps1` |
| 8 | No detections is a normal answer (empty, not `$null`) | same | `, [object[]]@($detections)` | `$detections` | same |
| 9 | Only file resources become paths | same | `'^(file\|containerfile):_(.+)$'` | `'^([a-z]+):_(.+)$'` | same |
| 10 | Paths compared after cleaning | `src/BloatKiller/Private/Enrich/Indicators/Get-BkDefenderIndicator.ps1` | `$itemFiles.ContainsKey((ConvertTo-BkWindowsPath -Path $_))` | `$itemFiles.ContainsKey($_)` | `tests/Unit/Private/Enrich/Indicators/Get-BkDefenderIndicator.Tests.ps1` |
| 11 | Host programs and copies are the item's files too | same | `@($Card.StartMethods.ProgramFiles) + @($Card.File.Path) + @($Card.Processes | ForEach-Object { $_.Process.Path })` | `@($Card.File.Path)` | same |

## 6. Release chores (main session, at merge)
- `BloatKiller.psd1`: version per the wave's merge order. No export change.
- `CHANGELOG.md`: "Matching an item against the rule files (protected needs its name and its signer or folder; protected wins; the most specific known-bloat entry wins), and reading Microsoft Defender's existing detections (only listed, no scan; not checked when Defender isn't available). Not used by any command yet (PRs 027-028)."
- `README.md`: nothing yet (PR 028 shows the result on the card).
- `PLAN.md`: nothing.

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Scope challenge
- **Already exists:** the rule set arrives parsed, with every `Match` key present and folders expanded (PR 021); the card holds service names, task names, file identity and signature. Nothing wraps Defender yet. `ConvertTo-BkWindowsPath` cleans paths for comparing.
- **Minimum:** the outline's three functions. Threat names, scans and the context builder are deferred (§4).
- **Size:** 6 files, 3 functions (one adapter): under the 8-file line.
- **Distribution:** none; `Get-MpThreatDetection` ships with Windows' Defender module and its absence is handled.

### 1. Architecture
Two new boundaries: the rule matcher (engine) and the Defender adapter (system).

| | A (plan): one matcher returning one entry; protected decided there | B: matching split into a protected family and a known-bloat family returning indicators |
|---|---|---|
| Interface | `Get-BkKnowledgeEntry -Card -Rules` → one entry or `$null` | two families; PR 027 and PR 028 rebuild "which entry" from indicators |
| "Protected wins", ranking, proof | in one function | spread over two families and the engine |
| PR 028's Knowledge base section | reads the entry | would need indicator Details parsed back |

```
B, sketched (not implemented):
  Get-BkProtectedIndicator  -Card -Context  -> Indicator 'Protected.Match'   (proof inside)
  Get-BkKnownBloatIndicator -Card -Context  -> Indicator 'KnownBloat.Match'  (rank inside)
  # Get-BkVerdict decides precedence; Get-BkCardSection re-finds the rule by Id
```
**Pick: A.** It hides precedence, proof and ranking behind one call and gives the card the entry itself; B leaks precedence into the engine and the rule back out of indicator text.

For the adapter: returns `$null` for "not available" rather than throwing, like `Get-BkFileText` returns `$null` for a missing file: an expected state, decided once at the boundary, so PR 027 needs no `try`.

**Red flags:**
- *Hand-synced list:* the match keys are in the loader (PR 021) and in `$keyRank` here. Fixed: keys are read from `Match`'s properties; `$keyRank` is only the order, and a contract test fails when it and the loader differ. The per-key card values are a mapping that must exist somewhere; it is here only.
- *Information leakage:* proof semantics ("every listed kind must hold") are written in PR 021's plan and implemented only here; the loader only checks that proof exists. One owner.
- *Two ways to do one task:* core-process paths are compared here (protected) and in PR 023 (masquerade), each as `<folder>\<Name>` from the same `CoreProcesses`: two readings of one list, for opposite answers (protected vs wrong folder). Each has its own test; the shared input is the list, not code.
- *Importable internals, pass-through, shallow, temporal, split ownership:* none.

**Security:** the protected list stops Phase 4 acting on security tools; a false match would shield malware. Handled: name **and** proof (outline §4), signer proof only on a valid signature, core processes only as running processes in their folder, five mutations on these lines. The adapter only lists; tests can't reach the real cmdlet (throwing default fake).
**Realistic failure:** a PC with another antivirus: `Get-MpThreatDetection` fails; the adapter returns `$null`, the family gives nothing and PR 027 lists Defender as not checked. Tested with a throwing fake.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| High | core names protected for any item kind would protect a task running `explorer.exe <url>` | core protection only for Kind `Process` |
| High | signer proof without checking the signature is valid | `Valid` required |
| Medium | an empty array returned from a function arrives as `$null`, turning "none" into "not checked" | unary comma; test and mutation |
| Medium | a folder pattern compared to the full path would need its own trailing `*` | `<pattern>\*`: inside the folder or below |
| Medium | ranking ties | file order breaks ties (explicit `Order`, as 5.1's `Sort-Object` isn't stable) |
| Low | registry and process resources in detections | only file resources become paths |
| Low | duplicated code: none (no helper in `Private/Helpers` matches rules or reads Defender) | |

### 3. Tests
Each decision step and each proof rule has both-ways tests and a mutation; the key-order contract test ties `$keyRank` to the loader. The adapter's tests can never reach the real Defender query (default fake throws). Expected precedence comes from the outline and PLAN §0 ("protected always wins"), not from the code.

### 4. Performance
Matching: per card, ~40 rules × up to 6 keys × a few values × a few patterns: a few thousand `-like` tests, about a millisecond. Detections: one Defender query per command (PR 027), tens of detections at most; per card a hashtable of a few paths. No caching needed.

---

## Decisions made for you
| Decision | Why | Reverse at the epic test by |
|---|---|---|
| Protected needs the name **and** its signer or folder proof (outline §4); every listed proof kind must hold | a masquerading copy must never be protected | |
| Indicators say how bad, never points (outline §1) | | |
| Core processes are protected only as running processes in their own folder | a task or Run entry naming a core program is not the core process | |
| Specificity: service name, task path, file name, product, signer, company; ties by file order | the outline's "service name before company" | another order |
| Defender's existing detections are read in Phase 3 (outline §4); not available is "not checked" | it only lists what Defender found | |
| `Defender.Detected` is High even when Defender's action succeeded | the file is present now | |

## 12. PR review

(empty until the PR is reviewed)

---

**Usage:**
