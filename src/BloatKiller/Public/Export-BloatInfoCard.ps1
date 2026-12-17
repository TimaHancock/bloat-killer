function Export-BloatInfoCard {
    <#
    .SYNOPSIS
        Turns context cards into plain text you can save or share, optionally with your personal details taken out.

    .DESCRIPTION
        Each card from Get-BloatInfo becomes "Label: value" lines, the same
        sections the console shows; cards are separated by a line of dashes.
        A note at the top says whether the text is redacted.

        -Redact replaces your user name, this computer's name, your domain,
        the other accounts on the card, profile folders (C:\Users\<name>),
        account IDs (SIDs) and private network addresses with <user>,
        <computer>, <domain>, <SID> and <private-ip>. Public remote
        addresses, file hashes and publishers stay, as a reader needs them.
        Read the text before you share it: a name written some other way
        (an email address, a nickname) isn't caught.

        With no cards (a name that matched nothing) it warns and writes
        nothing, so an earlier file is left as it was.

        Without -Path the text is returned (pipe it to Set-Clipboard). With
        -Path it is written there as UTF-8 and nothing is returned; -WhatIf
        shows what would be written.

    .PARAMETER Card
        Cards from Get-BloatInfo, from the pipeline or as a list.

    .PARAMETER Redact
        Take out the details that identify you and this computer.

    .PARAMETER Path
        A file to write instead of returning the text.

    .OUTPUTS
        System.String, or nothing with -Path.

    .EXAMPLE
        Get-BloatInfo FakeUpdater -Scan $scan | Export-BloatInfoCard -Redact | Set-Clipboard

        Copies a redacted card, ready to paste.

    .EXAMPLE
        Get-BloatInfo 'Fake*' -Scan $scan | Export-BloatInfoCard -Redact -Path .\cards.txt
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        [psobject[]] $Card,

        [switch] $Redact,

        [string] $Path
    )

    begin {
        $newLine = [Environment]::NewLine
        $blocks = New-Object -TypeName 'System.Collections.Generic.List[string]'
    }

    process {
        foreach ($one in $Card) {
            $lines = foreach ($section in Get-BkCardSection -Card $one) {
                if ($section.Text) {
                    # Lines after the first are indented under their label.
                    '{0}: {1}' -f $section.Label, ($section.Text -replace "`r?`n", "$newLine    ")
                }
            }
            $text = $lines -join $newLine
            if ($Redact) {
                $text = ConvertTo-BkRedactedText -Text $text -Card $one
            }
            $blocks.Add($text)
        }
    }

    end {
        if ($blocks.Count -eq 0) {
            Write-Warning -Message 'No cards came in, so there is nothing to export.'
            return
        }
        $note = if ($Redact) {
            'BloatKiller context card, redacted: user, computer and domain names, other accounts, profile folders, ' +
            'account IDs and private network addresses are replaced by <user>, <computer>, <domain>, <SID> and <private-ip>. ' +
            'Public addresses, hashes and publishers are kept. Read it before sharing.'
        } else {
            'BloatKiller context card, NOT redacted: it names your user, computer and folders. Use -Redact before sharing.'
        }
        $all = $note + $newLine + $newLine + ($blocks -join ($newLine + ('-' * 60) + $newLine)) + $newLine
        if (-not $Path) {
            return $all
        }
        if ($PSCmdlet.ShouldProcess($Path, 'Write the card text')) {
            Set-BkFileText -Path $Path -Text $all -WhatIf:$false -Confirm:$false
        }
    }
}
