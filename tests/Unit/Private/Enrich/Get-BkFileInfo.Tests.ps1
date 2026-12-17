<#
    Tests for Get-BkFileInfo. Every adapter is faked with made-up files,
    versions and certificates; nothing on this computer is read.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-Info {
        param([string] $Path)
        InModuleScope BloatKiller -Parameters @{ P = $Path } {
            param($P)
            Get-BkFileInfo -Path $P
        }
    }

    $script:FakePath = 'C:\Program Files\FakeVendor\FakeUpdater.exe'
    $script:FakeItem = [pscustomobject]@{
        FullName = $FakePath; Length = 2048 + 512
        CreationTime = (New-Object -TypeName DateTime -ArgumentList 2026, 1, 2, 3, 4, 5)
        LastWriteTime = (New-Object -TypeName DateTime -ArgumentList 2026, 6, 7, 8, 9, 10)
        FileDescription = 'Fake Updater '; ProductName = 'Fake Suite'; CompanyName = 'Fake Vendor Ltd'
        FileVersion = '1.2.3.4'; ProductVersion = '1.2'; OriginalFilename = 'FakeUpd.exe'
    }
    $script:FakeSignature = [pscustomobject]@{
        Status = 'Valid'; StatusMessage = 'Signature verified.'; SignatureType = 'Authenticode'; IsOSBinary = $false
        SignerName = 'Fake Vendor, Inc.'; SignerSubject = 'CN="Fake Vendor, Inc.", O="Fake Vendor, Inc.", L=Faketown, C=US'
        IssuerName = 'Fake Code Signing CA 2026'; TimeStamperName = 'Fake Timestamp Service'
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkFileInfo' {
    BeforeAll {
        # Defaults: a signed program. Contexts and tests override one adapter at a time.
        Mock -CommandName Write-Verbose -ModuleName BloatKiller
        Mock -CommandName Resolve-BkExecutablePath -ModuleName BloatKiller -MockWith { $script:FakePath }
        Mock -CommandName Get-BkFileItem -ModuleName BloatKiller -MockWith { $script:FakeItem }
        Mock -CommandName Get-BkFileSignature -ModuleName BloatKiller -MockWith { $script:FakeSignature }
        Mock -CommandName Get-BkFileHash -ModuleName BloatKiller -MockWith { 'ABC123' }
    }

    Context 'a signed program' {
        BeforeAll {
            $script:Result = Invoke-Info 'FakeUpdater.exe'
        }

        It 'keeps the requested path and reports the resolved one' {
            $Result.RequestedPath | Should -BeExactly 'FakeUpdater.exe'
            $Result.Path | Should -BeExactly $FakePath
            $Result.FileName | Should -BeExactly 'FakeUpdater.exe'
            $Result.Exists | Should -BeExactly $true
        }

        It 'maps the version resource, trimmed' {
            $Result.Description | Should -BeExactly 'Fake Updater'
            $Result.Product | Should -BeExactly 'Fake Suite'
            $Result.Company | Should -BeExactly 'Fake Vendor Ltd'
            $Result.Version | Should -BeExactly '1.2.3.4'
            $Result.ProductVersion | Should -BeExactly '1.2'
            $Result.OriginalFilename | Should -BeExactly 'FakeUpd.exe'
        }

        It 'gives the size in KB and the dates' {
            $Result.SizeKB | Should -Be 2.5
            $Result.CreatedAt | Should -Be $FakeItem.CreationTime
            $Result.ModifiedAt | Should -Be $FakeItem.LastWriteTime
        }

        It 'reports the signature and the certificate names' {
            $Result.SignatureStatus | Should -BeExactly 'Valid'
            $Result.SignatureType | Should -BeExactly 'Authenticode'
            $Result.IsOSBinary | Should -BeExactly $false
            $Result.Signer | Should -BeExactly 'Fake Vendor, Inc.'
            $Result.SignerSubject | Should -BeExactly $FakeSignature.SignerSubject
            $Result.Issuer | Should -BeExactly 'Fake Code Signing CA 2026'
            $Result.TimeStamper | Should -BeExactly 'Fake Timestamp Service'
        }

        It 'reports the hash' {
            $Result.Sha256 | Should -BeExactly 'ABC123'
        }

        It 'returns BloatKiller.FileInfo with properties in the planned order' {
            $Result.PSObject.TypeNames[0] | Should -Be 'BloatKiller.FileInfo'
            $Result.PSObject.Properties.Name | Should -Be @('RequestedPath', 'Path', 'Exists', 'FileName', 'Description', 'Product', 'Company', 'Version', 'ProductVersion', 'OriginalFilename', 'SizeKB', 'CreatedAt', 'ModifiedAt', 'SignatureStatus', 'SignatureType', 'IsOSBinary', 'Signer', 'SignerSubject', 'Issuer', 'TimeStamper', 'Sha256')
        }
    }

    It 'leaves version fields empty when the resource has only blanks' {
        $blank = $script:FakeItem.PSObject.Copy()
        foreach ($name in 'FileDescription', 'ProductName', 'CompanyName', 'FileVersion', 'ProductVersion', 'OriginalFilename') { $blank.$name = ' ' }
        Mock -CommandName Get-BkFileItem -ModuleName BloatKiller -MockWith { $blank }.GetNewClosure()
        $result = Invoke-Info $FakePath
        foreach ($name in 'Description', 'Product', 'Company', 'Version', 'ProductVersion', 'OriginalFilename') {
            $result.$name | Should -BeNullOrEmpty -Because $name
        }
    }

    It 'reports an unsigned file with no certificate names' {
        Mock -CommandName Get-BkFileSignature -ModuleName BloatKiller -MockWith {
            [pscustomobject]@{ Status = 'NotSigned'; StatusMessage = 'Not signed.'; SignatureType = $null; IsOSBinary = $null; SignerName = $null; SignerSubject = $null; IssuerName = $null; TimeStamperName = $null }
        }
        $result = Invoke-Info $FakePath
        $result.SignatureStatus | Should -BeExactly 'NotSigned'
        foreach ($name in 'Signer', 'SignerSubject', 'Issuer', 'TimeStamper') {
            $result.$name | Should -BeNullOrEmpty -Because $name
        }
    }

    It 'uses the names Windows gives, not the subject text (a crafted subject can name someone else)' {
        Mock -CommandName Get-BkFileSignature -ModuleName BloatKiller -MockWith {
            [pscustomobject]@{ Status = 'NotTrusted'; StatusMessage = ''; SignatureType = 'Catalog'; IsOSBinary = $true; SignerName = 'Evil Corp'; SignerSubject = 'O="Evil, CN=Microsoft Windows,", CN=Evil Corp, C=US'; IssuerName = ''; TimeStamperName = $null }
        }
        $result = Invoke-Info $FakePath
        $result.Signer | Should -BeExactly 'Evil Corp'
        $result.Issuer | Should -BeNullOrEmpty
        $result.SignatureType | Should -BeExactly 'Catalog'
        $result.IsOSBinary | Should -BeExactly $true
    }

    It 'takes the file name from a damaged path without failing' {
        Mock -CommandName Resolve-BkExecutablePath -ModuleName BloatKiller -MockWith { 'C:\FakeVendor\fake.exe" /bg' }
        Mock -CommandName Get-BkFileItem -ModuleName BloatKiller -MockWith { throw 'Illegal characters in path.' }
        $result = Invoke-Info '"C:\FakeVendor\fake.exe" /bg'
        $result.FileName | Should -BeExactly 'fake.exe" /bg'
        $result.Exists | Should -BeNullOrEmpty
    }

    Context 'not found' {
        It 'reports a bare name that is found nowhere, reading nothing' {
            Mock -CommandName Resolve-BkExecutablePath -ModuleName BloatKiller -MockWith { $null }
            $result = Invoke-Info 'nowhere.exe'
            $result.RequestedPath | Should -BeExactly 'nowhere.exe'
            $result.Path | Should -BeNullOrEmpty
            $result.Exists | Should -BeExactly $false
            Should -Invoke Get-BkFileItem -ModuleName BloatKiller -Times 0 -Exactly
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $Message -eq "Could not find program 'nowhere.exe'." }
        }

        It 'reports a path with no file, without checking the signature or hash' {
            Mock -CommandName Get-BkFileItem -ModuleName BloatKiller -MockWith { $null }
            $result = Invoke-Info $FakePath
            $result.Path | Should -BeExactly $FakePath
            $result.Exists | Should -BeExactly $false
            $result.SignatureStatus | Should -BeNullOrEmpty
            Should -Invoke Get-BkFileSignature -ModuleName BloatKiller -Times 0 -Exactly
            Should -Invoke Get-BkFileHash -ModuleName BloatKiller -Times 0 -Exactly
        }
    }

    Context 'one part fails: <Part>' -ForEach @(
        @{ Part = 'details'; Adapter = 'Get-BkFileItem'; Expected = "Could not read the details of '*': Access is denied." }
        @{ Part = 'signature'; Adapter = 'Get-BkFileSignature'; Expected = "Could not check the signature of '*': Access is denied." }
        @{ Part = 'hash'; Adapter = 'Get-BkFileHash'; Expected = "Could not hash '*': Access is denied." }
    ) {
        BeforeAll {
            Mock -CommandName $Adapter -ModuleName BloatKiller -MockWith { throw 'Access is denied.' }
            $script:Result = Invoke-Info $FakePath
        }

        It 'leaves that part empty and fills the rest' {
            if ($Part -eq 'details') {
                $Result.Exists | Should -BeNullOrEmpty
                $Result.Company | Should -BeNullOrEmpty
            } else {
                $Result.Exists | Should -BeExactly $true
                $Result.Company | Should -BeExactly 'Fake Vendor Ltd'
            }
            if ($Part -eq 'signature') { $Result.Signer | Should -BeNullOrEmpty } else { $Result.Signer | Should -BeExactly 'Fake Vendor, Inc.' }
            if ($Part -eq 'hash') { $Result.Sha256 | Should -BeNullOrEmpty } else { $Result.Sha256 | Should -BeExactly 'ABC123' }
        }

        It 'says which part and why' {
            Should -Invoke Write-Verbose -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter { $Message -like $Expected }
        }
    }
}
