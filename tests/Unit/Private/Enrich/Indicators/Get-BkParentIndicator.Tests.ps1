<#
    Tests for Get-BkParentIndicator (no system access: it reads the card it is given).
    Cards and programs are made up; folder paths are built from environment variables.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeScanItem.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeRuleSet.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeContext.ps1')

    # One running copy: its name, command line and path, and the names of its ancestors (oldest first).
    function New-Copy {
        param([string] $Name, [string[]] $Ancestor = @(), [string] $CommandLine = '', [AllowNull()][string] $Path = 'C:\Fake\x.exe', [switch] $NoLineage)
        $lineage = if ($NoLineage) { $null } else {
            [pscustomobject]@{ Ancestors = @($Ancestor | ForEach-Object { [pscustomobject]@{ Name = $_; CommandLine = '' } }); ParentMissing = ($Ancestor.Count -eq 0) }
        }
        [pscustomobject]@{
            Process = New-BkFakeScanItem 'BloatKiller.Process' @{ ProcessId = 100; Name = $Name; Path = $Path; CommandLine = $CommandLine }
            Lineage = $lineage
        }
    }

    function Invoke-Parent {
        param([object[]] $Copy)
        $card = [pscustomobject]@{ PSTypeName = 'BloatKiller.InfoCard'; Kind = 'Process'; Processes = @($Copy) }
        InModuleScope BloatKiller -Parameters @{ Card = $card; Context = (New-BkFakeContext) } {
            param($Card, $Context)
            Get-BkParentIndicator -Card $Card -Context $Context
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkParentIndicator' {
    Context 'Office parent' {
        It '<Parent> starting <Child> is Parent.OfficeShell High' -ForEach @(
            @{ Parent = 'winword.exe'; Child = 'cmd.exe' }
            @{ Parent = 'winword.exe'; Child = 'powershell.exe' }
            @{ Parent = 'winword.exe'; Child = 'wscript.exe' }
            @{ Parent = 'winword.exe'; Child = 'mshta.exe' }
            @{ Parent = 'WINWORD.EXE'; Child = 'CMD.EXE' }
        ) {
            $r = @(Invoke-Parent (New-Copy -Name $Child -Ancestor $Parent))
            $r.Count | Should -Be 1
            $r[0].Id | Should -Be 'Parent.OfficeShell'
            $r[0].Category | Should -Be 'Malicious'
            $r[0].Severity | Should -Be 'High'
        }

        It 'judges the parent, not the oldest ancestor' {
            $r = @(Invoke-Parent (New-Copy -Name 'cmd.exe' -Ancestor 'explorer.exe', 'winword.exe'))
            $r.Id | Should -Be 'Parent.OfficeShell'
        }

        It 'does not flag an Office program starting a non-shell' {
            @(Invoke-Parent (New-Copy -Name 'splwow64.exe' -Ancestor 'winword.exe')).Count | Should -Be 0
        }

        It 'does not read the oldest ancestor as the parent' {
            @(Invoke-Parent (New-Copy -Name 'cmd.exe' -Ancestor 'winword.exe', 'explorer.exe')).Count | Should -Be 0
        }
    }

    Context 'browser parent' {
        It 'flags chrome.exe starting powershell.exe as Parent.BrowserShell Medium' {
            $r = @(Invoke-Parent (New-Copy -Name 'powershell.exe' -Ancestor 'chrome.exe'))
            $r.Id | Should -Be 'Parent.BrowserShell'
            $r.Category | Should -Be 'Malicious'
            $r.Severity | Should -Be 'Medium'
        }

        It 'flags chrome.exe starting cmd.exe /c whoami' {
            @(Invoke-Parent (New-Copy -Name 'cmd.exe' -Ancestor 'chrome.exe' -CommandLine 'cmd.exe /c whoami')).Id | Should -Be 'Parent.BrowserShell'
        }

        It 'spares the browser-extension helper started through cmd.exe' {
            $cl = 'cmd.exe /d /c "C:\Fake\host.exe" chrome-extension://abc/'
            @(Invoke-Parent (New-Copy -Name 'cmd.exe' -Ancestor 'msedge.exe' -CommandLine $cl)).Count | Should -Be 0
        }

        It 'treats a script host the extension way as a hit (only cmd.exe is spared)' {
            @(Invoke-Parent (New-Copy -Name 'wscript.exe' -Ancestor 'chrome.exe' -CommandLine 'chrome-extension://abc/')).Id | Should -Be 'Parent.BrowserShell'
        }
    }

    Context 'service parent' {
        It 'does not flag a service from <Path>' -ForEach @(
            @{ Path = (Join-Path -Path $env:SystemRoot -ChildPath 'System32\svchost.exe') }
            @{ Path = (Join-Path -Path $env:ProgramFiles -ChildPath 'FakeVendor\svc.exe') }
            @{ Path = (Join-Path -Path $env:ProgramData -ChildPath 'Microsoft\Windows Defender\Platform\4.18\MsMpEng.exe') }
        ) {
            @(Invoke-Parent (New-Copy -Name 'svc.exe' -Ancestor 'services.exe' -Path $Path)).Count | Should -Be 0
        }

        It 'flags a service from <Path> as Parent.ServiceOutsideKnownFolders Medium' -ForEach @(
            @{ Path = (Join-Path -Path $env:ProgramData -ChildPath 'FakeVendor\svc.exe') }
            @{ Path = 'C:\Users\Public\svc.exe' }
            @{ Path = ($env:SystemRoot + 'Fake\x.exe') }
        ) {
            $r = @(Invoke-Parent (New-Copy -Name 'svc.exe' -Ancestor 'services.exe' -Path $Path))
            $r.Id | Should -Be 'Parent.ServiceOutsideKnownFolders'
            $r.Category | Should -Be 'Malicious'
            $r.Severity | Should -Be 'Medium'
        }

        It 'gives nothing when the path is not known' {
            @(Invoke-Parent (New-Copy -Name 'svc.exe' -Ancestor 'services.exe' -Path $null)).Count | Should -Be 0
        }
    }

    Context 'nothing to judge' {
        It 'gives nothing when the parent has exited' {
            @(Invoke-Parent (New-Copy -Name 'cmd.exe' -Ancestor @())).Count | Should -Be 0
        }

        It 'gives nothing when there is no lineage' {
            @(Invoke-Parent (New-Copy -Name 'cmd.exe' -NoLineage)).Count | Should -Be 0
        }

        It 'gives nothing when there are no copies' {
            @(Invoke-Parent @()).Count | Should -Be 0
        }
    }

    Context 'per card' {
        It 'gives one indicator for three copies, with all three in Detail' {
            $copies = 1..3 | ForEach-Object {
                $c = New-Copy -Name 'cmd.exe' -Ancestor 'winword.exe'
                $c.Process.ProcessId = 200 + $_
                $c
            }
            $r = @(Invoke-Parent $copies)
            $r.Count | Should -Be 1
            $r[0].Detail | Should -Be 'cmd.exe (PID 201), started by winword.exe; cmd.exe (PID 202), started by winword.exe; cmd.exe (PID 203), started by winword.exe'
        }

        It 'returns BloatKiller.Indicator objects with unique Parent. Ids' {
            $r = @(Invoke-Parent @(
                    (New-Copy -Name 'cmd.exe' -Ancestor 'winword.exe'),
                    (New-Copy -Name 'cmd.exe' -Ancestor 'chrome.exe')))
            $r | ForEach-Object { $_.PSObject.TypeNames[0] | Should -Be 'BloatKiller.Indicator' }
            @($r.Id | Select-Object -Unique).Count | Should -Be $r.Count
            $r.Id | Should -Be @('Parent.OfficeShell', 'Parent.BrowserShell')
        }
    }
}
