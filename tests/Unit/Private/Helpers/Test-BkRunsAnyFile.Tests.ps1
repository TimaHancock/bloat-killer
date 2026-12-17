<#
    Tests for Test-BkRunsAnyFile, on made-up rows with full paths (no disk access).
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Shared\New-BkFakeScanItem.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Shared\New-BkFakeTask.ps1')

    function Invoke-Runs($Item, [string[]] $Path) {
        InModuleScope BloatKiller -Parameters @{ Item = $Item; Path = $Path } { param($Item, $Path) Test-BkRunsAnyFile -Item $Item -Path $Path }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Test-BkRunsAnyFile' {
    BeforeAll {
        Mock -CommandName Get-BkFileItem -ModuleName BloatKiller -MockWith { throw 'Test touched the disk' }
        Mock -CommandName Read-BkRegistryKey -ModuleName BloatKiller -MockWith { throw 'Test read the registry' }
        $script:Task = New-BkFakeTask 'FakeUpdate' @('C:\Program Files\FakeVendor\update.exe', 'C:\Program Files\FakeVendor\helper.exe')
    }

    It 'matches any of the item''s files, ignoring case' {
        Invoke-Runs $Task @('C:\Other\x.exe', 'c:\program files\fakevendor\HELPER.EXE') | Should -BeTrue
    }

    It 'does not match other files' {
        Invoke-Runs $Task @('C:\Program Files\FakeVendor\other.exe') | Should -BeFalse
    }

    It 'matches nothing when given no files' {
        Invoke-Runs $Task @() | Should -BeFalse
    }
}
