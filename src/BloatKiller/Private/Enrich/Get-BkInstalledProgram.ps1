function Get-BkInstalledProgram {
    <#
    .SYNOPSIS
        Lists installed programs as Settings > Apps shows them, from the Uninstall registry keys (read-only).

    .DESCRIPTION
        Reads every entry under the three Uninstall keys:
          HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall               Machine
          HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall   Machine, 32-bit
          HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall               User (you)

        An entry without DisplayName, or an update (ParentKeyName set), is
        skipped: Settings doesn't list it either. A system component
        (SystemComponent = 1) is listed with IsHidden. InstallDate is read as
        yyyyMMdd, else $null. Text values are trimmed, blank ones $null.

        Keys are read through Read-BkRegistryKey: an unreadable one is skipped
        with a Write-Verbose message. Nothing is changed.

    .OUTPUTS
        BloatKiller.InstalledProgram

    .EXAMPLE
        Get-BkInstalledProgram | Where-Object Publisher -like 'Fake*' | Format-Table Name, Version, Scope
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.InstalledProgram')]
    param()

    $roots = @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'; Scope = 'Machine'; Is32Bit = $false }
        @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'; Scope = 'Machine'; Is32Bit = $true }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall'; Scope = 'User'; Is32Bit = $false }
    )
    foreach ($root in $roots) {
        $rootKey = Read-BkRegistryKey -Path $root.Path
        if ($null -eq $rootKey) {
            continue
        }
        foreach ($subKeyName in @($rootKey.SubKeyNames)) {
            $key = Read-BkRegistryKey -Path "$($root.Path)\$subKeyName"
            if ($null -eq $key) {
                continue
            }
            $values = $key.Values
            $name = ConvertTo-BkTextOrNull ([string]$values['DisplayName'])
            if ($null -eq $name -or $null -ne (ConvertTo-BkTextOrNull ([string]$values['ParentKeyName']))) {
                continue
            }
            $installDate = $null
            $parsed = [datetime]::MinValue
            if ([datetime]::TryParseExact([string]$values['InstallDate'], 'yyyyMMdd', [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref] $parsed)) {
                $installDate = $parsed
            }
            [pscustomobject]@{
                PSTypeName      = 'BloatKiller.InstalledProgram'
                Name            = $name
                Publisher       = ConvertTo-BkTextOrNull ([string]$values['Publisher'])
                Version         = ConvertTo-BkTextOrNull ([string]$values['DisplayVersion'])
                InstallDate     = $installDate
                InstallLocation = ConvertTo-BkTextOrNull ([string]$values['InstallLocation'])
                DisplayIcon     = ConvertTo-BkTextOrNull ([string]$values['DisplayIcon'])
                UninstallString = ConvertTo-BkTextOrNull ([string]$values['UninstallString'])
                Scope           = $root.Scope
                Is32Bit         = $root.Is32Bit
                IsMsi           = ([string]$values['WindowsInstaller']) -eq '1'
                IsHidden        = ([string]$values['SystemComponent']) -eq '1'
                Source          = "$($root.Path)\$subKeyName"
            }
        }
    }
}
