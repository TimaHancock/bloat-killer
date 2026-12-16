<#
    Tests for the Get-BkFileHash adapter. Uses only Pester's TestDrive (a
    temporary folder created and deleted for this file).
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-Hash {
        param([string] $Path)
        InModuleScope BloatKiller -Parameters @{ Path = $Path } {
            param($Path)
            Get-BkFileHash -Path $Path
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkFileHash' {
    It 'returns the SHA-256 in upper-case hex' {
        $file = Join-Path -Path $TestDrive -ChildPath 'abc[1].txt'
        [System.IO.File]::WriteAllText($file, 'abc')
        # The published SHA-256 test vector for "abc" (FIPS 180-2).
        Invoke-Hash -Path $file | Should -BeExactly 'BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD'
    }

    It 'throws for a missing file' {
        { Invoke-Hash -Path (Join-Path -Path $TestDrive -ChildPath 'missing.exe') } | Should -Throw
    }
}
