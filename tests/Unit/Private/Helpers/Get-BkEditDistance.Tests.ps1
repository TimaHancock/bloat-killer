<#
    Tests for Get-BkEditDistance (no system access). Expected distances are worked by hand.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkEditDistance' {
    It 'is <Expected> for <Left> and <Right>' -ForEach @(
        @{ Left = 'svchost'; Right = 'svchost'; Expected = 0 }
        @{ Left = 'scvhost'; Right = 'svchost'; Expected = 1 }
        @{ Left = 'lsasss'; Right = 'lsass'; Expected = 1 }
        @{ Left = 'expl0rer'; Right = 'explorer'; Expected = 1 }
        @{ Left = 'iexplore'; Right = 'explorer'; Expected = 2 }
        @{ Left = 'SVCHOST'; Right = 'svchost'; Expected = 0 }
        @{ Left = ''; Right = 'abc'; Expected = 3 }
        @{ Left = $null; Right = 'ab'; Expected = 2 }
    ) {
        InModuleScope BloatKiller -Parameters @{ L = $Left; R = $Right } { param($L, $R) Get-BkEditDistance -Left $L -Right $R } | Should -BeExactly $Expected
    }
}
