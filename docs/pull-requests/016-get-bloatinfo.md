# PR 016: `Get-BloatInfo`, the context card in the console

**Status:** ✅ Implemented and self-reviewed (§11 plan, §12 PR); merged into `epic/02-enrichment`. You test it with Epic 02
**Branch:** `pr/016-get-bloatinfo`, merging into `epic/02-enrichment`
**Phase:** 2 (Epic 02)
**Goal:** the first new command you type since `Invoke-BloatScan`. It answers "what is this, where did it come from, what is it doing?" (PLAN §4.1) for anything the scan found, by joining PRs 011–015 into one card:

```powershell
Get-BloatInfo FakeUpdater            # scans, then a card for everything named FakeUpdater
$scan = Invoke-BloatScan
Get-BloatInfo 'Fake*' -Scan $scan    # reuse a scan; wildcards
$scan.Services | Where-Object Name -EQ 'FakeService' | Get-BloatInfo -Scan $scan
```

> **Read-only.** The AI runs only mocked tests on made-up items. Nothing is queried on your machine.

---

## 1. Pieces

| Piece | Kind | Contract |
|---|---|---|
| `Get-BloatInfo [-Name] <string[]> [-Scan]` / `-InputObject <item> -Scan` | **Public**, new | A `BloatKiller.InfoCard` per item. By name: matches processes (name, with or without `.exe`), services (name or display name), startup entries (name) and scheduled tasks (name or full path), wildcards allowed; runs `Invoke-BloatScan` once when no `-Scan` is given. A name with no match → an error for that name, the others still run. Running copies of one program (20 `chrome.exe`) give one card; each copy of a host program (svchost, node...) is its own card (§12). From the pipeline: one card per item, `-Scan` required |
| `Get-BkInfoCard -Item -Scan -Program` | Enrich, new (planned as `New-BkInfoCard`; lint reads "New" as changing the system) | Builds one card from the enrichers. Never throws for a part that fails: that part is empty and the reason is on the card |
| `Get-BkItemKind -Item` | Helper, new | `Process`, `Service`, `StartupItem` or `ScheduledTask` from the row's type; anything else → thrown. `Get-BkProgramFile` uses it too (the second switch on item kind; your helper rule) |
| `Assert-BkNotWow64 -CommandName` | Helper, new | Throws the "must run in 64-bit PowerShell" message for 32-bit PowerShell on 64-bit Windows. `Invoke-BloatScan` and `Get-BloatInfo` both use it |
| `Get-BkStartMethod` | changed | adds `MatchedFiles`: the program files it matched on (hosts left out), so the card finds running copies the same way |
| `BloatKiller.Format.ps1xml` | changed | a list view for the card |

### The card (`BloatKiller.InfoCard`)

| Field | From | Card section |
|---|---|---|
| `Kind`, `Name`, `Item` | the scan row | header |
| `File` | `Get-BkFileInfo` on the first program file (PR 011) | Identity, Trust |
| `Origin` | `Get-BkOrigin` with the installed programs read once per call (PR 012) | Origin |
| `StartMethods` | `Get-BkStartMethod` (PR 015) | How it starts |
| `TaskRuns` | `Get-BkScheduledTaskRunInfo` for each task in `StartMethods` (PR 015): `{ Task; RunInfo; Error }` | How it starts |
| `Processes` | running copies: `{ Process; Lineage; Owner; OwnerError; Network; NetworkError; HostedServices }` from PRs 013 and 014 | Lineage, Behaviour, For svchost |
| `KnowledgeBase`, `Verdict` | `Not assessed yet (Phase 3)` | Knowledge base, Verdict |
| `Notes` | limits that apply: WMI not checked; started through a host program; not run as administrator | footer |

**Running copies:** for a process, itself plus every scan process that runs the same file; for a service, the process with its `ProcessId` (for a shared svchost, that svchost); for a startup entry or task, the processes that run its matched files. A host program (rundll32, cmd...) matches no other copies: which rundll32 is which can't be told from the file.

## 2. Rules

| Situation | Handling |
|---|---|
| 32-bit PowerShell on 64-bit Windows | refused before anything runs, same message as `Invoke-BloatScan` |
| No `-Scan` | one full scan, then all names are answered from it |
| `-Name` matches nothing | `Write-Error` naming it; other names go on |
| Same item matched by two names | one card |
| A part fails (owner refused, network query error, task deleted) | that part is empty, its error text on the card; the rest is filled |
| Process has no program file (access denied) | `File` and `Origin` empty; the card still shows what the scan knows |
| Not run as administrator | a note on the card |

## 4. Files
| File | Change |
|---|---|
| `src/BloatKiller/Public/Get-BloatInfo.ps1` + test | new |
| `src/BloatKiller/Private/Enrich/Get-BkInfoCard.ps1` + test | new |
| `src/BloatKiller/Private/Helpers/Get-BkItemKind.ps1` + test | new; `Get-BkProgramFile` uses it |
| `src/BloatKiller/Private/Helpers/Assert-BkNotWow64.ps1` + test | new; `Invoke-BloatScan` uses it |
| `src/BloatKiller/Private/Enrich/Get-BkStartMethod.ps1` + test | `MatchedFiles` |
| `src/BloatKiller/BloatKiller.Format.ps1xml` | card view |
| `src/BloatKiller/BloatKiller.psd1`, `CHANGELOG.md`, `README.md` | export, 0.13.0, usage |

## 5. Out of scope
- HTML card and redacted export: PR 017.
- Knowledge base and verdict: Phase 3.
- An index for many cards at once: one card costs one pass over the scan's start entries and processes (about 1 000 rows, nearly all full paths). `Get-BloatInfo *` is not a goal; `Invoke-BloatScan` is the list view.

## 6. Tests
| Area | Checks |
|---|---|
| `Get-BkItemKind` | each kind; unknown throws |
| `Assert-BkNotWow64` (`Test-BkIsWow64` faked) | throws with the command name in 32-bit; nothing in 64-bit |
| `Get-BkInfoCard` (live adapters faked, disk and registry faked to throw) | each section filled for a process, a service in a shared svchost, a startup entry and a task; running copies rule per kind; host program finds no copies; owner, network and task-run failures recorded, rest filled; no program file → no File/Origin; placeholders and notes |
| `Get-BloatInfo` (`Invoke-BloatScan`, `Get-BkInstalledProgram`, `Get-BkInfoCard` faked) | refuses 32-bit; scans once only when no `-Scan`; installed programs read once; name match across kinds with wildcards and display/full names; same program's processes give one card; two names for one item give one card; unknown name → error, others still answered; pipeline gives one card per item |
| Card view | `Format-List` of a made-up card shows each section's key values |
| Mutation | copies rule per kind; error capture removed; dedupe removed; scan run even with `-Scan`; WOW64 check removed |

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Scope challenge
- **Already exists:** every section's data (PRs 011–015). This PR only joins them, plus the console view.
- **Size:** 13 files, 4 new functions: past the 8-file line. 5 are tests, 3 are manifest, changelog and readme. Two of the new functions are extractions your helper rule asks for (item kind, WOW64 check). Splitting the console view off would ship a command whose output is unreadable; not taken.
- **Distribution:** the manifest exports `Get-BloatInfo`.

### 1. Architecture
**Two shapes:**

| | A (plan): public command picks items and the scan; a private builder makes each card | B: the public command builds the card inline |
|---|---|---|
| Testing | name matching tested with a fake builder; the card tested without a scan or names | every card test goes through name matching and scanning |
| Reuse | `Show-BloatInfo` and `Export-BloatInfoCard` (PR 017) take the same card | they would repeat the building |

**Pick: A.** The card object is the interface PR 017 renders.

**Red flags:**
- *Two ways to do one task:* "which kind is this row" (now in `Get-BkProgramFile` and the card) → `Get-BkItemKind`. "Refuse 32-bit" (now in `Invoke-BloatScan`, needed again) → `Assert-BkNotWow64`.
- *Information leakage:* which files count for matching is decided in `Get-BkStartMethod`; the card reads `MatchedFiles` instead of repeating the host list.

**Security:** read-only. The card holds your user name (owner), computer paths and remote addresses; it is shown only in your console here. PR 017's redaction handles sharing.

**Realistic failure:** not run as administrator, `GetOwner` is refused for SYSTEM processes. Handled: the error text is on the card, the rest is filled.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| Medium | 20 copies of `chrome.exe` → 20 identical cards | one card per program file in name mode |
| Medium | one failing live call must not lose the whole card | each live part caught on its own |
| Low | a service in a shared svchost: its process path is svchost, not its DLL | services find their process by `ProcessId` |

### 3. Tests
Every §6 row names a test. The card builder's tests fake every live adapter and make disk and registry access throw.

### 4. Performance
Per card: one pass over the scan (about 1 000 rows), file info for one file (signature and hash: tens of milliseconds, more for a large file), and per running copy one owner query and two network queries. 20 copies: a few seconds. The installed-program list is read once per `Get-BloatInfo` call, not per card.

---

## 12. PR review (self-review, per docs/WORKFLOW.md)

Reviews run: built-in code review (high), then standards and spec review by two read-only sub-agents. Nothing was run against your machine.

| Finding (review) | Fix |
|---|---|
| `Get-BloatInfo svchost` gave one card and silently dropped every other svchost (and node, python...): processes were grouped by file, and a host's card lists only itself (code, spec; **important**) | Each copy of a host program is its own card; `Test-BkHostProgram` is now the one host list, shared with `Get-BkStartMethod` |
| Startup entries with the same name in two hives gave one card: the key used `Location` ("Run" for both). The test passed only because its fake values were ones the collector never gives (code; **important**) | Keyed by `Source` (the registry key or folder); tests use real-shaped rows |
| `Get-BloatInfo FakeUpdater`, the headline example, missed the process `fakeupdater.exe` (code, spec; **important**) | Process names match with or without `.exe` |
| A reused process ID could show another program's owner and ports on the card (code; **important**) | Before asking Windows, the card checks the ID still has the scanned start time; if not, it says the process exited, and asks nothing |
| A rundll32 entry's card showed Microsoft's signature, making an unknown DLL look trusted (code) | File and Origin are the item's own program only; a host-only entry shows the Command and says what to read |
| The view dropped PLAN §4.1 fields: product, original name, file dates, signature type, issuer, timestamp, install date and folder, MSI, package, task triggers, working set, handles, threads, children, remote addresses; it also printed `CPU % now` and `;;` for unknown values (spec, code) | All shown; unknown values print `?`; children and addresses capped at 5 and 10 with "and N more" |
| A partial scan (`-Category Service`) gave "Not running" and "No start entry" as if checked (spec) | A note names the categories the scan lacks or that failed |
| One bad pattern (`Foo[`) stopped every name; a row that isn't a scan item stopped the pipeline (code, spec) | Each pattern checked first and reported on its own; a failed card is reported and the rest go on. A scan saved with `Export-Clixml` and read back is accepted |
| The running-copies match repeated `Get-BkStartMethod`'s file match (standards) | Shared helper `Test-BkRunsAnyFile` |
| `New-Task` builder copied in two test files (standards) | `tests/Shared/New-BkFakeTask.ps1` |
| `Assert-BkNotWow64` help had no `.OUTPUTS` (standards) | Added |
| Card builder sits in `Enrich/`, not `Report/` (standards) | Kept: it builds the card *object*; `Report/` gets the HTML in PR 017. PLAN.md §3 lists it under Enrich |

**Not taken:**
- *Move name matching out of the public command* (standards): about 20 lines, tested through the command; it has one caller.
- *One table for all per-kind rules* (standards): four small switches read from `Get-BkItemKind`; a fifth kind (WMI) would be the time.
- *Signature or hash read errors only go to `-Verbose`* (spec): the card shows those fields empty; `Get-BloatInfo -Verbose` shows why. Recorded as a known limit.
- *From the pipeline, 20 copies of chrome give 20 cards, each asking about all 20 copies* (spec): as specified; by name gives one card. Noted for the handoff.

### Mutation testing (each broke at least one test)
service's process by ID; the process itself included; copies by file; copies once each; failures captured; "task gone" and "exited" reasons; matched file preferred; host file never shown; ID check skipped; reused ID ignored; unknown start time distrusted; missing and failed categories; admin and host notes; origin skipped; names deduplicated; host processes keyed by ID; startup keyed by source; `.exe` optional; pattern checked; failed card stops the rest; scan run though given; WOW64 check removed; display name and task path matching; item kind order; deserialized rows; view: "never", `?`, children cap. One equivalent mutant: an "empty list" guard in `Test-BkRunsAnyFile` that the lookup already covered, so it was removed.

### Not testable here (your Epic 02 test checks it)
Every card on real items: whether the sections read well, how long a card takes, owners when not run as administrator, and the reused-ID check on real start times.