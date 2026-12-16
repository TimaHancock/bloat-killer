# PR 003 — Service collector

**Status:** 🟢 Implemented and PR-reviewed (§12); merging into `epic/01-collectors`. You test it at the Epic 01 handoff
**Branch:** `pr/003-service-collector`, merging into `epic/01-collectors`
**Phase:** 1 (skeleton + collectors)
**Goal:** A read-only snapshot of every Windows service. For each one it records what it is, how it starts, which account it runs as, which file actually runs (including the DLL inside a shared `svchost.exe`), and which services depend on it. Phase 4 needs that last part to warn before disabling anything.

> **Read-only.** Nothing is started, stopped or reconfigured. The AI runs only mocked tests; you do the first real run (§8).

---

## 1. Data sources

### 1.1 CIM `Win32_Service` (one query, via the existing `Get-BkCimInstance`)
| Property | Used for |
|---|---|
| `Name`, `DisplayName`, `Description` | identity |
| `State` | Running / Stopped / Start Pending / ... |
| `StartMode` | Auto / Manual / Disabled / Boot / System |
| `PathName` | the raw command line Windows runs (needs parsing, §2) |
| `ProcessId` | links to the process collector (0 when stopped) |
| `StartName` | the account it runs as (LocalSystem, LocalService, ...) |
| `AcceptStop` | whether the service accepts a stop request (Phase 4) |

### 1.2 Registry `HKLM:\SYSTEM\CurrentControlSet\Services\<Name>` (new adapter)
CIM doesn't reliably expose these, but the services console (`services.msc`) shows them:

| Registry item | Becomes | Shown in services.msc as |
|---|---|---|
| `DelayedAutostart` = 1 | `StartType = AutomaticDelayed` | "Automatic (Delayed Start)" |
| `TriggerInfo` subkey exists | `HasTriggers = $true` | "... (Trigger Start)" |
| `DependOnService` (multi-string), plus members of each `DependOnGroup` load-order group (revised in §12) | `RequiredServices` | Dependencies tab, top list |
| `Parameters\ServiceDll` | `ServiceDll` | not shown; the real code inside a shared `svchost.exe` |

**New adapter: `Get-BkRegistryKey -Path`.** It returns plain data:
`{ Path; Values = @{ name = value }; SubKeyNames = @(...) }`, or `$null` if the key doesn't exist.
- Using plain data (not a live `RegistryKey` object) makes it easy to fake with JSON fixtures.
- The startup collector (PR 004) reuses it for Run keys.
- It reads only. It opens keys read-only and never creates, writes or deletes them.

Cost: about one registry read per service, plus one more for each `svchost` service. That's roughly 400 fast reads, probably 1–2 s on 5.1. Only your own run (§8) will show the real speed. Mocked tests can't measure it.

---

## 2. New helper: `Split-BkCommandLine`
Service paths (and later Run keys and scheduled-task actions) are command lines, not clean file paths. A pure function, with no system access, splits one into `ExecutablePath` + `Arguments`:

| Input | ExecutablePath | Arguments |
|---|---|---|
| `"C:\Program Files\Fake\svc.exe" -run` | `C:\Program Files\Fake\svc.exe` | `-run` |
| `C:\Windows\system32\svchost.exe -k netsvcs -p` | `C:\Windows\system32\svchost.exe` | `-k netsvcs -p` |
| `C:\Program Files\Fake Tools\FakeSvc.exe /bg` (**unquoted, with spaces**) | `C:\Program Files\Fake Tools\FakeSvc.exe` | `/bg` |
| `%SystemRoot%\System32\fake.exe` | `C:\Windows\System32\fake.exe` (env vars expanded) | |
| `\SystemRoot\System32\fake.exe` | `C:\Windows\System32\fake.exe` | |
| `\??\C:\Fake\fake.exe` | `C:\Fake\fake.exe` | |
| `C:\Fake\noext arg` (no `.exe`) | `C:\Fake\noext` (first token) | `arg` |
| empty / `$null` | `$null` | `$null` |

**Unquoted paths:** Windows itself takes the *first* `.exe` it reaches. The helper does the same: it takes the shortest prefix ending in `.exe`, `.com`, `.bat` or `.cmd`.

Phase 3 will separately flag unquoted paths with spaces, because they're a known security weakness. The helper outputs `IsQuoted` so that later check is easy.

**New folder:** `src/BloatKiller/Private/Helpers/`, for pure utility functions used by more than one collector. It's mirrored as `tests/Unit/Private/Helpers/`.

---

## 3. Output: one `BloatKiller.Service` object per service

| Property | Type | Example | Notes |
|---|---|---|---|
| `Name` | string | `FakeVendorUpdateSvc` | the short (key) name |
| `DisplayName` | string | `FakeVendor Update Service` | |
| `Description` | string | | may be `$null` |
| `State` | string | `Running` | |
| `StartType` | string | `AutomaticDelayed` | `Automatic`, `AutomaticDelayed`, `Manual`, `Disabled`, `Boot`, `System` |
| `HasTriggers` | bool | `True` | starts on an event (device plugged in, network change, ...) |
| `Account` | string | `LocalSystem` | |
| `ProcessId` | int | `2140` | `$null` when not running |
| `BinaryPath` | string | `"C:\...\svc.exe" -run` | raw, as Windows stores it |
| `ExecutablePath` | string | `C:\...\svc.exe` | parsed (§2) |
| `Arguments` | string | `-run` | |
| `IsSharedProcess` | bool | `True` | runs inside `svchost.exe` |
| `SvchostGroup` | string | `netsvcs` | the `-k` value; `$null` if not svchost |
| `ServiceDll` | string | `C:\Windows\System32\fake.dll` | env vars expanded; `$null` if not svchost |
| `IsPerUserService` | bool | `True` | see §4 |
| `CanStop` | bool | `True` | |
| `RequiredServices` | string[] | `FakeBaseSvc` | services this one needs |
| `DependentServices` | string[] | `FakeAddonSvc` | services that need this one (worked out across the whole snapshot) |

---

## 4. Edge cases

| Case | Handling |
|---|---|
| **Per-user services** (e.g. `FakeUserSvc_3f2a1`): Windows creates a copy of a template service for each signed-in user | Instance: `IsPerUserService = $true` when the name is `<template>_<hex>` *and* the template exists in the snapshot. **Revised in §12:** the registry `Type` bit `0x80` decides instead. The template is listed as normal |
| **Registry key missing** (service removed during the scan) | Registry-based fields become `$null`/`$false`; the service is still listed |
| **Registry access denied** on one service key | Caught **per service**, so one locked key doesn't fail the scan. Fields stay `$null` and a `Write-Verbose` message names the key |
| **`PathName` empty** | `BinaryPath`/`ExecutablePath`/`Arguments` are `$null` |
| **`ServiceDll` directly under the service key** (some older services) rather than under `Parameters` | Checks `Parameters\ServiceDll` first, then the service key itself |
| **Dependency points at a service that isn't in the snapshot** | Kept in `RequiredServices` as-is (it may be a driver; see §6) |
| **Stopped service** | `ProcessId = $null` (CIM reports 0) |
| **CIM query fails** | Throws `Could not query Win32_Service: ...` |

---

## 5. Files

| File | Purpose |
|---|---|
| `src/BloatKiller/Private/Adapters/Get-BkRegistryKey.ps1` | Read-only registry adapter |
| `src/BloatKiller/Private/Helpers/Split-BkCommandLine.ps1` | Command-line parser (no system access) |
| `src/BloatKiller/Private/Helpers/ConvertTo-BkExpandedPath.ps1` | Path normaliser shared by the parser and `ServiceDll` (added in §12) |
| `src/BloatKiller/Private/Collectors/Get-BkService.ps1` | The collector |
| `tests/Fixtures/Win32_Service.json` | **Made-up** services |
| `tests/Fixtures/ServiceRegistry.json` | **Made-up** registry data for those services, keyed by path |
| `tests/Unit/Private/Adapters/Get-BkRegistryKey.Tests.ps1` | Adapter tests (see note) |
| `tests/Unit/Private/Helpers/Split-BkCommandLine.Tests.ps1` | One test per row of the §2 table, and more |
| `tests/Unit/Private/Helpers/ConvertTo-BkExpandedPath.Tests.ps1` | Path normaliser tests (added in §12) |
| `tests/Unit/Private/Collectors/Get-BkService.Tests.ps1` | Collector tests |
| `CHANGELOG.md`, `BloatKiller.psd1` (0.3.0), `PLAN.md` (layout: Helpers) | Housekeeping |

**Note on the registry adapter test:** it can't use your real registry without inspecting the machine. It uses Pester's **`TestRegistry:`** drive instead: a temporary, empty registry key that Pester creates under `HKCU:\Software\Pester` and deletes afterwards. The test writes made-up values there and reads them back. It never looks at `HKLM:\...\Services`.

### Fixture contents (all invented)
| Service | Shows |
|---|---|
| `FakeVendorUpdateSvc` | own process, quoted path with spaces, Automatic (Delayed), LocalSystem, running, requires `FakeBaseSvc` |
| `FakeBaseSvc` | required by the updater, so it has a `DependentServices` entry |
| `FakeSharedSvc` | `svchost.exe -k netsvcs -p`, ServiceDll with a test-owned `%BK_TEST_ROOT%` variable, Manual + trigger start |
| `FakeLegacySharedSvc` | svchost with `ServiceDll` under the service key, not `Parameters` |
| `FakeToolsSvc` | **unquoted** path with spaces |
| `FakeTelemetrySvc` | Disabled, stopped |
| `FakeUserSvc` + `FakeUserSvc_3f2a1` | per-user template and instance |
| `FakeLockedSvc` | registry read throws access denied |
| `FakeGhostSvc` | registry key missing |
| `FakeNoPathSvc` | empty `PathName` |
| `FakeEmptyQuotesSvc` | `PathName` of just `""` (added in §12) |
| `FakeNetProviderSvc` | member of the `FakeNetworkProvider` load-order group the updater requires (added in §12) |
| `FakeOrphan_1a` | looks like a per-user instance by name, but its `Type` says it isn't (added in §12) |

---

## 6. Out of scope
- **Kernel drivers (`Win32_SystemDriver`) are excluded entirely.** Disabling the wrong driver can stop Windows from booting, and this tool will never touch drivers.
- Signature, publisher and file version of `ExecutablePath`/`ServiceDll` go to Phase 2 enrichment.
- Changing services comes in Phase 4.
- Matching services to running processes (CPU/memory per service) waits until `Invoke-BloatScan` (PR 006) brings both collectors together.

---

## 7. Tests (all mocked)

| Area | Checks |
|---|---|
| `Split-BkCommandLine` | Every row in §2, plus `IsQuoted`, extra whitespace, `.com/.bat/.cmd`, args containing `.exe` text (e.g. `foo.exe --log bar.exe`) |
| `Get-BkRegistryKey` | Reads values and subkey names from `TestRegistry:`; returns `$null` for a missing key; expands `REG_EXPAND_SZ`; returns a multi-string as `string[]`; never creates the key it was asked about |
| Collector: start type | Auto, Auto+Delayed, Manual, Disabled, Boot, System map correctly |
| Collector: triggers | `HasTriggers` follows the `TriggerInfo` subkey |
| Collector: svchost | `IsSharedProcess`, `SvchostGroup`, `ServiceDll` from `Parameters`, then the fallback location |
| Collector: dependencies | `RequiredServices` from the registry; `DependentServices` is the reverse across the snapshot |
| Collector: per-user | Instance flagged by the registry `Type` bit; template and look-alike names are not (revised in §12) |
| Collector: failures | Locked key, missing key and empty path each still produce a listed service; CIM failure throws a clear message |
| Collector: queries | One `Win32_Service` query with only the §1.1 properties; registry reads only under `HKLM:\SYSTEM\CurrentControlSet\Services\` |
| Output shape | Type name `BloatKiller.Service`, properties in §3 order |
| Mutation check | As in PR 002, I'll break key logic on purpose (delayed detection, dependency reversal, the unquoted-path rule) and confirm a test fails each time |

---

## 8. How you'll test it yourself (after implementation)
```powershell
# fresh window, from c:\dev\bloat_killer
.\build\Invoke-Tests.ps1
Import-Module .\src\BloatKiller\BloatKiller.psd1 -Force
$svcs = & (Get-Module BloatKiller) { Get-BkService }

$svcs.Count                                              # compare: (Get-Service).Count, which should be the same
$svcs | Group-Object StartType | Sort-Object Count -Descending | Select-Object Name, Count
$svcs | Where-Object StartType -eq 'AutomaticDelayed' | Select-Object -First 5 DisplayName
$svcs | Where-Object HasTriggers | Select-Object -First 5 DisplayName, StartType
$svcs | Where-Object IsSharedProcess | Group-Object SvchostGroup | Sort-Object Count -Descending | Select-Object -First 5 Name, Count
$svcs | Where-Object IsPerUserService | Select-Object -First 5 Name, DisplayName  # names end in _<hex>
```
Spot-check a few in `services.msc`. Pick any service and compare:
- **Startup type**, including "(Delayed Start)" and "(Trigger Start)", against `StartType` and `HasTriggers`
- **Log On As** against `Account`
- **Dependencies tab** against `RequiredServices` / `DependentServices`
- **Path to executable** against `BinaryPath`

---

## 9. Questions for the reviewer
1. Is the new **`Private/Helpers/`** folder for shared pure functions OK?
2. Is it OK to **exclude kernel drivers** permanently, not just for now?
3. **Per-user services:** list both the template and each user instance (as planned), or hide the template?

## 10. Review checklist
- [x] Data sources (§1) and the new registry adapter OK
- [x] `Split-BkCommandLine` rules (§2) OK, with the additions in §11
- [x] Output properties (§3) are the right set
- [x] Edge cases (§4) are complete, with the additions in §11
- [x] Questions in §9 answered (see "Decisions made for you")

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Decisions made for you (reversible at the epic test)
| Question (§9) | Decision | Why |
|---|---|---|
| 1. `Private/Helpers/` folder | **Yes** | `Split-BkCommandLine` is needed by PR 003, 004 and 005. Putting it in one collector's folder would invite a second copy |
| 2. Exclude kernel drivers | **Excluded for this epic.** Making it a permanent §0 ground rule is **raised for you at the epic handoff** | Narrowing scope is safe to do now, but a permanent ground rule is your call (WORKFLOW: ground-rule changes go to you) |
| 3. Per-user services | **List both** the template and each instance, with the instance flagged | Hiding the template would hide its start type, which controls whether new instances are created |

### Scope challenge
- **Already exists:** `Get-BkCimInstance` (PR 002) covers the CIM query, so no new CIM adapter is needed. Nothing covers the registry or command-line parsing.
- **Minimum change:** every planned field earns its place. `DependentServices` is cheap and Phase 4 needs it. Per-user detection is a single rule. Nothing deferred.
- **Complexity check:** 3 new functions (adapter, helper, collector), and 8 code, test and fixture files. That's over the skill's 8-file threshold, but the count follows the agreed one-function-per-file-plus-one-test convention rather than adding moving parts. Each function has a distinct caller (adapter → PR 004; helper → PR 004/005). **Kept as is.**
- **Distribution:** not applicable (an internal function in a local module).

### 1. Architecture
**Data flow:**
```
Get-BkCimInstance Win32_Service ──► one row per service
        │
        ├─► Split-BkCommandLine(PathName) ──► ExecutablePath, Arguments, svchost -k group
        │
        ├─► Get-BkRegistryKey  ...\Services\<Name>             ──► DelayedAutostart, DependOnService, TriggerInfo?
        └─► Get-BkRegistryKey  ...\Services\<Name>\Parameters  ──► ServiceDll   (svchost services only)
                                   │
        all services ──► reverse RequiredServices once (hashtable) ──► DependentServices
```

**Two shapes:**
| | A (plan): generic `Get-BkRegistryKey -Path` returning plain data | B: service-specific `Get-BkServiceRegistryInfo -Name` returning the four fields |
|---|---|---|
| Depth per call | lower (the collector interprets the values) | higher |
| Where the logic lives | collector, which tests exercise through fakes | inside the adapter, which tests **replace**, so the ServiceDll fallback and delayed rule would go untested |
| Reuse | PR 004 Run keys use the same adapter | PR 004 needs a second registry adapter |

**Pick: A.** Adapters must stay dumb so that all logic sits where the mocked tests reach it. The depth lives in `Get-BkService`, whose interface is one call with no parameters.

**Red-flag screen:**
| # | Flag | Finding | Fix |
|---|---|---|---|
| 2 | Information leakage | **Medium.** Two places normalise paths: `Split-BkCommandLine` expands `%VAR%` and `\SystemRoot\`, while `ServiceDll` relies on the registry API's own expansion (which skips values stored as plain `REG_SZ`) | Send `ServiceDll` through `Split-BkCommandLine` too, and add `.dll` to its extension list, so path normalisation lives in one place |
| 6 | Two ways to do one task | None. The helper exists precisely to stop 004/005 from re-implementing parsing | — |
| 8 | Hand-synced list | The test's expected property list duplicates the collector's | Kept on purpose: the test *is* the spec for the output shape |
| 1, 3, 4, 5, 7 | — | None. `Get-BkCimInstance` forwards its arguments, but it's the agreed test seam (a fake is its second implementation) | — |

**Security:** read-only. The adapter uses `Get-Item`, which opens keys for reading, and the collector never calls a writing cmdlet. There is no network access.

**Realistic failure:** one service key denies read access. The plan already handles it per service. **Added:** the adapter's contract must tell *not found* (`$null`) apart from *access denied* (throws), so the collector can log the second case.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| Medium | Unclosed quote, e.g. `"C:\Fake Dir\svc.exe -x`, is unspecified | Strip the lone quote and apply the unquoted rule. Add a test row |
| Medium | `DelayedAutostart = 1` on a **Manual** service would wrongly become `AutomaticDelayed` | Apply delayed only when `StartMode` is `Auto`. Add a test |
| Low | A `DependOnService` multi-string can contain empty entries | Filter out blanks |
| Low | Per-user detection must not match a name like `Foo_1` unless the template `Foo` exists | Already in the plan. Keep its negative test |

### 3. Tests
| Severity | Finding | Change to plan |
|---|---|---|
| **High** | The planned env-var test would compute its expected value with `[Environment]::ExpandEnvironmentVariables`, the same call the code uses, so it would pass by construction (a tautological test) | The test sets its own variable (`$env:BK_TEST_ROOT = 'C:\FakeRoot'`) and asserts the literal `C:\FakeRoot\...`. For `\SystemRoot\` it temporarily sets `$env:SystemRoot` in the test process and restores it afterwards |
| Medium | The adapter's not-found vs access-denied contract is untested | Adapter tests: missing key → `$null` (TestRegistry); `Get-Item` faked to throw access denied → the error propagates |
| Medium | New edge cases need tests | Unclosed quote, `.dll` path, delayed+manual, blank dependency entries |

Every other path in §7 already has a named test.

### 4. Performance
- One CIM query, then about 1 registry read per service plus 1 per svchost service. At roughly 250–400 services, expect under about 1 s, but the actual number is **unknown** until your run. Mocked tests can't measure it.
- `DependentServices` is built with one pass into a hashtable, not a search per service (O(n), not O(n²)).
- No loops over network calls, and no unbounded caches.

### Revised build order
1. `Split-BkCommandLine` and its table tests (including `.dll`, unclosed quote, independent env-var expectations)
2. `Get-BkRegistryKey` and its contract tests (TestRegistry: not found → `$null`; access denied → throws)
3. Fixtures, then `Get-BkService` and its tests (including the delayed+manual, blank-dependency and per-user negative cases)
4. Gates (5.1 + 7 tests, lint, mutation check), then PR review

**Not in scope:** unchanged from §6.

---

## 12. PR review (self-review, per docs/WORKFLOW.md)

Three passes ran on the code: the built-in `code-review`, then `standards-spec-review` (two fresh reviewers, one against the coding standards, one against this plan), then mutation checks. None of them ran anything against your machine; the reviewers were limited to reading code and running the mocked tests.

### What the reviews changed

| # | Found by | Problem | Fix | Where |
|---|---|---|---|---|
| 1 | code-review | An empty `PathName` made the svchost check call `Split-Path` on `$null`, which throws | svchost detection is now a regex on the path text, which is simply false for `$null` | [Get-BkService.ps1](../../src/BloatKiller/Private/Collectors/Get-BkService.ps1) (`$isShared`) |
| 2 | code-review | An unclosed quote followed by a space (`" C:\x.exe`) left a leading space in the path | Path normalising trims after removing quotes | [ConvertTo-BkExpandedPath.ps1](../../src/BloatKiller/Private/Helpers/ConvertTo-BkExpandedPath.ps1) |
| 3 | code-review | `ServiceDll` went through the command-line splitter, which is the wrong tool for a plain path | **New helper** `ConvertTo-BkExpandedPath`: strips quotes, resolves `\??\` and `\SystemRoot\`, expands `%VAR%`, never splits on spaces. The splitter calls it for the path it extracts, so normalising lives in one place (this replaces §11 red flag 2's fix) | [ConvertTo-BkExpandedPath.ps1](../../src/BloatKiller/Private/Helpers/ConvertTo-BkExpandedPath.ps1) |
| 4 | code-review | `DependOnGroup` was ignored, so a service that needs "any member of group X" showed no dependency | `RequiredServices` now also lists the members of each required load-order group (from each service's `Group` value) | [Get-BkService.ps1](../../src/BloatKiller/Private/Collectors/Get-BkService.ps1) (step 2) |
| 5 | code-review | Per-user detection by name (`<template>_<hex>`) also matched ordinary names like `Foo_1a` | Uses the registry `Type` bit `0x80` (`SERVICE_USERSERVICE_INSTANCE` in the Windows SDK), which is exactly what Windows sets on a per-user copy | [Get-BkService.ps1](../../src/BloatKiller/Private/Collectors/Get-BkService.ps1) (`$isPerUser`) |
| 6 | tests | `""` as a path gave `IsQuoted = $true` with no path | `IsQuoted` is true only when a path was actually found | [Split-BkCommandLine.ps1](../../src/BloatKiller/Private/Helpers/Split-BkCommandLine.ps1) |
| 7 | spec review | A service named both directly and through a group, in different letter case, was listed twice (`Select-Object -Unique` is case-sensitive) | Repeats are dropped with a case-insensitive set, keeping the original order | [Get-BkService.ps1](../../src/BloatKiller/Private/Collectors/Get-BkService.ps1) (step 2) |
| 8 | spec review | `.dll` in the splitter's extension list (added for §11's ServiceDll plan) was no longer needed, and would cut `C:\Program Files\My.dll Tools\app.exe` at `My.dll`. Windows never runs a `.dll` directly | Removed `.dll`; that path is now a test row | [Split-BkCommandLine.ps1](../../src/BloatKiller/Private/Helpers/Split-BkCommandLine.ps1) |
| 9 | standards review | The splitter tests repeated the normaliser's `\SystemRoot\`/`\??\` cases | Kept one `%VAR%` test in the splitter tests to show the path goes through the normaliser; the rest live only in the normaliser's tests | tests |
| 10 | standards review | Helpers were called "pure", but they read the process's environment variables | Reworded to "no file system or registry access" (help text, PLAN.md, test headers) | helpers, [PLAN.md](../../PLAN.md) |

### Judgement calls kept as they are (with reasons)
- **Group dependencies over-warn on purpose.** Windows starts a service that needs group X once *any one* member of X has started, but every member is listed in `RequiredServices`. Phase 4 will therefore warn before disabling any member of a required group, even when another member would still satisfy it. Warning too much is the safe side for a tool that disables things.
- **Groups with only drivers add nothing.** Drivers aren't in the snapshot (§6), so a required group made up only of drivers doesn't appear. A driver named directly in `DependOnService` is still listed by name.
- **An unreadable registry key means `IsPerUserService = $false`**, like the other registry-based fields (§4).
- The "get or create a list, then add" pattern appears twice in `Get-BkService`. It matches `Get-BkProcess`, and a helper for two lines would be a layer with nothing varying across it.
- The blank-entry filter is written twice (`DependOnService`, `DependOnGroup`). It's one line each.
- `Get-BkRegistryKey` returns the `Path` it read. Nothing uses it yet, but it costs nothing and helps when debugging a key.

### Unquoted paths: a correction
§2 implied that the extension rule *is* how Windows reads an unquoted path. It isn't: Windows tries each space-separated prefix in turn (`C:\Program.exe`, then `C:\Program Files\Fake.exe`, …) and runs the first file that exists. Without touching the disk, the extension rule is the closest match, and `IsQuoted = $false` lets a later check flag unquoted paths that contain spaces (a classic hijack risk).

### Checks
- **Tests:** all pass on PowerShell 7.7.1 and 5.1 (Pester 5.7.1).
- **Lint:** no findings.
- **Mutation checks**, each caught by at least one failing test:
  - delayed applied to any start type
  - no dependency reversal
  - greedy splitter regex
  - per-user ignoring the instance bit
  - group dependencies ignored
  - svchost check back to `Split-Path` without a guard
  - case-sensitive dedupe (on both 5.1 and 7)
  - `.dll` back in the splitter
- **Not caught, and why that's acceptable:** sending `ServiceDll` back through the splitter. For any path ending in `.dll` the two give the same answer now that the splitter handles spaces; they would differ only for a ServiceDll with no extension, which isn't realistic.
- **Not verified:** anything on your real machine. That is your Epic 01 test (§8).
