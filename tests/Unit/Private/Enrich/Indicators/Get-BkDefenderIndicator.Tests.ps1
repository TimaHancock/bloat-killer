<#
    Tests for Get-BkDefenderIndicator. Made-up cards and detections only; no
    Defender query is made (the detections arrive in the fake context).
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path $PSScriptRoot '..\..\..\..\Shared\New-BkFakeScanItem.ps1')
    . (Join-Path $PSScriptRoot '..\..\..\..\Shared\New-BkFakeCard.ps1')
    . (Join-Path $PSScriptRoot '..\..\..\..\Shared\New-BkFakeRuleSet.ps1')
    . (Join-Path $PSScriptRoot '..\..\..\..\Shared\New-BkFakeContext.ps1')

    function New-Detection {
        param([string[]] $Paths, [string] $Id = '2147', [bool] $Success = $true)
        [pscustomobject]@{ PSTypeName = 'BloatKiller.ThreatDetection'; ThreatId = $Id; Paths = [string[]]$Paths; DetectedAt = [datetime]'2026-01-02 03:04'; ActionSuccess = $Success }
    }

    # The fake card: file C:\Program Files\FakeVendor\fakeupdater.exe; the running copy has a Path added.
    function New-Card {
        $card = New-BkFakeCard
        $card.StartMethods | Add-Member -NotePropertyName ProgramFiles -NotePropertyValue @() -Force
        $card.Processes[0].Process | Add-Member -NotePropertyName Path -NotePropertyValue 'C:\Program Files\FakeVendor\fakeupdater.exe' -Force
        $card
    }

    function Invoke-Indicator {
        param($Card = (New-Card), $Detections)
        $context = New-BkFakeContext -Detections $Detections
        InModuleScope BloatKiller -Parameters @{ Card = $Card; Context = $context } {
            param($Card, $Context)
            @(Get-BkDefenderIndicator -Card $Card -Context $Context)
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkDefenderIndicator' {
    It 'gives nothing when the detections were not read' {
        Invoke-Indicator -Detections $null | Should -BeNullOrEmpty
    }

    It 'gives nothing when Defender found nothing' {
        Invoke-Indicator -Detections @() | Should -BeNullOrEmpty
    }

    It 'flags a detection of the item file as Malicious, High' {
        $result = Invoke-Indicator -Detections @(New-Detection -Paths 'C:\Program Files\FakeVendor\fakeupdater.exe')
        $result.Count | Should -Be 1
        $result[0].Id | Should -Be 'Defender.Detected'
        $result[0].Category | Should -Be 'Malicious'
        $result[0].Severity | Should -Be 'High'
        $result[0].Reason | Should -Be 'Microsoft Defender has detected this file before.'
        $result[0].Detail | Should -Be 'Threat 2147, first detected 2026-01-02, Defender''s action succeeded: yes: C:\Program Files\FakeVendor\fakeupdater.exe'
    }

    It 'compares ignoring slashes and case' {
        $card = New-Card
        $card.File.Path = 'C:\Users\Public\x.exe'
        $card.Processes[0].Process.Path = $null
        (Invoke-Indicator -Card $card -Detections @(New-Detection -Paths 'C:/USERS/PUBLIC/X.EXE')).Count | Should -Be 1
    }

    It 'finds a host-program card by its program file' {
        $card = New-Card
        $card.File = $null
        $card.Processes = @()
        $card.StartMethods.ProgramFiles = @('C:\Fake\Scripts\run.ps1')
        (Invoke-Indicator -Card $card -Detections @(New-Detection -Paths 'C:\Fake\Scripts\run.ps1')).Count | Should -Be 1
    }

    It 'finds a running copy by its path' {
        $card = New-Card
        $card.File.Path = 'C:\Other\fakeupdater.exe'
        $card.Processes[0].Process.Path = 'C:\Copy\fakeupdater.exe'
        (Invoke-Indicator -Card $card -Detections @(New-Detection -Paths 'C:\Copy\fakeupdater.exe')).Count | Should -Be 1
    }

    It 'gives one indicator for two detections, both in the detail' {
        $result = Invoke-Indicator -Detections @(
            New-Detection -Paths 'C:\Program Files\FakeVendor\fakeupdater.exe' -Id '1'
            New-Detection -Paths 'C:\Program Files\FakeVendor\fakeupdater.exe' -Id '2' -Success $false
        )
        $result.Count | Should -Be 1
        $result[0].Detail | Should -Match 'Threat 1,'
        $result[0].Detail | Should -Match 'Threat 2,.*: no: '
        $result[0].Detail | Should -Match '; '
    }

    It 'gives nothing for a detection of another file' {
        Invoke-Indicator -Detections @(New-Detection -Paths 'C:\Elsewhere\other.exe') | Should -BeNullOrEmpty
    }
}
