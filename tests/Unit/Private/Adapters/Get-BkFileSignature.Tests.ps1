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

    Context 'a signed file (Get-AuthenticodeSignature faked with made-up certificates built in memory)' {
        BeforeAll {
            # Nothing is written to a certificate store: the certificates exist
            # only in this test's memory.
            $newKey = { [System.Security.Cryptography.RSA]::Create(2048) }
            $sha256 = [System.Security.Cryptography.HashAlgorithmName]::SHA256
            $pkcs1 = [System.Security.Cryptography.RSASignaturePadding]::Pkcs1
            $from = [DateTimeOffset]::Now.AddDays(-1)
            $to = [DateTimeOffset]::Now.AddDays(1)
            $caRequest = New-Object System.Security.Cryptography.X509Certificates.CertificateRequest -ArgumentList 'CN=Fake Root CA, O=Fake Trust', (& $newKey), $sha256, $pkcs1
            $caRequest.CertificateExtensions.Add((New-Object System.Security.Cryptography.X509Certificates.X509BasicConstraintsExtension -ArgumentList $true, $false, 0, $true))
            $ca = $caRequest.CreateSelfSigned($from, $to)
            # A subject crafted so naive text parsing would read "Microsoft Windows".
            $leafRequest = New-Object System.Security.Cryptography.X509Certificates.CertificateRequest -ArgumentList 'O="Evil, CN=Microsoft Windows,", CN=Fake Vendor', (& $newKey), $sha256, $pkcs1
            $script:Leaf = $leafRequest.Create($ca, $from, $to, [byte[]](1, 2, 3, 4))
            $stampRequest = New-Object System.Security.Cryptography.X509Certificates.CertificateRequest -ArgumentList 'O=Fake Stamp Org', (& $newKey), $sha256, $pkcs1
            $script:Stamp = $stampRequest.CreateSelfSigned($from, $to)

            Mock -CommandName Get-AuthenticodeSignature -ModuleName BloatKiller -MockWith {
                [pscustomobject]@{
                    Status = 'NotTrusted'; StatusMessage = 'Fake message.'; SignatureType = 'Authenticode'; IsOSBinary = $false
                    SignerCertificate = $script:Leaf; TimeStamperCertificate = $script:Stamp
                }
            }
            $script:Signed = Invoke-Check -Path 'C:\FakeVendor\fake.exe'
        }

        It 'reports the status and kind as text' {
            $Signed.Status | Should -BeExactly 'NotTrusted'
            $Signed.StatusMessage | Should -BeExactly 'Fake message.'
            $Signed.SignatureType | Should -BeExactly 'Authenticode'
            $Signed.IsOSBinary | Should -BeExactly $false
        }

        It 'names the signer from the certificate, not from the subject text' {
            $Signed.SignerName | Should -BeExactly 'Fake Vendor'
            $Signed.SignerSubject | Should -BeExactly $Leaf.Subject
        }

        It 'names the issuer and the timestamper (no CN: the organisation)' {
            $Signed.IssuerName | Should -BeExactly 'Fake Root CA'
            $Signed.TimeStamperName | Should -BeExactly 'Fake Stamp Org'
        }
    }

    It 'throws for a missing file' {
        { Invoke-Check -Path (Join-Path -Path $TestDrive -ChildPath 'missing.exe') } | Should -Throw
    }
}
