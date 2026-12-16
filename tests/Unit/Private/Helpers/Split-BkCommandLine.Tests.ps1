<#
    Tests for Split-BkCommandLine (no system access; only the test's own environment variables).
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
        @{ Name = 'a folder name containing .dll (Windows never runs a .dll)'; In = 'C:\Program Files\My.dll Tools\app.exe -x'; Path = 'C:\Program Files\My.dll Tools\app.exe'; Arguments = '-x'; Quoted = $false }
        @{ Name = 'upper-case extensions'; In = 'C:\FAKE\A.EXE /Q'; Path = 'C:\FAKE\A.EXE'; Arguments = '/Q'; Quoted = $false }
        @{ Name = 'a path with no known extension (first token)'; In = 'C:\Fake\noext arg'; Path = 'C:\Fake\noext'; Arguments = 'arg'; Quoted = $false }
        @{ Name = 'extra surrounding whitespace'; In = '   C:\Fake\a.exe    -x  '; Path = 'C:\Fake\a.exe'; Arguments = '-x'; Quoted = $false }
        @{ Name = 'an unclosed quote'; In = '"C:\Fake Dir\svc.exe -x'; Path = 'C:\Fake Dir\svc.exe'; Arguments = '-x'; Quoted = $false }
        @{ Name = 'an unclosed quote followed by a space'; In = '" C:\Fake\svc.exe -x'; Path = 'C:\Fake\svc.exe'; Arguments = '-x'; Quoted = $false }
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
        # Normalising is ConvertTo-BkExpandedPath's job and is tested there;
        # this only proves the extracted path goes through it.
        BeforeAll {
            $env:BK_TEST_ROOT = 'C:\FakeRoot'
        }

        AfterAll {
            Remove-Item -Path Env:\BK_TEST_ROOT -ErrorAction SilentlyContinue
        }

        It 'expands %VARIABLE% in the path' {
            (Invoke-Split -Text '%BK_TEST_ROOT%\bin\tool.exe -a').ExecutablePath | Should -Be 'C:\FakeRoot\bin\tool.exe'
        }
    }

    Context 'empty input: <Name>' -ForEach @(
        @{ Name = 'null'; In = $null }
        @{ Name = 'empty string'; In = '' }
        @{ Name = 'whitespace'; In = '   ' }
        @{ Name = 'empty quotes'; In = '""' }
        @{ Name = 'quotes around spaces'; In = '"   "' }
        @{ Name = 'a lone quote'; In = '"' }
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
