<#
    Tests for Get-BkItemKind, on made-up rows.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Shared\New-BkFakeScanItem.ps1')
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkItemKind' {
    It 'a BloatKiller.<Kind> row is a <Kind>' -ForEach @(
        @{ Kind = 'Process' }
        @{ Kind = 'Service' }
        @{ Kind = 'StartupItem' }
        @{ Kind = 'ScheduledTask' }
    ) {
        $row = New-BkFakeScanItem "BloatKiller.$Kind" @{ Name = 'Fake' }
        InModuleScope BloatKiller -Parameters @{ Row = $row } { param($Row) Get-BkItemKind -Item $Row } | Should -BeExactly $Kind
    }

    It 'a scan saved and read back (Deserialized.BloatKiller.Service) still counts' {
        $row = [pscustomobject]@{ Name = 'Fake' }
        $row.PSObject.TypeNames.Insert(0, 'Deserialized.BloatKiller.Service')
        InModuleScope BloatKiller -Parameters @{ Row = $row } { param($Row) Get-BkItemKind -Item $Row } | Should -BeExactly 'Service'
    }

    It 'anything else is an error' {
        { InModuleScope BloatKiller { Get-BkItemKind -Item ([pscustomobject]@{ Name = 'Fake' }) } } | Should -Throw -ExpectedMessage '*Not a scan item*'
    }
}
