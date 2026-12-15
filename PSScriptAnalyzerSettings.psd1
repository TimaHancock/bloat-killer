#
# PSScriptAnalyzer (linter) settings for BloatKiller.
# Used by build\Invoke-Lint.ps1 and picked up automatically by the VS Code PowerShell extension.
#
@{
    # Keep all default rules, and add or configure the rules below on top of them.
    IncludeDefaultRules = $true

    Rules               = @{
        # Flag syntax that does not work on both Windows PowerShell 5.1 and PowerShell 7
        # (for example ??, ternary ?: and && / ||).
        PSUseCompatibleSyntax      = @{
            Enable         = $true
            TargetVersions = @('5.1', '7.0')
        }

        # Use full names (Where-Object, ForEach-Object), not aliases (?, %).
        PSAvoidUsingCmdletAliases  = @{
            Enable = $true
        }

        # Braces on the same line: "if ($x) {".
        PSPlaceOpenBrace           = @{
            Enable             = $true
            OnSameLine         = $true
            NewLineAfter       = $true
            IgnoreOneLineBlock = $true
        }

        PSPlaceCloseBrace          = @{
            Enable             = $true
            NewLineAfter       = $false
            IgnoreOneLineBlock = $true
            NoEmptyLineBefore  = $false
        }

        # 4-space indentation.
        PSUseConsistentIndentation = @{
            Enable              = $true
            IndentationSize     = 4
            Kind                = 'space'
            PipelineIndentation = 'IncreaseIndentationForFirstPipeline'
        }

        # One space around operators, after commas, inside braces, and so on.
        # Exception: '=' signs lined up in a hashtable are allowed, for readability.
        PSUseConsistentWhitespace  = @{
            Enable                                  = $true
            CheckOpenBrace                          = $true
            CheckOpenParen                          = $true
            CheckOperator                           = $true
            CheckSeparator                          = $true
            CheckInnerBrace                         = $true
            CheckPipe                               = $true
            CheckParameter                          = $false
            IgnoreAssignmentOperatorInsideHashTable = $true
        }
    }
}
