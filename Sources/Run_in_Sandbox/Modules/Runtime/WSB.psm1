<#
.SYNOPSIS
    Windows Sandbox (WSB) management module for Run-in-Sandbox

.DESCRIPTION
    This module provides Windows Sandbox functionality for the Run-in-Sandbox application.
    It handles creation, configuration, and management of Windows Sandbox environments.
#>

function New-WSB {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param (
        [String]$Command_to_Run,
        
        [Array]$AdditionalMappedFolders = @(),
        
        [string]$FileName = "Sandbox",
        
        [string]$DirectoryName = "",
        
        [string]$ScriptPath = "",
        
        [string]$Type = ""
    )
    
    $Run_in_Sandbox_Folder = "$env:ProgramData\Run_in_Sandbox"
    $xml = "$Run_in_Sandbox_Folder\Sandbox_Config.xml"
    $my_xml = [xml](Get-Content $xml)
    $Sandbox_VGpu = $my_xml.Configuration.VGpu
    $Sandbox_Networking = $my_xml.Configuration.Networking
    $Sandbox_ReadOnlyAccess = $my_xml.Configuration.ReadOnlyAccess
    $Sandbox_WSB_Location = $my_xml.Configuration.WSB_Location
    $Sandbox_AudioInput = $my_xml.Configuration.AudioInput
    $Sandbox_VideoInput = $my_xml.Configuration.VideoInput
    $Sandbox_ProtectedClient = $my_xml.Configuration.ProtectedClient
    $Sandbox_PrinterRedirection = $my_xml.Configuration.PrinterRedirection
    $Sandbox_ClipboardRedirection = $my_xml.Configuration.ClipboardRedirection
    $Sandbox_MemoryInMB = $my_xml.Configuration.MemoryInMB
    # Semicolon separated list of extra host folders, see Sandbox_Config.xml
    $Configured_HostFolders = $my_xml.Configuration.HostFolders

    # Sandbox settings handed over in HostTools.json (e.g. by wsb-generator) replace those of
    # Sandbox_Config.xml for as long as the file carries them. A setting the file leaves out
    # keeps the value of Sandbox_Config.xml
    $SandboxDefault = Get-SandboxDefault
    if ($SandboxDefault.Contains("VGpu")) { $Sandbox_VGpu = $SandboxDefault.VGpu }
    if ($SandboxDefault.Contains("Networking")) { $Sandbox_Networking = $SandboxDefault.Networking }
    if ($SandboxDefault.Contains("AudioInput")) { $Sandbox_AudioInput = $SandboxDefault.AudioInput }
    if ($SandboxDefault.Contains("VideoInput")) { $Sandbox_VideoInput = $SandboxDefault.VideoInput }
    if ($SandboxDefault.Contains("ProtectedClient")) { $Sandbox_ProtectedClient = $SandboxDefault.ProtectedClient }
    if ($SandboxDefault.Contains("PrinterRedirection")) { $Sandbox_PrinterRedirection = $SandboxDefault.PrinterRedirection }
    if ($SandboxDefault.Contains("ClipboardRedirection")) { $Sandbox_ClipboardRedirection = $SandboxDefault.ClipboardRedirection }
    if ($SandboxDefault.Contains("MemoryInMB")) { $Sandbox_MemoryInMB = $SandboxDefault.MemoryInMB }
    if ($SandboxDefault.Contains("MappedFolders")) { $AdditionalMappedFolders += $SandboxDefault.MappedFolders }
    
    # Give the sandbox an editor. Notepad++ from the host is preferred and only mounted
    # read only, like the host installation of 7-Zip (01-Copy-Notepad.ps1 registers it).
    # Only without Notepad++ the classic Notepad is staged. Both are optional and must not
    # prevent the sandbox from starting
    $NotepadPlusPlus_Path = Find-HostNotepadPlusPlus
    if ($NotepadPlusPlus_Path) {
        $AdditionalMappedFolders += @{
            HostFolder = Split-Path $NotepadPlusPlus_Path -Parent
            SandboxFolder = "C:\Program Files\Notepad++"
            ReadOnly = "true"
        }
        Write-LogMessage -Message_Type "INFO" -Message "Using the Notepad++ installation of the host: $NotepadPlusPlus_Path"
    } else {
        try {
            Add-NotepadToSandbox -EnforceEnUsFallback
        } catch {
            Write-LogMessage -Message_Type "WARNING" -Message "No Notepad++ found and Notepad could not be prepared either: $($_.Exception.Message)"
        }
    }

    # .NET from the host. The dotnet root carries everything it needs and resolves its
    # runtimes relative to its own folder, so mounting it read only is enough -
    # 05-Setup-HostTools.ps1 then sets DOTNET_ROOT and PATH inside the sandbox.
    # .NET Framework 4.x is part of Windows itself and cannot (and need not) be mapped
    $DotNet_Root = Find-HostDotNet
    if ($DotNet_Root) {
        $AdditionalMappedFolders += @{
            HostFolder = $DotNet_Root
            SandboxFolder = "C:\Program Files\dotnet"
            ReadOnly = "true"
        }
        Write-LogMessage -Message_Type "INFO" -Message "Using the .NET installation of the host: $DotNet_Root"
    }

    # Extra host folders from the configuration. They are mounted below C:\HostTools so
    # that folders from any drive end up at a path that exists in the sandbox
    foreach ($Configured_HostFolder in ($Configured_HostFolders -split ";")) {
        $Configured_HostFolder = $Configured_HostFolder.Trim().TrimEnd("\")
        if ( [string]::IsNullOrEmpty($Configured_HostFolder) ) {
            continue
        }
        $AdditionalMappedFolders += @{
            HostFolder = $Configured_HostFolder
            SandboxFolder = "C:\HostTools\" + (Split-Path -Path $Configured_HostFolder -Leaf)
            ReadOnly = "true"
        }
    }

    # Tools from HostTools.json. Unlike <HostFolders> every entry brings its own sandbox path,
    # PATH folders, environment variables and an optional editor registration -
    # 05-Setup-HostTools.ps1 applies those inside the sandbox
    foreach ($HostTool in (Get-HostTool)) {
        $AdditionalMappedFolders += @{
            HostFolder = $HostTool.hostPath
            SandboxFolder = $HostTool.sandboxPath
            ReadOnly = "true"
        }
    }
    
    if ($Sandbox_WSB_Location -eq "Default") {
        $Sandbox_File_Path = "$env:temp\$FileName.wsb"
    } else {
        $Sandbox_File_Path = "$Sandbox_WSB_Location\$FileName.wsb"
    }

    if (Test-Path $Sandbox_File_Path) {
        Remove-Item $Sandbox_File_Path
    }
    
    New-Item $Sandbox_File_Path -type file -Force | Out-Null
    Add-Content -LiteralPath $Sandbox_File_Path -Value "<Configuration>"
    Add-Content -LiteralPath $Sandbox_File_Path -Value "    <VGpu>$Sandbox_VGpu</VGpu>"
    Add-Content -LiteralPath $Sandbox_File_Path -Value "    <Networking>$Sandbox_Networking</Networking>"
    Add-Content -LiteralPath $Sandbox_File_Path -Value "    <AudioInput>$Sandbox_AudioInput</AudioInput>"
    Add-Content -LiteralPath $Sandbox_File_Path -Value "    <VideoInput>$Sandbox_VideoInput</VideoInput>"
    Add-Content -LiteralPath $Sandbox_File_Path -Value "    <ProtectedClient>$Sandbox_ProtectedClient</ProtectedClient>"
    Add-Content -LiteralPath $Sandbox_File_Path -Value "    <PrinterRedirection>$Sandbox_PrinterRedirection</PrinterRedirection>"
    Add-Content -LiteralPath $Sandbox_File_Path -Value "    <ClipboardRedirection>$Sandbox_ClipboardRedirection</ClipboardRedirection>"
    if ( -not [string]::IsNullOrEmpty($Sandbox_MemoryInMB) ) {
        Add-Content -LiteralPath $Sandbox_File_Path -Value "    <MemoryInMB>$Sandbox_MemoryInMB</MemoryInMB>"
    }

    # Every sandbox folder may only be used once, a duplicate would break the start
    $UsedSandboxFolders = @("C:\Run_in_Sandbox")

    Add-Content $Sandbox_File_Path "    <MappedFolders>"
    Add-Content -LiteralPath $Sandbox_File_Path -Value "        <MappedFolder>"
    Add-Content -LiteralPath $Sandbox_File_Path -Value "            <HostFolder>C:\ProgramData\Run_in_Sandbox</HostFolder>"
    Add-Content -LiteralPath $Sandbox_File_Path -Value "            <SandboxFolder>C:\Run_in_Sandbox</SandboxFolder>"
    Add-Content -LiteralPath $Sandbox_File_Path -Value "            <ReadOnly>$Sandbox_ReadOnlyAccess</ReadOnly>"
    Add-Content -LiteralPath $Sandbox_File_Path -Value "        </MappedFolder>"

    if ($Type -eq "SDBApp" -and $ScriptPath) {
        $SDB_Full_Path = $ScriptPath
        # AppBundle_Install.ps1 reads the bundle as "App_Bundle.sdbapp", whatever the
        # file the user picked is called
        Copy-Item $ScriptPath "$Run_in_Sandbox_Folder\App_Bundle.sdbapp" -Force
        $Get_Apps_to_install = [xml](Get-Content $SDB_Full_Path)
        $Apps_to_install_path = $Get_Apps_to_install.Applications.Application.Path | Select-Object -Unique

        ForEach ($App_Path in $Apps_to_install_path) {
            Get-ChildItem -LiteralPath $App_Path -Recurse | Unblock-File
            Add-Content -LiteralPath $Sandbox_File_Path -Value "        <MappedFolder>"
            Add-Content -LiteralPath $Sandbox_File_Path -Value "            <HostFolder>$App_Path</HostFolder>"
            # AppBundle_Install.ps1 expects each app under C:\SBDApp\<last folder of Path>
            Add-Content -LiteralPath $Sandbox_File_Path -Value "            <SandboxFolder>C:\SBDApp\$($App_Path.Split('\')[-1])</SandboxFolder>"
            $UsedSandboxFolders += "C:\SBDApp\$($App_Path.Split('\')[-1])"
            Add-Content -LiteralPath $Sandbox_File_Path -Value "            <ReadOnly>$Sandbox_ReadOnlyAccess</ReadOnly>"
            Add-Content -LiteralPath $Sandbox_File_Path -Value "        </MappedFolder>"
        }
    } elseif ($DirectoryName) {
        Get-ChildItem -LiteralPath $DirectoryName -Recurse | Unblock-File
        Add-Content -LiteralPath $Sandbox_File_Path -Value "        <MappedFolder>"
        Add-Content -LiteralPath $Sandbox_File_Path -Value "            <HostFolder>$DirectoryName</HostFolder>"
        if ($Type -eq "IntuneWin") {
            Add-Content -LiteralPath $Sandbox_File_Path -Value "            <SandboxFolder>C:\IntuneWin</SandboxFolder>"
            $UsedSandboxFolders += "C:\IntuneWin"
        }
        Add-Content -LiteralPath $Sandbox_File_Path -Value "            <ReadOnly>$Sandbox_ReadOnlyAccess</ReadOnly>"
        Add-Content -LiteralPath $Sandbox_File_Path -Value "        </MappedFolder>"
    }
    
    # Add any additional mapped folders
    foreach ($MappedFolder in $AdditionalMappedFolders) {
        $MappedFolder_Host = $MappedFolder.HostFolder
        $MappedFolder_Sandbox = $MappedFolder.SandboxFolder

        # "The folder must already exist on the host, or the container fails to start"
        if ( [string]::IsNullOrEmpty($MappedFolder_Host) -or (-not (Test-Path -LiteralPath $MappedFolder_Host)) ) {
            Write-LogMessage -Message_Type "WARNING" -Message "Not mapping `"$MappedFolder_Host`", it does not exist on the host"
            continue
        }
        if ($UsedSandboxFolders -contains $MappedFolder_Sandbox) {
            Write-LogMessage -Message_Type "WARNING" -Message "Not mapping `"$MappedFolder_Host`", `"$MappedFolder_Sandbox`" is already in use"
            continue
        }
        $UsedSandboxFolders += $MappedFolder_Sandbox

        # Unblock-File only makes sense where the sandbox may write anyway. On a read only
        # mapping it would change files on the host and walking e.g. the dotnet folder
        # recursively costs minutes for nothing
        if ($MappedFolder.ReadOnly -ne "true") {
            Get-ChildItem -LiteralPath $MappedFolder_Host -Recurse | Unblock-File
        }

        Add-Content -LiteralPath $Sandbox_File_Path -Value "        <MappedFolder>"
        # Folders handed over in HostTools.json may contain "&" (e.g. "D:\Tools & Setups")
        Add-Content -LiteralPath $Sandbox_File_Path -Value "            <HostFolder>$([System.Security.SecurityElement]::Escape($MappedFolder_Host))</HostFolder>"
        Add-Content -LiteralPath $Sandbox_File_Path -Value "            <SandboxFolder>$([System.Security.SecurityElement]::Escape($MappedFolder_Sandbox))</SandboxFolder>"
        Add-Content -LiteralPath $Sandbox_File_Path -Value "            <ReadOnly>$($MappedFolder.ReadOnly)</ReadOnly>"
        Add-Content -LiteralPath $Sandbox_File_Path -Value "        </MappedFolder>"
    }
    Add-Content -LiteralPath $Sandbox_File_Path -Value "    </MappedFolders>"
    
    if ( -not [string]::IsNullOrEmpty($Command_to_Run) ) {
        Add-Content -LiteralPath $Sandbox_File_Path  -Value "    <LogonCommand>"
        Add-Content -LiteralPath $Sandbox_File_Path  -Value "        <Command>$Command_to_Run</Command>"
        Add-Content -LiteralPath $Sandbox_File_Path  -Value "    </LogonCommand>"
    }

    Add-Content -LiteralPath $Sandbox_File_Path  -Value "</Configuration>"
}

# Reads HostTools.json and returns the usable entries.
#
# The file lists host folders that are mounted read only into the sandbox, with everything the
# setup inside the sandbox needs. It is written by hand or exported by a scanner such as
# https://github.com/dmatrix68-boop/wsb-generator, whose scan produces exactly these fields:
#
#   {
#     "version": 1,
#     "tools": [
#       {
#         "name":        "Go",                      # shown in the log and used for the editor entry
#         "hostPath":    "C:\\Program Files\\Go",     # must exist, otherwise the sandbox refuses to start
#         "sandboxPath": "C:\\Program Files\\Go",     # where it appears inside the sandbox
#         "pathDirs":    ["bin"],                   # added to PATH; "" means sandboxPath itself
#         "env":         { "GOROOT": "{SB}" },      # {SB} is replaced by sandboxPath
#         "exe":         "bin\\go.exe",               # relative to sandboxPath
#         "register":    ""                         # "editor" registers it for .txt and "Edit with <name>"
#       }
#     ]
#   }
#
# Entries without hostPath/sandboxPath, or whose host folder is missing, are skipped with a
# warning - a dead mapping would keep Windows Sandbox from starting at all.
function Get-HostTool {
    param(
        [string]$HostToolsFile = "$env:ProgramData\Run_in_Sandbox\HostTools.json"
    )

    if (-not (Test-Path -LiteralPath $HostToolsFile)) {
        return @()
    }

    try {
        $Content = Get-Content -LiteralPath $HostToolsFile -Raw -ErrorAction Stop
        if ( [string]::IsNullOrWhiteSpace($Content) ) {
            return @()
        }
        $Parsed = $Content | ConvertFrom-Json -ErrorAction Stop
    } catch {
        Write-LogMessage -Message_Type "WARNING" -Message "`"$HostToolsFile`" could not be read, no host tools are mapped: $($_.Exception.Message)"
        return @()
    }

    # A bare array is accepted as well, so a hand written list stays short. A file with only
    # sandbox settings carries "tools": [] or no "tools" at all
    $Tools = if (Test-HostToolsWrapper $Parsed) { @($Parsed.tools | Where-Object { $null -ne $_ }) } else { @($Parsed) }

    $Result = @()
    foreach ($Tool in $Tools) {
        if ($null -eq $Tool) {
            continue
        }
        $HostPath = "$($Tool.hostPath)".Trim().TrimEnd("\")
        $SandboxPath = "$($Tool.sandboxPath)".Trim().TrimEnd("\")
        $Name = if ($Tool.name) { "$($Tool.name)" } else { Split-Path -Path $HostPath -Leaf }

        if ( [string]::IsNullOrEmpty($HostPath) -or [string]::IsNullOrEmpty($SandboxPath) ) {
            Write-LogMessage -Message_Type "WARNING" -Message "Host tool `"$Name`" has no hostPath/sandboxPath and is skipped"
            continue
        }
        if (-not (Test-Path -LiteralPath $HostPath)) {
            Write-LogMessage -Message_Type "WARNING" -Message "Host tool `"$Name`": `"$HostPath`" does not exist on the host and is skipped"
            continue
        }

        $Result += [pscustomobject]@{
            name        = $Name
            hostPath    = $HostPath
            sandboxPath = $SandboxPath
            pathDirs    = @($Tool.pathDirs)
            env         = $Tool.env
            exe         = "$($Tool.exe)"
            register    = "$($Tool.register)"
        }
    }

    if ($Result.Count -gt 0) {
        Write-LogMessage -Message_Type "INFO" -Message "Host tools from `"$HostToolsFile`": $(($Result | ForEach-Object { $_.name }) -join ', ')"
    }

    return $Result
}

# True if the parsed HostTools.json is the { "version", "tools", "sandbox" } object and not a
# bare array of tools. "tools": [] must count as well, an empty array is $null-like in PowerShell
function Test-HostToolsWrapper {
    param($Parsed)
    if ($null -eq $Parsed -or $Parsed -is [array]) {
        return $false
    }
    $Names = @($Parsed.PSObject.Properties | ForEach-Object { $_.Name })
    return ($Names -contains "tools") -or ($Names -contains "sandbox") -or ($Names -contains "version")
}

# Reads the optional "sandbox" section of HostTools.json and returns the settings it hands over.
#
# A tool like https://github.com/dmatrix68-boop/wsb-generator puts the settings of a sandbox
# into the file, next to the tools:
#
#   "sandbox": {
#     "vGpu": "Enable", "networking": "Default", "memoryInMB": 8192,
#     "audioInput": "Disable", "videoInput": "Disable", "protectedClient": "Default",
#     "printerRedirection": "Disable", "clipboardRedirection": "Enable",
#     "mappedFolders": [ { "hostFolder": "D:\\Setups", "sandboxFolder": "C:\\Setups", "readOnly": true } ]
#   }
#
# Every key that is present replaces the value of Sandbox_Config.xml, until the file is replaced
# or the section is removed. A missing key keeps Sandbox_Config.xml. "memoryInMB": null or ""
# means "no limit set", Windows Sandbox then picks the memory itself. Invalid values are
# skipped with a warning, so a typo never keeps the sandbox from starting.
#
# The result is an ordered hashtable with the keys VGpu, Networking, AudioInput, VideoInput,
# ProtectedClient, PrinterRedirection, ClipboardRedirection, MemoryInMB and MappedFolders - only
# those the file sets.
function Get-SandboxDefault {
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [string]$HostToolsFile = "$env:ProgramData\Run_in_Sandbox\HostTools.json"
    )

    $Result = [ordered]@{}
    if (-not (Test-Path -LiteralPath $HostToolsFile)) {
        return $Result
    }

    try {
        $Content = Get-Content -LiteralPath $HostToolsFile -Raw -ErrorAction Stop
        if ( [string]::IsNullOrWhiteSpace($Content) ) {
            return $Result
        }
        $Parsed = $Content | ConvertFrom-Json -ErrorAction Stop
    } catch {
        # Get-HostTool already logs that the file is unreadable
        return $Result
    }

    if (-not (Test-HostToolsWrapper $Parsed)) {
        return $Result
    }
    $Section = $Parsed.sandbox
    if ($null -eq $Section) {
        return $Result
    }
    $Present = @($Section.PSObject.Properties | ForEach-Object { $_.Name })

    # Switches: Enable, Disable or Default, compared without case and written the way
    # Windows Sandbox documents them
    $Switches = [ordered]@{
        vGpu                 = "VGpu"
        networking           = "Networking"
        audioInput           = "AudioInput"
        videoInput           = "VideoInput"
        protectedClient      = "ProtectedClient"
        printerRedirection   = "PrinterRedirection"
        clipboardRedirection = "ClipboardRedirection"
    }
    foreach ($Key in $Switches.Keys) {
        $Name = $Present | Where-Object { $_ -eq $Key } | Select-Object -First 1
        if (-not $Name) {
            continue
        }
        $Value = "$($Section.$Name)".Trim()
        $Valid = @("Enable", "Disable", "Default") | Where-Object { $_ -eq $Value } | Select-Object -First 1
        if ($Valid) {
            $Result[$Switches[$Key]] = $Valid
        } else {
            Write-LogMessage -Message_Type "WARNING" -Message "HostTools.json: sandbox.$Key `"$Value`" is not Enable, Disable or Default and is ignored"
        }
    }

    $Name = $Present | Where-Object { $_ -eq "memoryInMB" } | Select-Object -First 1
    if ($Name) {
        $Value = "$($Section.$Name)".Trim()
        if ($Value -eq "") {
            $Result["MemoryInMB"] = ""
        } elseif ($Value -match '^\d+$' -and [int64]$Value -gt 0) {
            $Result["MemoryInMB"] = "$([int64]$Value)"
        } else {
            Write-LogMessage -Message_Type "WARNING" -Message "HostTools.json: sandbox.memoryInMB `"$Value`" is not a number of megabytes and is ignored"
        }
    }

    $Name = $Present | Where-Object { $_ -eq "mappedFolders" } | Select-Object -First 1
    if ($Name) {
        $Folders = @()
        foreach ($Folder in @($Section.$Name)) {
            if ($null -eq $Folder) {
                continue
            }
            $HostFolder = "$($Folder.hostFolder)".Trim().TrimEnd("\")
            if ( [string]::IsNullOrEmpty($HostFolder) ) {
                Write-LogMessage -Message_Type "WARNING" -Message "HostTools.json: a mapped folder without hostFolder is skipped"
                continue
            }
            # Without a sandbox path Windows Sandbox puts the folder on the desktop. It is spelled
            # out here so that the check for duplicate sandbox folders in New-WSB sees it
            $SandboxFolder = "$($Folder.sandboxFolder)".Trim().TrimEnd("\")
            if ( [string]::IsNullOrEmpty($SandboxFolder) ) {
                $SandboxFolder = "C:\Users\WDAGUtilityAccount\Desktop\" + (Split-Path -Path $HostFolder -Leaf)
            }
            # Read only unless the file says false - a writable mapping has to be asked for
            $ReadOnly = if ("$($Folder.readOnly)" -eq "False") { "false" } else { "true" }
            $Folders += @{
                HostFolder    = $HostFolder
                SandboxFolder = $SandboxFolder
                ReadOnly      = $ReadOnly
            }
        }
        $Result["MappedFolders"] = $Folders
    }

    if ($Result.Count -gt 0) {
        $Summary = foreach ($Key in $Result.Keys) {
            if ($Key -eq "MappedFolders") { "MappedFolders=$(@($Result[$Key]).Count)" }
            elseif ($Key -eq "MemoryInMB" -and $Result[$Key] -eq "") { "MemoryInMB=(Windows default)" }
            else { "$Key=$($Result[$Key])" }
        }
        Write-LogMessage -Message_Type "INFO" -Message "Sandbox settings from `"$HostToolsFile`" replace Sandbox_Config.xml: $($Summary -join ', ')"
    }

    return $Result
}

# Finds a Notepad++ installation on the host system
function Find-HostNotepadPlusPlus {
    $CommonPaths = @(
        "${env:ProgramFiles}\Notepad++\notepad++.exe",
        "${env:ProgramFiles(x86)}\Notepad++\notepad++.exe"
    )
    foreach ($Path in $CommonPaths) {
        if ( (-not [string]::IsNullOrEmpty($Path)) -and (Test-Path -LiteralPath $Path) ) {
            return $Path
        }
    }

    # Registry and uninstall entry, these also find installations on another drive
    $InstallFolders = @(
        (Get-ItemProperty -Path "HKLM:\SOFTWARE\Notepad++" -ErrorAction SilentlyContinue)."(default)"
        (Get-ItemProperty -Path "HKLM:\SOFTWARE\WOW6432Node\Notepad++" -ErrorAction SilentlyContinue)."(default)"
        (Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Notepad++" -ErrorAction SilentlyContinue).InstallLocation
        (Get-ItemProperty -Path "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Notepad++" -ErrorAction SilentlyContinue).InstallLocation
    )
    foreach ($Install_Folder in $InstallFolders) {
        if ( (-not [string]::IsNullOrEmpty($Install_Folder)) -and (Test-Path -LiteralPath "$Install_Folder\notepad++.exe") ) {
            return "$Install_Folder\notepad++.exe"
        }
    }

    # PATH, this also covers portable installations added to PATH
    $NotepadPlusPlusInPath = Get-Command "notepad++.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($NotepadPlusPlusInPath) {
        return $NotepadPlusPlusInPath.Source
    }

    return $null
}

# Finds the .NET (5+) installation root on the host system
function Find-HostDotNet {
    # dotnet.exe lies directly in the dotnet root, which is what has to be mapped
    $CommonPaths = @(
        "${env:ProgramFiles}\dotnet",
        "$env:DOTNET_ROOT"
    )
    foreach ($Path in $CommonPaths) {
        if ( (-not [string]::IsNullOrEmpty($Path)) -and (Test-Path -LiteralPath "$Path\dotnet.exe") ) {
            return $Path.TrimEnd("\")
        }
    }

    # The installer records the root here, this also finds installations on another drive
    $InstallFolders = @(
        (Get-ItemProperty -Path "HKLM:\SOFTWARE\dotnet\Setup\InstalledVersions\x64" -ErrorAction SilentlyContinue).InstallLocation
        (Get-ItemProperty -Path "HKLM:\SOFTWARE\dotnet\Setup\InstalledVersions\arm64" -ErrorAction SilentlyContinue).InstallLocation
    )
    foreach ($Install_Folder in $InstallFolders) {
        if ( (-not [string]::IsNullOrEmpty($Install_Folder)) -and (Test-Path -LiteralPath "$Install_Folder\dotnet.exe") ) {
            return $Install_Folder.TrimEnd("\")
        }
    }

    # PATH, this also covers an extracted (zip) installation that was added to PATH
    $DotNetInPath = Get-Command "dotnet.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($DotNetInPath) {
        return (Split-Path -LiteralPath $DotNetInPath.Source -Parent)
    }

    return $null
}

function Remove-Leftovers {
    param(
        [Parameter(Mandatory=$true)]
        [string]$RemovalPath
    )
    if (Test-Path $RemovalPath) {
        Remove-Item -LiteralPath $RemovalPath -Force -Recurse -ErrorAction SilentlyContinue
    }
}

Export-ModuleMember -Function @(
    'New-WSB',
    'Find-HostNotepadPlusPlus',
    'Find-HostDotNet',
    'Get-HostTool',
    'Get-SandboxDefault',
    'Test-HostToolsWrapper',
    'Remove-Leftovers'
)
