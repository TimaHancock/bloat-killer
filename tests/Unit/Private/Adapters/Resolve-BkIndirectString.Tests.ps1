<#
    Tests for the Resolve-BkIndirectString adapter. Uses only made-up strings:
    a resource of a package that doesn't exist, and plain text.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-Resolve {
        param([string] $Text)
        InModuleScope BloatKiller -Parameters @{ Text = $Text } {
            param($Text)
            Resolve-BkIndirectString -Text $Text
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Resolve-BkIndirectString' {
    It 'returns nothing for a resource it cannot resolve' {
        Invoke-Resolve -Text '@{BloatKiller.FakeNotInstalled_1.0.0.0_x64__0000000000000?ms-resource://BloatKiller.FakeNotInstalled/Resources/AppName}' | Should -BeNullOrEmpty
    }

    It 'returns plain text unchanged, as Windows does' {
        Invoke-Resolve -Text 'Fake Chat' | Should -BeExactly 'Fake Chat'
    }
}
