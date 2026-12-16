<#
    Tests for Resolve-BkExecutablePath. The file and registry adapters are
    faked: "files" exist only in the table below; SystemRoot and PATH are set
    to made-up folders for the test.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-Resolve {
        param([AllowNull()][string] $Path)
        InModuleScope BloatKiller -Parameters @{ P = $Path } {
            param($P)
            Resolve-BkExecutablePath -Path $P
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Resolve-BkExecutablePath' {
    BeforeAll {
        $script:SavedRoot = $env:SystemRoot
        $script:SavedPath = $env:Path
        $script:SavedTool = $env:BK_TEST_TOOLS
        $env:SystemRoot = 'C:\FakeWin'
        $env:BK_TEST_TOOLS = 'C:\FakeTools'
        $env:Path = '"C:\FakeQuoted\";;%BK_TEST_TOOLS%;.;bin;C:\FakeWin\System32'
        $script:Files = @{}
        $script:AppPaths = @{}
        Mock -CommandName Get-BkFileItem -ModuleName BloatKiller -MockWith {
            if ($script:Files.ContainsKey($Path)) { [pscustomobject]@{ FullName = $Path } }
        }
        Mock -CommandName Read-BkRegistryKey -ModuleName BloatKiller -MockWith {
            if ($script:AppPaths.ContainsKey($Path)) { [pscustomobject]@{ Path = $Path; Values = @{ '' = $script:AppPaths[$Path] }; SubKeyNames = @() } }
        }
    }

    AfterAll {
        $env:SystemRoot = $script:SavedRoot
        $env:Path = $script:SavedPath
        $env:BK_TEST_TOOLS = $script:SavedTool
    }

    BeforeEach {
        $script:Files.Clear()
        $script:AppPaths.Clear()
    }

    It 'returns a full path as it is, without looking for it' {
        Invoke-Resolve 'C:\Program Files\FakeVendor\fake.exe' | Should -BeExactly 'C:\Program Files\FakeVendor\fake.exe'
        Invoke-Resolve '\\fakeserver\share\fake.exe' | Should -BeExactly '\\fakeserver\share\fake.exe'
        Invoke-Resolve 'C:/Program Files/FakeVendor/fake.exe' | Should -BeExactly 'C:\Program Files\FakeVendor\fake.exe'
        Should -Invoke Get-BkFileItem -ModuleName BloatKiller -Times 0 -Exactly
    }

    It 'cleans up quotes and variables first' {
        Invoke-Resolve '"%SystemRoot%\fake.exe"' | Should -BeExactly 'C:\FakeWin\fake.exe'
    }

    It 'returns nothing for <Case>' -ForEach @(
        @{ Case = 'nothing'; Value = $null }
        @{ Case = 'a relative path with a folder'; Value = 'bin\fake.exe' }
        @{ Case = 'a bare name found nowhere'; Value = 'nowhere.exe' }
    ) {
        Invoke-Resolve $Value | Should -BeNullOrEmpty
    }

    It 'returns nothing, checking no folder, for a name a file cannot have: <Value>' -ForEach @(
        @{ Value = '"fake.exe" /bg' }
        @{ Value = 'C:fake.exe' }
        @{ Value = 'fake?.exe' }
    ) {
        Invoke-Resolve $Value | Should -BeNullOrEmpty
        Should -Invoke Get-BkFileItem -ModuleName BloatKiller -Times 0 -Exactly
    }

    It 'does not search for a relative path with a folder, even where one would match' {
        $script:Files['C:\FakeTools\bin\fake.exe'] = $true
        Invoke-Resolve 'bin\fake.exe' | Should -BeNullOrEmpty
        Should -Invoke Get-BkFileItem -ModuleName BloatKiller -Times 0 -Exactly
    }

    It 'searches System32, System, Windows, then PATH in order' {
        $script:Files['C:\FakeWin\System\fake.exe'] = $true
        $script:Files['C:\FakeWin\fake.exe'] = $true
        $script:Files['C:\FakeTools\fake.exe'] = $true
        Invoke-Resolve 'fake.exe' | Should -BeExactly 'C:\FakeWin\System\fake.exe'
        $script:Files['C:\FakeWin\System32\fake.exe'] = $true
        Invoke-Resolve 'fake.exe' | Should -BeExactly 'C:\FakeWin\System32\fake.exe'
    }

    It 'checks each folder once, PATH entries cleaned of quotes, variables and trailing backslashes, relative ones skipped' {
        $script:Checked = New-Object -TypeName 'System.Collections.Generic.List[string]'
        Mock -CommandName Get-BkFileItem -ModuleName BloatKiller -MockWith { $script:Checked.Add($Path) }
        Invoke-Resolve 'nowhere.exe' | Out-Null
        $script:Checked | Should -Be @('C:\FakeWin\System32\nowhere.exe', 'C:\FakeWin\System\nowhere.exe', 'C:\FakeWin\nowhere.exe', 'C:\FakeQuoted\nowhere.exe', 'C:\FakeTools\nowhere.exe')
    }

    It 'finds a file in a PATH folder' {
        $script:Files['C:\FakeTools\fake.exe'] = $true
        Invoke-Resolve 'fake.exe' | Should -BeExactly 'C:\FakeTools\fake.exe'
        $script:Files.Clear()
        $script:Files['C:\FakeQuoted\fake.exe'] = $true
        Invoke-Resolve 'fake.exe' | Should -BeExactly 'C:\FakeQuoted\fake.exe'
    }

    It 'adds .exe to a name without an extension' {
        $script:Files['C:\FakeTools\fake.exe'] = $true
        Invoke-Resolve 'fake' | Should -BeExactly 'C:\FakeTools\fake.exe'
    }

    It 'falls back to App Paths, the current user before the machine' {
        $script:AppPaths['HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\fakeapp.exe'] = 'C:\Program Files\FakeMachine\fakeapp.exe'
        Invoke-Resolve 'fakeapp.exe' | Should -BeExactly 'C:\Program Files\FakeMachine\fakeapp.exe'
        $script:AppPaths['HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\fakeapp.exe'] = '"%BK_TEST_TOOLS%\fakeapp.exe"'
        Invoke-Resolve 'fakeapp.exe' | Should -BeExactly 'C:\FakeTools\fakeapp.exe'
    }

    It 'skips an App Paths value that is not a full path' {
        $script:AppPaths['HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\fakeapp.exe'] = 'fakeapp.exe'
        $script:AppPaths['HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\fakeapp.exe'] = 'C:/Program Files/FakeMachine/fakeapp.exe'
        Invoke-Resolve 'fakeapp.exe' | Should -BeExactly 'C:\Program Files\FakeMachine\fakeapp.exe'
    }

    It 'prefers a folder over App Paths' {
        $script:Files['C:\FakeTools\fakeapp.exe'] = $true
        $script:AppPaths['HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\fakeapp.exe'] = 'C:\Program Files\FakeUser\fakeapp.exe'
        Invoke-Resolve 'fakeapp.exe' | Should -BeExactly 'C:\FakeTools\fakeapp.exe'
    }

    It 'stops at a candidate that is there but cannot be read, rather than report a later copy' {
        Mock -CommandName Write-Verbose -ModuleName BloatKiller
        Mock -CommandName Get-BkFileItem -ModuleName BloatKiller -ParameterFilter { $Path -eq 'C:\FakeWin\System32\fake.exe' } -MockWith { throw 'Access is denied.' }
        $script:Files['C:\FakeWin\System\fake.exe'] = $true
        Invoke-Resolve 'fake.exe' | Should -BeExactly 'C:\FakeWin\System32\fake.exe'
        Should -Invoke Write-Verbose -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $Message -eq "Could not check 'C:\FakeWin\System32\fake.exe' (taken as the program): Access is denied." }
    }
}
