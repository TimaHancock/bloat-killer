<#
    Tests for ConvertFrom-BkStartupTaskManifest (no system access: it parses
    the text it is given). Manifests are made-up files in tests\Fixtures\Manifests.
#>

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\..\src\BloatKiller\BloatKiller.psd1'
    Import-Module -Name $ManifestPath -Force -ErrorAction Stop

    $manifests = Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\Fixtures\Manifests'
    $script:Chat = Get-Content -LiteralPath (Join-Path $manifests 'FakeChat.xml') -Raw
    $script:Notes = Get-Content -LiteralPath (Join-Path $manifests 'FakeNotes.xml') -Raw

    function Invoke-Parse {
        param([string] $Manifest, [string] $TaskId, [string] $PackageName, [string] $PackageFullName)
        InModuleScope BloatKiller -Parameters @{ M = $Manifest; T = $TaskId; N = $PackageName; F = $PackageFullName } {
            param($M, $T, $N, $F)
            ConvertFrom-BkStartupTaskManifest -Manifest $M -TaskId $T -PackageName $N -PackageFullName $F
        }
    }
}

AfterAll {
    Remove-Module -Name BloatKiller -Force -ErrorAction SilentlyContinue
}

Describe 'ConvertFrom-BkStartupTaskManifest' {

    Context 'uap5 task with its own executable and a literal name' {
        BeforeAll {
            $script:Result = Invoke-Parse $Chat 'FakeChatStartup' 'Contoso.FakeChat' 'Contoso.FakeChat_1.2.3.0_x64__8fakepub01'
        }

        It 'takes the executable from the startup extension' {
            $Result.Executable | Should -Be 'bin\FakeChatTray.exe'
        }

        It 'lists the task name, the app name, then the package name, as display-name candidates' {
            $Result.DisplayNames | Should -Be @('Fake Chat', 'Fake Chat App', 'Fake Chat (package)')
        }

        It 'is not a sparse package' {
            $Result.UsesExternalLocation | Should -BeExactly $false
        }
    }

    Context 'second task in the same manifest, with no executable or name of its own' {
        BeforeAll {
            $script:Result = Invoke-Parse $Chat 'FakeChatUpdater' 'Contoso.FakeChat' 'Contoso.FakeChat_1.2.3.0_x64__8fakepub01'
        }

        It 'falls back to the application executable' {
            $Result.Executable | Should -Be 'FakeChat.exe'
        }

        It 'starts with the app name, then the package name' {
            $Result.DisplayNames | Should -Be @('Fake Chat App', 'Fake Chat (package)')
        }
    }

    Context 'desktop-namespace tasks with resource names' {
        It 'turns <Raw> into <Expected>' -ForEach @(
            @{ TaskId = 'NotesStartup'; Raw = 'ms-resource:/Strings/StartupName'; Expected = '@{Contoso.FakeNotes_4.5.0.0_x64__8fakepub01?ms-resource://Contoso.FakeNotes/Strings/StartupName}' }
            @{ TaskId = 'NotesSync'; Raw = 'ms-resource:Strings/SyncName'; Expected = '@{Contoso.FakeNotes_4.5.0.0_x64__8fakepub01?ms-resource://Contoso.FakeNotes/Strings/SyncName}' }
            @{ TaskId = 'NotesTriple'; Raw = 'ms-resource:///Strings/Triple'; Expected = '@{Contoso.FakeNotes_4.5.0.0_x64__8fakepub01?ms-resource://Contoso.FakeNotes/Strings/Triple}' }
            @{ TaskId = 'NotesFull'; Raw = 'ms-resource://Contoso.FakeNotesRes/Strings/Full'; Expected = '@{Contoso.FakeNotes_4.5.0.0_x64__8fakepub01?ms-resource://Contoso.FakeNotesRes/Strings/Full}' }
        ) {
            $result = Invoke-Parse $Notes $TaskId 'Contoso.FakeNotes' 'Contoso.FakeNotes_4.5.0.0_x64__8fakepub01'
            $result.DisplayNames[0] | Should -Be $Expected
        }

        It 'builds a bare resource name under Resources, for the package display name' {
            $result = Invoke-Parse $Notes 'NotesStartup' 'Contoso.FakeNotes' 'Contoso.FakeNotes_4.5.0.0_x64__8fakepub01'
            $result.DisplayNames[1] | Should -Be '@{Contoso.FakeNotes_4.5.0.0_x64__8fakepub01?ms-resource://Contoso.FakeNotes/Resources/AppName}'
        }

        It 'normalises forward slashes in the application executable' {
            (Invoke-Parse $Notes 'NotesStartup' 'Contoso.FakeNotes' 'Contoso.FakeNotes_4.5.0.0_x64__8fakepub01').Executable | Should -Be 'app\FakeNotes.exe'
        }
    }

    Context 'sparse package (external location)' {
        It 'says so, so the caller does not join the path to the package folder' {
            $sparse = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\..\..\Fixtures\Manifests\FakeSparse.xml') -Raw
            (Invoke-Parse $sparse 'FakeChatStartup' 'Contoso.FakeChat' 'Contoso.FakeChat_1.2.3.0_x64__8fakepub01').UsesExternalLocation | Should -BeExactly $true
        }
    }

    Context 'task not declared' {
        It 'returns nothing' {
            Invoke-Parse $Chat 'NoSuchTask' 'Contoso.FakeChat' 'Contoso.FakeChat_1.2.3.0_x64__8fakepub01' | Should -BeNullOrEmpty
        }
    }

    Context 'text that is not a usable manifest' {
        It 'throws for <Case>' -ForEach @(
            @{ Case = 'broken XML'; Text = '<Package><Applications>' }
            @{ Case = 'a DOCTYPE (external entities are never resolved)'; Text = '<?xml version="1.0"?><!DOCTYPE Package [<!ENTITY x SYSTEM "file:///C:/Windows/win.ini">]><Package>&x;</Package>' }
        ) {
            { Invoke-Parse $Text 'Any' 'Contoso.Fake' 'Contoso.Fake_1.0.0.0_x64__8fakepub01' } | Should -Throw
        }
    }
}
