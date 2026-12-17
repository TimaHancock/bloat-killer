<#
    Tests for Get-BkNetworkActivity. Get-BkNetEndpoint is faked with made-up
    endpoints (documentation addresses 192.0.2.x and 198.51.100.x); nothing is
    queried.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function New-Endpoint([string] $Protocol, [string] $LocalAddress, [int] $LocalPort, [string] $RemoteAddress, $RemotePort, [string] $State) {
        [pscustomobject]@{
            PSTypeName    = 'BloatKiller.NetEndpoint'
            Protocol      = $Protocol
            LocalAddress  = $LocalAddress
            LocalPort     = $LocalPort
            RemoteAddress = if ($Protocol -eq 'TCP') { $RemoteAddress } else { $null }
            RemotePort    = $RemotePort
            State         = if ($Protocol -eq 'TCP') { $State } else { $null }
        }
    }

    function Invoke-Activity {
        InModuleScope BloatKiller { Get-BkNetworkActivity -ProcessId 4242 }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkNetworkActivity' {
    Context 'a mix of endpoints' {
        BeforeAll {
            Mock -CommandName Get-BkNetEndpoint -ModuleName BloatKiller -MockWith {
                New-Endpoint TCP '::' 8080 '::' 0 'Listen'
                New-Endpoint TCP '0.0.0.0' 8080 '0.0.0.0' 0 'Listen'
                New-Endpoint TCP '127.0.0.1' 9000 '0.0.0.0' 0 'Listen'
                New-Endpoint TCP '192.0.2.10' 50200 '0.0.0.0' 0 'Bound'
                New-Endpoint TCP '192.0.2.10' 50125 '198.51.100.7' 443 'Established'
                New-Endpoint TCP '192.0.2.10' 50123 '198.51.100.7' 443 'Established'
                New-Endpoint TCP '127.0.0.1' 50124 '127.0.0.1' 9000 'Established'
                New-Endpoint TCP '192.0.2.10' 50100 '198.51.100.7' 80 'TimeWait'
                New-Endpoint TCP '192.0.2.10' 50126 '9.9.9.9' 443 'Established'
                New-Endpoint UDP '::' 5353 $null $null $null
                New-Endpoint UDP '0.0.0.0' 53 $null $null $null
            }
            $script:Result = Invoke-Activity
        }

        It 'asks the adapter for this process' {
            $Result.PSObject.TypeNames | Should -Contain 'BloatKiller.NetworkActivity'
            Should -Invoke Get-BkNetEndpoint -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter { $ProcessId -eq 4242 }
        }

        It 'lists TCP Listen and every UDP endpoint as listening, by protocol, port, address (IPv4 first)' {
            @($Result.Listening | ForEach-Object { '{0} {1} {2}' -f $_.Protocol, $_.Port, $_.Address }) |
                Should -Be @('TCP 8080 0.0.0.0', 'TCP 8080 ::', 'TCP 9000 127.0.0.1', 'UDP 53 0.0.0.0', 'UDP 5353 ::')
            $Result.Listening[0].PSObject.TypeNames | Should -Contain 'BloatKiller.ListeningPort'
        }

        It 'lists other TCP states, but not Bound, as connections, by remote address (as a number), port, local port' {
            @($Result.Connections | ForEach-Object { '{0}:{1} from {2} {3}' -f $_.RemoteAddress, $_.RemotePort, $_.LocalPort, $_.State }) |
                Should -Be @('9.9.9.9:443 from 50126 Established', '127.0.0.1:9000 from 50124 Established', '198.51.100.7:80 from 50100 TimeWait', '198.51.100.7:443 from 50123 Established', '198.51.100.7:443 from 50125 Established')
            $Result.Connections[0].PSObject.TypeNames | Should -Contain 'BloatKiller.Connection'
        }

        It 'flags a connection to this computer as loopback' {
            @($Result.Connections | ForEach-Object { $_.IsLoopback }) | Should -Be @($false, $true, $false, $false, $false)
        }
    }

    Context 'who can reach a listening port' {
        It '<Address> is reachable from the network: <Reachable>' -ForEach @(
            @{ Address = '0.0.0.0'; Reachable = $true }
            @{ Address = '::'; Reachable = $true }
            @{ Address = '192.0.2.10'; Reachable = $true }
            @{ Address = 'fe80::1'; Reachable = $true }
            @{ Address = 'not-an-address'; Reachable = $true }
            @{ Address = '127.0.0.1'; Reachable = $false }
            @{ Address = '127.5.5.5'; Reachable = $false }
            @{ Address = '::1'; Reachable = $false }
            @{ Address = '::ffff:127.0.0.1'; Reachable = $false }
            @{ Address = '::ffff:127.5.5.5'; Reachable = $false }
        ) {
            $script:FakeAddress = $Address
            Mock -CommandName Get-BkNetEndpoint -ModuleName BloatKiller -MockWith { New-Endpoint TCP $script:FakeAddress 7000 '0.0.0.0' 0 'Listen' }
            (Invoke-Activity).Listening[0].NetworkReachable | Should -Be $Reachable
        }

        It 'flags remote <Address> as loopback: <Loopback>' -ForEach @(
            @{ Address = '::ffff:127.0.0.1'; Loopback = $true }
            @{ Address = '::1'; Loopback = $true }
            @{ Address = '198.51.100.7'; Loopback = $false }
            @{ Address = 'not-an-address'; Loopback = $false }
        ) {
            $script:FakeAddress = $Address
            Mock -CommandName Get-BkNetEndpoint -ModuleName BloatKiller -MockWith { New-Endpoint TCP '192.0.2.10' 50000 $script:FakeAddress 443 'Established' }
            (Invoke-Activity).Connections[0].IsLoopback | Should -Be $Loopback
        }

        It 'flags a connection to its own local address as loopback' {
            Mock -CommandName Get-BkNetEndpoint -ModuleName BloatKiller -MockWith { New-Endpoint TCP '192.0.2.10' 50000 '192.0.2.10' 9000 'Established' }
            (Invoke-Activity).Connections[0].IsLoopback | Should -BeTrue
        }
    }

    Context 'nothing to show' {
        It 'gives empty lists when the process has no endpoints' {
            Mock -CommandName Get-BkNetEndpoint -ModuleName BloatKiller -MockWith { }
            $result = Invoke-Activity
            $result.Listening.Count | Should -Be 0
            $result.Connections.Count | Should -Be 0
            Should -Invoke Get-BkNetEndpoint -ModuleName BloatKiller -Times 1 -Exactly
        }
    }
}
