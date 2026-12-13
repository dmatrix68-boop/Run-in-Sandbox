<#
.SYNOPSIS
    Runs PSScriptAnalyzer over the repository.

.DESCRIPTION
    Two tiers, so the check is useful from day one instead of drowning in style findings:

    * Blocking: every rule that PSScriptAnalyzerSettings.psd1 does not exclude. A finding here
      fails the build.
    * Reported only: the rules excluded in the settings file. They are printed as a grouped
      summary, so the backlog stays visible and the exclusion list can be shortened over time.

    Can be run locally the same way the CI runs it:
        pwsh -NoProfile -File .github/scripts/Invoke-Analyzer.ps1

.PARAMETER Path
    Folder to analyze, defaults to the repository root.
#>
[CmdletBinding()]
param (
    [string]$Path = (Join-Path $PSScriptRoot "..\..")
)

$ErrorActionPreference = "Stop"
$Root = (Resolve-Path -LiteralPath $Path).Path
$SettingsPath = Join-Path $Root "PSScriptAnalyzerSettings.psd1"

if (-not (Get-Module -ListAvailable -Name PSScriptAnalyzer)) {
    Write-Host "PSScriptAnalyzer is not installed. Install it with:"
    Write-Host "    Install-Module PSScriptAnalyzer -Scope CurrentUser"
    exit 1
}
Import-Module PSScriptAnalyzer

if (-not (Test-Path -LiteralPath $SettingsPath)) {
    Write-Host "Settings file not found: $SettingsPath"
    exit 1
}

$ExcludedRules = (Import-PowerShellDataFile -LiteralPath $SettingsPath).ExcludeRules

function Write-Finding {
    param (
        [Parameter(Mandatory = $true)] $Finding,
        [ValidateSet("error", "warning")] [string]$Level = "error"
    )

    $Relative = $Finding.ScriptPath
    if ($Relative -and $Relative.StartsWith($Root)) {
        $Relative = $Relative.Substring($Root.Length).TrimStart('\', '/')
    }

    Write-Host ("  {0}:{1}  [{2}] {3}" -f $Relative, $Finding.Line, $Finding.RuleName, $Finding.Message)
    if ($env:GITHUB_ACTIONS -eq "true") {
        Write-Output "::${Level} file=$Relative,line=$($Finding.Line)::[$($Finding.RuleName)] $($Finding.Message)"
    }
}

# --- Blocking tier: everything the settings file does not exclude -------------------------
$Blocking = @(Invoke-ScriptAnalyzer -Path $Root -Recurse -Settings $SettingsPath -ErrorAction SilentlyContinue)

if ($Blocking.Count -gt 0) {
    Write-Host "Findings that fail the build ($($Blocking.Count)):"
    $Blocking | Sort-Object ScriptPath, Line | ForEach-Object { Write-Finding -Finding $_ -Level "error" }
} else {
    Write-Host "No blocking findings."
}

# --- Reported tier: the excluded rules, as a summary --------------------------------------
if ($ExcludedRules) {
    # Passed as -Settings on purpose: PSScriptAnalyzer picks up PSScriptAnalyzerSettings.psd1
    # from the analyzed folder by itself, and its ExcludeRules would win over -IncludeRule
    $Reported = @(Invoke-ScriptAnalyzer -Path $Root -Recurse -Settings @{ IncludeRules = $ExcludedRules } -ErrorAction SilentlyContinue)
    Write-Host ""
    Write-Host "Not enforced, for information only ($($Reported.Count)):"
    $Reported | Group-Object RuleName | Sort-Object Count -Descending | ForEach-Object {
        Write-Host ("  {0,-42} {1}" -f $_.Name, $_.Count)
    }
}

Write-Host ""
if ($Blocking.Count -gt 0) {
    Write-Host "PSScriptAnalyzer: failed"
    exit 1
}

Write-Host "PSScriptAnalyzer: passed"
exit 0
