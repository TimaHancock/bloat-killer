<#
    Tests for Initialize-BkNativeMethod. Add-Type is faked to fail, as it would
    under a policy that blocks it. The type can't be unloaded once compiled, so
    this runs only in a session where no earlier test has loaded it (run this
    file on its own to exercise it).
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Initialize-BkNativeMethod' {
    It 'tries a blocked compile once, then repeats the same error' {
        if ('BloatKiller.NativeMethods' -as [type]) {
            Set-ItResult -Skipped -Because 'an earlier test in this session already compiled the type; run this file on its own'
            return
        }
        InModuleScope BloatKiller {
            Mock -CommandName Add-Type -MockWith { throw 'Cannot add type. Compilation is blocked.' }
            { Initialize-BkNativeMethod } | Should -Throw '*Compilation is blocked*'
            { Initialize-BkNativeMethod } | Should -Throw '*Compilation is blocked*'
            Should -Invoke Add-Type -Times 1 -Exactly
            Remove-Variable -Name 'BkNativeMethodError' -Scope Script
        }
    }
}
