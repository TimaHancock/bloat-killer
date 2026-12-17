<#
    Tests for Show-BloatInfo, on made-up cards. The file writer and the
    opener are faked: nothing is written or opened.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Shared\New-BkFakeScanItem.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Shared\New-BkFakeCard.ps1')
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Show-BloatInfo' {
    BeforeEach {
        Mock -CommandName Set-BkFileText -ModuleName BloatKiller -MockWith { }
        Mock -CommandName Open-BkDocument -ModuleName BloatKiller -MockWith { }
        Mock -CommandName ConvertTo-BkCardHtml -ModuleName BloatKiller -MockWith { "<page cards=$(@($Card).Count) redact=$([bool]$Redact)>" }
    }

    It 'writes one page for all cards to the temp folder, opens it and returns its path' {
        $returned = @((New-BkFakeCard), (New-BkFakeCard)) | Show-BloatInfo
        $returned | Should -BeLike (Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'BloatKiller-cards-*.html')
        $returned | Should -Match '-\d{8}-\d{6}-\d{3}\.html$'
        Should -Invoke Set-BkFileText -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $Path -eq $returned -and $Text -eq '<page cards=2 redact=False>' }
        Should -Invoke Open-BkDocument -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $Path -eq $returned }
    }

    It 'writes to -Path, given as a full path, and passes -Redact on' {
        $returned = New-BkFakeCard | Show-BloatInfo -Redact -Path 'TestDrive:\cards.html'
        $returned | Should -BeExactly (Join-Path -Path $TestDrive -ChildPath 'cards.html')
        Should -Invoke Set-BkFileText -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $Path -eq $returned -and $Text -eq '<page cards=1 redact=True>' }
    }

    It 'opens nothing and returns nothing when the page can''t be written' {
        Mock -CommandName Set-BkFileText -ModuleName BloatKiller -MockWith { throw 'Fake: file is locked' }
        $returned = New-BkFakeCard | Show-BloatInfo -Path 'TestDrive:\cards.html' -ErrorVariable failed -ErrorAction SilentlyContinue
        $returned | Should -BeNullOrEmpty
        @($failed | Where-Object { "$_" -like 'Could not write the page to*cards.html, so nothing is opened: Fake: file is locked' }) | Should -HaveCount 1
        Should -Invoke Open-BkDocument -ModuleName BloatKiller -Times 0 -Exactly
    }

    It 'returns the path even when opening fails under -ErrorAction Stop' {
        Mock -CommandName Open-BkDocument -ModuleName BloatKiller -MockWith { throw 'Fake: no program for .html' }
        $out = [System.Collections.Generic.List[object]]::new()
        { New-BkFakeCard | Show-BloatInfo -Path 'TestDrive:\cards.html' -ErrorAction Stop | ForEach-Object { $out.Add($_) } } | Should -Throw '*could not be opened*'
        $out | Should -Be @((Join-Path -Path $TestDrive -ChildPath 'cards.html'))
    }

    It 'refuses a -Path that a browser would not open' {
        { New-BkFakeCard | Show-BloatInfo -Path 'TestDrive:\cards.txt' } | Should -Throw -ErrorId 'ParameterArgumentValidationError,Show-BloatInfo'
        New-BkFakeCard | Show-BloatInfo -Path 'TestDrive:\cards.HTM' | Should -Not -BeNullOrEmpty
    }

    It 'writes and opens nothing with -WhatIf' {
        New-BkFakeCard | Show-BloatInfo -WhatIf | Should -BeNullOrEmpty
        Should -Invoke Set-BkFileText -ModuleName BloatKiller -Times 0 -Exactly
        Should -Invoke Open-BkDocument -ModuleName BloatKiller -Times 0 -Exactly
    }

    It 'warns and does nothing when no cards come in' {
        @() | Show-BloatInfo -WarningVariable warned -WarningAction SilentlyContinue | Should -BeNullOrEmpty
        $warned | Should -HaveCount 1
        Should -Invoke Set-BkFileText -ModuleName BloatKiller -Times 0 -Exactly
    }

    It 'names the written page when it can''t be opened, and still returns its path' {
        Mock -CommandName Open-BkDocument -ModuleName BloatKiller -MockWith { throw 'Fake: no program for .html' }
        $path = New-BkFakeCard | Show-BloatInfo -Path 'TestDrive:\cards.html' -ErrorVariable failed -ErrorAction SilentlyContinue
        $path | Should -BeExactly (Join-Path -Path $TestDrive -ChildPath 'cards.html')
        @($failed | Where-Object { "$_" -like 'The page is written to*cards.html but could not be opened: Fake: no program for .html' }) | Should -HaveCount 1
    }
}
