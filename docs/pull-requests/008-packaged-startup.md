# PR 008: Store-app (packaged) startup entries

**Status:** ✅ Implemented and self-reviewed (§11 plan, §12 PR); merged into `epic/01-collectors`. You test it with the Epic 01 re-test
**Branch:** `pr/008-packaged-startup`, merging into `epic/01-collectors`
**Phase:** 1, fix for Epic 01 test step 3
**Goal:** Your Step 3 found apps in Task Manager's Startup list that the scan missed. All of them were in the list your check printed: apps installed from the Microsoft Store or as MSIX packages, which declare their own startup entry and have no Run key or shortcut. This PR adds them to the startup collector, with Task Manager's On/Off state. PR 009 then fills in each one's program path and display name.

> **Read-only.** The AI runs only mocked tests; nothing on your machine was read to build this.

---

## 1. Where Windows keeps them

| What | Source | Documented? |
|---|---|---|
| The app declares a startup entry (`TaskId`, display name, program) | its package manifest (`uap5:StartupTask` / `desktop:StartupTask`) | yes ([Microsoft Learn](https://learn.microsoft.com/en-nz/uwp/schemas/appxpackage/uapmanifestschema/element-uap5-startuptask)) |
| The entry's On/Off state | `StartupTaskState`: 0 Disabled, 1 DisabledByUser, 2 Enabled, 3 DisabledByPolicy, 4 EnabledByPolicy | the values, yes ([Microsoft Learn](https://learn.microsoft.com/en-us/uwp/api/windows.applicationmodel.startuptaskstate)) |
| Where that state is stored, per user | `HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData\<PackageFamilyName>\<TaskId>`, DWORD value `State` | **no**. It's the key your check read, and it held every missing app. Same footing as the `StartupApproved` format in PR 004 |

## 2. Output: one more `BloatKiller.StartupItem` location

| Property | Value for a packaged entry |
|---|---|
| `Name` | the package name from the family name (`Contoso.FakeApp` from `Contoso.FakeApp_8wekyb3d8bbwe`); PR 009 replaces it with the display name Task Manager shows |
| `Location` | `PackagedApp` |
| `Scope` | `User` (the state is per user) |
| `Is32Bit` | `$false` |
| `Source` | the entry's key path (above). It holds the family name and `TaskId`, and is where Phase 4 will write the state |
| `Command`, `ExecutablePath`, `Arguments` | `$null` in this PR; PR 009 fills `ExecutablePath` from the manifest |
| `IsQuoted` | `$null`: quoting doesn't apply, there is no command line (changed in PR review, §12) |
| `IsEnabled` | `$true` for 2 and 4, `$false` for 0, 1 and 3, `$null` (unknown, with a verbose message) for anything else: text, another type, or a number outside 0–4 |
| `DisabledAt` | `$null` (Windows keeps no timestamp here) |
| `StartupApprovedPath` | `$null` (the state lives in `Source`, not in a StartupApproved key) |

**How the collector finds them:** list the package keys under `SystemAppData`; in each, any subkey with a `State` value is a startup entry. That's exactly the rule your check used. Other subkeys (app data, schemas) have no `State` and are skipped.

## 3. Behaviour

| Situation | Handling |
|---|---|
| `SystemAppData` missing | no packaged entries, no message |
| A package or entry key unreadable | skipped, named in `-Verbose` (through `Read-BkRegistryKey`) |
| `State` not a DWORD (Int32; Int64 accepted for test data), or outside 0–4 | entry listed, `IsEnabled = $null`, verbose message |

## 4. Files
| File | Change |
|---|---|
| `src/BloatKiller/Private/Collectors/Get-BkStartup.ps1` | New section 6, help updated |
| `tests/Fixtures/StartupRegistry.json` | Made-up packages: enabled, disabled by you, disabled and enabled by policy, an unknown state, a package with no startup entry, an unreadable package |
| `tests/Unit/Private/Collectors/Get-BkStartup.Tests.ps1` | Tests below |
| `CHANGELOG.md`, `BloatKiller.psd1` | 0.7.0 (a new location, visible in output) |

## 5. Out of scope
- Program path and display name: PR 009 (needs the package's install folder and manifest).
- Machine-wide policy that forces entries on or off: shown through the state (3, 4) only.
- Disabling: Phase 4.

## 6. Tests (all mocked)
| Area | Checks |
|---|---|
| Discovery | One entry per subkey with a `State`; subkeys without one are skipped; `Name` is the package name |
| State | 0, 1, 3 → `$false`; 2, 4 → `$true`; 7, a value too large for a DWORD, and text → `$null` plus verbose |
| Fields | `Location`, `Scope`, `Source` = the entry's key, other fields as §2 |
| Failures | Unreadable package key → others still listed, verbose; missing root → none |
| Existing | Other startup tests unchanged, except the total count and the "reads exactly these keys" list, which grow by the new entries |
| Mutation | State map off by one; `State` filter removed; name not trimmed |

## 7. How you'll test it
In the Epic 01 re-test: every app Task Manager lists, with the same Enabled/Disabled status.

## 8. Questions (decided for you per docs/WORKFLOW.md; see §11)
1. Use the package name for now, rather than wait for PR 009's display name?
2. Treat "disabled by policy" as just disabled (`IsEnabled = $false`), rather than add a property?

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Decisions made for you (reversible at the re-test)
| Question (§8) | Decision | Why |
|---|---|---|
| 1. Package name until PR 009 | **Yes** | PR 009 lands on the same epic before your re-test, so you never compare against the stopgap. If PR 009's display-name lookup fails for an app, the package name is the fallback anyway |
| 2. "Disabled by policy" as plain disabled | **Yes** | It's what Task Manager's Status column shows. Phase 4 must re-read the state before changing it anyway (it can't override policy, or turn back on something you turned off), so no property is needed now. Noted for Phase 4 |

### Scope challenge
- **Already exists:** `Read-BkRegistryKey` (PR 007) for every read, `$newItem` for the object, the startup fixture and loader. No new adapter: the registry adapter already returns subkey names.
- **Minimum change:** one section in `Get-BkStartup`. Program path and display name are split off into PR 009, which needs new adapters (package folder, manifest file).
- **Complexity check:** 5 files, no new functions. Under the threshold.
- **Distribution:** not applicable.

### 1. Architecture
No new module or public surface, so no second shape is needed. A new section in the existing collector follows the five existing sections.

**Where PR 009's code goes:** PR 004 §12 said a section could become its own function if the collector grows. This section is about 30 lines. PR 009's manifest parsing goes into a pure helper and adapters, not into the collector, so it stays readable.

**Red flags:**
| # | Flag | Finding | Fix |
|---|---|---|---|
| 8 | Hand-synced list | The state → enabled map will be needed again in Phase 4 | One table in the collector now; Phase 4 moves it to a helper when it becomes the second user (the proactive-helper rule) |
| 2 | Information leakage | The `SystemAppData` path is undocumented | It lives in one place, and `Source` carries the full key to later phases, so they never rebuild it |
| 1, 3–7 | — | None | — |

**Security:** read-only, current user's hive only.

**Realistic failure:** a future Windows build moves the state elsewhere. The collector then finds nothing under `SystemAppData` and lists no packaged entries, silently. That's the same risk accepted for `StartupApproved` in PR 004. Your Task Manager comparison is the check.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| Medium | `State` read as a number: JSON fixtures give Int64 in PowerShell 7 and Int32 in 5.1; the real registry gives Int32 | Accept Int32 and Int64 (narrowed from "any number type" in PR review, §12); text (even `"2"`) is unknown, because a real `State` is always a DWORD |
| Low | A family name without `_` (malformed) | `Name` = the whole key name |
| Low | An entry key (not just a package key) unreadable | Skipped with a verbose message, like a package; tested |

### 3. Tests
Every §6 row names a test. Added from this review: an unreadable entry key; `State` as text `"2"` → unknown.

### 4. Performance
Reads: 1 root key + one per package key + one per subkey. The number of packages with a `SystemAppData` key is **unknown** (likely hundreds). At about 2 ms per read (PR 007 benchmark), a few hundred packages with a few subkeys each would add roughly 1–3 s. Your re-test's `-Verbose` timings will show the real cost for Startup. If it's material, switching the registry adapter from `Get-Item` to the .NET API (about 0.07 ms per read in the same benchmark) speeds up every collector without changing its contract. That would be its own PR.

### Build order
1. Fixture entries and failing tests
2. Collector section 6, help
3. 0.7.0, CHANGELOG, gates, mutation, then PR review
---

## 12. PR review (self-review, per docs/WORKFLOW.md)

**Gates:** tests pass on Windows PowerShell 5.1 and PowerShell 7.7.1; lint clean. Nothing was run against your machine.

**Mutation check** (all caught): state map off by one; enabled-by-policy read as off; `State` filter removed; name not trimmed; text state accepted; unknown state not logged; scope `Machine`; `Command` left as empty text; and the original `[int]` cast restored (the crash below).

### Code review (built-in `code-review`, high)
| Finding | Outcome |
|---|---|
| **Important:** a `State` too large for a DWORD made the `[int]` cast throw, writing an error instead of "unknown"; with `-ErrorAction Stop` the whole startup scan would fail | **Fixed:** only Int32/Int64 from 0 to 4 count; anything else is unknown. Test with `4294967296` |
| **Important:** leftover keys of an uninstalled app could be listed (possibly as enabled) | **Moved to PR 009**, which looks up each family's installed package anyway and drops families with none |
| **Important:** a task never switched on or off might have no `State` key yet, so it would be missed (Task Manager lists every task in a manifest) | **Known gap, checked at the re-test.** Your Step 3 check found every missing app under these keys, which suggests the keys exist on your machine, but that can't be proven from here. If the re-test shows an app Task Manager lists and the scan doesn't, the fix is to also read manifest-declared tasks with their default (follow-up to PR 009) |
| `IsQuoted = $false` would make every Store app look like an unquoted path with spaces once PR 009 adds paths | **Fixed:** `$null`, like other entries with no command line |
| Test `Should -BeFalse` also passes for `$null` | **Fixed:** exact checks |
| Inner test helper hid the file-level `Get-Entry` | **Fixed:** renamed `Get-PackagedEntry` |
| Help said every non-text value is skipped | **Fixed:** that rule is for commands; the packaged `State` rule is stated |

### Standards review (sub-agent)
No hard violations. Taken, following your "merge repeated code" preference:
- a hand-built empty command object, now the existing `$asPath` helper
- three hand-built enabled/disabled flags, now one `$newFlag` helper
- a location table rebuilt for every entry, now one template copied per entry, as IFEO does
- clearer names: `$packageFamily`, test `$PackagedRoot`, `Case` in the state table, a descriptive test name
- fixture indentation and trailing newline

Left as they are: a shared "list subkeys and read each" helper (about 4 lines per use, and IFEO and packaged differ in depth); replacing the 0–4 range check with the table lookup (the range check is what stops the overflow); a shared locked-paths list in the tests.

### Spec review (sub-agent)
| Finding | Outcome |
|---|---|
| `Command` came out as `''`, not `$null`: `$newItem`'s `[string]` parameter converts `$null`, and `Should -BeNullOrEmpty` hid it | **Fixed:** set to `$null` after building; the test checks `$null` exactly; a mutation proves it |
| Help said "a number from 0 to 4"; the code accepts only Int32/Int64 | **Fixed:** "a DWORD from 0 to 4" |
| Doc §2, §3, §6, §11 and status lagged the code-review fixes | **Fixed** above |