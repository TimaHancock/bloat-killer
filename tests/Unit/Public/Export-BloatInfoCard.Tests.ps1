<#
    Tests for Export-BloatInfoCard, on made-up cards. Set-BkFileText is faked,
    so nothing is written; redaction gets made-up names.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Shared\New-BkFakeScanItem.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Shared\New-BkFakeCard.ps1')

    function New-UserCard {
        $card = New-BkFakeCard
        $card.Processes[0].Owner = 'FAKECORP\ann'
        $card.Item.CommandLine = '"C:\Users\ann\AppData\Local\FakeVendor\fakeupdater.exe" --host FAKEPC01'
        $card
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Export-BloatInfoCard' {
    BeforeEach {
        Mock -CommandName Set-BkFileText -ModuleName BloatKiller -MockWith { }
        # Made-up names stand in for this session's.
        Mock -CommandName ConvertTo-BkRedactedText -ModuleName BloatKiller -MockWith {
            $Text.Replace('FAKECORP', '<domain>').Replace('ann', '<user>').Replace('FAKEPC01', '<computer>')
        }
    }

    It 'gives the card as labelled lines, following lines indented, with a not-redacted note' {
        $text = New-UserCard | Export-BloatInfoCard
        $text | Should -BeLike 'BloatKiller context card, NOT redacted*'
        $text | Should -Match '(?m)^Signature: Valid \(Authenticode\), signed by FakeVendor Inc'
        $text | Should -Match '(?m)^How it starts: Service FakeUpdaterSvc \(Automatic, as LocalSystem\)\r?\n    Startup FakeUpdater'
        $text | Should -Match 'FAKECORP\\ann'
        Should -Invoke ConvertTo-BkRedactedText -ModuleName BloatKiller -Times 0 -Exactly
    }

    It 'leaves out empty sections' {
        $card = New-UserCard
        $card.File = $null
        (New-UserCard | Export-BloatInfoCard) | Should -Match '(?m)^SHA256:'
        ($card | Export-BloatInfoCard) | Should -Not -Match '(?m)^SHA256:'
    }

    It 'redacts every card with -Redact, and says so' {
        $text = @(New-UserCard; New-UserCard) | Export-BloatInfoCard -Redact
        $text | Should -BeLike 'BloatKiller context card, redacted*'
        ([regex]::Matches($text, '(?m)^-{60}\r?$')).Count | Should -Be 1
        # Each card's own owner line goes to the redactor, with its card; labels never do.
        Should -Invoke ConvertTo-BkRedactedText -ModuleName BloatKiller -Times 2 -Exactly -ParameterFilter {
            $Text -like 'PID 1001*FAKECORP\ann*' -and $Card.Name -eq 'fakeupdater.exe'
        }
        Should -Invoke ConvertTo-BkRedactedText -ModuleName BloatKiller -Times 0 -Exactly -ParameterFilter { $Text -match '^(Running|Kind):' }
        $text | Should -Match '<domain>\\<user>'    # what the redactor gave is what is exported
    }

    It 'writes all cards to -Path once and returns nothing' {
        $result = @(New-UserCard; New-UserCard) | Export-BloatInfoCard -Redact -Path 'TestDrive:\cards.txt'
        $result | Should -BeNullOrEmpty
        Should -Invoke Set-BkFileText -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter {
            $Path -eq 'TestDrive:\cards.txt' -and $Text -like 'BloatKiller context card, redacted*' -and ([regex]::Matches($Text, 'fakeupdater.exe')).Count -ge 2
        }
    }

    It 'takes a list of cards as -Card, one block each' {
        $text = Export-BloatInfoCard -Card @((New-UserCard), (New-UserCard))
        ([regex]::Matches($text, '(?m)^Name: fakeupdater\.exe\r?$')).Count | Should -Be 2
        ([regex]::Matches($text, '(?m)^-{60}\r?$')).Count | Should -Be 1
    }

    It 'warns and writes nothing when no cards come in' {
        $result = @() | Export-BloatInfoCard -Path 'TestDrive:\cards.txt' -WarningVariable warned -WarningAction SilentlyContinue
        $result | Should -BeNullOrEmpty
        $warned | Should -HaveCount 1
        Should -Invoke Set-BkFileText -ModuleName BloatKiller -Times 0 -Exactly
    }

    It 'writes nothing with -WhatIf' {
        New-UserCard | Export-BloatInfoCard -Path 'TestDrive:\cards.txt' -WhatIf
        Should -Invoke Set-BkFileText -ModuleName BloatKiller -Times 0 -Exactly
    }
}
