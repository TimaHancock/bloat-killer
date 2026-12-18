<#
    Tests for Get-BkRuleSet. Get-BkFileText is mocked with made-up file text, so
    nothing is read from the system. The last Describe loads the repo's own
    shipped rule files (no system access either).
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    $script:ModuleBase = (Get-Module -Name BloatKiller).ModuleBase
    . (Join-Path $PSScriptRoot '..\..\..\Shared\New-BkFakeRuleSet.ps1')
    . (Join-Path $PSScriptRoot '..\..\..\Shared\New-BkFakeContext.ps1')

    # The text each rule file returns; an Exception value is thrown instead (an unreadable file).
    # (Global, because a mock body runs in the module's scope and cannot see this file's variables.)
    $global:BkTestRuleFiles = @{}
    $script:Files = $global:BkTestRuleFiles
    Mock -CommandName Get-BkFileText -ModuleName BloatKiller -MockWith {
        $value = $global:BkTestRuleFiles[(Split-Path -Path $Path -Leaf)]
        if ($value -is [Exception]) { throw $value }
        $value
    }

    # Three valid made-up files, as objects; a test changes one and calls Set-Files.
    function New-Base {
        @{
            'known-bloat.json' = [ordered]@{
                HelperNamePatterns = @('*updater*.exe')
                Entries            = @([ordered]@{
                        Id = 'fake-bloat'; Category = 'Bloat'; Match = [ordered]@{ ServiceName = @('FakeSvc') }
                        Description = 'A fake service.'; SafeToDisable = $true; Action = 'Set it to Manual.'; Notes = $null
                    })
            }
            'protected.json'   = [ordered]@{
                Entries       = @([ordered]@{
                        Id = 'fake-shield'; Description = 'Fake AV.'; Match = [ordered]@{ ServiceName = @('FakeShield'); FileName = @('fakeshield.exe') }
                        Proof = [ordered]@{ Signer = @('FakeShield Ltd'); Folder = @('%BK_TEST_ROOT%\FakeShield*') }
                    })
                CoreProcesses = @([ordered]@{ Name = 'svchost.exe'; Folders = @('C:\Windows\System32') })
            }
            'lolbins.json'     = [ordered]@{
                Entries = @([ordered]@{ Id = 'fake-encoded'; Binary = @('powershell.exe'); ArgumentPattern = '-enc'; Reason = 'Encoded command.' })
            }
        }
    }

    function Set-Files {
        param($Base)
        $script:Files.Clear()
        foreach ($name in $Base.Keys) {
            $script:Files[$name] = if ($Base[$name] -is [string] -or $Base[$name] -is [Exception]) { $Base[$name] } else { ConvertTo-Json -InputObject $Base[$name] -Depth 10 }
        }
    }

    function Get-Rules { InModuleScope BloatKiller { Get-BkRuleSet } }
}

AfterAll {
    Remove-Variable -Name BkTestRuleFiles -Scope Global -ErrorAction SilentlyContinue
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkRuleSet' {
    BeforeEach {
        $env:BK_TEST_ROOT = 'C:\FakeRoot'
        Set-Files (New-Base)
    }
    AfterEach {
        Remove-Item -Path Env:\BK_TEST_ROOT -ErrorAction SilentlyContinue
    }

    Context 'Where it reads' {
        It 'reads exactly the three files, once each, from the module Data folder, whatever the current folder' {
            Push-Location -Path TestDrive:\
            try { $null = Get-Rules } finally { Pop-Location }
            foreach ($name in 'known-bloat.json', 'protected.json', 'lolbins.json') {
                $expected = Join-Path (Join-Path $ModuleBase 'Data') $name
                Should -Invoke -CommandName Get-BkFileText -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $Path -eq $expected }
            }
            Should -Invoke -CommandName Get-BkFileText -ModuleName BloatKiller -Times 3 -Exactly
        }
    }

    Context 'Problems it refuses' {
        It 'names the file and entry: <Case>' -ForEach @(
            @{ Case = 'missing field'; File = 'known-bloat.json'; Change = { param($b) $b['known-bloat.json'].Entries[0].Remove('Description') }; Expect = "*known-bloat.json*fake-bloat*Description*" }
            @{ Case = 'blank field'; File = 'known-bloat.json'; Change = { param($b) $b['known-bloat.json'].Entries[0].Action = '  ' }; Expect = "*known-bloat.json*fake-bloat*Action*" }
            @{ Case = 'entry without an Id'; File = 'lolbins.json'; Change = { param($b) $b['lolbins.json'].Entries[0].Remove('Id') }; Expect = "*lolbins.json*#1*Id*" }
            @{ Case = 'bad Category'; File = 'known-bloat.json'; Change = { param($b) $b['known-bloat.json'].Entries[0].Category = 'Malware' }; Expect = "*known-bloat.json*fake-bloat*Malware*" }
            @{ Case = 'SafeToDisable not a boolean'; File = 'known-bloat.json'; Change = { param($b) $b['known-bloat.json'].Entries[0].SafeToDisable = 'yes' }; Expect = "*known-bloat.json*fake-bloat*yes*" }
            @{ Case = 'no match key with a pattern'; File = 'known-bloat.json'; Change = { param($b) $b['known-bloat.json'].Entries[0].Match = [ordered]@{ ServiceName = @() } }; Expect = "*known-bloat.json*fake-bloat*Match*" }
            @{ Case = 'unknown match key'; File = 'known-bloat.json'; Change = { param($b) $b['known-bloat.json'].Entries[0].Match = [ordered]@{ FileNames = @('x.exe') } }; Expect = "*known-bloat.json*fake-bloat*FileNames*" }
            @{ Case = 'Signer as a protected match key'; File = 'protected.json'; Change = { param($b) $b['protected.json'].Entries[0].Match = [ordered]@{ Signer = @('Anyone') } }; Expect = "*protected.json*fake-shield*Signer*" }
            @{ Case = 'protected entry with no proof'; File = 'protected.json'; Change = { param($b) $b['protected.json'].Entries[0].Remove('Proof') }; Expect = "*protected.json*fake-shield*signer or folder*" }
            @{ Case = 'protected entry with empty proof'; File = 'protected.json'; Change = { param($b) $b['protected.json'].Entries[0].Proof = [ordered]@{ Signer = @() } }; Expect = "*protected.json*fake-shield*signer or folder*" }
            @{ Case = 'bad wildcard'; File = 'known-bloat.json'; Change = { param($b) $b['known-bloat.json'].Entries[0].Match = [ordered]@{ FileName = @('[abc') } }; Expect = '*known-bloat.json*fake-bloat*`[abc*' }
            @{ Case = 'bad wildcard in a helper pattern'; File = 'known-bloat.json'; Change = { param($b) $b['known-bloat.json'].HelperNamePatterns = @('[abc') }; Expect = '*known-bloat.json*`[abc*' }
            @{ Case = 'bad regex'; File = 'lolbins.json'; Change = { param($b) $b['lolbins.json'].Entries[0].ArgumentPattern = '(unclosed' }; Expect = "*lolbins.json*fake-encoded*" }
            @{ Case = 'core process without Name'; File = 'protected.json'; Change = { param($b) $b['protected.json'].CoreProcesses[0].Remove('Name') }; Expect = "*protected.json*Name*" }
            @{ Case = 'core process without Folders'; File = 'protected.json'; Change = { param($b) $b['protected.json'].CoreProcesses[0].Remove('Folders') }; Expect = "*protected.json*svchost.exe*Folders*" }
            @{ Case = 'no Entries list'; File = 'lolbins.json'; Change = { param($b) $b['lolbins.json'].Remove('Entries') }; Expect = "*lolbins.json*Entries*" }
            @{ Case = 'no HelperNamePatterns'; File = 'known-bloat.json'; Change = { param($b) $b['known-bloat.json'].Remove('HelperNamePatterns') }; Expect = "*known-bloat.json*HelperNamePatterns*" }
            @{ Case = 'duplicate Id across files'; File = 'lolbins.json'; Change = { param($b) $b['lolbins.json'].Entries[0].Id = 'fake-bloat' }; Expect = "*lolbins.json*fake-bloat*known-bloat.json*" }
            @{ Case = 'duplicate Id, other case'; File = 'lolbins.json'; Change = { param($b) $b['lolbins.json'].Entries[0].Id = 'FAKE-Shield' }; Expect = "*lolbins.json*protected.json*" }
            @{ Case = 'object in a match list'; File = 'known-bloat.json'; Change = { param($b) $b['known-bloat.json'].Entries[0].Match = [ordered]@{ ServiceName = @([ordered]@{ Name = 'WinDefend' }) } }; Expect = "*known-bloat.json*fake-bloat*ServiceName*" }
            @{ Case = 'boolean in a match list'; File = 'known-bloat.json'; Change = { param($b) $b['known-bloat.json'].Entries[0].Match = [ordered]@{ FileName = @($true) } }; Expect = "*known-bloat.json*fake-bloat*FileName*" }
            @{ Case = 'number in a helper pattern list'; File = 'known-bloat.json'; Change = { param($b) $b['known-bloat.json'].HelperNamePatterns = @(5) }; Expect = "*known-bloat.json*HelperNamePatterns*" }
            @{ Case = 'number in a proof Signer list'; File = 'protected.json'; Change = { param($b) $b['protected.json'].Entries[0].Proof = [ordered]@{ Signer = @(7) } }; Expect = "*protected.json*fake-shield*Signer*" }
            @{ Case = 'object in a proof Folder list'; File = 'protected.json'; Change = { param($b) $b['protected.json'].Entries[0].Proof = [ordered]@{ Folder = @([ordered]@{ A = 1 }) } }; Expect = "*protected.json*fake-shield*Folder*" }
            @{ Case = 'boolean in a Binary list'; File = 'lolbins.json'; Change = { param($b) $b['lolbins.json'].Entries[0].Binary = @($false) }; Expect = "*lolbins.json*fake-encoded*Binary*" }
            @{ Case = 'duplicate core process Name, other case'; File = 'protected.json'; Change = { param($b) $b['protected.json'].CoreProcesses += [ordered]@{ Name = 'SVCHOST.exe'; Folders = @('C:\Windows\System32') } }; Expect = "*protected.json*SVCHOST.exe*" }
            @{ Case = 'duplicate Id within a file'; File = 'lolbins.json'; Change = { param($b) $b['lolbins.json'].Entries += $b['lolbins.json'].Entries[0] }; Expect = "*lolbins.json*fake-encoded*" }
        ) {
            $base = New-Base
            & $Change $base
            Set-Files $base
            { Get-Rules } | Should -Throw -ExpectedMessage $Expect
        }

        It 'names the bare file name when a file is missing' {
            $Files.Remove('protected.json')
            { Get-Rules } | Should -Throw -ExpectedMessage "Rule file 'protected.json': file not found"
        }

        It 'keeps the adapter error when a file is unreadable' {
            $Files['lolbins.json'] = [System.UnauthorizedAccessException]::new('Fake access denied')
            { Get-Rules } | Should -Throw -ExpectedMessage "Rule file 'lolbins.json': could not be read*Fake access denied*"
        }

        It 'throws a rule-file message when it is not run from inside the module' {
            . (Join-Path $ModuleBase 'Private\Engine\Get-BkRuleSet.ps1')
            { Get-BkRuleSet } | Should -Throw -ExpectedMessage '*Rule file*module*'
        }

        It 'refuses text with a replacement character, telling you to save as UTF-8' {
            $Files['protected.json'] = "{ `"Entries`": [], `"_x`": `"Soci$([char]0xFFFD)t$([char]0xFFFD)`" }"
            { Get-Rules } | Should -Throw -ExpectedMessage '*protected.json*UTF-8*'
        }

        It 'refuses <Case> and names the file' -ForEach @(
            @{ Case = 'invalid JSON'; Text = '{ "Entries": ' }
            @{ Case = 'empty text'; Text = '' }
            @{ Case = 'a top-level array'; Text = '[]' }
        ) {
            $Files['lolbins.json'] = $Text
            { Get-Rules } | Should -Throw -ExpectedMessage '*lolbins.json*'
        }
    }

    Context 'What it returns' {
        It 'returns a typed rule set with the five lists' {
            $rules = Get-Rules
            $rules.PSObject.TypeNames[0] | Should -Be 'BloatKiller.RuleSet'
            $rules.PSObject.Properties.Name | Should -Be @('KnownBloat', 'HelperNamePatterns', 'Protected', 'CoreProcesses', 'Lolbins')
            @($rules.KnownBloat).Count | Should -Be 1
            $rules.KnownBloat[0].PSObject.TypeNames[0] | Should -Be 'BloatKiller.KnownBloatRule'
            $rules.KnownBloat[0].Id | Should -Be 'fake-bloat'
            $rules.KnownBloat[0].SafeToDisable | Should -BeTrue
            $rules.HelperNamePatterns | Should -Be @('*updater*.exe')
        }

        It 'gives Match all six keys, empty when the file did not list them' {
            $match = (Get-Rules).KnownBloat[0].Match
            $match.PSObject.Properties.Name | Should -Be @('ServiceName', 'TaskPath', 'FileName', 'Signer', 'Company', 'Product')
            $match.ServiceName | Should -Be @('FakeSvc')
            @($match.TaskPath).Count | Should -Be 0
            ($match.Company -is [string[]]) | Should -BeTrue
        }

        It 'turns a single pattern given as a string into a one-item list' {
            $base = New-Base
            $base['known-bloat.json'].Entries[0].Match = [ordered]@{ FileName = 'one.exe' }
            Set-Files $base
            $match = (Get-Rules).KnownBloat[0].Match
            $match.FileName | Should -Be @('one.exe')
            ($match.FileName -is [string[]]) | Should -BeTrue
        }

        It 'puts Proof lists in Signer and Folder, expanding %VARIABLES% in folders' {
            $rule = (Get-Rules).Protected[0]
            $rule.PSObject.TypeNames[0] | Should -Be 'BloatKiller.ProtectedRule'
            $rule.Signer | Should -Be @('FakeShield Ltd')
            $rule.Folder | Should -Be @('C:\FakeRoot\FakeShield*')
            $rule.Match.FileName | Should -Be @('fakeshield.exe')
        }

        It 'leaves Signer or Folder empty when only the other is listed' {
            $base = New-Base
            $base['protected.json'].Entries[0].Proof = [ordered]@{ Signer = 'Only Signer' }
            Set-Files $base
            $rule = (Get-Rules).Protected[0]
            @($rule.Folder).Count | Should -Be 0
            $rule.Signer | Should -Be @('Only Signer')
        }

        It 'returns core processes with expanded folders' {
            $base = New-Base
            $base['protected.json'].CoreProcesses[0].Folders = @('%BK_TEST_ROOT%\System32', 'C:\Literal')
            Set-Files $base
            $core = (Get-Rules).CoreProcesses[0]
            $core.Name | Should -Be 'svchost.exe'
            $core.Folders | Should -Be @('C:\FakeRoot\System32', 'C:\Literal')
        }

        It 'returns ArgumentPattern as a regex that ignores case' {
            $rule = (Get-Rules).Lolbins[0]
            $rule.ArgumentPattern | Should -BeOfType [regex]
            $rule.ArgumentPattern.IsMatch('powershell -ENC abc') | Should -BeTrue
            $rule.Reason | Should -Be 'Encoded command.'
        }

        It 'accepts _note and a missing Notes, and an empty Entries list' {
            $base = New-Base
            $base['known-bloat.json'].Entries[0].Remove('Notes')
            $base['known-bloat.json'].Entries[0]['_note'] = 'Why this is here.'
            $base['lolbins.json'].Entries = @()
            Set-Files $base
            $rules = Get-Rules
            $rules.KnownBloat[0].Notes | Should -BeNullOrEmpty
            @($rules.Lolbins).Count | Should -Be 0
        }
    }
}

Describe 'Shipped rule files' {
    BeforeAll {
        # The repo's own files, read for real (not the system).
        $dataFolder = Join-Path -Path $ModuleBase -ChildPath 'Data'
        Mock -CommandName Get-BkFileText -ModuleName BloatKiller -MockWith {
            if (Test-Path -LiteralPath $Path) { [System.IO.File]::ReadAllText($Path) }
        }
        $script:Shipped = Get-Rules
        $script:KnownBloatText = [System.IO.File]::ReadAllText((Join-Path $dataFolder 'known-bloat.json'))
    }

    It 'load without error, with starter entries' {
        @($Shipped.KnownBloat).Count | Should -BeGreaterThan 0
        @($Shipped.Protected).Count | Should -BeGreaterThan 0
        @($Shipped.Lolbins).Count | Should -BeGreaterThan 0
    }

    It 'give every protected entry proof, and every known-bloat entry a valid Category' {
        foreach ($rule in $Shipped.Protected) { (@($rule.Signer).Count + @($rule.Folder).Count) | Should -BeGreaterThan 0 }
        foreach ($rule in $Shipped.KnownBloat) { $rule.Category | Should -BeIn @('Bloat', 'Pup') }
    }

    It 'list helper name patterns' {
        @($Shipped.HelperNamePatterns).Count | Should -BeGreaterThan 0
    }

    It 'list svchost.exe with System32 and SysWOW64, and lsass.exe, as core processes' {
        $svchost = @($Shipped.CoreProcesses | Where-Object Name -EQ 'svchost.exe')
        $svchost.Count | Should -Be 1
        ($svchost[0].Folders -join ';') | Should -BeLike '*System32*'
        ($svchost[0].Folders -join ';') | Should -BeLike '*SysWOW64*'
        @($Shipped.CoreProcesses | Where-Object Name -EQ 'lsass.exe').Count | Should -Be 1
    }

    It 'do not name a browser updater scheduled task as bloat (PLAN section 6 keeps those)' {
        $tasks = '\GoogleUpdateTaskMachineCore', '\GoogleUpdateTaskMachineUA', '\MicrosoftEdgeUpdateTaskMachineCore', '\MicrosoftEdgeUpdateTaskMachineUA'
        foreach ($task in $tasks) {
            foreach ($rule in $Shipped.KnownBloat) {
                foreach ($pattern in $rule.Match.TaskPath) { $task | Should -Not -BeLike $pattern }
            }
        }
    }

    It 'match powershell -<dash>EncodedCommand for every dash PowerShell accepts' -ForEach @(
        @{ Dash = '-' }, @{ Dash = '/' }, @{ Dash = [string][char]0x2013 }, @{ Dash = [string][char]0x2014 }, @{ Dash = [string][char]0x2015 }
    ) {
        $rule = @($Shipped.Lolbins | Where-Object Id -EQ 'powershell-encoded')[0]
        $rule.ArgumentPattern.IsMatch("powershell.exe ${Dash}EncodedCommand AAAA") | Should -BeTrue
    }

    It 'match certutil with an en dash before urlcache' {
        $rule = @($Shipped.Lolbins | Where-Object Id -EQ 'certutil-download')[0]
        $rule.ArgumentPattern.IsMatch("certutil.exe $([char]0x2013)urlcache -f x y") | Should -BeTrue
    }

    It 'are plain ASCII text' {
        $KnownBloatText | Should -Match '^[\x00-\x7F]*$'
    }
}

Describe 'Fakes in step with the real rule set' {
    BeforeAll {
        Mock -CommandName Get-BkFileText -ModuleName BloatKiller -MockWith {
            if (Test-Path -LiteralPath $Path) { [System.IO.File]::ReadAllText($Path) }
        }
        $script:Real = Get-Rules
        $script:Fake = New-BkFakeRuleSet
    }

    It 'gives the rule set the same property names as the real one' {
        $Fake.PSObject.Properties.Name | Should -Be $Real.PSObject.Properties.Name
    }

    It 'gives each rule kind the same property names as the real one: <Kind>' -ForEach @(
        @{ Kind = 'KnownBloat' }, @{ Kind = 'Protected' }, @{ Kind = 'CoreProcesses' }, @{ Kind = 'Lolbins' }
    ) {
        $Fake.$Kind[0].PSObject.Properties.Name | Should -Be $Real.$Kind[0].PSObject.Properties.Name
        $Fake.$Kind[0].PSObject.TypeNames[0] | Should -Be $Real.$Kind[0].PSObject.TypeNames[0]
    }

    It 'gives Match the same six keys, each a string[]' {
        $Fake.KnownBloat[0].Match.PSObject.Properties.Name | Should -Be $Real.KnownBloat[0].Match.PSObject.Properties.Name
        $Fake.Protected[0].Match.PSObject.Properties.Name | Should -Be $Real.Protected[0].Match.PSObject.Properties.Name
        ($Fake.KnownBloat[0].Match.ServiceName -is [string[]]) | Should -BeTrue
        ($Fake.KnownBloat[0].Match.TaskPath -is [string[]]) | Should -BeTrue
    }

    It 'gives the fake LOLBin a regex that ignores case' {
        $Fake.Lolbins[0].ArgumentPattern | Should -BeOfType [regex]
        $Fake.Lolbins[0].ArgumentPattern.IsMatch('X -ENC y') | Should -BeTrue
    }

    It 'replaces a list with the entries given, filling defaults' {
        $custom = New-BkFakeRuleSet -KnownBloat @(@{ Id = 'x'; Category = 'Pup'; Match = @{ Company = 'Fake Co' } })
        @($custom.KnownBloat).Count | Should -Be 1
        $custom.KnownBloat[0].Category | Should -Be 'Pup'
        $custom.KnownBloat[0].Match.Company | Should -Be @('Fake Co')
        $custom.KnownBloat[0].Action | Should -Not -BeNullOrEmpty
        @($custom.Protected).Count | Should -Be 1
    }

    It 'builds a context with the five properties and their defaults' {
        $context = New-BkFakeContext
        $context.PSObject.Properties.Name | Should -Be @('Rules', 'Scan', 'InstalledPrograms', 'Detections', 'Now')
        $context.Rules.PSObject.TypeNames[0] | Should -Be 'BloatKiller.RuleSet'
        $context.Scan.PSObject.TypeNames[0] | Should -Be 'BloatKiller.ScanResult'
        $context.Scan.IsElevated | Should -BeTrue
        @($context.Scan.Processes).Count | Should -Be 0
        @($context.InstalledPrograms).Count | Should -Be 0
        $context.Detections | Should -BeNullOrEmpty
        $context.Now | Should -Be ([datetime]'2026-01-15 10:00')
    }

    It 'treats empty Detections as "none", different from $null' {
        $null -eq (New-BkFakeContext -Detections @()).Detections | Should -BeFalse
    }
}
