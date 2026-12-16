<#
    Tests for ConvertFrom-BkStartupApprovedValue (no system access).
    The FILETIME bytes are a literal for 2026-03-01 09:30:00 UTC, worked out by hand.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-Decode {
        param([AllowNull()] [object] $Data)
        InModuleScope BloatKiller -Parameters @{ Data = $Data } {
            param($Data)
            ConvertFrom-BkStartupApprovedValue -Data $Data
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'ConvertFrom-BkStartupApprovedValue' {

    Context 'enabled: <Name>' -ForEach @(
        @{ Name = 'first byte 02'; Data = [byte[]](2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0) }
        @{ Name = 'first byte 06'; Data = [byte[]](6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0) }
        @{ Name = 'no value (null)'; Data = $null }
        @{ Name = 'empty value'; Data = [byte[]]@() }
    ) {
        It 'is enabled with no DisabledAt' {
            $result = Invoke-Decode -Data $Data
            $result.IsEnabled | Should -BeTrue
            $result.DisabledAt | Should -BeNullOrEmpty
        }
    }

    It 'reads a disabled value and the time it was disabled' {
        $result = Invoke-Decode -Data ([byte[]](3, 0, 0, 0, 0x00, 0x1C, 0xAA, 0xF9, 0x5D, 0xA9, 0xDC, 0x01))
        $result.IsEnabled | Should -BeFalse
        $result.DisabledAt.ToUniversalTime() | Should -Be ([DateTime]::new(2026, 3, 1, 9, 30, 0, [DateTimeKind]::Utc))
    }

    It 'treats any odd first byte as disabled' {
        (Invoke-Decode -Data ([byte[]](7, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))).IsEnabled | Should -BeFalse
    }

    It 'leaves DisabledAt empty when the time field is zero' {
        $result = Invoke-Decode -Data ([byte[]](3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        $result.IsEnabled | Should -BeFalse
        $result.DisabledAt | Should -BeNullOrEmpty
    }

    It 'decides from the first byte when the value is shorter than 12 bytes' {
        $result = Invoke-Decode -Data ([byte[]](3, 0, 0, 0))
        $result.IsEnabled | Should -BeFalse
        $result.DisabledAt | Should -BeNullOrEmpty
    }

    It 'leaves DisabledAt empty when the time field is out of range' {
        $result = Invoke-Decode -Data ([byte[]](3, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x7F))
        $result.IsEnabled | Should -BeFalse
        $result.DisabledAt | Should -BeNullOrEmpty
    }
}
