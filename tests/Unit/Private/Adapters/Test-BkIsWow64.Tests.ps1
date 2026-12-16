<#
    Tests for the Test-BkIsWow64 adapter.
    Reads only whether the test's own PowerShell process is 32- or 64-bit.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Test-BkIsWow64' {
    It 'returns a boolean' {
        InModuleScope BloatKiller { Test-BkIsWow64 } | Should -BeOfType [bool]
    }

    # The test runners are 64-bit, which the guard must let through.
    It 'returns false in a 64-bit process' -Skip:(-not [Environment]::Is64BitProcess) {
        InModuleScope BloatKiller { Test-BkIsWow64 } | Should -BeFalse
    }
}
