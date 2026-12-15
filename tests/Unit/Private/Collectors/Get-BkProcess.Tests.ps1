<#
    Tests for the Get-BkProcess collector.

    Nothing here reads real processes. Every system touch-point is mocked:
      Get-BkCimInstance    -> returns the made-up snapshots in tests\Fixtures
      Get-BkProcessorCount -> 2
      Get-Date             -> a fake clock ($script:Clock)
      Start-Sleep          -> advances the fake clock instead of waiting

    Worked example (FakeVendorUpdater.exe, PID 4812):
      CPU time 71.5 s before, 72.0 s after  -> +0.5 s over 1 s on 2 processors = 25 %
      Started 09:00:01, "now" is 10:00:01   -> uptime 1 h
      72 s / 3600 s / 2 processors          -> 1 % average
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    # Load a made-up snapshot and shape it like real CIM output (CreationDate as [datetime]).
    function Import-ProcessFixture {
        param([string] $FileName)
        $path = Join-Path -Path $PSScriptRoot -ChildPath "..\..\..\Fixtures\$FileName"
        $items = Get-Content -Path $path -Raw | ConvertFrom-Json
        foreach ($item in $items) {
            if ($null -ne $item.CreationDate) {
                $item.CreationDate = [datetime]$item.CreationDate
            }
            $item
        }
    }

    $script:Before = @(Import-ProcessFixture -FileName 'Win32_Process.before.json')
    $script:After = @(Import-ProcessFixture -FileName 'Win32_Process.after.json')
    $script:StartClock = [datetime]'2026-12-15T10:00:00'

    # Runs the collector against queued snapshots and a fake clock.
    #   -SleepAdvance: how far the fake clock moves while "sleeping".
    function Invoke-TestCollector {
        param(
            [object[]] $Snapshots,
            [int] $SampleSeconds = 1,
            [int] $SleepAdvance = 1
        )
        $script:Clock = $script:StartClock
        $script:SleepAdvance = $SleepAdvance
        $script:Queue = New-Object -TypeName System.Collections.Queue
        foreach ($snapshot in $Snapshots) {
            $script:Queue.Enqueue($snapshot)
        }
        InModuleScope BloatKiller -Parameters @{ Seconds = $SampleSeconds } {
            param($Seconds)
            Get-BkProcess -SampleSeconds $Seconds
        }
    }

    $script:ExpectedProperties = 'ProcessId,ParentProcessId,Name,ExecutablePath,CommandLine,CreationDate,SessionId,KernelModeTime,UserModeTime,WorkingSetSize,PrivatePageCount,HandleCount,ThreadCount'
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkProcess' {

    BeforeAll {
        Mock -CommandName Get-BkProcessorCount -ModuleName BloatKiller -MockWith { 2 }
        Mock -CommandName Get-Date -ModuleName BloatKiller -MockWith { $script:Clock }
        Mock -CommandName Start-Sleep -ModuleName BloatKiller -MockWith {
            $script:Clock = $script:Clock.AddSeconds($script:SleepAdvance)
        }
        # Each call returns the next queued snapshot (first "before", then "after").
        Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith { $script:Queue.Dequeue() }
    }

    Context 'default sampling (two snapshots, 1 second apart)' {
        BeforeAll {
            $script:Result = @(Invoke-TestCollector -Snapshots $Before, $After)
            $script:Updater = $Result | Where-Object { $_.ProcessId -eq 4812 }
        }

        It 'returns one object per process in the second snapshot, minus PID 0' {
            $Result.Count | Should -Be 12
        }

        It 'excludes PID 0 (System Idle Process)' {
            $Result.ProcessId | Should -Not -Contain 0
        }

        It 'drops a process that exited between the snapshots' {
            $Result.Name | Should -Not -Contain 'FakeExiting.exe'
        }

        It 'maps identity fields' {
            $Updater.ParentProcessId | Should -Be 3000
            $Updater.Name | Should -Be 'FakeVendorUpdater.exe'
            $Updater.Path | Should -Be 'C:\Program Files\FakeVendor\FakeVendorUpdater.exe'
            $Updater.CommandLine | Should -Be '"C:\Program Files\FakeVendor\FakeVendorUpdater.exe" /background'
            $Updater.SessionId | Should -Be 1
        }

        It 'maps start time and uptime' {
            $Updater.StartTime | Should -Be ([datetime]'2026-12-15T09:00:01')
            $Updater.Uptime | Should -Be ([timespan]::FromHours(1))
        }

        It 'converts CPU time from 100-ns units to seconds' {
            $Updater.CpuSeconds | Should -Be 72.0
        }

        It 'computes current CPU % from the two snapshots (0.5 s / (1 s x 2) = 25 %)' {
            $Updater.CpuPercent | Should -Be 25.0
        }

        It 'computes CPU % for other processes (System 10 %, idle svchost 0 %)' {
            ($Result | Where-Object { $_.ProcessId -eq 4 }).CpuPercent | Should -Be 10.0
            ($Result | Where-Object { $_.ProcessId -eq 1000 }).CpuPercent | Should -Be 0.0
        }

        It 'computes average CPU % since start (72 s / 3600 s / 2 = 1 %)' {
            $Updater.CpuAveragePercent | Should -Be 1.0
        }

        It 'converts memory from bytes to MB' {
            $Updater.WorkingSetMB | Should -Be 100.0
            $Updater.PrivateMB | Should -Be 50.0
        }

        It 'maps handle and thread counts' {
            $Updater.HandleCount | Should -Be 412
            $Updater.ThreadCount | Should -Be 18
        }

        It 'counts live children' {
            $Updater.ChildCount | Should -Be 2
        }

        It 'leaves CpuPercent empty for a process that started during the interval' {
            ($Result | Where-Object { $_.Name -eq 'FakeNewcomer.exe' }).CpuPercent | Should -BeNullOrEmpty
        }

        It 'does not compare a reused PID with the old process' {
            $newTenant = $Result | Where-Object { $_.ProcessId -eq 5500 }
            $newTenant.Name | Should -Be 'FakeNewTenant.exe'
            $newTenant.CpuPercent | Should -BeNullOrEmpty
        }

        It 'does not count an older orphan as a child of the process that reused its parent PID' {
            ($Result | Where-Object { $_.ProcessId -eq 5500 }).ChildCount | Should -Be 0
        }

        It 'lists an access-denied process with empty Path and CommandLine' {
            $protected = $Result | Where-Object { $_.ProcessId -eq 5200 }
            $protected | Should -Not -BeNullOrEmpty
            $protected.Path | Should -BeNullOrEmpty
            $protected.CommandLine | Should -BeNullOrEmpty
        }

        It 'queries Win32_Process twice, asking only for the properties it uses' {
            Should -Invoke -CommandName Get-BkCimInstance -ModuleName BloatKiller -Times 2 -Exactly -Scope Context -ParameterFilter {
                $ClassName -eq 'Win32_Process' -and ($Property -join ',') -eq $script:ExpectedProperties
            }
        }

        It 'waits once, for 1 second' {
            Should -Invoke -CommandName Start-Sleep -ModuleName BloatKiller -Times 1 -Exactly -Scope Context -ParameterFilter {
                $Seconds -eq 1
            }
        }

        It 'tags every object as BloatKiller.Process' {
            $Result | ForEach-Object { $_.PSObject.TypeNames[0] | Should -Be 'BloatKiller.Process' }
        }

        It 'has exactly the documented properties, in order' {
            $Updater.PSObject.Properties.Name | Should -Be @(
                'ProcessId', 'ParentProcessId', 'Name', 'Path', 'CommandLine', 'SessionId',
                'StartTime', 'Uptime', 'CpuSeconds', 'CpuPercent', 'CpuAveragePercent',
                'WorkingSetMB', 'PrivateMB', 'HandleCount', 'ThreadCount', 'ChildCount'
            )
        }
    }

    Context 'when the snapshots take longer than the requested interval' {
        BeforeAll {
            # The fake clock moves 2 s during a 1 s sleep (slow queries).
            $script:Result = @(Invoke-TestCollector -Snapshots $Before, $After -SleepAdvance 2)
        }

        It 'uses the measured interval (0.5 s / (2 s x 2) = 12.5 %)' {
            ($Result | Where-Object { $_.ProcessId -eq 4812 }).CpuPercent | Should -Be 12.5
        }
    }

    Context 'when the clock does not move forward' {
        BeforeAll {
            $script:Result = @(Invoke-TestCollector -Snapshots $Before, $After -SleepAdvance 0)
        }

        It 'falls back to the requested interval instead of dividing by zero' {
            ($Result | Where-Object { $_.ProcessId -eq 4812 }).CpuPercent | Should -Be 25.0
        }
    }

    Context 'when CPU time goes backwards (should never happen; defensive check)' {
        BeforeAll {
            # Swap the snapshots: every process now has less CPU time in the second one.
            $script:Result = @(Invoke-TestCollector -Snapshots $After, $Before)
        }

        It 'leaves CpuPercent empty instead of reporting a negative value' {
            ($Result | Where-Object { $_.ProcessId -eq 4812 }).CpuPercent | Should -BeNullOrEmpty
        }

        It 'still reports 0 % for a process whose CPU time did not change' {
            ($Result | Where-Object { $_.ProcessId -eq 1000 }).CpuPercent | Should -Be 0.0
        }
    }

    Context '-SampleSeconds 0 (single snapshot)' {
        BeforeAll {
            $script:Result = @(Invoke-TestCollector -Snapshots (, $After) -SampleSeconds 0)
        }

        It 'queries Win32_Process once' {
            Should -Invoke -CommandName Get-BkCimInstance -ModuleName BloatKiller -Times 1 -Exactly -Scope Context
        }

        It 'does not wait' {
            Should -Invoke -CommandName Start-Sleep -ModuleName BloatKiller -Times 0 -Exactly -Scope Context
        }

        It 'leaves CpuPercent empty for every process' {
            $Result | ForEach-Object { $_.CpuPercent | Should -BeNullOrEmpty }
        }

        It 'still computes average CPU %' {
            ($Result | Where-Object { $_.ProcessId -eq 4812 }).CpuAveragePercent | Should -Be 1.0
        }
    }

    Context 'when the CIM query fails' {
        BeforeAll {
            Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith { throw 'Access is denied.' }
        }

        It 'throws a clear error' {
            { InModuleScope BloatKiller { Get-BkProcess } } |
                Should -Throw -ExpectedMessage '*Could not query Win32_Process: Access is denied.*'
        }
    }
}
