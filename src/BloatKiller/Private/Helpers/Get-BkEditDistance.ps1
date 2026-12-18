function Get-BkEditDistance {
    <#
    .SYNOPSIS
        Counts how many one-letter edits turn one name into another, ignoring case.

    .DESCRIPTION
        Optimal string alignment: an insert, a delete, a replace or a swap of
        two neighbouring letters each count 1, so "scvhost" is 1 from
        "svchost". Both names are lower-cased first. $null counts as empty.
        No system access.

    .PARAMETER Left
        The first name.

    .PARAMETER Right
        The second name.

    .OUTPUTS
        System.Int32

    .EXAMPLE
        Get-BkEditDistance -Left 'scvhost' -Right 'svchost'

        1
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Left,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Right
    )

    $a = ([string]$Left).ToLowerInvariant()
    $b = ([string]$Right).ToLowerInvariant()

    # $d[$i, $j] is the distance between the first $i letters of $a and the first $j of $b.
    $d = New-Object -TypeName 'int[,]' -ArgumentList ($a.Length + 1), ($b.Length + 1)
    for ($i = 0; $i -le $a.Length; $i++) { $d[$i, 0] = $i }
    for ($j = 0; $j -le $b.Length; $j++) { $d[0, $j] = $j }

    for ($i = 1; $i -le $a.Length; $i++) {
        for ($j = 1; $j -le $b.Length; $j++) {
            $cost = if ($a[$i - 1] -eq $b[$j - 1]) { 0 } else { 1 }
            $best = [Math]::Min([Math]::Min($d[($i - 1), $j] + 1, $d[$i, ($j - 1)] + 1), $d[($i - 1), ($j - 1)] + $cost)
            if ($i -gt 1 -and $j -gt 1 -and $a[$i - 1] -eq $b[$j - 2] -and $a[$i - 2] -eq $b[$j - 1]) {    # (anchor B1: the swap step)
                $best = [Math]::Min($best, $d[($i - 2), ($j - 2)] + 1)
            }
            $d[$i, $j] = $best
        }
    }

    $d[$a.Length, $b.Length]
}
