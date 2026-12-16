<#
    Tests for the Get-BkCimInstance adapter.
    Get-CimInstance itself is mocked: no real CIM query is made.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkCimInstance' {

    Context 'with only a class name' {
        BeforeAll {
            Mock -CommandName Get-CimInstance -ModuleName BloatKiller -MockWith { 'fake result' }
            # Private function: InModuleScope runs the block inside the module.
            $script:Result = InModuleScope BloatKiller { Get-BkCimInstance -ClassName 'Win32_Process' }
        }

        It 'returns what Get-CimInstance returns' {
            $Result | Should -Be 'fake result'
        }

        # $PesterBoundParameters (provided by Pester) includes common parameters
        # such as -ErrorAction; $PSBoundParameters does not inside a filter.
        It 'passes the class name and -ErrorAction Stop' {
            Should -Invoke -CommandName Get-CimInstance -ModuleName BloatKiller -Times 1 -Exactly -Scope Context -ParameterFilter {
                $ClassName -eq 'Win32_Process' -and $PesterBoundParameters['ErrorAction'] -eq 'Stop'
            }
        }

        It 'does not pass Property, Filter or Namespace when they were not given' {
            Should -Invoke -CommandName Get-CimInstance -ModuleName BloatKiller -Times 1 -Exactly -Scope Context -ParameterFilter {
                -not $PesterBoundParameters.ContainsKey('Property') -and
                -not $PesterBoundParameters.ContainsKey('Filter') -and
                -not $PesterBoundParameters.ContainsKey('Namespace')
            }
        }
    }

    Context 'with Property and Filter' {
        BeforeAll {
            Mock -CommandName Get-CimInstance -ModuleName BloatKiller -MockWith { 'fake result' }
            InModuleScope BloatKiller {
                Get-BkCimInstance -ClassName 'Win32_Service' -Property 'Name', 'State' -Filter "Name = 'Spooler'"
            } | Out-Null
        }

        It 'passes them through unchanged' {
            Should -Invoke -CommandName Get-CimInstance -ModuleName BloatKiller -Times 1 -Exactly -Scope Context -ParameterFilter {
                $ClassName -eq 'Win32_Service' -and ($Property -join ',') -eq 'Name,State' -and $Filter -eq "Name = 'Spooler'"
            }
        }
    }

    Context 'with Namespace' {
        BeforeAll {
            Mock -CommandName Get-CimInstance -ModuleName BloatKiller -MockWith { 'fake result' }
            InModuleScope BloatKiller {
                Get-BkCimInstance -ClassName 'MSFT_ScheduledTask' -Namespace 'Root/Microsoft/Windows/TaskScheduler'
            } | Out-Null
        }

        It 'passes it through unchanged' {
            Should -Invoke -CommandName Get-CimInstance -ModuleName BloatKiller -Times 1 -Exactly -Scope Context -ParameterFilter {
                $ClassName -eq 'MSFT_ScheduledTask' -and $Namespace -eq 'Root/Microsoft/Windows/TaskScheduler'
            }
        }
    }

    Context 'when the query fails' {
        BeforeAll {
            Mock -CommandName Get-CimInstance -ModuleName BloatKiller -MockWith { throw 'Invalid class' }
        }

        It 'lets the error propagate' {
            { InModuleScope BloatKiller { Get-BkCimInstance -ClassName 'Win32_Nope' } } | Should -Throw '*Invalid class*'
        }
    }
}
