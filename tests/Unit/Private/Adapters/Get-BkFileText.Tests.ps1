<#
    Tests for the Get-BkFileText adapter. Uses only Pester's TestDrive (a
    temporary folder created and deleted for this file); no real file is read.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-Read {
        param([string] $Path)
        InModuleScope BloatKiller -Parameters @{ Path = $Path } {
            param($Path)
            Get-BkFileText -Path $Path
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkFileText' {
    It 'returns the text of a file' {
        $file = Join-Path -Path $TestDrive -ChildPath 'fake.xml'
        [System.IO.File]::WriteAllText($file, "<Package>fake</Package>`r`n")
        Invoke-Read -Path $file | Should -BeExactly "<Package>fake</Package>`r`n"
    }

    It 'returns nothing for a missing <Case>' -ForEach @(
        @{ Case = 'file'; Child = 'missing.xml' }
        @{ Case = 'folder'; Child = 'NoSuchFolder\missing.xml' }
    ) {
        Invoke-Read -Path (Join-Path -Path $TestDrive -ChildPath $Child) | Should -BeNullOrEmpty
    }

    It 'throws for other failures, such as a folder given as the file' {
        { Invoke-Read -Path $TestDrive } | Should -Throw
    }
}
