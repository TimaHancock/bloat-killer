<#
    Shared test helper (dot-source it in BeforeAll). Not a test file itself.
    Its object has the same shape as Get-BkRuleSet's; a contract test keeps them in step.
#>

function New-BkFakeRuleSet {
    <#
    .SYNOPSIS
        Builds a made-up BloatKiller.RuleSet, with only the fields a test needs.

    .DESCRIPTION
        Each parameter replaces that list; give entries as hashtables with just
        the fields the test cares about, and the rest are filled with defaults.
        A Match hashtable gets all six keys (empty when not given), each a
        string[]. Without parameters you get the defaults: one known-bloat entry
        (fake-vendor-updater), the six helper name patterns, one protected entry
        (fake-shield-av), four core processes and one LOLBin entry (fake-encoded).

    .EXAMPLE
        New-BkFakeRuleSet -Lolbins @(@{ Id = 'fake-mshta'; Binary = 'mshta.exe'; ArgumentPattern = 'http' })
    #>
    [CmdletBinding()]
    param(
        [hashtable[]] $KnownBloat = @(@{ Id = 'fake-vendor-updater'; Match = @{ ServiceName = 'FakeVendor Update Service' } }),
        [string[]] $HelperNamePatterns = @('*updater*.exe', '*update*.exe', '*helper*.exe', '*agent*.exe', '*tray*.exe', '*notifier*.exe'),
        [hashtable[]] $Protected = @(@{ Id = 'fake-shield-av'; Match = @{ FileName = 'fakeshield.exe' }; Signer = 'FakeShield Security Ltd' }),
        [hashtable[]] $CoreProcesses = @(
            @{ Name = 'smss.exe'; Folders = 'C:\Windows\System32' }
            @{ Name = 'lsass.exe'; Folders = 'C:\Windows\System32' }
            @{ Name = 'svchost.exe'; Folders = 'C:\Windows\System32', 'C:\Windows\SysWOW64' }
            @{ Name = 'explorer.exe'; Folders = 'C:\Windows' }
        ),
        [hashtable[]] $Lolbins = @(@{ Id = 'fake-encoded'; Binary = 'powershell.exe'; ArgumentPattern = '-enc' })
    )

    function New-Match([hashtable] $Given) {
        $match = [ordered]@{}
        foreach ($key in 'ServiceName', 'TaskPath', 'FileName', 'Signer', 'Company', 'Product') {
            $match[$key] = [string[]]@(if ($Given -and $Given.ContainsKey($key)) { $Given[$key] })
        }
        [pscustomobject]$match
    }

    function Get-Value([hashtable] $Given, [string] $Key, $Default) {
        if ($Given.ContainsKey($Key)) { $Given[$Key] } else { $Default }
    }

    [pscustomobject]@{
        PSTypeName         = 'BloatKiller.RuleSet'
        KnownBloat         = @($KnownBloat | ForEach-Object {
                [pscustomobject]@{
                    PSTypeName    = 'BloatKiller.KnownBloatRule'
                    Id            = Get-Value $_ 'Id' 'fake-bloat'
                    Category      = Get-Value $_ 'Category' 'Bloat'
                    Match         = New-Match $_['Match']
                    Description   = Get-Value $_ 'Description' 'A made-up bloat entry.'
                    SafeToDisable = Get-Value $_ 'SafeToDisable' $true
                    Action        = Get-Value $_ 'Action' 'Set it to Manual.'
                    Notes         = Get-Value $_ 'Notes' $null
                }
            })
        HelperNamePatterns = $HelperNamePatterns
        Protected          = @($Protected | ForEach-Object {
                [pscustomobject]@{
                    PSTypeName  = 'BloatKiller.ProtectedRule'
                    Id          = Get-Value $_ 'Id' 'fake-protected'
                    Description = Get-Value $_ 'Description' 'A made-up protected entry.'
                    Match       = New-Match $_['Match']
                    Signer      = [string[]]@(Get-Value $_ 'Signer' @())
                    Folder      = [string[]]@(Get-Value $_ 'Folder' @())
                }
            })
        CoreProcesses      = @($CoreProcesses | ForEach-Object {
                [pscustomobject]@{
                    PSTypeName = 'BloatKiller.CoreProcess'
                    Name       = $_['Name']
                    Folders    = [string[]]@($_['Folders'])
                }
            })
        Lolbins            = @($Lolbins | ForEach-Object {
                [pscustomobject]@{
                    PSTypeName      = 'BloatKiller.LolbinRule'
                    Id              = Get-Value $_ 'Id' 'fake-lolbin'
                    Binary          = [string[]]@($_['Binary'])
                    ArgumentPattern = New-Object -TypeName System.Text.RegularExpressions.Regex -ArgumentList $_['ArgumentPattern'], 'IgnoreCase, CultureInvariant'
                    Reason          = Get-Value $_ 'Reason' 'A made-up reason.'
                }
            })
    }
}
