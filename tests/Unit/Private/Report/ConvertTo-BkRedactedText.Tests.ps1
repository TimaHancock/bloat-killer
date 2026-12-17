<#
    Tests for ConvertTo-BkRedactedText. Every name is made up and passed in;
    this computer's own names are never read.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    $script:FakeEnv = @{ User = 'ann'; Computer = 'FAKEPC01'; Domain = 'FAKECORP'; DnsDomain = 'fakecorp.example.com' }
    function New-Card([string[]] $Owners = @(), [hashtable] $ItemFields = @{}) {
        [pscustomobject]@{
            Item      = [pscustomobject]$ItemFields
            Processes = @($Owners | ForEach-Object { [pscustomobject]@{ Owner = $_ } })
        }
    }
    function Invoke-Redact([string] $Text, $Card = (New-Card)) {
        InModuleScope BloatKiller -Parameters @{ Text = $Text; Card = $Card; FakeEnv = $script:FakeEnv } {
            param($Text, $Card, $FakeEnv) ConvertTo-BkRedactedText -Text $Text -Card $Card -Environment $FakeEnv
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'ConvertTo-BkRedactedText' {
    Context 'this computer and you' {
        It 'replaces <Kind>' -ForEach @(
            @{ Kind = 'your user name'; Text = 'Running as FAKECORP\ann'; Expected = 'Running as <domain>\<user>' }
            @{ Kind = 'the computer name'; Text = 'Share \\FAKEPC01\c$ on FakePC01'; Expected = 'Share \\<computer>\c$ on <computer>' }
            @{ Kind = 'the domain inside host names'; Text = '\\FAKEPC01.fakecorp.example.com\s; https://intranet.fakecorp.example.com/x; host.FAKECORP.local'; Expected = '\\<computer>.<domain>\s; https://intranet.<domain>/x; host.<domain>.local' }
            @{ Kind = 'the DNS domain before the short one'; Text = 'ann@fakecorp.example.com, FAKECORP'; Expected = '<user>@<domain>, <domain>' }
        ) {
            Invoke-Redact $Text | Should -BeExactly $Expected
        }

        It 'matches whole names only' {
            Invoke-Redact 'annual.exe, joann, ann-backup, ann' | Should -BeExactly 'annual.exe, joann, ann-backup, <user>'
        }
    }

    Context 'accounts on the card' {
        It 'replaces other owners, a service''s account and a task''s run-as user' {
            $card = New-Card -Owners @('OTHERDOM\bob', 'NT AUTHORITY\SYSTEM') -ItemFields @{ Account = '.\carol'; RunAs = 'dave@otherdom.example' }
            Invoke-Redact 'bob, carol, dave, OTHERDOM, otherdom.example, SYSTEM' $card |
                Should -BeExactly '<user>, <user>, <user>, <domain>, <domain>, SYSTEM'
        }

        It 'calls this computer <computer> in a local account' {
            Invoke-Redact 'FAKEPC01\ann' (New-Card -Owners @('FAKEPC01\ann')) | Should -BeExactly '<computer>\<user>'
        }

        It 'replaces the accounts of the services and tasks the card lists' {
            $card = New-Card
            $card | Add-Member -NotePropertyName StartMethods -NotePropertyValue ([pscustomobject]@{
                    Services       = @([pscustomobject]@{ Account = 'OTHERDOM\svc_backup' })
                    ScheduledTasks = @([pscustomobject]@{ RunAs = 'erin' })
                })
            Invoke-Redact 'as OTHERDOM\svc_backup; erin' $card | Should -BeExactly 'as <domain>\<user>; <user>'
        }

        It 'works on a card that lacks fields (read back from a file)' {
            Invoke-Redact 'ann on FAKEPC01' ([pscustomobject]@{ Kind = 'Service'; Name = 'FakeSvc' }) | Should -BeExactly '<user> on <computer>'
        }

        It 'never replaces inside a placeholder (a user named User)' {
            Invoke-Redact 'Owner\User; <user>' (New-Card -Owners @('Owner\User')) | Should -BeExactly '<domain>\<user>; <user>'
        }

        It 'keeps a task''s well-known run-as group, and C:\Users\ with it' {
            $card = New-Card -ItemFields @{ RunAs = 'Users' }
            Invoke-Redact 'All Users: C:\Users\Public\y' $card | Should -BeExactly 'All Users: C:\Users\Public\y'
        }

        It 'redacts an IIS pool''s name, often a site''s' {
            Invoke-Redact 'IIS APPPOOL\FakeShop' (New-Card -Owners @('IIS APPPOOL\FakeShop')) | Should -BeExactly 'IIS APPPOOL\<user>'
        }

        It 'keeps built-in and service accounts, which name no one' {
            $card = New-Card -Owners @('NT AUTHORITY\LOCAL SERVICE', 'NT SERVICE\FakeSvc') -ItemFields @{ Account = 'LocalSystem' }
            $text = 'NT AUTHORITY\LOCAL SERVICE; NT SERVICE\FakeSvc; LocalSystem; NETWORK SERVICE; BUILTIN\Users'
            Invoke-Redact $text $card | Should -BeExactly $text
        }
    }

    Context 'patterns' {
        It 'ends an unquoted profile folder name at <Why>' -ForEach @(
            @{ Why = 'an option'; Text = 'app.exe --home C:\Users\zed --verbose'; Expected = 'app.exe --home C:\Users\<user> --verbose' }
            @{ Why = 'a semicolon'; Text = 'C:\Users\zed;D:\Tools'; Expected = 'C:\Users\<user>;D:\Tools' }
            @{ Why = 'a forward slash'; Text = '--cfg C:/Users/zed/app.ini'; Expected = '--cfg C:/Users/<user>/app.ini' }
            @{ Why = 'the end'; Text = 'cd C:\Users\zed'; Expected = 'cd C:\Users\<user>' }
        ) {
            Invoke-Redact $Text | Should -BeExactly $Expected
        }

        It 'replaces a private address ending a sentence, not a longer dotted number' {
            Invoke-Redact 'From 10.1.2.3. Version 10.2.0.15.3 and 1.10.2.0.15' | Should -BeExactly 'From <private-ip>. Version 10.2.0.15.3 and 1.10.2.0.15'
        }

        It 'replaces any user''s profile folder, keeping Public and Default' {
            Invoke-Redact 'C:\Users\zed\AppData\x.exe; "C:\Users\Some One\a.exe"; C:\Users\Public\p.exe; C:\Users\Default\d' |
                Should -BeExactly 'C:\Users\<user>\AppData\x.exe; "C:\Users\<user>\a.exe"; C:\Users\Public\p.exe; C:\Users\Default\d'
        }

        It 'replaces account IDs, Entra ID ones too' {
            Invoke-Redact 'HKU\S-1-5-21-1111111111-2222222222-3333333333-1001\Software; S-1-12-1-111-222-333-444; S-1-5-18' |
                Should -BeExactly 'HKU\<SID>\Software; <SID>; S-1-5-18'
        }

        It 'replaces private address <Address>' -ForEach @(
            @{ Address = '10.1.2.3' }
            @{ Address = '172.16.0.9' }
            @{ Address = '172.31.255.1' }
            @{ Address = '192.168.1.20' }
            @{ Address = '169.254.10.10' }
            @{ Address = 'fe80::1c2b:3d4e%12' }
            @{ Address = 'fd12:3456::7' }
        ) {
            Invoke-Redact "to: [$Address]:443" | Should -BeExactly 'to: [<private-ip>]:443'
        }

        It 'keeps public address <Address>' -ForEach @(
            @{ Address = '198.51.100.7' }
            @{ Address = '172.32.0.1' }
            @{ Address = '2001:db8::7' }
            @{ Address = 'ff02::fb' }
            @{ Address = '127.0.0.1' }
        ) {
            Invoke-Redact "to: [$Address]:443" | Should -BeExactly "to: [$Address]:443"
        }
    }

    It 'reads this session''s names when none are given' {
        # A made-up name, set for this process only, stands in for this computer's.
        $saved = $env:COMPUTERNAME
        try {
            $env:COMPUTERNAME = 'FAKEHOST77'
            $text = InModuleScope BloatKiller { ConvertTo-BkRedactedText -Text 'x FAKEHOST77 y' -Card ([pscustomobject]@{ Item = [pscustomobject]@{}; Processes = @() }) }
        } finally {
            $env:COMPUTERNAME = $saved
        }
        $text | Should -BeExactly 'x <computer> y'
    }
}
