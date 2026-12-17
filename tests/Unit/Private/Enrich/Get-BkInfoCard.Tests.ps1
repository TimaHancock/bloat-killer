<#
    Tests for Get-BkInfoCard, on a made-up scan. The live adapters and
    enrichers (file info, owner, network, task run info) are faked; disk and
    registry access is faked to throw, so nothing on this computer is read.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Shared\New-BkFakeScanItem.ps1')

    $script:App = 'C:\Program Files\FakeVendor\fakeapp.exe'
    $startTime = [datetime]'2026-12-17 08:00'
    function New-Proc([int] $Id, [int] $ParentId, [string] $Path) {
        New-BkFakeScanItem 'BloatKiller.Process' @{
            ProcessId = $Id; ParentProcessId = $ParentId; Name = if ($Path) { ($Path -split '\\')[-1] } else { 'Fake' }
            Path = $Path; CommandLine = $null; StartTime = $startTime
        }
    }
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Shared\New-BkFakeTask.ps1')

    function New-FakeScan([bool] $IsElevated = $true, [string[]] $Categories = @('Process', 'Service', 'Startup', 'ScheduledTask'), [object[]] $Errors = @()) {
        [pscustomobject]@{
            PSTypeName     = 'BloatKiller.ScanResult'
            IsElevated     = $IsElevated
            Categories     = $Categories
            Errors         = $Errors
            Processes      = @(
                New-Proc 700 4 'C:\Windows\System32\services.exe'
                New-Proc 900 700 'C:\Windows\System32\svchost.exe'
                New-Proc 1001 700 $script:App
                New-Proc 1002 1001 $script:App
                New-Proc 1100 700 'C:\Windows\System32\rundll32.exe'
                New-Proc 1200 700 $null
            )
            Services       = @(
                New-BkFakeScanItem 'BloatKiller.Service' @{ Name = 'FakeAppService'; ProcessId = 1001; ExecutablePath = $script:App; ServiceDll = $null }
                New-BkFakeScanItem 'BloatKiller.Service' @{ Name = 'FakeShared'; ProcessId = 900; ExecutablePath = 'C:\Windows\System32\svchost.exe'; ServiceDll = 'C:\Windows\System32\fakeshared.dll' }
                New-BkFakeScanItem 'BloatKiller.Service' @{ Name = 'FakeShared2'; ProcessId = 900; ExecutablePath = 'C:\Windows\System32\svchost.exe'; ServiceDll = 'C:\Windows\System32\fakeshared2.dll' }
                New-BkFakeScanItem 'BloatKiller.Service' @{ Name = 'FakeStopped'; ProcessId = $null; ExecutablePath = 'C:\Program Files\FakeVendor\stopped.exe'; ServiceDll = $null }
            )
            StartupItems   = @(
                New-BkFakeScanItem 'BloatKiller.StartupItem' @{ Name = 'FakeAppTray'; ExecutablePath = $script:App }
                New-BkFakeScanItem 'BloatKiller.StartupItem' @{ Name = 'FakeRundll'; ExecutablePath = 'C:\Windows\System32\rundll32.exe' }
            )
            ScheduledTasks = @(New-BkFakeTask 'FakeUpdate' @($script:App))
        }
    }
    $script:Programs = @([pscustomobject]@{
            PSTypeName = 'BloatKiller.InstalledProgram'; Name = 'Fake App'; Publisher = 'FakeVendor'; Version = '1.0'; InstallDate = $null
            InstallLocation = 'C:\Program Files\FakeVendor'; DisplayIcon = $null; UninstallString = $null; Scope = 'Machine'
            Is32Bit = $false; IsMsi = $false; IsHidden = $false; Source = 'HKLM:\FAKE'
        })

    function Invoke-Card($Item, $Scan) {
        InModuleScope BloatKiller -Parameters @{ Item = $Item; Scan = $Scan; Programs = $script:Programs } {
            param($Item, $Scan, $Programs) Get-BkInfoCard -Item $Item -Scan $Scan -Program $Programs
        }
    }
    function Get-Ids($Card) { @($Card.Processes | ForEach-Object { $_.Process.ProcessId }) }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkInfoCard' {
    BeforeEach {
        Mock -CommandName Get-BkFileItem -ModuleName BloatKiller -MockWith { throw 'Test touched the disk' }
        Mock -CommandName Read-BkRegistryKey -ModuleName BloatKiller -MockWith { throw 'Test read the registry' }
        Mock -CommandName Get-BkFileInfo -ModuleName BloatKiller -MockWith {
            [pscustomobject]@{ PSTypeName = 'BloatKiller.FileInfo'; Path = $Path; Company = 'FakeVendor' }
        }
        # The live check finds each process still there, started when the scan saw it.
        Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith { [pscustomobject]@{ CreationDate = [datetime]'2026-12-17 08:00' } }
        Mock -CommandName Get-BkProcessOwner -ModuleName BloatKiller -MockWith { 'FAKEDOM\FakeUser' }
        Mock -CommandName Get-BkNetworkActivity -ModuleName BloatKiller -MockWith {
            [pscustomobject]@{ PSTypeName = 'BloatKiller.NetworkActivity'; Listening = @(); Connections = @() }
        }
        Mock -CommandName Get-BkScheduledTaskRunInfo -ModuleName BloatKiller -MockWith {
            [pscustomobject]@{ PSTypeName = 'BloatKiller.TaskRunInfo'; LastRunTime = [datetime]'2026-12-16'; LastResult = 0 }
        }
    }

    Context 'a running program' {
        BeforeAll {
            $script:Scan = New-FakeScan
        }

        It 'fills every section for a process' {
            $card = Invoke-Card $Scan.Processes[2] $Scan
            $card.PSObject.TypeNames | Should -Contain 'BloatKiller.InfoCard'
            $card.Kind | Should -BeExactly 'Process'
            $card.Name | Should -BeExactly 'fakeapp.exe'
            $card.File.Path | Should -BeExactly $App
            $card.Origin.Name | Should -BeExactly 'Fake App'
            @($card.StartMethods.Services | ForEach-Object Name) | Should -Be @('FakeAppService')
            @($card.TaskRuns | ForEach-Object Task) | Should -Be @('\FakeVendor\FakeUpdate')
            $card.TaskRuns[0].RunInfo.LastResult | Should -Be 0
            $card.KnowledgeBase | Should -BeExactly 'Not assessed yet (Phase 3)'
            $card.Verdict | Should -BeExactly 'Not assessed yet (Phase 3)'
            Should -Invoke Get-BkFileInfo -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $Path -eq $App }
            Should -Invoke Get-BkScheduledTaskRunInfo -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $TaskPath -eq '\FakeVendor\' -and $TaskName -eq 'FakeUpdate' }
        }

        It 'lists the process and every other copy of its program, each once, with lineage, owner and network' {
            $card = Invoke-Card $Scan.Processes[3] $Scan
            Get-Ids $card | Should -Be @(1002, 1001)
            $copy = $card.Processes[0]
            $copy.PSObject.TypeNames | Should -Contain 'BloatKiller.RunningProcess'
            @($copy.Lineage.Ancestors | ForEach-Object ProcessId) | Should -Be @(700, 1001)
            $copy.Owner | Should -BeExactly 'FAKEDOM\FakeUser'
            $copy.Network.PSObject.TypeNames | Should -Contain 'BloatKiller.NetworkActivity'
            Should -Invoke Get-BkProcessOwner -ModuleName BloatKiller -Times 2 -Exactly
            Should -Invoke Get-BkNetworkActivity -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $ProcessId -eq 1001 }
        }

        It 'finds a startup entry''s and a task''s running copies by its program' -ForEach @(
            @{ Which = 'StartupItems' }
            @{ Which = 'ScheduledTasks' }
        ) {
            $card = Invoke-Card $Scan.$Which[0] $Scan
            Get-Ids $card | Should -Be @(1001, 1002)
        }
    }

    Context 'services' {
        BeforeAll {
            $script:Scan = New-FakeScan
        }

        It 'a service in a shared svchost: its DLL is the file, its svchost the running copy, with its neighbours' {
            $card = Invoke-Card $Scan.Services[1] $Scan
            $card.File.Path | Should -BeExactly 'C:\Windows\System32\fakeshared.dll'
            Get-Ids $card | Should -Be @(900)
            @($card.Processes[0].HostedServices | ForEach-Object Name) | Should -Be @('FakeShared', 'FakeShared2')
            $card.Origin | Should -BeNullOrEmpty
        }

        It 'a stopped service has no running copy' {
            $card = Invoke-Card $Scan.Services[3] $Scan
            $card.Processes.Count | Should -Be 0
            Should -Invoke Get-BkProcessOwner -ModuleName BloatKiller -Times 0 -Exactly
        }
    }

    Context 'host programs and missing files' {
        BeforeAll {
            $script:Scan = New-FakeScan
        }

        It 'a startup entry through rundll32 finds no running copies and says why' {
            $card = Invoke-Card $Scan.StartupItems[1] $Scan
            $card.Processes.Count | Should -Be 0
            $card.StartMethods.ViaHostProgram | Should -BeTrue
            # rundll32's own signature would describe Windows, not what it runs.
            $card.File | Should -BeNullOrEmpty
            $card.Origin | Should -BeNullOrEmpty
            Should -Invoke Get-BkFileInfo -ModuleName BloatKiller -Times 0 -Exactly
            ($card.Notes -join ' ') | Should -Match 'host program'
        }

        It 'describes a task''s own program, not the host it runs first' {
            $task = New-BkFakeTask 'FakeMixed' @('C:\Windows\System32\cmd.exe', $App)

            $card = Invoke-Card $task $Scan
            $card.File.Path | Should -BeExactly $App
            Get-Ids $card | Should -Be @(1001, 1002)
        }

        It 'a process with no path has no file or origin, and is still described' {
            $card = Invoke-Card $Scan.Processes[5] $Scan
            $card.File | Should -BeNullOrEmpty
            $card.Origin | Should -BeNullOrEmpty
            Get-Ids $card | Should -Be @(1200)
            Should -Invoke Get-BkFileInfo -ModuleName BloatKiller -Times 0 -Exactly
        }
    }

    Context 'parts that fail' {
        BeforeAll {
            $script:Scan = New-FakeScan
        }

        It 'records an owner Windows won''t give and a network error, and fills the rest' {
            Mock -CommandName Get-BkProcessOwner -ModuleName BloatKiller -MockWith { throw 'Fake: access denied' }
            Mock -CommandName Get-BkNetworkActivity -ModuleName BloatKiller -MockWith { throw 'Fake: network query failed' }
            $card = Invoke-Card $Scan.Services[0] $Scan
            $copy = $card.Processes[0]
            $copy.Owner | Should -BeNullOrEmpty
            $copy.OwnerError | Should -BeExactly 'Fake: access denied'
            $copy.Network | Should -BeNullOrEmpty
            $copy.NetworkError | Should -BeExactly 'Fake: network query failed'
            $copy.Lineage | Should -Not -BeNullOrEmpty
            $card.File.Path | Should -BeExactly $App
        }

        It 'says a process has exited when Windows no longer knows it' {
            Mock -CommandName Get-BkProcessOwner -ModuleName BloatKiller -MockWith { $null }
            (Invoke-Card $Scan.Services[0] $Scan).Processes[0].OwnerError | Should -Match 'exited'
        }

        It 'records a task run that fails, and a task deleted since the scan' {
            Mock -CommandName Get-BkScheduledTaskRunInfo -ModuleName BloatKiller -MockWith { throw 'Fake: task access denied' }
            (Invoke-Card $Scan.ScheduledTasks[0] $Scan).TaskRuns[0].Error | Should -BeExactly 'Fake: task access denied'
            Mock -CommandName Get-BkScheduledTaskRunInfo -ModuleName BloatKiller -MockWith { $null }
            $run = (Invoke-Card $Scan.ScheduledTasks[0] $Scan).TaskRuns[0]
            $run.RunInfo | Should -BeNullOrEmpty
            $run.Error | Should -Match 'gone'
        }
    }

    Context 'process IDs checked before asking Windows' {
        BeforeAll {
            $script:Scan = New-FakeScan
        }

        It 'checks the scanned process by its ID' {
            $null = Invoke-Card $Scan.Services[0] $Scan
            Should -Invoke Get-BkCimInstance -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $ClassName -eq 'Win32_Process' -and $Filter -eq 'ProcessId = 1001' }
        }

        It '<Case>: no owner or network asked, the reason given' -ForEach @(
            @{ Case = 'exited'; Live = 'none'; Expected = 'exited since the scan.' }
            @{ Case = 'ID reused'; Live = 'later'; Expected = '*another process*' }
            @{ Case = 'check failed'; Live = 'error'; Expected = 'Could not check*Fake: CIM failed' }
        ) {
            $script:LiveCase = $Live
            Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith {
                switch ($script:LiveCase) {
                    'none' { $null }
                    'later' { [pscustomobject]@{ CreationDate = [datetime]'2026-12-17 09:00' } }
                    'error' { throw 'Fake: CIM failed' }
                }
            }
            $copy = (Invoke-Card $Scan.Services[0] $Scan).Processes[0]
            $copy.OwnerError | Should -BeLike "*$Expected"
            $copy.NetworkError | Should -BeLike "*$Expected"
            $copy.Owner | Should -BeNullOrEmpty
            $copy.Network | Should -BeNullOrEmpty
            $copy.Lineage | Should -Not -BeNullOrEmpty
            Should -Invoke Get-BkProcessOwner -ModuleName BloatKiller -Times 0 -Exactly
            Should -Invoke Get-BkNetworkActivity -ModuleName BloatKiller -Times 0 -Exactly
        }

        It 'trusts the ID when either start time is unknown' {
            Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith { [pscustomobject]@{ CreationDate = $null } }
            (Invoke-Card $Scan.Services[0] $Scan).Processes[0].Owner | Should -BeExactly 'FAKEDOM\FakeUser'
        }
    }

    Context 'notes' {
        It 'always says WMI isn''t checked, and says when not run as administrator' {
            $scan = New-FakeScan -IsElevated $false
            $notes = (Invoke-Card $scan.Processes[2] $scan).Notes
            ($notes -join ' ') | Should -Match 'WMI'
            ($notes -join ' ') | Should -Match 'administrator'
            $elevated = New-FakeScan
            ((Invoke-Card $elevated.Processes[2] $elevated).Notes -join ' ') | Should -Not -Match 'administrator|has no'
        }

        It 'names the categories the scan lacks or that failed' {
            $scan = New-FakeScan -Categories @('Process', 'Service', 'ScheduledTask') -Errors @([pscustomobject]@{ Category = 'ScheduledTask'; Message = 'Fake failure' })
            ((Invoke-Card $scan.Processes[2] $scan).Notes -join ' ') | Should -Match 'The scan has no Startup, ScheduledTask'
        }
    }
}
