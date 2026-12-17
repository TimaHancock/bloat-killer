# PR 012: which installed program or Store app a file belongs to

**Status:** 🔍 Implemented; in PR review (§12)
**Branch:** `pr/012-origin`, merging into `epic/02-enrichment`
**Phase:** 2 (Epic 02)
**Goal:** the **Origin** section of the context card (PLAN §4.1): for a program file, the installed program that owns it, as Settings → Apps lists it (name, publisher, version, install date, folder; MSI or not; for all users or just you), or the Store package it came from. Nothing found is an answer too: a running program with no installed owner is one of PLAN §4.3's warning signs (Phase 3).

> **Read-only.** The AI runs only mocked tests on made-up registry data.

---

## 1. Pieces

```
Get-BkInstalledProgram                      (Enrich, new: reads the system)
   Uninstall keys:  HKLM  ...\CurrentVersion\Uninstall\*          Machine
                    HKLM  ...\WOW6432Node\...\Uninstall\*        Machine, 32-bit
                    HKCU  ...\CurrentVersion\Uninstall\*          User
   → one BloatKiller.InstalledProgram per entry Settings would show

Get-BkOrigin -Path <file> -Program <list>   (Enrich, new: no system access)
   1. under \WindowsApps\<full name>\, or a family-named folder in SystemApps
      or the app-alias folder                                   → Store package
   2. the program whose folder holds the file, the deepest match wins:
        InstallLocation; only if unusable, the folder of DisplayIcon, then of the uninstaller
   3. nothing → $null
```

Two functions, so the matching is a pure function tested with plain lists, and the card (PR 015) reads the registry once even when it asks about several files.

## 2. Output

**`BloatKiller.InstalledProgram`:** `Name`, `Publisher`, `Version`, `InstallDate` (a date, or `$null`), `InstallLocation`, `DisplayIcon`, `UninstallString`, `Scope` (`Machine` or `User`), `Is32Bit`, `IsMsi` (installed by Windows Installer), `IsHidden` (a system component Settings doesn't list), `Source` (the key).

**`BloatKiller.Origin`:**

| Property | Example | Notes |
|---|---|---|
| `Kind` | `Program` or `StorePackage` | |
| `Name`, `Publisher`, `Version` | `Fake Suite`, `Fake Vendor Ltd`, `1.2` | for a package: its name and version from the folder name, no publisher |
| `InstallDate` | `2026-03-01` | `$null` when not recorded |
| `InstallLocation` | `C:\Program Files\FakeVendor` | the folder that matched |
| `Scope`, `IsMsi` | `Machine`, `True` | `$null` for a package |
| `PackageFullName` | `Contoso.FakeChat_1.2.3.0_x64__8fakepub01` | packages under `WindowsApps` |
| `PackageFamilyName` | `Contoso.FakeShell_8fakepub01` | packages known only by a family-named folder (SystemApps, the app-alias folder) |
| `MatchedBy` | `InstallLocation`, `DisplayIcon`, `UninstallString`, `PackageFolder` | how sure to be: the first is strongest |
| `Source` | the Uninstall key | `$null` for a package |

## 3. Behaviour
| Situation | Handling |
|---|---|
| Entry without `DisplayName`, or an update with `ParentKeyName` | skipped: Settings doesn't list it either |
| A folder too broad to mean anything (`C:\`, `C:\Users`, the Windows folder, `System32`, the Installer cache, `Program Files` and `Common Files`, `ProgramData`, Public, your profile, `AppData`) | never matches, so `MsiExec.exe` (in System32) as an uninstaller or `C:\Program Files` as a location can't claim every file |
| A folder in a place where unrelated files gather (Temp, Downloads, Desktop, or inside them) | never matches: an installer once run from Downloads can't vouch for everything there |
| A bare name (uninstaller `MsiExec.exe`) | no folder, never matches |
| Two programs match | the deeper folder wins; same depth: `InstallLocation` before icon before uninstaller, then by name |
| `InstallDate` not `yyyyMMdd` | `$null` |
| An Uninstall key unreadable | skipped with a verbose message (`Read-BkRegistryKey`) |
| A family-named folder (`Name_PublisherId`) | a package only under SystemApps or the app-alias folder: `PackageFamilyName`, `Version $null`. Elsewhere it's an ordinary folder |

## 4. Files
| File | Change |
|---|---|
| `src/BloatKiller/Private/Enrich/Get-BkInstalledProgram.ps1` + test | new |
| `src/BloatKiller/Private/Enrich/Get-BkOrigin.ps1` + test | new |
| `tests/Fixtures/UninstallRegistry.json` | made-up Uninstall entries |
| `tests/Unit/Private/Adapters/Initialize-BkNativeMethod.Tests.ps1` | a 120 s limit on its fresh-process job (§12: the suite hung once while testing this PR) |
| `CHANGELOG.md`, `BloatKiller.psd1` | 0.9.0 |

## 5. Out of scope
- Other users' per-user installs (their `HKCU` isn't loaded): an item found under another profile shows no owner.
- A Store package's publisher display name (needs its manifest; PR 009's reader could add it later if the card needs it).
- Bundles ("installed at the same time as"): Phase 3 compares `InstallDate`s.

## 6. Tests
| Area | Checks |
|---|---|
| `Get-BkInstalledProgram` (registry faked) | all three keys read with Scope and `Is32Bit`; fields mapped; `InstallDate` parsed or `$null`; MSI and hidden flags; no-name and update entries skipped; an unreadable entry skipped with verbose |
| `Get-BkOrigin` (plain lists) | Store path (5-part and 2-part names); location match; deeper wins; icon `"path",0` and uninstaller fallbacks; broad folders never match (MsiExec, `Program Files`); a sibling folder with the same prefix (`FakeVendor2`) doesn't match; case-insensitive; no match → `$null` |
| Mutation | deeper-wins removed; broad-folder guard removed; prefix check without `\`; Store check after programs; date format |

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Scope challenge
- **Already exists:** `Read-BkRegistryKey`, `Split-BkCommandLine` (uninstaller command), `ConvertTo-BkExpandedPath`, the JSON registry fixture loader. `Get-BkPackage` (PR 009) is not needed: the folder name already names the package.
- **Complexity:** 7 files, 2 new functions, at the line, not over it.
- **Distribution:** none.

### 1. Architecture
**Two shapes:**

| | A (plan): list programs once, match with a pure function | B: `Get-BkOrigin -Path` reads the registry itself |
|---|---|---|
| Card with several files (program, its DLL, its updater) | one registry pass | one pass per file |
| Testing the matching | plain lists | registry fakes for every case |

**Pick: A.** The matching rules are where mistakes hide, and A tests them without fakes.

**Red flags:**
| # | Flag | Finding | Fix |
|---|---|---|---|
| 2 | Information leakage | The "too broad folder" list could be wanted by Phase 3's location checks | Lives in `Get-BkOrigin` for now; Phase 3 moves it to a shared place if it needs the same list |
| 8 | Hand-synced list | The three Uninstall keys | One table in `Get-BkInstalledProgram` |
| others | — | None | — |

**Security:** read-only registry reads.

**Realistic failure:** a vendor writes `InstallLocation = C:\Program Files` (it happens). Handled by the broad-folder guard; tested.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| Medium | Prefix matching `C:\Program Files\FakeVendor` would also claim `C:\Program Files\FakeVendor2\x.exe` | Compare with a trailing `\` |
| Low | `DisplayIcon` carries an icon index (`"C:\x\app.exe",0`) | Strip `,N` before taking the folder. (Dropped in implementation: the folder ends at the last `\`, so the index never matters; a mutation check proved the strip did nothing) |
| Low | Values can have quotes, `%VARIABLES%`, a trailing `\` | Normalised with `ConvertTo-BkExpandedPath` |

### 3. Tests
Every §6 row names a test. Added from this review: the sibling-prefix case; `InstallLocation = C:\Program Files`.

### 4. Performance
Listing programs: one read per Uninstall entry, typically a few hundred (**unknown** here) at about 2 ms each (PR 007's measurement): around a second, once per card. Matching: a loop over the list per file, negligible.
