<#
    Tests for Split-BkCommandLine (pure function: no system access at all).
    Expected values are literals, never recomputed the way the code computes them.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-Split {
        param([AllowNull()] [string] $Text)
        InModuleScope BloatKiller -Parameters @{ Text = $Text } {
            param($Text)
            Split-BkCommandLine -CommandLine $Text
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Split-BkCommandLine' {

    Context 'splits <Name>' -ForEach @(
        @{ Name = 'a quoted path with arguments'; In = '"C:\Program Files\Fake\svc.exe" -run'; Path = 'C:\Program Files\Fake\svc.exe'; Arguments = '-run'; Quoted = $true }
        @{ Name = 'a quoted path without arguments'; In = '"C:\Program Files\Fake\svc.exe"'; Path = 'C:\Program Files\Fake\svc.exe'; Arguments = $null; Quoted = $true }
        @{ Name = 'an unquoted svchost line'; In = 'C:\Windows\system32\svchost.exe -k netsvcs -p'; Path = 'C:\Windows\system32\svchost.exe'; Arguments = '-k netsvcs -p'; Quoted = $false }
        @{ Name = 'an unquoted path with spaces'; In = 'C:\Program Files\Fake Tools\FakeSvc.exe /bg'; Path = 'C:\Program Files\Fake Tools\FakeSvc.exe'; Arguments = '/bg'; Quoted = $false }
        @{ Name = 'arguments that mention another .exe'; In = 'C:\Fake\foo.exe --log bar.exe'; Path = 'C:\Fake\foo.exe'; Arguments = '--log bar.exe'; Quoted = $false }
        @{ Name = 'a .com file'; In = 'C:\Fake\run.com /x'; Path = 'C:\Fake\run.com'; Arguments = '/x'; Quoted = $false }
        @{ Name = 'a .bat file'; In = 'C:\Fake\run.bat /x'; Path = 'C:\Fake\run.bat'; Arguments = '/x'; Quoted = $false }
        @{ Name = 'a .cmd file'; In = 'C:\Fake\run.cmd /x'; Path = 'C:\Fake\run.cmd'; Arguments = '/x'; Quoted = $false }
        @{ Name = 'a .dll path with spaces'; In = 'C:\Program Files\Fake\fake.dll'; Path = 'C:\Program Files\Fake\fake.dll'; Arguments = $null; Quoted = $false }
        @{ Name = 'upper-case extensions'; In = 'C:\FAKE\A.EXE /Q'; Path = 'C:\FAKE\A.EXE'; Arguments = '/Q'; Quoted = $false }
        @{ Name = 'a path with no known extension (first token)'; In = 'C:\Fake\noext arg'; Path = 'C:\Fake\noext'; Arguments = 'arg'; Quoted = $false }
        @{ Name = 'a \??\ prefix'; In = '\??\C:\Fake\fake.exe'; Path = 'C:\Fake\fake.exe'; Arguments = $null; Quoted = $false }
        @{ Name = 'extra surrounding whitespace'; In = '   C:\Fake\a.exe    -x  '; Path = 'C:\Fake\a.exe'; Arguments = '-x'; Quoted = $false }
        @{ Name = 'an unclosed quote'; In = '"C:\Fake Dir\svc.exe -x'; Path = 'C:\Fake Dir\svc.exe'; Arguments = '-x'; Quoted = $false }
    ) {
        BeforeAll {
            $script:Result = Invoke-Split -Text $In
        }

        It 'returns the executable path' {
            $Result.ExecutablePath | Should -Be $Path
        }

        It 'returns the arguments' {
            $Result.Arguments | Should -Be $Arguments
        }

        It 'reports whether the path was quoted' {
            $Result.IsQuoted | Should -Be $Quoted
        }
    }

    Context 'environment variables' {
        BeforeAll {
            # A variable the test owns, so the expected value is a known literal.
            $script:SavedSystemRoot = $env:SystemRoot
            $env:BK_TEST_ROOT = 'C:\FakeRoot'
            $env:SystemRoot = 'C:\FakeWin'
        }

        AfterAll {
            Remove-Item -Path Env:\BK_TEST_ROOT -ErrorAction SilentlyContinue
            $env:SystemRoot = $script:SavedSystemRoot
        }

        It 'expands %VARIABLE% in the path' {
            (Invoke-Split -Text '%BK_TEST_ROOT%\bin\tool.exe -a').ExecutablePath | Should -Be 'C:\FakeRoot\bin\tool.exe'
        }

        It 'resolves a \SystemRoot\ prefix' {
            (Invoke-Split -Text '\SystemRoot\System32\fake.exe').ExecutablePath | Should -Be 'C:\FakeWin\System32\fake.exe'
        }

        It 'leaves an unknown variable as written' {
            (Invoke-Split -Text '%BK_NOT_SET_ANYWHERE%\x.exe').ExecutablePath | Should -Be '%BK_NOT_SET_ANYWHERE%\x.exe'
        }
    }

    Context 'empty input: <Name>' -ForEach @(
        @{ Name = 'null'; In = $null }
        @{ Name = 'empty string'; In = '' }
        @{ Name = 'whitespace'; In = '   ' }
    ) {
        It 'returns an object with every field empty' {
            $result = Invoke-Split -Text $In
            $result.ExecutablePath | Should -BeNullOrEmpty
            $result.Arguments | Should -BeNullOrEmpty
            $result.IsQuoted | Should -BeFalse
        }
    }

    It 'tags its output as BloatKiller.CommandLine' {
        (Invoke-Split -Text 'C:\a.exe').PSObject.TypeNames[0] | Should -Be 'BloatKiller.CommandLine'
    }
}
