<#
    Tests for Get-BkPersistenceIndicator. Cards and start entries are made up;
    nothing here reads the system.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    $shared = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared'
    . (Join-Path -Path $shared -ChildPath 'New-BkFakeScanItem.ps1')
    . (Join-Path -Path $shared -ChildPath 'New-BkFakeCard.ps1')
    . (Join-Path -Path $shared -ChildPath 'New-BkFakeRuleSet.ps1')
    . (Join-Path -Path $shared -ChildPath 'New-BkFakeContext.ps1')

    function New-Startup($Name, $Location, $Program = $null, $IsEnabled = $true, $Command = $null) {
        [pscustomobject]@{ Name = $Name; Location = $Location; IsEnabled = $IsEnabled; ExecutablePath = $Program; Command = $Command }
    }
    function New-Service($Name, $StartType = 'Automatic') { [pscustomobject]@{ Name = $Name; StartType = $StartType; Account = 'LocalSystem' } }
    function New-Task($FullName, $IsEnabled = $true) { [pscustomobject]@{ FullName = $FullName; IsEnabled = $IsEnabled; State = 'Ready' } }

    function Invoke-Persistence($Startups = @(), $Services = @(), $Tasks = @()) {
        $card = New-BkFakeCard
        $card.StartMethods = [pscustomobject]@{ Services = @($Services); StartupItems = @($Startups); ScheduledTasks = @($Tasks) }
        $context = New-BkFakeContext
        InModuleScope BloatKiller -Parameters @{ Card = $card; Context = $context } {
            param($Card, $Context)
            @(Get-BkPersistenceIndicator -Card $Card -Context $Context)
        }
    }
    $script:Root = $env:SystemRoot
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkPersistenceIndicator' {
    Context 'IFEO and AppInit' {
        It 'an IFEO entry gives Persistence.Ifeo, Medium, Malicious' {
            $r = Invoke-Persistence -Startups (New-Startup 'fake.exe' 'IFEO' 'C:\Fake\dbg.exe')
            $r.Count | Should -Be 1
            $r[0].PSObject.TypeNames | Should -Contain 'BloatKiller.Indicator'
            $r[0].Id | Should -Be 'Persistence.Ifeo'
            $r[0].Severity | Should -Be 'Medium'
            $r[0].Category | Should -Be 'Malicious'
            $r[0].Detail | Should -BeLike '*fake.exe*'
        }

        It 'an AppInit entry gives Persistence.AppInit whether it is enabled or not, and the reason names Secure Boot' -ForEach @(@{ On = $true }, @{ On = $false }) {
            $r = Invoke-Persistence -Startups (New-Startup 'AppInit_DLLs' 'AppInit' 'C:\Fake\hook.dll' $On)
            $r.Count | Should -Be 1
            $r[0].Id | Should -Be 'Persistence.AppInit'
            $r[0].Severity | Should -Be 'Medium'
            $r[0].Reason | Should -BeLike '*Secure Boot*'
        }

        It 'two AppInit entries give one indicator' {
            $r = Invoke-Persistence -Startups @((New-Startup 'AppInit_DLLs' 'AppInit' 'C:\Fake\a.dll'), (New-Startup 'AppInit_DLLs' 'AppInit' 'C:\Fake\b.dll'))
            @($r | Where-Object Id -EQ 'Persistence.AppInit').Count | Should -Be 1
        }
    }

    Context 'Winlogon Shell' {
        It 'is fine as <Program>' -ForEach @(
            @{ Program = 'explorer.exe' }
            @{ Program = "$env:SystemRoot\explorer.exe" }
            @{ Program = 'EXPLORER.EXE' }
        ) {
            Invoke-Persistence -Startups (New-Startup 'Shell' 'Winlogon' $Program) | Should -BeNullOrEmpty
        }

        It 'is High as <Program>' -ForEach @(
            @{ Program = 'C:\Users\Public\explorer.exe' }
            @{ Program = 'C:\Fake\kiosk.exe' }
        ) {
            $r = Invoke-Persistence -Startups (New-Startup 'Shell' 'Winlogon' $Program)
            $r.Count | Should -Be 1
            $r[0].Id | Should -Be 'Persistence.WinlogonShell'
            $r[0].Severity | Should -Be 'High'
            $r[0].Category | Should -Be 'Malicious'
        }
    }

    Context 'Winlogon Userinit' {
        It 'is fine in System32' {
            Invoke-Persistence -Startups (New-Startup 'Userinit' 'Winlogon' "$env:SystemRoot\System32\userinit.exe") | Should -BeNullOrEmpty
        }

        It 'is fine with a trailing comma in the raw command and no path' {
            Invoke-Persistence -Startups (New-Startup 'Userinit' 'Winlogon' $null $true "$env:SystemRoot\System32\userinit.exe,") | Should -BeNullOrEmpty
        }

        It 'is High for an extra program after the comma' {
            $r = Invoke-Persistence -Startups @(
                (New-Startup 'Userinit' 'Winlogon' "$env:SystemRoot\System32\userinit.exe")
                (New-Startup 'Userinit' 'Winlogon' 'C:\Fake\evil.exe'))
            $r.Count | Should -Be 1
            $r[0].Id | Should -Be 'Persistence.WinlogonUserinit'
            $r[0].Severity | Should -Be 'High'
        }

        It 'is High for userinit.exe in the wrong folder' {
            $r = Invoke-Persistence -Startups (New-Startup 'Userinit' 'Winlogon' 'C:\Fake\userinit.exe')
            $r[0].Id | Should -Be 'Persistence.WinlogonUserinit'
            $r[0].Severity | Should -Be 'High'
        }
    }

    Context 'many places' {
        It 'two entries give nothing' {
            Invoke-Persistence -Services (New-Service 'FakeSvc') -Tasks (New-Task '\Fake\T') | Should -BeNullOrEmpty
        }

        It 'a service, a task and a Run entry, all enabled, give ManyPlaces Low' {
            $r = Invoke-Persistence -Services (New-Service 'FakeSvc') -Tasks (New-Task '\Fake\T') -Startups (New-Startup 'Fake' 'HKLM Run' 'C:\Fake\a.exe')
            $r.Count | Should -Be 1
            $r[0].Id | Should -Be 'Persistence.ManyPlaces'
            $r[0].Severity | Should -Be 'Low'
            $r[0].Category | Should -Be 'Malicious'
            $r[0].Reason | Should -BeLike '*3 places*'
            $r[0].Detail | Should -BeLike '*FakeSvc*'
        }

        It 'three entries with one disabled give nothing' -ForEach @(
            @{ Svc = 'Disabled'; Task = $true; Run = $true }
            @{ Svc = 'Automatic'; Task = $false; Run = $true }
            @{ Svc = 'Automatic'; Task = $true; Run = $false }
        ) {
            Invoke-Persistence -Services (New-Service 'FakeSvc' $Svc) -Tasks (New-Task '\Fake\T' $Task) -Startups (New-Startup 'Fake' 'HKLM Run' 'C:\Fake\a.exe' $Run) |
                Should -BeNullOrEmpty
        }

        It 'a startup entry with unknown IsEnabled counts' {
            $r = Invoke-Persistence -Services (New-Service 'FakeSvc') -Tasks (New-Task '\Fake\T') -Startups (New-Startup 'Fake' 'HKLM Run' 'C:\Fake\a.exe' $null)
            $r[0].Id | Should -Be 'Persistence.ManyPlaces'
        }

        It 'running copies are not places' {
            $card = New-BkFakeCard
            $card.StartMethods = [pscustomobject]@{ Services = @(New-Service 'FakeSvc'); StartupItems = @(New-Startup 'Fake' 'HKLM Run' 'C:\Fake\a.exe'); ScheduledTasks = @() }
            $card.Processes = @(1..5 | ForEach-Object { $card.Processes[0] })
            $context = New-BkFakeContext
            $r = InModuleScope BloatKiller -Parameters @{ Card = $card; Context = $context } { param($Card, $Context) @(Get-BkPersistenceIndicator -Card $Card -Context $Context) }
            $r.Count | Should -Be 0
        }

        It 'a host-program startup card (one entry) gives nothing' {
            Invoke-Persistence -Startups (New-Startup 'Fake' 'HKLM Run' 'C:\Windows\System32\svchost.exe') | Should -BeNullOrEmpty
        }
    }

    Context 'contract' {
        It 'a card without start methods gives nothing' {
            $card = New-BkFakeCard
            $card.StartMethods = $null
            $context = New-BkFakeContext
            $r = InModuleScope BloatKiller -Parameters @{ Card = $card; Context = $context } { param($Card, $Context) @(Get-BkPersistenceIndicator -Card $Card -Context $Context) }
            $r.Count | Should -Be 0
        }

        It 'gives at most one indicator per Id, in the family order, all with the family prefix' {
            $r = Invoke-Persistence -Startups @(
                (New-Startup 'AppInit_DLLs' 'AppInit' 'C:\Fake\a.dll')
                (New-Startup 'Shell' 'Winlogon' 'C:\Fake\kiosk.exe')
                (New-Startup 'Shell' 'Winlogon' 'C:\Fake\kiosk2.exe')
                (New-Startup 'fake.exe' 'IFEO' 'C:\Fake\dbg.exe')
            ) -Services (New-Service 'FakeSvc') -Tasks (New-Task '\Fake\T')
            ($r.Id) | Should -Be @('Persistence.Ifeo', 'Persistence.WinlogonShell', 'Persistence.AppInit', 'Persistence.ManyPlaces')
        }
    }
}
