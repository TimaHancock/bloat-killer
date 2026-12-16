<#
    Tests for ConvertTo-BkExpandedPath (no system access; only the test's own environment variables).
    Expected values are literals, never recomputed the way the code computes them.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-Convert {
        param([AllowNull()] [string] $Text)
        InModuleScope BloatKiller -Parameters @{ Text = $Text } {
            param($Text)
            ConvertTo-BkExpandedPath -Path $Text
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'ConvertTo-BkExpandedPath' {

    Context 'normalises <Name>' -ForEach @(
        @{ Name = 'a plain path'; In = 'C:\Fake\fake.dll'; Expected = 'C:\Fake\fake.dll' }
        @{ Name = 'a path with spaces, without cutting it'; In = 'C:\Program Files\Vendor\svc.ax'; Expected = 'C:\Program Files\Vendor\svc.ax' }
        @{ Name = 'a folder name that looks like an extension'; In = 'C:\Program Files\Acme.com Tools\svc.dll'; Expected = 'C:\Program Files\Acme.com Tools\svc.dll' }
        @{ Name = 'a quoted path'; In = '"C:\Program Files\Fake\fake.dll"'; Expected = 'C:\Program Files\Fake\fake.dll' }
        @{ Name = 'surrounding whitespace'; In = '  C:\Fake\fake.dll  '; Expected = 'C:\Fake\fake.dll' }
        @{ Name = 'a \??\ prefix'; In = '\??\C:\Fake\fake.sys'; Expected = 'C:\Fake\fake.sys' }
    ) {
        It 'returns the expected path' {
            Invoke-Convert -Text $In | Should -Be $Expected
        }
    }

    Context 'environment variables' {
        BeforeAll {
            $script:SavedSystemRoot = $env:SystemRoot
            $env:BK_TEST_ROOT = 'C:\FakeRoot'
            $env:SystemRoot = 'C:\FakeWin'
        }

        AfterAll {
            Remove-Item -Path Env:\BK_TEST_ROOT -ErrorAction SilentlyContinue
            $env:SystemRoot = $script:SavedSystemRoot
        }

        It 'expands %VARIABLE%' {
            Invoke-Convert -Text '%BK_TEST_ROOT%\System32\fake.dll' | Should -Be 'C:\FakeRoot\System32\fake.dll'
        }

        It 'resolves a \SystemRoot\ prefix' {
            Invoke-Convert -Text '\SystemRoot\System32\fake.dll' | Should -Be 'C:\FakeWin\System32\fake.dll'
        }

        It 'leaves an unknown variable as written' {
            Invoke-Convert -Text '%BK_NOT_SET_ANYWHERE%\x.dll' | Should -Be '%BK_NOT_SET_ANYWHERE%\x.dll'
        }
    }

    Context 'empty input: <Name>' -ForEach @(
        @{ Name = 'null'; In = $null }
        @{ Name = 'empty string'; In = '' }
        @{ Name = 'whitespace'; In = '   ' }
        @{ Name = 'empty quotes'; In = '""' }
    ) {
        It 'returns $null' {
            Invoke-Convert -Text $In | Should -BeNullOrEmpty
        }
    }
}
