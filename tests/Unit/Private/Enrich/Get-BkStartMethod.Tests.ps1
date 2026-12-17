<#
    Tests for Get-BkStartMethod, on a made-up scan. Every path is a full
    path, so nothing is searched for on disk.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function New-Row([string] $TypeName, [hashtable] $Fields) {
        $Fields['PSTypeName'] = $TypeName
        [pscustomobject]$Fields
    }
    function New-Task([string] $Name, [string[]] $Paths) {
        New-Row 'BloatKiller.ScheduledTask' @{ FullName = $Name; Actions = @($Paths | ForEach-Object { [pscustomobject]@{ Type = 'Exec'; ExecutablePath = $_ } }) }
    }

    $app = 'C:\Program Files\FakeVendor\fakeapp.exe'
    $script:Scan = [pscustomobject]@{
        PSTypeName     = 'BloatKiller.ScanResult'
        Services       = @(
            New-Row 'BloatKiller.Service' @{ Name = 'FakeAppService'; ExecutablePath = 'c:\program files\fakevendor\FAKEAPP.exe'; ServiceDll = $null }
            New-Row 'BloatKiller.Service' @{ Name = 'FakeShared1'; ExecutablePath = 'C:\Windows\System32\svchost.exe'; ServiceDll = 'C:\Windows\System32\fakeshared.dll' }
            New-Row 'BloatKiller.Service' @{ Name = 'FakeShared2'; ExecutablePath = 'C:\Windows\System32\svchost.exe'; ServiceDll = 'C:\Windows\System32\fakeother.dll' }
            New-Row 'BloatKiller.Service' @{ Name = 'FakeOther'; ExecutablePath = 'C:\Program Files\OtherVendor\other.exe'; ServiceDll = $null }
        )
        StartupItems   = @(
            New-Row 'BloatKiller.StartupItem' @{ Name = 'FakeAppTray'; ExecutablePath = $app }
            New-Row 'BloatKiller.StartupItem' @{ Name = 'FakeRundll1'; ExecutablePath = 'C:\Windows\System32\rundll32.exe' }
            New-Row 'BloatKiller.StartupItem' @{ Name = 'FakeRundll2'; ExecutablePath = 'C:\Windows\System32\rundll32.exe' }
        )
        ScheduledTasks = @(
            New-Task '\FakeVendor\Update' @('C:\Program Files\FakeVendor\updater.exe', $app)
            New-Task '\FakeVendor\Other' @('C:\Program Files\OtherVendor\other.exe')
            $null
        )
    }

    function Invoke-StartMethod($Item) {
        InModuleScope BloatKiller -Parameters @{ Item = $Item; Scan = $script:Scan } { param($Item, $Scan) Get-BkStartMethod -Item $Item -Scan $Scan }
    }
    function Get-Names($Rows) { @($Rows | ForEach-Object { if ($_.PSObject.Properties['FullName']) { $_.FullName } else { $_.Name } }) }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkStartMethod' {
    It 'finds a running program''s service, startup entry and task, ignoring case' {
        $result = Invoke-StartMethod (New-Row 'BloatKiller.Process' @{ Path = 'C:\Program Files\FakeVendor\fakeapp.exe' })
        $result.PSObject.TypeNames | Should -Contain 'BloatKiller.StartMethods'
        $result.ProgramFiles | Should -Be @('C:\Program Files\FakeVendor\fakeapp.exe')
        $result.ViaHostProgram | Should -BeFalse
        Get-Names $result.Services | Should -Be @('FakeAppService')
        Get-Names $result.StartupItems | Should -Be @('FakeAppTray')
        Get-Names $result.ScheduledTasks | Should -Be @('\FakeVendor\Update')
        $result.WmiChecked | Should -BeFalse
    }

    It 'lists a start entry among its own kind, with its siblings' {
        $result = Invoke-StartMethod $Scan.StartupItems[0]
        Get-Names $result.StartupItems | Should -Be @('FakeAppTray')
        Get-Names $result.Services | Should -Be @('FakeAppService')
    }

    It 'matches a shared svchost service by its DLL only' {
        $result = Invoke-StartMethod $Scan.Services[1]
        $result.ViaHostProgram | Should -BeFalse
        Get-Names $result.Services | Should -Be @('FakeShared1')
    }

    It 'lists only the item itself for a host program' {
        $result = Invoke-StartMethod $Scan.StartupItems[1]
        $result.ViaHostProgram | Should -BeTrue
        Get-Names $result.StartupItems | Should -Be @('FakeRundll1')
        $result.Services.Count | Should -Be 0
        $result.ScheduledTasks.Count | Should -Be 0
    }

    It 'lists nothing for a running host program such as svchost' {
        $result = Invoke-StartMethod (New-Row 'BloatKiller.Process' @{ Path = 'C:\Windows\System32\svchost.exe' })
        $result.ViaHostProgram | Should -BeTrue
        @($result.Services).Count + @($result.StartupItems).Count + @($result.ScheduledTasks).Count | Should -Be 0
    }

    It 'lists only the item itself when its program can''t be placed' {
        $task = New-Task '\FakeVendor\Broken' @()
        $scan = $Scan.PSObject.Copy()
        $scan.ScheduledTasks = @($Scan.ScheduledTasks) + $task
        $result = InModuleScope BloatKiller -Parameters @{ Item = $task; Scan = $scan } { param($Item, $Scan) Get-BkStartMethod -Item $Item -Scan $Scan }
        $result.ProgramFiles.Count | Should -Be 0
        $result.ViaHostProgram | Should -BeFalse
        Get-Names $result.ScheduledTasks | Should -Be @('\FakeVendor\Broken')
    }

    It 'gives empty lists when nothing starts it' {
        $result = Invoke-StartMethod (New-Row 'BloatKiller.Process' @{ Path = 'C:\Users\Fake\Downloads\tool.exe' })
        $result.Services.Count | Should -Be 0
        $result.StartupItems.Count | Should -Be 0
        $result.ScheduledTasks.Count | Should -Be 0
    }
}
