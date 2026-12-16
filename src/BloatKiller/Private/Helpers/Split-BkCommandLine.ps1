function Split-BkCommandLine {
    <#
    .SYNOPSIS
        Splits a Windows command line into the file that runs and its arguments.

    .DESCRIPTION
        Pure function: it never touches the file system or registry.

        Service paths, Run keys and scheduled-task actions store command lines,
        not clean file paths. This returns the executable path (environment
        variables expanded, \??\ and \SystemRoot\ prefixes resolved) and the
        argument text.

        Rules:
          - Quoted: the text inside the first pair of quotes is the path.
          - Unclosed quote: the lone quote is dropped and the unquoted rule applies.
          - Unquoted: the shortest prefix ending in .exe, .com, .bat, .cmd or .dll
            followed by a space or the end of the text. Otherwise the first token.

        Windows itself resolves an unquoted path with spaces by trying each
        space-separated prefix in turn and running the first file that exists.
        Without touching the disk the extension rule is the closest match.
        IsQuoted lets a later check flag unquoted paths containing spaces.

    .PARAMETER CommandLine
        The command line to split. Null, empty or whitespace gives an object
        whose fields are all empty.

    .OUTPUTS
        BloatKiller.CommandLine (ExecutablePath, Arguments, IsQuoted)

    .EXAMPLE
        Split-BkCommandLine '"C:\Program Files\Fake\svc.exe" -run'

        ExecutablePath                Arguments IsQuoted
        --------------                --------- --------
        C:\Program Files\Fake\svc.exe -run          True
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.CommandLine')]
    param(
        [Parameter(Position = 0)]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $CommandLine
    )

    $path = $null
    $arguments = $null
    $isQuoted = $false

    if (-not [string]::IsNullOrWhiteSpace($CommandLine)) {
        $text = $CommandLine.Trim()

        if ($text.StartsWith('"')) {
            $closingQuote = $text.IndexOf('"', 1)
            if ($closingQuote -gt 0) {
                $path = $text.Substring(1, $closingQuote - 1)
                $arguments = $text.Substring($closingQuote + 1)
                $isQuoted = $true
            } else {
                $text = $text.Substring(1)
            }
        }

        if ($null -eq $path) {
            # ".+?" is lazy: it stops at the FIRST matching extension, so
            # "foo.exe --log bar.exe" gives foo.exe, not the whole line.
            $match = [regex]::Match($text, '^(.+?\.(?:exe|com|bat|cmd|dll))(?=\s|$)', 'IgnoreCase')
            if ($match.Success) {
                $path = $match.Groups[1].Value
                $arguments = $text.Substring($match.Length)
            } else {
                $parts = $text -split '\s+', 2
                $path = $parts[0]
                if ($parts.Count -gt 1) {
                    $arguments = $parts[1]
                }
            }
        }

        # Kernel-style prefixes some services use.
        if ($path.StartsWith('\??\')) {
            $path = $path.Substring(4)
        }
        if ($path -match '^\\SystemRoot\\') {
            $path = '%SystemRoot%' + $path.Substring('\SystemRoot'.Length)
        }
        $path = [Environment]::ExpandEnvironmentVariables($path)

        if ($null -ne $arguments) {
            $arguments = $arguments.Trim()
            if ($arguments.Length -eq 0) {
                $arguments = $null
            }
        }
    }

    [pscustomobject]@{
        PSTypeName     = 'BloatKiller.CommandLine'
        ExecutablePath = $path
        Arguments      = $arguments
        IsQuoted       = $isQuoted
    }
}
