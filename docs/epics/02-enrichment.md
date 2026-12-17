# Epic 02: enrichment and the context card (Phase 2)

**Status:** ✅ Tested by you 2026-12-17 and approved; merged into `main`. Module version 0.15.0
**Goal:** for any item the scan finds, answer "what is it, where did it come from, what is it doing?" (PLAN.md §4.1), and show it as a context card: in the console (`Get-BloatInfo`), as a local HTML page (`Show-BloatInfo`), and as redacted text you can choose to paste to the AI (`Export-BloatInfoCard -Redact`).

> **Read-only.** Nothing in this epic changes your computer. The AI runs only mocked tests on made-up data.

## Planned PRs
| PR | What | Card section (PLAN §4.1) |
|---|---|---|
| 010 | Split the scheduled-task timing into "query" and "reading", to find what makes that scan take 33 s | none: an Epic 01 follow-up |
| 011 | File identity and trust: version info, signature, SHA-256, file dates; resolve bare program names (`powershell.exe`) to a full path (deferred from Epic 01) | Identity, Trust |
| 012 | Origin: the installed program that owns a file (Uninstall entries, which include MSI products; machine-wide or per-user from where the entry is), or its Store package | Origin |
| 013 | Lineage: parent chain, children, command line, and the account a process runs as (deferred from PR 002). svchost breakdown: which services share a process, so a service's CPU and memory can be shown (deferred from PR 006) | Lineage, For svchost |
| 014 | Network: listening ports and remote connections per process. The rest of Behaviour (CPU now and average, memory, handles, threads, uptime) already comes from the process collector | Behaviour |
| 015 | How it starts: every way the same program starts that the collectors know (services, startup entries, scheduled tasks), and for a scheduled task its last run, last result and next run (deferred from PR 005) | How it starts |
| 016 | `Get-BloatInfo`: the card in the console, joining all of the above. Refuses 32-bit PowerShell on 64-bit Windows like `Invoke-BloatScan` (registry views would be redirected; PR 012 review) | all |
| 017 | `Export-BloatInfoCard -Redact`: the card as text you can paste or save, with your user name, computer name, domain, profile folders, SIDs and private addresses taken out. One section renderer for the console and every export | presentation |
| 018 | `Show-BloatInfo`: the card as a local HTML page | presentation |
| 019 | Review follow-up: one committed end-to-end test of the done test (made-up identifying names through the real `Export-BloatInfoCard -Redact` and the page; tests only) | none |

The original PR 016 (HTML and redaction) was split into 017 and 018 the same way (about 17 files). The original PR 015 was split into 015 and 016 at its plan review: as one PR it was about 15 files and 6 new functions, past the size the plan review allows (8 files).

**Phase 2 is done when** (PLAN §7): a made-up item renders a complete card, and redaction removes the username, computer name and domain (not just profile paths).

**Not in this epic:**
- The card's **Knowledge base** and **Verdict** sections: Phase 3 (the bloat and protected lists, the verdict engine). Here they show "not assessed yet".
- **"Relaunched N times since boot":** a single scan can't see past restarts; Windows keeps that only in audit logs that are usually off. Phase 3's "respawns quickly" check will stop and watch instead.
- **WMI event subscriptions** stay deferred (your Epic 01 answer), so "every way it starts" means every way the collectors find; the card says WMI isn't checked.
- A task's raw XML (PR 005): nothing on the card needs it.
- **Matching by vendor** (PLAN §4.1 "same binary or vendor"): "How it starts" matches the same program file only. Other programs by the same company are Phase 3's "belt and braces" check, which has the vendor lists (PR 015).
---

## 1. What this epic adds

Three commands, all read-only towards your computer:

| Command | What it does |
|---|---|
| [Get-BloatInfo](../../src/BloatKiller/Public/Get-BloatInfo.ps1) | The context card in the console, for any process, service, startup entry or scheduled task in a scan. Look up by name (wildcards; `.exe` optional; service display names and task paths too) or pipe items from `$scan`. Runs a scan first if you don't give one |
| [Export-BloatInfoCard](../../src/BloatKiller/Public/Export-BloatInfoCard.ps1) | The card as plain text, to paste or save (`-Path`). `-Redact` takes out your user, computer and domain names, other accounts, profile folders, SIDs and private addresses |
| [Show-BloatInfo](../../src/BloatKiller/Public/Show-BloatInfo.ps1) | The card as a page in your browser (a new file in your temp folder, or `-Path` ending in `.html`), `-Redact` as above. Returns the page's path |

The card's sections (PLAN §4.1): Kind, Name, Command, File, Identity (description, product, company, version, original name), File dates, Signature (status, type, signer, issuer, timestamp), SHA256, Origin (the installed program or Store package that owns the file), How it starts (every service, startup entry and task that runs the same program, with each task's last run, result and next run), Running (each copy: CPU now and average, memory, handles, threads, uptime, account), Lineage (parent chain and children), Network (ports open to the network, connections to other computers), Services inside (for svchost), Knowledge base and Verdict ("not assessed yet" until Phase 3), Notes (what wasn't checked and why).

Also: the scheduled-task scan's time is split in `-Verbose` (PR 010), to find what took 33 s in your Epic 01 test.

---

## 2. How to test it (about 30 minutes)

Use a **64-bit** PowerShell window **run as administrator** (step 6 is the exception). One full pass in either **PowerShell 7** or **Windows PowerShell 5.1** is the minimum; both if you can.

### Step 1: tests, and the task timing
```powershell
cd c:\dev\bloat_killer
git checkout epic/02-enrichment
.\build\Invoke-Tests.ps1                         # all green (977)
Import-Module .\src\BloatKiller\BloatKiller.psd1 -Force
$scan = Invoke-BloatScan -Verbose                # look for: "Scheduled tasks: the Windows query took X s; reading N tasks took Y s"
```
Tell me the two task numbers. If the query is most of the 33 s, Windows is the slow part and there is little to gain; if reading is, Phase 3 can speed it up.

### Step 2: cards by name
Pick items you know. Common ones that most Windows computers have:
```powershell
Get-BloatInfo OneDrive -Scan $scan               # usually a per-user program: Origin, startup entry, running copy
Get-BloatInfo Dnscache -Scan $scan               # DNS Client, a service inside svchost: Services inside, the account (NETWORK SERVICE)
Get-BloatInfo 'MicrosoftEdgeUpdate*' -Scan $scan # Edge's update tasks: last run, result, next run; How it starts also lists the edgeupdate services
Get-BloatInfo explorer -Scan $scan               # a host program: its own card, Lineage, children
Get-BloatInfo svchost -Scan $scan | Select-Object -First 3   # one card per svchost copy
```
For each card, check against what you know or another tool:
- **Signature:** Explorer → file → Properties → Digital Signatures (Windows files are often catalog-signed: `Valid (Catalog)`).
- **Origin:** Settings → Apps → Installed apps, or Programs and Features: the same program and publisher.
- **How it starts:** `services.msc`, Task Manager → Startup apps, `taskschd.msc` (last run and next run times).
- **Running / Network:** Task Manager → Details (user name), Resource Monitor → Network (listening ports, connections).
- **Lineage:** Process Explorer (Sysinternals; keep the VirusTotal options off): parent and children.
- Anything that reads badly, says `?` where Windows clearly knows the value, or takes long: tell me which item and which section.

Also tell me roughly how long a card takes (`Measure-Command { Get-BloatInfo OneDrive -Scan $scan }`).

### Step 3: from the pipeline
```powershell
$scan.Services | Where-Object StartType -eq 'Automatic' | Select-Object -First 3 | Get-BloatInfo -Scan $scan
$scan.StartupItems | Get-BloatInfo -Scan $scan | Select-Object Kind, Name        # one card each
$scan.Processes | Where-Object ProcessId -eq 1234 | Get-BloatInfo -Scan $scan    # by process ID: put in one from Task Manager
```

### Step 4: redacted text
```powershell
Get-BloatInfo OneDrive -Scan $scan | Export-BloatInfoCard -Redact | Set-Clipboard
```
Paste it into Notepad and read it all. **This is the epic's done test:** your user name, computer name and domain must not appear anywhere: not in paths, accounts, host names or command lines. `<user>`, `<computer>`, `<domain>`, `<SID>`, `<private-ip>` should appear instead. Also try one of your own services that runs as a domain account, if you have one. Tell me anything that slipped through (you can describe it rather than paste it).

### Step 5: the page
```powershell
Get-BloatInfo 'MicrosoftEdgeUpdate*' -Scan $scan | Show-BloatInfo
Get-BloatInfo OneDrive -Scan $scan | Show-BloatInfo -Redact
```
It opens in your browser and prints the file's path (in your temp folder; nothing deletes these files). Check that it reads well, and that it looks right in dark mode if your browser uses it.

### Step 6: without administrator rights (a normal PowerShell window)
```powershell
Import-Module .\src\BloatKiller\BloatKiller.psd1 -Force
$scan = Invoke-BloatScan                         # warns: processes and tasks show less
Get-BloatInfo Spooler -Scan $scan                # no failure; Notes: "Not run as administrator..."; Running: the account, or "owner unknown: <reason>"
```
Tell me which of the two Running shows: whether Windows gives a SYSTEM process's owner to a normal window is one of the things only your machine can answer.

### Step 7: two error IDs I could only read from Windows' definitions
Back in the administrator window from steps 1-5:
```powershell
& (Get-Module BloatKiller) { Get-BkScheduledTaskRunInfo -TaskPath '\' -TaskName 'BloatKillerNoSuchTask' }
```
Expect **no output and no error**. An error instead means Windows reports a missing task differently than its definition file says. Tell me the error ID shown, and I'll add it. (The network "not found" ID is checked by any card of a process with no ports: Network should say `0 ports listening`, not an error.)

---

## 3. Decisions made for you

| Decision | Why | PR |
|---|---|---|
| File details (signature, hash, origin...) are read **per card**, not during the scan | the scan stays as fast as Epic 01; a card reads one program's files | 011 |
| Bare program names (`powershell.exe`) resolve through the system folders and the `App Paths` registry, as Windows does | start entries often omit the folder | 011 |
| A file belongs to an installed program when it is inside that program's install folder (longest folder wins); MSI products count; Store apps by package folder | the Uninstall entries rarely list files | 012 |
| The icon or uninstaller folder counts only when a program has no usable install folder; Temp, Downloads, Desktop and broad folders (`C:\Users`, Common Files...) never own a file | an uninstaller left in Downloads would otherwise "own" everything there, hiding Phase 3's "no installed owner" warning sign | 012 |
| Every UDP port counts as listening (a browser's or a DNS lookup's port too); the card prefixes each port with TCP or UDP | UDP has no "listening" state to tell them apart | 014 |
| Network addresses are shown as numbers; no names are looked up | a lookup would send queries from your machine, and would slow the card | 014 |
| A start entry whose path still holds a variable (another user's `%LOCALAPPDATA%`) is not matched to your program | expanded with your profile, it would match the wrong file | 015 |
| A start entry that runs through a host (`rundll32`, `cmd`...) shows no File, Signature or Origin, only its Command and a note | the host's Microsoft signature would make an unknown DLL or script look trusted | 016 |
| No `-Id` or `-Service` parameter on `Get-BloatInfo` (PLAN §2 lists them): look up by name, or pipe a scan row (`$scan.Processes \| Where-Object ProcessId -eq 1234 \| Get-BloatInfo -Scan $scan`) | one way to pick items; names already cover service names. **Needs your OK**: see §6 | 016 |
| Shared host programs (svchost, rundll32, cmd, powershell, java, python, node...) don't count as "the same program" when matching how things start | otherwise every svchost service would list every other one | 015, 016 |
| One card per program (its running copies grouped), except host programs: each svchost copy is its own card | a card per svchost copy is what you'd want to inspect | 016 |
| Owner and network are asked only if the process ID still belongs to the scanned process (start time checked) | IDs are reused; a stale scan could show another program's details | 016 |
| Redaction works on the rendered text, not on the card's fields | a field added later can't leak silently; a name anywhere is caught | 017 |
| Public remote addresses, file hashes and publishers are **kept** when redacted | they are what a reader needs to judge the item, and identify nothing about you | 017 |
| Built-in accounts and well-known groups (SYSTEM, LOCAL SERVICE, Users, Administrators...) are kept; `IIS APPPOOL\<pool>` names are redacted | they name Windows, not a person; a pool is often named after a site | 017 |
| A version number that looks like a private address (`10.2.0.15`) is redacted too | the safe side | 017 |
| The HTML page goes to your temp folder by default, a new file each time, never deleted by the tool; `-Path` must end in `.html` or `.htm` | `Show-BloatInfo` alone leaves nothing in your working folder; another extension wouldn't open in the browser | 018 |
| If the page can't be written, nothing is opened | an older page of the same name, perhaps unredacted, would open instead | 018 |
| The export and the page take cards from the pipeline only (`Get-BloatInfo x \| ...`) | name lookup and its errors stay in one command | 017, 018 |
| The HTML page is static, with a policy that forbids scripts | card text comes from your computer and could contain markup | 018 |

## 4. Reviews

Every PR had: a written plan with a self-review (§11); tests on PowerShell 7 and 5.1; lint; mutation checks (code broken on purpose, one change at a time, to prove a test fails). PRs 011–018 also had a code review at high effort and a standards review and a spec review by two separate read-only agents; PR 010 (5 lines) was reviewed by hand, and its code review found gaps in this outline instead, now filled. Fixes are in each PR's §12. The ones that matter most:

- **Trust shown wrongly:** a crafted certificate could display as signed by "Microsoft Windows", as the signer was read from the subject text (011). Windows is now asked for each certificate's name.
- **Wrong owner:** an uninstaller in Downloads or Temp made its program the owner of every file there (012). Fixed.
- **Wrong "How it starts":** another user's `%LOCALAPPDATA%` task matched to your program; one `cmd.exe` action hid a task's real program; two vendors' `javaw.exe` apps counted as one program (015). All fixed.
- **Wrong cards:** svchost cards collapsed into one; a reused process ID could show another program's owner and ports; a rundll32 entry showed Microsoft's signature for an unknown DLL; `Get-BloatInfo fakeupdater` missed `fakeupdater.exe` (016). All fixed.
- **Leaks in redaction:** your domain inside host names (`PC01.corp.example.com`); a related service's domain account; Entra ID SIDs; a name that matched nothing overwrote an export file with only its header (017). All fixed and tested.
- **Wrong page:** a page that failed to write would have opened the old one, perhaps unredacted; the page showed empty sections the text export skips (018). Fixed.
- **Errors swallowed or misread:** "not found" errors told apart by error ID, not category; Windows' task HRESULT read from its definition file (014, 015).
- **The done test, end to end:** the tests check the renderer and the redactor separately. In the epic review a made-up card holding a made-up user, computer, domain, domain service account, SID and private addresses (in paths, a UNC host name, accounts and the command line) was run through the real `Export-BloatInfoCard -Redact` and the page's HTML: none of them survived. Not yet a committed test (see §6).
- **A bug in my own checking:** the mutation runner misread failure counts of 10 or more as 0. It only ever made a caught mutation look missed (extra tests, no gaps). Fixed in PR 017.

## 5. Known limits

- **WMI event subscriptions** aren't checked (your Epic 01 decision); the card says so.
- **Short (8.3) paths** (`C:\PROGRA~1\...`) in a start entry don't match the long path, so that entry may be missing from "How it starts".
- **Ports Windows opens for a program** (http.sys) show under the System process (ID 4), not the program.
- **UDP client ports** (a browser's, DNS lookups) count as listening, and as open to the network when bound to all addresses. A connection to another address of this computer (not the one it came from) counts as "to other computers".
- **Origin** is found by folder: a program whose Uninstall entry names no install folder, and keeps its uninstaller in a different folder from the program, shows "No installed program or Store package found".
- **Signature or hash read errors** leave those fields empty; `Get-BloatInfo -Verbose` says why.
- **Redaction** catches names as Windows writes them; a nickname or email address written some other way in a command line isn't caught. The note at the top says to read it first.
- **Piping many items** to `Get-BloatInfo` builds each card separately: fine for a handful, slow for hundreds.
- **Pages pile up** in your temp folder: one per `Show-BloatInfo` call, never deleted by the tool.
- Knowledge base and Verdict say "not assessed yet": Phase 3.

## 6. What I need back

1. Step 1's two task timings.
2. Any card section that is wrong, unclear or `?` where Windows knows the value (item and section), and how long a card takes.
3. Step 4: anything identifying that survived `-Redact`.
4. Step 6: the account, or "owner unknown". Step 7: no output, or the error ID.
5. `-Id` / `-Service` (§3): OK to drop them and update PLAN.md §2 to "by name or from the pipeline" (recommended), or should `Get-BloatInfo` get them (a fix PR)?
6. Whether `epic/02-enrichment` can merge into `main`.

---

## 7. Your test results (2026-12-17) and what follows

| Step | Result |
|---|---|
| 1. Task timing | The Windows query took 3.8 s; reading 334 tasks took **27.9 s** (scan total 31.7 s; processes 3.0 s, services 5.5 s, startup 8.5 s). **Reading is the slow part**, so Phase 3 can speed it up: the first thing to try is the Task Scheduler's own interface (`Schedule.Service`), considered and left out in PR 010 |
| 2. Cards by name | OK. One card (`OneDrive`) took 6.1 s |
| 3. Pipeline, 4. Redacted text, 5. Page | OK |
| 6. Not administrator | Spooler: `owner unknown: ... GetOwner returned 2` (Windows refused the owner of a SYSTEM process to a normal user). The note is shown, no failure: as designed |
| 7. Error ID | No output, no error |

**Carried into Epic 03 (not blocking):** the scheduled-task reading time (27.9 s of 31.7 s); a card taking about 6 s (most likely the file signature and hash reads and the registry-wide Origin scan; to be measured with `-Verbose` first); **still open: PLAN.md §2 lists `Get-BloatInfo -Id/-Service`, which PR 016 did not build** (recommended: change PLAN §2 to "by name or from the pipeline"; needs your OK, as it changes PLAN's interface).
