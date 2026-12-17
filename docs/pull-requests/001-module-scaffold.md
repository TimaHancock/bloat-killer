# PR 001 — Module scaffold

**Status:** ✅ Merged into `main` (7d1ff82)
**Phase:** 1 (skeleton + collectors)
**Goal:** An empty module that imports cleanly on PowerShell 5.1 and 7, has one harmless command you can run, and has test and lint tooling, so every later PR has a base to build on.

> This PR touches **nothing on the system**. The one command it adds reports only the module version, the PowerShell version, and whether the current session is elevated.

---

## 1. Why this PR first
Every later feature needs the same three things: a module that loads, a test runner, and a linter. Building them alone keeps this first review small. It also settles the conventions (naming, help, strict mode) before any real logic exists.

---

## 2. Files to be added

| File | Purpose |
|---|---|
| `.gitignore` | Ignores test output, `*.log`, local journal/report folders and `user-overrides.json` |
| `README.md` | What the tool is, how to import it, how to run tests (short) |
| `CHANGELOG.md` | "Keep a Changelog" format, starting at `0.1.0 - Unreleased` |
| `PSScriptAnalyzerSettings.psd1` | Linter rules (see §4) |
| `src/BloatKiller/BloatKiller.psd1` | Module **manifest** |
| `src/BloatKiller/BloatKiller.psm1` | Module **loader** |
| `src/BloatKiller/Private/Adapters/Test-BkIsElevated.ps1` | Wrapper: "is this session running as admin?" |
| `src/BloatKiller/Public/Get-BloatEnvironment.ps1` | First public command |
| `tests/Unit/Module.Tests.ps1` | Tests that the manifest is valid and the exports are correct |
| `tests/Unit/Public/Get-BloatEnvironment.Tests.ps1` | Tests for the command, with elevation mocked |
| `build/Invoke-Tests.ps1` | Runs Pester with a standard configuration |
| `build/Invoke-Lint.ps1` | Runs PSScriptAnalyzer over `src/` |

The `.gitkeep` placeholder is deleted from each folder that receives a real file.

---

## 3. Design of each piece

### 3.1 Manifest: `BloatKiller.psd1`
A data file PowerShell reads to learn about the module. Key fields:
```powershell
RootModule           = 'BloatKiller.psm1'
ModuleVersion        = '0.1.0'
PowerShellVersion    = '5.1'                 # refuses to load on anything older
CompatiblePSEditions = @('Desktop', 'Core')  # Desktop = 5.1, Core = 7
FunctionsToExport    = @('Get-BloatEnvironment')   # explicit list, no wildcards
CmdletsToExport      = @()
VariablesToExport    = @()
AliasesToExport      = @()
```
**Why an explicit export list:** wildcards (`'*'`) slow down command discovery and can accidentally expose private helpers. Every later PR that adds a public command adds it here, which makes the change easy to spot in review.

### 3.2 Loader: `BloatKiller.psm1`
About 15 lines. In outline:
```powershell
Set-StrictMode -Version Latest        # undefined variables etc. become errors, not silent $null
# 1. dot-source every .ps1 under Private\ (recursively) — internal helpers
# 2. dot-source every .ps1 under Public\  — exported commands
# 3. Export-ModuleMember only the Public function names (file name = function name)
```
**Why one function per file:** each file maps to one review unit and one test file, and `git blame`/diffs stay readable.

### 3.3 Adapter: `Test-BkIsElevated` (private)
```powershell
# Returns $true when the current process token is in the local Administrators role.
[Security.Principal.WindowsPrincipal]::new(
    [Security.Principal.WindowsIdentity]::GetCurrent()
).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
```
**Why wrap a one-liner:** the adapter pattern. Tests can't mock a .NET call, but they can mock a PowerShell function. Every system call in later PRs (CIM, registry, services, tasks) follows this same pattern. That's how we test without inspecting your machine.

### 3.4 Public command: `Get-BloatEnvironment`
Output (a single `[pscustomobject]`):

| Property | Example | Source |
|---|---|---|
| `ModuleVersion` | `0.1.0` | the module's own manifest |
| `PSVersion` | `5.1.26100.1` | `$PSVersionTable.PSVersion` |
| `PSEdition` | `Desktop` | `$PSVersionTable.PSEdition` |
| `IsElevated` | `True` | `Test-BkIsElevated` |

Later PRs will use `IsElevated` so machine-wide actions can refuse to run when the session isn't elevated.

### 3.5 Conventions this PR sets (they apply to all later PRs)
| Convention | Rule |
|---|---|
| Public names | `Verb-Bloat<Noun>`, approved verbs only (`Get-Verb`) |
| Private names | `Verb-Bk<Noun>`, so it's obvious at a glance a function is internal |
| Every function | `[CmdletBinding()]`, typed `param()`, comment-based help (`.SYNOPSIS`, `.DESCRIPTION`, `.EXAMPLE`, `.OUTPUTS`) |
| Strict mode | `Set-StrictMode -Version Latest` (module-wide). Exception: a function that renders a card which may have been read back from a file (`Get-BkCardSection`, `ConvertTo-BkRedactedText`, PR 017) turns it off inside itself and says why in its help |
| Errors | `throw`/`Write-Error` with clear messages; no empty `catch {}` |
| Output | Objects, never formatted text (`Format-*` only in display helpers) |
| Style | 4-space indent, braces on the same line, full cmdlet names (no aliases like `?`/`%`) |
| 5.1 compatibility | No `??`, no ternaries, no `&&` in module code (those are PS 7 only) |

---

## 4. Tooling

### Linter (`PSScriptAnalyzerSettings.psd1`)
- Enables the default rule set, plus: `PSUseCompatibleSyntax` (targets 5.1 and 7), `PSAvoidUsingCmdletAliases`, `PSUseConsistentIndentation`, `PSUseConsistentWhitespace`, `PSPlaceOpenBrace`.
- Errors and warnings fail the lint; information messages only print.

### Tests (`build/Invoke-Tests.ps1`)
- Checks that **Pester 5+** is available and stops with an install hint if it isn't.
- Runs everything under `tests/` with detailed output and writes a `testResults.xml` (NUnit format, git-ignored).

### Prerequisites you install once
Windows PowerShell 5.1 ships with **Pester 3.4**, which is too old. Run this in each shell (5.1 and 7):
```powershell
Install-Module Pester -MinimumVersion 5.5 -Scope CurrentUser -Force -SkipPublisherCheck
Install-Module PSScriptAnalyzer -Scope CurrentUser -Force
```
`-SkipPublisherCheck` is needed only because the built-in Pester 3.4 is signed with a different certificate.

---

## 5. Tests in this PR (all mocked, nothing reads the system)

| Test | Checks |
|---|---|
| Manifest is valid | `Test-ModuleManifest` passes |
| Exports | Exactly `Get-BloatEnvironment` is exported; `Test-BkIsElevated` is **not** |
| Import | The module imports with no errors under strict mode |
| Command, elevated | With `Test-BkIsElevated` mocked to `$true`, `IsElevated` is `$true` |
| Command, not elevated | Mocked to `$false`, so `IsElevated` is `$false` |
| Shape | The output has exactly the 4 documented properties |
| Help | Every public function has a synopsis and at least one example |

---

## 6. How you'll test it yourself (after implementation)
From `c:\dev\bloat_killer`, in **both** `powershell` (5.1) and `pwsh` (7):
```powershell
Import-Module .\src\BloatKiller\BloatKiller.psd1 -Force
Get-Command -Module BloatKiller          # expect only Get-BloatEnvironment
Get-BloatEnvironment                     # run once normal, once "Run as administrator": IsElevated flips
Get-Help Get-BloatEnvironment -Full      # help text renders
.\build\Invoke-Tests.ps1                 # all green
.\build\Invoke-Lint.ps1                  # no findings
```

---

## 7. Out of scope (later PRs)
| PR | Feature | You'll be able to test it by |
|---|---|---|
| 002 | Process collector (`Get-BkProcess` + CIM adapter); output schema defined in its plan | Running it yourself and comparing it with Task Manager |
| 003 | Service collector | Comparing with `services.msc` |
| 004 | Startup collector (Run keys, Startup folders, StartupApproved) | Comparing with Task Manager → Startup apps |
| 005 | Scheduled-task collector | Comparing with Task Scheduler |
| 006 | `Invoke-BloatScan` (first public scan, combines 002–005) | Running a full scan, which is still read-only |

---

## 8. Questions for the reviewer
1. **Git:** may I `git init` and use one branch per PR (`pr/001-module-scaffold`), so you can review with `git diff main`? I'd commit only when you approve.
2. **Naming:** OK with the `Bloat`/`Bk` prefixes and the command name `Get-BloatEnvironment`?
3. **PSGallery:** can your machine reach the PowerShell Gallery to install Pester 5 and PSScriptAnalyzer, or do they need to come from an internal repository?

## 9. Review checklist
- [x] Files and folder placement make sense
- [x] Conventions in §3.5 accepted
- [x] Test list in §5 is enough for a scaffold
- [x] Questions in §8 answered (git: yes; names: OK; PSGallery: works)

---

## 10. Implementation notes (deviations from the plan)

| # | Change | Why |
|---|---|---|
| 1 | The test runner is **pinned to Pester 5.x** (≥5.5, <6), and the install hint adds `-MaximumVersion 5.99` | Pester 6.3 is also installed on this machine, and the suite hasn't been checked against 6 yet |
| 2 | The runner **stops with a clear message** if a different Pester version's .NET assembly is already loaded | Linting the tests auto-loaded Pester 6. .NET can't unload it, so Pester 5 then failed with confusing errors. Tested on purpose: the guard fires |
| 3 | `$PSScriptRoot`-based defaults moved out of `param()` and into the script body (both build scripts) | PowerShell 5.1 leaves `$PSScriptRoot` empty while it evaluates parameter defaults (found when running on 5.1) |
| 4 | Linter: `IgnoreAssignmentOperatorInsideHashTable = $true` | Keeps the lined-up `=` signs in hashtables (easier to read) without warnings |
| 5 | Loader uses `} catch {` | Required by the agreed same-line brace style (`PSPlaceCloseBrace`) |
| 6 | `SuppressMessageAttribute` for `PSAvoidUsingWriteHost` in the build scripts, and for `PSUseDeclaredVarsMoreThanAssignments` in `Module.Tests.ps1` | Coloured console output is the purpose of the build scripts; the test variables are a known Pester `-ForEach` false positive. Both carry a written justification |
| 7 | **Additional tests:** the convention checks parse *every* function file (public **and** private) with the PowerShell parser: one function per file, name = file name, help with synopsis and example, `[CmdletBinding()]`. There's also an **ASCII-only** check on every `.ps1/.psm1/.psd1` | Enforces §3.5 automatically for all later PRs. Non-ASCII characters (em dashes, arrows) are garbled when 5.1 reads a file saved without a BOM |

### Results
| Check | PowerShell 7.7.1 | Windows PowerShell 5.1 |
|---|---|---|
| `build\Invoke-Tests.ps1` | ✅ 25 / 25 passed | ✅ 25 / 25 passed |
| `build\Invoke-Lint.ps1` on `src`, `build`, `tests` | ✅ no findings | n/a (PSScriptAnalyzer is installed for PS 7) |

`Get-BloatEnvironment` was **not** run against the live session by the AI. Only the mocked tests were run. Running it for real is your step in §6.
