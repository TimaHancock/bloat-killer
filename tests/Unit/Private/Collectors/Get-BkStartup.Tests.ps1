<#
    Tests for the Get-BkStartup collector.

    Nothing here reads the real registry or real Startup folders:
      Get-BkRegistryKey -> made-up keys from tests\Fixtures\StartupRegistry.json
                           (HKCU Policies Run throws access denied)
      Get-BkFolderFile  -> made-up Startup folder listings (below)
      Get-BkShortcut    -> made-up shortcut targets (below; Broken.lnk throws)
      Get-BkPackage, Get-BkFileText, Resolve-BkIndirectString -> made-up packages,
                           manifests (tests\Fixtures\Manifests) and resource texts (below)
    $env:ProgramData and $env:APPDATA point at fake folders during the tests.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Shared\ConvertFrom-BkRegistryFixture.ps1')
    $fixtures = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Fixtures'
    $script:RegistryByPath = ConvertFrom-BkRegistryFixture -Path (Join-Path $fixtures 'StartupRegistry.json')

    $script:MachineFolder = 'C:\FakeProgramData\Microsoft\Windows\Start Menu\Programs\Startup'
    $script:UserFolder = 'C:\FakeAppData\Microsoft\Windows\Start Menu\Programs\Startup'
    $script:FilesByFolder = @{
        $MachineFolder = @('FakeAll.lnk', 'desktop.ini', 'fakesetup.bat')
        $UserFolder    = @('FakeChat.lnk', 'Broken.lnk', 'Advertised.lnk')
    }
    $script:Shortcuts = @{
        "$MachineFolder\FakeAll.lnk"  = @{ TargetPath = '%BK_TEST_ROOT%\FakeAll\all.exe'; Arguments = '' }
        "$UserFolder\FakeChat.lnk"    = @{ TargetPath = 'C:\Program Files\FakeChat\chat.exe'; Arguments = ' --min ' }
        "$UserFolder\Advertised.lnk"  = @{ TargetPath = ''; Arguments = '' }
    }

    $script:HklmCv = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion'
    $script:HkcuCv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion'
    $script:HklmNt = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $script:Ifeo = "$HklmNt\Image File Execution Options"
    $script:PackagedRoot = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData'

    # Packaged apps: made-up installed packages, manifests (tests\Fixtures\Manifests) and resource texts.
    $manifests = Join-Path -Path $fixtures -ChildPath 'Manifests'
    $script:ManifestText = @{
        Chat   = Get-Content -LiteralPath (Join-Path $manifests 'FakeChat.xml') -Raw
        Notes  = Get-Content -LiteralPath (Join-Path $manifests 'FakeNotes.xml') -Raw
        Sparse = Get-Content -LiteralPath (Join-Path $manifests 'FakeSparse.xml') -Raw
    }
    $apps = 'C:\Program Files\WindowsApps'
    $script:PackageByFamily = @{
        'Contoso.FakeChat_8fakepub01'  = [pscustomobject]@{ FullName = 'Contoso.FakeChat_1.2.3.0_x64__8fakepub01'; InstallPath = "$apps\Contoso.FakeChat_1.2.3.0_x64__8fakepub01" }
        'Contoso.FakeNotes_8fakepub01' = [pscustomobject]@{ FullName = 'Contoso.FakeNotes_4.5.0.0_x64__8fakepub01'; InstallPath = "$apps\Contoso.FakeNotes_4.5.0.0_x64__8fakepub01" }
        'Fabrikam.FakeSync_9fakepub02' = [pscustomobject]@{ FullName = 'Fabrikam.FakeSync_2.0.0.0_x64__9fakepub02'; InstallPath = "$apps\Fabrikam.FakeSync_2.0.0.0_x64__9fakepub02" }
    }
    $script:ManifestByPath = @{
        "$apps\Contoso.FakeChat_1.2.3.0_x64__8fakepub01\AppxManifest.xml"  = $ManifestText['Chat']
        "$apps\Contoso.FakeNotes_4.5.0.0_x64__8fakepub01\AppxManifest.xml" = $ManifestText['Notes']
    }
    $script:ResolvedText = @{
        '@{Contoso.FakeNotes_4.5.0.0_x64__8fakepub01?ms-resource://Contoso.FakeNotes/Strings/StartupName}' = 'Fake Notes'
    }

    function Invoke-Collector {
        InModuleScope BloatKiller { Get-BkStartup }
    }

    function Get-Entry {
        param([string] $Source, [string] $Name)
        @($script:Result | Where-Object { $_.Source -eq $Source -and $_.Name -eq $Name })
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkStartup' {

    BeforeAll {
        $script:SavedProgramData = $env:ProgramData
        $script:SavedAppData = $env:APPDATA
        $env:ProgramData = 'C:\FakeProgramData'
        $env:APPDATA = 'C:\FakeAppData'
        $env:BK_TEST_ROOT = 'C:\FakeRoot'

        Mock -CommandName Get-BkRegistryKey -ModuleName BloatKiller -MockWith {
            if ($Path -eq 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer\Run' -or $Path -like '*\Contoso.FakeLocked_8fakepub01' -or $Path -like '*\SyncLocked') {
                throw [System.UnauthorizedAccessException]::new('Access is denied.')
            }
            $script:RegistryByPath[$Path]
        }
        Mock -CommandName Get-BkFolderFile -ModuleName BloatKiller -MockWith {
            foreach ($name in $script:FilesByFolder[$Path]) {
                [pscustomobject]@{ Name = $name; FullName = "$Path\$name" }
            }
        }
        Mock -CommandName Get-BkShortcut -ModuleName BloatKiller -MockWith {
            if ($Path -like '*\Broken.lnk') {
                throw 'The shortcut file is damaged.'
            }
            [pscustomobject]$script:Shortcuts[$Path]
        }
        Mock -CommandName Get-BkPackage -ModuleName BloatKiller -MockWith {
            if ($FamilyName -eq 'MalformedFamily') {
                throw 'Add-Type is blocked by policy.'
            }
            $script:PackageByFamily[$FamilyName]
        }
        Mock -CommandName Get-BkFileText -ModuleName BloatKiller -MockWith { $script:ManifestByPath[$Path] }
        Mock -CommandName Resolve-BkIndirectString -ModuleName BloatKiller -MockWith { $script:ResolvedText[$Text] }
        Mock -CommandName Write-Verbose -ModuleName BloatKiller
    }

    AfterAll {
        $env:ProgramData = $script:SavedProgramData
        $env:APPDATA = $script:SavedAppData
        Remove-Item -Path Env:\BK_TEST_ROOT -ErrorAction SilentlyContinue
    }

    Context 'full snapshot' {
        BeforeAll {
            $script:Result = @(Invoke-Collector)
        }

        It 'returns one object per startup entry' {
            $Result.Count | Should -Be 31
        }

        It 'lists each location with the right Location, Scope and Is32Bit' {
            $summary = $Result | Group-Object Location, Scope, Is32Bit | ForEach-Object { '{0}={1}' -f $_.Name, $_.Count } | Sort-Object
            $summary | Should -Be @(
                'AppInit, Machine, False=2'
                'AppInit, Machine, True=1'
                'IFEO, Machine, False=1'
                'IFEO, Machine, True=1'
                'PackagedApp, User, False=9'
                'PolicyRun, Machine, False=1'
                'Run, Machine, False=1'
                'Run, Machine, True=1'
                'Run, User, False=2'
                'RunOnce, Machine, True=1'
                'RunOnce, User, False=1'
                'StartupFolder, Machine, False=2'
                'StartupFolder, User, False=3'
                'Winlogon, Machine, False=4'
                'Winlogon, User, False=1'
            )
        }

        It 'splits an unquoted Run command with spaces' {
            $entry = Get-Entry "$HklmCv\Run" 'FakeUpdater'
            $entry.Command | Should -Be 'C:\Program Files\Fake Vendor\updater.exe /silent'
            $entry.ExecutablePath | Should -Be 'C:\Program Files\Fake Vendor\updater.exe'
            $entry.Arguments | Should -Be '/silent'
            $entry.IsQuoted | Should -BeFalse
        }

        It 'reads an enabled flag (first byte 06)' {
            $entry = Get-Entry "$HklmCv\Run" 'FakeUpdater'
            $entry.IsEnabled | Should -BeTrue
            $entry.StartupApprovedPath | Should -Be "$HklmCv\Explorer\StartupApproved\Run"
        }

        It 'reads a disabled flag and when it was disabled' {
            $entry = Get-Entry "$HkcuCv\Run" 'FakeVendorTray'
            $entry.IsEnabled | Should -BeFalse
            $entry.DisabledAt.ToUniversalTime() | Should -Be ([DateTime]::new(2026, 3, 1, 9, 30, 0, [DateTimeKind]::Utc))
            $entry.ExecutablePath | Should -Be 'C:\Program Files\FakeVendor\tray.exe'
            $entry.IsQuoted | Should -BeTrue
        }

        It 'uses the Run32 flag for the 32-bit Run key, matching names whatever their case' {
            $entry = Get-Entry 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run' 'FakeHelper32'
            $entry.StartupApprovedPath | Should -Be "$HklmCv\Explorer\StartupApproved\Run32"
            $entry.IsEnabled | Should -BeFalse
            $entry.DisabledAt | Should -BeNullOrEmpty
        }

        It 'skips a value with blank data or a non-text value, and ignores a flag with no matching entry' {
            Get-Entry "$HkcuCv\Run" 'FakeBlank' | Should -BeNullOrEmpty
            Get-Entry "$HkcuCv\Run" 'FakeDword' | Should -BeNullOrEmpty
            Get-Entry "$HkcuCv\Run" 'FakeOrphanFlag' | Should -BeNullOrEmpty
        }

        It 'lists the unnamed default value as (Default)' {
            (Get-Entry "$HkcuCv\Run" '(Default)').ExecutablePath | Should -Be 'C:\Fake\default.exe'
        }

        It 'treats RunOnce and PolicyRun entries as enabled, with no flag key' {
            foreach ($entry in @((Get-Entry "$HkcuCv\RunOnce" 'FakeOnce'), (Get-Entry "$HklmCv\Policies\Explorer\Run" 'FakePolicy'))) {
                $entry.IsEnabled | Should -BeTrue
                $entry.StartupApprovedPath | Should -BeNullOrEmpty
            }
        }

        It 'resolves a shortcut to its target and arguments' {
            $entry = Get-Entry $UserFolder 'FakeChat.lnk'
            $entry.ExecutablePath | Should -Be 'C:\Program Files\FakeChat\chat.exe'
            $entry.Arguments | Should -Be '--min'
            $entry.Command | Should -Be '"C:\Program Files\FakeChat\chat.exe" --min'
            $entry.IsQuoted | Should -BeNullOrEmpty
        }

        It 'expands variables in a shortcut target' {
            $entry = Get-Entry $MachineFolder 'FakeAll.lnk'
            $entry.ExecutablePath | Should -Be 'C:\FakeRoot\FakeAll\all.exe'
            $entry.Arguments | Should -BeNullOrEmpty
        }

        It 'reads Startup folder flags from the StartupFolder key' {
            $entry = Get-Entry $UserFolder 'FakeChat.lnk'
            $entry.StartupApprovedPath | Should -Be "$HkcuCv\Explorer\StartupApproved\StartupFolder"
            $entry.IsEnabled | Should -BeFalse
            (Get-Entry $MachineFolder 'FakeAll.lnk').StartupApprovedPath | Should -Be "$HklmCv\Explorer\StartupApproved\StartupFolder"
            (Get-Entry $MachineFolder 'FakeAll.lnk').IsEnabled | Should -BeTrue
        }

        It 'lists a non-shortcut file as running itself' {
            $entry = Get-Entry $MachineFolder 'fakesetup.bat'
            $entry.ExecutablePath | Should -Be "$MachineFolder\fakesetup.bat"
            $entry.Command | Should -Be "$MachineFolder\fakesetup.bat"
        }

        It 'skips desktop.ini' {
            Get-Entry $MachineFolder 'desktop.ini' | Should -BeNullOrEmpty
        }

        It 'still lists a shortcut that cannot be read, or that has no target' {
            foreach ($name in 'Broken.lnk', 'Advertised.lnk') {
                $entry = Get-Entry $UserFolder $name
                $entry.Command | Should -Be "$UserFolder\$name"
                $entry.ExecutablePath | Should -BeNullOrEmpty
            }
        }

        It 'lists each comma-separated Shell and Userinit item separately' {
            $winlogon = @($Result | Where-Object Location -eq 'Winlogon')
            ($winlogon | ForEach-Object { '{0}: {1}' -f $_.Name, $_.ExecutablePath }) | Should -Be @(
                'Shell: explorer.exe'
                'Shell: C:\Fake\evil.exe'
                'Userinit: C:\Windows\system32\userinit.exe'
                'Userinit: C:\Fake\extra.exe'
                'Shell: C:\Fake\usershell.exe'
            )
            $winlogon[0].Source | Should -Be "$HklmNt\Winlogon"
        }

        It 'lists IFEO programs only when they have a Debugger' {
            $entry = Get-Entry "$Ifeo\fakeapp.exe" 'fakeapp.exe'
            $entry.ExecutablePath | Should -Be 'C:\Fake\hijack.exe'
            $entry.Arguments | Should -Be '--wrap'
            Get-Entry "$Ifeo\fakecompat.exe" 'fakecompat.exe' | Should -BeNullOrEmpty
            $entry32 = Get-Entry 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\fake32.exe' 'fake32.exe'
            $entry32.ExecutablePath | Should -Be 'C:\Fake\hijack32.exe'
            $entry32.Is32Bit | Should -BeTrue
        }

        It 'skips non-text values in every location, saying why' {
            Get-Entry "$Ifeo\fakedword.exe" 'fakedword.exe' | Should -BeNullOrEmpty
            foreach ($valueName in 'FakeDword', 'Debugger') {
                Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter {
                    $Message -like "Skipped value '$valueName'*not a text value*"
                }
            }
        }

        It 'has no flag key for Winlogon, IFEO and AppInit entries' {
            $entries = @($Result | Where-Object Location -in 'Winlogon', 'IFEO', 'AppInit')
            $entries.Count | Should -Be 10    # Winlogon 5, IFEO 2, AppInit 3
            $entries | ForEach-Object { $_.StartupApprovedPath | Should -BeNullOrEmpty }
        }

        It 'lists each AppInit DLL, enabled only when LoadAppInit_DLLs is 1' {
            $appInit = @($Result | Where-Object Location -eq 'AppInit')
            ($appInit | ForEach-Object { '{0} {1}' -f $_.ExecutablePath, $_.IsEnabled }) | Should -Be @(
                'C:\Fake\one.dll False'
                'C:\FakeRoot\two.dll False'
                'C:\Fake\wow32.dll True'
            )
        }

        It 'reports a locked key once and carries on' {
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter {
                $Message -like '*Policies\Explorer\Run*Access is denied*'
            }
        }

        It 'reports an unreadable shortcut' {
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter {
                $Message -like '*Broken.lnk*'
            }
        }

        It 'lists only the two Startup folders' {
            Should -Invoke Get-BkFolderFile -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter { $Path -eq $script:MachineFolder }
            Should -Invoke Get-BkFolderFile -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter { $Path -eq $script:UserFolder }
            Should -Invoke Get-BkFolderFile -ModuleName BloatKiller -Scope Context -Times 2 -Exactly
        }

        It 'returns BloatKiller.StartupItem objects with properties in the planned order' {
            $Result[0].PSObject.TypeNames[0] | Should -Be 'BloatKiller.StartupItem'
            $Result[0].PSObject.Properties.Name | Should -Be @(
                'Name', 'Location', 'Scope', 'Is32Bit', 'Source', 'Command',
                'ExecutablePath', 'Arguments', 'IsQuoted', 'IsEnabled', 'DisabledAt',
                'StartupApprovedPath'
            )
        }
    }

    Context 'packaged (Store) apps' {
        BeforeAll {
            $script:Result = @(Invoke-Collector)
            $script:Packaged = @($Result | Where-Object Location -eq 'PackagedApp')
            function Get-PackagedEntry {
                param([string] $Family, [string] $TaskId)
                $script:Packaged | Where-Object Source -eq "$script:PackagedRoot\$Family\$TaskId"
            }
        }

        It 'lists one entry per subkey with a State, skipping other subkeys, locked keys and apps not installed' {
            ($Packaged.Source | Sort-Object) | Should -Be @(
                "$PackagedRoot\Contoso.FakeChat_8fakepub01\FakeChatStartup"
                "$PackagedRoot\Contoso.FakeNotes_8fakepub01\NotesStartup"
                "$PackagedRoot\Fabrikam.FakeSync_9fakepub02\SyncDisabled"
                "$PackagedRoot\Fabrikam.FakeSync_9fakepub02\SyncHugeState"
                "$PackagedRoot\Fabrikam.FakeSync_9fakepub02\SyncOddState"
                "$PackagedRoot\Fabrikam.FakeSync_9fakepub02\SyncPolicyOff"
                "$PackagedRoot\Fabrikam.FakeSync_9fakepub02\SyncPolicyOn"
                "$PackagedRoot\Fabrikam.FakeSync_9fakepub02\SyncTextState"
                "$PackagedRoot\MalformedFamily\Task"
            )
        }

        It 'names and paths <Family>\<TaskId> as <Name>' -ForEach @(
            @{ Family = 'Contoso.FakeChat_8fakepub01'; TaskId = 'FakeChatStartup'; Name = 'Fake Chat'; Path = 'C:\Program Files\WindowsApps\Contoso.FakeChat_1.2.3.0_x64__8fakepub01\bin\FakeChatTray.exe' }
            @{ Family = 'Contoso.FakeNotes_8fakepub01'; TaskId = 'NotesStartup'; Name = 'Fake Notes'; Path = 'C:\Program Files\WindowsApps\Contoso.FakeNotes_4.5.0.0_x64__8fakepub01\app\FakeNotes.exe' }
            @{ Family = 'Fabrikam.FakeSync_9fakepub02'; TaskId = 'SyncDisabled'; Name = 'Fabrikam.FakeSync'; Path = $null }    # manifest missing
            @{ Family = 'MalformedFamily'; TaskId = 'Task'; Name = 'MalformedFamily'; Path = $null }                            # lookup fails
        ) {
            $entry = Get-PackagedEntry $Family $TaskId
            $entry.Name | Should -BeExactly $Name
            $entry.ExecutablePath | Should -Be $Path
        }

        It 'logs why details are missing, once per package' {
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter { $Message -like "Package 'Contoso.Uninstalled_8fakepub01' is not installed*" }
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter { $Message -like "Manifest not found: '*Fabrikam.FakeSync_2.0.0.0_x64__9fakepub02\AppxManifest.xml'*" }
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter { $Message -like "Could not look up package 'MalformedFamily':*blocked by policy*" }
        }

        It 'looks each package up once, however many entries it has' {
            Should -Invoke Get-BkPackage -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter { $FamilyName -eq 'Fabrikam.FakeSync_9fakepub02' }
        }

        It 'maps State <Case> to IsEnabled = <Expected>' -ForEach @(
            @{ Case = '0 Disabled'; Family = 'Fabrikam.FakeSync_9fakepub02'; TaskId = 'SyncDisabled'; Expected = $false }
            @{ Case = '1 DisabledByUser'; Family = 'Contoso.FakeNotes_8fakepub01'; TaskId = 'NotesStartup'; Expected = $false }
            @{ Case = '2 Enabled'; Family = 'Contoso.FakeChat_8fakepub01'; TaskId = 'FakeChatStartup'; Expected = $true }
            @{ Case = '3 DisabledByPolicy'; Family = 'Fabrikam.FakeSync_9fakepub02'; TaskId = 'SyncPolicyOff'; Expected = $false }
            @{ Case = '4 EnabledByPolicy'; Family = 'Fabrikam.FakeSync_9fakepub02'; TaskId = 'SyncPolicyOn'; Expected = $true }
            @{ Case = '7 (not defined)'; Family = 'Fabrikam.FakeSync_9fakepub02'; TaskId = 'SyncOddState'; Expected = $null }
            @{ Case = 'too large for a DWORD'; Family = 'Fabrikam.FakeSync_9fakepub02'; TaskId = 'SyncHugeState'; Expected = $null }
            @{ Case = 'text "2"'; Family = 'Fabrikam.FakeSync_9fakepub02'; TaskId = 'SyncTextState'; Expected = $null }
        ) {
            (Get-PackagedEntry $Family $TaskId).IsEnabled | Should -Be $Expected
        }

        It 'logs each unknown state' {
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times 3 -Exactly -ParameterFilter {
                $Message -like '*SyncOddState*' -or $Message -like '*SyncTextState*' -or $Message -like '*SyncHugeState*'
            }
        }

        It 'logs the locked package and the locked entry' {
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter { $Message -like "*\Contoso.FakeLocked_8fakepub01'*Access is denied*" }
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter { $Message -like "*\SyncLocked'*Access is denied*" }
        }

        It 'is per user, 64-bit view, with no command line or StartupApproved key' {
            $entry = Get-PackagedEntry 'Contoso.FakeChat_8fakepub01' 'FakeChatStartup'
            $entry.Scope | Should -Be 'User'
            $entry.Is32Bit | Should -BeExactly $false
            $null -eq $entry.Command | Should -BeTrue
            $entry.Arguments | Should -BeNullOrEmpty
            $entry.IsQuoted | Should -BeNullOrEmpty    # quoting doesn't apply: there is no command line
            $entry.DisabledAt | Should -BeNullOrEmpty
            $entry.StartupApprovedPath | Should -BeNullOrEmpty
        }
    }

    Context 'packaged app: <Case>' -ForEach @(
        @{ Case = 'display name cannot be resolved'; Family = 'Contoso.FakeNotes_8fakepub01'; TaskId = 'NotesStartup'; Name = 'Contoso.FakeNotes'; HasPath = $true; Log = 'Could not resolve display name*'; LogCount = 2
            Setup = { Mock -CommandName Resolve-BkIndirectString -ModuleName BloatKiller -MockWith { $null } } }
        @{ Case = 'resolving throws'; Family = 'Contoso.FakeNotes_8fakepub01'; TaskId = 'NotesStartup'; Name = 'Contoso.FakeNotes'; HasPath = $true; Log = 'Could not resolve display name*blocked*'; LogCount = 2
            Setup = { Mock -CommandName Resolve-BkIndirectString -ModuleName BloatKiller -MockWith { throw 'Add-Type is blocked by policy.' } } }
        @{ Case = 'manifest is not valid XML'; Family = 'Contoso.FakeChat_8fakepub01'; TaskId = 'FakeChatStartup'; Name = 'Contoso.FakeChat'; HasPath = $false; Log = "Manifest '*Contoso.FakeChat_1.2.3.0_x64__8fakepub01\AppxManifest.xml' could not be parsed*"; LogCount = 1
            Setup = { Mock -CommandName Get-BkFileText -ModuleName BloatKiller -MockWith { '<Package><Applications>' } } }
        @{ Case = 'manifest unreadable'; Family = 'Contoso.FakeChat_8fakepub01'; TaskId = 'FakeChatStartup'; Name = 'Contoso.FakeChat'; HasPath = $false; Log = "Could not read manifest '*Contoso.FakeChat_1.2.3.0_x64__8fakepub01\AppxManifest.xml'*Access is denied*"; LogCount = 1
            Setup = { Mock -CommandName Get-BkFileText -ModuleName BloatKiller -MockWith { throw [System.UnauthorizedAccessException]::new('Access is denied.') } } }
        @{ Case = 'manifest is empty'; Family = 'Contoso.FakeChat_8fakepub01'; TaskId = 'FakeChatStartup'; Name = 'Contoso.FakeChat'; HasPath = $false; Log = "Manifest is empty: '*Contoso.FakeChat_1.2.3.0_x64__8fakepub01\AppxManifest.xml'"; LogCount = 1
            Setup = { Mock -CommandName Get-BkFileText -ModuleName BloatKiller -MockWith { '' } } }
        @{ Case = 'sparse package'; Family = 'Contoso.FakeChat_8fakepub01'; TaskId = 'FakeChatStartup'; Name = 'Fake Chat'; HasPath = $false; Log = "Startup task 'FakeChatStartup' runs from outside its package*"; LogCount = 1
            Setup = { Mock -CommandName Get-BkFileText -ModuleName BloatKiller -MockWith { $script:ManifestText['Sparse'] } } }
        @{ Case = 'task not declared in the manifest'; Family = 'Contoso.FakeChat_8fakepub01'; TaskId = 'FakeChatStartup'; Name = 'Contoso.FakeChat'; HasPath = $false; Log = "Startup task 'FakeChatStartup' is not declared in manifest*"; LogCount = 1
            Setup = { Mock -CommandName Get-BkFileText -ModuleName BloatKiller -MockWith { $script:ManifestText['Notes'] } } }
    ) {
        BeforeAll {
            & $Setup
            $script:Entry = @(Invoke-Collector) | Where-Object Source -eq "$script:PackagedRoot\$Family\$TaskId"
        }

        It 'keeps the entry, named <Name>' {
            $Entry.Name | Should -BeExactly $Name
            [bool]$Entry.ExecutablePath | Should -Be $HasPath
        }

        It 'logs why' {
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times $LogCount -Exactly -ParameterFilter { $Message -like $Log }
        }
    }
    Context 'no packaged-app key' {
        It 'lists no packaged entries and logs nothing about it' {
            Mock -CommandName Get-BkRegistryKey -ModuleName BloatKiller -MockWith {
                if ($Path -like '*\AppModel\SystemAppData*') {
                    return $null
                }
                $script:RegistryByPath[$Path]
            }
            $result = @(Invoke-Collector)
            @($result | Where-Object Location -eq 'PackagedApp').Count | Should -Be 0
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Times 0 -Exactly -ParameterFilter { $Message -like '*SystemAppData*' }
        }
    }

    Context 'registry reads' {
        # These two check calls rather than output on purpose: they prove the
        # collector reads only the planned locations (read-only, fixed scope).
        It 'reads exactly the expected registry keys' {
            $expected = @(
                "$HklmCv\Run", "$HklmCv\Explorer\StartupApproved\Run"
                'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run', "$HklmCv\Explorer\StartupApproved\Run32"
                "$HkcuCv\Run", "$HkcuCv\Explorer\StartupApproved\Run"
                "$HklmCv\RunOnce", 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\RunOnce', "$HkcuCv\RunOnce"
                "$HklmCv\Policies\Explorer\Run", "$HkcuCv\Policies\Explorer\Run"
                "$HklmCv\Explorer\StartupApproved\StartupFolder", "$HkcuCv\Explorer\StartupApproved\StartupFolder"
                "$HklmNt\Winlogon", 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Winlogon'
                $Ifeo, "$Ifeo\fakeapp.exe", "$Ifeo\fakecompat.exe", "$Ifeo\fakedword.exe"
                'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Image File Execution Options'
                'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\fake32.exe'
                "$HklmNt\Windows", 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Windows'
                $PackagedRoot
                foreach ($family in 'Contoso.FakeChat_8fakepub01', 'Contoso.FakeNotes_8fakepub01', 'Fabrikam.FakeSync_9fakepub02', 'Contoso.FakeLocked_8fakepub01', 'Contoso.NoStartup_8fakepub01', 'Contoso.Uninstalled_8fakepub01', 'MalformedFamily') { "$PackagedRoot\$family" }
                "$PackagedRoot\Contoso.FakeChat_8fakepub01\FakeChatStartup", "$PackagedRoot\Contoso.FakeChat_8fakepub01\Schemas", "$PackagedRoot\Contoso.FakeNotes_8fakepub01\NotesStartup"
                foreach ($entry in 'SyncDisabled', 'SyncHugeState', 'SyncPolicyOff', 'SyncPolicyOn', 'SyncOddState', 'SyncTextState', 'SyncLocked') { "$PackagedRoot\Fabrikam.FakeSync_9fakepub02\$entry" }
                "$PackagedRoot\Contoso.NoStartup_8fakepub01\PersistedStorageItemTable", "$PackagedRoot\Contoso.Uninstalled_8fakepub01\UninstalledStartup", "$PackagedRoot\MalformedFamily\Task"
            )
            $script:ReadPaths = [System.Collections.Generic.List[string]]::new()
            Mock -CommandName Get-BkRegistryKey -ModuleName BloatKiller -MockWith {
                $script:ReadPaths.Add($Path)
                $script:RegistryByPath[$Path]
            }
            $script:Result = @(Invoke-Collector)
            ($ReadPaths | Sort-Object) | Should -Be ($expected | Sort-Object)
        }
    }

    Context 'StartupApproved key unreadable' {
        BeforeAll {
            Mock -CommandName Get-BkRegistryKey -ModuleName BloatKiller -MockWith {
                if ($Path -eq 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run') {
                    throw [System.UnauthorizedAccessException]::new('Access is denied.')
                }
                $script:RegistryByPath[$Path]
            }
            $script:Result = @(Invoke-Collector)
        }

        It 'reports the enabled state as unknown, not enabled' {
            $entry = Get-Entry "$HklmCv\Run" 'FakeUpdater'
            $entry | Should -Not -BeNullOrEmpty
            $entry.IsEnabled | Should -BeNullOrEmpty
        }

        It 'says why in a verbose message' {
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter {
                $Message -like '*StartupApproved\Run*enabled state unknown*'
            }
        }

        It 'still reads other flags' {
            (Get-Entry "$HkcuCv\Run" 'FakeVendorTray').IsEnabled | Should -BeFalse
        }
    }

    Context 'Windows Script Host blocked' {
        BeforeAll {
            Mock -CommandName Get-BkShortcut -ModuleName BloatKiller -MockWith { throw 'Blocked by policy.' }
            $script:Result = @(Invoke-Collector)
        }

        It 'still lists every shortcut' {
            @($Result | Where-Object Name -like '*.lnk').Count | Should -Be 4
        }

        It 'logs the failure once per folder, not once per shortcut' {
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times 2 -Exactly -ParameterFilter {
                $Message -like 'Could not read shortcut*'
            }
        }
    }

    Context '<Variable> not set' -ForEach @(
        @{ Variable = 'APPDATA'; Value = 'C:\FakeAppData'; Skipped = 'User'; Kept = 'Machine'; KeptCount = 2 }
        @{ Variable = 'ProgramData'; Value = 'C:\FakeProgramData'; Skipped = 'Machine'; Kept = 'User'; KeptCount = 3 }
    ) {
        BeforeAll {
            Remove-Item -Path "Env:\$Variable"
            $script:Result = @(Invoke-Collector)
        }

        AfterAll {
            Set-Item -Path "Env:\$Variable" -Value $Value
        }

        It 'skips that Startup folder and still lists the other' {
            @($Result | Where-Object { $_.Location -eq 'StartupFolder' -and $_.Scope -eq $Skipped }).Count | Should -Be 0
            @($Result | Where-Object { $_.Location -eq 'StartupFolder' -and $_.Scope -eq $Kept }).Count | Should -Be $KeptCount
        }
    }

    Context 'LoadAppInit_DLLs not a number' {
        BeforeAll {
            Mock -CommandName Get-BkRegistryKey -ModuleName BloatKiller -MockWith {
                if ($Path -eq 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Windows') {
                    return [pscustomobject]@{ Path = $Path; Values = @{ AppInit_DLLs = 'C:\Fake\one.dll'; LoadAppInit_DLLs = 'yes' }; SubKeyNames = @() }
                }
                $script:RegistryByPath[$Path]
            }
            $script:Result = @(Invoke-Collector)
        }

        It 'treats it as off and carries on' {
            $entry = Get-Entry 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Windows' 'AppInit_DLLs'
            $entry.ExecutablePath | Should -Be 'C:\Fake\one.dll'
            $entry.IsEnabled | Should -BeFalse
            @($Result | Where-Object Location -eq 'AppInit').Count | Should -Be 2
        }
    }
}
