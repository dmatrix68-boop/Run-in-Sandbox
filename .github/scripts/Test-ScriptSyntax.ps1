<#
.SYNOPSIS
    Parses every PowerShell file of the repository and reports syntax errors.

.DESCRIPTION
    A syntax error in a script that the context menu starts hidden is invisible to the user -
    the launch simply does nothing. This check is the cheap safety net against that and runs
    on every push (see .github/workflows/powershell.yml).

    Can be run locally the same way the CI runs it:
        pwsh -NoProfile -File .github/scripts/Test-ScriptSyntax.ps1

.PARAMETER Path
    Folder to check, defaults to the repository root.
#>
[CmdletBinding()]
param (
    [string]$Path = (Join-Path $PSScriptRoot "..\..")
)

$ErrorActionPreference = "Stop"
$Root = (Resolve-Path -LiteralPath $Path).Path

$Files = Get-ChildItem -LiteralPath $Root -Recurse -File -Include *.ps1, *.psm1, *.psd1 |
    Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' } |
    Sort-Object FullName

if ($Files.Count -eq 0) {
    Write-Host "No PowerShell files found below $Root"
    exit 1
}

$Failed = 0
foreach ($File in $Files) {
    $Errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($File.FullName, [ref]$null, [ref]$Errors)

    if ($Errors) {
        $Failed++
        $Relative = $File.FullName.Substring($Root.Length).TrimStart('\', '/')
        foreach ($ParseError in $Errors) {
            $Line = $ParseError.Extent.StartLineNumber
            $Column = $ParseError.Extent.StartColumnNumber
            Write-Host "FAIL $Relative : line $Line, column $Column - $($ParseError.Message)"
            if ($env:GITHUB_ACTIONS -eq "true") {
                # Shows up as an annotation on the changed line in the pull request
                Write-Output "::error file=$Relative,line=$Line,col=$Column::$($ParseError.Message)"
            }
        }
    }
}

Write-Host ""
Write-Host "Files parsed: $($Files.Count), with syntax errors: $Failed"

if ($Failed -gt 0) {
    exit 1
}

exit 0
