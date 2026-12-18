<#
    Tests for Get-BkKnowledgeEntry. Fake rule sets and made-up cards only; the
    contract test reads the repo's own shipped rule files (no system access).
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    $script:ModuleBase = (Get-Module -Name BloatKiller).ModuleBase
    . (Join-Path $PSScriptRoot '..\..\..\Shared\New-BkFakeScanItem.ps1')
    . (Join-Path $PSScriptRoot '..\..\..\Shared\New-BkFakeCard.ps1')
    . (Join-Path $PSScriptRoot '..\..\..\Shared\New-BkFakeRuleSet.ps1')

    # A small card: only the fields the matcher reads.
    function New-Card {
        param(
            [string] $Kind = 'Process', [string] $Name = 'fakeapp.exe', [string] $ItemPath = 'C:\Program Files\Fake\fakeapp.exe',
            $File = 'default', [string[]] $Services = @(), [string[]] $Tasks = @(), [string[]] $Hosted = @()
        )
        $item = [pscustomobject]@{ Name = $Name; FullName = $Name; Path = $ItemPath }
        if ($File -eq 'default') {
            $File = [pscustomobject]@{ Path = $ItemPath; FileName = 'fakeapp.exe'; Product = $null; Company = $null; Signer = $null; SignatureStatus = 'NotSigned' }
        }
        [pscustomobject]@{
            Kind         = $Kind
            Item         = $item
            File         = $File
            StartMethods = [pscustomobject]@{
                Services       = @($Services | ForEach-Object { [pscustomobject]@{ Name = $_ } })
                ScheduledTasks = @($Tasks | ForEach-Object { [pscustomobject]@{ FullName = $_ } })
            }
            Processes    = @([pscustomobject]@{ HostedServices = @($Hosted | ForEach-Object { [pscustomobject]@{ Name = $_ } }) })
        }
    }

    function New-File {
        param([string] $Path = 'C:\Program Files\Fake\fakeapp.exe', [string] $FileName = 'fakeapp.exe', $Product = $null, $Company = $null, $Signer = $null, [string] $Status = 'NotSigned')
        [pscustomobject]@{ Path = $Path; FileName = $FileName; Product = $Product; Company = $Company; Signer = $Signer; SignatureStatus = $Status }
    }

    function Invoke-Entry {
        param($Card, $Rules = (New-BkFakeRuleSet))
        InModuleScope BloatKiller -Parameters @{ Card = $Card; Rules = $Rules } {
            param($Card, $Rules)
            Get-BkKnowledgeEntry -Card $Card -Rules $Rules
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkKnowledgeEntry' {
    Context 'key contract' {
        It 'ranks exactly the match keys the loader produces' {
            $keys = InModuleScope BloatKiller {
                $rules = Get-BkRuleSet
                $rules.KnownBloat[0].Match.PSObject.Properties.Name
            }
            $rank = InModuleScope BloatKiller {
                # The function's own list, read from its source.
                $text = (Get-Command Get-BkKnowledgeEntry).ScriptBlock.ToString()
                [regex]::Match($text, '\$keyRank = @\((.+?)\)').Groups[1].Value -split ',\s*' | ForEach-Object { $_.Trim("' ") }
            }
            $rank | Sort-Object | Should -Be ($keys | Sort-Object)
        }
    }

    Context 'core processes' {
        It 'protects <Case>' -ForEach @(
            @{ Case = 'lsass.exe in System32'; Path = 'C:\Windows\System32\lsass.exe' }
            @{ Case = 'the same with other case'; Path = 'C:\WINDOWS\system32\LSASS.EXE' }
        ) {
            $entry = Invoke-Entry (New-Card -Path $Path -ItemPath $Path -File $null)
            $entry.List | Should -Be 'Protected'
            $entry.MatchedKey | Should -Be 'CoreProcess'
            $entry.Id | Should -Be 'lsass.exe'
            $entry.Description | Should -Be 'A core Windows process.'
        }

        It 'does not protect a core name in another folder' {
            Invoke-Entry (New-Card -ItemPath 'C:\Users\Public\lsass.exe' -File $null) | Should -BeNullOrEmpty
        }

        It 'does not protect a scheduled task that runs explorer.exe' {
            $card = New-Card -Kind ScheduledTask -ItemPath 'C:\Windows\explorer.exe' -File $null
            Invoke-Entry $card | Should -BeNullOrEmpty
        }
    }

    Context 'protected proof' {
        BeforeAll {
            $script:Rules = New-BkFakeRuleSet -KnownBloat @() -Protected @(
                @{ Id = 'sig-only'; Match = @{ FileName = 'fakeshield.exe' }; Signer = 'FakeShield Security Ltd' }
                @{ Id = 'both'; Match = @{ FileName = 'both.exe' }; Signer = 'FakeShield Security Ltd'; Folder = 'C:\Program Files\FakeShield' }
                @{ Id = 'folder-only'; Match = @{ FileName = 'folder.exe' }; Folder = 'C:\Program Files\FakeFolder' }
                @{ Id = 'svc'; Match = @{ ServiceName = 'FakeShieldSvc' }; Signer = 'FakeShield Security Ltd' }
                @{ Id = 'task'; Match = @{ TaskPath = '\FakeShield\*' }; Signer = 'FakeShield Security Ltd' }
                @{ Id = 'prod'; Match = @{ Product = 'FakeShield Suite' }; Signer = 'FakeShield Security Ltd' }
            )
            $script:Good = 'FakeShield Security Ltd'
        }

        It 'protects a valid signature by the listed signer' {
            $file = New-File -FileName 'fakeshield.exe' -Signer $Good -Status 'Valid'
            (Invoke-Entry (New-Card -File $file) $Rules).Id | Should -Be 'sig-only'
        }

        It 'does not protect another signer' {
            $file = New-File -FileName 'fakeshield.exe' -Signer 'Someone Else' -Status 'Valid'
            Invoke-Entry (New-Card -File $file) $Rules | Should -BeNullOrEmpty
        }

        It 'does not protect the right signer with a bad signature' {
            $file = New-File -FileName 'fakeshield.exe' -Signer $Good -Status 'HashMismatch'
            Invoke-Entry (New-Card -File $file) $Rules | Should -BeNullOrEmpty
        }

        It 'does not protect the right signer in the wrong folder' {
            $file = New-File -Path 'C:\Users\Public\both.exe' -FileName 'both.exe' -Signer $Good -Status 'Valid'
            Invoke-Entry (New-Card -File $file) $Rules | Should -BeNullOrEmpty
        }

        It 'protects the right signer below the folder' {
            $file = New-File -Path 'C:\Program Files\FakeShield\bin\x.exe' -FileName 'both.exe' -Signer $Good -Status 'Valid'
            (Invoke-Entry (New-Card -File $file) $Rules).Id | Should -Be 'both'
        }

        It 'lets the folder decide when only a folder is listed' {
            $in = New-File -Path 'C:\Program Files\FakeFolder\folder.exe' -FileName 'folder.exe'
            $out = New-File -Path 'C:\Temp\folder.exe' -FileName 'folder.exe'
            (Invoke-Entry (New-Card -File $in) $Rules).Id | Should -Be 'folder-only'
            Invoke-Entry (New-Card -File $out) $Rules | Should -BeNullOrEmpty
        }

        It 'gives no proof without a file' {
            Invoke-Entry (New-Card -Kind Service -Name 'FakeShieldSvc' -File $null) $Rules | Should -BeNullOrEmpty
        }

        It 'matches by <Case>' -ForEach @(
            @{ Case = 'service name'; Card = { New-Card -Kind Service -Name 'FakeShieldSvc' -File (New-File -Signer 'FakeShield Security Ltd' -Status 'Valid') }; Id = 'svc'; Key = 'ServiceName' }
            @{ Case = 'task path'; Card = { New-Card -Kind ScheduledTask -Name '\FakeShield\Scan' -File (New-File -Signer 'FakeShield Security Ltd' -Status 'Valid') }; Id = 'task'; Key = 'TaskPath' }
            @{ Case = 'product'; Card = { New-Card -File (New-File -Product 'FakeShield Suite' -Signer 'FakeShield Security Ltd' -Status 'Valid') }; Id = 'prod'; Key = 'Product' }
            @{ Case = 'hosted service'; Card = { New-Card -Hosted 'FakeShieldSvc' -File (New-File -Signer 'FakeShield Security Ltd' -Status 'Valid') }; Id = 'svc'; Key = 'ServiceName' }
        ) {
            $entry = Invoke-Entry (& $Card) $Rules
            $entry.Id | Should -Be $Id
            $entry.MatchedKey | Should -Be $Key
        }
    }

    Context 'both lists' {
        It 'prefers a proven protected entry over a known-bloat entry' {
            $rules = New-BkFakeRuleSet `
                -KnownBloat @(@{ Id = 'bloat'; Match = @{ ServiceName = 'FakeShieldSvc' } }) `
                -Protected @(@{ Id = 'prot'; Match = @{ FileName = 'fakeshield.exe' }; Signer = 'FakeShield Security Ltd' })
            $file = New-File -FileName 'fakeshield.exe' -Signer 'FakeShield Security Ltd' -Status 'Valid'
            $entry = Invoke-Entry (New-Card -Kind Service -Name 'FakeShieldSvc' -File $file) $rules
            $entry.List | Should -Be 'Protected'
            $entry.Id | Should -Be 'prot'
        }

        It 'falls through to known-bloat when the proof fails' {
            $rules = New-BkFakeRuleSet `
                -KnownBloat @(@{ Id = 'bloat'; Match = @{ FileName = 'fakeshield.exe' } }) `
                -Protected @(@{ Id = 'prot'; Match = @{ FileName = 'fakeshield.exe' }; Signer = 'FakeShield Security Ltd' })
            $entry = Invoke-Entry (New-Card -File (New-File -FileName 'fakeshield.exe')) $rules
            $entry.List | Should -Be 'KnownBloat'
            $entry.Id | Should -Be 'bloat'
        }
    }

    Context 'known-bloat ranking' {
        It 'prefers the more specific key and lists the other' {
            $rules = New-BkFakeRuleSet -Protected @() -KnownBloat @(
                @{ Id = 'A'; Match = @{ Company = 'FakeVendor' } }
                @{ Id = 'B'; Match = @{ ServiceName = 'FakeSvc' } }
            )
            $card = New-Card -Kind Service -Name 'FakeSvc' -File (New-File -Company 'FakeVendor')
            $entry = Invoke-Entry $card $rules
            $entry.Id | Should -Be 'B'
            $entry.MatchedKey | Should -Be 'ServiceName'
            $entry.OtherMatches | Should -Be @('A')
        }

        It 'prefers the earlier entry for the same key' {
            $rules = New-BkFakeRuleSet -Protected @() -KnownBloat @(
                @{ Id = 'first'; Match = @{ Company = 'FakeVendor' } }
                @{ Id = 'second'; Match = @{ Company = 'Fake*' } }
            )
            $entry = Invoke-Entry (New-Card -File (New-File -Company 'FakeVendor')) $rules
            $entry.Id | Should -Be 'first'
            $entry.OtherMatches | Should -Be @('second')
        }

        It 'matches a wildcard against the product' {
            $rules = New-BkFakeRuleSet -Protected @() -KnownBloat @(@{ Id = 'driver'; Match = @{ Product = '*driver updater*' } })
            (Invoke-Entry (New-Card -File (New-File -Product 'Fake Driver Updater Pro')) $rules).Id | Should -Be 'driver'
        }

        It 'returns nothing when no entry matches' {
            Invoke-Entry (New-Card) | Should -BeNullOrEmpty
        }
    }

    Context 'entry shape' {
        It 'has every property, in order, for <List>' -ForEach @(
            @{ List = 'Protected' }
            @{ List = 'KnownBloat' }
        ) {
            $rules = New-BkFakeRuleSet -KnownBloat @(@{ Id = 'b'; Category = 'Pup'; Match = @{ FileName = 'x.exe' }; Description = 'D'; SafeToDisable = $false; Action = 'Act'; Notes = 'N' }) `
                -Protected @(@{ Id = 'p'; Match = @{ FileName = 'x.exe' }; Description = 'PD' })
            $file = New-File -FileName 'x.exe'
            if ($List -eq 'KnownBloat') { $rules.Protected = @() }
            $entry = Invoke-Entry (New-Card -File $file) $rules
            $entry.PSObject.Properties.Name | Should -Be @('List', 'Id', 'Category', 'Description', 'SafeToDisable', 'Action', 'Notes', 'MatchedKey', 'MatchedValue', 'OtherMatches')
            $entry.List | Should -Be $List
            $entry.MatchedValue | Should -Be 'x.exe'
            @($entry.OtherMatches).Count | Should -Be 0
            if ($List -eq 'KnownBloat') {
                $entry.Id | Should -Be 'b'; $entry.Category | Should -Be 'Pup'; $entry.Description | Should -Be 'D'
                $entry.SafeToDisable | Should -BeFalse; $entry.Action | Should -Be 'Act'; $entry.Notes | Should -Be 'N'
            } else {
                $entry.Id | Should -Be 'p'; $entry.Category | Should -BeNullOrEmpty; $entry.Description | Should -Be 'PD'
                $entry.SafeToDisable | Should -BeFalse; $entry.Action | Should -BeNullOrEmpty; $entry.Notes | Should -BeNullOrEmpty
            }
        }
    }
}
