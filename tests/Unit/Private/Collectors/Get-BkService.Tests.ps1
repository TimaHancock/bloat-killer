<#
    Tests for the Get-BkService collector.

    Nothing here reads real services or the real registry:
      Get-BkCimInstance -> made-up services from tests\Fixtures\Win32_Service.json
      Get-BkRegistryKey -> made-up keys from tests\Fixtures\ServiceRegistry.json
                           (FakeLockedSvc throws access denied; FakeGhostSvc has no key)
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    $fixtures = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Fixtures'
    $script:Services = @(Get-Content -Path (Join-Path $fixtures 'Win32_Service.json') -Raw | ConvertFrom-Json | ForEach-Object { $_ })

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Shared\ConvertFrom-BkRegistryFixture.ps1')
    $script:RegistryByPath = ConvertFrom-BkRegistryFixture -Path (Join-Path $fixtures 'ServiceRegistry.json')

    function Invoke-Collector {
        InModuleScope BloatKiller { Get-BkService }
    }

    function Get-ByName {
        param([string] $Name)
        $script:Result | Where-Object { $_.Name -eq $Name }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkService' {

    BeforeAll {
        $env:BK_TEST_ROOT = 'C:\FakeRoot'
        Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith { $script:Services }
        Mock -CommandName Get-BkRegistryKey -ModuleName BloatKiller -MockWith {
            if ($Path -like '*\FakeLockedSvc*') {
                throw [System.UnauthorizedAccessException]::new('Access is denied.')
            }
            $script:RegistryByPath[$Path]
        }
        Mock -CommandName Write-Verbose -ModuleName BloatKiller
    }

    AfterAll {
        Remove-Item -Path Env:\BK_TEST_ROOT -ErrorAction SilentlyContinue
    }

    Context 'shared service whose main key is unreadable' {
        BeforeAll {
            Mock -CommandName Get-BkRegistryKey -ModuleName BloatKiller -MockWith {
                if ($Path -like '*\FakeSharedSvc') {
                    throw [System.UnauthorizedAccessException]::new('Access is denied.')
                }
                $script:RegistryByPath[$Path]
            }
            $script:Result = @(Invoke-Collector)
        }

        It 'still reads its Parameters key for the ServiceDll' {
            (Get-ByName 'FakeSharedSvc').ServiceDll | Should -Be 'C:\FakeRoot\System32\fakeshared.dll'
        }
    }

    Context 'full snapshot' {
        BeforeAll {
            $script:Result = @(Invoke-Collector)
        }

        It 'returns one object per service' {
            $Result.Count | Should -Be 14
        }

        It 'maps identity, state and account' {
            $svc = Get-ByName 'FakeVendorUpdateSvc'
            $svc.DisplayName | Should -Be 'FakeVendor Update Service'
            $svc.Description | Should -Be 'Keeps FakeVendor software up to date.'
            $svc.State | Should -Be 'Running'
            $svc.Account | Should -Be 'LocalSystem'
            $svc.ProcessId | Should -Be 2140
            $svc.CanStop | Should -BeTrue
        }

        It 'splits a quoted binary path' {
            $svc = Get-ByName 'FakeVendorUpdateSvc'
            $svc.BinaryPath | Should -Be '"C:\Program Files\FakeVendor\FakeVendorUpdateSvc.exe" -run'
            $svc.ExecutablePath | Should -Be 'C:\Program Files\FakeVendor\FakeVendorUpdateSvc.exe'
            $svc.Arguments | Should -Be '-run'
        }

        It 'splits an unquoted binary path with spaces' {
            (Get-ByName 'FakeToolsSvc').ExecutablePath | Should -Be 'C:\Program Files\Fake Tools\FakeSvc.exe'
        }

        It 'reports Automatic + DelayedAutostart as AutomaticDelayed' {
            (Get-ByName 'FakeVendorUpdateSvc').StartType | Should -Be 'AutomaticDelayed'
        }

        It 'reports plain Automatic' {
            (Get-ByName 'FakeBaseSvc').StartType | Should -Be 'Automatic'
        }

        It 'keeps Manual when DelayedAutostart is set on a Manual service' {
            (Get-ByName 'FakeSharedSvc').StartType | Should -Be 'Manual'
        }

        It 'keeps Disabled when DelayedAutostart is set on a Disabled service' {
            (Get-ByName 'FakeTelemetrySvc').StartType | Should -Be 'Disabled'
        }

        It 'detects trigger start from the TriggerInfo subkey' {
            (Get-ByName 'FakeSharedSvc').HasTriggers | Should -BeTrue
            (Get-ByName 'FakeVendorUpdateSvc').HasTriggers | Should -BeFalse
        }

        It 'identifies a shared svchost service and its group' {
            $svc = Get-ByName 'FakeSharedSvc'
            $svc.IsSharedProcess | Should -BeTrue
            $svc.SvchostGroup | Should -Be 'netsvcs'
        }

        It 'reads ServiceDll from Parameters and normalises its path' {
            (Get-ByName 'FakeSharedSvc').ServiceDll | Should -Be 'C:\FakeRoot\System32\fakeshared.dll'
        }

        It 'falls back to ServiceDll on the service key itself, keeping spaces in the path' {
            (Get-ByName 'FakeLegacySharedSvc').ServiceDll | Should -Be 'C:\Program Files\Fake Vendor\fake legacy.dll'
        }

        It 'leaves svchost fields empty for an own-process service' {
            $svc = Get-ByName 'FakeVendorUpdateSvc'
            $svc.IsSharedProcess | Should -BeFalse
            $svc.SvchostGroup | Should -BeNullOrEmpty
            $svc.ServiceDll | Should -BeNullOrEmpty
        }

        It 'reads RequiredServices, drops blank entries, adds members of required load-order groups, and drops repeats whatever their case' {
            (Get-ByName 'FakeVendorUpdateSvc').RequiredServices | Should -Be @('FakeBaseSvc', 'FakeNetProviderSvc')
        }

        It 'lists a group member''s dependents once (named directly and through DependOnGroup)' {
            (Get-ByName 'FakeNetProviderSvc').DependentServices | Should -Be @('FakeVendorUpdateSvc')
        }

        It 'works out DependentServices as the reverse of RequiredServices' {
            (Get-ByName 'FakeBaseSvc').DependentServices | Should -Be @('FakeVendorUpdateSvc')
            (Get-ByName 'FakeVendorUpdateSvc').DependentServices | Should -BeNullOrEmpty
        }

        It 'reports a stopped service with no process ID' {
            (Get-ByName 'FakeLegacySharedSvc').ProcessId | Should -BeNullOrEmpty
        }

        It 'flags a per-user instance (registry Type has the instance bit)' {
            (Get-ByName 'FakeUserSvc_3f2a1').IsPerUserService | Should -BeTrue
        }

        It 'does not flag the per-user template (template bit only)' {
            (Get-ByName 'FakeUserSvc').IsPerUserService | Should -BeFalse
        }

        It 'does not flag a hex-suffixed name whose registry Type has no instance bit' {
            (Get-ByName 'FakeOrphan_1a').IsPerUserService | Should -BeFalse
        }

        It 'still lists a service whose registry key cannot be read' {
            $svc = Get-ByName 'FakeLockedSvc'
            $svc | Should -Not -BeNullOrEmpty
            $svc.StartType | Should -Be 'Automatic'
            $svc.RequiredServices | Should -BeNullOrEmpty
            $svc.HasTriggers | Should -BeFalse
        }

        It 'reports the unreadable key through Write-Verbose' {
            Should -Invoke -CommandName Write-Verbose -ModuleName BloatKiller -Times 1 -Exactly -Scope Context -ParameterFilter {
                $Message -like "*\FakeLockedSvc'*Access is denied*"
            }
        }

        It 'still lists a service with no registry key' {
            $svc = Get-ByName 'FakeGhostSvc'
            $svc | Should -Not -BeNullOrEmpty
            $svc.StartType | Should -Be 'Manual'
        }

        It 'handles a PathName of empty quotes without inheriting the previous service''s values' {
            $svc = Get-ByName 'FakeEmptyQuotesSvc'
            $svc.ExecutablePath | Should -BeNullOrEmpty
            $svc.IsSharedProcess | Should -BeFalse
            $svc.SvchostGroup | Should -BeNullOrEmpty
            $svc.ServiceDll | Should -BeNullOrEmpty
        }

        It 'handles an empty binary path and account' {
            $svc = Get-ByName 'FakeNoPathSvc'
            $svc.BinaryPath | Should -BeNullOrEmpty
            $svc.ExecutablePath | Should -BeNullOrEmpty
            $svc.Arguments | Should -BeNullOrEmpty
            $svc.Account | Should -BeNullOrEmpty
        }

        It 'queries Win32_Service once, asking only for the properties it uses' {
            Should -Invoke -CommandName Get-BkCimInstance -ModuleName BloatKiller -Times 1 -Exactly -Scope Context -ParameterFilter {
                $ClassName -eq 'Win32_Service' -and
                ($Property -join ',') -eq 'Name,DisplayName,Description,State,StartMode,PathName,ProcessId,StartName,AcceptStop'
            }
        }

        It 'reads the registry only under the Services key' {
            Should -Invoke -CommandName Get-BkRegistryKey -ModuleName BloatKiller -Times 0 -Exactly -Scope Context -ParameterFilter {
                $Path -notlike 'HKLM:\SYSTEM\CurrentControlSet\Services\*'
            }
        }

        It 'reads a Parameters key only for the 4 svchost services' {
            Should -Invoke -CommandName Get-BkRegistryKey -ModuleName BloatKiller -Times 4 -Exactly -Scope Context -ParameterFilter {
                $Path -like '*\Parameters'
            }
        }

        It 'tags every object as BloatKiller.Service' {
            $Result | ForEach-Object { $_.PSObject.TypeNames[0] | Should -Be 'BloatKiller.Service' }
        }

        It 'has exactly the documented properties, in order' {
            (Get-ByName 'FakeBaseSvc').PSObject.Properties.Name | Should -Be @(
                'Name', 'DisplayName', 'Description', 'State', 'StartType', 'HasTriggers', 'Account',
                'ProcessId', 'BinaryPath', 'ExecutablePath', 'Arguments', 'IsSharedProcess',
                'SvchostGroup', 'ServiceDll', 'IsPerUserService', 'CanStop',
                'RequiredServices', 'DependentServices'
            )
        }
    }

    Context 'Boot and System start modes' {
        BeforeAll {
            Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith {
                [pscustomobject]@{ Name = 'FakeBootSvc'; StartMode = 'Boot'; PathName = $null; ProcessId = 0; AcceptStop = $false; DisplayName = $null; Description = $null; State = 'Running'; StartName = $null }
                [pscustomobject]@{ Name = 'FakeSystemSvc'; StartMode = 'System'; PathName = $null; ProcessId = 0; AcceptStop = $false; DisplayName = $null; Description = $null; State = 'Running'; StartName = $null }
            }
            $script:Result = @(Invoke-Collector)
        }

        It 'maps Boot and System through unchanged' {
            (Get-ByName 'FakeBootSvc').StartType | Should -Be 'Boot'
            (Get-ByName 'FakeSystemSvc').StartType | Should -Be 'System'
        }
    }

    Context 'when the CIM query fails' {
        BeforeAll {
            Mock -CommandName Get-BkCimInstance -ModuleName BloatKiller -MockWith { throw 'Access is denied.' }
        }

        It 'throws a clear error' {
            { Invoke-Collector } | Should -Throw -ExpectedMessage '*Could not query Win32_Service: Access is denied.*'
        }
    }
}
