<#
    Tests for the Get-BkPackage adapter. Asks Windows only about a made-up
    family name, so nothing about installed apps is looked up or revealed.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkPackage' {
    It 'returns nothing for a family that is not installed' {
        InModuleScope BloatKiller { Get-BkPackage -FamilyName 'BloatKiller.FakeNotInstalled_0000000000000' } | Should -BeNullOrEmpty
    }

    It 'throws when the native declarations cannot be loaded' {
        InModuleScope BloatKiller {
            Mock -CommandName Initialize-BkNativeMethod -MockWith { throw 'Add-Type is blocked by policy.' }
            { Get-BkPackage -FamilyName 'BloatKiller.FakeNotInstalled_0000000000000' } | Should -Throw '*blocked by policy*'
        }
    }
}
