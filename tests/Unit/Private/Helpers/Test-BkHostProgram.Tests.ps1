<#
    Tests for Test-BkHostProgram. No system access.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Test-BkHostProgram' {
    It '<Path> -> <Expected>' -ForEach @(
        @{ Path = 'C:\Windows\System32\svchost.exe'; Expected = $true }
        @{ Path = 'C:\WINDOWS\system32\RUNDLL32.EXE'; Expected = $true }
        @{ Path = 'C:\Program Files\Java\bin\javaw.exe'; Expected = $true }
        @{ Path = 'C:\Program Files\nodejs\node.exe'; Expected = $true }
        @{ Path = 'cmd.exe'; Expected = $true }
        @{ Path = 'C:\Program Files\FakeVendor\fakeapp.exe'; Expected = $false }
        @{ Path = 'C:\Program Files\FakeVendor\notsvchost.exe'; Expected = $false }
        @{ Path = ''; Expected = $false }
    ) {
        InModuleScope BloatKiller -Parameters @{ Path = $Path } { param($Path) Test-BkHostProgram -Path $Path } | Should -Be $Expected
    }
}
