# Runs inside Windows Sandbox. The host mounts tool folders read only before the logon command:
#   C:\Program Files\dotnet   - the host .NET installation (Modules/Runtime/WSB.psm1)
#   C:\HostTools\<name>       - every folder from <HostFolders> in Sandbox_Config.xml
#   whatever HostTools.json asks for - with its own PATH folders, environment variables and
#   an optional editor registration (the host validated the entries, see Get-HostTool)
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

# Sets a variable for the machine and for this process
function Set-MachineEnvironment {
    param (
        [Parameter(Mandatory = $true)] [string]$Name,
        [string]$Value = ""
    )

    [System.Environment]::SetEnvironmentVariable($Name, $Value, "Machine")
    [System.Environment]::SetEnvironmentVariable($Name, $Value, "Process")
}

# Registers an executable as the editor for .txt and as "Edit with <name>" in the context menu.
# Same registration 01-Copy-Notepad.ps1 does for Notepad++, which runs before this script - a
# second call for the same program is harmless, the last one wins for .txt
function Register-HostEditor {
    param (
        [Parameter(Mandatory = $true)] [string]$EditorPath,
        [Parameter(Mandatory = $true)] [string]$EditorName
    )

    if (-not (Test-Path -LiteralPath $EditorPath)) {
        Write-Warning "[Setup-HostTools] $EditorName not found at $EditorPath, not registering it as editor."
        return
    }

    reg add "HKEY_CLASSES_ROOT\*\shell\Edit with $EditorName" /f | Out-Null
    reg add "HKEY_CLASSES_ROOT\*\shell\Edit with $EditorName" /v "Icon" /t REG_SZ /d "$EditorPath,0" /f | Out-Null
    reg add "HKEY_CLASSES_ROOT\*\shell\Edit with $EditorName\command" /ve /d "`"$EditorPath`" `"%1`"" /f | Out-Null

    cmd /c assoc .txt=txtfile | Out-Null
    If ( -not (Test-Path 'HKLM:\SOFTWARE\Classes\txtfile\shell\open\command') ) {
        New-Item -Path 'HKLM:\SOFTWARE\Classes\txtfile\shell\open\command' -Force | Out-Null
    }
    cmd /c ftype txtfile=`"$EditorPath`" "%1" | Out-Null
    Write-Host "[Setup-HostTools] $EditorName registered as editor for .txt."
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

# 3) Tools from HostTools.json - the host already dropped unusable entries
$hostToolsFile = "C:\Run_in_Sandbox\HostTools.json"
if (Test-Path -LiteralPath $hostToolsFile) {
    try {
        $parsed = Get-Content -LiteralPath $hostToolsFile -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        $tools = if ($null -ne $parsed.tools) { @($parsed.tools) } else { @($parsed) }
    } catch {
        Write-Warning "[Setup-HostTools] $hostToolsFile could not be read: $($_.Exception.Message)"
        $tools = @()
    }

    foreach ($tool in $tools) {
        $sandboxPath = "$($tool.sandboxPath)".Trim().TrimEnd("\")
        $toolName = if ($tool.name) { "$($tool.name)" } else { Split-Path -Path $sandboxPath -Leaf }

        if ( [string]::IsNullOrWhiteSpace($sandboxPath) ) { continue }
        if (-not (Test-Path -LiteralPath $sandboxPath)) {
            Write-Warning "[Setup-HostTools] $toolName : $sandboxPath was not mapped, skipping."
            continue
        }

        # {SB} stands for the folder inside the sandbox, e.g. "JAVA_HOME": "{SB}"
        if ($tool.env) {
            foreach ($entry in $tool.env.PSObject.Properties) {
                Set-MachineEnvironment -Name $entry.Name -Value ("$($entry.Value)" -replace [regex]::Escape("{SB}"), $sandboxPath)
            }
        }

        # An empty entry means the folder itself
        $pathFolders = @()
        foreach ($dir in @($tool.pathDirs)) {
            if ( [string]::IsNullOrWhiteSpace($dir) ) { $pathFolders += $sandboxPath }
            else { $pathFolders += (Join-Path $sandboxPath $dir) }
        }
        $addedForTool = Add-ToMachinePath -Folders $pathFolders

        if ("$($tool.register)" -eq "editor" -and "$($tool.exe)") {
            Register-HostEditor -EditorPath (Join-Path $sandboxPath "$($tool.exe)") -EditorName $toolName
        }

        Write-Host "[Setup-HostTools] $toolName ready$(if ($addedForTool.Count -gt 0) { ' (PATH: ' + ($addedForTool -join ', ') + ')' })."
    }
} else {
    Write-Host "[Setup-HostTools] No HostTools.json present."
}

exit 0
