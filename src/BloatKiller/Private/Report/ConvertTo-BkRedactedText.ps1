function ConvertTo-BkRedactedText {
    <#
    .SYNOPSIS
        Takes out of a card's text the details that identify you and this computer.

    .DESCRIPTION
        Works on the rendered text, so whatever field a name appears in (a
        path, a command line, an owner) it is caught:
          - Account IDs (S-1-5-21-..., and S-1-12-1-... for Entra ID
            accounts)                             -> <SID>
          - Any profile folder C:\Users\<name>\   -> C:\Users\<user>\
            (Public and Default stay; / works too; an unquoted name
            ends at the next \, /, quote, ;, line end or ' -')
          - Private network addresses (10.x, 172.16-31.x, 192.168.x,
            169.254.x, fe80:..., fc00::/7)       -> <private-ip>
            A version number that looks like one (10.2.0.15) is replaced
            too: the safe side. Longer dotted numbers (10.2.0.15.3) are not.
          - Your user name, this computer's name, your domain (from the
            environment), and the other accounts and domains on the card
            (process owners, the account of every service and the run-as
            user of every task on the card)
                                                  -> <user>, <computer>, <domain>
        Built-in accounts (SYSTEM, LOCAL SERVICE, NETWORK SERVICE,
        LocalSystem), well-known groups (Users, Administrators, INTERACTIVE,
        Authenticated Users...) and accounts under NT AUTHORITY, NT SERVICE or
        BUILTIN stay: they name Windows or a service, not a person. An IIS
        pool's name (IIS APPPOOL\name) is redacted: it is often a site's. A local account
        (.\name) is redacted. Names are matched whole and ignoring case, longest
        first, and never inside a placeholder (a user named User).

        Strict mode is off inside this function, as in Get-BkCardSection: a
        card read back from a file may lack fields.
        Public remote addresses, hashes and publishers stay.

    .PARAMETER Text
        The rendered card text.

    .PARAMETER Card
        The card the text came from, for the accounts it names.

    .PARAMETER Environment
        Your user name, computer name and domains: @{ User; Computer;
        Domain; DnsDomain }. Defaults to this session's environment; tests
        pass made-up names.

    .OUTPUTS
        System.String

    .EXAMPLE
        ConvertTo-BkRedactedText -Text $text -Card $card
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Text,

        [Parameter(Mandatory = $true)]
        [psobject] $Card,

        [hashtable] $Environment = @{
            User = $env:USERNAME; Computer = $env:COMPUTERNAME; Domain = $env:USERDOMAIN; DnsDomain = $env:USERDNSDOMAIN
        }
    )

    Set-StrictMode -Off

    # Accounts under these name a service or a Windows component, not a person (NT SERVICE\FakeSvc).
    # (IIS APPPOOL is not one: a pool is often named after a site, so its name is redacted.)
    $virtualDomains = @('NT AUTHORITY', 'NT SERVICE', 'BUILTIN', 'Window Manager', 'Font Driver Host')
    # A task may run as a group (Principal.GroupId): well-known groups name no one, and 'Users' must
    # not turn C:\Users\ into C:\<user>\.
    $groups = @('Users', 'Administrators', 'Guests', 'Power Users', 'Remote Desktop Users', 'INTERACTIVE',
        'Authenticated Users', 'Everyone', 'SERVICE', 'BATCH', 'NETWORK')
    $builtIn = @('SYSTEM', 'LOCAL SERVICE', 'NETWORK SERVICE', 'LocalSystem', 'LocalService', 'NetworkService', 'IIS APPPOOL', '.') +
    $virtualDomains + $groups

    # Name -> placeholder. Accounts on the card: owners, a service's account, a task's run-as user.
    $names = @{}
    $add = {
        param([string] $Name, [string] $Placeholder)
        if ($Name -and $builtIn -notcontains $Name -and -not $names.ContainsKey($Name)) {
            $names[$Name] = $Placeholder
        }
    }
    # This session's names first, so a local account's computer name reads <computer>.
    & $add $Environment.User '<user>'
    & $add $Environment.Computer '<computer>'
    & $add $Environment.DnsDomain '<domain>'
    & $add $Environment.Domain '<domain>'
    $accounts = @(
        @($Card.Processes) | Where-Object { $null -ne $_ } | ForEach-Object { $_.Owner }
        $Card.Item.Account
        $Card.Item.RunAs
        @($Card.StartMethods.Services) | Where-Object { $null -ne $_ } | ForEach-Object { $_.Account }
        @($Card.StartMethods.ScheduledTasks) | Where-Object { $null -ne $_ } | ForEach-Object { $_.RunAs }
    )
    foreach ($account in $accounts | Where-Object { $_ }) {
        $domain, $user = if ($account -match '^(.+)\\(.+)$') { $Matches[1], $Matches[2] } else { $null, $account }
        if ($user -match '@') {
            $user, $domain = $user -split '@', 2
        }
        if ($virtualDomains -notcontains $domain) {
            & $add $user '<user>'
            & $add $domain '<domain>'    # skipped for '.', this computer's own accounts
        }
    }

    $result = $Text
    $result = [regex]::Replace($result, 'S-1-(5-21|12-1)(-\d+)+', '<SID>')
    $result = [regex]::Replace($result, '(?i)([A-Z]:[\\/]Users[\\/])(?!(Public|Default)([\\/"\s;]|$))[^\\/"\r\n;]+?(?=[\\/"\r\n;]|\s+-|$)', '$1<user>')
    $privateIp = '(?<!\d\.)\b(10\.\d{1,3}|172\.(1[6-9]|2\d|3[01])|192\.168|169\.254)\.\d{1,3}\.\d{1,3}\b(?!\.\d)' +
    '|(?i)\b(fe[89ab][0-9a-f]|f[cd][0-9a-f]{2}):[0-9a-f:]*[0-9a-f](%\w+)?'
    $result = [regex]::Replace($result, $privateIp, '<private-ip>')
    # Longest first, so CORP.EXAMPLE.COM goes before CORP; whole names only. A dot before a name
    # is allowed, so the domain in PC01.corp.example.com is caught.
    foreach ($name in $names.Keys | Sort-Object -Property Length -Descending) {
        $result = [regex]::Replace($result, '(?i)(?<![\w<-])' + [regex]::Escape($name) + '(?![\w-])', $names[$name])
    }
    $result
}
