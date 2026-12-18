# PR 022: indicators, file and trust

**Status:** 📝 Planned and self-reviewed (§11); not implemented yet
**Branch:** `pr/022-indicators-file-trust`, merging into `epic/03-indicators-verdicts`
**Phase:** 3 (Epic 03), wave 2 with PRs 023, 024, 025, 026
**Depends on:**
- PR 021 (planned against branch `pr/021-rule-files-loader`, not merged when this was written): `ConvertTo-BkIndicator -Id -Category -Severity -Reason [-Detail]` returning `BloatKiller.Indicator { Id; Category; Severity; Reason; Detail }` (Id `<Family>.<Name>`, PascalCase parts); `tests/Shared/New-BkFakeContext.ps1` (`New-BkFakeContext [-Rules] [-Scan] [-InstalledPrograms] [-Detections] [-Now]`, default `Now` 2026-01-15 10:00, `InstalledPrograms` empty); `tests/Shared/New-BkFakeRuleSet.ps1` (`New-BkFakeRuleSet`, only as `New-BkFakeContext`'s default). Context properties read: `InstalledPrograms`, `Now`.
- Merged: the card (`Get-BkInfoCard`, PR 016): `File` (`BloatKiller.FileInfo`, PR 011: `Path; Exists; FileName; Description; Product; Company; Version; OriginalFilename; CreatedAt; SignatureStatus; SignatureType`), `Origin` (PR 012, `$null` = no owner), `StartMethods.ProgramFiles` (PR 015); `ConvertTo-BkWindowsPath` (helper); `tests/Shared/New-BkFakeCard.ps1`, `New-BkFakeScanItem.ps1`.
**Parallel wave:** implemented in its own worktree at the same time as 023-026. **No code or test file is shared with any other wave PR** (file lists in each plan's §3; the five lists are disjoint). The tests/Shared builders are only read. Only the release chores overlap.
**Goal:** PLAN §4.3's signature problems (except signer vs CompanyName: moved to PR 025, see §11), location, recent appearance and "hidden" checks, as three indicator families.

> **Read-only.** Nothing here reads your computer: each family looks at a card the tool already built. The AI runs only mocked tests on made-up cards.

---

## 1. Pieces

| Function | Reads | Returns (Ids) |
|---|---|---|
| `Get-BkSignatureIndicator` | `Card.File` | `Signature.Unsigned`, `Signature.Invalid`, `Signature.NotTrusted`, `Signature.Unverified`, `Signature.NameMismatch` |
| `Get-BkLocationIndicator` | `Card.StartMethods.ProgramFiles`, `Card.File.Path`, `Card.Origin`, `Context.InstalledPrograms` | `Location.RecycleBin`, `Location.Temp`, `Location.Public`, `Location.ProgramDataRoot`, `Location.AppData`, `Location.RandomName` |
| `Get-BkFootprintIndicator` | `Card.File`, `Card.Origin`, `Context.InstalledPrograms`, `Context.Now` | `Footprint.Recent`, `Footprint.Hidden` |

**Family contract (identical in PRs 022-026; PR 027 calls every family the same way):**
- `Get-Bk<Family>Indicator -Card <BloatKiller.InfoCard> -Context <BloatKiller.IndicatorContext>`; both mandatory `[psobject]`; `[CmdletBinding()]`, `[OutputType('BloatKiller.Indicator')]`, in `Private/Enrich/Indicators/`. A family that doesn't read `-Context` suppresses `PSReviewUnusedParameter` for it, justification "Every indicator family takes -Card and -Context, so Get-BkIndicators (PR 027) calls them alike" (precedent: `Invoke-BloatScan`).
- Returns zero or more `BloatKiller.Indicator`, built only with `ConvertTo-BkIndicator`, `Id` prefixed with the family name, in the order of the table above. **At most one indicator per `Id` per card** (20 copies of one program give one indicator, the evidence in `Detail`), so PR 027's score can't grow with the copy count.
- A part that is missing (`$null`, not read) gives nothing for the checks that need it ("not checked" is derived by PR 027, PR 021 §2.5). An **empty `Context.InstalledPrograms` means the owner list wasn't read**: checks that need "no installed owner" give nothing.
- Reads only the card and the context: no adapter, no disk or registry, no `Get-Date` (`Context.Now` instead). Environment variables may be read, as `Get-BkOrigin` does.
- Trusts the card's real shape (PR 016); `Card.Kind` is `Process`, `Service`, `StartupItem` or `ScheduledTask`.
- Tests in `tests/Unit/Private/Enrich/Indicators/`; they dot-source `New-BkFakeScanItem.ps1`, `New-BkFakeCard.ps1`, `New-BkFakeRuleSet.ps1`, `New-BkFakeContext.ps1` and **never edit them**. `New-BkFakeCard`'s parts lack some real fields (`File.IsOSBinary`, `File.SignerSubject`, the process's `Path`, `StartTime`, `ParentProcessId`): a test adds what its family reads with `Add-Member -Force` in a small builder inside its own test file.

## 2. Rules

Lines marked **(anchor)** are written verbatim: they are the gate-runner's mutation targets (§5).

### 2.1 `Get-BkSignatureIndicator`
Nothing when `Card.File` is `$null` (a host program: rundll32, cmd...), `File.Exists -ne $true`, or `File.SignatureStatus` is `$null` (not read).

| `SignatureStatus` | Id | Category | Severity | Reason |
|---|---|---|---|---|
| `Valid` (Authenticode **or Catalog**: catalog-signed Windows files are signed) | none | | | |
| `NotSigned` | `Signature.Unsigned` | Malicious | Medium | "The file is not signed, so nothing vouches for who made it." |
| `HashMismatch` | `Signature.Invalid` | Malicious | High | "The file was changed after it was signed." |
| `NotTrusted` | `Signature.NotTrusted` | Malicious | Medium | "Signed with a certificate Windows does not trust (self-made, revoked or expired without a timestamp)." |
| any other (`UnknownError`, `NotSupportedFileFormat`, `Incompatible`, new names) | `Signature.Unverified` | Malicious | Low | "Windows could not check the signature." Detail: the status name |

```powershell
$status = $Card.File.SignatureStatus
if ($status -ne 'Valid') {                                              # (anchor A1)
$byStatus = @{
    NotSigned    = @{ Id = 'Signature.Unsigned'; Severity = 'Medium' }
    HashMismatch = @{ Id = 'Signature.Invalid'; Severity = 'High' }       # (anchor A2)
    NotTrusted   = @{ Id = 'Signature.NotTrusted'; Severity = 'Medium' }
}
```

**Name mismatch** (`Signature.NameMismatch`, Malicious): only when `File.OriginalFilename` is set. Both names are compared ignoring case after dropping a trailing `.mui` from OriginalFilename (Windows lists `notepad.exe.mui`); when OriginalFilename has no extension, the file name's extension is dropped too.
```powershell
$original = $Card.File.OriginalFilename -replace '(?i)\.mui$', ''       # (anchor A3)
if ($original -ne $name) {                                              # (anchor A4)
```
Severity **Low** when the signature is `Valid` (a vendor renaming its own signed file, e.g. a setup program), **Medium** otherwise. Detail: `File name '<name>', original name '<OriginalFilename>'`.

### 2.2 `Get-BkLocationIndicator`
Paths: every `Card.StartMethods.ProgramFiles` entry (the item's program files, **hosts included**: a `cmd.exe` copied to `C:\Users\Public` must still count), cleaned with `ConvertTo-BkWindowsPath`. Matching is on path text by pattern, never on this session's `%TEMP%` or profile, so another user's folders and 8.3 user folders (`C:\Users\ABCDEF~1\...`) match too.

Each path gets **its first matching place**, in this order (Temp before AppData, so `AppData\Local\Temp` is Temp only):
```powershell
$places = @(                                                            # (anchor A5: the order)
    @{ Id = 'Location.RecycleBin'; Severity = 'High'; Pattern = '^[A-Za-z]:\\\$Recycle\.Bin\\' }
    @{ Id = 'Location.Temp'; Severity = 'Medium'; Pattern = '\\Temp\\' }
    @{ Id = 'Location.Public'; Severity = 'Medium'; Pattern = '^[A-Za-z]:\\Users\\Public\\' }
    @{ Id = 'Location.ProgramDataRoot'; Severity = 'Medium'; Pattern = '^[A-Za-z]:\\ProgramData\\[^\\]+$' }     # (anchor A6)
    @{ Id = 'Location.AppData'; Severity = 'Medium'; Pattern = '^[A-Za-z]:\\Users\\[^\\]+\\AppData\\' }       # (anchor A7)
)
```
All Malicious. Reasons: "Runs from the Recycle Bin.", "Runs from a Temp folder.", "Runs from the Public folder, which every user can write to.", "Runs straight from the ProgramData folder, not from a program's own subfolder.", "Runs from a user's AppData folder and no installed program owns it."

- **AppData owned** gives nothing: when the path is `Card.File.Path` and `Card.Origin` is set (per-user installs such as `AppData\Local\Programs\...` are normal). When `Context.InstalledPrograms` is empty the AppData check gives nothing (owner unknown).
```powershell
$owned = $null -ne $Card.Origin -and $path -eq $filePath                # (anchor A8)
```
- **Random-looking names** (`Location.RandomName`, Malicious, Low): only for a path that landed in Temp, Public, ProgramDataRoot or AppData (user-writable places, where Windows and installers rarely use such names). The file name without its extension, and its parent folder's name, are each tested:
```powershell
$isRandom = {
    param([string] $Name)
    $Name -match '^[A-Za-z0-9]{8,}$' -and (
        ($Name -match '^[0-9A-Fa-f]+$' -and $Name -match '[0-9]' -and $Name -match '[A-Fa-f]') -or    # (anchor A9: hex)
        ($Name.Length -ge 10 -and $Name -match '[bcdfghjklmnpqrstvwxzBCDFGHJKLMNPQRSTVWXZ]{6,}'))     # (anchor A10: consonants)
}
```
```powershell
if ($place.Id -in 'Location.Temp', 'Location.Public', 'Location.ProgramDataRoot', 'Location.AppData') {    # (anchor A14)
```
  `{GUID}` folders contain `{`, `}` and `-`, so they never pass the first test. Detail: the name that looked random.
- Detail of each place indicator: the path(s) found there.

### 2.3 `Get-BkFootprintIndicator`
Nothing when `Card.File` is `$null` or `File.Exists -ne $true`. Both checks need "no installed owner", so **nothing at all when `Context.InstalledPrograms` is empty**. An owner is any `Card.Origin` (installed program or Store package).

| Id | When | Category, Severity | Reason |
|---|---|---|---|
| `Footprint.Recent` | `Origin` is `$null`, `File.CreatedAt` set, and created less than 7 days before `Context.Now` (a date after `Now` counts as recent) | Malicious, Medium | "The file appeared in the last 7 days and no installed program owns it." Detail: the creation date |
| `Footprint.Hidden` | `Origin` is `$null` and the file has **no version info**: `Description`, `Product`, `Company` and `Version` all `$null` | Malicious, Medium | "No version details and no installed program owns it." |

```powershell
if (@($Context.InstalledPrograms).Count -eq 0) { return }               # (anchor A15)
$recentDays = 7                                                         # (anchor A11)
$age = $Context.Now - $file.CreatedAt                                   # (anchor A12)
$noVersionInfo = $null -eq $file.Description -and $null -eq $file.Product -and $null -eq $file.Company -and $null -eq $file.Version    # (anchor A13)
```
PLAN §4.3's third "hidden" sign, **no window**, is not used: nothing collected says whether a program has a window (outline §4).

## 3. Files

| File | Change |
|---|---|
| `src/BloatKiller/Private/Enrich/Indicators/Get-BkSignatureIndicator.ps1` | new (new folder) |
| `src/BloatKiller/Private/Enrich/Indicators/Get-BkLocationIndicator.ps1` | new |
| `src/BloatKiller/Private/Enrich/Indicators/Get-BkFootprintIndicator.ps1` | new |
| `tests/Unit/Private/Enrich/Indicators/Get-BkSignatureIndicator.Tests.ps1` | new (new folder) |
| `tests/Unit/Private/Enrich/Indicators/Get-BkLocationIndicator.Tests.ps1` | new |
| `tests/Unit/Private/Enrich/Indicators/Get-BkFootprintIndicator.Tests.ps1` | new |

6 files, 3 new functions. Other wave PRs also add files to the two new `Indicators` folders, never the same file; git merges new files in a shared new folder without conflict.

## 4. Out of scope
- Signer vs CompanyName ("Microsoft Windows" vs "Microsoft Corporation"): PR 025's `Vendor.SignerMismatch`, which owns the vendor-name rule (§11).
- "No window" (not collected); short (8.3) names of `ProgramData` itself (`C:\PROGRA~3`: can't be told without the disk).
- Scoring and the "not checked" list (PR 027).

## 5. Tests, written first

Steps, in order (each ends in a state the implementer checks):
1. `Get-BkSignatureIndicator` tests (a local `New-TestCard` builder on `New-BkFakeCard`), then the function.
2. `Get-BkLocationIndicator` tests, then the function.
3. `Get-BkFootprintIndicator` tests, then the function.
4. Run the three files on both shells and the linter.

Every test calls the function through `InModuleScope BloatKiller`, checks results by `Id`, `Category` and `Severity` (never by Reason wording), and has no mock of any adapter: a family that tried to read the system would fail on the missing data, not quietly pass.

| Area | Checks |
|---|---|
| Signature statuses | `Valid` + `Authenticode` and `Valid` + `Catalog` give nothing; `NotSigned` → `Signature.Unsigned` Medium; `HashMismatch` → `Signature.Invalid` High; `NotTrusted` → Medium; `UnknownError` and a made-up status → `Signature.Unverified` Low with the status in Detail |
| Signature, nothing to judge | `File` `$null`; `Exists` `$false`; `Exists` `$null`; `SignatureStatus` `$null`: no indicator |
| Name mismatch | `notepad.exe` vs `NOTEPAD.EXE.MUI`: nothing; `svchost.exe` vs `svchost`: nothing; `fakeupdater.exe` vs `fakeupd.exe`, signed Valid → Low; same unsigned → Medium; OriginalFilename `$null`: nothing |
| Location places | one path per place gives its Id and severity; `C:\Users\Someone\AppData\Local\Temp\x.exe` gives `Location.Temp` only; `C:\Windows\Temp\x.exe` Temp; `C:\ProgramData\x.exe` ProgramDataRoot; `C:\ProgramData\FakeVendor\x.exe` nothing; `C:\$Recycle.Bin\S-1-5-21-1\x.exe` RecycleBin High; `C:\Users\ABCDEF~1\AppData\Roaming\x\y.exe` AppData; `C:/Users/Public/x.exe` (forward slashes) Public |
| Location, hosts and owners | a `cmd.exe` program file under `C:\Users\Public` with `File` `$null` → Public; AppData path that is `File.Path` with an `Origin` → nothing; same with `Origin` `$null` → AppData; same with `InstalledPrograms` empty → nothing; two copies in Temp → one indicator, both paths in Detail |
| Random names | `...\AppData\Roaming\a3f9c2e17b\x.exe` → RandomName (folder); `...\Temp\qwrtzpklmn.exe` → RandomName; `...\AppData\Local\{6F9619FF-8B86-D011-B42D-00C04FC964FF}\x.exe` → no RandomName; `...\AppData\Local\Programs\Microsoft VS Code\Code.exe` → none; `C:\Windows\System32\SgrmBroker.exe` → none (not a writable place); `...\Temp\a1b2c3.exe` (6 chars) → none; `...\Temp\12345678.exe` → none (no letter) |
| Footprint | created 2026-01-12 with `Now` 2026-01-15, no owner → Recent; created 2025-12-01 → none; created after `Now` → Recent; `Origin` set → none; `CreatedAt` `$null` → no Recent; all four version fields `$null`, no owner → Hidden; only `Version` set → no Hidden; `InstalledPrograms` empty → nothing; `File` `$null` → nothing |
| Contract | every result has type `BloatKiller.Indicator` and its `Id` starts with the family name; no `Id` appears twice in one result |

### Edge cases and the mutations the gate-runner should try
Pass or fail per mutation only. All test files are under `tests/Unit/Private/Enrich/Indicators/`; code files under `src/BloatKiller/Private/Enrich/Indicators/`.

| # | Edge case | File | Exact text | Replacement | Caught by |
|---|---|---|---|---|---|
| 1 | Catalog-signed Windows files are not unsigned | `Get-BkSignatureIndicator.ps1` | `if ($status -ne 'Valid') {` | `if ($status -ne 'Valid' -or $Card.File.SignatureType -eq 'Catalog') {` | `Get-BkSignatureIndicator.Tests.ps1` |
| 2 | Changed-after-signing is the worst case | `Get-BkSignatureIndicator.ps1` | `HashMismatch = @{ Id = 'Signature.Invalid'; Severity = 'High' }` | `HashMismatch = @{ Id = 'Signature.Invalid'; Severity = 'Medium' }` | `Get-BkSignatureIndicator.Tests.ps1` |
| 3 | `.MUI` suffix ignored | `Get-BkSignatureIndicator.ps1` | `$original = $Card.File.OriginalFilename -replace '(?i)\.mui$', ''` | `$original = $Card.File.OriginalFilename` | `Get-BkSignatureIndicator.Tests.ps1` |
| 4 | Names compared ignoring case | `Get-BkSignatureIndicator.ps1` | `if ($original -ne $name) {` | `if ($original -cne $name) {` | `Get-BkSignatureIndicator.Tests.ps1` |
| 5 | Temp before AppData | `Get-BkLocationIndicator.ps1` | the `@{ Id = 'Location.Temp'; ... }` line of `$places` | moved below the `Location.AppData` line | `Get-BkLocationIndicator.Tests.ps1` |
| 6 | ProgramData root, not its subfolders | `Get-BkLocationIndicator.ps1` | `'^[A-Za-z]:\\ProgramData\\[^\\]+$'` | `'^[A-Za-z]:\\ProgramData\\.+$'` | `Get-BkLocationIndicator.Tests.ps1` |
| 7 | 8.3 user folders still match | `Get-BkLocationIndicator.ps1` | `'^[A-Za-z]:\\Users\\[^\\]+\\AppData\\'` | `'^[A-Za-z]:\\Users\\[A-Za-z0-9 ]+\\AppData\\'` | `Get-BkLocationIndicator.Tests.ps1` |
| 8 | Owned AppData installs are fine | `Get-BkLocationIndicator.ps1` | `$owned = $null -ne $Card.Origin -and $path -eq $filePath` | `$owned = $false` | `Get-BkLocationIndicator.Tests.ps1` |
| 9 | Short or digit-only names aren't random | `Get-BkLocationIndicator.ps1` | `$Name -match '^[0-9A-Fa-f]+$' -and $Name -match '[0-9]' -and $Name -match '[A-Fa-f]'` | `$Name -match '^[0-9A-Fa-f]+$'` | `Get-BkLocationIndicator.Tests.ps1` |
| 10 | Random-name check only in writable places | `Get-BkLocationIndicator.ps1` | `if ($place.Id -in 'Location.Temp', 'Location.Public', 'Location.ProgramDataRoot', 'Location.AppData') {` | `if ($true) {` | `Get-BkLocationIndicator.Tests.ps1` (SgrmBroker) |
| 11 | "Recent" uses the context's `Now` | `Get-BkFootprintIndicator.ps1` | `$age = $Context.Now - $file.CreatedAt` | `$age = (Get-Date) - $file.CreatedAt` | `Get-BkFootprintIndicator.Tests.ps1` |
| 12 | Hidden needs **all** version fields empty | `Get-BkFootprintIndicator.ps1` | `$null -eq $file.Description -and $null -eq $file.Product` | `$null -eq $file.Description -or $null -eq $file.Product` | `Get-BkFootprintIndicator.Tests.ps1` |
| 13 | Owner list not read is "not checked" | `Get-BkFootprintIndicator.ps1` | `if (@($Context.InstalledPrograms).Count -eq 0) { return }` | deleted | `Get-BkFootprintIndicator.Tests.ps1` |

## 6. Release chores (main session, at merge)
- `BloatKiller.psd1`: version per the wave's merge order (minor bumps are the main session's call). No export change (private functions only).
- `CHANGELOG.md`: "Indicator checks for signature problems, unusual locations, recently appeared files and files with no version details and no owner. Not used by any command yet (PR 027)."
- `README.md`, `PLAN.md`: nothing.

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Scope challenge
- **Already exists:** the card already holds every fact these checks need: signature status and type, version fields, OriginalFilename, created date (PR 011), owner (PR 012), program files with hosts (PR 015). `ConvertTo-BkWindowsPath` cleans paths; `ConvertTo-BkIndicator` builds results. Nothing new is read.
- **Minimum:** three functions, as the outline. Signer vs CompanyName was the one piece needing a vendor-name rule that PR 025 also needs; it moved there (below), so this PR has no helper.
- **Size:** 6 files, 3 functions, no new class or service: under the 8-file line.
- **Distribution:** none (private functions inside the module).

### 1. Architecture
New boundary: the indicator family contract (§1), which all five wave PRs implement and PR 027 calls.

| | A (plan): one function per family, `-Card -Context`, returns indicator objects | B: one function per check, returning true/false; PR 027 owns Ids, severities and reasons |
|---|---|---|
| Interface PR 027 sees | 12 family functions, one shape | ~35 predicates, each with its own inputs |
| Where "how bad" lives | in the family, next to the rule (outline §1) | in the engine, away from the rule it grades |
| Wave independence | each PR owns its Ids | every wave PR would also edit PR 027's table |

```
B, sketched (not implemented):
  Test-BkUnsigned        -File <FileInfo>                       -> [bool]
  Test-BkRunsFromTemp    -Path <string[]>                       -> [bool]
  Test-BkRecentFile      -File <FileInfo> -Now <datetime>       -> [bool]
  # Get-BkVerdict maps each $true to an Id, severity and reason
```
**Pick: A.** It hides each rule's inputs, thresholds and severity behind one uniform call; B's interface is three times larger and leaks every check's grading into the engine.

**Red flags:**
- *Information leakage / two ways to do one task:* the vendor-name rule ("Microsoft Windows" and "Microsoft Corporation" are one vendor) was needed here (signer vs company) and in PR 025 (vendor of belt-and-braces, bundled installs). Two parallel PRs would each write one. **Fixed: the signer-vs-company check moved to PR 025** as `Vendor.SignerMismatch`, so the rule has one owner and wave 2 stays parallel. (Outline §2 updated.)
- *Hand-synced list:* the place list (Temp, AppData...) also exists in `Get-BkOrigin` (`$clutterFolders`, `$tooBroad`) for a different question (which folders can own files). Not merged: Origin uses this session's environment folders, Location must match other users' and 8.3 paths by pattern. Noted in both helps' wording, not shared.
- *Duplicated code check (memory: proactive helpers):* the "is under folder" step of `Get-BkOrigin` is not repeated here (patterns, not folder prefixes). Nothing else in `Private/Helpers` does these checks.
- Shallow module, temporal decomposition, pass-through, split ownership, importable internals: none (three private functions, each owning its rules).

**Security:** the risk is a false "clean": a check that silently gives nothing on a malicious file. Handled: every "nothing" path is either a missing input (listed by PR 027 as not checked) or a stated rule; the catalog-signed and owned-AppData exemptions each have a test and a mutation.
**Realistic failure:** a legitimate per-user install (VS Code, Teams, Spotify in `AppData\Local\Programs`) flagged as malicious. Handled by the owner exemption; when the owner list wasn't read, AppData gives nothing rather than a false hit.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| High | signer vs company needs a vendor-name rule PR 025 also needs: two copies, or a cross-wave dependency | moved to PR 025 (`Vendor.SignerMismatch`) |
| High | location from `File.Path` only would miss a host program copied to a writable folder (`File` is `$null` for hosts) | paths from `StartMethods.ProgramFiles`, hosts included |
| Medium | a consonant-run "random" rule false-hits Windows names (`SgrmBroker`, `MpCmdRun`) | random check limited to user-writable places, 8+ characters (10+ for the consonant rule); tests list names that must not hit |
| Medium | `AppData\Local\Temp` would give both Temp and AppData | each path takes its first place; order is an anchor and a mutation |
| Medium | "no owner" is wrong when the owner list wasn't read | empty `InstalledPrograms` gives nothing for owner checks (family contract) |
| Low | renamed signed setup files would read as malicious | NameMismatch is Low when the signature is valid |
| Low | an unknown future signature status | `Signature.Unverified` Low, status in Detail |

Error handling: no `try`/`catch` needed (no reads); missing parts return early.

### 3. Tests
Every branch in §2 has a row in §5; each anchor has a mutation. Expected values come from the rule tables above (PLAN §4.3 and the outline), not from the code. The SgrmBroker, VS Code and GUID cases are the false-positive guards. Tests use only made-up paths and fake cards, no adapter mocks needed.

### 4. Performance
Per card: a handful of program files, five regexes and two name tests each; no loops over the scan. Microseconds per card; for a whole scan (PR 030, ~600 rows) well under a second. No caching.

---

## Decisions made for you
| Decision | Why | Reverse at the epic test by |
|---|---|---|
| Indicators say how bad (Severity), never points (outline §1) | scoring is tuned in one place (PR 027) | |
| Signer vs CompanyName moved to PR 025 | one owner for the vendor-name rule, and the wave stays parallel | asking for it back under `Signature.` |
| "No window" left out of "hidden" (outline §4) | not collected | |
| Severities: Recycle Bin, changed-after-signing High; unsigned, not trusted, Temp, Public, ProgramData root, unowned AppData, recent, hidden Medium; renamed-but-signed, unverifiable, random names Low | Temp is Medium, not High: Windows Update and installers briefly run signed helpers from Temp | naming a different severity |
| Owned AppData programs give nothing | per-user installs are normal | |
| "Recent" means under 7 days | a week covers "since the problem started" without catching every update | another number |
| Random-looking: 8+ letters/digits that are hex (with a digit and a letter), or 10+ with a run of 6 consonants; only in writable places | measurable and testable; avoids Windows names | another rule |

## 12. PR review

(empty until the PR is reviewed)

---

**Usage:**
