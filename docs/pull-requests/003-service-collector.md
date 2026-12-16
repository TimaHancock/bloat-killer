# PR 003 — Service collector

**Status:** 🟢 Plan self-reviewed (§11), being implemented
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
| `DependOnService` (multi-string) | `RequiredServices` | Dependencies tab, top list |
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
| **Per-user services** (e.g. `FakeUserSvc_3f2a1`): Windows creates a copy of a template service for each signed-in user | Instance: `IsPerUserService = $true` when the name is `<template>_<hex>` *and* the template exists in the snapshot. The template is listed as normal |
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
| `src/BloatKiller/Private/Helpers/Split-BkCommandLine.ps1` | Command-line parser (pure) |
| `src/BloatKiller/Private/Collectors/Get-BkService.ps1` | The collector |
| `tests/Fixtures/Win32_Service.json` | **Made-up** services |
| `tests/Fixtures/ServiceRegistry.json` | **Made-up** registry data for those services, keyed by path |
| `tests/Unit/Private/Adapters/Get-BkRegistryKey.Tests.ps1` | Adapter tests (see note) |
| `tests/Unit/Private/Helpers/Split-BkCommandLine.Tests.ps1` | One test per row of the §2 table, and more |
| `tests/Unit/Private/Collectors/Get-BkService.Tests.ps1` | Collector tests |
| `CHANGELOG.md`, `BloatKiller.psd1` (0.3.0), `PLAN.md` (layout: Helpers) | Housekeeping |

**Note on the registry adapter test:** it can't use your real registry without inspecting the machine. It uses Pester's **`TestRegistry:`** drive instead: a temporary, empty registry key that Pester creates under `HKCU:\Software\Pester` and deletes afterwards. The test writes made-up values there and reads them back. It never looks at `HKLM:\...\Services`.

### Fixture contents (all invented)
| Service | Shows |
|---|---|
| `FakeVendorUpdateSvc` | own process, quoted path with spaces, Automatic (Delayed), LocalSystem, running, requires `FakeBaseSvc` |
| `FakeBaseSvc` | required by the updater, so it has a `DependentServices` entry |
| `FakeSharedSvc` | `svchost.exe -k netsvcs -p`, ServiceDll with `%SystemRoot%`, Manual + trigger start |
| `FakeLegacySharedSvc` | svchost with `ServiceDll` under the service key, not `Parameters` |
| `FakeToolsSvc` | **unquoted** path with spaces |
| `FakeTelemetrySvc` | Disabled, stopped |
| `FakeUserSvc` + `FakeUserSvc_3f2a1` | per-user template and instance |
| `FakeLockedSvc` | registry read throws access denied |
| `FakeGhostSvc` | registry key missing |
| `FakeNoPathSvc` | empty `PathName` |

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
| Collector: per-user | Instance flagged only when its template exists |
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
