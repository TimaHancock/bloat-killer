function Get-BkParentIndicator {
    <#
    .SYNOPSIS
        Looks for odd parents: Office or a browser starting a shell, a service started from an odd folder.

    .DESCRIPTION
        One of the indicator families. No system access: it reads the running
        copies on the card and each copy's parent (the last ancestor). A copy
        with no lineage, or whose parent has exited, is skipped. Returns at
        most one indicator per Id; the copies are listed in Detail.

    .PARAMETER Card
        The context card (BloatKiller.InfoCard).

    .PARAMETER Context
        The indicator context. Not read here: every family takes it so
        Get-BkIndicators can call them alike.

    .OUTPUTS
        BloatKiller.Indicator, zero or more.

    .EXAMPLE
        Get-BkParentIndicator -Card $card -Context $context
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Context', Justification = 'Every indicator family takes -Card and -Context, so Get-BkIndicators (PR 027) calls them alike.')]
    [CmdletBinding()]
    [OutputType('BloatKiller.Indicator')]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Card,

        [Parameter(Mandatory = $true)]
        [psobject] $Context
    )

    $officeApps = @('winword.exe', 'excel.exe', 'powerpnt.exe', 'outlook.exe', 'msaccess.exe', 'mspub.exe', 'onenote.exe', 'visio.exe')
    $browsers = @('chrome.exe', 'msedge.exe', 'firefox.exe', 'iexplore.exe', 'brave.exe', 'opera.exe')
    $shells = @('cmd.exe', 'powershell.exe', 'pwsh.exe', 'wscript.exe', 'cscript.exe', 'mshta.exe')        # (anchor E1)
    $knownFolders = @($env:SystemRoot, $env:ProgramFiles, ${env:ProgramFiles(x86)}, (Join-Path -Path $env:ProgramData -ChildPath 'Microsoft\Windows Defender')) | Where-Object { $_ }

    $office = [System.Collections.Generic.List[string]]::new()
    $browser = [System.Collections.Generic.List[string]]::new()
    $service = [System.Collections.Generic.List[string]]::new()

    foreach ($copy in @($Card.Processes)) {
        if ($null -eq $copy.Lineage -or @($copy.Lineage.Ancestors).Count -eq 0) { continue }
        $parent = @($copy.Lineage.Ancestors)[-1]                                # (anchor E2)
        $parentName = [string]$parent.Name
        $name = [string]$copy.Process.Name
        $text = '{0} (PID {1}), started by {2}' -f $name, $copy.Process.ProcessId, $parentName

        if ($shells -contains $name) {
            if ($officeApps -contains $parentName) { $office.Add($text) }
            elseif ($browsers -contains $parentName) {
                $nativeHost = $copy.Process.Name -eq 'cmd.exe' -and [string]$copy.Process.CommandLine -match 'chrome-extension://'    # (anchor E3)
                if (-not $nativeHost) { $browser.Add($text) }
            }
        }

        $path = [string]$copy.Process.Path
        if ($parentName -eq 'services.exe' -and $path) {
            $inKnown = @($knownFolders | Where-Object { $path.StartsWith($_.TrimEnd('\') + '\', [System.StringComparison]::OrdinalIgnoreCase) }).Count -gt 0    # (anchor E4)
            if (-not $inKnown) { $service.Add($text) }
        }
    }

    if ($office.Count -gt 0) {
        ConvertTo-BkIndicator -Id 'Parent.OfficeShell' -Category Malicious -Severity High -Detail ($office -join '; ') `
            -Reason 'An Office program started a command shell or script host, a common way documents run malicious code.'
    }
    if ($browser.Count -gt 0) {
        ConvertTo-BkIndicator -Id 'Parent.BrowserShell' -Category Malicious -Severity Medium -Detail ($browser -join '; ') `
            -Reason 'A web browser started a command shell or script host.'
    }
    if ($service.Count -gt 0) {
        ConvertTo-BkIndicator -Id 'Parent.ServiceOutsideKnownFolders' -Category Malicious -Severity Medium -Detail ($service -join '; ') `
            -Reason "Started by Windows' service manager from a folder where services are not normally installed."
    }
}
