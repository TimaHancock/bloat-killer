<#
    Tests for Get-BkNetworkIndicator (no system access: it reads the card it is given).
    Cards, ports and addresses are made up.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeScanItem.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeRuleSet.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeContext.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\Shared\New-BkFakeCard.ps1')

    function New-Listener { param([string] $Protocol = 'TCP', [int] $Port = 8080, [bool] $Reachable = $true) [pscustomobject]@{ Protocol = $Protocol; Port = $Port; NetworkReachable = $Reachable } }
    function New-Connection { param([string] $Address = '198.51.100.7', [int] $Port = 443, [bool] $Loopback = $false) [pscustomobject]@{ RemoteAddress = $Address; RemotePort = $Port; IsLoopback = $Loopback } }

    # One running copy with the given network part ($null = not read).
    function New-Copy {
        param([int] $ProcessId = 1001, [AllowNull()] $Network)
        [pscustomobject]@{ Process = [pscustomobject]@{ ProcessId = $ProcessId; Name = 'fakeapp.exe' }; Network = $Network }
    }
    function New-Net { param([object[]] $Listening = @(), [object[]] $Connections = @()) [pscustomobject]@{ Listening = $Listening; Connections = $Connections } }

    # A fake card with the given copies, a signed owned file by default; File, Origin and IsOSBinary are replaceable.
    function New-NetCard {
        param([object[]] $Copy, [string] $Signature = 'Valid', [switch] $NoOrigin, [bool] $IsOSBinary = $false, [switch] $NoFile)
        $card = New-BkFakeCard
        $card.Processes = @($Copy)
        $card.File | Add-Member -NotePropertyName IsOSBinary -NotePropertyValue $IsOSBinary -Force
        $card.File.SignatureStatus = if ($Signature) { $Signature } else { $null }
        if ($NoOrigin) { $card.Origin = $null }
        if ($NoFile) { $card.File = $null }
        $card
    }

    function Invoke-Network {
        param($Card, [object[]] $Program = @([pscustomobject]@{ Name = 'Fake App' }))
        InModuleScope BloatKiller -Parameters @{ Card = $Card; Context = (New-BkFakeContext -InstalledPrograms $Program) } {
            param($Card, $Context)
            Get-BkNetworkIndicator -Card $Card -Context $Context
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkNetworkIndicator' {
    Context 'listening' {
        It 'flags a reachable TCP listener on an unsigned file' {
            $card = New-NetCard -Signature 'NotSigned' -Copy (New-Copy -Network (New-Net -Listening (New-Listener -Port 8080)))
            $r = @(Invoke-Network $card)
            $r.Count | Should -Be 1
            $r[0].Id | Should -Be 'Network.UnsignedListener'
            $r[0].Category | Should -Be 'Malicious'
            $r[0].Severity | Should -Be 'Medium'
            $r[0].Detail | Should -Be 'TCP 8080'
        }

        It 'lists every port in Detail' {
            $card = New-NetCard -Signature 'NotSigned' -Copy (New-Copy -Network (New-Net -Listening (New-Listener -Port 8080), (New-Listener -Port 9090)))
            @(Invoke-Network $card)[0].Detail | Should -Be 'TCP 8080, TCP 9090'
        }

        It 'gives nothing for <Case>' -ForEach @(
            @{ Case = 'a loopback-only TCP listener'; Signature = 'NotSigned'; Protocol = 'TCP'; Reachable = $false }
            @{ Case = 'a reachable UDP port'; Signature = 'NotSigned'; Protocol = 'UDP'; Reachable = $true }
            @{ Case = 'a valid signature'; Signature = 'Valid'; Protocol = 'TCP'; Reachable = $true }
            @{ Case = 'an unknown signature'; Signature = ''; Protocol = 'TCP'; Reachable = $true }
        ) {
            $card = New-NetCard -Signature $Signature -Copy (New-Copy -Network (New-Net -Listening (New-Listener -Protocol $Protocol -Reachable $Reachable)))
            @(Invoke-Network $card).Count | Should -Be 0
        }

        It 'does not pin a listener on the PID 4 copy on the program' {
            $card = New-NetCard -Signature 'NotSigned' -Copy (New-Copy -ProcessId 4 -Network (New-Net -Listening (New-Listener)))
            @(Invoke-Network $card).Count | Should -Be 0
        }

        It 'gives nothing when the card has no file' {
            $card = New-NetCard -NoFile -Copy (New-Copy -Network (New-Net -Listening (New-Listener)))
            @(Invoke-Network $card).Count | Should -Be 0
        }
    }

    Context 'outbound' {
        It 'flags a non-loopback connection with no owner' {
            $card = New-NetCard -NoOrigin -Copy (New-Copy -Network (New-Net -Connections (New-Connection)))
            $r = @(Invoke-Network $card)
            $r.Count | Should -Be 1
            $r[0].Id | Should -Be 'Network.UnownedOutbound'
            $r[0].Category | Should -Be 'Malicious'
            $r[0].Severity | Should -Be 'Medium'
            $r[0].Detail | Should -Be '198.51.100.7:443'
        }

        It 'lists at most 5 connections, then "and n more"' {
            $conns = 1..7 | ForEach-Object { New-Connection -Address "198.51.100.$_" -Port 443 }
            $card = New-NetCard -NoOrigin -Copy (New-Copy -Network (New-Net -Connections $conns))
            @(Invoke-Network $card)[0].Detail | Should -Be '198.51.100.1:443, 198.51.100.2:443, 198.51.100.3:443, 198.51.100.4:443, 198.51.100.5:443 and 2 more'
        }

        It 'gives nothing when the program has an owner' {
            $card = New-NetCard -Copy (New-Copy -Network (New-Net -Connections (New-Connection)))
            @(Invoke-Network $card).Count | Should -Be 0
        }

        It 'gives nothing for a Windows file' {
            $card = New-NetCard -NoOrigin -IsOSBinary $true -Copy (New-Copy -Network (New-Net -Connections (New-Connection)))
            @(Invoke-Network $card).Count | Should -Be 0
        }

        It 'gives nothing when the owner list was not read' {
            $card = New-NetCard -NoOrigin -Copy (New-Copy -Network (New-Net -Connections (New-Connection)))
            @(Invoke-Network $card -Program @()).Count | Should -Be 0
        }

        It 'gives nothing for loopback-only connections' {
            $card = New-NetCard -NoOrigin -Copy (New-Copy -Network (New-Net -Connections (New-Connection -Address '127.0.0.1' -Loopback $true)))
            @(Invoke-Network $card).Count | Should -Be 0
        }

        It 'gives nothing when the file is missing from disk' {
            $card = New-NetCard -NoOrigin -Copy (New-Copy -Network (New-Net -Connections (New-Connection)))
            $card.File.Exists = $false
            @(Invoke-Network $card).Count | Should -Be 0
        }

        It 'gives nothing when the card has no file' {
            $card = New-NetCard -NoFile -NoOrigin -Copy (New-Copy -Network (New-Net -Connections (New-Connection)))
            @(Invoke-Network $card).Count | Should -Be 0
        }
    }

    Context 'network not read' {
        It 'gives nothing when every copy has no network part' {
            $card = New-NetCard -NoOrigin -Signature 'NotSigned' -Copy (New-Copy -Network $null)
            @(Invoke-Network $card).Count | Should -Be 0
        }

        It 'lets the copy that was read decide' {
            $card = New-NetCard -NoOrigin -Copy @(
                (New-Copy -ProcessId 1 -Network $null),
                (New-Copy -ProcessId 2 -Network (New-Net -Connections (New-Connection))))
            @(Invoke-Network $card).Id | Should -Be 'Network.UnownedOutbound'
        }
    }

    Context 'contract' {
        It 'returns BloatKiller.Indicator objects with unique Network. Ids, listener first' {
            $card = New-NetCard -NoOrigin -Signature 'NotSigned' -Copy (New-Copy -Network (New-Net -Listening (New-Listener) -Connections (New-Connection)))
            $r = @(Invoke-Network $card)
            $r | ForEach-Object { $_.PSObject.TypeNames[0] | Should -Be 'BloatKiller.Indicator' }
            $r.Id | Should -Be @('Network.UnsignedListener', 'Network.UnownedOutbound')
        }
    }
}
