<#
    Tests for Get-BkProgramFile. Items are made up. Full paths need no file
    access; where a bare name is used, Resolve-BkExecutablePath is faked.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Shared\New-BkFakeScanItem.ps1')

    function Invoke-ProgramFile($Item) {
        InModuleScope BloatKiller -Parameters @{ Item = $Item } { param($Item) @(Get-BkProgramFile -Item $Item) }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkProgramFile' {
    BeforeAll {
        # No test here may read disk or registry: every path is full, and a bare
        # name is faked where used. These make any slip fail loudly.
        Mock -CommandName Get-BkFileItem -ModuleName BloatKiller -MockWith { throw 'Test touched the disk' }
        Mock -CommandName Read-BkRegistryKey -ModuleName BloatKiller -MockWith { throw 'Test read the registry' }
    }

    Context 'each kind of item' {
        It 'a process gives its path' {
            Invoke-ProgramFile (New-BkFakeScanItem 'BloatKiller.Process' @{ Path = 'C:\Program Files\FakeVendor\fakeapp.exe' }) |
                Should -Be @('C:\Program Files\FakeVendor\fakeapp.exe')
        }

        It 'a service in a shared svchost gives its DLL, not svchost' {
            Invoke-ProgramFile (New-BkFakeScanItem 'BloatKiller.Service' @{ ExecutablePath = 'C:\Windows\System32\svchost.exe'; ServiceDll = 'C:\Windows\System32\fakesvc.dll' }) |
                Should -Be @('C:\Windows\System32\fakesvc.dll')
        }

        It 'a service of its own gives its program' {
            Invoke-ProgramFile (New-BkFakeScanItem 'BloatKiller.Service' @{ ExecutablePath = 'C:\Program Files\FakeVendor\fakesvc.exe'; ServiceDll = $null }) |
                Should -Be @('C:\Program Files\FakeVendor\fakesvc.exe')
        }

        It 'a startup entry gives its program' {
            Invoke-ProgramFile (New-BkFakeScanItem 'BloatKiller.StartupItem' @{ ExecutablePath = 'C:\Program Files\FakeVendor\tray.exe' }) |
                Should -Be @('C:\Program Files\FakeVendor\tray.exe')
        }

        It 'a task gives every action, a COM handler''s DLL included, each once' {
            $task = New-BkFakeScanItem 'BloatKiller.ScheduledTask' @{ Actions = @(
                    [pscustomobject]@{ Type = 'Exec'; ExecutablePath = 'C:\Program Files\FakeVendor\update.exe' }
                    [pscustomobject]@{ Type = 'ComHandler'; ExecutablePath = 'C:\Program Files\FakeVendor\handler.dll' }
                    [pscustomobject]@{ Type = 'Exec'; ExecutablePath = 'c:\program files\fakevendor\UPDATE.exe' }
                    [pscustomobject]@{ Type = 'ComHandler'; ExecutablePath = $null }
                ) }
            Invoke-ProgramFile $task | Should -Be @('C:\Program Files\FakeVendor\update.exe', 'C:\Program Files\FakeVendor\handler.dll')
        }

        It 'a task with no actions gives nothing' {
            (Invoke-ProgramFile (New-BkFakeScanItem 'BloatKiller.ScheduledTask' @{ Actions = @() })).Count | Should -Be 0
        }

        It 'anything else is an error' {
            { Invoke-ProgramFile ([pscustomobject]@{ Path = 'C:\x.exe' }) } | Should -Throw -ExpectedMessage '*not a scan item*'
        }
    }

    Context 'clean-up and search' {
        It 'reads / as \' {
            Invoke-ProgramFile (New-BkFakeScanItem 'BloatKiller.StartupItem' @{ ExecutablePath = 'C:/Program Files/FakeVendor/tray.exe' }) |
                Should -Be @('C:\Program Files\FakeVendor\tray.exe')
        }

        It 'searches for a bare name and leaves out one found nowhere' {
            Mock -CommandName Resolve-BkExecutablePath -ModuleName BloatKiller -MockWith {
                if ($Path -eq 'fakeapp.exe') { 'C:\Fake\Bin\fakeapp.exe' } else { $null }
            }
            $task = New-BkFakeScanItem 'BloatKiller.ScheduledTask' @{ Actions = @(
                    [pscustomobject]@{ Type = 'Exec'; ExecutablePath = 'fakeapp.exe' }
                    [pscustomobject]@{ Type = 'Exec'; ExecutablePath = 'missing.exe' }
                ) }
            Invoke-ProgramFile $task | Should -Be @('C:\Fake\Bin\fakeapp.exe')
            Should -Invoke Resolve-BkExecutablePath -ModuleName BloatKiller -Times 2 -Exactly
        }

        It 'leaves out a path that still holds a per-user variable (a task run as someone else)' {
            $task = New-BkFakeScanItem 'BloatKiller.ScheduledTask' @{ Actions = @(
                    [pscustomobject]@{ Type = 'Exec'; ExecutablePath = '%LOCALAPPDATA%\FakeVendor\updater.exe' }
                    [pscustomobject]@{ Type = 'Exec'; ExecutablePath = 'C:\Program Files\FakeVendor\update.exe' }
                ) }
            Invoke-ProgramFile $task | Should -Be @('C:\Program Files\FakeVendor\update.exe')
        }

        It 'gives nothing for a process with no path (access denied)' {
            (Invoke-ProgramFile (New-BkFakeScanItem 'BloatKiller.Process' @{ Path = $null })).Count | Should -Be 0
        }
    }

    Context '-NoSearch' {
        BeforeAll {
            Mock -CommandName Resolve-BkExecutablePath -ModuleName BloatKiller -MockWith { throw 'Test searched for a program' }
        }

        It 'gives the same result as the default for full paths of each kind' {
            $items = @(
                (New-BkFakeScanItem 'BloatKiller.Process' @{ Path = 'C:\Program Files\FakeVendor\fakeapp.exe' })
                (New-BkFakeScanItem 'BloatKiller.Service' @{ ExecutablePath = 'C:\Windows\System32\svchost.exe'; ServiceDll = 'C:\Windows\System32\fakesvc.dll' })
                (New-BkFakeScanItem 'BloatKiller.StartupItem' @{ ExecutablePath = 'C:\Program Files\FakeVendor\tray.exe' })
                (New-BkFakeScanItem 'BloatKiller.ScheduledTask' @{ Actions = @(
                        [pscustomobject]@{ Type = 'Exec'; ExecutablePath = 'C:\Program Files\FakeVendor\update.exe' }
                        [pscustomobject]@{ Type = 'ComHandler'; ExecutablePath = 'C:\Program Files\FakeVendor\handler.dll' }
                    ) })
            )
            $expected = @(
                , @('C:\Program Files\FakeVendor\fakeapp.exe')
                , @('C:\Windows\System32\fakesvc.dll')
                , @('C:\Program Files\FakeVendor\tray.exe')
                , @('C:\Program Files\FakeVendor\update.exe', 'C:\Program Files\FakeVendor\handler.dll')
            )
            for ($i = 0; $i -lt $items.Count; $i++) {
                $result = InModuleScope BloatKiller -Parameters @{ Item = $items[$i] } { param($Item) @(Get-BkProgramFile -Item $Item -NoSearch) }
                $result | Should -Be $expected[$i]
            }
        }

        It 'leaves out a bare name and never searches for it' {
            $item = New-BkFakeScanItem 'BloatKiller.StartupItem' @{ ExecutablePath = 'fake.exe' }
            $result = InModuleScope BloatKiller -Parameters @{ Item = $item } { param($Item) @(Get-BkProgramFile -Item $Item -NoSearch) }
            $result.Count | Should -Be 0
            Should -Invoke Resolve-BkExecutablePath -ModuleName BloatKiller -Times 0 -Exactly
        }

        It 'reads / as \' {
            $item = New-BkFakeScanItem 'BloatKiller.StartupItem' @{ ExecutablePath = 'C:/Fake/a.exe' }
            InModuleScope BloatKiller -Parameters @{ Item = $item } { param($Item) @(Get-BkProgramFile -Item $Item -NoSearch) } |
                Should -Be @('C:\Fake\a.exe')
        }

        It 'still leaves out a path that holds a per-user variable, and gives a repeated path once' {
            $task = New-BkFakeScanItem 'BloatKiller.ScheduledTask' @{ Actions = @(
                    [pscustomobject]@{ Type = 'Exec'; ExecutablePath = '%LOCALAPPDATA%\FakeVendor\updater.exe' }
                    [pscustomobject]@{ Type = 'Exec'; ExecutablePath = 'C:\Fake\a.exe' }
                    [pscustomobject]@{ Type = 'Exec'; ExecutablePath = 'c:\fake\A.EXE' }
                ) }
            InModuleScope BloatKiller -Parameters @{ Item = $task } { param($Item) @(Get-BkProgramFile -Item $Item -NoSearch) } |
                Should -Be @('C:\Fake\a.exe')
        }
    }
}
