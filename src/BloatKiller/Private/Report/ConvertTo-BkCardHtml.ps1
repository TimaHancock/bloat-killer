function ConvertTo-BkCardHtml {
    <#
    .SYNOPSIS
        Builds a self-contained HTML page showing context cards.

    .DESCRIPTION
        The note (Get-BkReportNote) at the top, then one table per card:
        each section's label beside its text (Get-BkReportSection; sections with
        no text are left out, as in the export), line
        breaks kept. The text comes from the computer (command lines, task
        names, file descriptions) and may hold markup, so every value is
        HTML-encoded, and the page's Content-Security-Policy forbids scripts
        and any outside resource. Placeholders such as <user> read as text.

    .PARAMETER Card
        BloatKiller.InfoCard objects (Get-BloatInfo).

    .PARAMETER Redact
        Redact each card's text first.

    .OUTPUTS
        System.String

    .EXAMPLE
        ConvertTo-BkCardHtml -Card $cards -Redact
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [psobject[]] $Card,

        [switch] $Redact
    )

    $encode = { param([string] $Text) [System.Net.WebUtility]::HtmlEncode($Text) -replace '\r?\n', '<br>' }

    $tables = foreach ($one in $Card) {
        $sections = @(Get-BkReportSection -Card $one -Redact:$Redact)
        $title = ($sections | Where-Object { $_.Label -eq 'Name' }).Text
        $rows = foreach ($section in $sections | Where-Object { $_.Text }) {
            '<tr><th>{0}</th><td>{1}</td></tr>' -f (& $encode $section.Label), (& $encode $section.Text)
        }
        "<section><h2>$(& $encode $title)</h2>`n<table>`n$($rows -join "`n")`n</table></section>"
    }

    @"
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
<title>BloatKiller context card</title>
<style>
body { font-family: Segoe UI, sans-serif; margin: 2em; max-width: 70em; }
.note { padding: .6em 1em; border-left: 4px solid #c80; background: #fff6e0; }
table { border-collapse: collapse; width: 100%; margin-bottom: 2em; }
th { text-align: left; vertical-align: top; white-space: nowrap; padding: .3em 1em .3em 0; width: 9em; }
td { padding: .3em 0; overflow-wrap: anywhere; font-family: Consolas, monospace; font-size: .92em; }
tr + tr th, tr + tr td { border-top: 1px solid #ddd; }
@media (prefers-color-scheme: dark) {
  body { background: #1e1e1e; color: #ddd; }
  .note { background: #3a3020; }
  tr + tr th, tr + tr td { border-top-color: #444; }
}
</style>
</head>
<body>
<p class="note">$(& $encode (Get-BkReportNote -Redact:$Redact))</p>
$($tables -join "`n")
</body>
</html>
"@
}
