<#
    Tests for Test-BkFullPath (no system access).
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Test-BkFullPath' {
    It 'is <Expected> for <Value>' -ForEach @(
        @{ Value = 'C:\Fake\app.exe'; Expected = $true }
        @{ Value = 'd:\'; Expected = $true }
        @{ Value = '\\fakeserver\share\app.exe'; Expected = $true }
        @{ Value = 'app.exe'; Expected = $false }
        @{ Value = 'bin\app.exe'; Expected = $false }
        @{ Value = 'C:app.exe'; Expected = $false }
        @{ Value = '\\\app.exe'; Expected = $false }
        @{ Value = ''; Expected = $false }
    ) {
        InModuleScope BloatKiller -Parameters @{ V = $Value } { param($V) Test-BkFullPath $V } | Should -BeExactly $Expected
    }
}
