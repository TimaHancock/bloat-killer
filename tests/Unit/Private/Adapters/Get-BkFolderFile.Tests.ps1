<#
    Tests for the Get-BkFolderFile adapter.

    These never list a real folder on the machine. They use Pester's TestDrive:
    a temporary, empty folder that Pester creates for this test file and deletes
    afterwards. The test writes made-up files there and lists them.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-List {
        param([string] $Path)
        InModuleScope BloatKiller -Parameters @{ Path = $Path } {
            param($Path)
            Get-BkFolderFile -Path $Path
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkFolderFile' {

    Context 'a folder that exists' {
        BeforeAll {
            $script:Folder = Join-Path -Path $TestDrive -ChildPath 'FakeStartup'
            New-Item -ItemType Directory -Path $Folder | Out-Null
            Set-Content -LiteralPath (Join-Path $Folder 'visible.bat') -Value 'rem fake'
            $hidden = New-Item -ItemType File -Path (Join-Path $Folder 'hidden.bat')
            $hidden.Attributes = $hidden.Attributes -bor [IO.FileAttributes]::Hidden
            New-Item -ItemType Directory -Path (Join-Path $Folder 'SubFolder') | Out-Null

            $script:Result = @(Invoke-List -Path $Folder)
        }

        It 'lists every file, hidden ones included, and no folders' {
            ($Result.Name | Sort-Object) | Should -Be @('hidden.bat', 'visible.bat')
        }

        It 'returns the full path of each file' {
            ($Result | Where-Object Name -eq 'visible.bat').FullName | Should -Be (Join-Path $Folder 'visible.bat')
        }

        It 'tags its output as BloatKiller.FolderFile' {
            $Result[0].PSObject.TypeNames[0] | Should -Be 'BloatKiller.FolderFile'
        }
    }

    It 'returns nothing for a folder that does not exist' {
        @(Invoke-List -Path (Join-Path $TestDrive 'NoSuchFolder')).Count | Should -Be 0
    }

    It 'lets other errors (such as access denied) reach the caller' {
        Mock -CommandName Get-ChildItem -ModuleName BloatKiller -MockWith {
            throw [System.UnauthorizedAccessException]::new('Access is denied.')
        }
        { Invoke-List -Path 'C:\FakeLocked' } | Should -Throw '*Access is denied*'
    }
}
