<#
    Tests for the Get-BkFileSignature adapter. Uses only Pester's TestDrive (a
    temporary folder created and deleted for this file).
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-Check {
        param([string] $Path)
        InModuleScope BloatKiller -Parameters @{ Path = $Path } {
            param($Path)
            Get-BkFileSignature -Path $Path
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkFileSignature' {
    Context 'a made-up unsigned script' {
        BeforeAll {
            $script:File = Join-Path -Path $TestDrive -ChildPath 'FakeUnsigned[1].ps1'
            [System.IO.File]::WriteAllText($script:File, "'fake'`r`n")
            $script:Result = Invoke-Check -Path $script:File
        }

        It 'reports NotSigned with no certificates' {
            $Result.Status | Should -BeExactly 'NotSigned'
            $Result.SignerName | Should -BeNullOrEmpty
            $Result.SignerSubject | Should -BeNullOrEmpty
            $Result.IssuerName | Should -BeNullOrEmpty
            $Result.TimeStamperName | Should -BeNullOrEmpty
        }

        It 'returns BloatKiller.FileSignature with properties in the documented order' {
            $Result.PSObject.TypeNames[0] | Should -Be 'BloatKiller.FileSignature'
            $Result.PSObject.Properties.Name | Should -Be @('Status', 'StatusMessage', 'SignatureType', 'IsOSBinary', 'SignerName', 'SignerSubject', 'IssuerName', 'TimeStamperName')
        }
    }

    It 'throws for a missing file' {
        { Invoke-Check -Path (Join-Path -Path $TestDrive -ChildPath 'missing.exe') } | Should -Throw
    }
}
