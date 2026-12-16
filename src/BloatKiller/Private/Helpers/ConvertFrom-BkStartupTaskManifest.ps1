function ConvertFrom-BkStartupTaskManifest {
    <#
    .SYNOPSIS
        Finds one startup task in a package manifest: the program it runs and its display-name candidates.

    .DESCRIPTION
        No file system or registry access: it parses the manifest text it is given.

        The task is the StartupTask element (uap5: or desktop:; namespace prefixes
        are ignored) whose TaskId matches. Its program is the Executable of its
        Extension, else of its Application, relative to the package folder, or
        to the app's own folder when UsesExternalLocation is true (a "sparse"
        package that gives a desktop app an identity).

        DisplayNames lists the names to try, in order: the task's DisplayName, its
        Application's VisualElements DisplayName, then the package's
        Properties/DisplayName. A resource name ("ms-resource:...")
        is returned in the "@{<PackageFullName>?ms-resource://..." form that
        Resolve-BkIndirectString takes; a literal name is returned as written.

        Throws if the text isn't well-formed XML. A DOCTYPE is refused, so
        external entities are never resolved. Returns $null if the task isn't declared.

    .PARAMETER Manifest
        The AppxManifest.xml text.

    .PARAMETER TaskId
        The startup task's TaskId (the key name under SystemAppData).

    .PARAMETER PackageName
        The package name (the family name without its publisher ID).

    .PARAMETER PackageFullName
        The installed package's full name, for resource lookups.

    .OUTPUTS
        BloatKiller.StartupTaskManifest, or $null.

    .EXAMPLE
        ConvertFrom-BkStartupTaskManifest -Manifest $xml -TaskId 'FakeStartup' -PackageName 'Contoso.Fake' -PackageFullName 'Contoso.Fake_1.0.0.0_x64__8fakepub01'
    #>
    [CmdletBinding()]
    [OutputType('BloatKiller.StartupTaskManifest')]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Manifest,

        [Parameter(Mandatory = $true)]
        [string] $TaskId,

        [Parameter(Mandatory = $true)]
        [string] $PackageName,

        [Parameter(Mandatory = $true)]
        [string] $PackageFullName
    )

    $settings = New-Object -TypeName System.Xml.XmlReaderSettings
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $reader = [System.Xml.XmlReader]::Create((New-Object -TypeName System.IO.StringReader -ArgumentList $Manifest), $settings)
    try {
        $document = New-Object -TypeName System.Xml.XmlDocument
        $document.XmlResolver = $null
        $document.Load($reader)
    } finally {
        $reader.Close()
    }

    $task = $null
    foreach ($node in $document.SelectNodes("//*[local-name()='StartupTask']")) {
        if ($node.GetAttribute('TaskId') -eq $TaskId) {
            $task = $node
            break
        }
    }
    if ($null -eq $task) {
        return $null
    }

    # The Application the task belongs to (its Extension sits inside it).
    $application = $task.ParentNode
    while ($application -is [System.Xml.XmlElement] -and $application.LocalName -ne 'Application') {
        $application = $application.ParentNode
    }
    if ($application -isnot [System.Xml.XmlElement]) {
        $application = $null
    }

    # Executable: the task's Extension, else its Application.
    $executable = $task.ParentNode.GetAttribute('Executable')
    if (-not $executable -and $null -ne $application) {
        $executable = $application.GetAttribute('Executable')
    }
    if ($executable) {
        $executable = $executable.Replace('/', '\')
    } else {
        $executable = $null
    }

    # Names to try: the task's, its app's tile name, the package's.
    $rawNames = @($task.GetAttribute('DisplayName'))
    if ($null -ne $application) {
        $visual = $application.SelectSingleNode("*[local-name()='VisualElements']")
        if ($null -ne $visual) {
            $rawNames += $visual.GetAttribute('DisplayName')
        }
    }
    $properties = $document.SelectSingleNode("/*[local-name()='Package']/*[local-name()='Properties']")
    $packageDisplayName = $null
    $externalContent = $null
    if ($null -ne $properties) {
        $packageDisplayName = $properties.SelectSingleNode("*[local-name()='DisplayName']")
        $externalContent = $properties.SelectSingleNode("*[local-name()='AllowExternalContent']")
    }
    if ($null -ne $packageDisplayName) {
        $rawNames += $packageDisplayName.InnerText.Trim()
    }

    # A resource name becomes the form SHLoadIndirectString resolves.
    $names = foreach ($name in $rawNames) {
        if (-not $name) {
            continue
        }
        if ($name -notlike 'ms-resource:*') {
            $name
            continue
        }
        $rest = $name.Substring('ms-resource:'.Length)
        if ($rest.StartsWith('///')) {
            $uri = "ms-resource://$PackageName/$($rest.Substring(3))"    # empty authority: this package
        } elseif ($rest.StartsWith('//')) {
            $uri = "ms-resource:$rest"
        } elseif ($rest.StartsWith('/')) {
            $uri = "ms-resource://$PackageName$rest"
        } elseif ($rest.Contains('/')) {
            $uri = "ms-resource://$PackageName/$rest"
        } else {
            $uri = "ms-resource://$PackageName/Resources/$rest"
        }
        "@{${PackageFullName}?$uri}"
    }

    [pscustomobject]@{
        PSTypeName           = 'BloatKiller.StartupTaskManifest'
        Executable           = $executable
        DisplayNames         = [string[]]@($names)
        UsesExternalLocation = ($null -ne $externalContent -and $externalContent.InnerText.Trim() -eq 'true')
    }
}
