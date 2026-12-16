<#
    Shared test helper (dot-source it in BeforeAll). Not a test file itself.
#>

function ConvertFrom-BkRegistryFixture {
    <#
    .SYNOPSIS
        Loads a made-up registry fixture as fake Get-BkRegistryKey output.

    .DESCRIPTION
        The fixture is JSON keyed by registry path:
          { "HKLM:\\...": { "Values": { "Name": data }, "SubKeyNames": [ ... ] } }
        A top-level "_note" entry is ignored. Returns a hashtable of
        path -> object shaped like Get-BkRegistryKey's output, so a mock can
        answer with $table[$Path] (a missing path gives $null, as the adapter does).
        Binary values are written as arrays of numbers. A value named
        "(default)" (regedit's label) becomes the key's unnamed default value,
        because Windows PowerShell's JSON reader can't take an empty name.

    .PARAMETER Path
        The fixture file.

    .OUTPUTS
        Hashtable: registry path -> object with Path, Values (hashtable) and SubKeyNames.

    .EXAMPLE
        $registryByPath = ConvertFrom-BkRegistryFixture -Path (Join-Path $fixtures 'StartupRegistry.json')
        Mock Get-BkRegistryKey -ModuleName BloatKiller -MockWith { $registryByPath[$Path] }
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $table = @{}
    $json = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    foreach ($entry in $json.PSObject.Properties) {
        if ($entry.Name -eq '_note') {
            continue
        }
        $values = @{}
        if ($null -ne $entry.Value.PSObject.Properties['Values']) {
            foreach ($value in $entry.Value.Values.PSObject.Properties) {
                $name = $value.Name
                if ($name -eq '(default)') {
                    $name = ''
                }
                $values[$name] = $value.Value
            }
        }
        $table[$entry.Name] = [pscustomobject]@{
            Path        = $entry.Name
            Values      = $values
            SubKeyNames = @($entry.Value.SubKeyNames | Where-Object { $null -ne $_ })
        }
    }
    $table
}
