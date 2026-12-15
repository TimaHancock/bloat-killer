# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/).

## [0.1.0] - Unreleased

### Added
- Module scaffold: manifest, loader, and the Public/Private folder layout (PR 001).
- `Get-BloatEnvironment`: reports the module version, the PowerShell version and edition, and whether the session is elevated.
- `Test-BkIsElevated` adapter (private).
- Pester test suite and the `build/Invoke-Tests.ps1` runner.
- PSScriptAnalyzer settings and the `build/Invoke-Lint.ps1` runner.
