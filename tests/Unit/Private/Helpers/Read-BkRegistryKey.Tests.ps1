<#
    Tests for Read-BkRegistryKey. The Get-BkRegistryKey adapter is faked;
    nothing reads the real registry.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Read-BkRegistryKey' {
    BeforeEach {
        Mock -CommandName Get-BkRegistryKey -ModuleName BloatKiller -MockWith {
            switch ($Path) {
                'HKLM:\FAKE\Present' { [pscustomobject]@{ PSTypeName = 'BloatKiller.RegistryKey'; Path = $Path; Values = @{ Start = 2 }; SubKeyNames = @() } }
                'HKLM:\FAKE\Missing' { $null }
                'HKLM:\FAKE\Locked' { throw [System.UnauthorizedAccessException]::new('Access is denied.') }
            }
        }
        Mock -CommandName Write-Verbose -ModuleName BloatKiller
    }

    It 'returns the key when it exists' {
        $key = InModuleScope BloatKiller { Read-BkRegistryKey -Path 'HKLM:\FAKE\Present' }
        $key.Values['Start'] | Should -Be 2
        Should -Invoke Write-Verbose -ModuleName BloatKiller -Times 0 -Exactly
    }

    It 'returns nothing, quietly, when the key is missing' {
        InModuleScope BloatKiller { Read-BkRegistryKey -Path 'HKLM:\FAKE\Missing' } | Should -BeNullOrEmpty
        Should -Invoke Write-Verbose -ModuleName BloatKiller -Times 0 -Exactly
    }

    It 'returns nothing and logs the path and reason when the key is unreadable' {
        { InModuleScope BloatKiller { Read-BkRegistryKey -Path 'HKLM:\FAKE\Locked' } } | Should -Not -Throw
        InModuleScope BloatKiller { Read-BkRegistryKey -Path 'HKLM:\FAKE\Locked' } | Should -BeNullOrEmpty
        Should -Invoke Write-Verbose -ModuleName BloatKiller -ParameterFilter {
            $Message -eq "Could not read registry key 'HKLM:\FAKE\Locked': Access is denied."
        }
    }
}
