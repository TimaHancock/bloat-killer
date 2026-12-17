# Bloat Killer — Project Plan

A Windows tool that finds programs, services, startup entries and scheduled tasks that waste resources, explains what each one is and where it came from, and helps you decide whether it is **bloat, necessary or possibly malicious**. It then disables the bloat in a way you can undo, and the change lasts through reboots.

---

## 0. Ground rules

| Rule | What it means |
|---|---|
| **No AI inspection of this machine** | The AI assistant never lists, queries or tests the live processes, services, startup items or tasks. All development tests use mocked or made-up data. Only you run the tool, and its reports stay on your computer. |
| **AI advice is limited** | The assistant only gives advice on items you name or paste (see the context card, §4.4), plus a general list of commonly known bloat. |
| **Dry run by default** | Nothing changes unless you pass `-Apply` (or confirm in the picker). |
| **Every change can be undone** | Before each change, the tool saves the original state to a restore file. Changes disable things; they never delete or uninstall. |
| **Protected list always wins** | Security, management and OS-critical components (EDR/AV, Intune/SCCM, VPN, Windows core) can never be selected. |
| **Hand malware to security tools** | The tool *flags* likely malware and tells you to escalate it to EDR or your incident response process. It does not kill or delete it, so evidence is kept. |
| **No kernel drivers** | Drivers are never collected, judged or disabled. Disabling the wrong one can stop Windows from booting. (Decided at the Epic 01 handoff.) |
| **Fully offline** | The tool never sends file hashes or files to any online service. VirusTotal was dropped from scope because of licensing (§9). |

### Environment (confirmed)
- Local admin: **yes**. Machine-wide services and tasks are in scope, and actions check that the session is elevated.
- PowerShell: **5.1 and 7 both installed**. The tool targets 5.1 syntax, and the tests run on both.
- Execution policy allows local scripts.
- The user is IT staff and authorized to make these changes.
- Changes **last through reboots** (disable, not just stop).

---

## 1. Technology: PowerShell

| | **PowerShell** | Python | Rust |
|---|---|---|---|
| Already on a company PC | ✅ | ❌ Usually needs installing | ❌ Needs a toolchain |
| Native access to services, tasks, registry, CIM, Authenticode and Defender | ✅ Built in | ⚠️ Through pywin32 and psutil | ⚠️ Through the windows-rs crate, more verbose |
| How EDR/AppLocker treats it | ✅ A readable script that can be signed | ⚠️ PyInstaller exes often get flagged | ⚠️ An unsigned exe gets flagged |
| Testing with mocks | ✅ Pester `Mock` | ✅ | ⚠️ Harder |
| Simple GUI | ✅ `Out-GridView`, HTML, WPF | ⚠️ | ❌ |

**Decision:** a PowerShell script module (`BloatKiller.psd1`/`.psm1`), written in syntax that works on 5.1, tested with **Pester 5** on both 5.1 and 7.

---

## 2. Interface

**A command line, an optional selection grid and HTML context cards. Automate scans only, never killing.**

| Command | Purpose |
|---|---|
| `Invoke-BloatScan` | Collects processes, services, startup items and tasks; enriches and classifies them |
| `Get-BloatInfo <name> [-Scan]`, or items piped from a scan | Shows a rich **context card** for a single item (§4) |
| `Show-BloatInfo` | Opens the same card as a local HTML page |
| `Export-BloatInfoCard -Redact` | Text version of the card with your username, hostname, domain and user paths removed, to paste to the AI if you choose |
| `Select-BloatItem` | Opens `Out-GridView -PassThru` so you can tick the items to act on |
| `Invoke-BloatFix -WhatIf / -Apply` | Stops items and disables them persistently |
| `Restore-BloatChange -Last / -All / -Id` | Undoes changes |
| `Test-BloatDrift` | Finds items that re-enabled themselves after you disabled them (common with updaters and PUPs) |
| `Register-BloatScheduledScan` | Optional weekly scheduled task that only writes a report |

---

## 3. Architecture

This uses the standard PowerShell module layout: source under `src/`, tests kept separate and mirroring it, and only `Public/` functions exported.

```
bloat_killer/
├─ PLAN.md                         this document
├─ README.md / CHANGELOG.md        (added in PR 001)
├─ build/                          helper scripts: run tests, run the linter (PSScriptAnalyzer)
├─ docs/pull-requests/             one plan file per PR, approved before any code is written
├─ src/BloatKiller/                the module itself
│   ├─ BloatKiller.psd1            manifest: version, PS 5.1 minimum, which functions are exported
│   ├─ BloatKiller.psm1            loader: dot-sources Private/ then Public/
│   ├─ Public/                     commands you type (Invoke-BloatScan, Get-BloatInfo, ...)
│   ├─ Private/                    internal; never exported
│   │   ├─ Adapters/               thin wrappers around every system call (what tests mock)
│   │   ├─ Helpers/                functions shared by collectors; they reach the system only through Adapters/ (e.g. Split-BkCommandLine, Read-BkRegistryKey)
│   │   ├─ Collectors/             read-only: Get-BkProcess, Get-BkService, Get-BkStartup, Get-BkScheduledTask
│   │   ├─ Enrich/                 Get-BkFileInfo, Get-BkOrigin, Get-BkLineage, Get-BkNetworkActivity, Get-BkStartMethod, Get-BkInfoCard (joins them into the card object),
│   │   │                          Get-BkIndicators, Get-BkReputation (Defender + Sysinternals only)
│   │   ├─ Engine/                 Get-BkVerdict: verdict + score + reasons
│   │   ├─ Actions/                Stop / Disable / Restore + journal
│   │   └─ Report/                 HTML report, context cards, CSV export
│   └─ Data/                       known-bloat.json, protected.json, lolbins.json, user-overrides.json
└─ tests/
    ├─ Unit/Public, Unit/Private   Pester tests mirroring src/ (every system call mocked)
    └─ Fixtures/                   made-up JSON items (fake processes, services, tasks)
```

---

## 4. Process context and triage (new)

The aim is to answer four questions for any item: **What is it? Where did it come from? What is it doing? Should it be here?**

### 4.1 What the context card shows

| Section | Fields | Source (all local) |
|---|---|---|
| **Identity** | File name, full path, FileDescription, ProductName, CompanyName, version, OriginalFilename | `FileVersionInfo` |
| **Trust** | Signature status (valid / unsigned / invalid / catalog-signed), signer, issuer, timestamp, SHA-256 | `Get-AuthenticodeSignature`, `Get-FileHash` |
| **Origin** | Installed program that owns it (Uninstall keys: DisplayName, Publisher, InstallDate, InstallLocation), MSI product, AppX/Store package, per-user or machine-wide install, file created/modified dates | Registry, `Get-AppxPackage`, file system |
| **How it starts** | Service (with start type and account), Run key, Startup folder, scheduled task (with trigger), launched by another process, or WMI. **Every** persistence spot for the same binary or vendor | Collectors, cross-referenced |
| **Lineage** | Parent chain (e.g. `services.exe → svchost.exe → X`), children, how many times it was relaunched since boot, command line | CIM `Win32_Process` |
| **Behaviour** | CPU (current and average), working set and private memory, handles, threads, uptime, listening ports, remote connections (IP:port, count) | `Get-Process`, `Get-NetTCPConnection`, `Get-NetUDPEndpoint` |
| **For svchost** | Which services run in that svchost instance (so "svchost.exe uses 1 GB" turns into specific named services) | `Win32_Service.ProcessId` |
| **Knowledge base** | Plain-English "what this is", whether it's safe to disable, the recommended action, and notes (e.g. "re-enables itself via a scheduled task") | `known-bloat.json` / `protected.json` |
| **Verdict** | One of the categories below, with a score, the reasons behind it and the recommended next step | Engine |

### 4.2 Verdict categories

| Verdict | Meaning | Default action |
|---|---|---|
| 🛡️ **Protected** | OS-critical, security or management | Can't be acted on |
| ✅ **Necessary** | Signed by a known vendor and tied to a program you use, or a required driver or OS component | No action |
| 🟡 **Bloat** | Known bloat, or a legitimate program you don't need running all the time | Suggest disable |
| 🟠 **PUP** | Adware, a "driver updater" or "optimizer", a toolbar, a bundled extra | Suggest disable and uninstall |
| 🔴 **Suspicious / possibly malicious** | Malicious indicators found (below) | **Escalate**: no automatic action; export the card for security |
| ⚪ **Unknown** | Not enough evidence | Review by hand; never pre-selected |

### 4.3 Indicator checks

**Malicious indicators** (each adds to the score and becomes a reason on the card):
- **Name masquerading:** a system binary name in the wrong place (`svchost.exe` outside `System32`/`SysWOW64`), or a near-miss spelling (`scvhost`, `lsasss`, `expl0rer`) caught by an edit-distance check against the core binary names
- **Signature problems:** unsigned or invalid signature, the signer doesn't match the claimed CompanyName, or OriginalFilename ≠ the file name on disk
- **Location:** runs from `%Temp%`, `%AppData%`, `%Public%`, `ProgramData` root, the Recycle Bin, or a path with random-looking names
- **Odd parents:** an Office app or browser starting a shell or script host, or `services.exe` starting something outside expected paths
- **Abused built-in binaries:** `powershell -enc`, `mshta http…`, `rundll32` with an odd export, `regsvr32 /i:http`, `certutil -urlcache`, `wscript` running from Temp (`lolbins.json`)
- **Persistence:** set up in unusual spots (IFEO debugger, Winlogon Shell/Userinit, AppInit_DLLs; WMI event subscriptions deferred to a later phase at the Epic 01 handoff, so Autoruns covers them meanwhile), or a single binary set up in 3 or more places
- **Network:** an unsigned process listening on a port, or connecting out with no installed-program owner
- **Recent appearance:** binary created recently and not tied to any installed program
- **Hidden:** no window, no version info, no Uninstall entry
- **Defender:** existing detections for the path (`Get-MpThreatDetection`)

**PUP and bloat indicators:**
- Vendor matches known OEM, updater or consumer-app patterns
- Runs at logon but does nothing useful while idle (memory held, low activity)
- Updater/helper/agent/tray/notifier binaries kept running all the time
- The same vendor has a service, a task and a Run key together ("belt and braces")
- Respawns quickly after being stopped
- Installed at the same time as another program (bundled), based on matching InstallDate

**Optional reputation checks (local only, you trigger them):**
- `Start-MpScan -ScanType CustomScan -ScanPath <file>` runs a local Defender scan of that one file
- Integrates with Sysinternals `sigcheck`/`autorunsc` when they're installed (not required). It always runs them **without** their `-v`/VirusTotal switches

### 4.4 Getting a second opinion from the AI
`Get-BloatInfo foo.exe | Export-BloatInfoCard -Redact` produces the card as plain text (identity, signer, origin, how it starts, behaviour), with your user, computer and domain names, other accounts, profile folders (`C:\Users\<user>\`), SIDs and private addresses replaced (PR 017). You decide whether to paste it. This lets the AI assess **only the items you choose**, which keeps to the no-inspection rule.

---

## 5. Persistent disabling (lasts through reboots)

| Item type | How it's disabled | How it's undone |
|---|---|---|
| Service | Stop it, then set StartupType to `Disabled` (or `Manual` if dependencies need it) | Set the saved StartupType back, and restart it if it was running |
| Run key / Startup folder | Set the `StartupApproved` flag to disabled (the same thing Task Manager does). The entry stays, so it's fully undoable | Clear the flag |
| Scheduled task | `Disable-ScheduledTask` | `Enable-ScheduledTask` |
| Running process | `Stop-Process` (and any children if you choose) after its startup sources are disabled | n/a (starts again on next launch) |

- **Dependency check:** before disabling a service, it lists the services that depend on it and warns you.
- **Drift:** `Test-BloatDrift` compares the current state against the journal and reports items that turned themselves back on, along with *what* re-enabled them, if that can be found.

---

## 6. Known-bloat starter categories (general knowledge, not from this machine)

Each entry is reviewed with you before it's added, and each includes a description and a safe action.
- **OEM utilities:** vendor assistant, support, update and telemetry suites; trial antivirus
- **Updaters always running in the background:** Adobe/Acrobat update service, Java update scheduler, Apple Software Update, and the logon-launch parts of browser updaters (keep the scheduled update tasks)
- **Consumer apps that start at logon:** Spotify, Steam, Discord, consumer Skype, iTunes helper, Xbox Game Bar, Phone Link
- **Windows consumer services:** Xbox services, Retail Demo, Fax, Maps broker, and similar
- **Common PUPs:** toolbars, "driver updaters", "PC optimizers", coupon/shopping add-ons, search hijackers

Default **protected** list: Defender and third-party EDR/AV, Intune/SCCM/Workspace ONE, VPN clients, BitLocker/TPM, Windows Update core, LSASS/CSRSS/wininit/services and other critical OS processes. You add your company's own agents to `protected.json` locally; the AI doesn't need to know them.

---

## 7. Phases

| Phase | Deliverable | Done when |
|---|---|---|
| **1. Skeleton + collectors** | Module scaffold, system adapters, 4 read-only collectors, Pester setup on 5.1 and 7 | Tests pass on fixture data; `Invoke-BloatScan` outputs objects |
| **2. Enrichment + context card** | `Enrich/*` (file info, origin, lineage, network, svchost breakdown), `Get-BloatInfo`, `Show-BloatInfo`, `Export-BloatInfoCard -Redact` | A fixture item renders a complete card; redaction removes the username, hostname and domain |
| **3. Indicators + verdicts + report** | `Get-BkIndicators`, rule JSON files, verdict engine, HTML report, `Select-BloatItem` | Every fixture case (clean, bloat, PUP, masquerade, LOLBin, spawner, protected) gets the expected verdict and reasons |
| **4. Actions + restore + drift** | Persistent disable, dependency warnings, journal, `Restore-BloatChange`, `Test-BloatDrift` | Every action round-trips in mocked tests; protected and suspicious items are refused |
| **5. Reputation + automation** | Defender on-demand scan, optional Sysinternals integration, weekly report-only task | Sysinternals is called without VirusTotal switches; tested with mocks |
| **6. Polish** | README, signing guidance, `user-overrides.json`, first live `-WhatIf` run **done by you** | You've run it end-to-end and are happy with it |

---

## 8. Testing without seeing the machine
- Every call that **reads or changes system state** goes through a function in `src/BloatKiller/Private/Adapters/`, and Pester mocks those functions. Searching that folder therefore lists everything the tool can touch. Plain utilities (`Get-Date`, `Start-Sleep`) are mocked directly.
- `Tests/Fixtures/*.json` hold **made-up** items (e.g. `FakeVendorUpdater.exe`, `scvhost.exe` in `%Temp%`, an Office app starting `powershell -enc`).
- You do the first live runs, with `-WhatIf`. Share only the cards you choose, using `-Redact`.

## 9. Decisions
1. **VirusTotal**: **dropped from scope.** The terms for the free Public API forbid "business workflows that do not contribute new files", and uploading company binaries isn't acceptable. Revisit this only if the company gets an enterprise licence.
2. **Sysinternals**: allowed. Install the Microsoft Store edition (it updates itself), or use the official zip on locked-down machines. The tool looks for `sigcheck`/`autorunsc` with `Get-Command` first, then a `SysinternalsPath` setting in config. If neither finds them, the integration is skipped quietly.
