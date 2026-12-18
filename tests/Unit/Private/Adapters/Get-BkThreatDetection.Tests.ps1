<#
    Tests for the Get-BkThreatDetection adapter. Get-MpThreatDetection is
    replaced by a fake in every test, and the default fake throws, so a test
    that forgets its own fake fails instead of asking this computer.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    # A stub with the cmdlet's name, so it can be faked on a machine without Defender's module.
    # It is never called: the mock below replaces it. (Not defined when the real one is present.)
    $script:DefinedStub = $false
    if (-not (Get-Command -Name Get-MpThreatDetection -ErrorAction SilentlyContinue)) {
        function global:Get-MpThreatDetection { throw 'Test asked Defender' }
        $script:DefinedStub = $true
    }

    function Invoke-Detection {
        # Wrapped, because an empty array would otherwise be unrolled to nothing on its way out.
        InModuleScope BloatKiller { [pscustomobject]@{ Result = Get-BkThreatDetection } }
    }

    function New-RawDetection {
        param([string] $Id = 'fake-1', [string[]] $Resources = @('file:_C:\Fake\a.exe'), [datetime] $At = [datetime]'2026-01-02 03:04', [bool] $Success = $true)
        [pscustomobject]@{ ThreatID = $Id; InitialDetectionTime = $At; ActionSuccess = $Success; Resources = $Resources }
    }
}

AfterAll {
    if ($script:DefinedStub) { Remove-Item -Path Function:\Get-MpThreatDetection -ErrorAction SilentlyContinue }
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkThreatDetection' {
    BeforeEach {
        Mock -CommandName Get-MpThreatDetection -ModuleName BloatKiller -MockWith { throw 'Test asked Defender' }
    }

    It 'maps two detections' {
        Mock -CommandName Get-MpThreatDetection -ModuleName BloatKiller -MockWith {
            [pscustomobject]@{ ThreatID = 2147; InitialDetectionTime = [datetime]'2026-01-02 03:04'; ActionSuccess = $true; Resources = @('file:_C:\Fake\a.exe') }
            [pscustomobject]@{ ThreatID = 2148; InitialDetectionTime = [datetime]'2026-02-03 04:05'; ActionSuccess = $false; Resources = @('file:_C:\Fake\b.exe') }
        }
        $result = (Invoke-Detection).Result
        @($result).Count | Should -Be 2
        $result[0].PSObject.TypeNames[0] | Should -Be 'BloatKiller.ThreatDetection'
        $result[0].ThreatId | Should -Be 2147
        $result[0].DetectedAt | Should -Be ([datetime]'2026-01-02 03:04')
        $result[0].ActionSuccess | Should -BeTrue
        $result[1].ThreatId | Should -Be 2148
        $result[1].ActionSuccess | Should -BeFalse
        $result[1].Paths | Should -Be @('C:\Fake\b.exe')
    }

    It 'keeps only file resources, cleaned' {
        Mock -CommandName Get-MpThreatDetection -ModuleName BloatKiller -MockWith {
            New-RawDetection -Resources @('file:_C:\Fake\a.exe', 'containerfile:_C:\Fake\b.zip', 'regkey:HKLM\SOFTWARE\Fake', 'process:pid:42')
        }
        (Invoke-Detection).Result[0].Paths | Should -Be @('C:\Fake\a.exe', 'C:\Fake\b.zip')
    }

    It 'returns an empty array, not nothing, when there are no detections' {
        Mock -CommandName Get-MpThreatDetection -ModuleName BloatKiller -MockWith { }
        $result = (Invoke-Detection).Result
        $null -eq $result | Should -BeFalse
        @($result).Count | Should -Be 0
    }

    It 'returns $null and says why when Defender cannot be asked: <Case>' -ForEach @(
        @{ Case = 'cmdlet missing'; Throw = { throw [System.Management.Automation.CommandNotFoundException]::new('Fake: not found') } }
        @{ Case = 'Defender off'; Throw = { throw 'Fake: Defender is turned off' } }
    ) {
        Mock -CommandName Get-MpThreatDetection -ModuleName BloatKiller -MockWith $Throw
        $verbose = InModuleScope BloatKiller { $result = Get-BkThreatDetection -Verbose 4>&1; $result }
        $verbose | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] } | Select-Object -First 1 | Should -Not -BeNullOrEmpty
        (Invoke-Detection).Result | Should -BeNullOrEmpty
        (Invoke-Detection).Result -eq $null | Should -BeTrue
    }
}
