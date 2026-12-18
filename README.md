# Bloat Killer

A PowerShell module that finds resource-wasting processes, services, startup items and scheduled tasks, explains what each one is and where it came from, and disables bloat in a way you can undo.

> **Status:** early development (0.1.0). It currently contains only the module scaffold. See [PLAN.md](PLAN.md) for the roadmap and [docs/pull-requests/](docs/pull-requests/) for each change.

## Requirements
- Windows PowerShell 5.1 or PowerShell 7
- For development: Pester 5.5+ (5.x) and PSScriptAnalyzer

```powershell
Install-Module Pester -MinimumVersion 5.5 -MaximumVersion 5.99 -Scope CurrentUser -Force -SkipPublisherCheck
Install-Module PSScriptAnalyzer -Scope CurrentUser -Force
```

## Use
```powershell
Import-Module .\src\BloatKiller\BloatKiller.psd1 -Force
Get-BloatEnvironment              # what this computer is, and whether you are admin
$scan = Invoke-BloatScan          # processes, services, startup entries, scheduled tasks (read-only)
Get-BloatInfo 'Fake*' -Scan $scan # the context card: what it is, where it came from, how it starts, what it does
Get-BloatInfo 'Fake*' -Scan $scan | Export-BloatInfoCard -Redact | Set-Clipboard  # the card as text, your names taken out
Get-BloatInfo 'Fake*' -Scan $scan | Show-BloatInfo  # the card as a page in your browser
```

`Get-BloatInfo` without `-Scan` runs a scan first. Everything is read-only: nothing on the computer is changed (`Export-BloatInfoCard -Path` writes only the file you name; `Show-BloatInfo` writes its page to your temp folder, or `-Path`). Read redacted text before sharing it: a name written some other way, such as an email address, isn't caught.

## Rule files
Three JSON files in `src\BloatKiller\Data` drive the verdicts (from Phase 3): `known-bloat.json` (the starter list of known bloat and PUPs), `protected.json` (security and management agents never flagged) and `lolbins.json` (system tools that attackers misuse). To protect your company's agents, add them to `protected.json` with a signer or a folder as proof: a name alone is never enough, so a copy of a protected name in a temp folder is not protected. A bad entry stops the command with a message naming the file and the entry.

## Develop
```powershell
.\build\Invoke-Tests.ps1   # unit tests (all system calls are mocked)
.\build\Invoke-Lint.ps1    # PSScriptAnalyzer
```

## Layout
| Path | Contents |
|---|---|
| `src/BloatKiller/Public` | Exported commands |
| `src/BloatKiller/Private` | Internal helpers: `Adapters` (system-call wrappers), `Collectors`, `Enrich`, `Engine`, `Actions`, `Report` |
| `src/BloatKiller/Data` | Rule files (known bloat, protected list) |
| `tests/Unit` | Pester tests, laid out like `src/` |
| `tests/Fixtures` | Made-up test data |
| `build` | Test and lint scripts |
| `docs/pull-requests` | One plan per PR |
