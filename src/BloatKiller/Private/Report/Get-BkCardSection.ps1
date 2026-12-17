function Get-BkCardSection {
    <#
    .SYNOPSIS
        Renders a context card as labelled sections of text: the one rendering behind the console view and the text export.

    .DESCRIPTION
        Returns the card's sections in order (PLAN.md section 4.1), each
        { Label; Text }. Text may hold several lines. Unknown values print as
        ?, and empty sections as an empty string. Each section is rendered
        on its own: one that fails reads '? (could not show this part: ...)'
        and the others still show.

        Strict mode is off inside this function: a card saved with
        Export-Clixml and read back, or built by an older version, may lack
        fields, and a missing field should print as empty, not stop the card.

    .PARAMETER Card
        A BloatKiller.InfoCard (Get-BloatInfo).

    .OUTPUTS
        BloatKiller.CardSection { Label; Text }

    .EXAMPLE
        Get-BloatInfo 'FakeUpdater' | ForEach-Object { Get-BkCardSection -Card $_ }
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.CardSection')]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Card
    )

    Set-StrictMode -Off

    $show = { param($Value) if ($null -eq $Value) { '?' } else { $Value } }
    $first = { param($List, [int] $Max) $all = @($List); $text = ($all | Select-Object -First $Max) -join ', '; if ($all.Count -gt $Max) { $text += " and $($all.Count - $Max) more" }; $text }
    $item = $Card.Item
    $file = $Card.File
    $origin = $Card.Origin
    $starts = $Card.StartMethods
    $copies = @($Card.Processes | Where-Object { $null -ne $_ })


    $sections = [ordered]@{
        'Kind'            = { $Card.Kind }
        'Name'            = { $Card.Name }
        'Command'         = {
            switch ($Card.Kind) {
                'Process' { $item.CommandLine }
                'Service' { $item.BinaryPath }
                'StartupItem' { $item.Command }
                'ScheduledTask' { (@($item.Actions) | Where-Object { $_ } | ForEach-Object { $_.Command }) -join "`n" }
            }
        }
        'File'            = {
            if ($file -and $file.Path) {
                $file.Path
            } elseif ($starts.ViaHostProgram) {
                '(runs through a host program: the Command says what runs)'
            } else {
                '(not known: no path, or it could not be placed)'
            }
        }
        'Identity'        = {
            if ($file) {
                $text = (@($file.Description, $file.Product, $file.Company, $file.Version) | Where-Object { $_ }) -join ' | '
                if ($file.OriginalFilename -and $file.FileName -and $file.OriginalFilename -ne $file.FileName) {
                    $text += " | built as $($file.OriginalFilename)"
                }
                $text
            }
        }
        'File dates'      = {
            if ($file -and $file.Exists) {
                'created {0}, modified {1}, {2} KB' -f $file.CreatedAt, $file.ModifiedAt, $file.SizeKB
            }
        }
        'Signature'       = {
            if ($file -and $file.SignatureStatus) {
                $text = [string]$file.SignatureStatus
                if ($file.SignatureType) { $text += " ($($file.SignatureType))" }
                if ($file.Signer) { $text += ", signed by $($file.Signer)" }
                if ($file.Issuer) { $text += ", issued by $($file.Issuer)" }
                if ($file.TimeStamper) { $text += ", timestamped by $($file.TimeStamper)" }
                $text
            }
        }
        'SHA256'          = { if ($file) { $file.Sha256 } }
        'Origin'          = {
            if (-not $origin) {
                'No installed program or Store package found'
            } else {
                $name = (@($origin.Name, $origin.Version) | Where-Object { $_ }) -join ' '
                if ($origin.Publisher) { $name += " ($($origin.Publisher))" }
                $parts = @($name, ((@($origin.Kind, $origin.Scope) | Where-Object { $_ }) -join ', '))
                if ($origin.InstallDate) { $parts += 'installed {0:yyyy-MM-dd}' -f $origin.InstallDate }
                if ($origin.InstallLocation) { $parts += "in $($origin.InstallLocation)" }
                if ($origin.IsMsi) { $parts += 'MSI' }
                if ($origin.PackageFullName) { $parts += "package $($origin.PackageFullName)" } elseif ($origin.PackageFamilyName) { $parts += "package $($origin.PackageFamilyName)" }
                ($parts | Where-Object { $_ }) -join '; '
            }
        }
        'How it starts'   = {
            $runs = @{}
            foreach ($run in @($Card.TaskRuns | Where-Object { $null -ne $_ -and $_.Task })) {
                $runs[$run.Task] = $run
            }
            $startLines = @(
                foreach ($service in @($starts.Services | Where-Object { $_ })) {
                    'Service {0} ({1}, as {2})' -f $service.Name, $service.StartType, $service.Account
                }
                foreach ($entry in @($starts.StartupItems | Where-Object { $_ })) {
                    'Startup {0} ({1}, {2})' -f $entry.Name, $entry.Location, $(if ($entry.IsEnabled) { 'enabled' } else { 'disabled' })
                }
                foreach ($task in @($starts.ScheduledTasks | Where-Object { $_ })) {
                    $triggers = (@($task.Triggers) | Where-Object { $_ } | ForEach-Object { $_.Type }) -join ', '
                    if (-not $triggers) { $triggers = 'no triggers' }
                    $run = if ($task.FullName) { $runs[$task.FullName] }
                    $when = ''
                    if ($run -and $run.RunInfo) {
                        $last = if ($run.RunInfo.LastRunTime) { $run.RunInfo.LastRunTime } else { 'never' }
                        $result = if ($run.RunInfo.LastResultMeaning) { $run.RunInfo.LastResultMeaning } else { $run.RunInfo.LastResultHex }
                        $next = if ($run.RunInfo.NextRunTime) { $run.RunInfo.NextRunTime } else { 'none' }
                        $when = '; last run {0}, {1}; next {2}' -f $last, $result, $next
                    } elseif ($run) {
                        $when = '; ' + $run.Error
                    }
                    'Task {0} ({1}; {2}{3})' -f $task.FullName, $task.State, $triggers, $when
                }
            )
            if ($startLines.Count -eq 0) { 'No start entry found: started by its parent or by hand' } else { $startLines -join "`n" }
        }
        'Running'         = {
            $running = @(foreach ($copy in $copies) {
                    $p = $copy.Process
                    $who = if ($copy.Owner) { "as $($copy.Owner)" } else { "owner unknown: $($copy.OwnerError)" }
                    $up = if ($null -ne $p.Uptime) { 'up {0:%d}d {0:hh}h{0:mm}' -f $p.Uptime } else { 'up ?' }
                    'PID {0}: CPU {1}% now, {2}% average; {3} MB working set, {4} MB private; {5} handles, {6} threads; {7}; {8}' -f $p.ProcessId,
                    (& $show $p.CpuPercent), (& $show $p.CpuAveragePercent), (& $show $p.WorkingSetMB), (& $show $p.PrivateMB),
                    (& $show $p.HandleCount), (& $show $p.ThreadCount), $up, $who
                })
            if ($running.Count -eq 0) { 'Not running' } else { $running -join "`n" }
        }
        'Lineage'         = {
            @(foreach ($copy in $copies | Where-Object { $_.Lineage }) {
                    $chain = @($copy.Lineage.Ancestors | ForEach-Object { $_.Name }) + $copy.Process.Name
                    $start = if ($copy.Lineage.ParentMissing) { '(parent exited) > ' } else { '' }
                    $kids = @($copy.Lineage.Children | Where-Object { $_ } | ForEach-Object { '{0} ({1})' -f $_.Name, $_.ProcessId })
                    $kidText = if ($kids.Count -eq 0) { 'no children' } else { 'children: ' + (& $first $kids 5) }
                    'PID {0}: {1}{2}; {3}' -f $copy.Process.ProcessId, $start, ($chain -join ' > '), $kidText
                }) -join "`n"
        }
        'Network'         = {
            @(foreach ($copy in $copies) {
                    if ($copy.Network) {
                        $listen = @($copy.Network.Listening | Where-Object { $_ })
                        $connections = @($copy.Network.Connections | Where-Object { $_ })
                        $open = @($listen | Where-Object { $_.NetworkReachable } | ForEach-Object { '{0} {1}' -f $_.Protocol, $_.Port } | Select-Object -Unique)
                        # IPv6 in brackets, so the port reads apart: [2001:db8::7]:443.
                        $remote = @($connections | Where-Object { -not $_.IsLoopback } | ForEach-Object { ($(if ([string]$_.RemoteAddress -like '*:*') { '[{0}]:{1}' } else { '{0}:{1}' })) -f $_.RemoteAddress, $_.RemotePort } | Select-Object -Unique)
                        $text = 'PID {0}: {1} ports listening, {2} open to the network; {3} connections, {4} to other computers' -f $copy.Process.ProcessId,
                        $listen.Count, $open.Count, $connections.Count, $remote.Count
                        if ($open.Count) { $text += "`n  open: " + (& $first $open 10) }
                        if ($remote.Count) { $text += "`n  to: " + (& $first $remote 10) }
                        $text
                    } else {
                        'PID {0}: not known: {1}' -f $copy.Process.ProcessId, $copy.NetworkError
                    }
                }) -join "`n"
        }
        'Services inside' = {
            @(foreach ($copy in $copies | Where-Object { @($_.HostedServices | Where-Object { $_ }).Count -gt 0 }) {
                    'PID {0}: {1}' -f $copy.Process.ProcessId, (@($copy.HostedServices | Where-Object { $_ } | ForEach-Object { $_.Name }) -join ', ')
                }) -join "`n"
        }
        'Knowledge base'  = { $Card.KnowledgeBase }
        'Verdict'         = { $Card.Verdict }
        'Notes'           = { @($Card.Notes) -join "`n" }
    }
    foreach ($label in $sections.Keys) {
        $text = try {
            [string](& $sections[$label])
        } catch {
            "? (could not show this part: $($_.Exception.Message))"
        }
        [pscustomobject]@{
            PSTypeName = 'BloatKiller.CardSection'
            Label      = $label
            Text       = $text
        }
    }
}