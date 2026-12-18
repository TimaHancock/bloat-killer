# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/).

## [0.16.0] - Unreleased

### Added
- Rule files (`Data\known-bloat.json`, `protected.json`, `lolbins.json`) with starter entries, and the loader that checks them. Nothing uses them yet (Epic 03 PRs 022-027) (PR 021).

## [0.15.1] - Unreleased

### Changed
- Scheduled tasks are read faster: each trigger's and action's kind is taken from a field the object carries, instead of asking for its full CIM class. Output unchanged (PR 020).

## [0.15.0] - Unreleased

### Added
- `Show-BloatInfo`: the cards piped in from `Get-BloatInfo` as one local HTML page, opened in your default browser and written to your temp folder (or `-Path`); returns the page's path. Same sections as the console; `-Redact` as in the export. The page is static: every value is encoded and its policy forbids scripts and outside resources. `-WhatIf` writes and opens nothing (PR 018).

### Changed
- `Export-BloatInfoCard` redacts each section's text rather than the whole card, so labels are never touched; the export and the page share `Get-BkReportSection` and the note `Get-BkReportNote` (PR 018).

## [0.14.0] - Unreleased

### Added
- `Export-BloatInfoCard`: turns cards into plain text to paste or save (`-Path`, with `-WhatIf`). `-Redact` replaces your user, computer and domain names, the other accounts on the card, profile folders, account IDs (SIDs) and private network addresses with `<user>`, `<computer>`, `<domain>`, `<SID>` and `<private-ip>`; built-in accounts, public addresses, hashes and publishers stay. A note at the top says whether the text is redacted (PR 017).

### Changed
- The console card and the exported text come from one renderer (`Get-BkCardSection`), so they always show the same sections. IPv6 remote addresses are shown in brackets (`[2001:db8::7]:443`) so the port reads apart (PR 017).

## [0.13.0] - Unreleased

### Added
- `Get-BloatInfo`: the context card in the console, for any process, service, startup entry or scheduled task, looked up by name (with or without `.exe`, wildcards, display names and task paths too) or piped from a scan. It shows the file's identity, signature and hash; the installed program it belongs to; every way the same program starts, with when its tasks last ran and run next; each running copy's parent chain, account, CPU and memory, ports and connections, and the services inside a shared svchost. Knowledge base and verdict say "not assessed yet". Runs a scan first unless given one; running copies of one program give one card (each copy of a host such as svchost gets its own); owner and network are asked only if the process ID still belongs to the scanned process; a part Windows won't give is left empty with the reason; a scan missing categories is noted (PR 016).

### Changed
- `Invoke-BloatScan` and `Get-BloatInfo` share the 32-bit PowerShell refusal (`Assert-BkNotWow64`); the message now names the command. New helpers `Get-BkItemKind` (also used by `Get-BkProgramFile`), `Test-BkHostProgram` and `Test-BkRunsAnyFile` (also used by `Get-BkStartMethod`). `Get-BkStartMethod` also gives the files it matched on (PR 016).

## [0.12.0] - Unreleased

### Added
- How it starts, for the context card: `Get-BkStartMethod` lists every service, startup entry and scheduled task in a scan that runs the same file as an item, so a vendor's service plus task plus Run key show up together. A service inside a shared svchost is matched by its DLL; programs that run other code (rundll32, script hosts, svchost, Java...) are not matched, as the file says nothing about what runs; a per-user path kept for another user's task isn't either. WMI isn't checked (said on the result). New helper `Get-BkProgramFile` gives the file(s) any scan item runs. Adapter `Get-BkScheduledTaskRunInfo` gives a task's last run, its result in hex with plain words for the common codes, and its next run; a task deleted since the scan gives nothing. Not called by the scan; `Get-BloatInfo` will, in PR 016 (PR 015).

## [0.11.0] - Unreleased

### Added
- Network activity for the context card: adapter `Get-BkNetEndpoint` lists one process's TCP connections and UDP endpoints (`Get-NetTCPConnection` and `Get-NetUDPEndpoint`, asked for that process only; "none found" is not an error, a missing module is). `Get-BkNetworkActivity` sorts them into listening ports, saying whether other computers could reach each one or only this computer could, and open connections, flagging those to this computer. Addresses sort by number. Addresses stay as numbers: nothing is looked up on the network. Not called by the scan; `Get-BloatInfo` will, in PR 016 (PR 014).

## [0.10.0] - Unreleased

### Added
- Lineage, owner and svchost breakdown for the context card: `Get-BkLineage` gives the chain of parents that started a process (stopping where the parent exited or its ID was reused, told apart by start time) and the processes it started; `Get-BkHostedService` lists the services inside one process (which services share an svchost); new shared helper `Test-BkStartedInOrder`, now also used by the process collector's `ChildCount`; adapter `Get-BkProcessOwner` gives the account a process runs as (CIM `GetOwner`, one process). Not called by the scan; `Get-BloatInfo` will, in PR 016 (PR 013).

## [0.9.0] - Unreleased

### Added
- Origin for the context card: `Get-BkInstalledProgram` lists installed programs from the three Uninstall keys (as Settings > Apps shows them: name, publisher, version, install date, folder, machine or user, MSI, hidden). `Get-BkOrigin` finds the program or Store package that owns a file: the deepest matching program folder (install location, else icon, else uninstaller folder), never a folder too broad to mean anything (Windows, Program Files, your profile) or where unrelated files gather (Temp, Downloads, Desktop). The fresh-process test now has a 120 s limit, so a stuck job fails instead of hanging the suite. New shared helpers `ConvertTo-BkWindowsPath` and `Test-BkFullPath`, also used by `Resolve-BkExecutablePath`. Not called by the scan; `Get-BloatInfo` will, in PR 016 (PR 012).

## [0.8.0] - Unreleased

### Added
- File identity and trust for the context card: `Get-BkFileInfo` (in the new `Enrich/` folder) reports a program's version resource (description, product, company, version, original file name), size, dates, signature (status, Authenticode or catalog, Windows component, signer, issuer, timestamper) and SHA-256. Each part that can't be read is left empty with a verbose message. New adapters `Get-BkFileItem`, `Get-BkFileSignature`, `Get-BkFileHash`; new helper `Resolve-BkExecutablePath` finds a bare program name (`powershell.exe`) as Windows would (a best guess: the program's own folder is unknown). New helper `ConvertTo-BkTextOrNull`, now also used by the scheduled-task collector. Nothing calls it yet; `Get-BloatInfo` will, in PR 016 (PR 011).

## [0.7.2] - Unreleased

### Added
- Scheduled-task collector: `-Verbose` shows how long the Windows query took and how long reading the tasks took, separately, to find what makes that scan slow (PR 010).

## [0.7.1] - Unreleased

### Added
- Packaged startup entries get the display name Task Manager shows and the program they run (`ExecutablePath`), from the installed package's manifest. New adapters `Get-BkPackage` (GetPackagesByPackageFamily, GetPackagePathByFullName), `Get-BkFileText` and `Resolve-BkIndirectString` (SHLoadIndirectString), sharing `Initialize-BkNativeMethod`; new helpers `ConvertFrom-BkStartupTaskManifest` and `Select-BkMainPackage` (PR 009).

### Changed
- Packaged startup entries of apps not installed for the current user (leftover registry keys) are left out, with a verbose message. If the package or its manifest can't be read, the entry keeps the package name and no path; if only the display name can't be resolved, the next name is used and the path kept; a sparse package (external location) gets no path. `-Verbose` says why each time. A packaged entry is identified by `Source` alone, not `Source` + `Name` + `Command`: its name follows the display language (PR 009).

## [0.7.0] - Unreleased

### Added
- Startup collector: packaged (Store/MSIX) apps that declare their own startup task, Location `PackagedApp`, read per user from `SystemAppData\<PackageFamilyName>\<TaskId>` (`State`). `IsEnabled` follows Task Manager (enabled, or enabled by policy; `$null` with a verbose message for an unknown state); `Name` is the package name until PR 009 adds the display name and program path. Found missing in Epic 01 test step 3 (PR 008).

## [0.6.1] - Unreleased

### Changed
- One shared helper, `Read-BkRegistryKey`, reads a registry key and logs (with `-Verbose`) any key it cannot read; the service and startup collectors use it instead of their own copies. A service whose main key is unreadable still has its `Parameters` key read. The scheduled-task COM lookup keeps its own read, because an unreadable `InprocServer32` must leave the handler unknown rather than fall back to `LocalServer32` (PR 007).

### Added
- `Invoke-BloatScan -Verbose` shows how long each category took and how many items it found (PR 007).

## [0.6.0] - Unreleased

### Added
- `Invoke-BloatScan` (public): runs the read-only process, service, startup and scheduled-task collectors and returns one `BloatKiller.ScanResult` with start time, duration, computer, elevation, the four lists and any collector errors. `-Category` picks collectors; `-SampleSeconds` sets the CPU sample. Refuses to run in 32-bit PowerShell on 64-bit Windows; warns when not elevated; one failing collector doesn't stop the others (PR 006).
- `Test-BkIsWow64` adapter (private).
- `BloatKiller.Format.ps1xml`: scan results display as a summary with counts.

## [0.5.0] - Unreleased

### Added
- `Get-BkScheduledTask` (private collector): read-only snapshot of every scheduled task with state, hidden flag, account and elevation, triggers (kind, enabled, repetition) and actions, including the server behind COM handler tasks (InprocServer32, else LocalServer32). Per-user variables in a task's program are expanded only when it runs as the scanning user; a damaged task is skipped, not fatal (PR 005).
- `Get-BkCimInstance` adapter: optional `-Namespace`.

## [0.4.0] - Unreleased

### Added
- `Get-BkStartup` (private collector): read-only list of startup entries in Run, RunOnce and policy Run keys (64- and 32-bit), both Startup folders (shortcuts resolved), Winlogon Shell/Userinit, IFEO debuggers and AppInit DLLs, with the Task Manager enabled flag and the key that holds it (PR 004).
- `Get-BkFolderFile` and `Get-BkShortcut` adapters (private, read-only).
- `ConvertFrom-BkStartupApprovedValue` helper (private, no system access): decodes the StartupApproved enabled flag and the time an entry was disabled.
- Shared test helper `tests/Shared/ConvertFrom-BkRegistryFixture.ps1`, now used by the service and startup collector tests.

## [0.3.0] - Unreleased

### Added
- `Get-BkService` (private collector): read-only snapshot of every service, including delayed and trigger start, account, parsed binary path, svchost group and ServiceDll, per-user instances (by the registry `Type` bit), and required/dependent services, including members of required load-order groups (PR 003).
- `Get-BkRegistryKey` adapter (private, read-only): returns `$null` for a missing key and throws when a key can't be read.
- `Split-BkCommandLine` helper (private, no system access): splits command lines into executable path and arguments.
- `ConvertTo-BkExpandedPath` helper (private, no system access): normalises a stored path (quotes, `\??\`, `\SystemRoot\`, `%VARIABLES%`) without splitting on spaces.
- New folder `Private/Helpers/` for functions with no system access, shared by collectors.

## [0.2.0] - Unreleased

### Added
- `Get-BkProcess` (private collector): read-only snapshot of every process with parent, path, command line, uptime, current and average CPU %, memory, handles, threads and child count (PR 002).
- `Get-BkCimInstance` and `Get-BkProcessorCount` adapters (private).
- Made-up `Win32_Process` test fixtures.
- `.gitattributes`: CRLF line endings for all text files.

## [0.1.0] - Unreleased

### Added
- Module scaffold: manifest, loader, and the Public/Private folder layout (PR 001).
- `Get-BloatEnvironment`: reports the module version, the PowerShell version and edition, and whether the session is elevated.
- `Test-BkIsElevated` adapter (private).
- Pester test suite and the `build/Invoke-Tests.ps1` runner.
- PSScriptAnalyzer settings and the `build/Invoke-Lint.ps1` runner.
