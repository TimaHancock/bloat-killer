<#
    Tests for Get-BkIdleIndicator (no system access: it reads the card and rule set it is given).
    Cards, programs and numbers are made up.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeScanItem.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeRuleSet.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeContext.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeCard.ps1')

    function New-Copy {
        param([string] $Name = 'fakeapp.exe', [AllowNull()] $Minutes = 120, [AllowNull()] $Cpu = 0.2, [double] $MB = 80)
        $uptime = if ($null -eq $Minutes) { $null } else { [timespan]::FromMinutes($Minutes) }
        [pscustomobject]@{
            Process = New-BkFakeScanItem 'BloatKiller.Process' @{ ProcessId = 100; Name = $Name; Uptime = $uptime; CpuAveragePercent = $Cpu; PrivateMB = $MB }
        }
    }

    function New-StartupEntry { param([string] $Location = 'Run', $IsEnabled = $true) [pscustomobject]@{ Name = 'FakeEntry'; Location = $Location; IsEnabled = $IsEnabled } }
    function New-Task { param([string] $Trigger = 'AtLogon', [bool] $TriggerEnabled = $true, $IsEnabled = $true) [pscustomobject]@{ FullName = '\Fake\Task'; IsEnabled = $IsEnabled; Triggers = @([pscustomobject]@{ Type = $Trigger; Enabled = $TriggerEnabled }) } }

    # A fake card with the given copies and start methods (default: nothing starts it).
    function New-IdleCard {
        param([object[]] $Copy, [object[]] $StartupItem = @(), [object[]] $Task = @(), [object[]] $Service = @(), [bool] $IsOSBinary = $false)
        $card = New-BkFakeCard
        $card.Processes = @($Copy)
        $card.File | Add-Member -NotePropertyName IsOSBinary -NotePropertyValue $IsOSBinary -Force
        $card.StartMethods = [pscustomobject]@{ Services = @($Service); StartupItems = @($StartupItem); ScheduledTasks = @($Task) }
        $card
    }

    function Invoke-Idle {
        param($Card, $Rules = (New-BkFakeRuleSet))
        InModuleScope BloatKiller -Parameters @{ Card = $Card; Context = (New-BkFakeContext -Rules $Rules) } {
            param($Card, $Context)
            Get-BkIdleIndicator -Card $Card -Context $Context
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkIdleIndicator' {
    Context 'Idle.LogonIdle' {
        It 'flags a settled copy that starts at logon, idles and holds memory' {
            $r = @(Invoke-Idle (New-IdleCard -Copy (New-Copy) -StartupItem (New-StartupEntry)))
            $r.Count | Should -Be 1
            $r[0].Id | Should -Be 'Idle.LogonIdle'
            $r[0].Category | Should -Be 'Bloat'
            $r[0].Severity | Should -Be 'Low'
            $r[0].Detail | Should -Match '1 cop'
            $r[0].Detail | Should -Match '80'
        }

        It 'adds the copies together (20 small idle copies hold 100 MB)' {
            $copies = 1..20 | ForEach-Object { New-Copy -Cpu 0.01 -MB 5 }
            @(Invoke-Idle (New-IdleCard -Copy $copies -StartupItem (New-StartupEntry))).Id | Should -Be 'Idle.LogonIdle'
        }

        It 'gives nothing when the total CPU is too high (<Cpu> %)' -ForEach @(@{ Cpu = 2 }) {
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy -Cpu $Cpu) -StartupItem (New-StartupEntry))).Count | Should -Be 0
        }

        It 'gives nothing when little memory is held' {
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy -MB 30) -StartupItem (New-StartupEntry))).Count | Should -Be 0
        }

        It 'gives nothing for a copy that has only run 10 minutes' {
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy -Minutes 10) -StartupItem (New-StartupEntry))).Count | Should -Be 0
        }

        It 'gives nothing when the CPU average or uptime is unknown' {
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy -Cpu $null) -StartupItem (New-StartupEntry))).Count | Should -Be 0
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy -Minutes $null) -StartupItem (New-StartupEntry))).Count | Should -Be 0
        }

        It 'counts a <Location> entry as a start at logon' -ForEach @(
            @{ Location = 'Run' }, @{ Location = 'RunOnce' }, @{ Location = 'PolicyRun' }, @{ Location = 'StartupFolder' }, @{ Location = 'PackagedApp' }
        ) {
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy) -StartupItem (New-StartupEntry -Location $Location))).Id | Should -Be 'Idle.LogonIdle'
        }

        It 'gives nothing for a disabled Run entry' {
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy) -StartupItem (New-StartupEntry -IsEnabled $false))).Count | Should -Be 0
        }

        It 'gives nothing for an IFEO entry' {
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy) -StartupItem (New-StartupEntry -Location 'IFEO'))).Count | Should -Be 0
        }

        It 'gives nothing when only an Automatic service starts it' {
            $svc = [pscustomobject]@{ Name = 'FakeSvc'; StartType = 'Automatic'; Account = 'LocalSystem' }
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy) -Service $svc)).Count | Should -Be 0
        }

        It 'counts an enabled task with an enabled AtLogon trigger' {
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy) -Task (New-Task))).Id | Should -Be 'Idle.LogonIdle'
        }

        It 'gives nothing for a task with only a Daily trigger, a disabled trigger or a disabled task' {
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy) -Task (New-Task -Trigger 'Daily'))).Count | Should -Be 0
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy) -Task (New-Task -TriggerEnabled $false))).Count | Should -Be 0
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy) -Task (New-Task -IsEnabled $false))).Count | Should -Be 0
        }

        It 'gives nothing when the start methods were not read' {
            $card = New-IdleCard -Copy (New-Copy)
            $card.StartMethods = $null
            @(Invoke-Idle $card).Count | Should -Be 0
        }
    }

    Context 'Idle.HelperAlwaysRunning' {
        It 'flags a helper that has run for 2 hours' {
            $r = @(Invoke-Idle (New-IdleCard -Copy (New-Copy -Name 'fakeupdater.exe' -Minutes 120 -Cpu 5)))
            $r.Count | Should -Be 1
            $r[0].Id | Should -Be 'Idle.HelperAlwaysRunning'
            $r[0].Category | Should -Be 'Bloat'
            $r[0].Severity | Should -Be 'Low'
            $r[0].Detail | Should -Match 'fakeupdater.exe'
        }

        It 'gives nothing for a helper that has run 20 minutes' {
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy -Name 'fakeupdater.exe' -Minutes 20))).Count | Should -Be 0
        }

        It 'spares a Windows file whose name matches' {
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy -Name 'FakeTray.exe') -IsOSBinary $true)).Count | Should -Be 0
        }

        It 'gives nothing for a name that matches no pattern' {
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy -Name 'fakeapp.exe'))).Count | Should -Be 0
        }

        It 'reads the patterns from the rule set' {
            $rules = New-BkFakeRuleSet -HelperNamePatterns @('*widget*.exe')
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy -Name 'fakewidget.exe')) $rules).Id | Should -Be 'Idle.HelperAlwaysRunning'
            @(Invoke-Idle (New-IdleCard -Copy (New-Copy -Name 'fakeupdater.exe')) $rules).Count | Should -Be 0
        }

        It 'gives one indicator for several copies' {
            $copies = 1..3 | ForEach-Object { New-Copy -Name 'fakeupdater.exe' }
            @(Invoke-Idle (New-IdleCard -Copy $copies)).Count | Should -Be 1
        }
    }

    Context 'contract' {
        It 'returns BloatKiller.Indicator objects with unique Idle. Ids, LogonIdle first' {
            $r = @(Invoke-Idle (New-IdleCard -Copy (New-Copy -Name 'fakeupdater.exe') -StartupItem (New-StartupEntry)))
            $r | ForEach-Object { $_.PSObject.TypeNames[0] | Should -Be 'BloatKiller.Indicator' }
            $r.Id | Should -Be @('Idle.LogonIdle', 'Idle.HelperAlwaysRunning')
        }
    }
}
