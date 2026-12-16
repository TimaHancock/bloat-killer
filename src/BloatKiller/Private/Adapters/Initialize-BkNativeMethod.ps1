function Initialize-BkNativeMethod {
    <#
    .SYNOPSIS
        Makes the Windows API declarations the native adapters use available (once per session).

    .DESCRIPTION
        Compiles [BloatKiller.NativeMethods] with Add-Type the first time it is
        called; later calls do nothing. Only the adapters Get-BkPackage and
        Resolve-BkIndirectString call it. All three functions are documented,
        read-only Windows APIs:
          GetPackagesByPackageFamily, GetPackagePathByFullName (kernel32, appmodel.h)
          SHLoadIndirectString (shlwapi)

        Throws if Add-Type is blocked (for example Constrained Language Mode);
        the calling adapter then throws, and the collector carries on without
        the extra details.

    .OUTPUTS
        None.

    .EXAMPLE
        Initialize-BkNativeMethod
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    if ('BloatKiller.NativeMethods' -as [type]) {
        return
    }
    # A blocked compile fails the same way every time: try once per session.
    $previous = Get-Variable -Name 'BkNativeMethodError' -Scope Script -ErrorAction SilentlyContinue
    if ($null -ne $previous) {
        throw $previous.Value
    }
    try {
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;

namespace BloatKiller
{
    public static class NativeMethods
    {
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
        public static extern int GetPackagesByPackageFamily(string packageFamilyName, ref uint count, [In, Out] IntPtr[] packageFullNames, ref uint bufferLength, [In, Out] char[] buffer);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
        public static extern int GetPackagePathByFullName(string packageFullName, ref uint pathLength, StringBuilder path);

        [DllImport("shlwapi.dll", CharSet = CharSet.Unicode)]
        public static extern int SHLoadIndirectString(string source, StringBuilder outBuffer, uint outBufferLength, IntPtr reserved);
    }
}
'@
    } catch {
        $script:BkNativeMethodError = "Could not load the Windows API declarations (Add-Type): $($_.Exception.Message)"
        throw $script:BkNativeMethodError
    }
}
