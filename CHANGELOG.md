# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/).

## [0.3.0] - Unreleased

### Added
- `Get-BkService` (private collector): read-only snapshot of every service, including delayed and trigger start, account, parsed binary path, svchost group and ServiceDll, per-user instances, and required/dependent services (PR 003).
- `Get-BkRegistryKey` adapter (private, read-only): returns `$null` for a missing key and throws when a key can't be read.
- `Split-BkCommandLine` helper (private, pure): splits command lines into executable path and arguments.
- New folder `Private/Helpers/` for pure functions shared by collectors.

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
