<#
    Tests for Initialize-BkNativeMethod. Add-Type is replaced by a function that
    fails, as it would under a policy that blocks it. A compiled type can't be
    unloaded and other tests compile it, so this runs in a fresh PowerShell
    process (a background job) where it isn't loaded yet.
#>

Describe 'Initialize-BkNativeMethod' {
    It 'tries a blocked compile once, then repeats the same error' {
        $manifest = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
        $job = Start-Job -ArgumentList (Resolve-Path -LiteralPath $manifest).Path -ScriptBlock {
            param($Manifest)
            $module = Import-Module -Name $Manifest -PassThru -ErrorAction Stop
            & $module {
                $script:addTypeCalls = 0
                function script:Add-Type { $script:addTypeCalls++; throw 'Cannot add type. Compilation is blocked.' }
                $errors = foreach ($attempt in 1..2) {
                    try { Initialize-BkNativeMethod; 'no error' } catch { $_.Exception.Message }
                }
                [pscustomobject]@{ Calls = $script:addTypeCalls; Errors = @($errors) }
            }
        }
        # A stuck job must fail the test, not hang the whole suite.
        if (-not (Wait-Job -Job $job -Timeout 120)) {
            Stop-Job -Job $job
            Remove-Job -Job $job -Force
            throw 'The fresh PowerShell process did not finish within 120 s.'
        }
        $result = Receive-Job -Job $job
        Remove-Job -Job $job

        $result.Calls | Should -Be 1
        $result.Errors.Count | Should -Be 2
        $result.Errors | ForEach-Object { $_ | Should -BeLike '*Compilation is blocked*' }
    }
}
