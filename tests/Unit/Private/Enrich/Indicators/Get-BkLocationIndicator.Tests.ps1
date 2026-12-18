<#
    Tests for Get-BkLocationIndicator (no system access: it reads the card it is given).
    Paths are made up.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeScanItem.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeCard.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeRuleSet.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeContext.ps1')

    # A card whose program files are $Path; File.Path is the first one (File $null when -NoFile, as for a host program).
    function New-TestCard {
        param([string[]] $Path, [switch] $NoOrigin, [switch] $NoFile)
        $card = New-BkFakeCard
        $card.StartMethods | Add-Member -NotePropertyName ProgramFiles -NotePropertyValue ([string[]]$Path) -Force
        if ($NoFile) { $card.File = $null } else { $card.File.Path = $Path[0] }
        if ($NoOrigin) { $card.Origin = $null }
        $card
    }

    function Invoke-Location {
        param($Card, [switch] $NoPrograms)
        $programs = @()
        if (-not $NoPrograms) { $programs = @([pscustomobject]@{ Name = 'Fake App' }) }
        InModuleScope BloatKiller -Parameters @{ C = $Card; X = (New-BkFakeContext -InstalledPrograms $programs) } {
            param($C, $X)
            @(Get-BkLocationIndicator -Card $C -Context $X)
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkLocationIndicator' {
    Context 'places' {
        It 'gives <Id> at <Severity> for <Path>' -ForEach @(
            @{ Path = 'C:\$Recycle.Bin\S-1-5-21-1\x.exe'; Id = 'Location.RecycleBin'; Severity = 'High' }
            @{ Path = 'C:\Users\Someone\AppData\Local\Temp\x.exe'; Id = 'Location.Temp'; Severity = 'Medium' }
            @{ Path = 'C:\Windows\Temp\x.exe'; Id = 'Location.Temp'; Severity = 'Medium' }
            @{ Path = 'C:\Users\Public\x.exe'; Id = 'Location.Public'; Severity = 'Medium' }
            @{ Path = 'C:/Users/Public/x.exe'; Id = 'Location.Public'; Severity = 'Medium' }
            @{ Path = 'C:\ProgramData\x.exe'; Id = 'Location.ProgramDataRoot'; Severity = 'Medium' }
            @{ Path = 'C:\Users\ABCDEF~1\AppData\Roaming\x\y.exe'; Id = 'Location.AppData'; Severity = 'Medium' }
        ) {
            $card = New-TestCard -Path $Path -NoOrigin
            $r = @(Invoke-Location $card)
            $r.Id | Should -Be @($Id)
            $r[0].Severity | Should -Be $Severity
            $r[0].Category | Should -Be 'Malicious'
            $r[0].Detail | Should -BeLike '*x*.exe*'
        }

        It 'gives nothing for a ProgramData subfolder' {
            Invoke-Location (New-TestCard -Path 'C:\ProgramData\FakeVendor\x.exe' -NoOrigin) | Should -BeNullOrEmpty
        }

        It 'gives nothing for a normal Program Files path' {
            Invoke-Location (New-TestCard -Path 'C:\Program Files\FakeVendor\x.exe') | Should -BeNullOrEmpty
        }

        It 'gives one indicator for two copies in Temp, with both paths in Detail' {
            $r = @(Invoke-Location (New-TestCard -Path 'C:\Windows\Temp\a.exe', 'C:\Users\Someone\AppData\Local\Temp\b.exe' -NoOrigin))
            $r.Count | Should -Be 1
            $r[0].Detail | Should -BeLike '*a.exe*'
            $r[0].Detail | Should -BeLike '*b.exe*'
        }

        It 'checks a host program copied to a writable folder (File is null)' {
            $r = @(Invoke-Location (New-TestCard -Path 'C:\Users\Public\cmd.exe' -NoFile))
            $r.Id | Should -Be @('Location.Public')
        }
    }

    Context 'owned and unknown AppData' {
        It 'gives nothing for an owned AppData file' {
            Invoke-Location (New-TestCard -Path 'C:\Users\Someone\AppData\Local\Programs\FakeApp\app.exe') | Should -BeNullOrEmpty
        }
        It 'gives AppData when there is no owner' {
            (Invoke-Location (New-TestCard -Path 'C:\Users\Someone\AppData\Local\Programs\FakeApp\app.exe' -NoOrigin)).Id | Should -Be @('Location.AppData')
        }
        It 'gives nothing for AppData when the installed programs were not read' {
            Invoke-Location (New-TestCard -Path 'C:\Users\Someone\AppData\Local\Programs\FakeApp\app.exe' -NoOrigin) -NoPrograms | Should -BeNullOrEmpty
        }
        It 'still flags Temp when the installed programs were not read' {
            (Invoke-Location (New-TestCard -Path 'C:\Windows\Temp\x.exe' -NoOrigin) -NoPrograms).Id | Should -Be @('Location.Temp')
        }
    }

    Context 'random-looking names' {
        It 'flags <Path> as RandomName with <Name> in Detail' -ForEach @(
            @{ Path = 'C:\Users\Someone\AppData\Roaming\a3f9c2e17b\x.exe'; Name = 'a3f9c2e17b' }
            @{ Path = 'C:\Users\Someone\AppData\Local\Temp\qwrtzpklmn.exe'; Name = 'qwrtzpklmn' }
        ) {
            $r = @(Invoke-Location (New-TestCard -Path $Path -NoOrigin))
            $r.Id | Should -Contain 'Location.RandomName'
            $random = $r | Where-Object Id -EQ 'Location.RandomName'
            $random.Severity | Should -Be 'Low'
            $random.Category | Should -Be 'Malicious'
            $random.Detail | Should -BeLike "*$Name*"
        }

        It 'does not flag <Path>' -ForEach @(
            @{ Path = 'C:\Users\Someone\AppData\Local\{6F9619FF-8B86-D011-B42D-00C04FC964FF}\x.exe' }
            @{ Path = 'C:\Users\Someone\AppData\Local\Programs\Microsoft VS Code\Code.exe' }
            @{ Path = 'C:\Windows\System32\SgrmBroker.exe' }
            @{ Path = 'C:\Windows\Temp\a1b2c3.exe' }
            @{ Path = 'C:\Windows\Temp\12345678.exe' }
        ) {
            $r = @(Invoke-Location (New-TestCard -Path $Path -NoOrigin))
            $r.Id | Should -Not -Contain 'Location.RandomName'
        }
    }

    It 'returns only BloatKiller.Indicator, prefixed Location., no Id twice, in table order' {
        $r = @(Invoke-Location (New-TestCard -Path 'C:\Windows\Temp\a3f9c2e17b.exe', 'C:\$Recycle.Bin\S-1\x.exe' -NoOrigin))
        $r | ForEach-Object { $_.PSObject.TypeNames[0] | Should -Be 'BloatKiller.Indicator'; $_.Id | Should -BeLike 'Location.*' }
        $r.Id | Should -Be @('Location.RecycleBin', 'Location.Temp', 'Location.RandomName')
    }
}
