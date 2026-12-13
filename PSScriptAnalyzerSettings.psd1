@{
    # Settings for PSScriptAnalyzer. Editors (e.g. the VS Code PowerShell extension) pick this
    # file up automatically, and the CI uses it as well - see .github/scripts/Invoke-Analyzer.ps1.
    #
    # Everything NOT excluded here is treated as a build failure. The excluded rules are the
    # ones that do not fit this project or that have too many known hits to enforce today; they
    # are still reported by the CI as a summary, so the list can be shortened over time.

    IncludeDefaultRules = $true

    ExcludeRules = @(
        # Deliberate design decisions of this project
        'PSAvoidUsingWriteHost'          # the installer talks to the user on the console
        'PSAvoidGlobalVars'              # the module split passes state via $Global: on purpose
        'PSUseShouldProcessForStateChangingFunctions'
        'PSUseSingularNouns'
        'PSUseApprovedVerbs'             # Ensure-7ZipCache is part of the public module surface
        'PSUseOutputTypeCorrectly'

        # False positives in this code base: the dialog functions use their parameters inside
        # Add_Click/Add_Closing script blocks, which the rule cannot see through
        'PSReviewUnusedParameter'

        # Known hits, not enforced (yet)
        'PSAvoidTrailingWhitespace'          # cosmetic only
        'PSProvideCommentHelp'               # most internal helpers have none
        'PSAvoidUsingEmptyCatchBlock'        # several places intentionally ignore failures
        'PSUseDeclaredVarsMoreThanAssignments' # leftovers of the module refactoring
        'PSAvoidUsingInvokeExpression'       # EXE_Install.ps1 runs a command built on the host
    )

    Rules = @{
        # The context menu starts Windows PowerShell 5.1, while contributors usually work in
        # PowerShell 7 - the scripts have to parse in both
        PSUseCompatibleSyntax = @{
            Enable         = $true
            TargetVersions = @('5.1', '7.4')
        }
    }
}
