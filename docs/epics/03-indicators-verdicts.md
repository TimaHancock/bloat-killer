# Epic 03: indicators, verdicts and report (Phase 3)

**Status:** ⏸️ Paused 2026-12-17 to move to a new computer: wave 1 merged, wave 2 interrupted mid-build (see *Where development stopped*). Branch `epic/03-indicators-verdicts` (from `main` after Epic 02).
**Goal (PLAN §7):** `Get-BkIndicators`, rule JSON files, the verdict engine, the HTML report and `Select-BloatItem`. Done when every fixture case (clean, bloat, PUP, masquerade, LOLBin, spawner, protected) gets the expected verdict and reasons. The card's Knowledge base and Verdict sections ("not assessed yet" today) get filled.

> **Read-only.** Nothing in this epic changes your computer: it judges what the scan and the card already read. The AI runs only mocked tests on made-up data.

## Where development stopped (2026-12-17)
Development was stopped cleanly to move to a new computer. Nothing is half-merged: the epic branch holds only reviewed, gated work.

| Branch | State | Next action |
|---|---|---|
| `epic/03-indicators-verdicts` | PRs 020 (0.15.1) and 021 (0.16.0) merged with release chores; plans for 022-027 committed; Q1/Q2 settled (§5) | resume here |
| `pr/020-faster-task-reading`, `pr/021-rule-files-loader` | merged | can be deleted after the push |
| `pr/022-indicators-file-trust` | signature and location families committed; footprint family and two test edits in a **WIP commit, untested** | re-run its tests, finish the plan, then gates |
| `pr/023-indicators-name-command-line` | edit-distance helper, masquerade, the `lolbins.json` Temp-path fix and LOLBin family committed; the implementer had not reported | check against the plan, run tests, then gates |
| `pr/024-indicators-process-behaviour` | parent, network and idle families in a **WIP commit, untested** (nothing committed by the implementer) | re-run tests, finish, then gates |
| `pr/025-indicators-persistence-vendor` | `Get-BkProgramFile -NoSearch` and the persistence family committed; vendor family in a **WIP commit, untested** | re-run tests, finish, then gates |
| `pr/026-knowledge-defender` | `Get-BkKnowledgeEntry` and `Get-BkThreatDetection` committed; Defender indicator in a **WIP commit, untested** | re-run tests, finish, then gates |

**Why it stopped:** the five wave-2 implementers ran at once, plus their test runs, and overloaded the CPU; then all five lost the network (API unreachable) and ended mid-task. **Lesson for the trial:** run at most **two agents at a time** on this kind of machine (see WORKFLOW.md *Parallel waves*). Finish wave 2 one or two PRs at a time.

**To resume on the new computer:**
1. Clone, `git checkout epic/03-indicators-verdicts`, and fetch the `pr/022`-`pr/026` branches.
2. Install: PowerShell 7 and Windows PowerShell 5.1, Pester 5.5 or later (not 6), PSScriptAnalyzer; and claude-pack (clone https://github.com/TimaHancock/claude-pack and run its `install.ps1`) for the agents (`planner`, `implementer`, `gate-runner`, reviewers). The gate-runner profile was changed on 2026-12-17 (parallel gates, one in-process mutation script, pass/fail only); claude-pack commit 572bcc2.
3. Run the full suite on both shells once on `epic/03-indicators-verdicts` to confirm the new machine (expect 1066 passing).
4. Per wave-2 branch: an `implementer` finishes it against its plan (each WIP commit says what was saved), then gates, reviews, merge, release chores, as in WORKFLOW.md. 023's plan sync is already done (the dash fix is in 021).
5. Then 027 (planned: `docs/pull-requests/027-indicators-verdict-engine.md`; plan sync against the merged 022-026 first), then the order in §3.

**Measured so far (for the serial vs wave comparison):** 020 gates 10 min; 021 gates 42 min with the old gate-runner (mutations ran three times), about 6 min with the new one. Tokens per agent are in each plan's Usage line (020, 021). Planner: outline 135,860; wave 1 plans 141,633; wave 2 plans 254,313; PR 027 plan 178,745. Wave 2 implementers: no usage recorded (ended by the error).

## Carried in from Epic 02
- **Scheduled-task reading takes 27.9 s of the 31.7 s task scan** (the Windows query is 3.8 s). Candidate first PR: read tasks through `Schedule.Service` (considered in PR 010), keeping every field the same; the existing collector tests are the safety net. Good wave candidate (touches only the task collector). *Outline: PR 020; see its note on which fix to try first.*
- **A card takes about 6 s** (`Get-BloatInfo OneDrive`). Measure with `-Verbose` before changing anything. *Outline: PR 030 adds per-part timings, since judging the whole scan reads the same parts.*
- Known limits from Epic 02 §5 that Phase 3 can weigh: short (8.3) paths, `http.sys` ports under the System process, UDP ports counted as listening, AppInit DLLs shown as enabled under Secure Boot (Epic 01). *Outline: each is an edge case of the indicator that meets it (PRs 022, 024, 025).*
- Reminder: the AI never runs the tool against your computer. Tests use mocks and made-up data only.

---

## 1. The shape of Phase 3

```
 rules (Data/*.json) ─► Get-BkRuleSet ─┐
 installed programs, Defender list ────┼─► indicator context (read once per command)
 the scan ─────────────────────────────┘          │
                                                  ▼
 card (Get-BkInfoCard, PR 016) ──► Get-BkIndicators ──► indicator family functions (PRs 022-026)
                                                  │        each: { Id; Category; Severity; Reason; Detail }
                                                  ▼
                                      Get-BkVerdict ──► { Verdict; Score; Reasons; NextStep; KnowledgeBase }
                                                  │
                  ┌───────────────────────────────┼──────────────────────────┐
                  ▼                               ▼                          ▼
     card sections (Get-BloatInfo,      verdict on each scan row     Select-BloatItem, HTML report
     Show-, Export-BloatInfoCard)       (Invoke-BloatScan)
```

Design choices the outline fixes, so the wave PRs can be built apart (each can be reversed at the epic test):

| Choice | Why |
|---|---|
| **The card is the evidence.** Every indicator takes a `BloatKiller.InfoCard` (PR 016's shape) and an indicator context; nothing new is read from the system by an indicator | the card already joins file, trust, origin, how it starts, lineage and network; a second evidence shape would repeat it. The context carries what is read once per command: rules, installed programs, Defender detections, the scan, the time "now" |
| **Indicators say how bad; the engine says how many points.** Each indicator has a `Severity` (Low, Medium, High) and a `Category` (Malicious, Pup, Bloat); only `Get-BkVerdict` turns them into a score | the five indicator PRs never agree on numbers; scoring is tuned in one place |
| **A missing part is "not checked", not "clean".** An indicator whose input is empty (no file info, network not read) returns nothing, and the verdict lists what wasn't checked | a scan without admin rights must not look cleaner than one with them |
| **Indicator families live in `Private/Enrich/Indicators/`**, one function per file (`Get-Bk<Family>Indicator`), tests mirrored | PLAN §3 puts `Get-BkIndicators` under Enrich; one file per family keeps the wave PRs' file lists apart. `Get-` not `Test-`, as they return objects, not true/false; not `New-` (the linter reads it as changing the system, PR 016) |
| **The protected list matches on name and proof**: a protected entry needs its name *and* its expected signer or folder | otherwise `svchost.exe` in `%Temp%` would be protected, and "protected always wins" would hide the worst case |
| **The core Windows process names** (for masquerade checks) are in `protected.json` | they are the OS-critical processes PLAN §6 protects; one list, not two |
| **No new rule file beyond PLAN §3** (`known-bloat.json`, `protected.json`, `lolbins.json`); `user-overrides.json` stays in Phase 6 | PLAN scope |

---

## 2. PRs

File paths are under `src/BloatKiller/` unless they start with `tests/`. Every PR also has release chores (version, changelog, maybe manifest or README) that the main session applies; they are not counted or listed.

### PR 020: faster scheduled-task reading
**Goal:** cut the 27.9 s spent *reading* 334 tasks, with every output field unchanged.
**Depends on:** merged work only (`Get-BkScheduledTask`, PR 005/010).
**Files:** `Private/Collectors/Get-BkScheduledTask.ps1`, `tests/Unit/Private/Collectors/Get-BkScheduledTask.Tests.ps1`, possibly `tests/Fixtures/MSFT_ScheduledTask.json`, or a new adapter + test if the plan picks `Schedule.Service`. 2-5 files.
**Note on the fix (decided here, see §4):** your timing says the *reading* is slow, not the Windows query (3.8 s). PR 010's own table says that case means "fix the reading code, no change of data source". The reading loop asks each trigger and action for its CIM class through `CimClass` (`$classOf`), which can make a call back to Windows per object; the class name is also in `CimSystemProperties.ClassName` and the type name, which are local. The plan first checks that hypothesis in the code and fixes it; `Schedule.Service` (a rewrite of the data source) is the plan review's second design shape, taken only if the plan finds the hypothesis doesn't hold. Only your re-test can measure the gain.
**Edge cases:** a fake task without `CimSystemProperties` (the test fixtures) still gives its class; monthly triggers still `Other`; damaged task still skipped with its verbose line; the timing line unchanged; every existing collector test still green (the safety net).

### PR 021: rule files and the rule loader
**Goal:** the three rule files with starter entries, the loader that checks them, and the shared shapes every indicator PR builds on.
**Depends on:** merged work only (`Get-BkFileText`, PR 017).
**Files:**
- `Data/known-bloat.json`: entries with `Id`, `Category` (Bloat or Pup), match keys (service name, task path, file name, company/signer, product; wildcards), `Description`, `SafeToDisable`, `Action`, `Notes`; plus `HelperNamePatterns` (updater, helper, agent, tray, notifier) for PR 024. Starter entries from PLAN §6's categories only (general knowledge, nothing from your machine)
- `Data/protected.json`: entries with name + required signer or folder (Defender and well-known EDR/AV, Intune/SCCM/Workspace ONE, VPN clients, BitLocker/TPM, Windows Update core); `CoreProcesses` (lsass, csrss, wininit, services, smss, svchost, winlogon, explorer, ...) with their expected folders
- `Data/lolbins.json`: binary name + argument pattern + reason (`powershell -enc`, `mshta http`, `rundll32` with an odd export, `regsvr32 /i:http`, `certutil -urlcache`, `wscript`/`cscript` from Temp)
- `Private/Engine/Get-BkRuleSet.ps1` + test: reads the three files once, checks each entry's required fields and patterns (a boundary: a bad entry names the file and entry and stops), returns `BloatKiller.RuleSet`
- `Private/Helpers/ConvertTo-BkIndicator.ps1` + test (name for the planner to settle): builds the one indicator shape `{ Id; Category; Severity; Reason; Detail }`; Severity and Category checked
- `tests/Shared/New-BkFakeRuleSet.ps1` and `tests/Shared/New-BkFakeContext.ps1`: made-up rules and context for every indicator test. The context shape (`Rules; Scan; InstalledPrograms; Detections; Now`) is written down here, so wave 2 never edits a shared test file
- delete `Data/.gitkeep`

About 9 files.
**Edge cases:** missing file (clear error naming it); invalid JSON; entry without a match key; protected entry without signer or folder (refused: see §1); bad wildcard or regex; duplicate `Id`; non-ASCII text (the module's 5.1 rule); rule files are read from the module folder, not the current folder.

### PR 022: indicators, file and trust
**Goal:** PLAN §4.3's signature problems, location, recent appearance and "hidden" checks. *Planned: [plan](../pull-requests/022-indicators-file-trust.md); signer vs CompanyName moved to PR 025 (one owner for the vendor-name rule, so the wave stays parallel).*
**Depends on:** PR 021 (`ConvertTo-BkIndicator`, the context and rule shapes, the fake builders); the card's `File` and `Origin` (PRs 011, 012).
**Files:** `Private/Enrich/Indicators/Get-BkSignatureIndicator.ps1`, `Get-BkLocationIndicator.ps1`, `Get-BkFootprintIndicator.ps1` (recent + hidden), each + test. 6 files.
**Edge cases:** unsigned vs invalid vs `HashMismatch` vs `NotTrusted`; catalog-signed Windows files are not "unsigned"; OriginalFilename `.MUI` suffix and case; Temp, AppData, Public, ProgramData root (not its subfolders), Recycle Bin; random-looking names (a measurable rule, e.g. long runs of hex/consonants, no false hit on `{GUID}` folders Windows makes); 8.3 user folders (`C:\Users\ABCDEF~1\AppData\...`) still match; "recent" uses the context's `Now`, never `Get-Date` inside; no version info *and* no installed owner for "hidden" (PLAN's "no window" isn't collected: left out, §4); host-program entries (no `File`) give nothing.

### PR 023: indicators, name and command line
**Goal:** name masquerading and abused built-in binaries (LOLBins). *Planned: [plan](../pull-requests/023-indicators-name-command-line.md); also owns `Data/lolbins.json` in wave 2 (one pattern tightened).*
**Depends on:** PR 021 (`CoreProcesses`, `lolbins.json`, shapes).
**Files:** `Private/Enrich/Indicators/Get-BkMasqueradeIndicator.ps1`, `Private/Helpers/Get-BkEditDistance.ps1`, `Private/Enrich/Indicators/Get-BkLolbinIndicator.ps1`, each + test; `Data/lolbins.json`. 7 files.
**Edge cases:** `svchost.exe` in `System32` and `SysWOW64` fine, anywhere else High; near misses `scvhost`, `lsasss`, `expl0rer` caught, but a short name one letter from a core name must not be flagged (`sms.exe` vs `smss.exe`): the plan sets a minimum length; case-insensitive; `.exe` optional; LOLBin on a process's command line, a task action's arguments and a startup entry's command; `-enc` abbreviations (`-e`, `-en`, `-EncodedCommand`); quoting; a host program with harmless arguments gives nothing.

### PR 024: indicators, process behaviour
**Goal:** odd parents (the "spawner" case), network, and PLAN's two "runs all the time" bloat signs. *Planned: [plan](../pull-requests/024-indicators-process-behaviour.md).*
**Depends on:** PR 021; the card's `Processes` (lineage, network: PRs 013, 014) and the process row (CPU, memory: PR 002).
**Files:** `Private/Enrich/Indicators/Get-BkParentIndicator.ps1`, `Get-BkNetworkIndicator.ps1`, `Get-BkIdleIndicator.ps1` (idle at logon; updater/helper names always running), each + test. 6 files.
**Edge cases:** Office app or browser parent starting `cmd`, `powershell`, `wscript`, `mshta`; `services.exe` starting something outside expected folders; parent exited (`ParentMissing`) gives nothing, not a hit; network not read (scan verdicts, §5 Q1) gives "not checked"; only TCP listening and network-reachable counts (UDP is counted as listening for every DNS lookup: Epic 02 limit); `http.sys` ports under PID 4 aren't the program's (limit stays, said in the reason); "no installed owner" connecting out uses `Origin`; idle thresholds from the process row only, never a second sample; per-copy vs per-card (20 chrome copies).

### PR 025: indicators, persistence and vendor
**Goal:** unusual start spots, one program started in 3 or more places, "belt and braces" (one vendor's service, task and Run key), bundled installs (matching InstallDate), and signer vs CompanyName (moved from PR 022). *Planned: [plan](../pull-requests/025-indicators-persistence-vendor.md); belt and braces finds the other entries by the installed program's folder (scan rows carry no signer).*
**Depends on:** PR 021; the card's `StartMethods` (PR 015); the context's `Scan` and `InstalledPrograms`.
**Files:** `Private/Enrich/Indicators/Get-BkPersistenceIndicator.ps1`, `Get-BkVendorIndicator.ps1`, each + test; `Private/Helpers/Get-BkProgramFile.ps1` + test (a `-NoSearch` switch: no disk search for scan rows). 6 files. The vendor key stays private to `Get-BkVendorIndicator` (its only user).
**Edge cases:** IFEO debugger, Winlogon `Shell` other than `explorer.exe` and `Userinit` other than `userinit.exe,` (trailing comma normal); AppInit present is the sign whatever `IsEnabled` says, with "Windows blocks these under Secure Boot" in the reason (Epic 01 limit); "3 or more places" counts distinct start entries, not running copies; host programs (shared svchost) never count as one program (PR 015 rule); vendor from signer, else company, never from a file name; Microsoft and empty vendors excluded from belt-and-braces; same install date for programs installed together on day one of a new PC (many matches: a limit, not a hit, the plan picks the rule).

### PR 026: knowledge base match and Defender detections
**Goal:** which `known-bloat.json` or `protected.json` entry an item is, for the verdict and the card's Knowledge base section; and Defender's existing detections for the file (PLAN §4.3). *Planned: [plan](../pull-requests/026-knowledge-defender.md); `Get-BkKnowledgeEntry -Card -Rules`; core processes are protected only as running processes in their folder.*
**Depends on:** PR 021.
**Files:** `Private/Engine/Get-BkKnowledgeEntry.ps1` + test, `Private/Adapters/Get-BkThreatDetection.ps1` + test (wraps `Get-MpThreatDetection`, read once per command), `Private/Enrich/Indicators/Get-BkDefenderIndicator.ps1` + test. 6 files.
**Edge cases:** protected needs name *and* signer or folder (a masquerading copy must fall through to the masquerade check); an item matching both lists: protected wins; several known-bloat entries: the most specific (service name before company) wins, said in the detail; wildcards; Defender off, removed or replaced by another AV (the cmdlet missing or failing) gives "not checked", not an error; detections listed by path, compared after `ConvertTo-BkWindowsPath`, ignoring case; no detections is a normal answer.

### PR 027: `Get-BkIndicators` and the verdict engine
**Goal:** run every family on a card and turn the indicators into PLAN §4.2's verdict, score, reasons and next step. *Planned: [plan](../pull-requests/027-indicators-verdict-engine.md); named `Get-BkIndicator` (the linter refuses plural nouns); verdict shape `{ Category; Score; Summary; Reasons; NotChecked; NextStep; KnowledgeEntry }` (plan §2.4), so PR 028 takes the knowledge entry from the verdict; adds `Get-BkMissingScanPart` (shared with the card's notes).*
**Depends on:** wave 2 (PRs 022-026: the family function names and PR 021's shapes).
**Files:** `Private/Enrich/Get-BkIndicators.ps1` + test, `Private/Engine/Get-BkVerdict.ps1` + test, `Private/Engine/Get-BkIndicatorContext.ps1` + test (reads rules, installed programs and Defender detections once). 6 files.
**Family contract** (fixed by the wave-2 plans, §1 of each): `Get-Bk<Family>Indicator -Card -Context`, at most one indicator per `Id` per card, nothing for a missing part, an empty `InstalledPrograms` meaning "owner list not read". **Candidates from wave 2's reviews:** an indicator for a protected *name* without its proof (non-core names; PR 026 §4); extract `Test-BkPathUnder` if a third caller of the folder `StartsWith` appears (PR 024 §11); the real context's `InstalledPrograms` must be the list the cards were built with.
**Edge cases:** one family throwing doesn't lose the others (a "could not check" reason instead); protected beats any score; any High malicious indicator is Suspicious, never Bloat; known PUP entry with no malicious indicator is PUP; Necessary needs a valid signature *and* an installed owner or Windows component, and nothing against it; too little evidence is Unknown; "not checked" parts listed; reasons sorted most serious first; next step per verdict from PLAN §4.2 (Suspicious: "export the card for security", no action).

### PR 028: the card's Knowledge base and Verdict sections
**Goal:** `Get-BloatInfo`, `Show-BloatInfo` and `Export-BloatInfoCard` show the knowledge base entry and the verdict instead of "not assessed yet".
**Depends on:** PR 027 (`Get-BkVerdict`, `Get-BkIndicatorContext`); PR 026 (`Get-BkKnowledgeEntry`).
**Files:** `Private/Enrich/Get-BkInfoCard.ps1` + test, `Private/Report/Get-BkCardSection.ps1` + test, `Public/Get-BloatInfo.ps1` + test (context built once per call), `tests/Shared/New-BkFakeCard.ps1`, `tests/Unit/Public/Redaction.EndToEnd.Tests.ps1` (a reason holding a user path is redacted). 8 files.
**Also:** complete `New-BkFakeCard`'s parts to the real shape (`File.IsOSBinary`, `SignerSubject`, `RequestedPath`, `ProductVersion`; the process's `Path`, `StartTime`, `ParentProcessId`); wave 2's tests add them locally with `Add-Member`, as they couldn't edit the shared builder.
**Edge cases:** a card read back from `Export-Clixml` without a verdict still renders (strict mode off in the renderer, PR 017); a verdict that failed shows its reason, the rest of the card still fills; no knowledge base entry says so plainly; reasons with paths are redacted by the existing text redaction; the HTML page encodes reason text.

### PR 029: the done test, every fixture case end to end
**Goal:** PLAN §7's done test as committed tests: made-up cards for clean, bloat, PUP, masquerade, LOLBin, spawner and protected (plus unknown) run through the real indicators and engine, each with its expected verdict and reasons.
**Depends on:** PR 027 (and the families it runs).
**Files:** `tests/Fixtures/VerdictCases.json`, `tests/Unit/Public/Verdict.EndToEnd.Tests.ps1` (folder for the planner to confirm). 2 files, tests only.
**Edge cases:** the masquerade case is a protected *name* in the wrong folder, and must not come out Protected; the protected case is a real-shaped Defender entry; the clean case must come out Necessary, not Unknown; each case's reasons checked by indicator `Id`, not by wording; a mutation (one family switched off) must fail a case.

### PR 030: verdicts in the scan
**Goal:** `Invoke-BloatScan` "enriches and classifies" (PLAN §2): every row gets its verdict, score and short reasons; `-Verbose` times each part (also the 6 s card question).
**Depends on:** PR 027; PR 028 (both change `Get-BkInfoCard`).
**Files:** `Public/Invoke-BloatScan.ps1` + test, `Private/Enrich/Get-BkInfoCard.ps1` + test (a quick mode: no hash, owner, network or task-run queries), `Private/Enrich/Get-BkFileInfo.ps1` + test (skip the hash; file info read once per path for the whole scan), `BloatKiller.Format.ps1xml` (verdict counts in the scan summary). 7 files.
**Also:** card building is cards × scan rows today (`Get-BkStartMethod` asks every row for its program files per card) and PR 025's belt-and-braces check does the same: index each row's program files once per scan.
**Edge cases:** the same file run by 20 items is read once; a failed card or verdict for one row doesn't stop the scan (row says why); a partial scan (`-Category Service`) still judged, with what's missing listed; not admin: fewer facts, "not checked" not "clean"; a scan saved with `Export-Clixml` and read back keeps the verdicts; time added to the scan reported in `-Verbose`; network reasons only on the card (Q1).

### PR 031: `Select-BloatItem`
**Goal:** PLAN §2's grid: tick the items to act on (Phase 4 acts on them).
**Depends on:** PR 030 (the verdict on each scan row).
**Files:** `Public/Select-BloatItem.ps1` + test, `Private/Adapters/Show-BkGridView.ps1` + test (wraps `Out-GridView -PassThru`). 4 files.
**Edge cases:** protected items are left out of the grid (they can never be selected); Suspicious items are shown but not returned, with a warning to escalate (PLAN §4.2); nothing is pre-selected (the grid can't, and Unknown must never be); cancel returns nothing; no grid available (Server Core, or no GUI) gives a clear error; items piped in or `-Scan`; returns the scan rows themselves, so Phase 4 gets the original objects.

### PR 032: the HTML report
**Goal:** the whole scan as one local page: items grouped by verdict, with score, reasons and next step; `-Redact` as for the card.
**Depends on:** PR 030; Q2 (how you call it).
**Files:** `Public/Show-BloatReport.ps1` + test (name per Q2), `Private/Report/ConvertTo-BkReportHtml.ps1` + test; reuses `Get-BkReportNote`, `ConvertTo-BkRedactedText`, `Set-BkFileText`, `Open-BkDocument` unchanged. 4 files.
**Edge cases:** every value HTML-encoded, a policy that forbids scripts (as PR 018); redact the text, then encode; hundreds of rows still one readable page (Suspicious first, Necessary collapsed or last); a scan without verdicts (an older saved scan) refused with a clear message; temp folder by default, new file each time, nothing opened if writing fails (PR 018 rules).

---

## 3. Waves and order

| Step | PRs | Kind | Why |
|---|---|---|---|
| 1 | **020, 021** | **Wave 1** | both depend only on merged work; 020 touches only the task collector, 021 only new files |
| 2 | **022, 023, 024, 025, 026** | **Wave 2** | each depends only on 021 (merged by then); no shared code or test files (shared builders are written in 021 and only read here). Confirmed by the plans: the signer-vs-company check moved from 022 to 025 so no helper is shared; 023 alone touches `lolbins.json`, 025 alone `Get-BkProgramFile` |
| 3 | 027 | serial | runs every wave-2 family |
| 4 | **028, 029** | **Wave 3** | both depend only on 027; 029 is tests only with its own fixture, no file in common with 028 |
| 5 | 030 | serial | changes `Get-BkInfoCard` after 028 |
| 6 | **031, 032** | **Wave 4** | both depend only on 030; no file in common |

Serial order: wave 1 → wave 2 → 027 → wave 3 → 030 → wave 4. Wave 2 is five PRs; if that is too many for one `planner` call, split it into 022-024 and 025-026, still with no shared files.

**Planning one ahead (Overlapping stages):**
| While this builds | Plan this | |
|---|---|---|
| wave 1 | nothing | 021 *is* the shapes wave 2 builds on, and its review may change them: plan wave 2 after 021 merges |
| wave 2 | **027** | it needs only the family function names (fixed in §2) and 021's merged shapes |
| 027 | **wave 3 (028, 029)** | against 027's planned `Get-BkVerdict` output; plan sync at merge |
| wave 3 | nothing | 030 changes `Get-BkInfoCard`, which 028 is changing: plan 030 after 028 merges |
| 030 | **wave 4 (031, 032)** | against 030's planned row fields; plan sync at merge; 032 needs Q2 answered first |

**Scope:** PLAN.md is unchanged by this outline. Q2 and Q3 below would change PLAN §2 or §4.3 if you choose them, so they wait for you.

---

## 4. Decisions made for you in this outline

| Decision | Why |
|---|---|
| PR 020 first fixes the reading code (the likely `CimClass` call per trigger and action); `Schedule.Service` only if that doesn't hold | your numbers put the time in reading, not in the query; PR 010's table says that means fixing the reading, not changing the data source. A smaller change, the same fields |
| The card is the indicators' evidence; one context per command | §1 |
| Severity in the indicators, points only in the engine | §1 |
| Protected means name **and** signer or folder | a masquerading copy must never be protected |
| Defender's existing detections (`Get-MpThreatDetection`) are read in Phase 3 | PLAN §4.3 lists them as an indicator; it only reads, once per command. Defender's own scan stays in Phase 5 |
| PLAN §4.3's "no window" is left out of "hidden" | nothing collected says whether a program has a window; the other two signs (no version info, no installed owner) are used |
| UDP ports don't count for the network indicator | every program doing a DNS lookup holds a UDP port (Epic 02 limit) |
| CSV export (PLAN §3's Report folder) is not in this epic | PLAN §7's Phase 3 deliverables don't include it |
| Protected items are left out of `Select-BloatItem`'s grid; Suspicious ones are shown but never returned | PLAN §0 "protected always wins", §4.2 "escalate, no automatic action" |

## 5. Open questions for you (recommended default applied until you answer)

| # | Question | Recommended default | Blocks |
|---|---|---|---|
| Q1 | Judging every scan row needs file details (signature, version, owner program) for every program, which Epic 02 kept out of the scan for speed. Should `Invoke-BloatScan` classify every row (PLAN §2 says it does), adding time to each scan? | **Yes**, with a quick read (no hash, no network or owner queries; each file once), timed in `-Verbose`; PR 020's saving should more than pay for it. The card's verdict can add network reasons the scan's can't; both say so | PR 030 |
| Q2 | PLAN §2 has no command for the scan-wide HTML report. How should you call it? | **A new command `Show-BloatReport -Scan [-Redact] [-Path]`**, like `Show-BloatInfo`. Needs PLAN §2 updated (main session, after your OK). Alternative: `Invoke-BloatScan -Report <path>` (no new command, but mixes reading and writing) | PR 032 |
| Q3 | PLAN §4.3's "respawns quickly after being stopped" needs the tool to stop a program, and Phase 3 is read-only. | **Move it to Phase 4** (actions), next to `Test-BloatDrift`; PLAN §4.3 unchanged, §7 notes the move after your OK | nothing |
| Q4 | PLAN §6 says each known-bloat entry is reviewed with you before it's added. Under the epic workflow, can that review happen at the epic test? | **Yes:** PR 021 adds a starter list from PLAN §6's categories (general names only); the handoff lists every entry, and you strike any before `main`. Phase 3 only labels items, it disables nothing | nothing (021 proceeds; you review at the handoff) |

**Settled by you (2026-12-17):** Q1 and Q2 take their recommended defaults. Q1: `Invoke-BloatScan` judges every row with a quick read (no hash, no network); this is PR 030's design. Q2: a new `Show-BloatReport -Scan [-Redact] [-Path]`; PLAN §2 is updated by the main session as part of PR 032's release chores, with this answer as its authority. Q3 and Q4 keep their defaults until the epic handoff.
