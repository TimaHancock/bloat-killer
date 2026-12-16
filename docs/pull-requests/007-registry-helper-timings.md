# PR 007: one shared registry-read helper, and per-category scan timings

**Status:** ✅ Implemented and self-reviewed (§11 plan, §12 PR); merged into `epic/01-collectors`. You test it with the Epic 01 re-test
**Branch:** `pr/007-registry-helper-timings`, merging into `epic/01-collectors`
**Phase:** 1, follow-ups from your Epic 01 test
**Goal:** Two small follow-ups from your Epic 01 test. Neither changes what the scan finds.
1. **Question 3, answered "yes, merge":** "read a registry key; if it fails, log why and carry on" was written out in three collectors. Merge the copies that share one rule into a helper. Two did; the third has a different rule and stays (§1).
2. **Step 1 took 47.9 s**, where the plan guessed a few seconds. Show how long each category took, so your next run says which collector is slow.

> **Read-only.** The AI runs only mocked tests.

---

## 1. The shared helper

New [Read-BkRegistryKey.ps1](../../src/BloatKiller/Private/Helpers/Read-BkRegistryKey.ps1):

```powershell
Read-BkRegistryKey -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Spooler'
```

| Case | Result |
|---|---|
| Key exists | the `BloatKiller.RegistryKey` object from `Get-BkRegistryKey` |
| Key missing | nothing |
| Key unreadable (access denied, etc.) | nothing, plus `Write-Verbose "Could not read registry key '<path>': <reason>"` |

**Callers moved to it:**

| Where | Before |
|---|---|
| [Get-BkService.ps1](../../src/BloatKiller/Private/Collectors/Get-BkService.ps1), service key and `Parameters` key | own `try`/`catch`, message named the service |
| [Get-BkStartup.ps1](../../src/BloatKiller/Private/Collectors/Get-BkStartup.ps1), Run, Winlogon, IFEO, AppInit keys | local `$readKey` scriptblock, now removed |

**Kept on their own, on purpose.** Both read `Get-BkRegistryKey` directly, because there an unreadable key must behave differently from a missing one:
- **Startup `$readFlags`:** a missing key means "enabled"; an unreadable one means "unknown" (PR 004 §12).
- **Scheduled-task COM handler lookup:** a missing `InprocServer32` falls through to `LocalServer32`; an unreadable one leaves the handler unknown. The plan originally moved this caller too; code review reversed that (§12).

**One behaviour change, on a failure path only:** in **services**, if the main key can't be read, the `Parameters` key is still tried (before, one shared `try` skipped it, losing the `ServiceDll`). The verbose message now names the key path, which contains the service name.

## 2. Per-category timings

In [Invoke-BloatScan.ps1](../../src/BloatKiller/Public/Invoke-BloatScan.ps1), after each collector:

```
VERBOSE: Service: 332 items in 12.4 s
VERBOSE: Startup failed after 0.3 s
```

You'd use `Invoke-BloatScan -Verbose` (now also in its help). Each category is timed with a `[Diagnostics.Stopwatch]`, which is unaffected by clock changes and leaves the mocked `Get-Date` sequence behind `StartedAt`/`Duration` untouched.

**Why verbose and not a new result property:** this is a diagnostic for one question ("which collector is slow?"). A property would add to the result's shape, which Phases 2 and 3 consume, for something only needed now. If the slow collector needs fixing, that comes as its own PR once your numbers are in.

**What's already ruled out:** registry reads. A benchmark on a throwaway `HKCU` key (created and deleted by the script, nothing of yours read) gives about 2 ms per read. That's roughly 1.5 s for 660 service reads, far short of 47.9 s.

---

## 4. Files
| File | Change |
|---|---|
| `src/BloatKiller/Private/Helpers/Read-BkRegistryKey.ps1` | New helper |
| `tests/Unit/Private/Helpers/Read-BkRegistryKey.Tests.ps1` | Exists / missing / unreadable |
| `src/BloatKiller/Private/Adapters/Get-BkRegistryKey.ps1` | Help points collectors to the helper |
| `src/BloatKiller/Private/Collectors/Get-BkService.ps1` | Use the helper |
| `src/BloatKiller/Private/Collectors/Get-BkStartup.ps1` | Use the helper; drop `$readKey` |
| `src/BloatKiller/Private/Collectors/Get-BkScheduledTask.ps1` | Comment explaining why it reads the adapter directly |
| `tests/Unit/Private/Collectors/Get-BkService.Tests.ps1`, `Get-BkScheduledTask.Tests.ps1` | Shared service with an unreadable main key still gets its `ServiceDll`; COM: unreadable `InprocServer32` leaves the handler unknown |
| `src/BloatKiller/Public/Invoke-BloatScan.ps1` + tests | Verbose timing per category |
| `PLAN.md` | §3: Helpers reach the system only through Adapters (see §12) |
| `CHANGELOG.md`, `BloatKiller.psd1` | 0.6.1 |

## 5. Out of scope
- Making any collector faster: that waits for your timings.
- Packaged (Store) startup apps: PR 008, next.

## 6. Tests (all mocked)
| Area | Checks |
|---|---|
| Helper | Returns the key; nothing for missing (no verbose); nothing plus exactly one verbose naming path and reason for unreadable |
| Each collector | Unreadable key → item still produced, verbose logged (existing tests, unchanged apart from the message text) |
| Service | Main key unreadable → `Parameters` still read |
| COM | `InprocServer32` unreadable → handler unknown, not the `LocalServer32` program |
| Timing | Verbose line per category with item count and seconds (format checked; a stopwatch can't be mocked); a failed collector's line says "failed" |

## 8. Questions
None. Both items were decided at the Epic 01 handoff.

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

*As written before implementation. Where PR review changed the outcome, §12 says so.*

### Scope challenge
- **Already exists:** the `Get-BkRegistryKey` adapter (unchanged), and tests that already fake an unreadable key in each collector (services `FakeLockedSvc`, startup HKCU policy Run, tasks "COM registration unreadable"). Those tests keep passing through the helper.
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
| 6 | Two ways to do one task | `Get-BkRegistryKey` stays callable directly (needed where unreadable ≠ missing) | The helper's help says when to use which, and the adapter's help points collectors to the helper |
| 4 | Pass-through | The helper forwards `-Path` unchanged | Accepted: it adds the catch-and-log policy, which is its reason to exist |
| 1, 2, 3, 5, 7, 8 | — | None | — |

**Realistic failure:** a locked key under `HKLM\...\Services` (common for some security products). It is handled as before: the item is still listed with the fields that need that key left empty, and `-Verbose` names the key.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| Low | A failed collector also needs a timing line, or a slow failure stays hidden | Covered: "failed after n s" line (§2) |

### 3. Tests
Every §6 row names a test.

### 4. Performance
One extra function call per registry read: about 660 calls, well under 0.1 s, against the 47.9 s scan. The stopwatch adds nothing measurable.

---

## 12. PR review (self-review, per docs/WORKFLOW.md)

**Gates:** tests pass on Windows PowerShell 5.1 and PowerShell 7.7.1; lint clean. Nothing was run against your machine.

**Mutation check** (all caught):
- helper doesn't log
- helper rethrows
- COM falls through on an unreadable key
- service skips `Parameters` after a main-key failure
- success timing line removed
- success line moved back inside the `try`
- failed timing line removed

### Code review (built-in `code-review`, high)
| Finding | Outcome |
|---|---|
| **Important:** the planned COM fall-through could report the wrong program. With `InprocServer32` locked, the `LocalServer32` `.exe` was recorded, but the DLL is normally what runs | **Reversed:** the COM lookup keeps its own read and stops; the handler is unknown rather than wrong. Test inverted |
| **Important:** the success timing line sat inside the `try`, so if writing it threw, a collected category was reported as failed (warning plus `Errors`) while its data stayed in the result | **Fixed:** only the collector runs inside the `try`; logging happens after. Test added |
| The service `Parameters` change had no test | **Fixed:** test added; mutation caught |
| The helper wrote an explicit `$null` for unreadable keys but nothing for missing ones (`@(...)` counts 1 vs 0) | **Fixed:** nothing in both cases |
| `PLAN.md` said Helpers have no system access, and the new helper reads the registry (through the adapter) | **Changed PLAN.md §3** wording: Helpers reach the system only through Adapters. **Raised for you at the re-test**, since it relaxes an architecture rule |

### Standards review (sub-agent)
No hard violations.

| Finding | Outcome |
|---|---|
| "Try the adapter, log on failure" still written in two places besides the helper (startup flags, COM lookup) | **Kept:** each reacts differently to an unreadable key; a shared version would need a three-way result or a callback, more code than it saves |
| `Read-BkRegistryKey` vs `Get-BkRegistryKey`: the names don't say which one skips | **Kept:** both help texts state it; renaming every call site for this is churn |
| Startup repeats "read; if nothing, continue" five times | **Kept:** two lines each; pre-existing |
| Helper test called the function twice | **Fixed:** one call, `-Times 1 -Exactly` |

### Spec review (sub-agent)
No code defects. Fixed: this document now matches the code throughout (COM reversal, file table, tests, goal line, status). Also fixed: the timings are now mentioned in `Invoke-BloatScan`'s help. Noted as extras beyond the plan: the logging-outside-`try` hardening (from code review) and the PLAN.md wording.
