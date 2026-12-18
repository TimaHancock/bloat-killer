<#
    Tests for the Get-BkScheduledTask collector.

    Nothing here reads real tasks or the real registry:
      Get-BkCimInstance -> made-up tasks from tests\Fixtures\MSFT_ScheduledTask.json
      Get-BkRegistryKey -> one made-up COM registration (below); other class IDs are missing
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    $fixtures = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Fixtures'
    $script:Tasks = @(Get-Content -Path (Join-Path $fixtures 'MSFT_ScheduledTask.json') -Raw | ConvertFrom-Json | ForEach-Object { $_ })
    # Give the fallback trigger its CIM type name, as a real CIM object would have.
    foreach ($trigger in @($script:Tasks.Triggers)) {
        if ($null -ne $trigger -and $null -ne $trigger.PSObject.Properties['_typeName']) {
            $trigger.PSObject.TypeNames.Insert(0, $trigger._typeName)
        }
    }

    $script:ComKey = 'HKLM:\SOFTWARE\Classes\CLSID\{11111111-2222-3333-4444-555555555555}\InprocServer32'
    $script:LocalServerKey = 'HKLM:\SOFTWARE\Classes\CLSID\{22222222-3333-4444-5555-666666666666}\LocalServer32'
    $script:EmptyInprocKey = 'HKLM:\SOFTWARE\Classes\CLSID\{22222222-3333-4444-5555-666666666666}\InprocServer32'
    $script:RegistryByPath = @{
        $EmptyInprocKey = [pscustomobject]@{ Path = $EmptyInprocKey; Values = @{ '' = '' }; SubKeyNames = @() }
        $ComKey         = [pscustomobject]@{ Path = $ComKey; Values = @{ '' = '%BK_TEST_ROOT%\System32\fakemaint.dll'; ThreadingModel = 'Both' }; SubKeyNames = @() }
        $LocalServerKey = [pscustomobject]@{ Path = $LocalServerKey; Values = @{ '' = '"C:\Program Files\FakeVendor\handler.exe" -Embedding' }; SubKeyNames = @() }
    }

    function Invoke-Collector {
        InModuleScope BloatKiller { Get-BkScheduledTask }
    }

    function Get-ByFullName {
        param([string] $FullName)
        $script:Result | Where-Object { $_.FullName -eq $FullName }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkScheduledTask' {

    BeforeAll {
        $env:BK_TEST_ROOT = 'C:\FakeRoot'
        # The scanning user is set so expectations are literals.
        $script:SavedUserName = $env:USERNAME
        $script:SavedUserDomain = $env:USERDOMAIN
        $env:USERNAME = 'BkScanner'
        $env:USERDOMAIN = 'BKDOM'
        Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith { $script:Tasks }
        Mock -CommandName Get-BkRegistryKey -ModuleName BloatKiller -MockWith { $script:RegistryByPath[$Path] }
        Mock -CommandName Write-Verbose -ModuleName BloatKiller
    }

    AfterAll {
        Remove-Item -Path Env:\BK_TEST_ROOT -ErrorAction SilentlyContinue
        $env:USERNAME = $script:SavedUserName
        $env:USERDOMAIN = $script:SavedUserDomain
    }

    Context 'full snapshot' {
        BeforeAll {
            $script:Result = @(Invoke-Collector)
        }

        It 'returns one object per task' {
            $Result.Count | Should -Be 7
        }

        It 'says how long the query and the reading took, separately' {
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter {
                $Message -match '^Scheduled tasks: the Windows query took \d+[.,]\d s; reading 7 tasks took \d+[.,]\d s$'
            }
        }

        It 'queries MSFT_ScheduledTask once, in the Task Scheduler namespace' {
            Should -Invoke Get-BkCimInstance -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter {
                $ClassName -eq 'MSFT_ScheduledTask' -and $Namespace -eq 'Root/Microsoft/Windows/TaskScheduler'
            }
        }

        It 'builds the name, folder and full name' {
            $task = Get-ByFullName '\FakeVendor\FakeVendorUpdateTask'
            $task.Name | Should -Be 'FakeVendorUpdateTask'
            $task.Path | Should -Be '\FakeVendor\'
            (Get-ByFullName '\FakeOnDemand').Path | Should -Be '\'
        }

        It 'maps State numbers to names, and keeps names as they are' {
            ($Result | ForEach-Object { '{0}={1}' -f $_.Name, $_.State }) | Should -Be @(
                'FakeVendorUpdateTask=Ready'
                'FakeVendorTelemetry=Disabled'
                'FakeComTask=Ready'
                'FakeOrphanCom=Running'
                'FakeOnDemand=Queued'
                'FakeEventTask=Ready'
                'FakeBroken=Unknown'
            )
        }

        It 'is enabled unless Disabled, and reads Hidden' {
            (Get-ByFullName '\FakeVendor\FakeVendorTelemetry').IsEnabled | Should -BeFalse
            (Get-ByFullName '\FakeVendor\FakeVendorTelemetry').IsHidden | Should -BeTrue
            (Get-ByFullName '\FakeVendor\FakeVendorUpdateTask').IsEnabled | Should -BeTrue
            (Get-ByFullName '\FakeVendor\FakeVendorUpdateTask').IsHidden | Should -BeFalse
        }

        It 'runs as the user, or the group when there is no user' {
            (Get-ByFullName '\FakeVendor\FakeVendorUpdateTask').RunAs | Should -Be 'SYSTEM'
            (Get-ByFullName '\Microsoft\Windows\FakeMaintenance\FakeComTask').RunAs | Should -Be 'Users'
        }

        It 'reads RunLevel Highest as elevated, as a number or a name' {
            (Get-ByFullName '\FakeVendor\FakeVendorUpdateTask').RunsElevated | Should -BeTrue
            (Get-ByFullName '\FakeOnDemand').RunsElevated | Should -BeTrue
            (Get-ByFullName '\FakeVendor\FakeVendorTelemetry').RunsElevated | Should -BeFalse
        }

        It 'maps each trigger class to its kind' {
            ($Result | ForEach-Object { '{0}: {1}' -f $_.Name, ($_.Triggers.Type -join ',') }) | Should -Be @(
                'FakeVendorUpdateTask: AtLogon,Daily'
                'FakeVendorTelemetry: AtStartup'
                'FakeComTask: OnIdle'
                'FakeOrphanCom: Once'
                'FakeOnDemand: '
                'FakeEventTask: OnEvent,OnSessionChange,Other,Weekly,OnRegistration'
                'FakeBroken: Daily,Daily,AtLogon'
            )
        }

        It 'reads the trigger kind from the CIM type name when CimSystemProperties is missing, with or without a namespace' {
            (Get-ByFullName '\FakeVendor\FakeVendorTelemetry').Triggers[0].Type | Should -Be 'AtStartup'
            (Get-ByFullName '\FakeBroken').Triggers[2].Type | Should -Be 'AtLogon'
        }

        It 'reads trigger Enabled, treating an empty value as enabled' {
            (Get-ByFullName '\FakeEventTask').Triggers.Enabled | Should -Be @($true, $false, $true, $true, $true)
            (Get-ByFullName '\FakeBroken').Triggers[1].Enabled | Should -BeTrue
        }

        It 'turns a repetition interval into a timespan' {
            (Get-ByFullName '\FakeVendor\FakeVendorUpdateTask').Triggers[1].RepeatEvery | Should -Be ([timespan]::FromHours(1))
            (Get-ByFullName '\FakeOrphanCom').Triggers[0].RepeatEvery | Should -Be ([timespan]::FromMinutes(15))
            (Get-ByFullName '\FakeVendor\FakeVendorUpdateTask').Triggers[0].RepeatEvery | Should -BeNullOrEmpty
        }

        It 'logs a malformed repetition interval' {
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter {
                $Message -like "Ignored repetition interval 'garbage' on task '\FakeBroken'*"
            }
        }

        It 'leaves RepeatEvery empty for a malformed interval or no repetition' {
            (Get-ByFullName '\FakeBroken').Triggers[0].RepeatEvery | Should -BeNullOrEmpty    # 'garbage'
            (Get-ByFullName '\FakeBroken').Triggers[1].RepeatEvery | Should -BeNullOrEmpty    # no Repetition
        }

        It 'returns an empty trigger list for an on-demand task' {
            @((Get-ByFullName '\FakeOnDemand').Triggers).Count | Should -Be 0
        }

        It 'normalises an Exec action and keeps its arguments' {
            $action = (Get-ByFullName '\FakeVendor\FakeVendorUpdateTask').Actions[0]
            $action.Type | Should -Be 'Exec'
            $action.ExecutablePath | Should -Be 'C:\Program Files\FakeVendor\update.exe'
            $action.Arguments | Should -Be '/check /silent'
            $action.Command | Should -Be '"C:\Program Files\FakeVendor\update.exe" /check /silent'
            $action.ClassId | Should -BeNullOrEmpty
        }

        It 'expands variables in the program and keeps the working directory' {
            $action = (Get-ByFullName '\FakeVendor\FakeVendorTelemetry').Actions[0]
            $action.ExecutablePath | Should -Be 'C:\FakeRoot\FakeVendor\telemetry.exe'
            $action.WorkingDirectory | Should -Be '%BK_TEST_ROOT%\FakeVendor'
        }

        It 'turns blank arguments and working directory into nothing' {
            $action = (Get-ByFullName '\FakeOnDemand').Actions[0]
            $action.Arguments | Should -BeNullOrEmpty
            $action.WorkingDirectory | Should -BeNullOrEmpty
            $action.Command | Should -Be 'C:\Fake\ondemand.exe'
        }

        It 'leaves ExecutablePath empty for a blank program' {
            (Get-ByFullName '\FakeBroken').Actions[0].ExecutablePath | Should -BeNullOrEmpty
        }

        It 'leaves per-user variables as written for a task that runs as someone else, expanding the rest' {
            (Get-ByFullName '\FakeEventTask').Actions[0].ExecutablePath | Should -Be 'C:\FakeRoot\Users\%USERNAME%\first.exe'
        }

        It 'falls back to LocalServer32 when InprocServer32 is empty' {
            $action = (Get-ByFullName '\FakeOnDemand').Actions[1]
            $action.ExecutablePath | Should -Be 'C:\Program Files\FakeVendor\handler.exe'
        }

        It 'reports an empty class ID as nothing, without a registry read' {
            $action = (Get-ByFullName '\FakeBroken').Actions[1]
            $action.Type | Should -Be 'ComHandler'
            $action.ClassId | Should -BeNullOrEmpty
            $action.Command | Should -BeNullOrEmpty
            Should -Invoke Get-BkRegistryKey -ModuleName BloatKiller -Scope Context -Times 0 -Exactly -ParameterFilter { $Path -like '*{}*' }
        }

        It 'finds the DLL behind a COM handler action' {
            $action = (Get-ByFullName '\Microsoft\Windows\FakeMaintenance\FakeComTask').Actions[0]
            $action.Type | Should -Be 'ComHandler'
            $action.ClassId | Should -Be '{11111111-2222-3333-4444-555555555555}'
            $action.ExecutablePath | Should -Be 'C:\FakeRoot\System32\fakemaint.dll'
        }

        It 'leaves ExecutablePath empty for an unregistered class ID' {
            (Get-ByFullName '\FakeOrphanCom').Actions[0].ExecutablePath | Should -BeNullOrEmpty
        }

        It 'lists several actions in order, adding braces to a bare class ID' {
            $actions = (Get-ByFullName '\FakeEventTask').Actions
            $actions.Type | Should -Be @('Exec', 'ComHandler', 'Other')
            $actions[1].ClassId | Should -Be '{11111111-2222-3333-4444-555555555555}'
            $actions[1].ExecutablePath | Should -Be 'C:\FakeRoot\System32\fakemaint.dll'
            $actions[2].ExecutablePath | Should -BeNullOrEmpty
            $actions[2].Command | Should -Be 'MSFT_TaskSendEmail'
        }

        It 'reads each class ID once, only under HKLM Classes\CLSID' {
            # shared ID: InprocServer32 found (1); unregistered ID: both kinds (2);
            # out-of-process ID: InprocServer32 empty, LocalServer32 found (2)
            Should -Invoke Get-BkRegistryKey -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter { $Path -eq $script:ComKey }
            Should -Invoke Get-BkRegistryKey -ModuleName BloatKiller -Scope Context -Times 5 -Exactly
            Should -Invoke Get-BkRegistryKey -ModuleName BloatKiller -Scope Context -Times 0 -Exactly -ParameterFilter {
                $Path -notlike 'HKLM:\SOFTWARE\Classes\CLSID\*'
            }
        }

        It 'still lists a task with no Principal or Settings' {
            $task = Get-ByFullName '\FakeBroken'
            $task.RunAs | Should -BeNullOrEmpty
            $task.RunsElevated | Should -BeNullOrEmpty
            $task.IsHidden | Should -BeFalse
        }

        It 'returns BloatKiller.ScheduledTask objects with properties in the planned order' {
            $Result[0].PSObject.TypeNames[0] | Should -Be 'BloatKiller.ScheduledTask'
            $Result[0].PSObject.Properties.Name | Should -Be @(
                'Name', 'Path', 'FullName', 'State', 'IsEnabled', 'IsHidden', 'Author',
                'Description', 'RunAs', 'RunsElevated', 'Triggers', 'Actions'
            )
            $Result[0].Actions[0].PSObject.Properties.Name | Should -Be @(
                'Type', 'Command', 'ExecutablePath', 'Arguments', 'WorkingDirectory', 'ClassId'
            )
            $Result[0].Triggers[0].PSObject.Properties.Name | Should -Be @('Type', 'Enabled', 'RepeatEvery')
        }
    }

    Context 'COM registration unreadable' {
        BeforeAll {
            Mock -CommandName Get-BkRegistryKey -ModuleName BloatKiller -MockWith {
                throw [System.UnauthorizedAccessException]::new('Access is denied.')
            }
            $script:Result = @(Invoke-Collector)
        }

        It 'still lists the task, without a DLL' {
            (Get-ByFullName '\Microsoft\Windows\FakeMaintenance\FakeComTask').Actions[0].ExecutablePath | Should -BeNullOrEmpty
        }

        It 'logs once per class ID' {
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times 3 -Exactly -ParameterFilter {
                $Message -like '*CLSID*Access is denied*'
            }
        }
    }

    Context 'InprocServer32 unreadable, LocalServer32 readable' {
        BeforeAll {
            Mock -CommandName Get-BkRegistryKey -ModuleName BloatKiller -MockWith {
                if ($Path -like '*\InprocServer32') {
                    throw [System.UnauthorizedAccessException]::new('Access is denied.')
                }
                [pscustomobject]@{ PSTypeName = 'BloatKiller.RegistryKey'; Path = $Path; Values = @{ '' = '"C:\Program Files\FakeVendor\FakeHost.exe" -Embedding' }; SubKeyNames = @() }
            }
            $script:Result = @(Invoke-Collector)
        }

        It 'leaves the handler unknown rather than report the .exe, which may not be what runs' {
            (Get-ByFullName '\Microsoft\Windows\FakeMaintenance\FakeComTask').Actions[0].ExecutablePath | Should -BeNullOrEmpty
        }
    }

    Context 'scanning user <UserDomain>\<UserName>' -ForEach @(
        @{ UserDomain = 'FAKEDOM'; UserName = 'FakeUser'; Expected = 'C:\FakeRoot\Users\FakeUser\first.exe' }
        @{ UserDomain = 'OTHERDOM'; UserName = 'FakeUser'; Expected = 'C:\FakeRoot\Users\%USERNAME%\first.exe' }
    ) {
        BeforeAll {
            $env:USERNAME = $UserName
            $env:USERDOMAIN = $UserDomain
            $script:Result = @(Invoke-Collector)
        }

        AfterAll {
            $env:USERNAME = 'BkScanner'
            $env:USERDOMAIN = 'BKDOM'
        }

        It 'expands per-user variables only when domain and name both match the task''s FAKEDOM\FakeUser' {
            (Get-ByFullName '\FakeEventTask').Actions[0].ExecutablePath | Should -Be $Expected
        }
    }

    Context 'the CimClass property is never read' {
        BeforeAll {
            # CimClass is the slow read on a real CIM object. Here it throws, so
            # the collector can only succeed by not touching it.
            $fresh = @(Get-Content -Path (Join-Path $fixtures 'MSFT_ScheduledTask.json') -Raw | ConvertFrom-Json | ForEach-Object { $_ })
            foreach ($item in @($fresh.Triggers) + @($fresh.Actions)) {
                if ($null -ne $item) {
                    $item | Add-Member -MemberType ScriptProperty -Name CimClass -Value { throw 'CimClass was read' }
                    if ($null -ne $item.PSObject.Properties['_typeName']) {
                        $item.PSObject.TypeNames.Insert(0, $item._typeName)
                    }
                }
            }
            $script:Fresh = $fresh
            Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith { $script:Fresh }
            $script:Result = @(Invoke-Collector)
        }

        It 'returns every task and skips none' {
            $Result.Count | Should -Be 7
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times 0 -Exactly -ParameterFilter {
                $Message -like 'Skipped task*'
            }
        }

        It 'still reads every trigger kind and action type' {
            ($Result | ForEach-Object { '{0}: {1}' -f $_.Name, ($_.Triggers.Type -join ',') }) | Should -Be @(
                'FakeVendorUpdateTask: AtLogon,Daily'
                'FakeVendorTelemetry: AtStartup'
                'FakeComTask: OnIdle'
                'FakeOrphanCom: Once'
                'FakeOnDemand: '
                'FakeEventTask: OnEvent,OnSessionChange,Other,Weekly,OnRegistration'
                'FakeBroken: Daily,Daily,AtLogon'
            )
            (Get-ByFullName '\FakeVendor\FakeVendorUpdateTask').Actions[0].Type | Should -Be 'Exec'
            (Get-ByFullName '\Microsoft\Windows\FakeMaintenance\FakeComTask').Actions[0].Type | Should -Be 'ComHandler'
        }
    }

    Context 'a real in-memory CimInstance' {
        BeforeAll {
            # Built in memory; nothing is queried.
            $instance = [Microsoft.Management.Infrastructure.CimInstance]::new('MSFT_TaskLogonTrigger', 'Root/Microsoft/Windows/TaskScheduler')
            $instance.CimInstanceProperties.Add([Microsoft.Management.Infrastructure.CimProperty]::Create('Enabled', $true, [Microsoft.Management.Infrastructure.CimType]::Boolean, [Microsoft.Management.Infrastructure.CimFlags]::None))
            $instance.CimInstanceProperties.Add([Microsoft.Management.Infrastructure.CimProperty]::Create('Repetition', $null, [Microsoft.Management.Infrastructure.CimType]::String, [Microsoft.Management.Infrastructure.CimFlags]::NullValue))
            $script:Real = [pscustomobject]@{
                TaskName = 'FakeRealCim'; TaskPath = '\'; State = 3; Author = $null; Description = $null
                Principal = [pscustomobject]@{ UserId = 'SYSTEM'; GroupId = $null; RunLevel = 0 }
                Settings = [pscustomobject]@{ Hidden = $false }
                Triggers = @($instance); Actions = @()
            }
            Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith { $script:Real }
            $script:Result = @(Invoke-Collector)
        }

        It 'reads the kind of a trigger from the real object' {
            $Result.Count | Should -Be 1
            $Result[0].Triggers[0].Type | Should -Be 'AtLogon'
        }
    }

    Context 'objects with a missing or empty class name' {
        BeforeAll {
            $emptyName = [pscustomobject]@{ CimSystemProperties = [pscustomobject]@{ ClassName = '' }; Enabled = $true; Repetition = $null }
            $emptyName.PSObject.TypeNames.Insert(0, 'Microsoft.Management.Infrastructure.CimInstance#Root/Microsoft/Windows/TaskScheduler/MSFT_TaskDailyTrigger')
            $noSource = [pscustomobject]@{ Enabled = $true; Repetition = $null }
            $noSourceAction = [pscustomobject]@{ Id = $null }
            $script:Odd = [pscustomobject]@{
                TaskName = 'FakeOdd'; TaskPath = '\'; State = 3; Author = $null; Description = $null
                Principal = [pscustomobject]@{ UserId = 'SYSTEM'; GroupId = $null; RunLevel = 0 }
                Settings = [pscustomobject]@{ Hidden = $false }
                Triggers = @($emptyName, $noSource); Actions = @($noSourceAction)
            }
            Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith { $script:Odd }
            $script:Result = @(Invoke-Collector)
        }

        It 'falls through an empty ClassName to the type name' {
            $Result[0].Triggers[0].Type | Should -Be 'Daily'
        }

        It 'keeps the task and reads Other when there is no source at all' {
            $Result.Count | Should -Be 1
            $Result[0].Triggers[1].Type | Should -Be 'Other'
            $Result[0].Actions[0].Type | Should -Be 'Other'
            $Result[0].Actions[0].Command | Should -BeNullOrEmpty
        }
    }

    Context 'one damaged task' {
        BeforeAll {
            # A row missing its Principal property: strict mode throws when it is read.
            $script:Damaged = [pscustomobject]@{ TaskName = 'FakeDamaged'; TaskPath = '\'; State = 3 }
            Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith { @($script:Damaged) + $script:Tasks }
            $script:Result = @(Invoke-Collector)
        }

        It 'skips it and still lists the others' {
            $Result.Count | Should -Be 7
            Get-ByFullName '\FakeDamaged' | Should -BeNullOrEmpty
        }

        It 'names it in a verbose message' {
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter {
                $Message -like "Skipped task '\FakeDamaged'*"
            }
        }
    }

    Context 'CIM query fails' {
        It 'throws a clear message' {
            Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith { throw 'The service is not running.' }
            { Invoke-Collector } | Should -Throw 'Could not query scheduled tasks: *not running*'
        }
    }
}
