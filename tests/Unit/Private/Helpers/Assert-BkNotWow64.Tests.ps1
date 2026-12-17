<#
    Tests for Assert-BkNotWow64. Test-BkIsWow64 is faked.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Assert-BkNotWow64' {
    It 'refuses 32-bit PowerShell on 64-bit Windows, naming the command' {
        Mock -CommandName Test-BkIsWow64 -ModuleName BloatKiller -MockWith { $true }
        { InModuleScope BloatKiller { Assert-BkNotWow64 -CommandName 'Fake-Command' } } |
            Should -Throw -ExpectedMessage 'Fake-Command must run in 64-bit PowerShell*'
    }

    It 'lets 64-bit PowerShell through' {
        Mock -CommandName Test-BkIsWow64 -ModuleName BloatKiller -MockWith { $false }
        { InModuleScope BloatKiller { Assert-BkNotWow64 -CommandName 'Fake-Command' } } | Should -Not -Throw
        Should -Invoke Test-BkIsWow64 -ModuleName BloatKiller -Times 1 -Exactly
    }
}
