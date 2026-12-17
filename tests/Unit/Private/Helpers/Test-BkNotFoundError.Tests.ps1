<#
    Tests for Test-BkNotFoundError. Error records are built in memory.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Test-BkNotFoundError' {
    It '<Kind> -> <Expected>' -ForEach @(
        @{ Kind = 'no connections'; Category = 'ObjectNotFound'; ErrorId = 'CmdletizationQuery_NotFound_OwningProcess,Get-NetTCPConnection'; Expected = $true }
        @{ Kind = 'no such task'; Category = 'ObjectNotFound'; ErrorId = 'CmdletizationQuery_NotFound_TaskName,Get-ScheduledTaskInfo'; Expected = $true }
        @{ Kind = 'a missing command'; Category = 'ObjectNotFound'; ErrorId = 'CommandNotFoundException'; Expected = $false }
        @{ Kind = 'access denied'; Category = 'PermissionDenied'; ErrorId = 'HRESULT 0x80070005,Get-ScheduledTaskInfo'; Expected = $false }
        @{ Kind = 'a plain error'; Category = 'NotSpecified'; ErrorId = 'FakeError'; Expected = $false }
    ) {
        $record = [System.Management.Automation.ErrorRecord]::new(
            [System.Exception]::new('Fake error'), $ErrorId, [System.Management.Automation.ErrorCategory]$Category, $null)
        InModuleScope BloatKiller -Parameters @{ Record = $record } { param($Record) Test-BkNotFoundError -ErrorRecord $Record } | Should -Be $Expected
    }
}
