<#
    Tests for the Get-BkNetEndpoint adapter. Get-NetTCPConnection and
    Get-NetUDPEndpoint are faked with made-up rows; every test checks that the
    fakes ran, so no real query is made.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-Endpoint {
        InModuleScope BloatKiller { @(Get-BkNetEndpoint -ProcessId 4242) }
    }

    # Windows reports "no rows for this process" as an ObjectNotFound error;
    # with -ErrorAction Stop it ends the call, so the fakes throw it.
    function New-ErrorRecord([string] $Category) {
        [System.Management.Automation.ErrorRecord]::new(
            [System.Exception]::new('Fake: no matching objects found'), 'FakeError',
            [System.Management.Automation.ErrorCategory]$Category, $null)
    }

    # The real cmdlet gives State as a Windows enum, not text.
    Import-Module -Name NetTCPIP -ErrorAction Stop
    $script:Listen = [Microsoft.PowerShell.Cmdletization.GeneratedTypes.NetTCPConnection.State]::Listen
    $script:Established = [Microsoft.PowerShell.Cmdletization.GeneratedTypes.NetTCPConnection.State]::Established
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkNetEndpoint' {
    Context 'TCP and UDP rows' {
        BeforeAll {
            Mock -CommandName Get-NetTCPConnection -ModuleName BloatKiller -MockWith {
                [pscustomobject]@{ LocalAddress = '0.0.0.0'; LocalPort = [uint16]5050; RemoteAddress = '0.0.0.0'; RemotePort = [uint16]0; State = $script:Listen }
                [pscustomobject]@{ LocalAddress = '192.0.2.10'; LocalPort = [uint16]50123; RemoteAddress = '198.51.100.7'; RemotePort = [uint16]443; State = $script:Established }
            }
            Mock -CommandName Get-NetUDPEndpoint -ModuleName BloatKiller -MockWith {
                [pscustomobject]@{ LocalAddress = '::'; LocalPort = [uint16]5353 }
            }
            $script:Result = @(Invoke-Endpoint)
        }

        It 'asks both for this process only' {
            Should -Invoke Get-NetTCPConnection -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter { $OwningProcess -eq 4242 }
            Should -Invoke Get-NetUDPEndpoint -ModuleName BloatKiller -Scope Context -Times 1 -Exactly -ParameterFilter { $OwningProcess -eq 4242 }
        }

        It 'returns TCP rows with the state as text' {
            $Result.Count | Should -Be 3
            $tcp = $Result | Where-Object { $_.Protocol -eq 'TCP' -and $_.LocalPort -eq 50123 }
            $tcp.PSObject.TypeNames | Should -Contain 'BloatKiller.NetEndpoint'
            $tcp.LocalAddress | Should -BeExactly '192.0.2.10'
            $tcp.RemoteAddress | Should -BeExactly '198.51.100.7'
            $tcp.RemotePort | Should -Be 443
            $tcp.State | Should -BeExactly 'Established'
            $tcp.State | Should -BeOfType [string]
            ($Result | Where-Object LocalPort -EQ 5050).State | Should -BeExactly 'Listen'
        }

        It 'returns UDP rows with no remote side or state' {
            $udp = $Result | Where-Object Protocol -EQ 'UDP'
            $udp.LocalAddress | Should -BeExactly '::'
            $udp.LocalPort | Should -Be 5353
            $udp.RemoteAddress | Should -BeNullOrEmpty
            $null -eq $udp.RemotePort | Should -BeTrue
            $udp.State | Should -BeNullOrEmpty
        }
    }

    Context 'nothing found' {
        It 'gives the other protocol when one reports not found' -ForEach @(
            @{ Missing = 'TCP'; Kept = 'UDP' }
            @{ Missing = 'UDP'; Kept = 'TCP' }
        ) {
            $script:MissingProtocol = $Missing
            Mock -CommandName Get-NetTCPConnection -ModuleName BloatKiller -MockWith {
                if ($script:MissingProtocol -eq 'TCP') { throw (New-ErrorRecord 'ObjectNotFound') }
                else { [pscustomobject]@{ LocalAddress = '192.0.2.10'; LocalPort = [uint16]80; RemoteAddress = '0.0.0.0'; RemotePort = [uint16]0; State = $script:Listen } }
            }
            Mock -CommandName Get-NetUDPEndpoint -ModuleName BloatKiller -MockWith {
                if ($script:MissingProtocol -eq 'UDP') { throw (New-ErrorRecord 'ObjectNotFound') }
                else { [pscustomobject]@{ LocalAddress = '192.0.2.10'; LocalPort = [uint16]53 } }
            }
            $result = @(Invoke-Endpoint)
            $result.Count | Should -Be 1
            $result[0].Protocol | Should -BeExactly $Kept
            Should -Invoke Get-NetTCPConnection -ModuleName BloatKiller -Times 1 -Exactly
            Should -Invoke Get-NetUDPEndpoint -ModuleName BloatKiller -Times 1 -Exactly
        }

        It 'gives nothing when neither has rows' {
            Mock -CommandName Get-NetTCPConnection -ModuleName BloatKiller -MockWith { throw (New-ErrorRecord 'ObjectNotFound') }
            Mock -CommandName Get-NetUDPEndpoint -ModuleName BloatKiller -MockWith { throw (New-ErrorRecord 'ObjectNotFound') }
            (Invoke-Endpoint).Count | Should -Be 0
            Should -Invoke Get-NetUDPEndpoint -ModuleName BloatKiller -Times 1 -Exactly
        }
    }

    Context 'other errors' {
        It 'passes on any other error from <Command>' -ForEach @(
            @{ Command = 'Get-NetTCPConnection' }
            @{ Command = 'Get-NetUDPEndpoint' }
        ) {
            Mock -CommandName Get-NetTCPConnection -ModuleName BloatKiller -MockWith { }
            Mock -CommandName Get-NetUDPEndpoint -ModuleName BloatKiller -MockWith { }
            Mock -CommandName $Command -ModuleName BloatKiller -MockWith { throw (New-ErrorRecord 'PermissionDenied') }
            { Invoke-Endpoint } | Should -Throw -ExpectedMessage '*Fake: no matching*'
            Should -Invoke $Command -ModuleName BloatKiller -Times 1 -Exactly
        }
    }
}
