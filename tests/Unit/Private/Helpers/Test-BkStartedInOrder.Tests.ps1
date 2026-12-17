<#
    Tests for Test-BkStartedInOrder (no system access).
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Test-BkStartedInOrder' {
    It 'is <Expected> when the parent started <Case>' -ForEach @(
        @{ Case = 'before'; Earlier = 1; Later = 2; Expected = $true }
        @{ Case = 'at the same time'; Earlier = 2; Later = 2; Expected = $true }
        @{ Case = 'after (a reused ID)'; Earlier = 3; Later = 2; Expected = $false }
        @{ Case = 'at an unknown time'; Earlier = $null; Later = 2; Expected = $true }
        @{ Case = 'before a child with an unknown time'; Earlier = 3; Later = $null; Expected = $true }
    ) {
        $base = New-Object -TypeName DateTime -ArgumentList 2026, 12, 1
        $e = if ($null -ne $Earlier) { $base.AddMinutes($Earlier) } else { $null }
        $l = if ($null -ne $Later) { $base.AddMinutes($Later) } else { $null }
        InModuleScope BloatKiller -Parameters @{ E = $e; L = $l } { param($E, $L) Test-BkStartedInOrder -Earlier $E -Later $L } | Should -BeExactly $Expected
    }
}
