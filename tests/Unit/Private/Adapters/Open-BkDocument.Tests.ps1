<#
    Tests for Open-BkDocument. Invoke-Item is faked: nothing is opened.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Open-BkDocument' {
    It 'opens the file by its literal path (brackets are not wildcards)' {
        Mock -CommandName Invoke-Item -ModuleName BloatKiller -MockWith { }
        InModuleScope BloatKiller { Open-BkDocument -Path 'C:\Fake\cards[1].html' }
        Should -Invoke Invoke-Item -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq 'C:\Fake\cards[1].html' }
    }

    It 'throws when the file can''t be opened' {
        Mock -CommandName Invoke-Item -ModuleName BloatKiller -MockWith { throw 'Fake: no program' }
        { InModuleScope BloatKiller { Open-BkDocument -Path 'C:\Fake\cards.html' } } | Should -Throw '*Fake: no program*'
    }
}
