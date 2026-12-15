# PR 003 — Service collector

**Status:** 🟡 Plan, awaiting review (no code written yet)
**Branch:** `pr/003-service-collector`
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

Cost: about one registry read per service, plus one more for each `svchost` service. That's roughly 400 fast reads, probably 1–2 s on 5.1. The PR notes will report the timing from the mocked run, but the real speed is something you'll see in your own run.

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
- [ ] Data sources (§1) and the new registry adapter OK
- [ ] `Split-BkCommandLine` rules (§2) OK, especially the unquoted-path rule
- [ ] Output properties (§3) are the right set
- [ ] Edge cases (§4) are complete
- [ ] Questions in §9 answered
