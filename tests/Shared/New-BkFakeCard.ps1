<#
    Shared test helper (dot-source it in BeforeAll, after New-BkFakeScanItem.ps1). Not a test file itself.
#>

function New-BkFakeCard {
    <#
    .SYNOPSIS
        Builds a made-up context card with every section filled, as Get-BloatInfo would return it.

    .DESCRIPTION
        A new card each call, so a test can change it freely. Process 1001
        (fakeupdater.exe) runs with an owner Windows refused, one network
        listener open to the network and one remote connection.
    #>
    $proc = New-BkFakeScanItem 'BloatKiller.Process' @{
        ProcessId = 1001; Name = 'fakeupdater.exe'; CommandLine = '"C:\Program Files\FakeVendor\fakeupdater.exe" /background'
        CpuPercent = 2.5; CpuAveragePercent = 0.4; WorkingSetMB = 20.5; PrivateMB = 12.3; HandleCount = 300; ThreadCount = 12; Uptime = [timespan]'1.02:03:00'
    }
    [pscustomobject]@{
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
}
