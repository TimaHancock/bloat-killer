<#
    Tests for Select-BkMainPackage (no system access). Full names are made up.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-Select {
        param([string[]] $FullName)
        InModuleScope BloatKiller -Parameters @{ N = $FullName } {
            param($N)
            Select-BkMainPackage -FamilyName 'Contoso.FakeChat_8fakepub01' -FullName $N
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Select-BkMainPackage' {
    It 'returns the only main package' {
        Invoke-Select 'Contoso.FakeChat_1.2.3.0_x64__8fakepub01' | Should -BeExactly 'Contoso.FakeChat_1.2.3.0_x64__8fakepub01'
    }

    It 'skips resource packages, whatever their order' {
        Invoke-Select 'Contoso.FakeChat_1.2.3.0_neutral_split.scale-200_8fakepub01', 'Contoso.FakeChat_1.2.3.0_x64__8fakepub01', 'Contoso.FakeChat_1.2.3.0_neutral_split.language-de_8fakepub01' |
            Should -BeExactly 'Contoso.FakeChat_1.2.3.0_x64__8fakepub01'
    }

    It 'picks the newest version by number, not by text' {
        Invoke-Select 'Contoso.FakeChat_9.0.0.0_x64__8fakepub01', 'Contoso.FakeChat_10.0.0.0_x64__8fakepub01' |
            Should -BeExactly 'Contoso.FakeChat_10.0.0.0_x64__8fakepub01'
    }

    It 'throws, naming what is there, when only resource packages are listed' {
        { Invoke-Select 'Contoso.FakeChat_1.2.3.0_neutral_split.scale-200_8fakepub01' } |
            Should -Throw "*'Contoso.FakeChat_8fakepub01' has no main package*split.scale-200*"
    }
}
