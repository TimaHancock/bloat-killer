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
            New-BkFakeScanItem 'BloatKiller.Process' @{ ProcessId = 900; Name = 'svchost.exe'; Path = 'C:\Windows\System32\svchost.exe' }
            New-BkFakeScanItem 'BloatKiller.Process' @{ ProcessId = 901; Name = 'svchost.exe'; Path = 'C:\Windows\System32\svchost.exe' }
        )
        Services       = @(
            New-BkFakeScanItem 'BloatKiller.Service' @{ Name = 'FakeUpdaterSvc'; DisplayName = 'Fake Updater Service' }
            New-BkFakeScanItem 'BloatKiller.Service' @{ Name = 'FakeOther'; DisplayName = 'Fake Other' }
        )
        StartupItems   = @(
            # Same name and Location in two hives, as the collector reports them.
            New-BkFakeScanItem 'BloatKiller.StartupItem' @{ Name = 'FakeUpdater'; Location = 'Run'; Source = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' }
            New-BkFakeScanItem 'BloatKiller.StartupItem' @{ Name = 'FakeUpdater'; Location = 'Run'; Source = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' }
        )
        ScheduledTasks = @(
            New-BkFakeScanItem 'BloatKiller.ScheduledTask' @{ Name = 'Update'; FullName = '\FakeVendor\Update' }
        )
    }

    # Each fake card names its item, so tests can see which items got one.
    function Get-CardNames($Cards) {
        @($Cards | ForEach-Object { $item = $_.Item; if ($item.PSObject.Properties['FullName']) { $item.FullName } elseif ($item.PSObject.Properties['ProcessId']) { "$($item.Name)#$($item.ProcessId)" } else { "$($item.Name)@$(if ($item.PSObject.Properties['Source']) { ($item.Source -split ':')[0] })" } })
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
                Should -Be @('fakeupdater.exe#1001', 'FakeUpdaterSvc@', 'FakeUpdater@HKLM', 'FakeUpdater@HKCU')
            Get-CardNames (Get-BloatInfo -Name 'Fake Other' -Scan $Scan) | Should -Be @('FakeOther@')
            Get-CardNames (Get-BloatInfo -Name '\FakeVendor\*' -Scan $Scan) | Should -Be @('\FakeVendor\Update')
            Get-CardNames (Get-BloatInfo -Name 'update' -Scan $Scan) | Should -Be @('\FakeVendor\Update')
        }

        It 'gives one card for running copies of one program, but one per process when the path is unknown' {
            Get-CardNames (Get-BloatInfo -Name 'fakeupdater.exe' -Scan $Scan) | Should -Be @('fakeupdater.exe#1001')
            Get-CardNames (Get-BloatInfo -Name 'fakehidden.exe' -Scan $Scan) | Should -Be @('fakehidden.exe#1003', 'fakehidden.exe#1004')
        }

        It 'finds a process by its name without .exe' {
            Get-CardNames (Get-BloatInfo -Name 'fakehidden' -Scan $Scan) | Should -Be @('fakehidden.exe#1003', 'fakehidden.exe#1004')
            Get-CardNames (Get-BloatInfo -Name 'FakeUpdater' -Scan $Scan) | Should -Be @('fakeupdater.exe#1001', 'FakeUpdater@HKLM', 'FakeUpdater@HKCU')
        }

        It 'gives each copy of a host program its own card' {
            Get-CardNames (Get-BloatInfo -Name 'svchost' -Scan $Scan) | Should -Be @('svchost.exe#900', 'svchost.exe#901')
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

        It 'reports a pattern that is not valid, and still answers the others' {
            $cards = Get-BloatInfo -Name 'Fake[', 'FakeOther' -Scan $Scan -ErrorVariable problems -ErrorAction SilentlyContinue
            Get-CardNames $cards | Should -Be @('FakeOther@')
            # -ErrorVariable also collects exceptions the command catches; count what it writes.
            @($problems | Where-Object { "$_" -match 'not a valid name pattern|Nothing named|No card' }).Count | Should -Be 1
            @($problems | Where-Object { "$_" -match "'Fake\[' is not a valid name pattern" }).Count | Should -Be 1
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

        It 'reports an item it can''t describe, and goes on with the rest' {
            Mock -CommandName Get-BkInfoCard -ModuleName BloatKiller -MockWith {
                if ($Item.Name -eq 'NotAScanRow') { throw 'Not a scan item (fake)' }
                [pscustomobject]@{ PSTypeName = 'BloatKiller.InfoCard'; Item = $Item }
            }
            $cards = @([pscustomobject]@{ Name = 'NotAScanRow' }, $Scan.Services[1]) | Get-BloatInfo -Scan $Scan -ErrorVariable problems -ErrorAction SilentlyContinue
            Get-CardNames $cards | Should -Be @('FakeOther@')
            # -ErrorVariable also collects exceptions the command catches; count what it writes.
            @($problems | Where-Object { "$_" -match 'not a valid name pattern|Nothing named|No card' }).Count | Should -Be 1
            @($problems | Where-Object { "$_" -match 'No card for this item: Not a scan item \(fake\)' }).Count | Should -Be 1
        }
    }

    Context 'the card on screen' {
        BeforeAll {
            $proc = New-BkFakeScanItem 'BloatKiller.Process' @{
                ProcessId = 1001; Name = 'fakeupdater.exe'; CommandLine = '"C:\Program Files\FakeVendor\fakeupdater.exe" /background'
                CpuPercent = 2.5; CpuAveragePercent = 0.4; WorkingSetMB = 20.5; PrivateMB = 12.3; HandleCount = 300; ThreadCount = 12; Uptime = [timespan]'1.02:03:00'
            }
            $script:Card = [pscustomobject]@{
                PSTypeName    = 'BloatKiller.InfoCard'
                Kind          = 'Process'
                Name          = 'fakeupdater.exe'
                Item          = $proc
                File          = [pscustomobject]@{
                    Path = 'C:\Program Files\FakeVendor\fakeupdater.exe'; FileName = 'fakeupdater.exe'; Exists = $true; Description = 'Fake Updater'; Product = 'Fake App'
                    Company = 'FakeVendor'; Version = '1.2.3'; OriginalFilename = 'fakeupd.exe'; SizeKB = 512; CreatedAt = [datetime]'2026-01-02'; ModifiedAt = [datetime]'2026-03-04'
                    SignatureStatus = 'Valid'; SignatureType = 'Authenticode'; Signer = 'FakeVendor Inc'; Issuer = 'Fake CA'; TimeStamper = 'Fake TSA'; Sha256 = 'ABC123'
                }
                Origin        = [pscustomobject]@{ Kind = 'Program'; Name = 'Fake App'; Version = '1.2'; Publisher = 'FakeVendor'; Scope = 'Machine'; InstallDate = [datetime]'2026-01-02'; InstallLocation = 'C:\Program Files\FakeVendor'; IsMsi = $true; PackageFullName = $null; PackageFamilyName = $null }
                StartMethods  = [pscustomobject]@{
                    Services       = @([pscustomobject]@{ Name = 'FakeUpdaterSvc'; StartType = 'Automatic'; Account = 'LocalSystem' })
                    StartupItems   = @([pscustomobject]@{ Name = 'FakeUpdater'; Location = 'HKLM Run'; IsEnabled = $false })
                    ScheduledTasks = @([pscustomobject]@{ FullName = '\FakeVendor\Update'; State = 'Ready'; Triggers = @([pscustomobject]@{ Type = 'Logon' }, [pscustomobject]@{ Type = 'Daily' }) })
                }
                TaskRuns      = @([pscustomobject]@{ Task = '\FakeVendor\Update'; RunInfo = [pscustomobject]@{ LastRunTime = $null; LastResultMeaning = 'Has not run yet'; LastResultHex = '0x00041303'; NextRunTime = $null }; Error = $null })
                Processes     = @([pscustomobject]@{
                        Process = $proc; Owner = $null; OwnerError = 'Fake: access denied'
                        Lineage = [pscustomobject]@{ Ancestors = @([pscustomobject]@{ Name = 'services.exe' }); ParentMissing = $false; Children = @(1..7 | ForEach-Object { [pscustomobject]@{ Name = 'fakechild.exe'; ProcessId = 2000 + $_ } }) }
                        Network = [pscustomobject]@{
                            Listening   = @([pscustomobject]@{ Protocol = 'TCP'; Port = 8080; NetworkReachable = $true }, [pscustomobject]@{ Protocol = 'TCP'; Port = 9000; NetworkReachable = $false })
                            Connections = @([pscustomobject]@{ RemoteAddress = '198.51.100.7'; RemotePort = 443; IsLoopback = $false }, [pscustomobject]@{ RemoteAddress = '127.0.0.1'; RemotePort = 9000; IsLoopback = $true })
                        }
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
            @{ Label = 'the command'; Expected = '"C:\Program Files\FakeVendor\fakeupdater.exe" /background' }
            @{ Label = 'the file'; Expected = 'C:\Program Files\FakeVendor\fakeupdater.exe' }
            @{ Label = 'identity'; Expected = 'Fake Updater | Fake App | FakeVendor | 1.2.3 | built as fakeupd.exe' }
            @{ Label = 'the file dates'; Expected = 'KB' }
            @{ Label = 'the signature'; Expected = 'Valid (Authenticode), signed by FakeVendor Inc, issued by Fake CA, timestamped by Fake TSA' }
            @{ Label = 'the hash'; Expected = 'ABC123' }
            @{ Label = 'the origin'; Expected = 'Fake App 1.2 (FakeVendor); Program, Machine; installed 2026-01-02; in C:\Program Files\FakeVendor; MSI' }
            @{ Label = 'a service start'; Expected = 'Service FakeUpdaterSvc (Automatic, as LocalSystem)' }
            @{ Label = 'a startup start'; Expected = 'Startup FakeUpdater (HKLM Run, disabled)' }
            @{ Label = 'a task start with triggers and runs'; Expected = 'Task \FakeVendor\Update (Ready; Logon, Daily; last run never, Has not run yet; next none)' }
            @{ Label = 'the running copy'; Expected = 'PID 1001: CPU 2.5% now, 0.4% average; 20.5 MB working set, 12.3 MB private; 300 handles, 12 threads; up 1d 02h03; owner unknown: Fake: access denied' }
            @{ Label = 'the lineage'; Expected = 'PID 1001: services.exe > fakeupdater.exe; children: fakechild.exe (2001), fakechild.exe (2002), fakechild.exe (2003), fakechild.exe (2004), fakechild.exe (2005) and 2 more' }
            @{ Label = 'the network counts'; Expected = 'PID 1001: 2 ports listening, 1 open to the network; 2 connections, 1 to other computers' }
            @{ Label = 'the open ports'; Expected = 'open: TCP 8080' }
            @{ Label = 'the remote addresses'; Expected = 'to: 198.51.100.7:443' }
            @{ Label = 'hosted services'; Expected = 'PID 1001: FakeUpdaterSvc' }
            @{ Label = 'the placeholders'; Expected = 'Not assessed yet (Phase 3)' }
            @{ Label = 'the notes'; Expected = 'WMI event subscriptions are not checked: fake note.' }
        ) {
            $Text | Should -BeLike "*$([WildcardPattern]::Escape($Expected))*"
        }

        It 'shows ? for values the scan could not read' {
            $unknown = $Card.PSObject.Copy()
            $proc = $Card.Processes[0].Process.PSObject.Copy()
            $proc.CpuPercent = $null
            $proc.Uptime = $null
            $copy = $Card.Processes[0].PSObject.Copy()
            $copy.Process = $proc
            $unknown.Processes = @($copy)
            ($unknown | Out-String -Width 400) | Should -BeLike '*CPU ?% now, 0.4% average;*; up ?; owner unknown*'
        }

        It 'says what runs when it runs through a host program' {
            $hosted = $Card.PSObject.Copy()
            $hosted.File = $null
            $hosted.StartMethods = [pscustomobject]@{ ViaHostProgram = $true; Services = @(); StartupItems = @(); ScheduledTasks = @() }
            ($hosted | Out-String -Width 400) | Should -BeLike '*runs through a host program: the Command says what runs*'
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
