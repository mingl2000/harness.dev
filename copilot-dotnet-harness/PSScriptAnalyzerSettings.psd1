# PSScriptAnalyzer settings used by ./build.ps1 lint, the postToolUse hook and VS Code
# (powershell.scriptAnalysis.settingsPath). One file so the editor, the agent and CI agree.
@{
    # Information-level rules (comment help on every function, positional parameters) are noise here.
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # Build scripts and hooks print progress with Write-Information instead; keep the rule on.
    )
    Rules        = @{
        PSUseCompatibleSyntax      = @{
            Enable         = $true
            # Scripts target PowerShell 7.4+. Add '5.1' if a script must also run in Windows PowerShell.
            TargetVersions = @('7.4')
        }
        PSPlaceOpenBrace           = @{ Enable = $true; OnSameLine = $true; NewLineAfter = $true; IgnoreOneLineBlock = $true }
        # NewLineAfter: 'else', 'catch' and 'finally' start a new line after the closing brace.
        PSPlaceCloseBrace          = @{ Enable = $true; NewLineAfter = $true; IgnoreOneLineBlock = $true; NoEmptyLineBefore = $false }
        PSUseConsistentIndentation = @{ Enable = $true; IndentationSize = 4; Kind = 'space'; PipelineIndentation = 'IncreaseIndentationForFirstPipeline' }
        PSUseConsistentWhitespace  = @{
            Enable                                  = $true
            CheckOpenBrace                          = $true
            CheckOpenParen                          = $true
            CheckOperator                           = $true
            CheckSeparator                          = $true
            CheckPipe                               = $true
            CheckInnerBrace                         = $true
            CheckParameter                          = $false
            IgnoreAssignmentOperatorInsideHashTable = $true
        }
        PSAlignAssignmentStatement = @{ Enable = $true; CheckHashtable = $true }
        PSUseCorrectCasing         = @{ Enable = $true }
        PSAvoidUsingCmdletAliases  = @{ Enable = $true }
    }
}
