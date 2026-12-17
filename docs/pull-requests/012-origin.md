# PR 012: which installed program or Store app a file belongs to

**Status:** ✅ Implemented and self-reviewed (§11 plan, §12 PR); merged into `epic/02-enrichment`. You test it with Epic 02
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

Two functions, so the matching is a pure function tested with plain lists, and the card (PR 016, after the epic split) reads the registry once even when it asks about several files.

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
| A folder too broad to mean anything (`C:\` or a share root `\\server\share`, `C:\Users`, the Windows folder, `System32`, `SysWOW64`, the Installer cache, `Program Files` and `Common Files`, `ProgramData`, Public, your profile, `AppData` and its `Local`, `LocalLow`, `Roaming`, `Local\Programs`) | never matches, so `MsiExec.exe` (in System32) as an uninstaller or `C:\Program Files` as a location can't claim every file |
| A folder in a place where unrelated files gather (Temp, Downloads, Desktop, or inside them) | never matches: an installer once run from Downloads can't vouch for everything there. Only the default Downloads and Desktop folders are known; a redirected (OneDrive) Desktop isn't |
| A hidden system component (`IsHidden`) | can own files: a runtime Settings doesn't list is still the owner |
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
| `src/BloatKiller/Private/Helpers/ConvertTo-BkWindowsPath.ps1`, `Test-BkFullPath.ps1` + tests | new (§12): path clean-up and the full-path test, shared with `Resolve-BkExecutablePath` |
| `src/BloatKiller/Private/Helpers/Resolve-BkExecutablePath.ps1` | uses the two shared helpers instead of its own copies |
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
---

## 12. PR review (self-review, per docs/WORKFLOW.md)

Reviews run: built-in code review (high), then standards and spec review by two read-only sub-agents. Nothing was run against your machine.

### Code review: fixed (commit `ca519e9`)
| Finding | Fix |
|---|---|
| An uninstaller or icon in Downloads or Temp made its program the "owner" of every file there, hiding PLAN §4.3's "no installed owner" warning sign | Temp, Downloads, Desktop and folders inside them never claim files; more broad folders added (`C:\Users`, Public, Common Files, the Installer cache) |
| The icon and uninstaller folders claimed files even when the program had a valid install location (the plan says they are fallbacks) | Only the first usable source counts |
| A two-part folder name is a package family, not a full name; any folder called `WindowsApps` was taken for the Store | `PackageFamilyName` for those, and only under SystemApps or the app-alias folder |
| The file path wasn't cleaned up like the program folders (`C:/...`, `%ProgramFiles%`) | Cleaned the same way |
| An empty program list arriving as `$null` failed to bind | Accepted |
| In 32-bit PowerShell the Uninstall keys are redirected | `Get-BloatInfo` (PR 016, after the epic split) will refuse 32-bit PowerShell like `Invoke-BloatScan`; noted in the epic outline |
| The job-timeout change isn't origin work | Kept here and listed in §4: the suite hung once (about 55 minutes) while testing this PR, and the only test that waits on another process now fails after 120 s instead. Not reproduced since; every later run took 1 to 3 minutes |

Found while testing, before the review: a bare uninstaller name (`MsiExec.exe`) gave an empty folder, which every path "starts with", so one MSI program claimed every file. Only full paths count now.

### Standards review
| Finding | Outcome |
|---|---|
| The "clean up a path, read `/` as `\`" step was copied from `Resolve-BkExecutablePath`, and the two files disagreed on what a full path is | **Fixed:** shared helpers `ConvertTo-BkWindowsPath` and `Test-BkFullPath`, used by both; the "drive or share root is too broad" rule stays in `Get-BkOrigin` |
| "Folder of a file" written twice; eight near-identical value reads in `Get-BkInstalledProgram` | **Fixed:** local `$parentOf` and `$text` |
| Unclear names `$normal`, `$gathering` | **Renamed** `$broadFolder`, `$clutterFolders` |
| Help said "no system access" though folder locations come from the environment | **Reworded** |
| `$newOrigin` takes a hashtable, not named parameters; Store detection could be its own helper | **Kept:** same pattern as the scheduled-task `$newAction`; Store detection is short, sectioned and tested |

### Spec review
| Finding | Outcome |
|---|---|
| `AppData` itself (and `LocalLow`) wasn't too broad, so a program claiming `AppData` would own Temp | **Fixed** and tested |
| A network share root counted as a usable folder | **Fixed:** too broad, like a drive root; a folder inside a share still works |
| Hidden system components owning files, and the default-only Downloads/Desktop, weren't stated | **Documented** in §3 and the help |
| `SysWOW64` and `Local\Programs` were in the code but not §3 | **Added** to §3 |

### Mutation testing (each broke at least one test)
deeper-wins removed; location-over-icon removed; name order reversed; broad-folder guard removed; folder compared without the trailing `\`; Store check removed; case-sensitive comparison; date format changed; update entries kept; 32-bit flag wrong; clutter guard removed; fallback-only removed; file path not cleaned; family folders anywhere; `C:\Users` and Common Files removed; `AppData`/`LocalLow` removed; share-root check removed; full-path test loosened; `/` not normalised.

One survivor, removed: stripping the icon index (`,0`) made no difference, because the folder ends at the last `\`, so the code was dropped.

### Not testable here (your Epic 02 test checks it)
Real Uninstall entries: how well real programs' folders match their files, and whether common programs show their owner.
