# PR 006 — `Invoke-BloatScan`, the first public scan command

**Status:** ✅ Implemented and self-reviewed (§11 plan, §12 PR); merged into `epic/01-collectors`. Your test comes with the Epic 01 handoff
**Branch:** `pr/006-invoke-bloatscan`, merging into `epic/01-collectors`
**Phase:** 1 (skeleton + collectors). PLAN.md's Phase 1 exit: "`Invoke-BloatScan` outputs objects".
**Goal:** One command you type to run the four read-only collectors (processes, services, startup items, scheduled tasks) and get back a single scan result. Later phases add enrichment, verdicts and the report on top of this result; this PR only collects.

> **Read-only.** The scan changes nothing. The AI runs only mocked tests; you do the first real run at the Epic 01 handoff.

---

## 1. Usage

```powershell
$scan = Invoke-BloatScan                                  # all four categories
$scan                                                     # summary: when, how long, counts, any errors
$scan.Services | Where-Object StartType -eq 'Automatic'   # the collected objects, as in PRs 002-005

Invoke-BloatScan -Category Startup, ScheduledTask        # only some categories
Invoke-BloatScan -SampleSeconds 3                         # longer CPU sample for processes
```

| Parameter | Default | Meaning |
|---|---|---|
| `-Category` | all four | `Process`, `Service`, `Startup`, `ScheduledTask` |
| `-SampleSeconds` | 1 | passed to the process collector (0–60; 0 = no current CPU %) |

---

## 2. Output: one `BloatKiller.ScanResult`

| Property | Type | Notes |
|---|---|---|
| `StartedAt` | datetime | local time |
| `Duration` | timespan | measured in UTC, so a daylight-saving change mid-scan cannot skew it |
| `ComputerName` | string | so a saved result says where it came from. The short Windows name (`$env:COMPUTERNAME`, at most 15 characters, upper case), as IT tools show it |
| `IsElevated` | bool | from the existing `Test-BkIsElevated` |
| `Categories` | string[] | the categories requested, each once, in the order above, however they were typed |
| `Processes` | `BloatKiller.Process[]` | empty when not requested or failed |
| `Services` | `BloatKiller.Service[]` | |
| `StartupItems` | `BloatKiller.StartupItem[]` | |
| `ScheduledTasks` | `BloatKiller.ScheduledTask[]` | |
| `Errors` | object[] | `BloatKiller.ScanError { Category; Message }` for each collector that failed |

**Why one object, not a stream of items:** Phase 3 cross-references categories (a vendor with a service, a task and a Run key), and the report needs all four together. A single result also saves and reloads as one file later.

**Default display:** a new format file shows the result as a short list (start time, duration, computer, elevated, categories, one count per category, errors), instead of PowerShell printing the arrays.

---

## 3. Behaviour

| Situation | Handling |
|---|---|
| **32-bit PowerShell on 64-bit Windows** | Refuses to run: `Invoke-BloatScan must run in 64-bit PowerShell ...`. Windows redirects registry and `Program Files` lookups in a 32-bit process, so every collector would report wrong paths (PR 004 §6, PR 005 §6). New adapter `Test-BkIsWow64` |
| **Not elevated** | Runs. When processes or scheduled tasks are scanned, one `Write-Warning`: some tasks, process paths and command lines are hidden without admin rights. Services and startup items read the same either way, so a scan of only those does not warn |
| **One collector fails** (e.g. Task Scheduler service stopped) | The others still run. A `Write-Warning` names it, the error goes into `Errors`, its property stays empty |
| **Progress** | `Write-Progress` per category, so a slow scan shows what it's doing |

New adapter **`Test-BkIsWow64`**: `$true` when the process is 32-bit on a 64-bit OS (`[Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess`).

---

## 4. Files

| File | Purpose |
|---|---|
| `src/BloatKiller/Public/Invoke-BloatScan.ps1` | The command |
| `src/BloatKiller/Private/Adapters/Test-BkIsWow64.ps1` | 32-bit-on-64-bit check |
| `src/BloatKiller/BloatKiller.Format.ps1xml` | Default list view for `BloatKiller.ScanResult` |
| `src/BloatKiller/BloatKiller.psd1` | Export `Invoke-BloatScan`, load the format file, 0.6.0 |
| `tests/Unit/Public/Invoke-BloatScan.Tests.ps1` | Command tests (all four collectors faked) |
| `tests/Unit/Private/Adapters/Test-BkIsWow64.Tests.ps1` | Adapter returns a bool, and `$false` in a 64-bit process |
| `CHANGELOG.md` | Housekeeping |

---

## 5. Out of scope
- Enrichment (signatures, publisher), indicators, verdicts and the HTML report: Phases 2–3.
- Saving or reloading a scan (`Export-Clixml` already works on the result: checked in review with a made-up result, where task triggers come back with their fields at the default depth; a dedicated command can come with the report).
- Cross-referencing services to processes (CPU/memory per service): Phase 2, now that both are in one result.
- Running collectors in parallel. At four collectors, sequential is simpler, and the process sample (1 s) dominates.

---

## 6. Tests (all mocked)

| Area | Checks |
|---|---|
| Default run | Calls all four collectors once; result has each list, `Categories` = all four, `Errors` empty |
| `-Category` | Only the requested collectors run; others' lists are empty |
| `-SampleSeconds` | Passed to `Get-BkProcess` |
| Timing | `StartedAt` and `Duration` from mocked `Get-Date` |
| 32-bit | Throws before any collector runs |
| Not elevated | One warning when processes or tasks are scanned, none for services/startup only; scan still runs; `IsElevated = $false` |
| One collector fails | Warning names it; `Errors` holds `{ Category; Message }`; the other three still fill |
| Output | Type `BloatKiller.ScanResult`; properties in §2 order; lists are arrays even with one item |
| Format | `$scan | Out-String` shows counts, not array contents |
| Module | `Invoke-BloatScan` exported (existing export tests) |
| Mutation check | Break the category filter, the per-collector catch, the 32-bit guard; a test must fail each time |

---

## 7. How you'll test it yourself
Folded into the Epic 01 handoff (`docs/epics/01-collectors.md`), which follows this PR.

---

## 8. Questions (decided for you per docs/WORKFLOW.md; see §11)
1. One result object rather than a stream of items?
2. Refuse to run in 32-bit PowerShell, rather than warn?
3. Add a format file now for the result's default display?

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Decisions made for you (reversible at the epic test)
| Question (§8) | Decision | Why |
|---|---|---|
| 1. One result object | **Yes** | Phase 3 cross-references categories and the report needs them together. `Select-BloatItem` (Phase 3) will flatten the result for the picker |
| 2. Refuse 32-bit PowerShell | **Refuse** | A warning would still produce a scan full of wrong paths that later phases would trust. Opening 64-bit PowerShell is a one-step fix |
| 3. Format file now | **Yes** | Without it, `$scan` prints four long arrays. It's a small data file, and the report in Phase 3 reuses the same type name |

### Scope challenge
- **Already exists:** the four collectors and `Test-BkIsElevated`. (An earlier draft listed `Get-BloatEnvironment` for a module version on the result; no such property was planned in §2, so it is not used.) Only the WOW64 check is new system access.
- **Minimum change:** the format file is the only optional piece (decision 3).
- **Complexity check:** 7 files, 1 public command, 1 adapter. Under the threshold.
- **Distribution:** not applicable; the module is still imported from the repo. Packaging comes later.

### 1. Architecture
**Data flow:**
```
Invoke-BloatScan -Category ... -SampleSeconds n
   ├─ Test-BkIsWow64 ──► throw if 32-bit on 64-bit
   ├─ Test-BkIsElevated ──► warn if not, when Process or ScheduledTask is requested
   ├─ for each category in the one table:  Process→Get-BkProcess, Service→Get-BkService,
   │                                        Startup→Get-BkStartup, ScheduledTask→Get-BkScheduledTask
   │      try { results }  catch { Write-Warning; Errors += { Category; Message } }
   └─► BloatKiller.ScanResult (format file: counts view)
```

**Two shapes:**
| | A (plan): one `ScanResult` with a list per category | B: a stream of uniform `ScanItem { Category; Name; Item }` objects |
|---|---|---|
| Pipeline / grid | needs flattening (Phase 3 `Select-BloatItem`) | goes straight into `Out-GridView` |
| Cross-referencing and report | everything is together, typed per category | consumers must re-group by category first |
| Scan facts (time, elevated, errors) | on the result | nowhere natural to put them |

**Pick: A.** It keeps the scan's facts and its data together, and every later phase consumes the whole scan. B's one advantage (grid-ready) is exactly what Phase 3's `Select-BloatItem` is planned to provide.

**Red-flag screen:**
| # | Flag | Finding | Fix |
|---|---|---|---|
| 8 | Hand-synced list | **Medium.** Category names appear in the `-Category` `ValidateSet`, the category→collector mapping, the result's property names and the format file | One table in the command maps category → collector → property. A test runs each `ValidateSet` value and checks it fills a property, and the format test checks each category's count is shown |
| 4 | Pass-through | `-SampleSeconds` is forwarded unchanged | Accepted: it's the one collector option worth exposing |
| 1, 2, 3, 5, 6, 7 | — | None | — |

**Security:** read-only; the result stays in your session. `ComputerName` comes from the local environment and goes nowhere.

**Realistic failure:** you press Ctrl+C during the 1-second process sample. **Added:** `Write-Progress -Completed` in a `finally` block. It is proven for a collector that throws (tested); whether it also clears the bar on Ctrl+C cannot be tested with mocks and is a step in your Epic 01 test (see §12).

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| Medium | Collectors' `Write-Verbose` messages (locked keys, skipped tasks) must still reach you | They do: `-Verbose` on `Invoke-BloatScan` flows to the collectors in the same module. A test checks it |
| Low | `Errors` entries need a stable shape | Tagged `BloatKiller.ScanError` with `Category` and `Message` |
| Low | A list with one item must stay a list | Each collector call is wrapped in `@(...)`; tested |

### 3. Tests
Every §6 row has a named test. Added from this review:
- each `ValidateSet` value fills its property (the hand-synced list)
- `Write-Progress -Completed` is called even when a collector fails
- `-Verbose` reaches a collector's messages

### 4. Performance
- Sequential: process sample (≈1 s plus two CIM queries), about 400 service registry reads, one task query, a few dozen startup reads. A few seconds in total is likely, but the real figure is **unknown** until your run. `Duration` in the result records it.
- No repeated work across collectors.

### Revised build order
1. `Test-BkIsWow64` and its test
2. `Invoke-BloatScan` and its tests (collectors faked)
3. Format file, manifest (export, `FormatsToProcess`, 0.6.0), CHANGELOG
4. Gates (5.1 + 7 tests, lint, mutation check), then PR review

**Not in scope:** unchanged from §5.

---

## 12. PR review (self-review, per docs/WORKFLOW.md)

**Gates:** tests pass on Windows PowerShell 5.1 and PowerShell 7; lint clean. All tests use fakes; nothing was scanned on the development machine.

**Mutation check** (break the code on purpose, a test must fail):

| Broken | Result |
|---|---|
| Category filter ignored | caught |
| Per-collector catch removed | caught |
| 32-bit guard removed | caught |
| `Write-Progress -Completed` removed | caught |
| Elevation warning no longer limited to process/task scans | caught |
| `Test-BkIsWow64` logic flipped | caught |
| Empty-list seeding removed (after the standards fix) | caught |
| Duration computed in local time instead of UTC | **survived, accepted**: a test would have to cross a daylight-saving change, which depends on the test machine's time zone. The change is one line and reads plainly |

### Code review (built-in `code-review`, high)
Seven minor findings, no blocking bugs.

| Finding | Outcome |
|---|---|
| "Not elevated" warning shown for service/startup-only scans, where it is untrue | **Fixed**: warns only when Process or ScheduledTask is requested; two tests |
| `Duration` from two local clock readings can go negative across a DST change | **Fixed**: UTC subtraction |
| The `finally` comment claimed Ctrl+C clears the progress bar, unproven | **Softened**: comment now claims only what is tested; Ctrl+C is in your epic test |
| `Test-BkIsWow64` test checked only the type | **Fixed**: asserts `$false` in a 64-bit process; the logic flip is now caught |
| Summary test expected `4.5 s`, fails on comma-decimal cultures | **Fixed**: accepts either separator |
| §5 claim that `Export-Clixml` works might be wrong at default depth | **Checked, claim holds**: a made-up nested result round-trips with trigger fields intact |
| `$env:COMPUTERNAME` is the 15-character NetBIOS name | **Accepted**: it is what IT tools show; documented in §2 |

### Standards review (sub-agent)
No hard violations of 001 §3.5, PSScriptAnalyzerSettings or PLAN §8.

| Finding | Outcome |
|---|---|
| `$listOf` helper and its unroll-comma trick | **Fixed**: every category starts as an empty list; the result reads `$found['Process']` directly |
| Category names spelled out in several places | **Accepted**: `ValidateSet` must be a literal; the test that runs each `ValidateSet` value against the result fails if they drift (§11 flag 8) |
| `ComputerName` read from the environment, not an adapter | **Accepted**: environment reads are existing precedent (`$env:APPDATA`, `$env:USERNAME` in collectors) |
| `PSReviewUnusedParameter` suppression for `-SampleSeconds` | **Kept**: the rule does not look into the collector scriptblock; justification written on the attribute, as in the build scripts |
| `'BloatKiller scan'` repeated twice; repeated test loops | Left: trivial |

### Spec review (sub-agent)
Every §3, §4, §6 and §11 requirement has code and a named test. The doc had fallen behind the code-review fixes (warning scope, Ctrl+C claim, UTC duration, status, a stray `Get-BloatEnvironment` mention); all corrected above. Minor extras now documented: the summary also shows computer and categories, and `-Category` values are de-duplicated and ordered.

**Known limit, accepted:** a collector failure lands in `Errors` only when the collector throws. Each collector throws when its main query fails (the case §3 describes); smaller problems inside a collector go to `-Verbose` as before.

**For your epic test:** press Ctrl+C during a scan and check that no progress bar is left behind, in 5.1 and 7.