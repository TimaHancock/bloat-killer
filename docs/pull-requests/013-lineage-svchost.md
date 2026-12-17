# PR 013: where a process came from, who runs it, and what shares its svchost

**Status:** 🔨 Being implemented
**Branch:** `pr/013-lineage-svchost`, merging into `epic/02-enrichment`
**Phase:** 2 (Epic 02)
**Goal:** three parts of the context card (PLAN §4.1):
1. **Lineage:** the chain of parents that started a process (`wininit.exe → services.exe → svchost.exe → X`) and the processes it started.
2. **Owner:** the account it runs as (deferred from PR 002).
3. **For svchost:** which services run inside one `svchost.exe`, so "svchost uses 1 GB" turns into named services; the same lookup gives a service its process's CPU and memory (deferred from PR 006).

> **Read-only.** The AI runs only mocked tests on made-up processes and services.

---

## 1. Pieces

| Piece | Kind | Contract |
|---|---|---|
| `Get-BkLineage -ProcessId -Process <list>` | Enrich, new, no system access | From the scan's process list: `{ Ancestors; ParentMissing; Children }`. `Ancestors` runs from the oldest known ancestor down to the parent |
| `Get-BkHostedService -ProcessId -Service <list>` | Enrich, new, no system access | The services in the scan's list whose `ProcessId` is this one, sorted by name |
| `Get-BkProcessOwner -ProcessId` | Adapter, new | `DOMAIN\User` (or `User`); `$null` if the process is gone; throws if Windows won't say (access denied: elevated processes when not run as admin). Uses `Get-BkCimInstance` (`Win32_Process`, one process) and the CIM method `GetOwner` |

Each ancestor and child is a `BloatKiller.ProcessRef`: `{ ProcessId; Name; Path; StartTime }`.

## 2. Lineage rules

| Situation | Handling |
|---|---|
| Parent ID not in the list (the parent has exited) | chain stops, `ParentMissing $true` |
| A process in the list has the parent's ID but **started after** the child | not the parent: Windows reused the ID after the real parent exited. Chain stops, `ParentMissing $true` |
| Start time unknown for either (access denied) | the link is trusted |
| A loop (bad data) or ID 0 (System Idle) | chain stops there |
| Children | processes whose parent ID is this one and that started after it (or with unknown times) |

## 4. Files
| File | Change |
|---|---|
| `src/BloatKiller/Private/Enrich/Get-BkLineage.ps1` + test | new |
| `src/BloatKiller/Private/Enrich/Get-BkHostedService.ps1` + test | new |
| `src/BloatKiller/Private/Adapters/Get-BkProcessOwner.ps1` + test | new |
| `CHANGELOG.md`, `BloatKiller.psd1` | 0.10.0 |

## 5. Out of scope
- How often a process restarted since boot (epic outline: not visible to one scan).
- Owner for every process during the scan: one call per process would slow the scan; the card asks for one.

## 6. Tests
| Area | Checks |
|---|---|
| `Get-BkLineage` | full chain in order; parent exited; reused ID (parent started later); unknown start times trusted; loop and ID 0 stop; children filtered by start time; process not in the list → `$null` |
| `Get-BkHostedService` | only matching services, sorted; ID 0 (stopped services) → none; empty list |
| `Get-BkProcessOwner` (`Get-BkCimInstance` and `Invoke-CimMethod` faked; the fake process is a client-only CIM object, nothing queried) | domain and user joined; no domain → user; process gone → `$null`; non-zero result → throws with the code; asks for one process by ID |
| Mutation | reuse check removed; loop guard removed; child time filter removed; ancestors order reversed; owner join wrong |

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Scope challenge
- **Already exists:** the scan's process list has `ParentProcessId` and `StartTime` (PR 002); services have `ProcessId` and `SvchostGroup` (PR 003). Lineage and svchost need no new system calls. `Get-BkCimInstance` already wraps CIM queries.
- **Complexity:** 8 files, 3 new functions: at the line. Merging lineage and hosted services into one function was considered; they answer different questions for different card sections, so not taken.
- **Distribution:** none.

### 1. Architecture
**Two shapes:**

| | A (plan): pure functions over the scan's lists, plus a one-process owner adapter | B: query Windows live for each card (parent chain via CIM, services by PID) |
|---|---|---|
| Consistency | the card matches the scan the verdicts came from | the card can disagree with the scan it explains |
| Testing | plain lists | CIM fakes for every case |

**Pick: A.** The owner is the only live call, because the scan doesn't collect it (deferred in PR 002 for speed).

**Red flags:** none. One owner per fact: the process list stays the collector's; these functions only read it.

**Security:** read-only. `GetOwner` reads the process token's user; no change.

**Realistic failure:** not run as administrator, `GetOwner` is refused for SYSTEM processes. Handled: the adapter throws, the card (PR 015) shows the owner as unknown with the reason.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| Medium | PID reuse makes a wrong parent look real | Start-time check (§2) |
| Low | `ParentProcessId` of the System process is 0, and so is System Idle's own ID | ID 0 ends the chain |

### 3. Tests
Every §6 row names a test.

### 4. Performance
Lineage: a dictionary by ID, then a walk of a few steps. Hosted services: one pass over about 330 services. Owner: one CIM query for one process. All instant.
