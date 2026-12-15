#Requires -Version 5.1
<#
    BloatKiller module loader.

    Runs once when you call Import-Module. It:
      1. Turns on strict mode for all module code.
      2. Dot-sources every function file under Private\ (internal helpers) and
         Public\ (the commands you type). Convention: one function per file and
         the file name equals the function name.
      3. Exports only the Public functions. The manifest's FunctionsToExport list
         is a second filter on top of this.
#>

# Strict mode makes common mistakes (undefined variables, missing properties,
# calling functions like methods) throw errors instead of silently returning $null.
Set-StrictMode -Version Latest

$privateFiles = @(Get-ChildItem -Path (Join-Path -Path $PSScriptRoot -ChildPath 'Private') -Filter '*.ps1' -File -Recurse -ErrorAction SilentlyContinue)
$publicFiles = @(Get-ChildItem -Path (Join-Path -Path $PSScriptRoot -ChildPath 'Public') -Filter '*.ps1' -File -ErrorAction SilentlyContinue)

# Private first, so public functions can rely on helpers being defined.
foreach ($file in @($privateFiles + $publicFiles)) {
    try {
        # Dot-sourcing (". path") runs the file in the module's scope, which
        # defines its function inside the module.
        . $file.FullName
    } catch {
        throw "BloatKiller: failed to load '$($file.FullName)': $_"
    }
}

$publicFunctionNames = @($publicFiles | ForEach-Object { $_.BaseName })
if ($publicFunctionNames.Count -gt 0) {
    Export-ModuleMember -Function $publicFunctionNames
}
