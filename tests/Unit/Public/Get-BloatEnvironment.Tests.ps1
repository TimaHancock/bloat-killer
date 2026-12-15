<#
    Tests for Get-BloatEnvironment.
    Test-BkIsElevated is mocked, so these tests behave the same whether or not
    the test window is elevated.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BloatEnvironment' {

    Context 'when the session is elevated' {
        BeforeAll {
            # -ModuleName: the mock must live inside the module, because that is
            # where Get-BloatEnvironment looks up Test-BkIsElevated.
            Mock -CommandName Test-BkIsElevated -ModuleName BloatKiller -MockWith { $true }
            $script:Result = Get-BloatEnvironment
        }

        It 'reports IsElevated as True' {
            $Result.IsElevated | Should -BeTrue
        }

        It 'asks the elevation adapter exactly once' {
            # -Scope Context: the call happened in BeforeAll, not inside this It.
            Should -Invoke -CommandName Test-BkIsElevated -ModuleName BloatKiller -Times 1 -Exactly -Scope Context
        }
    }

    Context 'when the session is not elevated' {
        BeforeAll {
            Mock -CommandName Test-BkIsElevated -ModuleName BloatKiller -MockWith { $false }
            $script:Result = Get-BloatEnvironment
        }

        It 'reports IsElevated as False' {
            $Result.IsElevated | Should -BeFalse
        }
    }

    Context 'output' {
        BeforeAll {
            Mock -CommandName Test-BkIsElevated -ModuleName BloatKiller -MockWith { $false }
            $script:Result = Get-BloatEnvironment
        }

        It 'has exactly the documented properties, in order' {
            $Result.PSObject.Properties.Name | Should -Be @('ModuleVersion', 'PSVersion', 'PSEdition', 'IsElevated')
        }

        It 'is tagged with the BloatKiller.Environment type name' {
            $Result.PSObject.TypeNames[0] | Should -Be 'BloatKiller.Environment'
        }

        It 'reports the module version from the manifest' {
            $expected = [version](Import-PowerShellDataFile -Path $ManifestPath).ModuleVersion
            $Result.ModuleVersion | Should -Be $expected
        }

        It 'reports the running PowerShell version and edition' {
            $Result.PSVersion | Should -Be $PSVersionTable.PSVersion
            $Result.PSEdition | Should -Be $PSVersionTable.PSEdition
        }
    }
}
