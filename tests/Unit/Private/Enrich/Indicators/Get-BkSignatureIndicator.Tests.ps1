<#
    Tests for Get-BkSignatureIndicator (no system access: it reads the card it is given).
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeScanItem.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeCard.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeRuleSet.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeContext.ps1')

    function New-TestCard {
        param([string] $Status = 'Valid', [string] $Type = 'Authenticode', [string] $FileName = 'fakeupdater.exe', [AllowNull()] [string] $Original = 'fakeupdater.exe')
        $card = New-BkFakeCard
        $card.File.SignatureStatus = $Status
        $card.File.SignatureType = $Type
        $card.File.FileName = $FileName
        $card.File.OriginalFilename = $Original
        $card
    }

    function Invoke-Signature {
        param($Card)
        InModuleScope BloatKiller -Parameters @{ C = $Card; X = (New-BkFakeContext) } {
            param($C, $X)
            @(Get-BkSignatureIndicator -Card $C -Context $X)
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkSignatureIndicator' {
    It 'gives nothing for a <Type>-signed Valid file' -ForEach @(
        @{ Type = 'Authenticode' }
        @{ Type = 'Catalog' }
    ) {
        Invoke-Signature (New-TestCard -Status 'Valid' -Type $Type) | Should -BeNullOrEmpty
    }

    It 'maps <Status> to <Id> at <Severity>' -ForEach @(
        @{ Status = 'NotSigned'; Id = 'Signature.Unsigned'; Severity = 'Medium' }
        @{ Status = 'HashMismatch'; Id = 'Signature.Invalid'; Severity = 'High' }
        @{ Status = 'NotTrusted'; Id = 'Signature.NotTrusted'; Severity = 'Medium' }
    ) {
        $r = @(Invoke-Signature (New-TestCard -Status $Status -Type 'None'))
        $r.Count | Should -Be 1
        $r[0].Id | Should -Be $Id
        $r[0].Severity | Should -Be $Severity
        $r[0].Category | Should -Be 'Malicious'
    }

    It 'gives Signature.Unverified Low with the status in Detail for <Status>' -ForEach @(
        @{ Status = 'UnknownError' }
        @{ Status = 'FakeFutureStatus' }
    ) {
        $r = @(Invoke-Signature (New-TestCard -Status $Status -Type 'None'))
        $r.Count | Should -Be 1
        $r[0].Id | Should -Be 'Signature.Unverified'
        $r[0].Severity | Should -Be 'Low'
        $r[0].Detail | Should -Be $Status
    }

    Context 'nothing to judge' {
        It 'gives nothing when File is null' {
            $c = New-TestCard; $c.File = $null
            Invoke-Signature $c | Should -BeNullOrEmpty
        }
        It 'gives nothing when Exists is <Value>' -ForEach @(@{ Value = $false }, @{ Value = $null }) {
            $c = New-TestCard -Status 'NotSigned'; $c.File.Exists = $Value
            Invoke-Signature $c | Should -BeNullOrEmpty
        }
        It 'gives nothing when SignatureStatus is null' {
            $c = New-TestCard; $c.File.SignatureStatus = $null
            Invoke-Signature $c | Should -BeNullOrEmpty
        }
    }

    Context 'name mismatch' {
        It 'ignores case and a .mui suffix' {
            Invoke-Signature (New-TestCard -FileName 'notepad.exe' -Original 'NOTEPAD.EXE.MUI') | Should -BeNullOrEmpty
        }
        It 'ignores a missing extension on the original name' {
            Invoke-Signature (New-TestCard -FileName 'svchost.exe' -Original 'svchost') | Should -BeNullOrEmpty
        }
        It 'gives nothing when OriginalFilename is null' {
            Invoke-Signature (New-TestCard -FileName 'fakeupdater.exe' -Original $null) | Should -BeNullOrEmpty
        }
        It 'gives Low when the signature is Valid' {
            $r = @(Invoke-Signature (New-TestCard -FileName 'fakeupdater.exe' -Original 'fakeupd.exe'))
            $r.Count | Should -Be 1
            $r[0].Id | Should -Be 'Signature.NameMismatch'
            $r[0].Severity | Should -Be 'Low'
            $r[0].Category | Should -Be 'Malicious'
            $r[0].Detail | Should -Be "File name 'fakeupdater.exe', original name 'fakeupd.exe'"
        }
        It 'gives Medium when unsigned, after the signature indicator' {
            $r = @(Invoke-Signature (New-TestCard -Status 'NotSigned' -Type 'None' -FileName 'fakeupdater.exe' -Original 'fakeupd.exe'))
            $r.Id | Should -Be @('Signature.Unsigned', 'Signature.NameMismatch')
            $r[1].Severity | Should -Be 'Medium'
        }
    }

    It 'returns only BloatKiller.Indicator, prefixed Signature., no Id twice' {
        $r = @(Invoke-Signature (New-TestCard -Status 'HashMismatch' -Type 'None' -Original 'other.exe'))
        $r | ForEach-Object { $_.PSObject.TypeNames[0] | Should -Be 'BloatKiller.Indicator'; $_.Id | Should -BeLike 'Signature.*' }
        @($r.Id | Select-Object -Unique).Count | Should -Be $r.Count
    }
}
