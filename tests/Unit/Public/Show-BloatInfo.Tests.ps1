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
        $path = @((New-BkFakeCard), (New-BkFakeCard)) | Show-BloatInfo
        $path | Should -BeLike (Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'BloatKiller-cards-*.html')
        $path | Should -Match '-\d{8}-\d{6}-\d{3}\.html$'
        Should -Invoke Set-BkFileText -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $Path -eq $path -and $Text -eq '<page cards=2 redact=False>' }
        Should -Invoke Open-BkDocument -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $Path -eq $path }
    }

    It 'writes to -Path, given as a full path, and passes -Redact on' {
        $path = New-BkFakeCard | Show-BloatInfo -Redact -Path 'TestDrive:\cards.html'
        $path | Should -BeExactly (Join-Path -Path $TestDrive -ChildPath 'cards.html')
        Should -Invoke Set-BkFileText -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $Path -eq $path -and $Text -eq '<page cards=1 redact=True>' }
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
