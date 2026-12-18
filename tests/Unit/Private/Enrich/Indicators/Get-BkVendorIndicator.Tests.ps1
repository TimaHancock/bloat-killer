<#
    Tests for Get-BkVendorIndicator. Cards, scans and installed programs are
    made up. Disk and registry are faked to throw, so any search for a
    program (a bare name in the scan) fails loudly.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    $shared = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared'
    . (Join-Path -Path $shared -ChildPath 'New-BkFakeScanItem.ps1')
    . (Join-Path -Path $shared -ChildPath 'New-BkFakeCard.ps1')
    . (Join-Path -Path $shared -ChildPath 'New-BkFakeRuleSet.ps1')
    . (Join-Path -Path $shared -ChildPath 'New-BkFakeContext.ps1')

    # The card's File and Origin, with only what this family reads.
    function New-Card($Signer = 'FakeVendor Inc', $Company = 'FakeVendor', $Status = 'Valid', $Origin = $null) {
        $card = New-BkFakeCard
        $card.File.Signer = $Signer
        $card.File.Company = $Company
        $card.File.SignatureStatus = $Status
        if ($null -ne $Origin) { $card.Origin = $Origin }
        $card
    }
    function New-Program($Name, $Publisher, $Date, $IsHidden = $false) {
        [pscustomobject]@{ PSTypeName = 'BloatKiller.InstalledProgram'; Name = $Name; Publisher = $Publisher; InstallDate = $Date; IsHidden = $IsHidden }
    }
    function New-Scan($Services = @(), $Startups = @(), $Tasks = @(), $Categories = @('Process', 'Service', 'Startup', 'ScheduledTask')) {
        [pscustomobject]@{
            PSTypeName = 'BloatKiller.ScanResult'; Categories = [string[]]$Categories
            Processes = @(); Services = @($Services); StartupItems = @($Startups); ScheduledTasks = @($Tasks)
        }
    }
    function New-Svc($Path, $StartType = 'Automatic') { New-BkFakeScanItem 'BloatKiller.Service' @{ Name = 'FakeSvc'; ExecutablePath = $Path; ServiceDll = $null; StartType = $StartType } }
    function New-Run($Path, $IsEnabled = $true) { New-BkFakeScanItem 'BloatKiller.StartupItem' @{ Name = 'FakeRun'; ExecutablePath = $Path; IsEnabled = $IsEnabled } }
    function New-Tsk($Path, $IsEnabled = $true) {
        New-BkFakeScanItem 'BloatKiller.ScheduledTask' @{ FullName = '\FakeVendor\Update'; IsEnabled = $IsEnabled; Actions = @([pscustomobject]@{ Type = 'Exec'; ExecutablePath = $Path }) }
    }
    function Invoke-Vendor($Card, $Context = (New-BkFakeContext)) {
        InModuleScope BloatKiller -Parameters @{ Card = $Card; Context = $Context } {
            param($Card, $Context)
            @(Get-BkVendorIndicator -Card $Card -Context $Context)
        }
    }
    $script:Folder = 'C:\Program Files\FakeVendor'
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkVendorIndicator' {
    BeforeAll {
        Mock -CommandName Get-BkFileItem -ModuleName BloatKiller -MockWith { throw 'Test touched the disk' }
        Mock -CommandName Read-BkRegistryKey -ModuleName BloatKiller -MockWith { throw 'Test read the registry' }
        Mock -CommandName Resolve-BkExecutablePath -ModuleName BloatKiller -MockWith { throw 'Test searched for a program' }
    }

    Context 'signer against claimed company' {
        It 'the same vendor in different words is no mismatch: <Signer> / <Company>' -ForEach @(
            @{ Signer = 'Microsoft Windows'; Company = 'Microsoft Corporation' }
            @{ Signer = 'Adobe Systems Incorporated'; Company = 'Adobe Inc.' }
        ) {
            Invoke-Vendor (New-Card -Signer $Signer -Company $Company) | Should -BeNullOrEmpty
        }

        It 'different vendors give SignerMismatch, Medium, Malicious, naming both' {
            $r = Invoke-Vendor (New-Card -Signer 'FakeSigner Ltd' -Company 'Microsoft Corporation')
            $r.Count | Should -Be 1
            $r[0].PSObject.TypeNames | Should -Contain 'BloatKiller.Indicator'
            $r[0].Id | Should -Be 'Vendor.SignerMismatch'
            $r[0].Severity | Should -Be 'Medium'
            $r[0].Category | Should -Be 'Malicious'
            $r[0].Reason | Should -BeLike "*'FakeSigner Ltd'*'Microsoft Corporation'*"
        }

        It 'a signature that is not valid gives nothing' {
            Invoke-Vendor (New-Card -Signer 'FakeSigner Ltd' -Company 'Microsoft Corporation' -Status 'NotSigned') | Should -BeNullOrEmpty
        }

        It 'no company gives nothing' {
            Invoke-Vendor (New-Card -Signer 'FakeSigner Ltd' -Company $null) | Should -BeNullOrEmpty
        }
    }

    Context 'belt and braces' {
        BeforeAll {
            $script:Inside = "$Folder\fake.exe"
            function Invoke-Belt($Card = (New-Card), $Scan = (New-Scan -Services (New-Svc $Inside) -Startups (New-Run $Inside) -Tasks (New-Tsk $Inside))) {
                Invoke-Vendor $Card (New-BkFakeContext -Scan $Scan)
            }
        }

        It 'an enabled service, task and startup entry in the install folder give BeltAndBraces, Low, Bloat' {
            $r = Invoke-Belt
            $r.Count | Should -Be 1
            $r[0].Id | Should -Be 'Vendor.BeltAndBraces'
            $r[0].Severity | Should -Be 'Low'
            $r[0].Category | Should -Be 'Bloat'
            $r[0].Reason | Should -BeLike '*Fake App*a service, a scheduled task and a startup entry*'
            $r[0].Detail | Should -BeLike '*FakeSvc*'
        }

        It 'a disabled task gives nothing' {
            Invoke-Belt -Scan (New-Scan -Services (New-Svc $Inside) -Startups (New-Run $Inside) -Tasks (New-Tsk $Inside $false)) | Should -BeNullOrEmpty
        }

        It 'a disabled service gives nothing' {
            Invoke-Belt -Scan (New-Scan -Services (New-Svc $Inside 'Disabled') -Startups (New-Run $Inside) -Tasks (New-Tsk $Inside)) | Should -BeNullOrEmpty
        }

        It 'a startup entry in a folder that only starts the same way gives nothing (folder ends at a backslash)' {
            Invoke-Belt -Scan (New-Scan -Services (New-Svc $Inside) -Startups (New-Run 'C:\Program Files\FakeVendor2\fake.exe') -Tasks (New-Tsk $Inside)) | Should -BeNullOrEmpty
        }

        It 'a Microsoft program gives nothing' {
            Invoke-Belt -Card (New-Card -Signer 'Microsoft Corporation' -Company 'Microsoft Corporation') | Should -BeNullOrEmpty
        }

        It 'a card with no file details gives nothing' {
            $card = New-Card
            $card.File = $null
            Invoke-Belt -Card $card | Should -BeNullOrEmpty
        }

        It 'a scan without the Startup category gives nothing' {
            Invoke-Belt -Scan (New-Scan -Services (New-Svc $Inside) -Startups (New-Run $Inside) -Tasks (New-Tsk $Inside) -Categories @('Process', 'Service', 'ScheduledTask')) | Should -BeNullOrEmpty
        }

        It 'a program that is not an installed program gives nothing' {
            $card = New-Card -Origin ([pscustomobject]@{ Kind = 'StorePackage'; Name = 'Fake'; Publisher = 'FakeVendor'; InstallDate = $null; InstallLocation = $Folder })
            Invoke-Belt -Card $card | Should -BeNullOrEmpty
        }

        It 'a scan entry with a bare program name is left out without any disk access' {
            Invoke-Belt -Scan (New-Scan -Services (New-Svc 'fake.exe') -Startups (New-Run $Inside) -Tasks (New-Tsk $Inside)) | Should -BeNullOrEmpty
            Should -Invoke Resolve-BkExecutablePath -ModuleName BloatKiller -Times 0 -Exactly
        }
    }

    Context 'bundled' {
        BeforeAll {
            $script:Day = [datetime]'2026-01-10'
            $script:Early = New-Program 'Old App' 'OldVendor' ([datetime]'2025-06-01')
            $script:Mine = New-Program 'Fake App' 'FakeVendor' $Day
            function Invoke-Bundled($Others, $Card = (New-Card -Origin (& $CardOrigin $Day)), $Programs = $null) {
                if ($null -eq $Programs) { $Programs = @($Early, $Mine) + @($Others) }
                Invoke-Vendor $Card (New-BkFakeContext -InstalledPrograms $Programs)
            }
            $script:CardOrigin = { param($Date) [pscustomobject]@{ Kind = 'Program'; Name = 'Fake App'; Publisher = 'FakeVendor'; InstallDate = $Date; InstallLocation = $Folder } }
        }

        It 'one other program from another publisher the same day gives Bundled, Low, Pup, naming it' {
            $r = Invoke-Bundled (New-Program 'Other App' 'OtherVendor' $Day)
            $r.Count | Should -Be 1
            $r[0].Id | Should -Be 'Vendor.Bundled'
            $r[0].Severity | Should -Be 'Low'
            $r[0].Category | Should -Be 'Pup'
            $r[0].Reason | Should -BeLike '*Other App*'
        }

        It 'the same publisher in other words gives nothing' {
            Invoke-Bundled (New-Program 'Other App' 'FakeVendor, Inc.' $Day) | Should -BeNullOrEmpty
        }

        It 'four others give nothing (a limit, not a hit)' {
            Invoke-Bundled @(1..4 | ForEach-Object { New-Program "Other App $_" "OtherVendor$_" $Day }) | Should -BeNullOrEmpty
        }

        It 'three others still give Bundled' {
            (Invoke-Bundled @(1..3 | ForEach-Object { New-Program "Other App $_" "OtherVendor$_" $Day })).Id | Should -Be @('Vendor.Bundled')
        }

        It 'a hidden other gives nothing' {
            Invoke-Bundled (New-Program 'Other App' 'OtherVendor' $Day $true) | Should -BeNullOrEmpty
        }

        It 'another day gives nothing' {
            Invoke-Bundled (New-Program 'Other App' 'OtherVendor' ($Day.AddDays(1))) | Should -BeNullOrEmpty
        }

        It 'the earliest install day of all programs gives nothing (a new PC)' {
            $programs = @($Mine, (New-Program 'Other App' 'OtherVendor' $Day), (New-Program 'Later App' 'LaterVendor' ($Day.AddDays(30))))
            Invoke-Bundled $null -Programs $programs | Should -BeNullOrEmpty
        }

        It 'an empty installed-programs list gives nothing' {
            Invoke-Bundled $null -Programs @() | Should -BeNullOrEmpty
        }

        It 'no install date gives nothing' {
            Invoke-Bundled (New-Program 'Other App' 'OtherVendor' $Day) -Card (New-Card -Origin (& $CardOrigin $null)) | Should -BeNullOrEmpty
        }

        It 'a Store package gives nothing' {
            $store = [pscustomobject]@{ Kind = 'StorePackage'; Name = 'Fake App'; Publisher = 'FakeVendor'; InstallDate = $Day; InstallLocation = $null }
            Invoke-Bundled (New-Program 'Other App' 'OtherVendor' $Day) -Card (New-Card -Origin $store) | Should -BeNullOrEmpty
        }
    }

    Context 'contract' {
        It 'gives indicators in the family order, one per Id, all prefixed Vendor.' {
            $inside = "$Folder\fake.exe"
            $scan = New-Scan -Services (New-Svc $inside) -Startups (New-Run $inside) -Tasks (New-Tsk $inside)
            $programs = @((New-Program 'Old App' 'OldVendor' ([datetime]'2025-06-01')), (New-Program 'Other App' 'OtherVendor' ([datetime]'2026-01-02')))
            $r = Invoke-Vendor (New-Card -Signer 'FakeSigner Ltd' -Company 'FakeVendor') (New-BkFakeContext -Scan $scan -InstalledPrograms $programs)
            $r.Id | Should -Be @('Vendor.SignerMismatch', 'Vendor.BeltAndBraces', 'Vendor.Bundled')
        }
    }
}
