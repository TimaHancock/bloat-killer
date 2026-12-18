# PR 009: program path and display name for Store-app startup entries

**Status:** ✅ Implemented and self-reviewed (§11 plan, §12 PR); merged into `epic/01-collectors`, waiting for your Epic 01 re-test
**Branch:** `pr/009-packaged-startup-details`, merging into `epic/01-collectors`
**Phase:** 1, second half of the fix for Epic 01 test step 3
**Goal:** PR 008 lists each Store-app startup entry with its On/Off state, named after its package and with no program path. This PR adds:
1. **the program it runs** (`ExecutablePath`), so Phase 2 can check its signature like every other entry;
2. **the name Task Manager shows**, so your comparison matches name for name;
3. **no entries for apps that are no longer installed** (PR 008 code review: leftover keys).

> **Read-only.** The AI runs only mocked tests; nothing on your machine was read to build this.

---

## 1. How, using documented sources

```
SystemAppData\<family>\<TaskId>  (PR 008)
   │
   ├─ Get-BkPackage <family>  ──►  installed for this user?  no ──► entry dropped (verbose)
   │     GetPackagesByPackageFamily + GetPackagePathByFullName (kernel32, documented)
   │     → FullName, InstallPath
   │
   ├─ Get-BkFileText <InstallPath>\AppxManifest.xml
   │
   ├─ ConvertFrom-BkStartupTaskManifest (pure)  ──►  the StartupTask with this TaskId:
   │     Executable (from its Extension, else its Application), and display-name
   │     candidates: the task's, the app tile's (VisualElements), the package's
   │
   └─ DisplayName "ms-resource:..."  ──►  Resolve-BkIndirectString
         SHLoadIndirectString("@{FullName?ms-resource://...}") (shlwapi, documented)
```

| Piece | Kind | Notes |
|---|---|---|
| `Get-BkPackage -FamilyName` | **adapter** (new) | The main package of that family installed for the current user: `{ FullName; InstallPath }`, or `$null` if none. Which package (main, newest) is chosen by the helper `Select-BkMainPackage`; a family with only resource packages throws. Windows API errors are thrown |
| `Get-BkFileText -Path` | **adapter** (new) | A file's text; `$null` if the file is missing; other errors thrown. Same contract as `Get-BkRegistryKey` |
| `Resolve-BkIndirectString -Text` | **adapter** (new) | `SHLoadIndirectString`; `$null` when Windows can't resolve it |
| `Initialize-BkNativeMethod` | adapter-private (new) | Compiles the three Windows API declarations once per session (`Add-Type`), shared by the two native adapters |
| `Select-BkMainPackage -FullName -FamilyName` | **helper** (new in §12, no system access) | From the full names Windows lists for a family: the main package (empty resource ID), newest version first; throws if there is none |
| `ConvertFrom-BkStartupTaskManifest -Manifest -TaskId -PackageName -PackageFullName` | **helper** (new, no system access) | Parses the manifest XML, ignoring namespace prefixes (`uap5:` and `desktop:` both exist). Returns `{ Executable; DisplayNames; UsesExternalLocation }` or `$null` if the task isn't declared. `DisplayNames` lists the candidates in order, each either literal or already in the full `@{FullName?ms-resource://...}` form (shape changed during implementation, §12) |

## 2. What the entry gets

| Property | Value |
|---|---|
| `Name` | the first that can be had of: the StartupTask's `DisplayName`, the app tile's `DisplayName` (VisualElements), the package's `DisplayName`, each resolved if it's a resource; else the package name (PR 008's value) |
| `ExecutablePath` | `<InstallPath>\<Executable>`; `$null` for a sparse package (its program lives outside the package folder) |
| `Command`, `Arguments` | still `$null` (a startup task has no command line) |
| `IsQuoted` | still `$null` |

## 3. Behaviour

| Situation | Handling |
|---|---|
| Family not installed for this user | entry dropped, verbose "not installed" |
| `Get-BkPackage` throws, manifest missing, unreadable or empty, XML invalid, task not in the manifest | entry kept as PR 008 left it (package name, no path), verbose naming the reason |
| Display name can't be resolved | next candidate (app tile, package, then package name), path kept, verbose |
| Sparse package (`AllowExternalContent`) | display name as usual, `ExecutablePath = $null`, verbose |
| `Executable` missing in the manifest | `ExecutablePath = $null` |

## 4. Files
| File | Change |
|---|---|
| `src/BloatKiller/Private/Adapters/Initialize-BkNativeMethod.ps1` + test | new (test added in §12) |
| `src/BloatKiller/Private/Adapters/Get-BkPackage.ps1` + test | new |
| `src/BloatKiller/Private/Adapters/Get-BkFileText.ps1` + test | new |
| `src/BloatKiller/Private/Adapters/Resolve-BkIndirectString.ps1` + test | new |
| `src/BloatKiller/Private/Helpers/ConvertFrom-BkStartupTaskManifest.ps1` + test | new |
| `src/BloatKiller/Private/Helpers/Select-BkMainPackage.ps1` + test | new (§12) |
| `tests/Fixtures/Manifests/*.xml` | made-up manifests (`uap5`, `desktop`, resource names, missing executable, sparse) |
| `tests/Fixtures/StartupRegistry.json` | an uninstalled family's task |
| `src/BloatKiller/Private/Collectors/Get-BkStartup.ps1` + test | section 6 uses them |
| `CHANGELOG.md`, `BloatKiller.psd1` | 0.7.1 |

## 5. Out of scope
- Startup tasks declared in a manifest that have no `State` key yet (PR 008 §12 known gap): only if your re-test shows one missing.
- Signatures and publishers of the program: Phase 2.

## 6. Tests
| Area | Checks |
|---|---|
| Helper | `uap5` and `desktop` namespaces; Executable from the Extension, else the Application; DisplayName literal vs `ms-resource:` in its three forms (`Name`, `/Res/Name`, `//Pkg/Res/Name`); task not declared → `$null`; package DisplayName fallback |
| Adapters (real Windows, nothing of yours) | `Get-BkPackage` with a made-up family name → `$null`; `Get-BkFileText` on TestDrive files (text, missing → `$null`); `Resolve-BkIndirectString` on a made-up string → `$null` and on a plain non-indirect string → itself |
| Collector (adapters faked) | Name and path filled; not installed → dropped; each failure → kept with PR 008 values plus verbose; resource name resolved; resolution fails → fallback |
| Mutation | not-installed check removed; fallback order swapped; Executable not joined to InstallPath |

## 8. Questions (decided for you; see §11)
1. Drop entries whose app isn't installed, rather than list them flagged?
2. Resolve resource display names now (more native code), rather than fall back to the package name?

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Decisions made for you (reversible at the re-test)
| Question (§8) | Decision | Why |
|---|---|---|
| 1. Drop entries whose app isn't installed | **Drop**, with a verbose message | Task Manager doesn't list them and nothing can start them; listing them would put false rows in your comparison and give later phases something to "disable" that does nothing |
| 2. Resolve resource display names now | **Yes** | Matching Task Manager's names is the test criterion, and Store manifests commonly use `ms-resource:` names. If resolution is blocked, the fallbacks keep the entry readable |

### Scope challenge
- **Already exists:** the PR 008 section (registry, state, `$newItem`), `Read-BkRegistryKey`, the adapter and fixture patterns. Nothing in the module talks to the package system or reads XML yet.
- **Complexity check: 15 files, 5 new functions.** That's over the line (8 files or 2 new units), so here is the smaller arrangement considered: drop display-name resolution (`Resolve-BkIndirectString`, its test, and fold the native setup into `Get-BkPackage`), which saves 3 files. **Not taken**, per decision 2. The rest is irreducible: each adapter wraps one system boundary, the parser is pure so it can be tested without faking, and every new file except the native setup has a test.
- **Distribution:** none. Native declarations are compiled in memory with `Add-Type`; nothing new is shipped.

### 1. Architecture
**Two shapes:**

| | A (plan): thin adapters plus a pure manifest parser, joined in the collector | B: one deep adapter `Get-BkPackageStartupTask -Family -TaskId` returning `{ Name; ExecutablePath }` |
|---|---|---|
| Interface | three adapters and one helper | one call |
| Parsing and fallback rules | in a pure helper, tested directly with fixture manifests | inside an adapter, which every collector test fakes, so the rules would go untested |
| PLAN §8 (adapters thin, logic testable) | kept | broken |

**Pick: A.** B hides more behind less, but what it hides is exactly the logic that needs testing. The collector keeps the orchestration (a few lines), and the parser keeps the knowledge of manifests.

**Red flags:**
| # | Flag | Finding | Fix |
|---|---|---|---|
| 2 | Information leakage | The rule for building an `ms-resource` lookup string could spread to callers | It lives only in the parser, which returns a ready-to-resolve string |
| 2 | Information leakage | The package full-name format (to skip resource packages) | Only in `Select-BkMainPackage` (moved from `Get-BkPackage` in §12) |
| 6 | Two ways to do one task | `Get-BkFileText` vs a direct `Get-Content` in some later collector | Its help says it is how collectors read files, like the other adapters |
| 1, 3, 4, 5, 7, 8 | — | None | — |

**Security:** read-only. The manifest is parsed with external entity resolution off (`XmlResolver = $null`), so a crafted manifest can't make the parser fetch files or URLs.

**Realistic failure:** a company policy (Constrained Language Mode, WDAC or AppLocker) blocks `Add-Type`. Then the native adapters throw, every packaged entry keeps its PR 008 values, and `-Verbose` says why. The scan itself is unaffected. Tested by faking a throwing `Get-BkPackage`.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| Medium | `GetPackagesByPackageFamily` for a family that's not installed: success with count 0, or an "app model" error code, depending on the build | Both mean `$null`; any other error code is thrown |
| Low | `Executable` is relative and may use `/` | Joined with `\`, slashes normalised |
| Low | One manifest can declare several startup tasks | Selected by `TaskId`, tested with two tasks in one manifest |
| Low | A manifest with a `DOCTYPE` | Load fails with resolution off; that's handled as "invalid XML": entry kept, verbose |

### 3. Tests
Every §6 row names a test. Added from this review: two tasks in one manifest; a throwing `Get-BkPackage` (the policy-blocked case); `/` in `Executable`.

### 4. Performance
Per packaged entry: one native lookup, one manifest read (tens of KB), one XML parse, and maybe one resource lookup. That's milliseconds each, for an entry count that is likely tens (**unknown**). One-off cost: compiling the native declarations, **unknown** on your machine (typically under a second); it happens only when there are packaged entries, and Startup's `-Verbose` timing will show it.

### Build order
1. Parser and its tests (pure)
2. `Get-BkFileText`, native setup, `Get-BkPackage`, `Resolve-BkIndirectString`, each with tests
3. Collector integration and tests
4. 0.7.1, CHANGELOG, gates, mutation, then PR review
---

## 12. PR review (self-review, per docs/WORKFLOW.md)

Reviews run: built-in code review (high), then standards and spec review by two read-only sub-agents. Nothing was run against your machine; both sub-agents ran only the mocked tests.

### Code review: fixed (commit `b65da1f`)
| Finding | Fix |
|---|---|
| A sparse package (manifest with `AllowExternalContent`) runs a program from the app's own folder, so joining `Executable` to the package folder gives a wrong path | No path for those, with a verbose message; `FakeSparse.xml` tests it |
| Many manifests have no `DisplayName` on the task, and the package name is often generic | The app tile's name (`VisualElements DisplayName`) is tried before the package's |
| When `Add-Type` is blocked, it was retried (and failed) for every family | The failure is remembered for the session and the same error repeated |
| A family whose only listed packages are resource packs could return one of them; two registered versions picked one at random | Resource packs never chosen (throws if only those); the newest version is chosen |
| An empty manifest file produced a confusing XML error | Logged as "Manifest is empty" |
| `ms-resource:///Res/Name` (empty authority) was passed through unchanged | Treated as this package's resource |
| The help didn't say how packaged entries are identified | "identified by `Source` alone": its `Name` changes with the display language |

### Standards review
| Finding | Outcome |
|---|---|
| `Get-BkPackage` held logic (choosing the package) no test could reach, against PLAN §8 "thin adapters" | **Fixed:** moved into the pure helper `Select-BkMainPackage`, with fixture tests (resource packs skipped in any order, newest by number so 10 beats 9, resource-only throws) |
| The `Initialize-BkNativeMethod` test always skipped in the full suite (another test compiles the type first) | **Fixed:** the test now runs in a fresh PowerShell process (a background job), so it runs every time; full suite: 458 passed, 0 skipped |
| The package folder path was built in two places | **Fixed:** computed once (`Root`) |
| Missing final newline; two test-layout nits | **Fixed** |
| Two adapter tests call real Windows APIs (`GetPackagesByPackageFamily`, `SHLoadIndirectString`) | **Kept, for you to confirm:** they ask only about a made-up family name and a made-up resource string, so nothing about your installed apps is looked up or revealed. Faking them would test nothing |
| `$script:BkNativeMethodError` is the module's first script-level state | **Kept:** the commented reason is that a blocked compile fails the same way every time |
| The packaged section makes `Get-BkStartup` long (about 80 lines in two scriptblocks); could become its own helper | **Not done:** nothing else uses it; revisit if Phase 2 needs it |

### Spec review
| Finding | Outcome |
|---|---|
| This doc, the help and the CHANGELOG lagged the code (status, fallback order, sparse and empty manifests, resource-only families, new files, identity by `Source`) | **Fixed** in §1–§4, the `Get-BkStartup` help, the CHANGELOG and a note in PR 004 §3 |
| Beyond the plan: `ms-resource:Res/Name` (relative with a folder) handled; the package looked up once per family, not per entry; any `DOCTYPE` refused | **Kept:** each is tested and stricter or cheaper than planned |
| Mutation testing not recorded | Recorded below |

### Mutation testing (each broke at least one test)
not-installed entries kept; path not joined; only the first name candidate tried; package looked up per entry; fallback order swapped; Application fallback removed; bare resource not under `Resources`; `DOCTYPE` allowed; app tile name skipped; `///` passed through; sparse path joined anyway; empty manifest parsed; slashes kept; blocked compile retried; oldest version picked; resource packs not skipped; versions compared as text; resource-only family not thrown; package folder and program joined without `\`.

### Not testable here (your re-test checks it)
`Get-BkPackage` against a real installed package: that the API calls return the right folder. Tests reach only "not installed" and the choice of package from a list of names. At the re-test, an app showing its **real name and a `C:\Program Files\WindowsApps\...` path** proves it.