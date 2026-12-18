<#
    Tests for ConvertTo-BkIndicator (no system access: it only builds an object).
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'ConvertTo-BkIndicator' {
    It 'returns the five properties in order, with the type name' {
        $i = InModuleScope BloatKiller { ConvertTo-BkIndicator -Id 'Location.Temp' -Category Pup -Severity Low -Reason 'Runs from Temp.' -Detail 'C:\Fake\Temp' }
        $i.PSObject.TypeNames[0] | Should -Be 'BloatKiller.Indicator'
        $i.PSObject.Properties.Name | Should -Be @('Id', 'Category', 'Severity', 'Reason', 'Detail')
        $i.Id | Should -Be 'Location.Temp'
        $i.Detail | Should -Be 'C:\Fake\Temp'
    }

    It 'returns <Given> as <Expected> for category and severity' -ForEach @(
        @{ Given = 'high'; Expected = 'High' }
        @{ Given = 'MEDIUM'; Expected = 'Medium' }
    ) {
        $i = InModuleScope BloatKiller -Parameters @{ G = $Given } { param($G) ConvertTo-BkIndicator -Id 'Location.Temp' -Category malicious -Severity $G -Reason 'x' }
        $i.Severity | Should -BeExactly $Expected
        $i.Category | Should -BeExactly 'Malicious'
    }

    It 'refuses a category or severity outside its set' {
        { InModuleScope BloatKiller { ConvertTo-BkIndicator -Id 'Location.Temp' -Category Evil -Severity Low -Reason 'x' } } | Should -Throw
        { InModuleScope BloatKiller { ConvertTo-BkIndicator -Id 'Location.Temp' -Category Pup -Severity Critical -Reason 'x' } } | Should -Throw
    }

    It 'refuses the Id "<Id>"' -ForEach @(
        @{ Id = 'Temp' }
        @{ Id = 'Location Temp' }
        @{ Id = 'location.temp' }
        @{ Id = 'Location.' }
        @{ Id = "Location.Temp`n" }
    ) {
        { InModuleScope BloatKiller -Parameters @{ I = $Id } { param($I) ConvertTo-BkIndicator -Id $I -Category Pup -Severity Low -Reason 'x' } } | Should -Throw
    }

    It 'refuses a blank Reason and trims a Reason' {
        { InModuleScope BloatKiller { ConvertTo-BkIndicator -Id 'Location.Temp' -Category Pup -Severity Low -Reason '  ' } } | Should -Throw
        (InModuleScope BloatKiller { ConvertTo-BkIndicator -Id 'Location.Temp' -Category Pup -Severity Low -Reason "  why `t" }).Reason | Should -BeExactly 'why'
    }

    It 'makes a blank or missing Detail $null' {
        (InModuleScope BloatKiller { ConvertTo-BkIndicator -Id 'Location.Temp' -Category Pup -Severity Low -Reason 'x' -Detail ' ' }).Detail | Should -BeNullOrEmpty
        (InModuleScope BloatKiller { ConvertTo-BkIndicator -Id 'Location.Temp' -Category Pup -Severity Low -Reason 'x' }).Detail | Should -BeNullOrEmpty
    }
}
