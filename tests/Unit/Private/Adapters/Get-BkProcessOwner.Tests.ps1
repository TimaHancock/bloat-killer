<#
    Tests for the Get-BkProcessOwner adapter. Get-BkCimInstance and
    Invoke-CimMethod are faked; the fake process is a client-only CIM object
    built in memory, so no CIM query is made.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    function Invoke-Owner {
        InModuleScope BloatKiller { Get-BkProcessOwner -ProcessId 4242 }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkProcessOwner' {
    BeforeAll {
        $script:FakeProcess = New-CimInstance -ClassName 'Win32_Process' -Property @{ ProcessId = [uint32]4242 } -ClientOnly
        Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith { $script:FakeProcess }
    }

    It 'joins domain and user, asking for that one process' {
        Mock -CommandName Invoke-CimMethod -ModuleName BloatKiller -MockWith { [pscustomobject]@{ ReturnValue = 0; Domain = 'FAKEDOM'; User = 'FakeUser' } }
        Invoke-Owner | Should -BeExactly 'FAKEDOM\FakeUser'
        Should -Invoke Get-BkCimInstance -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $ClassName -eq 'Win32_Process' -and $Filter -eq 'ProcessId = 4242' }
        Should -Invoke Invoke-CimMethod -ModuleName BloatKiller -Times 1 -Exactly -ParameterFilter { $MethodName -eq 'GetOwner' -and $InputObject.ProcessId -eq 4242 }
    }

    It 'gives the user alone when there is no domain' {
        Mock -CommandName Invoke-CimMethod -ModuleName BloatKiller -MockWith { [pscustomobject]@{ ReturnValue = 0; Domain = ''; User = 'FakeUser' } }
        Invoke-Owner | Should -BeExactly 'FakeUser'
    }

    It 'returns nothing when the process is gone' {
        Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith { }
        Mock -CommandName Invoke-CimMethod -ModuleName BloatKiller
        Invoke-Owner | Should -BeNullOrEmpty
        Should -Invoke Invoke-CimMethod -ModuleName BloatKiller -Times 0 -Exactly
    }

    It 'returns nothing when the process exits during the call' {
        Mock -CommandName Invoke-CimMethod -ModuleName BloatKiller -MockWith { throw 'Not found' }
        $script:Lookups = 0
        Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith { $script:Lookups++; if ($script:Lookups -eq 1) { $script:FakeProcess } }
        Invoke-Owner | Should -BeNullOrEmpty
    }

    It 'passes the error on when the process is still there' {
        Mock -CommandName Invoke-CimMethod -ModuleName BloatKiller -MockWith { throw 'Fake CIM failure' }
        { Invoke-Owner } | Should -Throw '*Fake CIM failure*'
    }

    It 'throws when Windows gives no user name' {
        Mock -CommandName Invoke-CimMethod -ModuleName BloatKiller -MockWith { [pscustomobject]@{ ReturnValue = 0; Domain = 'FAKEDOM'; User = '' } }
        { Invoke-Owner } | Should -Throw '*process 4242 (no user name)*'
    }

    It 'throws, naming the code, when Windows will not say' {
        Mock -CommandName Invoke-CimMethod -ModuleName BloatKiller -MockWith { [pscustomobject]@{ ReturnValue = 2; Domain = $null; User = $null } }
        { Invoke-Owner } | Should -Throw '*process 4242 (GetOwner returned 2)*'
    }
}
