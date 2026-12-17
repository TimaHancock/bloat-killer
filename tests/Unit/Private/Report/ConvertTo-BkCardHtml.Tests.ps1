<#
    Tests for ConvertTo-BkCardHtml, on made-up cards. Nothing is opened.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Shared\New-BkFakeScanItem.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Shared\New-BkFakeCard.ps1')

    function ConvertTo-Html([object[]] $Cards, [switch] $Redact) {
        InModuleScope BloatKiller -Parameters @{ Cards = $Cards; Redact = [bool]$Redact } {
            param($Cards, $Redact) ConvertTo-BkCardHtml -Card $Cards -Redact:$Redact
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'ConvertTo-BkCardHtml' {
    It 'is a page with the note, a heading per card and every label beside its value' {
        $html = ConvertTo-Html (New-BkFakeCard)
        $html | Should -BeLike '<!DOCTYPE html>*'
        $html | Should -Match '<p class="note">BloatKiller context card, NOT redacted'
        $html | Should -Match '<h2>fakeupdater\.exe</h2>'
        $html | Should -Match '<tr><th>Signature</th><td>Valid \(Authenticode\), signed by FakeVendor Inc'
        ([regex]::Matches($html, '<tr><th>')).Count | Should -Be 17
    }

    It 'leaves out a section with no text, as the export does' {
        $card = New-BkFakeCard
        $card.Notes = @()
        $html = ConvertTo-Html $card
        $html | Should -Not -Match '<th>Notes</th>'
        $html | Should -Match '<th>Signature</th>'
    }

    It 'encodes markup from the computer, so it shows as text and never runs' {
        $card = New-BkFakeCard
        $card.Item.CommandLine = 'fake.exe "<script>alert(1)</script>" & <img src=x onerror=y>'
        $html = ConvertTo-Html $card
        $html | Should -Not -Match '<script|<img'
        $html | Should -Match '&lt;script&gt;alert\(1\)&lt;/script&gt;&quot; &amp; &lt;img src=x onerror=y&gt;'
    }

    It 'forbids scripts and outside resources' {
        $html = ConvertTo-Html (New-BkFakeCard)
        $html | Should -Match '<meta http-equiv="Content-Security-Policy" content="default-src ''none''; style-src ''unsafe-inline''">'
        $html | Should -Not -Match 'https?://'
    }

    It 'keeps line breaks' {
        ConvertTo-Html (New-BkFakeCard) | Should -Match '<th>How it starts</th><td>Service FakeUpdaterSvc \(Automatic, as LocalSystem\)<br>Startup FakeUpdater'
    }

    It 'shows each card' {
        $other = New-BkFakeCard
        $other.Name = 'other.exe'
        $html = ConvertTo-Html @((New-BkFakeCard), $other)
        $html | Should -Match '<h2>fakeupdater\.exe</h2>[\s\S]*<h2>other\.exe</h2>'
    }

    It 'redacts with -Redact, placeholders reading as text, and says so' {
        Mock -CommandName ConvertTo-BkRedactedText -ModuleName BloatKiller -MockWith { $Text.Replace('fakeupdater', '<user>') }
        $html = ConvertTo-Html (New-BkFakeCard) -Redact
        $html | Should -Match '<p class="note">BloatKiller context card, redacted'
        $html | Should -Match '<h2>&lt;user&gt;\.exe</h2>'
        $html | Should -Not -Match '<user>'
    }
}
