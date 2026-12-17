<#
    Tests for the Get-BkScheduledTaskRunInfo adapter. Get-ScheduledTaskInfo
    is faked with made-up values; every test checks that the fake ran, so no
    real task is read.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-RunInfo {
        InModuleScope BloatKiller { Get-BkScheduledTaskRunInfo -TaskPath '\FakeVendor\' -TaskName 'FakeUpdate' }
    }
    function New-Info($LastRun, [uint32] $Result, $NextRun, [int] $Missed = 0) {
        [pscustomobject]@{ LastRunTime = $LastRun; LastTaskResult = $Result; NextRunTime = $NextRun; NumberOfMissedRuns = $Missed }
    }
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Shared\New-BkFakeErrorRecord.ps1')

}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkScheduledTaskRunInfo' {
    It 'reads one task''s last run, result and next run' {
        Mock -CommandName Get-ScheduledTaskInfo -ModuleName BloatKiller -MockWith {
            New-Info ([datetime]'2026-12-01 09:30') 0 ([datetime]'2026-12-18 09:30') 2
        }
        $result = Invoke-RunInfo
        $result.PSObject.TypeNames | Should -Contain 'BloatKiller.TaskRunInfo'
        $result.LastRunTime | Should -Be ([datetime]'2026-12-01 09:30')
        $result.NextRunTime | Should -Be ([datetime]'2026-12-18 09:30')
        $result.LastResult | Should -Be 0
        $result.LastResultHex | Should -BeExactly '0x00000000'
        $result.LastResultMeaning | Should -BeExactly 'Completed successfully'
        $result.MissedRuns | Should -Be 2
        Should -Invoke Get-ScheduledTaskInfo -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $TaskPath -eq '\FakeVendor\' -and $TaskName -eq 'FakeUpdate' }
    }

    It 'gives no dates for a task that never ran and has no next run (<Kind>)' -ForEach @(
        @{ Kind = 'the 1999 date'; LastRun = [datetime]'1999-11-30'; NextRun = $null }
        @{ Kind = 'no date at all'; LastRun = $null; NextRun = $null }
        @{ Kind = 'empty dates read as 1899'; LastRun = [datetime]'1899-12-30'; NextRun = [datetime]'1899-12-30' }
    ) {
        $script:FakeLastRun = $LastRun
        $script:FakeNextRun = $NextRun
        Mock -CommandName Get-ScheduledTaskInfo -ModuleName BloatKiller -MockWith { New-Info $script:FakeLastRun 0x41303 $script:FakeNextRun }
        $result = Invoke-RunInfo
        $result.LastRunTime | Should -BeNullOrEmpty
        $result.NextRunTime | Should -BeNullOrEmpty
        $result.LastResultHex | Should -BeExactly '0x00041303'
        $result.LastResultMeaning | Should -BeExactly 'Has not run yet'
        Should -Invoke Get-ScheduledTaskInfo -ModuleName BloatKiller -Times 1 -Exactly
    }

    It 'explains result <Hex>' -ForEach @(
        @{ Code = [uint32]0x41300; Hex = '0x00041300'; Meaning = 'Ready to run' }
        @{ Code = [uint32]0x41301; Hex = '0x00041301'; Meaning = 'Running now' }
        @{ Code = [uint32]0x41306; Hex = '0x00041306'; Meaning = 'Stopped by a user or by Windows' }
        # Above 0x7FFFFFFF: must stay positive to be found.
        @{ Code = [uint32]2147750687; Hex = '0x8004131F'; Meaning = 'Not started: an earlier run was still going' }
        @{ Code = [uint32]2147942402; Hex = '0x80070002'; Meaning = $null }
        @{ Code = [uint32]1; Hex = '0x00000001'; Meaning = $null }
    ) {
        $script:FakeCode = $Code
        Mock -CommandName Get-ScheduledTaskInfo -ModuleName BloatKiller -MockWith { New-Info ([datetime]'2026-12-01') $script:FakeCode $null }
        $result = Invoke-RunInfo
        $result.LastResult | Should -Be ([long]$Code)
        $result.LastResultHex | Should -BeExactly $Hex
        $result.LastResultMeaning | Should -Be $Meaning
        Should -Invoke Get-ScheduledTaskInfo -ModuleName BloatKiller -Times 1 -Exactly
    }

    # Get-ScheduledTaskInfo calls a method; Windows' error code becomes the error ID.
    It 'gives $null when the <Kind> is gone' -ForEach @(
        @{ Kind = 'task'; ErrorId = 'HRESULT 0x80070002,Get-ScheduledTaskInfo' }
        @{ Kind = 'folder'; ErrorId = 'HRESULT 0x80070003,Get-ScheduledTaskInfo' }
    ) {
        $script:FakeError = New-BkFakeErrorRecord 'ObjectNotFound' $ErrorId
        Mock -CommandName Get-ScheduledTaskInfo -ModuleName BloatKiller -MockWith { throw $script:FakeError }
        Invoke-RunInfo | Should -BeNullOrEmpty
        Should -Invoke Get-ScheduledTaskInfo -ModuleName BloatKiller -Times 1 -Exactly
    }

    It 'passes on <Kind>' -ForEach @(
        @{ Kind = 'access denied'; Category = 'PermissionDenied'; ErrorId = 'HRESULT 0x80070005,Get-ScheduledTaskInfo' }
        @{ Kind = 'a missing command'; Category = 'ObjectNotFound'; ErrorId = 'CommandNotFoundException' }
        @{ Kind = 'a code that only starts the same'; Category = 'NotSpecified'; ErrorId = 'HRESULT 0x800700021,Get-ScheduledTaskInfo' }
    ) {
        $script:FakeError = New-BkFakeErrorRecord $Category $ErrorId -Message 'Fake task error'
        Mock -CommandName Get-ScheduledTaskInfo -ModuleName BloatKiller -MockWith { throw $script:FakeError }
        { Invoke-RunInfo } | Should -Throw -ExpectedMessage '*Fake task error*'
        Should -Invoke Get-ScheduledTaskInfo -ModuleName BloatKiller -Times 1 -Exactly
    }
}
