# PR 007: one shared registry-read helper, and per-category scan timings

**Status:** 🟢 Plan self-reviewed (§11), being implemented
**Branch:** `pr/007-registry-helper-timings`, merging into `epic/01-collectors`
**Phase:** 1, follow-ups from your Epic 01 test
**Goal:** Two small follow-ups from your Epic 01 test. Neither changes what the scan finds.
1. **Question 3, answered "yes, merge":** "read a registry key; if it fails, log why and carry on" is written out three times. Replace those three copies with one helper.
2. **Step 1 took 47.9 s**, where the plan guessed a few seconds. Show how long each category took, so your next run says which collector is slow.

> **Read-only.** The AI runs only mocked tests.

---

## 1. The shared helper

New `Private/Helpers/Read-BkRegistryKey.ps1`:

```powershell
Read-BkRegistryKey -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Spooler'
```

| Case | Result |
|---|---|
| Key exists | the `BloatKiller.RegistryKey` object from `Get-BkRegistryKey` |
| Key missing | `$null` |
| Key unreadable (access denied, etc.) | `$null`, plus `Write-Verbose "Could not read registry key '<path>': <reason>"` |

**Callers moved to it:**

| Where | Today |
|---|---|
| [Get-BkService.ps1](../../src/BloatKiller/Private/Collectors/Get-BkService.ps1), service key and `Parameters` key | own `try`/`catch`, message names the service |
| [Get-BkStartup.ps1](../../src/BloatKiller/Private/Collectors/Get-BkStartup.ps1), `$readKey` (Run, Winlogon, IFEO, AppInit keys) | local scriptblock helper; it is removed |
| ~~[Get-BkScheduledTask.ps1](../../src/BloatKiller/Private/Collectors/Get-BkScheduledTask.ps1), COM handler lookup~~ | own `try`/`catch`. **Kept, after PR review (§12)** |

**Kept as it is, on purpose:** the startup collector's `$readFlags`. When that key can't be read, entries must show "unknown", not "enabled", so it has to tell a missing key from an unreadable one. The helper's rule is to skip and log. This one has a different rule (PR 004 §12, "judgement calls").

**Two small behaviour changes, both on failure paths only:**
- **Service:** if the main key can't be read, the `Parameters` key is still tried. Today the shared `try` skips it. The message now names the key path (which contains the service name) instead of "for service 'X'".
- ~~**COM handler lookup:** if `InprocServer32` can't be read, `LocalServer32` is still tried.~~ **Reversed in PR review (§12):** it could report the wrong program, so the lookup still stops.

## 2. Per-category timings

In [Invoke-BloatScan.ps1](../../src/BloatKiller/Public/Invoke-BloatScan.ps1), after each collector:

```
VERBOSE: Service: 332 items in 12.4 s
VERBOSE: Startup failed after 0.3 s
```

You'd use `Invoke-BloatScan -Verbose`. Each category is timed with a `[Diagnostics.Stopwatch]`, which is unaffected by clock changes and leaves the mocked `Get-Date` sequence behind `StartedAt`/`Duration` untouched.

**Why verbose and not a new result property:** this is a diagnostic for one question ("which collector is slow?"). A property would add to the result's shape, which Phases 2 and 3 consume, for something only needed now. If the slow collector needs fixing, that comes as its own PR once your numbers are in.

**What's already ruled out:** registry reads. A benchmark on a throwaway `HKCU` key (created and deleted by the script, nothing of yours read) gives about 2 ms per read. That's roughly 1.5 s for 660 service reads, far short of 47.9 s.

---

## 4. Files
| File | Change |
|---|---|
| `src/BloatKiller/Private/Helpers/Read-BkRegistryKey.ps1` | New helper |
| `tests/Unit/Private/Helpers/Read-BkRegistryKey.Tests.ps1` | Exists / missing / unreadable |
| `src/BloatKiller/Private/Collectors/Get-BkService.ps1` | Use the helper |
| `src/BloatKiller/Private/Collectors/Get-BkStartup.ps1` | Use the helper; drop `$readKey` |
| `src/BloatKiller/Private/Collectors/Get-BkScheduledTask.ps1` | Use the helper |
| `tests/Unit/Private/Collectors/*.Tests.ps1` | One test each for an unreadable key: the scan goes on and the reason is logged; COM: falls through to `LocalServer32` |
| `src/BloatKiller/Public/Invoke-BloatScan.ps1` + tests | Verbose timing per category |
| `CHANGELOG.md`, `BloatKiller.psd1` | 0.6.1 |

## 5. Out of scope
- Making any collector faster: that waits for your timings.
- Packaged (Store) startup apps: PR 008, next.

## 6. Tests (all mocked)
| Area | Checks |
|---|---|
| Helper | Returns the key; `$null` for missing (no verbose); `$null` plus verbose naming path and reason for unreadable |
| Each collector | Unreadable key → item still produced, verbose logged (existing tests must pass unchanged otherwise) |
| COM | `InprocServer32` unreadable → `LocalServer32` used |
| Timing | Verbose line per category with count and seconds from the mocked clock; a failed collector's line says "failed" |
| Mutation | Helper swallows without logging; COM stops after a failure; timing line missing |

## 8. Questions
None. Both items were decided at the Epic 01 handoff.

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Scope challenge
- **Already exists:** the `Get-BkRegistryKey` adapter (unchanged), and tests that already fake an unreadable key in each collector (services `FakeLockedSvc`, startup HKCU policy Run, tasks "COM registration unreadable"). Those tests keep passing through the helper, so the collectors need only one new test (COM fall-through).
- **Complexity check:** 12 files, 1 new helper, no new classes. That's over the 8-file line by count, but 7 of the files are one-line caller swaps, tests or housekeeping. A smaller arrangement would split the timings into their own PR, which saves no work. Both items were decided at the handoff, so I'm keeping them together.
- **Distribution:** not applicable.

### 1. Architecture
**Two shapes:**

| | A (plan): helper `Read-BkRegistryKey` in `Private/Helpers` | B: a `-SkipUnreadable` switch on the `Get-BkRegistryKey` adapter |
|---|---|---|
| Where the policy lives | a helper, tested with the adapter faked | inside the adapter, which every test fakes, so the policy itself would go untested |
| Adapter rule (PLAN §8: thin, only touches the system) | kept | broken: logging and error policy move into the adapter |

**Pick: A.** It keeps the adapter thin, and the skip-and-log policy gets real tests.

**Red flags:**

| # | Flag | Finding | Fix |
|---|---|---|---|
| 6 | Two ways to do one task | `Get-BkRegistryKey` stays callable directly (needed by `$readFlags`) | The helper's help says when to use which, and the adapter's help points collectors to the helper |
| 4 | Pass-through | The helper forwards `-Path` unchanged | Accepted: it adds the catch-and-log policy, which is its reason to exist |
| 1, 2, 3, 5, 7, 8 | — | None | — |

**Realistic failure:** a locked key under `HKLM\...\Services` (common for some security products). It is handled as today: the item is still listed with the fields that need that key left empty, and `-Verbose` names the key.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| Low | The COM fall-through doubles log lines when both keys are denied (one per key, once per class ID thanks to the cache) | Accepted; the existing "logs once per class ID" test becomes "logs each key once per class ID" (3 → 6) |
| Low | A failed collector also needs a timing line, or a slow failure stays hidden | Covered: "failed after n s" line (§2) |

### 3. Tests
Every §6 row names a test. Added from this review: Inproc unreadable but Local readable → the `.exe` is found (proves the fall-through, not just the log count).

### 4. Performance
One extra function call per registry read: about 660 calls, well under 0.1 s, against the 47.9 s scan. The stopwatch adds nothing measurable.

### Revised build order
1. Helper and its tests
2. Move the three collectors to it; COM test changes
3. Timing lines and tests
4. 0.6.1, CHANGELOG, gates, mutation, then PR review