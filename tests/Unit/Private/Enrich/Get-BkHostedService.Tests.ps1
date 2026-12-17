<#
    Tests for Get-BkHostedService (no system access). Services are made up.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-Hosted {
        param([int] $Id, [object[]] $List)
        @(InModuleScope BloatKiller -Parameters @{ I = $Id; L = $List } {
                param($I, $L)
                Get-BkHostedService -ProcessId $I -Service $L
            })
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkHostedService' {
    BeforeAll {
        $script:Services = @(
            [pscustomobject]@{ Name = 'FakeZeta'; ProcessId = 1234 }
            [pscustomobject]@{ Name = 'FakeAlpha'; ProcessId = 1234 }
            [pscustomobject]@{ Name = 'FakeOther'; ProcessId = 5678 }
            [pscustomobject]@{ Name = 'FakeStopped'; ProcessId = $null }
        )
    }

    It 'lists the services in that process, by name' {
        @((Invoke-Hosted 1234 $Services).Name) | Should -Be @('FakeAlpha', 'FakeZeta')
    }

    It 'lists none for a stopped service''s missing process ID, or 0' {
        @(InModuleScope BloatKiller -Parameters @{ L = $Services } { param($L) Get-BkHostedService -ProcessId $null -Service $L }).Count | Should -Be 0
        (Invoke-Hosted 0 $Services).Count | Should -Be 0
    }

    It 'lists none for an empty list or a process with no services' {
        (Invoke-Hosted 1234 @()).Count | Should -Be 0
        (Invoke-Hosted 4242 $Services).Count | Should -Be 0
    }
}
