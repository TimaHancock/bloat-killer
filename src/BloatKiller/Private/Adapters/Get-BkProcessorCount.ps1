function Get-BkProcessorCount {
    <#
    .SYNOPSIS
        Returns the number of logical processors (CPU threads) on this machine.

    .DESCRIPTION
        Adapter around [Environment]::ProcessorCount, a .NET call that Pester
        cannot mock directly. Used to scale CPU percentages so that 100 means
        "the whole machine", the same scale Task Manager uses.

    .OUTPUTS
        System.Int32

    .EXAMPLE
        Get-BkProcessorCount

        Returns 8 on a 4-core CPU with hyper-threading.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param()

    return [int][Environment]::ProcessorCount
}
