<#
    Tests for Get-BkInstalledProgram. Get-BkRegistryKey answers from the
    made-up tests\Fixtures\UninstallRegistry.json; nothing real is read.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Shared\ConvertFrom-BkRegistryFixture.ps1')

    $fixtures = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Fixtures'
    $script:RegistryByPath = ConvertFrom-BkRegistryFixture -Path (Join-Path $fixtures 'UninstallRegistry.json')
    $script:Machine = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'

    function Get-ByName {
        param([string] $Name)
        @($script:Result | Where-Object Name -eq $Name)
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkInstalledProgram' {
    BeforeAll {
        Mock -CommandName Write-Verbose -ModuleName BloatKiller
        Mock -CommandName Get-BkRegistryKey -ModuleName BloatKiller -MockWith {
            if ($Path -like '*\FakeLocked') {
                throw [System.UnauthorizedAccessException]::new('Access is denied.')
            }
            $script:RegistryByPath[$Path]
        }
        $script:Result = @(InModuleScope BloatKiller { Get-BkInstalledProgram })
    }

    It 'lists the entries Settings would show, from all three keys' {
        @($Result.Name) | Should -Be @('Fake Suite', 'Fake Msi Tool', 'Fake Runtime', 'Fake Old Tool', 'Fake Chat')
    }

    It 'maps an entry''s fields, trimmed' {
        $suite = Get-ByName 'Fake Suite'
        $suite.Publisher | Should -BeExactly 'Fake Vendor Ltd'
        $suite.Version | Should -BeExactly '1.2'
        $suite.InstallDate | Should -Be (New-Object -TypeName DateTime -ArgumentList 2026, 3, 1)
        $suite.InstallLocation | Should -BeExactly 'C:\Program Files\FakeVendor\'
        $suite.DisplayIcon | Should -BeExactly '"C:\Program Files\FakeVendor\suite.exe",0'
        $suite.UninstallString | Should -BeExactly '"C:\Program Files\FakeVendor\uninstall.exe" /S'
        $suite.Source | Should -BeExactly "$Machine\FakeSuite"
    }

    It 'sets Scope and Is32Bit from the key' {
        (Get-ByName 'Fake Suite').Scope | Should -BeExactly 'Machine'
        (Get-ByName 'Fake Suite').Is32Bit | Should -BeExactly $false
        (Get-ByName 'Fake Old Tool').Scope | Should -BeExactly 'Machine'
        (Get-ByName 'Fake Old Tool').Is32Bit | Should -BeExactly $true
        (Get-ByName 'Fake Chat').Scope | Should -BeExactly 'User'
    }

    It 'flags MSI and hidden entries' {
        (Get-ByName 'Fake Msi Tool').IsMsi | Should -BeExactly $true
        (Get-ByName 'Fake Suite').IsMsi | Should -BeExactly $false
        (Get-ByName 'Fake Runtime').IsHidden | Should -BeExactly $true
        (Get-ByName 'Fake Suite').IsHidden | Should -BeExactly $false
    }

    It 'leaves a date not written as yyyyMMdd, and blank text, empty' {
        (Get-ByName 'Fake Msi Tool').InstallDate | Should -BeNullOrEmpty
        (Get-ByName 'Fake Msi Tool').InstallLocation | Should -BeNullOrEmpty
        (Get-ByName 'Fake Old Tool').InstallDate | Should -BeNullOrEmpty
    }

    It 'skips an unreadable entry with a message' {
        Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Describe -Times 1 -Exactly -ParameterFilter { $Message -like "Could not read registry key '*\FakeLocked': Access is denied." }
    }

    It 'returns BloatKiller.InstalledProgram with properties in the planned order' {
        $Result[0].PSObject.TypeNames[0] | Should -Be 'BloatKiller.InstalledProgram'
        $Result[0].PSObject.Properties.Name | Should -Be @('Name', 'Publisher', 'Version', 'InstallDate', 'InstallLocation', 'DisplayIcon', 'UninstallString', 'Scope', 'Is32Bit', 'IsMsi', 'IsHidden', 'Source')
    }
}
