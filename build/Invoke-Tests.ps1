#Requires -Version 5.1
<#
.SYNOPSIS
    Runs the BloatKiller Pester test suite.

.DESCRIPTION
    Loads Pester 5.x (5.5 or later), runs every *.Tests.ps1 file under tests\,
    prints the results and writes testResults.xml (NUnit format) to the
    repository root. The script exits with code 1 if any test fails.

    Every test mocks its system calls, so running the suite does not inspect
    processes, services, startup items or scheduled tasks.

    Pester 6 is deliberately excluded until the suite has been checked against it.

.PARAMETER Path
    Folder or test file to run. Defaults to the whole tests\ folder.

.PARAMETER Output
    Pester output verbosity. Defaults to Detailed.

.EXAMPLE
    .\build\Invoke-Tests.ps1

.EXAMPLE
    .\build\Invoke-Tests.ps1 -Path .\tests\Unit\Public -Output Normal
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive build script: coloured console output is the intent.')]
[CmdletBinding()]
param(
    [string] $Path,

    [ValidateSet('None', 'Normal', 'Detailed', 'Diagnostic')]
    [string] $Output = 'Detailed'
)

$ErrorActionPreference = 'Stop'

# Defaults that need $PSScriptRoot are set here, not in param(): Windows
# PowerShell 5.1 leaves $PSScriptRoot empty while it evaluates parameter defaults.
$repoRoot = Split-Path -Path $PSScriptRoot -Parent
if (-not $Path) {
    $Path = Join-Path -Path $repoRoot -ChildPath 'tests'
}

$pester = Get-Module -ListAvailable -Name Pester |
    Where-Object { $_.Version -ge [version]'5.5.0' -and $_.Version.Major -eq 5 } |
    Sort-Object -Property Version -Descending |
    Select-Object -First 1

if (-not $pester) {
    throw 'Pester 5.5+ (5.x) was not found. Install it with: Install-Module Pester -MinimumVersion 5.5 -MaximumVersion 5.99 -Scope CurrentUser -Force -SkipPublisherCheck'
}

# Pester 5+ ships a .NET assembly, and .NET cannot unload an assembly once it is
# loaded. If another major version (for example Pester 6, which PowerShell
# auto-loads as the newest) is already loaded here, stop with a clear message.
$loadedAssembly = [AppDomain]::CurrentDomain.GetAssemblies() |
    Where-Object { $_.GetName().Name -eq 'Pester' } |
    Select-Object -First 1
if ($loadedAssembly -and $loadedAssembly.GetName().Version.Major -ne 5) {
    throw "Pester $($loadedAssembly.GetName().Version) is already loaded in this session and cannot be unloaded. Open a new PowerShell window, or run: pwsh -NoProfile -File .\build\Invoke-Tests.ps1"
}

# Remove any other loaded Pester (for example the built-in 3.4) before loading the chosen one.
Get-Module -Name Pester | Remove-Module -Force
Import-Module -Name $pester.Path -Force

Write-Host "PowerShell $($PSVersionTable.PSVersion) ($($PSVersionTable.PSEdition)) - Pester $($pester.Version)" -ForegroundColor Cyan

$config = New-PesterConfiguration
$config.Run.Path = $Path
$config.Run.PassThru = $true
$config.Output.Verbosity = $Output
$config.TestResult.Enabled = $true
$config.TestResult.OutputFormat = 'NUnitXml'
$config.TestResult.OutputPath = Join-Path -Path $repoRoot -ChildPath 'testResults.xml'

$result = Invoke-Pester -Configuration $config

if ($result.FailedCount -gt 0) {
    exit 1
}
