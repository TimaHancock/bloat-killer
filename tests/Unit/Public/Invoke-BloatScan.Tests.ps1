<#
    Tests for Invoke-BloatScan.

    Nothing here scans the machine: the four collectors, the elevation and
    32-bit checks, Get-Date and Write-Progress are all faked. One test lets the
    real scheduled-task collector run on a single made-up task to show that
    -Verbose reaches the collectors.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function New-FakeItem {
        param([string] $TypeName, [string] $Name)
        [pscustomobject]@{ PSTypeName = $TypeName; Name = $Name }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Invoke-BloatScan' {

    BeforeAll {
        $script:SavedComputerName = $env:COMPUTERNAME
        $env:COMPUTERNAME = 'FAKEPC'
    }

    AfterAll {
        $env:COMPUTERNAME = $script:SavedComputerName
    }

    BeforeEach {
        # The clock: the first Get-Date is the start, the second the finish, 4.5 s later.
        $script:Clock = @([datetime]'2026-12-01 10:00:00', [datetime]'2026-12-01 10:00:04.5')
        $script:ClockIndex = 0
        Mock -CommandName Get-Date -ModuleName BloatKiller -MockWith {
            $script:Clock[[math]::Min($script:ClockIndex++, 1)]
        }
        Mock -CommandName Test-BkIsWow64 -ModuleName BloatKiller -MockWith { $false }
        Mock -CommandName Test-BkIsElevated -ModuleName BloatKiller -MockWith { $true }
        Mock -CommandName Get-BkProcess -ModuleName BloatKiller -MockWith {
            New-FakeItem 'BloatKiller.Process' 'fakeA.exe'
            New-FakeItem 'BloatKiller.Process' 'fakeB.exe'
        }
        Mock -CommandName Get-BkService -ModuleName BloatKiller -MockWith { New-FakeItem 'BloatKiller.Service' 'FakeSvc' }
        Mock -CommandName Get-BkStartup -ModuleName BloatKiller -MockWith {
            1..3 | ForEach-Object { New-FakeItem 'BloatKiller.StartupItem' "FakeStartup$_" }
        }
        Mock -CommandName Get-BkScheduledTask -ModuleName BloatKiller -MockWith {
            1..2 | ForEach-Object { New-FakeItem 'BloatKiller.ScheduledTask' "FakeTask$_" }
        }
        Mock -CommandName Write-Progress -ModuleName BloatKiller
        Mock -CommandName Write-Warning -ModuleName BloatKiller
    }

    Context 'a full scan' {
        BeforeEach {
            $script:Scan = Invoke-BloatScan
        }

        It 'runs each collector once' {
            foreach ($collector in 'Get-BkProcess', 'Get-BkService', 'Get-BkStartup', 'Get-BkScheduledTask') {
                Should -Invoke $collector -ModuleName BloatKiller -Times 1 -Exactly
            }
        }

        It 'holds what each collector found' {
            $Scan.Processes.Name | Should -Be @('fakeA.exe', 'fakeB.exe')
            $Scan.Services.Name | Should -Be 'FakeSvc'
            $Scan.StartupItems.Count | Should -Be 3
            $Scan.ScheduledTasks.Count | Should -Be 2
        }

        It 'keeps a single item as a list' {
            , $Scan.Services | Should -BeOfType [object[]]
            $Scan.Services.Count | Should -Be 1
        }

        It 'records when it ran, how long it took, where, and as whom' {
            $Scan.StartedAt | Should -Be ([datetime]'2026-12-01 10:00:00')
            $Scan.Duration | Should -Be ([timespan]::FromSeconds(4.5))
            $Scan.ComputerName | Should -Be 'FAKEPC'
            $Scan.IsElevated | Should -BeTrue
        }

        It 'lists all four categories and no errors' {
            $Scan.Categories | Should -Be @('Process', 'Service', 'Startup', 'ScheduledTask')
            @($Scan.Errors).Count | Should -Be 0
        }

        It 'uses a 1-second CPU sample by default' {
            Should -Invoke Get-BkProcess -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $SampleSeconds -eq 1 }
        }

        It 'does not warn in an elevated session' {
            Should -Invoke Write-Warning -ModuleName BloatKiller -Times 0 -Exactly
        }

        It 'closes the progress bar' {
            Should -Invoke Write-Progress -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $Completed }
        }

        It 'returns a BloatKiller.ScanResult with properties in the planned order' {
            $Scan.PSObject.TypeNames[0] | Should -Be 'BloatKiller.ScanResult'
            $Scan.PSObject.Properties.Name | Should -Be @(
                'StartedAt', 'Duration', 'ComputerName', 'IsElevated', 'Categories',
                'Processes', 'Services', 'StartupItems', 'ScheduledTasks', 'Errors'
            )
        }

        It 'displays a summary with counts, not the lists' {
            $text = $Scan | Out-String
            $text | Should -Match 'Duration\s*:\s*4[.,]5 s'
            $text | Should -Match 'Processes\s*:\s*2'
            $text | Should -Match 'Services\s*:\s*1'
            $text | Should -Match 'StartupItems\s*:\s*3'
            $text | Should -Match 'ScheduledTasks\s*:\s*2'
            $text | Should -Not -Match 'FakeStartup1'
        }
    }

    Context 'choosing categories' {
        It 'runs only the requested collectors, in a fixed order, each once' {
            $scan = Invoke-BloatScan -Category ScheduledTask, Startup, ScheduledTask
            $scan.Categories | Should -Be @('Startup', 'ScheduledTask')
            Should -Invoke Get-BkProcess -ModuleName BloatKiller -Times 0 -Exactly
            Should -Invoke Get-BkService -ModuleName BloatKiller -Times 0 -Exactly
            Should -Invoke Get-BkScheduledTask -ModuleName BloatKiller -Times 1 -Exactly
            , $scan.Processes | Should -BeOfType [object[]]
            $scan.Processes.Count | Should -Be 0
        }

        It 'passes -SampleSeconds to the process collector' {
            Invoke-BloatScan -Category Process -SampleSeconds 3 | Out-Null
            Should -Invoke Get-BkProcess -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $SampleSeconds -eq 3 }
        }

        It 'accepts exactly the four categories' {
            $validSet = (Get-Command Invoke-BloatScan).Parameters['Category'].Attributes |
                Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] }
            $validSet.ValidValues | Should -Be @('Process', 'Service', 'Startup', 'ScheduledTask')
        }
    }

    Context 'category <Category> on its own' -ForEach @(
        @{ Category = 'Process'; Property = 'Processes'; Count = 2 }
        @{ Category = 'Service'; Property = 'Services'; Count = 1 }
        @{ Category = 'Startup'; Property = 'StartupItems'; Count = 3 }
        @{ Category = 'ScheduledTask'; Property = 'ScheduledTasks'; Count = 2 }
    ) {
        It 'fills <Property> and leaves the other lists empty' {
            $scan = Invoke-BloatScan -Category $Category
            $scan.$Property.Count | Should -Be $Count
            $others = 'Processes', 'Services', 'StartupItems', 'ScheduledTasks' | Where-Object { $_ -ne $Property }
            foreach ($other in $others) {
                $scan.$other.Count | Should -Be 0
            }
        }
    }

    Context '32-bit PowerShell on 64-bit Windows' {
        It 'refuses to run, before any collector' {
            Mock -CommandName Test-BkIsWow64 -ModuleName BloatKiller -MockWith { $true }
            { Invoke-BloatScan } | Should -Throw '*must run in 64-bit PowerShell*'
            foreach ($collector in 'Get-BkProcess', 'Get-BkService', 'Get-BkStartup', 'Get-BkScheduledTask') {
                Should -Invoke $collector -ModuleName BloatKiller -Times 0 -Exactly
            }
        }
    }

    Context 'not elevated' {
        It 'warns once and still scans' {
            Mock -CommandName Test-BkIsElevated -ModuleName BloatKiller -MockWith { $false }
            $scan = Invoke-BloatScan
            $scan.IsElevated | Should -BeFalse
            $scan.Services.Count | Should -Be 1
            Should -Invoke Write-Warning -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $Message -like '*Not running as administrator*' }
        }

        It 'does not warn when only services and startup items are scanned, which admin rights do not change' {
            Mock -CommandName Test-BkIsElevated -ModuleName BloatKiller -MockWith { $false }
            $scan = Invoke-BloatScan -Category Service, Startup
            $scan.IsElevated | Should -BeFalse
            Should -Invoke Write-Warning -ModuleName BloatKiller -Times 0 -Exactly -ParameterFilter { $Message -like '*Not running as administrator*' }
        }

        It 'warns when only scheduled tasks are scanned' {
            Mock -CommandName Test-BkIsElevated -ModuleName BloatKiller -MockWith { $false }
            Invoke-BloatScan -Category ScheduledTask | Out-Null
            Should -Invoke Write-Warning -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $Message -like '*Not running as administrator*' }
        }
    }

    Context 'one collector fails' {
        BeforeEach {
            Mock -CommandName Get-BkScheduledTask -ModuleName BloatKiller -MockWith { throw 'Could not query scheduled tasks: the service is not running.' }
            $script:Scan = Invoke-BloatScan
        }

        It 'still returns what the others found' {
            $Scan.Processes.Count | Should -Be 2
            $Scan.Services.Count | Should -Be 1
            $Scan.StartupItems.Count | Should -Be 3
            $Scan.ScheduledTasks.Count | Should -Be 0
        }

        It 'records the failure in Errors' {
            @($Scan.Errors).Count | Should -Be 1
            $Scan.Errors[0].PSObject.TypeNames[0] | Should -Be 'BloatKiller.ScanError'
            $Scan.Errors[0].Category | Should -Be 'ScheduledTask'
            $Scan.Errors[0].Message | Should -BeLike '*service is not running*'
        }

        It 'warns, naming the category' {
            Should -Invoke Write-Warning -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $Message -like 'The ScheduledTask scan failed*' }
        }

        It 'still closes the progress bar' {
            Should -Invoke Write-Progress -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $Completed }
        }

        It 'shows the error in the summary' {
            ($Scan | Out-String) | Should -Match 'Errors\s*:\s*ScheduledTask: Could not query scheduled tasks'
        }
    }

    Context 'timing each category (shown with -Verbose)' {
        BeforeEach {
            Mock -CommandName Write-Verbose -ModuleName BloatKiller
            Mock -CommandName Get-BkScheduledTask -ModuleName BloatKiller -MockWith { throw 'Could not query scheduled tasks.' }
            Invoke-BloatScan | Out-Null
        }

        It 'logs each finished category with its item count and seconds' -ForEach @(
            @{ Name = 'Process'; Count = 2 }
            @{ Name = 'Service'; Count = 1 }
            @{ Name = 'Startup'; Count = 3 }
        ) {
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter {
                $Message -match "^${Name}: $Count items in \d+[.,]\d s$"
            }
        }

        It 'does not blame a collected category for a failure in its own log line' {
            Mock -CommandName Write-Verbose -ModuleName BloatKiller -MockWith { throw 'Verbose output is set to Stop.' } -ParameterFilter { $Message -like 'Service:*' }
            { Invoke-BloatScan -Category Service } | Should -Throw '*Verbose output is set to Stop*'
            Should -Invoke Write-Warning -ModuleName BloatKiller -Times 0 -Exactly -ParameterFilter { $Message -like 'The Service scan failed*' }
        }

        It 'logs a failed category with the seconds it took to fail' {
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter {
                $Message -match '^ScheduledTask failed after \d+[.,]\d s$'
            }
        }
    }
}

Describe 'Invoke-BloatScan -Verbose' {
    # Its own block, so the real scheduled-task collector runs (no collector mock).
    It 'reaches the collectors' {
        Mock -CommandName Test-BkIsWow64 -ModuleName BloatKiller -MockWith { $false }
        Mock -CommandName Test-BkIsElevated -ModuleName BloatKiller -MockWith { $true }
        Mock -CommandName Write-Progress -ModuleName BloatKiller
        # One damaged made-up task, which the collector skips with a verbose message.
        Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith {
            [pscustomobject]@{ TaskName = 'FakeDamaged'; TaskPath = '\'; State = 3 }
        }
        $messages = Invoke-BloatScan -Category ScheduledTask -Verbose 4>&1 | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] }
        ($messages.Message -join "`n") | Should -Match "Skipped task '\\FakeDamaged'"
    }
}
