function Get-BkReportNote {
    <#
    .SYNOPSIS
        The note at the top of an exported card or page: whether it is redacted, and what that replaced.

    .DESCRIPTION
        Kept beside the redaction rules (ConvertTo-BkRedactedText): when a
        rule is added, this note names its placeholder too.

    .PARAMETER Redact
        The text below the note was redacted.

    .OUTPUTS
        System.String

    .EXAMPLE
        Get-BkReportNote -Redact
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [switch] $Redact
    )

    if ($Redact) {
        'BloatKiller context card, redacted: user, computer and domain names, other accounts, profile folders, ' +
        'account IDs and private network addresses are replaced by <user>, <computer>, <domain>, <SID> and <private-ip>. ' +
        'Public addresses, hashes and publishers are kept. Read it before sharing.'
    } else {
        'BloatKiller context card, NOT redacted: it names your user, computer and folders. Use -Redact before sharing.'
    }
}
