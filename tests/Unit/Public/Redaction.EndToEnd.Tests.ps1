<#
    The Phase 2 done test (PLAN §7): a made-up card holding made-up identifying
    names goes through the real Export-BloatInfoCard -Redact and the real HTML
    builder, with nothing faked. Environment values are set for this test and
    put back after.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Shared\New-BkFakeScanItem.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Shared\New-BkFakeCard.ps1')

    $script:Saved = @{}
    $names = @{ USERNAME = 'zedfake'; COMPUTERNAME = 'ZEDPC77'; USERDOMAIN = 'ZEDCORP'; USERDNSDOMAIN = 'zedcorp.example.org' }
    foreach ($name in $names.Keys) {
        $script:Saved[$name] = [Environment]::GetEnvironmentVariable($name)
        [Environment]::SetEnvironmentVariable($name, $names[$name])
    }

    $card = New-BkFakeCard
    $card.Item.CommandLine = '"C:\Users\zedfake\AppData\Local\FakeVendor\fakeupdater.exe" --share \\ZEDPC77.zedcorp.example.org\x --user ZEDCORP\zedfake --sid S-1-5-21-111-222-333-1001 --ip 192.168.4.20'
    $card.File.Path = 'C:\Users\zedfake\AppData\Local\FakeVendor\fakeupdater.exe'
    $card.Processes[0].Owner = 'ZEDCORP\zedfake'
    $card.StartMethods.Services[0].Account = 'ZEDCORP\svc-zedbackup'
    $card.Processes[0].Network.Connections[0].RemoteAddress = '10.9.8.7'
    $script:Card = $card
    $script:Leaks = 'zedfake', 'ZEDPC77', 'ZEDCORP', 'zedcorp', 'svc-zedbackup', 'S-1-5-21-111', '192.168.4.20', '10.9.8.7'
}

AfterAll {
    foreach ($name in $script:Saved.Keys) {
        [Environment]::SetEnvironmentVariable($name, $script:Saved[$name])
    }
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Redaction, end to end' {
    It 'the unredacted text holds every made-up name (so the checks below can fail)' {
        $text = $script:Card | Export-BloatInfoCard
        foreach ($leak in $script:Leaks) { $text | Should -Match ([regex]::Escape($leak)) }
    }

    It 'the redacted text holds none of them' {
        $text = $script:Card | Export-BloatInfoCard -Redact
        foreach ($leak in $script:Leaks) { $text | Should -Not -Match ([regex]::Escape($leak)) }
        $text | Should -Match '<user>'
        $text | Should -Match '<computer>'
        $text | Should -Match '<domain>'
    }

    It 'the redacted page holds none of them' {
        $html = InModuleScope BloatKiller -Parameters @{ C = $script:Card } { param($C) ConvertTo-BkCardHtml -Card @($C) -Redact }
        foreach ($leak in $script:Leaks) { $html | Should -Not -Match ([regex]::Escape($leak)) }
    }
}
