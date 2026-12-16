<#
    Tests for the Get-BkRegistryKey adapter.

    These never read the machine's real registry. They use Pester's TestRegistry:
    drive: a temporary, empty key that Pester creates under HKCU:\Software\Pester
    for this test file and deletes afterwards. The test writes made-up values
    there and reads them back.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-Read {
        param([string] $Path)
        InModuleScope BloatKiller -Parameters @{ Path = $Path } {
            param($Path)
            Get-BkRegistryKey -Path $Path
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkRegistryKey' {

    Context 'a key that exists' {
        BeforeAll {
            $env:BK_TEST_ROOT = 'C:\FakeRoot'
            $key = 'TestRegistry:\FakeService'
            New-Item -Path $key | Out-Null
            New-Item -Path "$key\Parameters" | Out-Null
            New-Item -Path "$key\TriggerInfo" | Out-Null
            New-ItemProperty -Path $key -Name 'Plain' -Value 'hello' -PropertyType String | Out-Null
            New-ItemProperty -Path $key -Name 'Expand' -Value '%BK_TEST_ROOT%\fake.dll' -PropertyType ExpandString | Out-Null
            New-ItemProperty -Path $key -Name 'Multi' -Value @('FakeBaseSvc', 'FakeOtherSvc') -PropertyType MultiString | Out-Null
            New-ItemProperty -Path $key -Name 'Number' -Value 1 -PropertyType DWord | Out-Null

            $script:Result = Invoke-Read -Path $key
        }

        AfterAll {
            Remove-Item -Path Env:\BK_TEST_ROOT -ErrorAction SilentlyContinue
        }

        It 'echoes the path it read' {
            $Result.Path | Should -Be 'TestRegistry:\FakeService'
        }

        It 'reads a string value' {
            $Result.Values['Plain'] | Should -Be 'hello'
        }

        It 'expands an expandable string value' {
            $Result.Values['Expand'] | Should -Be 'C:\FakeRoot\fake.dll'
        }

        It 'returns a multi-string value as an array' {
            $Result.Values['Multi'] | Should -Be @('FakeBaseSvc', 'FakeOtherSvc')
        }

        It 'reads a number value' {
            $Result.Values['Number'] | Should -Be 1
        }

        It 'lists the subkey names' {
            @($Result.SubKeyNames | Sort-Object) | Should -Be @('Parameters', 'TriggerInfo')
        }

        It 'tags its output as BloatKiller.RegistryKey' {
            $Result.PSObject.TypeNames[0] | Should -Be 'BloatKiller.RegistryKey'
        }
    }

    Context 'a key that does not exist' {
        It 'returns $null' {
            Invoke-Read -Path 'TestRegistry:\NoSuchKey' | Should -BeNullOrEmpty
        }

        It 'does not create the key' {
            Invoke-Read -Path 'TestRegistry:\NoSuchKey' | Out-Null
            Test-Path -Path 'TestRegistry:\NoSuchKey' | Should -BeFalse
        }
    }

    Context 'a key that cannot be read' {
        BeforeAll {
            Mock -CommandName Get-Item -ModuleName BloatKiller -MockWith {
                throw [System.UnauthorizedAccessException]::new('Access is denied.')
            }
        }

        It 'throws, so the caller can tell unreadable from missing' {
            { Invoke-Read -Path 'TestRegistry:\Locked' } | Should -Throw -ExpectedMessage '*Access is denied*'
        }
    }
}
