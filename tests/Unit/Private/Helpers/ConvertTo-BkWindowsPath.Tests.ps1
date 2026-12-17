<#
    Tests for ConvertTo-BkWindowsPath (no system access; a made-up variable).
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'ConvertTo-BkWindowsPath' {
    BeforeAll { $env:BK_TEST_DIR = 'C:\FakeDir' }
    AfterAll { Remove-Item -Path Env:\BK_TEST_DIR -ErrorAction SilentlyContinue }

    It 'expands, unquotes and reads / as \' {
        InModuleScope BloatKiller { ConvertTo-BkWindowsPath '"%BK_TEST_DIR%/sub/app.exe"' } | Should -BeExactly 'C:\FakeDir\sub\app.exe'
    }

    It 'returns nothing for nothing' {
        InModuleScope BloatKiller { ConvertTo-BkWindowsPath ' ' } | Should -BeNullOrEmpty
    }
}
