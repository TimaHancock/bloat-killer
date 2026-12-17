<#
    Tests for Get-BloatInfo. Invoke-BloatScan, Get-BkInstalledProgram and the
    card builder are faked: the scan is made up, and each fake card just
    carries the item it was built for.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Shared\New-BkFakeScanItem.ps1')

    $app = 'C:\Program Files\FakeVendor\fakeupdater.exe'
    $script:Scan = [pscustomobject]@{
        PSTypeName     = 'BloatKiller.ScanResult'
        IsElevated     = $true
        Processes      = @(
            New-BkFakeScanItem 'BloatKiller.Process' @{ ProcessId = 1001; Name = 'fakeupdater.exe'; Path = $app }
            New-BkFakeScanItem 'BloatKiller.Process' @{ ProcessId = 1002; Name = 'fakeupdater.exe'; Path = $app }
            New-BkFakeScanItem 'BloatKiller.Process' @{ ProcessId = 1003; Name = 'fakehidden.exe'; Path = $null }
            New-BkFakeScanItem 'BloatKiller.Process' @{ ProcessId = 1004; Name = 'fakehidden.exe'; Path = $null }
        )
        Services       = @(
            New-BkFakeScanItem 'BloatKiller.Service' @{ Name = 'FakeUpdaterSvc'; DisplayName = 'Fake Updater Service' }
            New-BkFakeScanItem 'BloatKiller.Service' @{ Name = 'FakeOther'; DisplayName = 'Fake Other' }
        )
        StartupItems   = @(
            New-BkFakeScanItem 'BloatKiller.StartupItem' @{ Name = 'FakeUpdater'; Location = 'HKLM Run' }
            New-BkFakeScanItem 'BloatKiller.StartupItem' @{ Name = 'FakeUpdater'; Location = 'HKCU Run' }
        )
        ScheduledTasks = @(
            New-BkFakeScanItem 'BloatKiller.ScheduledTask' @{ Name = 'Update'; FullName = '\FakeVendor\Update' }
        )
    }

    # Each fake card names its item, so tests can see which items got one.
    function Get-CardNames($Cards) {
        @($Cards | ForEach-Object { $item = $_.Item; if ($item.PSObject.Properties['FullName']) { $item.FullName } elseif ($item.PSObject.Properties['ProcessId']) { "$($item.Name)#$($item.ProcessId)" } else { "$($item.Name)@$(if ($item.PSObject.Properties['Location']) { $item.Location })" } })
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BloatInfo' {
    BeforeEach {
        Mock -CommandName Test-BkIsWow64 -ModuleName BloatKiller -MockWith { $false }
        Mock -CommandName Invoke-BloatScan -ModuleName BloatKiller -MockWith { $script:Scan }
        Mock -CommandName Get-BkInstalledProgram -ModuleName BloatKiller -MockWith {
            [pscustomobject]@{ Name = 'Fake App' }
        }
        Mock -CommandName Get-BkInfoCard -ModuleName BloatKiller -MockWith {
            [pscustomobject]@{ PSTypeName = 'BloatKiller.InfoCard'; Item = $Item; ProgramCount = @($Program).Count; ScanUsed = $Scan }
        }
    }

    Context 'by name' {
        It 'matches every kind, by name, display name or task path, with wildcards' {
            Get-CardNames (Get-BloatInfo -Name 'FakeUpdater*' -Scan $Scan) |
                Should -Be @('fakeupdater.exe#1001', 'FakeUpdaterSvc@', 'FakeUpdater@HKLM Run', 'FakeUpdater@HKCU Run')
            Get-CardNames (Get-BloatInfo -Name 'Fake Other' -Scan $Scan) | Should -Be @('FakeOther@')
            Get-CardNames (Get-BloatInfo -Name '\FakeVendor\*' -Scan $Scan) | Should -Be @('\FakeVendor\Update')
            Get-CardNames (Get-BloatInfo -Name 'update' -Scan $Scan) | Should -Be @('\FakeVendor\Update')
        }

        It 'gives one card for running copies of one program, but one per process when the path is unknown' {
            Get-CardNames (Get-BloatInfo -Name 'fakeupdater.exe' -Scan $Scan) | Should -Be @('fakeupdater.exe#1001')
            Get-CardNames (Get-BloatInfo -Name 'fakehidden.exe' -Scan $Scan) | Should -Be @('fakehidden.exe#1003', 'fakehidden.exe#1004')
        }

        It 'gives one card for an item two names match' {
            Get-CardNames (Get-BloatInfo -Name 'FakeUpdaterSvc', 'Fake Updater*' -Scan $Scan) | Should -Be @('FakeUpdaterSvc@')
        }

        It 'reports a name with no match, and still answers the others' {
            $cards = Get-BloatInfo -Name 'NoSuchFake', 'FakeOther' -Scan $Scan -ErrorVariable problems -ErrorAction SilentlyContinue
            Get-CardNames $cards | Should -Be @('FakeOther@')
            $problems.Count | Should -Be 1
            "$($problems[0])" | Should -Match "Nothing named 'NoSuchFake'"
        }

        It 'uses the scan given, reads installed programs once and passes them to every card' {
            $cards = Get-BloatInfo -Name 'Fake*' -Scan $Scan
            @($cards | Where-Object { -not [object]::ReferenceEquals($_.ScanUsed, $Scan) }).Count | Should -Be 0
            @($cards | ForEach-Object ProgramCount | Select-Object -Unique) | Should -Be @(1)
            Should -Invoke Invoke-BloatScan -ModuleName BloatKiller -Times 0 -Exactly
            Should -Invoke Get-BkInstalledProgram -ModuleName BloatKiller -Times 1 -Exactly
        }

        It 'scans once first when no scan is given' {
            Get-CardNames (Get-BloatInfo -Name 'FakeOther', 'Update') | Should -Be @('FakeOther@', '\FakeVendor\Update')
            Should -Invoke Invoke-BloatScan -ModuleName BloatKiller -Times 1 -Exactly
        }
    }

    Context 'from the pipeline' {
        It 'gives one card per item, without scanning' {
            $cards = $Scan.Processes[0..1] | Get-BloatInfo -Scan $Scan
            Get-CardNames $cards | Should -Be @('fakeupdater.exe#1001', 'fakeupdater.exe#1002')
            Should -Invoke Invoke-BloatScan -ModuleName BloatKiller -Times 0 -Exactly
            Should -Invoke Get-BkInstalledProgram -ModuleName BloatKiller -Times 1 -Exactly
        }
    }

    Context 'the card on screen' {
        BeforeAll {
            $proc = New-BkFakeScanItem 'BloatKiller.Process' @{
                ProcessId = 1001; Name = 'fakeupdater.exe'; CpuPercent = 2.5; CpuAveragePercent = 0.4; PrivateMB = 12.3; Uptime = [timespan]'1.02:03:00'
            }
            $script:Card = [pscustomobject]@{
                PSTypeName    = 'BloatKiller.InfoCard'
                Kind          = 'Process'
                Name          = 'fakeupdater.exe'
                Item          = $proc
                File          = [pscustomobject]@{ Path = 'C:\Program Files\FakeVendor\fakeupdater.exe'; Description = 'Fake Updater'; Company = 'FakeVendor'; Version = '1.2.3'; SignatureStatus = 'Valid'; Signer = 'FakeVendor Inc'; Sha256 = 'ABC123' }
                Origin        = [pscustomobject]@{ Kind = 'Program'; Name = 'Fake App'; Version = '1.2'; Publisher = 'FakeVendor'; Scope = 'Machine' }
                StartMethods  = [pscustomobject]@{
                    Services       = @([pscustomobject]@{ Name = 'FakeUpdaterSvc'; StartType = 'Automatic'; Account = 'LocalSystem' })
                    StartupItems   = @([pscustomobject]@{ Name = 'FakeUpdater'; Location = 'HKLM Run'; IsEnabled = $false })
                    ScheduledTasks = @([pscustomobject]@{ FullName = '\FakeVendor\Update'; State = 'Ready' })
                }
                TaskRuns      = @([pscustomobject]@{ Task = '\FakeVendor\Update'; RunInfo = [pscustomobject]@{ LastRunTime = $null; LastResultMeaning = 'Has not run yet'; LastResultHex = '0x00041303'; NextRunTime = $null }; Error = $null })
                Processes     = @([pscustomobject]@{
                        Process = $proc; Owner = $null; OwnerError = 'Fake: access denied'
                        Lineage = [pscustomobject]@{ Ancestors = @([pscustomobject]@{ Name = 'services.exe' }); ParentMissing = $false; Children = @() }
                        Network = [pscustomobject]@{ Listening = @([pscustomobject]@{ NetworkReachable = $true }, [pscustomobject]@{ NetworkReachable = $false }); Connections = @([pscustomobject]@{ IsLoopback = $false }) }
                        NetworkError = $null
                        HostedServices = @([pscustomobject]@{ Name = 'FakeUpdaterSvc' })
                    })
                KnowledgeBase = 'Not assessed yet (Phase 3)'
                Verdict       = 'Not assessed yet (Phase 3)'
                Notes         = @('WMI event subscriptions are not checked: fake note.')
            }
            $script:Text = $Card | Out-String -Width 400
        }

        It 'shows <Label>' -ForEach @(
            @{ Label = 'the file'; Expected = 'C:\Program Files\FakeVendor\fakeupdater.exe' }
            @{ Label = 'identity'; Expected = 'Fake Updater | FakeVendor | 1.2.3' }
            @{ Label = 'the signature'; Expected = 'Valid, signed by FakeVendor Inc' }
            @{ Label = 'the hash'; Expected = 'ABC123' }
            @{ Label = 'the origin'; Expected = 'Fake App 1.2 (FakeVendor); Program, Machine' }
            @{ Label = 'a service start'; Expected = 'Service FakeUpdaterSvc (Automatic, as LocalSystem)' }
            @{ Label = 'a startup start'; Expected = 'Startup FakeUpdater (HKLM Run, disabled)' }
            @{ Label = 'a task start with its runs'; Expected = 'Task \FakeVendor\Update (Ready; last run never, Has not run yet; next none)' }
            @{ Label = 'the running copy'; Expected = 'PID 1001: CPU 2.5% now, 0.4% average; 12.3 MB private; up 1d 02h03; owner unknown: Fake: access denied' }
            @{ Label = 'the lineage'; Expected = 'PID 1001: services.exe > fakeupdater.exe; 0 children' }
            @{ Label = 'the network'; Expected = 'PID 1001: 2 ports listening (1 open to the network); 1 connections (1 to other computers)' }
            @{ Label = 'hosted services'; Expected = 'PID 1001: FakeUpdaterSvc' }
            @{ Label = 'the placeholders'; Expected = 'Not assessed yet (Phase 3)' }
            @{ Label = 'the notes'; Expected = 'WMI event subscriptions are not checked: fake note.' }
        ) {
            $Text | Should -BeLike "*$([WildcardPattern]::Escape($Expected))*"
        }

        It 'says when nothing starts it and it isn''t running' {
            $bare = $Card.PSObject.Copy()
            $bare.StartMethods = [pscustomobject]@{ Services = @(); StartupItems = @(); ScheduledTasks = @() }
            $bare.Processes = @()
            $bare.Origin = $null
            $text = $bare | Out-String -Width 400
            $text | Should -BeLike '*No start entry found*'
            $text | Should -BeLike '*Not running*'
            $text | Should -BeLike '*No installed program or Store package found*'
        }
    }

    Context '32-bit PowerShell on 64-bit Windows' {
        It 'refuses before scanning or reading anything' {
            Mock -CommandName Test-BkIsWow64 -ModuleName BloatKiller -MockWith { $true }
            { Get-BloatInfo -Name 'FakeOther' } | Should -Throw -ExpectedMessage 'Get-BloatInfo must run in 64-bit PowerShell*'
            Should -Invoke Invoke-BloatScan -ModuleName BloatKiller -Times 0 -Exactly
            Should -Invoke Get-BkInstalledProgram -ModuleName BloatKiller -Times 0 -Exactly
        }
    }
}
