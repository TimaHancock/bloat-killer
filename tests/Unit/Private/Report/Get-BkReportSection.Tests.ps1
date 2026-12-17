<#
    Tests for Get-BkReportSection and Get-BkReportNote, on made-up cards.
    The redactor is faked: its own rules are tested in ConvertTo-BkRedactedText.Tests.ps1.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Shared\New-BkFakeScanItem.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Shared\New-BkFakeCard.ps1')
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkReportSection' {
    BeforeEach {
        Mock -CommandName ConvertTo-BkRedactedText -ModuleName BloatKiller -MockWith { '[R]' + $Text }
    }

    It 'gives the card''s sections unchanged without -Redact' {
        $sections = InModuleScope BloatKiller -Parameters @{ Card = (New-BkFakeCard) } { param($Card) Get-BkReportSection -Card $Card }
        ($sections | Where-Object Label -EQ 'Name').Text | Should -BeExactly 'fakeupdater.exe'
        @($sections).Count | Should -Be 17
        Should -Invoke ConvertTo-BkRedactedText -ModuleName BloatKiller -Times 0 -Exactly
    }

    It 'redacts every section''s text with -Redact, passing the card, and leaves labels and empty sections alone' {
        $card = New-BkFakeCard
        $card.File = $null
        $sections = InModuleScope BloatKiller -Parameters @{ Card = $card } { param($Card) Get-BkReportSection -Card $Card -Redact }
        ($sections | Where-Object Label -EQ 'Name').Text | Should -BeExactly '[R]fakeupdater.exe'
        ($sections | Where-Object Label -EQ 'SHA256').Text | Should -BeNullOrEmpty
        @($sections | Where-Object { $_.Label -like '`[R`]*' }) | Should -BeNullOrEmpty
        Should -Invoke ConvertTo-BkRedactedText -ModuleName BloatKiller -ParameterFilter { $Card.Name -eq 'fakeupdater.exe' }
    }
}

Describe 'Get-BkReportNote' {
    It 'names every placeholder when redacted' {
        $note = InModuleScope BloatKiller { Get-BkReportNote -Redact }
        $note | Should -BeLike '*, redacted*'
        foreach ($placeholder in '<user>', '<computer>', '<domain>', '<SID>', '<private-ip>') {
            $note | Should -BeLike "*$placeholder*"
        }
    }

    It 'warns when not redacted' {
        InModuleScope BloatKiller { Get-BkReportNote } | Should -BeLike '*NOT redacted*Use -Redact before sharing.'
    }
}
