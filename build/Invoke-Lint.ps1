#Requires -Version 5.1
<#
.SYNOPSIS
    Runs PSScriptAnalyzer (the PowerShell linter) over the module source.

.DESCRIPTION
    Uses the rules in PSScriptAnalyzerSettings.psd1 at the repository root.
    All findings are printed. Errors and warnings fail the run (exit code 1);
    information-level findings are shown but do not fail it.

.PARAMETER Path
    Folder or file to analyse. Defaults to src\.

.EXAMPLE
    .\build\Invoke-Lint.ps1
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive build script: coloured console output is the intent.')]
[CmdletBinding()]
param(
    [string] $Path
)

$ErrorActionPreference = 'Stop'

# Set here, not in param(): Windows PowerShell 5.1 leaves $PSScriptRoot empty
# while it evaluates parameter defaults.
$repoRoot = Split-Path -Path $PSScriptRoot -Parent
if (-not $Path) {
    $Path = Join-Path -Path $repoRoot -ChildPath 'src'
}
$settingsPath = Join-Path -Path $repoRoot -ChildPath 'PSScriptAnalyzerSettings.psd1'

if (-not (Get-Module -ListAvailable -Name PSScriptAnalyzer)) {
    throw 'PSScriptAnalyzer was not found. Install it with: Install-Module PSScriptAnalyzer -Scope CurrentUser -Force'
}
Import-Module -Name PSScriptAnalyzer

$findings = @(Invoke-ScriptAnalyzer -Path $Path -Recurse -Settings $settingsPath)

if ($findings.Count -eq 0) {
    Write-Host 'No lint findings.' -ForegroundColor Green
    exit 0
}

$findings |
    Sort-Object -Property ScriptName, Line |
    Format-Table -Property Severity, RuleName, ScriptName, Line, Message -AutoSize -Wrap

$blocking = @($findings | Where-Object { $_.Severity -in 'Error', 'Warning', 'ParseError' })
if ($blocking.Count -gt 0) {
    Write-Host "$($blocking.Count) blocking finding(s)." -ForegroundColor Red
    exit 1
}

Write-Host 'Only information-level findings.' -ForegroundColor Yellow
