<#
    Tests for ConvertTo-BkTextOrNull (no system access).
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'ConvertTo-BkTextOrNull' {
    It 'trims text' {
        InModuleScope BloatKiller { ConvertTo-BkTextOrNull "  Fake Vendor`t " } | Should -BeExactly 'Fake Vendor'
    }

    It 'returns nothing for <Case>' -ForEach @(
        @{ Case = 'null'; Value = $null }
        @{ Case = 'empty text'; Value = '' }
        @{ Case = 'blanks'; Value = " `t " }
    ) {
        InModuleScope BloatKiller -Parameters @{ V = $Value } { param($V) ConvertTo-BkTextOrNull $V } | Should -BeNullOrEmpty
    }
}
