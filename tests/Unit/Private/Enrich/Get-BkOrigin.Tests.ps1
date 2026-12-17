<#
    Tests for Get-BkOrigin (no system access: it matches against the list it
    is given). Programs and paths are made up; the folders that count as
    "too broad" come from environment variables set to fake folders here.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function New-Program {
        param([string] $Name, [string] $InstallLocation, [string] $DisplayIcon, [string] $UninstallString)
        [pscustomobject]@{
            Name = $Name; Publisher = "$Name Inc"; Version = '1.0'; InstallDate = (New-Object -TypeName DateTime -ArgumentList 2026, 3, 1)
            InstallLocation = $InstallLocation; DisplayIcon = $DisplayIcon; UninstallString = $UninstallString
            Scope = 'Machine'; Is32Bit = $false; IsMsi = $false; IsHidden = $false; Source = "HKLM:\Fake\$Name"
        }
    }

    function Invoke-Origin {
        param([string] $Path, [object[]] $Program)
        InModuleScope BloatKiller -Parameters @{ P = $Path; L = @($Program) } {
            param($P, $L)
            Get-BkOrigin -Path $P -Program $L
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkOrigin' {
    BeforeAll {
        $script:Saved = @{}
        $fake = @{
            SystemRoot = 'C:\FakeWin'; ProgramFiles = 'C:\Program Files'; 'ProgramFiles(x86)' = 'C:\Program Files (x86)'; ProgramW6432 = 'C:\Program Files'
            ProgramData = 'C:\ProgramData'; USERPROFILE = 'C:\Users\FakeUser'; LOCALAPPDATA = 'C:\Users\FakeUser\AppData\Local'; APPDATA = 'C:\Users\FakeUser\AppData\Roaming'
            SystemDrive = 'C:'; CommonProgramFiles = 'C:\Program Files\Common Files'; 'CommonProgramFiles(x86)' = 'C:\Program Files (x86)\Common Files'
            PUBLIC = 'C:\Users\Public'; TEMP = 'C:\Users\FakeUser\AppData\Local\Temp'; TMP = 'C:\Users\FakeUser\AppData\Local\Temp'
        }
        foreach ($name in $fake.Keys) {
            $script:Saved[$name] = [Environment]::GetEnvironmentVariable($name)
            [Environment]::SetEnvironmentVariable($name, $fake[$name])
        }
    }

    AfterAll {
        foreach ($name in $script:Saved.Keys) {
            [Environment]::SetEnvironmentVariable($name, $script:Saved[$name])
        }
    }

    Context 'Store packages' {
        It 'names the package from a WindowsApps folder' {
            $origin = Invoke-Origin 'C:\Program Files\WindowsApps\Contoso.FakeChat_1.2.3.0_x64__8fakepub01\bin\tray.exe' @()
            $origin.Kind | Should -BeExactly 'StorePackage'
            $origin.Name | Should -BeExactly 'Contoso.FakeChat'
            $origin.Version | Should -BeExactly '1.2.3.0'
            $origin.PackageFullName | Should -BeExactly 'Contoso.FakeChat_1.2.3.0_x64__8fakepub01'
            $origin.InstallLocation | Should -BeExactly 'C:\Program Files\WindowsApps\Contoso.FakeChat_1.2.3.0_x64__8fakepub01'
            $origin.MatchedBy | Should -BeExactly 'PackageFolder'
            $origin.Scope | Should -BeNullOrEmpty
        }

        It 'names a family-named package in <Case>, without a version or full name' -ForEach @(
            @{ Case = 'SystemApps'; File = 'C:\FakeWin\SystemApps\Contoso.FakeShell_8fakepub01\host.exe'; Root = 'C:\FakeWin\SystemApps' }
            @{ Case = 'the app-alias folder'; File = 'C:\Users\FakeUser\AppData\Local\Microsoft\WindowsApps\Contoso.FakeShell_8fakepub01\fake.exe'; Root = 'C:\Users\FakeUser\AppData\Local\Microsoft\WindowsApps' }
        ) {
            $origin = Invoke-Origin $File @()
            $origin.Kind | Should -BeExactly 'StorePackage'
            $origin.Name | Should -BeExactly 'Contoso.FakeShell'
            $origin.PackageFamilyName | Should -BeExactly 'Contoso.FakeShell_8fakepub01'
            $origin.PackageFullName | Should -BeNullOrEmpty
            $origin.Version | Should -BeNullOrEmpty
            $origin.InstallLocation | Should -BeExactly "$Root\Contoso.FakeShell_8fakepub01"
        }

        It 'does not take a two-part folder elsewhere for a package' {
            Invoke-Origin 'D:\Dev\WindowsApps\my_tool\x.exe' @() | Should -BeNullOrEmpty
            $tool = New-Program 'My Tool' 'D:\Dev\WindowsApps\my_tool'
            (Invoke-Origin 'D:\Dev\WindowsApps\my_tool\x.exe' @($tool)).Name | Should -BeExactly 'My Tool'
        }

        It 'takes the package even when a program claims the same folder' {
            $broad = New-Program 'Fake Apps' 'C:\Program Files\WindowsApps'
            (Invoke-Origin 'C:\Program Files\WindowsApps\Contoso.FakeChat_1.2.3.0_x64__8fakepub01\tray.exe' @($broad)).Kind | Should -BeExactly 'StorePackage'
        }

        It 'ignores a folder name that is not a package name' {
            Invoke-Origin 'C:\Program Files\WindowsApps\NotAPackage\x.exe' @() | Should -BeNullOrEmpty
        }
    }

    Context 'installed programs' {
        BeforeAll {
            $script:Suite = New-Program 'Fake Suite' 'C:\Program Files\FakeVendor\'
            $script:Updater = New-Program 'Fake Updater' '"C:\Program Files\FakeVendor\Updater"'
            $script:IconOnly = New-Program 'Fake Icon' $null '"C:\Program Files\FakeIcon\app.exe",-101'
            $script:UninstallOnly = New-Program 'Fake Uninst' $null $null '"C:\Program Files\FakeUninst\uninstall.exe" /S'
            $script:Msi = New-Program 'Fake Msi' $null $null 'MsiExec.exe /X{11111111-AAAA-BBBB-CCCC-222222222222}'
            $script:MsiFull = New-Program 'Fake Msi Full' $null $null 'C:\FakeWin\System32\MsiExec.exe /X{33333333-AAAA-BBBB-CCCC-444444444444}'
            $script:Broad = New-Program 'Fake Broad' 'C:\Program Files'
            $script:All = @($Suite, $Updater, $IconOnly, $UninstallOnly, $Msi, $MsiFull, $Broad)
        }

        It 'matches the program whose folder holds the file, with its details' {
            $origin = Invoke-Origin 'C:\Program Files\FakeVendor\bin\suite.exe' $All
            $origin.Kind | Should -BeExactly 'Program'
            $origin.Name | Should -BeExactly 'Fake Suite'
            $origin.Publisher | Should -BeExactly 'Fake Suite Inc'
            $origin.Version | Should -BeExactly '1.0'
            $origin.InstallDate | Should -Be (New-Object -TypeName DateTime -ArgumentList 2026, 3, 1)
            $origin.InstallLocation | Should -BeExactly 'C:\Program Files\FakeVendor'
            $origin.Scope | Should -BeExactly 'Machine'
            $origin.IsMsi | Should -BeExactly $false
            $origin.MatchedBy | Should -BeExactly 'InstallLocation'
            $origin.Source | Should -BeExactly 'HKLM:\Fake\Fake Suite'
        }

        It 'prefers the deeper folder' {
            (Invoke-Origin 'C:\Program Files\FakeVendor\Updater\upd.exe' $All).Name | Should -BeExactly 'Fake Updater'
            (Invoke-Origin 'C:\Program Files\FakeVendor\Updater\upd.exe' @($Updater, $Suite)).Name | Should -BeExactly 'Fake Updater'
        }

        It 'ignores case' {
            (Invoke-Origin 'c:\program files\fakevendor\SUITE.EXE' $All).Name | Should -BeExactly 'Fake Suite'
        }

        It 'does not let a folder claim a sibling with a longer name' {
            Invoke-Origin 'C:\Program Files\FakeVendor2\x.exe' $All | Should -BeNullOrEmpty
        }

        It 'falls back to the icon''s folder, ignoring the icon index' {
            $origin = Invoke-Origin 'C:\Program Files\FakeIcon\helper.exe' $All
            $origin.Name | Should -BeExactly 'Fake Icon'
            $origin.MatchedBy | Should -BeExactly 'DisplayIcon'
            $origin.InstallLocation | Should -BeExactly 'C:\Program Files\FakeIcon'
        }

        It 'falls back to the uninstaller''s folder' {
            $origin = Invoke-Origin 'C:\Program Files\FakeUninst\svc\svc.exe' $All
            $origin.Name | Should -BeExactly 'Fake Uninst'
            $origin.MatchedBy | Should -BeExactly 'UninstallString'
        }

        It 'never matches a folder too broad to mean anything: <Case>' -ForEach @(
            @{ Case = 'Program Files as a location'; File = 'C:\Program Files\Other\x.exe' }
            @{ Case = 'MsiExec in System32 as the uninstaller'; File = 'C:\FakeWin\System32\fake.exe' }
            @{ Case = 'a bare uninstaller name'; File = 'C:\Fake\Elsewhere\x.exe' }
        ) {
            Invoke-Origin $File $All | Should -BeNullOrEmpty
        }

        It 'never lets a place where unrelated files gather claim them: <Case>' -ForEach @(
            @{ Case = 'an uninstaller in Downloads'; Uninstall = '"C:\Users\FakeUser\Downloads\FakeSetup.exe" /uninstall'; File = 'C:\Users\FakeUser\Downloads\dropper.exe' }
            @{ Case = 'a folder inside Downloads'; Uninstall = 'C:\Users\FakeUser\Downloads\setup\FakeSetup.exe'; File = 'C:\Users\FakeUser\Downloads\setup\dropper.exe' }
            @{ Case = 'an icon in Temp'; Icon = '%TEMP%\{fake}\setup.ico'; File = 'C:\Users\FakeUser\AppData\Local\Temp\{fake}\dropper.exe' }
            @{ Case = 'the Desktop'; Uninstall = 'C:\Users\FakeUser\Desktop\FakeSetup.exe'; File = 'C:\Users\FakeUser\Desktop\dropper.exe' }
            @{ Case = 'Common Files'; Location = 'C:\Program Files\Common Files'; File = 'C:\Program Files\Common Files\Other\x.dll' }
            @{ Case = 'C:\Users'; Location = 'C:\Users'; File = 'C:\Users\Other\x.exe' }
            @{ Case = 'Public'; Location = 'C:\Users\Public'; File = 'C:\Users\Public\x.exe' }
            @{ Case = 'the Installer cache'; Uninstall = 'C:\FakeWin\Installer\fake.exe'; File = 'C:\FakeWin\Installer\other.exe' }
            @{ Case = 'AppData itself'; Location = 'C:\Users\FakeUser\AppData'; File = 'C:\Users\FakeUser\AppData\Local\Temp\dropper.exe' }
            @{ Case = 'AppData\LocalLow'; Location = 'C:\Users\FakeUser\AppData\LocalLow'; File = 'C:\Users\FakeUser\AppData\LocalLow\Other\x.exe' }
            @{ Case = 'a network share root'; Location = '\\fakeserver\share'; File = '\\fakeserver\share\Other\x.exe' }
        ) {
            $setup = New-Program 'Fake Setup' $Location $Icon $Uninstall
            Invoke-Origin $File @($setup) | Should -BeNullOrEmpty
        }

        It 'uses the icon and uninstaller only when there is no usable install location' {
            $suiteOnly = New-Program 'Fake Suite' 'C:\Program Files\FakeVendor\Suite' $null '"C:\Program Files\FakeVendor\Shared\unins000.exe"'
            Invoke-Origin 'C:\Program Files\FakeVendor\Shared\otherproduct.exe' @($suiteOnly) | Should -BeNullOrEmpty
            $broadLocation = New-Program 'Fake Fallback' 'C:\Program Files' $null '"C:\Program Files\FakeFallback\unins000.exe"'
            $share = New-Program 'Fake Share' '\\fakeserver\share\FakeTool'
            (Invoke-Origin '\\fakeserver\share\FakeTool\x.exe' @($share)).Name | Should -BeExactly 'Fake Share'
            (Invoke-Origin 'C:\Program Files\FakeFallback\x.exe' @($broadLocation)).MatchedBy | Should -BeExactly 'UninstallString'
        }

        It 'cleans up the file path like the program folders' {
            (Invoke-Origin 'C:/Program Files/FakeVendor/suite.exe' $All).Name | Should -BeExactly 'Fake Suite'
            (Invoke-Origin '"%ProgramFiles%\FakeVendor\suite.exe"' $All).Name | Should -BeExactly 'Fake Suite'
        }

        It 'accepts an empty program list given as nothing' {
            InModuleScope BloatKiller { Get-BkOrigin -Path 'C:\Fake\x.exe' -Program $null } | Should -BeNullOrEmpty
        }

        It 'never matches a drive root or a profile folder' {
            $root = New-Program 'Fake Root' 'D:\'
            $profileApp = New-Program 'Fake Profile' 'C:\Users\FakeUser\AppData\Local'
            Invoke-Origin 'D:\Tools\x.exe' @($root) | Should -BeNullOrEmpty
            Invoke-Origin 'C:\Users\FakeUser\AppData\Local\Other\x.exe' @($profileApp) | Should -BeNullOrEmpty
        }

        It 'at the same depth, prefers a location over an icon, then the name' {
            $byIcon = New-Program 'A Icon' $null 'C:\Program Files\FakeSame\a.exe'
            $byLocation = New-Program 'Z Location' 'C:\Program Files\FakeSame'
            (Invoke-Origin 'C:\Program Files\FakeSame\x.exe' @($byIcon, $byLocation)).Name | Should -BeExactly 'Z Location'
            $other = New-Program 'B Location' 'C:\Program Files\FakeSame'
            (Invoke-Origin 'C:\Program Files\FakeSame\x.exe' @($byLocation, $other)).Name | Should -BeExactly 'B Location'
        }

        It 'returns nothing when no program owns the file' {
            Invoke-Origin 'C:\Fake\Elsewhere\x.exe' $All | Should -BeNullOrEmpty
            Invoke-Origin 'C:\Fake\Elsewhere\x.exe' @() | Should -BeNullOrEmpty
        }

        It 'returns BloatKiller.Origin with properties in the planned order' {
            $origin = Invoke-Origin 'C:\Program Files\FakeVendor\suite.exe' $All
            $origin.PSObject.TypeNames[0] | Should -Be 'BloatKiller.Origin'
            $origin.PSObject.Properties.Name | Should -Be @('Kind', 'Name', 'Publisher', 'Version', 'InstallDate', 'InstallLocation', 'Scope', 'IsMsi', 'PackageFullName', 'PackageFamilyName', 'MatchedBy', 'Source')
        }
    }
}
