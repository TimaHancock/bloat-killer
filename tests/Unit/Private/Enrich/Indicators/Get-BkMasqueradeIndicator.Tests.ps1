<#
    Tests for Get-BkMasqueradeIndicator. Cards, paths and rules are made up;
    nothing is read from the system.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    $shared = Join-Path $PSScriptRoot '..\..\..\..\Shared'
    . (Join-Path $shared 'New-BkFakeScanItem.ps1')
    . (Join-Path $shared 'New-BkFakeCard.ps1')
    . (Join-Path $shared 'New-BkFakeRuleSet.ps1')
    . (Join-Path $shared 'New-BkFakeContext.ps1')

    # A card of the given kind that starts the given program files; File and the process copies are optional.
    function New-Card {
        param([string] $Kind = 'Process', [string[]] $ProgramFiles = @(), $File = $null, $Item = $null, [string[]] $RunningPaths = @())
        $card = New-BkFakeCard
        $card.Kind = $Kind
        $card.File = $File
        if ($null -ne $Item) { $card.Item = $Item }
        $card.StartMethods | Add-Member -NotePropertyName ProgramFiles -NotePropertyValue $ProgramFiles -Force
        $card.Processes = @($RunningPaths | ForEach-Object {
                [pscustomobject]@{ Process = [pscustomobject]@{ Path = $_; CommandLine = $null } }
            })
        $card
    }

    function Get-Indicator {
        param($Card, $Rules = (New-BkFakeRuleSet))
        $context = New-BkFakeContext -Rules $Rules
        InModuleScope BloatKiller -Parameters @{ Card = $Card; Context = $context } {
            param($Card, $Context)
            @(Get-BkMasqueradeIndicator -Card $Card -Context $Context)
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkMasqueradeIndicator' {
    Context 'Masquerade.WrongFolder' {
        It 'gives nothing for <Path> in place' -ForEach @(
            @{ Path = 'C:\Windows\System32\svchost.exe' }
            @{ Path = 'C:\Windows\SysWOW64\svchost.exe' }
            @{ Path = 'C:\WINDOWS\system32\SVCHOST.EXE' }
            @{ Path = 'C:\Windows\System32\smss.exe' }
        ) {
            Get-Indicator (New-Card -ProgramFiles $Path) | Should -BeNullOrEmpty
        }

        It 'is High for <Path>' -ForEach @(
            @{ Path = 'C:\Users\Someone\AppData\Local\Temp\svchost.exe' }
            @{ Path = 'C:\Windows\System32\Fake\svchost.exe' }
            @{ Path = 'C:\ProgramData\svchost.scr' }
        ) {
            $result = Get-Indicator (New-Card -ProgramFiles $Path)
            $result.Count | Should -Be 1
            $result[0].Id | Should -BeExactly 'Masquerade.WrongFolder'
            $result[0].Category | Should -BeExactly 'Malicious'
            $result[0].Severity | Should -BeExactly 'High'
            $result[0].Reason | Should -BeLike '*svchost.exe*not in its folder*'
            $result[0].Detail | Should -BeLike "*$Path*C:\Windows\System32\svchost.exe*"
        }

        It 'finds a fake program that is only a running copy' {
            $result = Get-Indicator (New-Card -RunningPaths 'C:\Users\Someone\AppData\Local\Temp\svchost.exe')
            $result[0].Id | Should -BeExactly 'Masquerade.WrongFolder'
        }

        It 'finds a fake svchost as a service executable' {
            $item = New-BkFakeScanItem 'BloatKiller.Service' @{ Name = 'FakeSvc'; ExecutablePath = 'C:\Users\Public\svchost.exe'; Arguments = '-k fake' }
            $result = Get-Indicator (New-Card -Kind Service -Item $item -ProgramFiles 'C:\Fake\FakeService.dll')
            $result[0].Id | Should -BeExactly 'Masquerade.WrongFolder'
        }

        It 'gives one indicator for several copies' {
            $result = Get-Indicator (New-Card -ProgramFiles 'C:\Temp\svchost.exe' -RunningPaths 'C:\temp\SVCHOST.EXE', 'C:\Other\svchost.exe')
            $result.Count | Should -Be 1
        }
    }

    Context 'Masquerade.NearMiss' {
        It 'is High for <Name>' -ForEach @(
            @{ Name = 'scvhost.exe' }
            @{ Name = 'lsasss.exe' }
            @{ Name = 'expl0rer.exe' }
        ) {
            $result = Get-Indicator (New-Card -ProgramFiles "C:\Fake\$Name")
            $result.Count | Should -Be 1
            $result[0].Id | Should -BeExactly 'Masquerade.NearMiss'
            $result[0].Category | Should -BeExactly 'Malicious'
            $result[0].Severity | Should -BeExactly 'High'
            $result[0].Reason | Should -BeLike '*one letter away from the core Windows process*'
            $result[0].Detail | Should -BeLike "*C:\Fake\$Name*"
        }

        It 'gives nothing for <Name>' -ForEach @(
            @{ Name = 'sms.exe' }
            @{ Name = 'iexplore.exe' }
            @{ Name = 'notepad.exe' }
        ) {
            Get-Indicator (New-Card -ProgramFiles "C:\Fake\$Name") | Should -BeNullOrEmpty
        }

        It 'is <Severity> for the card file when it is <Status>' -ForEach @(
            @{ Status = 'Valid'; Severity = 'Medium' }
            @{ Status = 'NotSigned'; Severity = 'High' }
        ) {
            $rules = New-BkFakeRuleSet -CoreProcesses @(@{ Name = 'services.exe'; Folders = 'C:\Windows\System32' })
            $file = [pscustomobject]@{ Path = 'C:\Program Files\FakeVendor\service.exe'; SignatureStatus = $Status }
            $result = Get-Indicator (New-Card -ProgramFiles $file.Path -File $file) $rules
            $result[0].Id | Should -BeExactly 'Masquerade.NearMiss'
            $result[0].Severity | Should -BeExactly $Severity
        }

        It 'gives one indicator for three copies' {
            $result = Get-Indicator (New-Card -ProgramFiles 'C:\A\scvhost.exe', 'C:\B\scvhost.exe', 'C:\C\lsasss.exe')
            $result.Count | Should -Be 1
        }
    }

    Context 'nothing to judge' {
        It 'gives nothing without core processes' {
            $rules = New-BkFakeRuleSet -CoreProcesses @()
            Get-Indicator (New-Card -ProgramFiles 'C:\Temp\svchost.exe') $rules | Should -BeNullOrEmpty
        }

        It 'gives nothing for a bare name with no folder' {
            Get-Indicator (New-Card -ProgramFiles 'svchost.exe') | Should -BeNullOrEmpty
        }
    }
}
