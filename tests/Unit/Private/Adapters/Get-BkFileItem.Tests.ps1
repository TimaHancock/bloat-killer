<#
    Tests for the Get-BkFileItem adapter. Uses only Pester's TestDrive (a
    temporary folder created and deleted for this file).
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-Read {
        param([string] $Path)
        InModuleScope BloatKiller -Parameters @{ Path = $Path } {
            param($Path)
            Get-BkFileItem -Path $Path
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkFileItem' {
    Context 'a file' {
        BeforeAll {
            # '[' in the name: read literally, not as a wildcard.
            $script:File = Join-Path -Path $TestDrive -ChildPath 'Fake[1].txt'
            [System.IO.File]::WriteAllText($script:File, 'fake contents')
            $created = New-Object -TypeName DateTime -ArgumentList 2026, 1, 2, 3, 4, 5
            $written = New-Object -TypeName DateTime -ArgumentList 2026, 6, 7, 8, 9, 10
            [System.IO.File]::SetCreationTime($script:File, $created)
            [System.IO.File]::SetLastWriteTime($script:File, $written)
            $script:Item = Invoke-Read -Path $script:File
        }

        It 'reads the full name, size and dates' {
            $Item.FullName | Should -BeExactly $File
            $Item.Length | Should -Be 13
            $Item.CreationTime | Should -Be (New-Object -TypeName DateTime -ArgumentList 2026, 1, 2, 3, 4, 5)
            $Item.LastWriteTime | Should -Be (New-Object -TypeName DateTime -ArgumentList 2026, 6, 7, 8, 9, 10)
        }

        It 'has empty version fields for a file without a version resource' {
            foreach ($name in 'FileDescription', 'ProductName', 'CompanyName', 'FileVersion', 'ProductVersion', 'OriginalFilename') {
                $Item.$name | Should -BeNullOrEmpty -Because $name
            }
        }

        It 'returns BloatKiller.FileItem with properties in the documented order' {
            $Item.PSObject.TypeNames[0] | Should -Be 'BloatKiller.FileItem'
            $Item.PSObject.Properties.Name | Should -Be @('FullName', 'Length', 'CreationTime', 'LastWriteTime', 'FileDescription', 'ProductName', 'CompanyName', 'FileVersion', 'ProductVersion', 'OriginalFilename')
        }
    }

    It 'returns nothing for <Case>' -ForEach @(
        @{ Case = 'a missing file'; Child = 'missing.exe' }
        @{ Case = 'a missing folder'; Child = 'NoSuchFolder\missing.exe' }
        @{ Case = 'a folder'; Child = '' }
    ) {
        Invoke-Read -Path (Join-Path -Path $TestDrive -ChildPath $Child) | Should -BeNullOrEmpty
    }
}
