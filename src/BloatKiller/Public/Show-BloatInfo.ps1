function Show-BloatInfo {
    <#
    .SYNOPSIS
        Shows context cards as a page in your browser.

    .DESCRIPTION
        The cards piped in from Get-BloatInfo go into one local HTML page,
        the same sections the console and Export-BloatInfoCard show. The
        page is written to -Path, or by default to a new file
        BloatKiller-cards-<date-time>.html in your temp folder, then opened
        with your default browser. The file's path is returned. Each call
        writes a new file and nothing deletes them; clear them out of your
        temp folder when you like.

        The page is static: no script runs and nothing is loaded from the
        internet. -Redact takes out your user, computer and domain names,
        other accounts, profile folders, SIDs and private addresses, as in
        Export-BloatInfoCard -Redact.

        If the page can't be written (folder missing, file locked), it says
        so, opens nothing and returns nothing. If it can't be opened (no
        program for .html), the error names the file, which is written, and
        the path is still returned. With no cards it warns and
        writes nothing. -WhatIf writes and opens nothing.

    .PARAMETER Card
        Cards from Get-BloatInfo, from the pipeline or as a list.

    .PARAMETER Redact
        Take out the details that identify you and this computer.

    .PARAMETER Path
        Where to write the page, ending in .html or .htm (so it opens in the
        browser). Default: your temp folder.

    .OUTPUTS
        System.String: the page's full path.

    .EXAMPLE
        Get-BloatInfo FakeUpdater -Scan $scan | Show-BloatInfo

    .EXAMPLE
        Get-BloatInfo 'Fake*' -Scan $scan | Show-BloatInfo -Redact -Path .\cards.html
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        [psobject[]] $Card,

        [switch] $Redact,

        [ValidatePattern('\.html?$')]
        [string] $Path
    )

    begin {
        $cards = New-Object -TypeName 'System.Collections.Generic.List[psobject]'
    }

    process {
        foreach ($one in $Card) {
            $cards.Add($one)
        }
    }

    end {
        if ($cards.Count -eq 0) {
            Write-Warning -Message 'No cards came in, so there is nothing to show.'
            return
        }
        $full = if ($Path) {
            $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
        } else {
            Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('BloatKiller-cards-{0:yyyyMMdd-HHmmss-fff}.html' -f (Get-Date))
        }
        if (-not $PSCmdlet.ShouldProcess($full, 'Write and open the card page')) {
            return
        }
        try {
            Set-BkFileText -Path $full -Text (ConvertTo-BkCardHtml -Card $cards.ToArray() -Redact:$Redact) -WhatIf:$false -Confirm:$false -ErrorAction Stop
        } catch {
            # Opening now would show whatever was there before, perhaps an older, unredacted page.
            Write-Error -Message "Could not write the page to $full, so nothing is opened: $($_.Exception.Message)"
            return
        }
        # Output the path before opening, so it is out even if opening fails under -ErrorAction Stop.
        $full
        try {
            Open-BkDocument -Path $full
        } catch {
            Write-Error -Message "The page is written to $full but could not be opened: $($_.Exception.Message)"
        }
    }
}
