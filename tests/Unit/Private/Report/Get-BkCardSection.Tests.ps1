<#
    Tests for Get-BkCardSection, on made-up cards. The section values are
    also checked through the console in Get-BloatInfo.Tests.ps1.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Shared\New-BkFakeScanItem.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Shared\New-BkFakeCard.ps1')

    function Get-Section($Card) {
        InModuleScope BloatKiller -Parameters @{ Card = $Card } { param($Card) Get-BkCardSection -Card $Card }
    }
    $script:Labels = @('Kind', 'Name', 'Command', 'File', 'Identity', 'File dates', 'Signature', 'SHA256', 'Origin',
        'How it starts', 'Running', 'Lineage', 'Network', 'Services inside', 'Knowledge base', 'Verdict', 'Notes')
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkCardSection' {
    It 'gives every section of PLAN section 4.1, in order' {
        $sections = Get-Section (New-BkFakeCard)
        @($sections | ForEach-Object Label) | Should -Be $Labels
        $sections[0].PSObject.TypeNames | Should -Contain 'BloatKiller.CardSection'
        ($sections | Where-Object Label -EQ 'Running').Text | Should -BeLike 'PID 1001: CPU 2.5% now*'
    }

    It 'is what the console view shows, label for label' {
        $text = New-BkFakeCard | Out-String -Width 400
        foreach ($label in $Labels) {
            $text | Should -Match "(?m)^$([regex]::Escape($label))\s+:"
        }
    }

    It 'puts IPv6 remote addresses in brackets, so the port reads apart' {
        $card = New-BkFakeCard
        $card.Processes[0].Network.Connections[0].RemoteAddress = '2001:db8::7'
        (Get-Section $card | Where-Object Label -EQ 'Network').Text | Should -Match '\[2001:db8::7\]:443'
        (Get-Section (New-BkFakeCard) | Where-Object Label -EQ 'Network').Text | Should -Match '(?<!\[)198\.51\.100\.7:443'
    }

    It 'shows a section that fails as ? with the reason, and the others still' {
        $card = New-BkFakeCard
        $broken = [pscustomobject]@{ Status = 'Valid' }
        $broken | Add-Member -MemberType ScriptMethod -Name ToString -Value { throw 'Fake: broken field' } -Force
        $card.File.SignatureStatus = $broken
        $sections = Get-Section $card
        ($sections | Where-Object Label -EQ 'Signature').Text | Should -BeLike '? (could not show this part:*'
        ($sections | Where-Object Label -EQ 'SHA256').Text | Should -Not -BeNullOrEmpty
        ($sections | Where-Object Label -EQ 'Running').Text | Should -BeLike 'PID 1001*'
    }

    It 'skips a task run that names no task (an older card)' {
        $card = New-BkFakeCard
        $card.TaskRuns = @([pscustomobject]@{ Task = $null; RunInfo = $null; Error = 'x' }) + @($card.TaskRuns)
        (Get-Section $card | Where-Object Label -EQ 'How it starts').Text | Should -Match 'Task \\FakeVendor\\Update \(Ready; Logon, Daily; last run never'
    }

    It 'gives one section''s text for the view' {
        InModuleScope BloatKiller -Parameters @{ Card = (New-BkFakeCard) } {
            param($Card) Get-BkCardSectionText -Card $Card -Label 'Name'
        } | Should -BeExactly 'fakeupdater.exe'
    }

    It 'renders a card once for the view''s lines, and afresh from its first line (Kind)' {
        InModuleScope BloatKiller -Parameters @{ Card = (New-BkFakeCard); Other = (New-BkFakeCard) } {
            param($Card, $Other)
            Mock -CommandName Get-BkCardSection -MockWith { [pscustomobject]@{ Label = 'Kind'; Text = 'x' }, [pscustomobject]@{ Label = 'Name'; Text = $Card.Name } }
            Get-BkCardSectionText -Card $Card -Label 'Kind' | Should -BeExactly 'x'
            Get-BkCardSectionText -Card $Card -Label 'Name' | Should -BeExactly 'fakeupdater.exe'
            Should -Invoke Get-BkCardSection -Times 1 -Exactly
            $Other.Name = 'other.exe'
            Get-BkCardSectionText -Card $Other -Label 'Name' | Should -BeExactly 'other.exe'
            Should -Invoke Get-BkCardSection -Times 2 -Exactly
            Get-BkCardSectionText -Card $Other -Label 'Kind' | Out-Null
            Should -Invoke Get-BkCardSection -Times 3 -Exactly
        }
    }

    It 'renders a card that lacks fields (read back from a file, or older)' {
        $partial = [pscustomobject]@{ PSTypeName = 'BloatKiller.InfoCard'; Kind = 'Service'; Name = 'FakeSvc' }
        $sections = Get-Section $partial
        @($sections | ForEach-Object Label) | Should -Be $Labels
        ($sections | Where-Object Label -EQ 'Name').Text | Should -BeExactly 'FakeSvc'
        ($sections | Where-Object Label -EQ 'Running').Text | Should -BeExactly 'Not running'
    }

    It 'renders a card saved with Export-Clixml and read back' {
        $path = Join-Path -Path $TestDrive -ChildPath 'card.xml'
        New-BkFakeCard | Export-Clixml -LiteralPath $path
        $sections = Get-Section (Import-Clixml -LiteralPath $path)
        ($sections | Where-Object Label -EQ 'Signature').Text | Should -BeLike 'Valid (Authenticode), signed by FakeVendor Inc*'
    }
}
