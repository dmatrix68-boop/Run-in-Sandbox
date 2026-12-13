# Runs inside Windows Sandbox. The host mounts tool folders read only before the logon command:
#   C:\Program Files\dotnet   - the host .NET installation (Modules/Runtime/WSB.psm1)
#   C:\HostTools\<name>       - every folder from <HostFolders> in Sandbox_Config.xml
# Those folders are not on PATH inside the sandbox, so nothing would find them. This script
# publishes them as machine wide environment variables; the orchestrator re-reads them before
# it runs the actual command, and Explorer is restarted afterwards, so both pick them up.

$ErrorActionPreference = "Continue"

$dotnetRoot = "C:\Program Files\dotnet"
$hostToolsRoot = "C:\HostTools"

# Reads the machine PATH, appends the given folders and writes it back
function Add-ToMachinePath {
    param (
        # Not mandatory and explicitly allowing empty entries: a mandatory [string[]] would
        # reject the whole call over a single empty element, before the check below runs
        [AllowEmptyString()]
        [string[]]$Folders = @()
    )

    $machinePath = [System.Environment]::GetEnvironmentVariable("Path", "Machine")
    $entries = @($machinePath -split ";" | Where-Object { $_ })

    $added = @()
    foreach ($Folder in $Folders) {
        if ( [string]::IsNullOrWhiteSpace($Folder) ) { continue }
        $Folder = $Folder.TrimEnd("\")
        if (-not (Test-Path -LiteralPath $Folder)) { continue }
        if ($entries -contains $Folder) { continue }
        $entries += $Folder
        $added += $Folder
    }

    if ($added.Count -eq 0) {
        return $added
    }

    $newPath = ($entries -join ";")
    [System.Environment]::SetEnvironmentVariable("Path", $newPath, "Machine")
    # Also for this process, so later startup scripts already see the tools
    $env:Path = $newPath
    return $added
}

# 1) .NET from the host
if (Test-Path -LiteralPath "$dotnetRoot\dotnet.exe") {
    # "Set the DOTNET_ROOT environment variable to the extracted folder's location"
    # and "Ensure DOTNET_ROOT is in PATH" - documented requirements for a .NET installation
    # that was not put in place by its installer
    [System.Environment]::SetEnvironmentVariable("DOTNET_ROOT", $dotnetRoot, "Machine")
    $env:DOTNET_ROOT = $dotnetRoot

    # The sandbox is thrown away anyway, no need for telemetry or the first run banner
    [System.Environment]::SetEnvironmentVariable("DOTNET_CLI_TELEMETRY_OPTOUT", "1", "Machine")
    [System.Environment]::SetEnvironmentVariable("DOTNET_NOLOGO", "1", "Machine")

    $null = Add-ToMachinePath -Folders @($dotnetRoot, "$dotnetRoot\tools")

    $dotnetVersion = & "$dotnetRoot\dotnet.exe" --version 2>$null
    if ($LASTEXITCODE -eq 0 -and $dotnetVersion) {
        Write-Host "[Setup-HostTools] .NET SDK $dotnetVersion from the host is ready."
    } else {
        # A runtime-only installation has no SDK, "dotnet --version" fails there
        Write-Host "[Setup-HostTools] .NET from the host is mapped (no SDK, runtime only)."
    }
} else {
    Write-Host "[Setup-HostTools] No .NET mapped by the host."
}

# 2) Extra tool folders from the configuration
if (Test-Path -LiteralPath $hostToolsRoot) {
    $toolFolders = @()
    foreach ($Tool in (Get-ChildItem -LiteralPath $hostToolsRoot -Directory -ErrorAction SilentlyContinue)) {
        $toolFolders += $Tool.FullName
        # Tools that keep their executables in a subfolder, e.g. Git in cmd\ and bin\
        foreach ($SubFolder in @("bin", "cmd")) {
            $Candidate = Join-Path $Tool.FullName $SubFolder
            if (Test-Path -LiteralPath $Candidate) {
                $toolFolders += $Candidate
            }
        }
    }

    $added = Add-ToMachinePath -Folders $toolFolders
    if ($added.Count -gt 0) {
        Write-Host "[Setup-HostTools] Added to PATH: $($added -join ', ')"
    }
} else {
    Write-Host "[Setup-HostTools] No additional host tools mapped."
}

exit 0
