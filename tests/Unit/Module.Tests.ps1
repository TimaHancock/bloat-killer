<#
    Module-level tests: manifest, exports and project conventions.
    Nothing here reads processes, services, startup items or tasks.
#>

# The linter cannot see that variables set in BeforeDiscovery are used by -ForEach.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Used by Pester -ForEach; false positive.')]
param()

BeforeDiscovery {
    # BeforeDiscovery runs while Pester is building the list of tests, so the data
    # below can drive -ForEach (one test per file).
    $srcRoot = Join-Path -Path $PSScriptRoot -ChildPath '..\..\src\BloatKiller'

    $functionFiles = Get-ChildItem -Path (Join-Path $srcRoot 'Public'), (Join-Path $srcRoot 'Private') -Filter '*.ps1' -File -Recurse |
        ForEach-Object { @{ Name = $_.BaseName; Path = $_.FullName } }

    $codeFiles = Get-ChildItem -Path $srcRoot -Include '*.ps1', '*.psm1', '*.psd1', '*.json' -File -Recurse |
        ForEach-Object { @{ Name = $_.Name; Path = $_.FullName } }
}

BeforeAll {
    $script:ModuleRoot = Join-Path -Path $PSScriptRoot -ChildPath '..\..\src\BloatKiller'
    $script:ManifestPath = Join-Path -Path $ModuleRoot -ChildPath 'BloatKiller.psd1'

    Get-Module -Name BloatKiller | Remove-Module -Force
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'BloatKiller module' {

    Context 'Manifest' {
        It 'is a valid module manifest' {
            { Test-ModuleManifest -Path $ManifestPath -ErrorAction Stop } | Should -Not -Throw
        }

        It 'requires PowerShell 5.1 or later' {
            (Test-ModuleManifest -Path $ManifestPath).PowerShellVersion | Should -Be ([version]'5.1')
        }

        It 'supports both Windows PowerShell 5.1 (Desktop) and PowerShell 7 (Core)' {
            (Import-PowerShellDataFile -Path $ManifestPath).CompatiblePSEditions | Should -Be @('Desktop', 'Core')
        }
    }

    Context 'Exports' {
        BeforeAll {
            $script:PublicNames = @(Get-ChildItem -Path (Join-Path $ModuleRoot 'Public') -Filter '*.ps1' -File |
                    ForEach-Object { $_.BaseName } | Sort-Object)
        }

        It 'exports exactly the functions in Public\' {
            $exported = @((Get-Command -Module BloatKiller).Name | Sort-Object)
            $exported | Should -Be $PublicNames
        }

        It 'lists every Public\ function in the manifest FunctionsToExport' {
            $listed = @((Import-PowerShellDataFile -Path $ManifestPath).FunctionsToExport | Sort-Object)
            $listed | Should -Be $PublicNames
        }

        It 'does not export private helpers' {
            Get-Command -Module BloatKiller -Name 'Test-BkIsElevated' -ErrorAction SilentlyContinue |
                Should -BeNullOrEmpty
        }
    }

    Context 'Conventions: <Name>' -ForEach $functionFiles {
        # Parse the file without running it, then inspect its syntax tree (AST).
        BeforeAll {
            $tokens = $null
            $parseErrors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$parseErrors)
            $script:ParseErrors = $parseErrors
            $script:Functions = @($ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false))
        }

        It 'parses without syntax errors' {
            $ParseErrors | Should -BeNullOrEmpty
        }

        It 'contains exactly one top-level function, named after the file' {
            $Functions.Count | Should -Be 1
            $Functions[0].Name | Should -Be $Name
        }

        It 'has comment-based help with a synopsis and at least one example' {
            $help = $Functions[0].GetHelpContent()
            $help | Should -Not -BeNullOrEmpty
            $help.Synopsis | Should -Not -BeNullOrEmpty
            $help.Examples.Count | Should -BeGreaterThan 0
        }

        It 'uses [CmdletBinding()]' {
            $Functions[0].Body.ParamBlock.Attributes.TypeName.Name | Should -Contain 'CmdletBinding'
        }
    }

    Context 'Encoding: <Name>' -ForEach $codeFiles {
        # Windows PowerShell 5.1 reads BOM-less files as ANSI, so non-ASCII
        # characters (em dashes, arrows, smart quotes) would be garbled there.
        It 'contains only ASCII characters' {
            $bytes = [System.IO.File]::ReadAllBytes($Path)
            @($bytes | Where-Object { $_ -gt 127 }).Count | Should -Be 0
        }
    }
}
