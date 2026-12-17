<#
    Tests for Get-BkLineage (no system access). Processes are made up.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    $script:Boot = New-Object -TypeName DateTime -ArgumentList 2026, 12, 1, 8, 0, 0
    function New-Proc {
        param([int] $Id, [int] $ParentId, [string] $Name, [object] $Minutes)
        $start = $null
        if ($null -ne $Minutes) { $start = $script:Boot.AddMinutes($Minutes) }
        [pscustomobject]@{ ProcessId = $Id; ParentProcessId = $ParentId; Name = $Name; Path = "C:\Fake\$Name"; CommandLine = "C:\Fake\$Name /fake"; StartTime = $start }
    }
    function Invoke-Lineage {
        param([int] $Id, [object[]] $List)
        InModuleScope BloatKiller -Parameters @{ I = $Id; L = @($List) } {
            param($I, $L)
            Get-BkLineage -ProcessId $I -Process $L
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'Get-BkLineage' {
    BeforeAll {
        $script:Tree = @(
            (New-Proc 4 0 'System' 0)
            (New-Proc 500 4 'fakeinit.exe' 1)
            (New-Proc 600 500 'fakeservices.exe' 2)
            (New-Proc 700 600 'fakehost.exe' 3)
            (New-Proc 800 700 'FakeUpdater.exe' 10)
            (New-Proc 900 800 'fakechild-b.exe' 11)
            (New-Proc 850 800 'fakechild-a.exe' 12)
            (New-Proc 950 800 'fakeolder.exe' 5)
        )
    }

    Context 'a full chain' {
        BeforeAll { $script:Result = Invoke-Lineage 800 $Tree }

        It 'lists the ancestors from the oldest down to the parent' {
            @($Result.Ancestors.Name) | Should -Be @('System', 'fakeinit.exe', 'fakeservices.exe', 'fakehost.exe')
            $Result.ParentMissing | Should -BeExactly $false
        }

        It 'lists the children started after it, by ID, leaving out an older process that reuses its ID as parent' {
            @($Result.Children.ProcessId) | Should -Be @(850, 900)
        }

        It 'describes each with ID, name, path, command line and start time' {
            $parent = $Result.Ancestors[-1]
            $parent.PSObject.TypeNames[0] | Should -Be 'BloatKiller.ProcessRef'
            $parent.PSObject.Properties.Name | Should -Be @('ProcessId', 'Name', 'Path', 'CommandLine', 'StartTime')
            $parent.ProcessId | Should -Be 700
            $parent.Path | Should -BeExactly 'C:\Fake\fakehost.exe'
            $parent.CommandLine | Should -BeExactly 'C:\Fake\fakehost.exe /fake'
            $parent.StartTime | Should -Be $Boot.AddMinutes(3)
        }

        It 'returns BloatKiller.Lineage with properties in the planned order' {
            $Result.PSObject.TypeNames[0] | Should -Be 'BloatKiller.Lineage'
            $Result.PSObject.Properties.Name | Should -Be @('Ancestors', 'ParentMissing', 'Children')
        }
    }

    It 'stops when the parent has exited' {
        $result = Invoke-Lineage 10 @((New-Proc 10 9999 'FakeOrphan.exe' 5))
        $result.Ancestors.Count | Should -Be 0
        $result.ParentMissing | Should -BeExactly $true
    }

    It 'stops at a process that started after the child: Windows reused the ID' {
        $list = @((New-Proc 20 30 'FakeChild.exe' 5), (New-Proc 30 4 'FakeLater.exe' 9), (New-Proc 4 0 'System' 0))
        $result = Invoke-Lineage 20 $list
        $result.Ancestors.Count | Should -Be 0
        $result.ParentMissing | Should -BeExactly $true
    }

    It 'trusts a link when the <Side> start time is unknown' -ForEach @(
        @{ Side = 'parent''s'; Child = 5; Parent = $null }
        @{ Side = 'child''s'; Child = $null; Parent = 9 }
    ) {
        $list = @((New-Proc 20 30 'FakeChild.exe' $Child), (New-Proc 30 0 'FakeParent.exe' $Parent))
        @((Invoke-Lineage 20 $list).Ancestors.Name) | Should -Be @('FakeParent.exe')
        @((Invoke-Lineage 30 $list).Children.Name) | Should -Be @('FakeChild.exe')
    }

    It 'stops at a loop without repeating' {
        $list = @((New-Proc 20 30 'FakeA.exe' $null), (New-Proc 30 20 'FakeB.exe' $null))
        $result = Invoke-Lineage 20 $list
        @($result.Ancestors.Name) | Should -Be @('FakeB.exe')
        $result.ParentMissing | Should -BeExactly $false
    }

    It 'treats a loop through a later process as a reused ID, not bad data' {
        # B (30) is A's child and got the ID of A's exited parent.
        $list = @((New-Proc 20 30 'FakeA.exe' 5), (New-Proc 30 20 'FakeB.exe' 9))
        $result = Invoke-Lineage 30 $list
        @($result.Ancestors.Name) | Should -Be @('FakeA.exe')
        $result.ParentMissing | Should -BeExactly $true
    }

    It 'does not let an unknown time in the middle pass a reused ID further up' {
        $list = @((New-Proc 20 30 'FakeChild.exe' 5), (New-Proc 30 40 'FakeMiddle.exe' $null), (New-Proc 40 0 'FakeLater.exe' 9))
        $result = Invoke-Lineage 20 $list
        @($result.Ancestors.Name) | Should -Be @('FakeMiddle.exe')
        $result.ParentMissing | Should -BeExactly $true
    }

    It 'returns nothing for a process not in the list' {
        Invoke-Lineage 12345 $Tree | Should -BeNullOrEmpty
    }
}
