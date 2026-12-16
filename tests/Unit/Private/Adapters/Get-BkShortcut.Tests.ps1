<#
    Tests for the Get-BkShortcut adapter.

    These never read a real shortcut on the machine. They make a shortcut in
    Pester's TestDrive: (a temporary folder Pester deletes afterwards) pointing
    at a made-up program, then read it back.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-Read {
        param([string] $Path)
        InModuleScope BloatKiller -Parameters @{ Path = $Path } {
            param($Path)
            Get-BkShortcut -Path $Path
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkShortcut' {

    Context 'a shortcut made for the test' {
        BeforeAll {
            $script:LinkPath = Join-Path -Path $TestDrive -ChildPath 'FakeChat.lnk'
            $shell = New-Object -ComObject 'WScript.Shell'
            $link = $shell.CreateShortcut($LinkPath)
            $link.TargetPath = 'C:\FakeVendor\FakeChat\chat.exe'
            $link.Arguments = '--minimized --fake'
            $link.Save()
            [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)

            $script:BytesBefore = [IO.File]::ReadAllBytes($LinkPath)
            $script:Result = Invoke-Read -Path $LinkPath
        }

        It 'reads the target path' {
            $Result.TargetPath | Should -Be 'C:\FakeVendor\FakeChat\chat.exe'
        }

        It 'reads the arguments' {
            $Result.Arguments | Should -Be '--minimized --fake'
        }

        It 'leaves the shortcut file unchanged' {
            [IO.File]::ReadAllBytes($LinkPath) | Should -Be $BytesBefore
        }

        It 'tags its output as BloatKiller.Shortcut' {
            $Result.PSObject.TypeNames[0] | Should -Be 'BloatKiller.Shortcut'
        }
    }

    It 'refuses a file that is not a .lnk shortcut' {
        $batch = Join-Path -Path $TestDrive -ChildPath 'fake.bat'
        Set-Content -LiteralPath $batch -Value 'rem fake'
        { Invoke-Read -Path $batch } | Should -Throw '*Not a shortcut*'
    }

    It 'throws for a shortcut that does not exist' {
        { Invoke-Read -Path (Join-Path $TestDrive 'missing.lnk') } | Should -Throw '*not found*'
    }
}
