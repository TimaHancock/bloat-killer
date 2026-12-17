<#
    Tests for Get-BkProgramFile. Items are made up. Full paths need no file
    access; where a bare name is used, Resolve-BkExecutablePath is faked.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function New-Item2([string] $TypeName, [hashtable] $Fields) {
        $Fields['PSTypeName'] = $TypeName
        [pscustomobject]$Fields
    }

    function Invoke-ProgramFile($Item) {
        InModuleScope BloatKiller -Parameters @{ Item = $Item } { param($Item) @(Get-BkProgramFile -Item $Item) }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkProgramFile' {
    Context 'each kind of item' {
        It 'a process gives its path' {
            Invoke-ProgramFile (New-Item2 'BloatKiller.Process' @{ Path = 'C:\Program Files\FakeVendor\fakeapp.exe' }) |
                Should -Be @('C:\Program Files\FakeVendor\fakeapp.exe')
        }

        It 'a service in a shared svchost gives its DLL, not svchost' {
            Invoke-ProgramFile (New-Item2 'BloatKiller.Service' @{ ExecutablePath = 'C:\Windows\System32\svchost.exe'; ServiceDll = 'C:\Windows\System32\fakesvc.dll' }) |
                Should -Be @('C:\Windows\System32\fakesvc.dll')
        }

        It 'a service of its own gives its program' {
            Invoke-ProgramFile (New-Item2 'BloatKiller.Service' @{ ExecutablePath = 'C:\Program Files\FakeVendor\fakesvc.exe'; ServiceDll = $null }) |
                Should -Be @('C:\Program Files\FakeVendor\fakesvc.exe')
        }

        It 'a startup entry gives its program' {
            Invoke-ProgramFile (New-Item2 'BloatKiller.StartupItem' @{ ExecutablePath = 'C:\Program Files\FakeVendor\tray.exe' }) |
                Should -Be @('C:\Program Files\FakeVendor\tray.exe')
        }

        It 'a task gives every action, a COM handler''s DLL included, each once' {
            $task = New-Item2 'BloatKiller.ScheduledTask' @{ Actions = @(
                    [pscustomobject]@{ Type = 'Exec'; ExecutablePath = 'C:\Program Files\FakeVendor\update.exe' }
                    [pscustomobject]@{ Type = 'ComHandler'; ExecutablePath = 'C:\Program Files\FakeVendor\handler.dll' }
                    [pscustomobject]@{ Type = 'Exec'; ExecutablePath = 'c:\program files\fakevendor\UPDATE.exe' }
                    [pscustomobject]@{ Type = 'ComHandler'; ExecutablePath = $null }
                ) }
            Invoke-ProgramFile $task | Should -Be @('C:\Program Files\FakeVendor\update.exe', 'C:\Program Files\FakeVendor\handler.dll')
        }

        It 'a task with no actions gives nothing' {
            (Invoke-ProgramFile (New-Item2 'BloatKiller.ScheduledTask' @{ Actions = @() })).Count | Should -Be 0
        }

        It 'anything else is an error' {
            { Invoke-ProgramFile ([pscustomobject]@{ Path = 'C:\x.exe' }) } | Should -Throw -ExpectedMessage '*not a scan item*'
        }
    }

    Context 'clean-up and search' {
        It 'reads / as \ and expands variables' {
            Invoke-ProgramFile (New-Item2 'BloatKiller.StartupItem' @{ ExecutablePath = '%ProgramFiles%/FakeVendor/tray.exe' }) |
                Should -Be @((Join-Path -Path $env:ProgramFiles -ChildPath 'FakeVendor\tray.exe'))
        }

        It 'searches for a bare name and leaves out one found nowhere' {
            Mock -CommandName Resolve-BkExecutablePath -ModuleName BloatKiller -MockWith {
                if ($Path -eq 'fakeapp.exe') { 'C:\Fake\Bin\fakeapp.exe' } else { $null }
            }
            $task = New-Item2 'BloatKiller.ScheduledTask' @{ Actions = @(
                    [pscustomobject]@{ Type = 'Exec'; ExecutablePath = 'fakeapp.exe' }
                    [pscustomobject]@{ Type = 'Exec'; ExecutablePath = 'missing.exe' }
                ) }
            Invoke-ProgramFile $task | Should -Be @('C:\Fake\Bin\fakeapp.exe')
            Should -Invoke Resolve-BkExecutablePath -ModuleName BloatKiller -Times 2 -Exactly
        }

        It 'gives nothing for a process with no path (access denied)' {
            (Invoke-ProgramFile (New-Item2 'BloatKiller.Process' @{ Path = $null })).Count | Should -Be 0
        }
    }
}
