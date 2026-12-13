# Runs inside Windows Sandbox. The host mounts tool folders read only before the logon command:
#   C:\Program Files\dotnet   - the host .NET installation (Modules/Runtime/WSB.psm1)
#   C:\HostTools\<name>       - every folder from <HostFolders> in Sandbox_Config.xml
#   whatever HostTools.json asks for - with its own PATH folders, environment variables and
#   an optional editor registration (the host validated the entries, see Get-HostTool)
# Those folders are not on PATH inside the sandbox, so nothing would find them. This script
# publishes them as machine wide environment variables; the orchestrator re-reads them before
# it runs the actual command, and Explorer is restarted afterwards, so both pick them up.
# Programs with a main executable (Notepad++ and every HostTools.json entry with "exe") also get
# a shortcut on the desktop, like the setup that wsb-generator embeds in its .wsb files. The
# setting <HostTool_Shortcuts> in Sandbox_Config.xml turns that off.

$ErrorActionPreference = "Continue"

$dotnetRoot = "C:\Program Files\dotnet"
$hostToolsRoot = "C:\HostTools"
$configFile = "C:\Run_in_Sandbox\Sandbox_Config.xml"

# Desktop shortcuts unless Sandbox_Config.xml says False - older configurations lack the setting
$createShortcuts = $true
if (Test-Path -LiteralPath $configFile) {
    try {
        $configValue = ([xml](Get-Content -LiteralPath $configFile -Raw -ErrorAction Stop)).Configuration.HostTool_Shortcuts
        if ("$configValue".Trim() -eq "False") {
            $createShortcuts = $false
        }
    } catch {
        Write-Warning "[Setup-HostTools] $configFile could not be read, creating desktop shortcuts: $($_.Exception.Message)"
    }
}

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

    # Written through the registry API and not through reg.exe/ftype: Windows PowerShell 5.1
    # passes arguments with embedded quotes ("C:\...\notepad++.exe" "%1") wrongly to native
    # programs, reg.exe then failed with "Invalid syntax" and ftype lost the quotes around %1
    $command = '"' + $EditorPath + '" "%1"'
    $classes = [Microsoft.Win32.Registry]::ClassesRoot
    try {
        # "Edit with <editor>" for every file type
        $key = $classes.CreateSubKey("*\shell\Edit with $EditorName")
        $key.SetValue("Icon", "$EditorPath,0")
        $key.CreateSubKey("command").SetValue("", $command)

        # "Open <editor>" on the background of a folder
        $key = $classes.CreateSubKey("Directory\Background\shell\$EditorName")
        $key.SetValue("", "Open $EditorName")
        $key.SetValue("Icon", "$EditorPath,0")
        $key.CreateSubKey("command").SetValue("", '"' + $EditorPath + '"')

        # Default program for .txt
        $classes.CreateSubKey(".txt").SetValue("", "txtfile")
        $classes.CreateSubKey("txtfile\shell\open\command").SetValue("", $command)
        $classes.CreateSubKey("txtfile\DefaultIcon").SetValue("", "$EditorPath,0")
    } catch {
        Write-Warning "[Setup-HostTools] $EditorName could not be registered as editor: $($_.Exception.Message)"
        return
    }
    Write-Host "[Setup-HostTools] $EditorName registered as editor for .txt."
}

# Puts a shortcut to a mapped program on the desktop of the sandbox user. The working directory
# is the folder of the program, as many tools expect their own files next to them
function New-DesktopShortcut {
    param (
        [Parameter(Mandatory = $true)] [string]$Name,
        [Parameter(Mandatory = $true)] [string]$TargetPath
    )

    if (-not $createShortcuts) { return }
    if (-not (Test-Path -LiteralPath $TargetPath -PathType Leaf)) {
        Write-Warning "[Setup-HostTools] $TargetPath not found, no desktop shortcut for $Name."
        return
    }

    # Characters that are not allowed in a file name
    $fileName = ($Name -replace '[\\/:*?"<>|]', '').Trim()
    if ( [string]::IsNullOrWhiteSpace($fileName) ) {
        $fileName = [System.IO.Path]::GetFileNameWithoutExtension($TargetPath)
    }

    try {
        $desktop = [System.Environment]::GetFolderPath("Desktop")
        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut((Join-Path $desktop "$fileName.lnk"))
        $shortcut.TargetPath = $TargetPath
        $shortcut.WorkingDirectory = Split-Path -Path $TargetPath -Parent
        $shortcut.IconLocation = "$TargetPath,0"
        $shortcut.Save()
        Write-Host "[Setup-HostTools] Desktop shortcut for $Name created."
    } catch {
        Write-Warning "[Setup-HostTools] Desktop shortcut for $Name failed: $($_.Exception.Message)"
    }
}

# Folders this script already set up on its own. A HostTools.json entry for the same folder -
# wsb-generator exports Notepad++ and .NET too - is skipped, otherwise Notepad++ was
# registered and got its desktop shortcut twice
$handledFolders = @()

# 0) Notepad++ from the host - 01-Copy-Notepad.ps1 already registered it as editor
$notepadPlusPlusPath = "C:\Program Files\Notepad++\notepad++.exe"
if (Test-Path -LiteralPath $notepadPlusPlusPath) {
    New-DesktopShortcut -Name "Notepad++" -TargetPath $notepadPlusPlusPath
    $handledFolders += Split-Path -Path $notepadPlusPlusPath -Parent
}

# 1) .NET from the host
if (Test-Path -LiteralPath "$dotnetRoot\dotnet.exe") {
    $handledFolders += $dotnetRoot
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
        # The { "version", "tools", "sandbox" } object or a bare array of tools. "tools": [] is
        # $null-like in PowerShell, so the property names decide - otherwise a file with only
        # sandbox settings would be taken for a single tool
        $isWrapper = ($null -ne $parsed) -and ($parsed -isnot [array]) -and
            (@($parsed.PSObject.Properties | ForEach-Object { $_.Name }) | Where-Object { $_ -in @("tools", "sandbox", "version") })
        $tools = if ($isWrapper) { @($parsed.tools | Where-Object { $null -ne $_ }) } else { @($parsed) }
    } catch {
        Write-Warning "[Setup-HostTools] $hostToolsFile could not be read: $($_.Exception.Message)"
        $tools = @()
    }

    foreach ($tool in $tools) {
        $sandboxPath = "$($tool.sandboxPath)".Trim().TrimEnd("\")
        $toolName = if ($tool.name) { "$($tool.name)" } else { Split-Path -Path $sandboxPath -Leaf }

        if ( [string]::IsNullOrWhiteSpace($sandboxPath) ) { continue }
        if ($handledFolders -contains $sandboxPath) {
            Write-Host "[Setup-HostTools] $toolName : $sandboxPath is already set up, skipping."
            continue
        }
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

        # "shortcut": false keeps an entry off the desktop, e.g. a compiler that only makes
        # sense on the command line
        if ("$($tool.exe)" -and "$($tool.shortcut)" -ne "False") {
            New-DesktopShortcut -Name $toolName -TargetPath (Join-Path $sandboxPath "$($tool.exe)")
        }

        Write-Host "[Setup-HostTools] $toolName ready$(if ($addedForTool.Count -gt 0) { ' (PATH: ' + ($addedForTool -join ', ') + ')' })."
    }
} else {
    Write-Host "[Setup-HostTools] No HostTools.json present."
}

exit 0
