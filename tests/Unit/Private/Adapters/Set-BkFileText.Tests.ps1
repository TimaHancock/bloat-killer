<#
    Tests for the Set-BkFileText adapter. Writes only inside Pester's TestDrive.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Set-BkFileText' {
    It 'writes the text as UTF-8 without a byte-order mark, replacing what was there' {
        $path = Join-Path -Path $TestDrive -ChildPath 'card.txt'
        Set-Content -LiteralPath $path -Value 'old text that is longer'
        InModuleScope BloatKiller -Parameters @{ Path = $path } { param($Path) Set-BkFileText -Path $Path -Text "Fake card $([char]0xE9)`nline two" }
        [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8) | Should -BeExactly "Fake card $([char]0xE9)`nline two"
        ([IO.File]::ReadAllBytes($path))[0] | Should -Be ([byte][char]'F')
    }

    It 'writes nothing with -WhatIf' {
        $path = Join-Path -Path $TestDrive -ChildPath 'whatif.txt'
        InModuleScope BloatKiller -Parameters @{ Path = $path } { param($Path) Set-BkFileText -Path $Path -Text 'x' -WhatIf }
        Test-Path -LiteralPath $path | Should -BeFalse
    }

    It 'passes on an error, such as a missing folder' {
        $path = Join-Path -Path $TestDrive -ChildPath 'no-such-folder\card.txt'
        { InModuleScope BloatKiller -Parameters @{ Path = $path } { param($Path) Set-BkFileText -Path $Path -Text 'x' } } | Should -Throw
    }
}
