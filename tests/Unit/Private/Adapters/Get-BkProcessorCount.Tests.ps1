<#
    Tests for the Get-BkProcessorCount adapter.
    Reads only the logical processor count of the machine running the tests.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkProcessorCount' {
    It 'returns a whole number of at least 1' {
        $count = InModuleScope BloatKiller { Get-BkProcessorCount }
        $count | Should -BeOfType [int]
        $count | Should -BeGreaterOrEqual 1
    }
}
