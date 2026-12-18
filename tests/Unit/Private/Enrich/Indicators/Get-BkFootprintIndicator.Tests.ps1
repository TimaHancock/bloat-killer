<#
    Tests for Get-BkFootprintIndicator (no system access: it reads the card and
    the context it is given; "now" is the context's fixed 2026-01-15 10:00).
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeScanItem.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeCard.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeRuleSet.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeContext.ps1')

    # No owner, created long ago, with version info: nothing to report until a test changes it.
    function New-TestCard {
        param([AllowNull()] [object] $CreatedAt = [datetime]'2025-12-01', [switch] $Owned, [switch] $NoVersionInfo)
        $card = New-BkFakeCard
        $card.File.CreatedAt = $CreatedAt
        if (-not $Owned) { $card.Origin = $null }
        if ($NoVersionInfo) { $card.File.Description = $null; $card.File.Product = $null; $card.File.Company = $null; $card.File.Version = $null }
        $card
    }

    function Invoke-Footprint {
        param($Card, [switch] $NoPrograms)
        $programs = @()
        if (-not $NoPrograms) { $programs = @([pscustomobject]@{ Name = 'Fake App' }) }
        InModuleScope BloatKiller -Parameters @{ C = $Card; X = (New-BkFakeContext -InstalledPrograms $programs) } {
            param($C, $X)
            @(Get-BkFootprintIndicator -Card $C -Context $X)
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkFootprintIndicator' {
    Context 'recent' {
        It 'flags a file created 3 days before Now' {
            $r = @(Invoke-Footprint (New-TestCard -CreatedAt ([datetime]'2026-01-12')))
            $r.Id | Should -Be @('Footprint.Recent')
            $r[0].Category | Should -Be 'Malicious'
            $r[0].Severity | Should -Be 'Medium'
            $r[0].Detail | Should -BeLike '*2026*'
        }
        It 'gives nothing for a file created long ago' {
            Invoke-Footprint (New-TestCard -CreatedAt ([datetime]'2025-12-01')) | Should -BeNullOrEmpty
        }
        It 'counts a date after Now as recent' {
            (Invoke-Footprint (New-TestCard -CreatedAt ([datetime]'2026-02-01'))).Id | Should -Be @('Footprint.Recent')
        }
        It 'gives nothing when an installed program owns the file' {
            Invoke-Footprint (New-TestCard -CreatedAt ([datetime]'2026-01-12') -Owned) | Should -BeNullOrEmpty
        }
        It 'gives no Recent when CreatedAt is null' {
            Invoke-Footprint (New-TestCard -CreatedAt $null) | Should -BeNullOrEmpty
        }
    }

    Context 'hidden' {
        It 'flags a file with no version info and no owner' {
            $r = @(Invoke-Footprint (New-TestCard -NoVersionInfo))
            $r.Id | Should -Be @('Footprint.Hidden')
            $r[0].Category | Should -Be 'Malicious'
            $r[0].Severity | Should -Be 'Medium'
        }
        It 'gives nothing when only Version is set' {
            $c = New-TestCard -NoVersionInfo; $c.File.Version = '1.0'
            Invoke-Footprint $c | Should -BeNullOrEmpty
        }
        It 'gives nothing when only Description is set' {
            $c = New-TestCard -NoVersionInfo; $c.File.Description = 'Fake'
            Invoke-Footprint $c | Should -BeNullOrEmpty
        }
        It 'gives nothing when an installed program owns the file' {
            Invoke-Footprint (New-TestCard -NoVersionInfo -Owned) | Should -BeNullOrEmpty
        }
    }

    Context 'nothing to judge' {
        It 'gives nothing when the installed programs were not read' {
            Invoke-Footprint (New-TestCard -CreatedAt ([datetime]'2026-01-12') -NoVersionInfo) -NoPrograms | Should -BeNullOrEmpty
        }
        It 'gives nothing when File is null' {
            $c = New-TestCard; $c.File = $null
            Invoke-Footprint $c | Should -BeNullOrEmpty
        }
        It 'gives nothing when Exists is false' {
            $c = New-TestCard -CreatedAt ([datetime]'2026-01-12') -NoVersionInfo; $c.File.Exists = $false
            Invoke-Footprint $c | Should -BeNullOrEmpty
        }
    }

    It 'returns both indicators in order, as BloatKiller.Indicator, no Id twice' {
        $r = @(Invoke-Footprint (New-TestCard -CreatedAt ([datetime]'2026-01-12') -NoVersionInfo))
        $r.Id | Should -Be @('Footprint.Recent', 'Footprint.Hidden')
        $r | ForEach-Object { $_.PSObject.TypeNames[0] | Should -Be 'BloatKiller.Indicator' }
    }
}
