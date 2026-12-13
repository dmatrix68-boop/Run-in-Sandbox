# Run in Sandbox: a quick way to run/extract files in Windows Sandbox from a right-click
###### *[View the full blog post here](https://www.systanddeploy.com/2023/06/runinsandbox-quick-way-to-runextract.html)*

#### Original Author & creator: Damien VAN ROBAEYS
#### Rewritten by: Joly0
#### This fork is maintained by: dmatrix68-boop

This repository is a fork of [Joly0/Run-in-Sandbox](https://github.com/Joly0/Run-in-Sandbox) and
installs and updates from itself. To use the upstream project instead, add `-RepoOwner Joly0` to
the install command below; the choice is remembered for later updates.

This allows you to do the below things in Windows Sandbox **just from a right-click** by adding context menus:
- Run PS1 as user or system in Sandbox
- Run CMD, VBS, EXE, MSI in Sandbox
- Run Intunewin file
- Open URL or HTML file in Sandbox
- Open PDF file in Sandbox
- Extract ZIP file directly in Sandbox
- Extract 7z file directly in Sandbox (uses host-installed 7-Zip or downloads latest version)
- Extract ISO directly in Sandbox (uses host-installed 7-Zip or downloads latest version)
- Share a specific folder in Sandbox
- Run multiple app´s/scripts in the same Sandbox session

![alt text](https://github.com/damienvanrobaeys/Run-in-Sandbox/blob/master/ps1_system.gif)

**Note that this project has been build on personal time, it's not a professional project. Use it at your own risk, and please read How to install it before running it.**
<br/>
<br/>
<br/>
<br/>

# How to install it ?
All the steps need to be executed from the Host, not inside the Sandbox

### <mark>__Method 1 - PowerShell (Recommended)__</mark>
-   Right-click on the Windows start menu and select PowerShell or Terminal (Not CMD), preferably as admin.
-   Copy and paste the code below and press enter:

#### **Install from master branch (stable):**
```powershell
irm https://raw.githubusercontent.com/dmatrix68-boop/Run-in-Sandbox/master/Install_Run-in-Sandbox.ps1 | iex
```

#### **Install from a specific branch (e.g., dev):**
```powershell
iex "& { $(irm https://raw.githubusercontent.com/dmatrix68-boop/Run-in-Sandbox/master/Install_Run-in-Sandbox.ps1) } -Branch dev"
```

Replace `dev` with your desired branch name (e.g., `beta`, `test`, etc.)

#### **Additional installer parameters:**
The installer supports the following optional parameters:

| Parameter | Description |
|-----------|-------------|
| `-Branch <name>` | Install from a specific branch (default: `master`, or your currently installed branch for updates) |
| `-DeepClean` | Performs a deep-clean of legacy registry entries before installation. Removes old context menu entries (takes 5-10 minutes) |
| `-NoCheckpoint` | Skips creation of a system restore point during installation |
| `-RepoOwner <name>` | Install from another GitHub owner, e.g. the upstream project (default: `dmatrix68-boop`, or the owner of your current installation for updates) |
| `-RepoName <name>` | Install from another repository name (default: `Run-in-Sandbox`, or the repository of your current installation for updates) |

**Examples:**
```powershell
# Install from dev branch with deep-clean
iex "& { $(irm https://raw.githubusercontent.com/dmatrix68-boop/Run-in-Sandbox/master/Install_Run-in-Sandbox.ps1) } -Branch dev -DeepClean"

# Install without creating a restore point
iex "& { $(irm https://raw.githubusercontent.com/dmatrix68-boop/Run-in-Sandbox/master/Install_Run-in-Sandbox.ps1) } -NoCheckpoint"

# Combine multiple parameters
iex "& { $(irm https://raw.githubusercontent.com/dmatrix68-boop/Run-in-Sandbox/master/Install_Run-in-Sandbox.ps1) } -Branch dev -DeepClean -NoCheckpoint"

# Install from a fork (later updates stay on that fork)
iex "& { $(irm https://raw.githubusercontent.com/<owner>/Run-in-Sandbox/master/Install_Run-in-Sandbox.ps1) } -RepoOwner <owner>"
```

-   You will see the process being started. You will probably be asked to grant admin rights if not started as admin.
-   That's all.

Note - On older Windows builds you may need to run the below command first: \
```powershell
[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
```
<br/>
<br/>

### <mark>__Method 2 - Traditional__</mark>
This method allows you to use the parameters "-NoCheckpoint" to skip creation of a restore point and "-NoSilent" to give a bit more output
- Download the ZIP Run-in-Sandbox project (this is the main prerequiste)
- Extract the ZIP
- The Run-in-Sandbox-master **should contain** at least Add_Structure.ps1  and a Sources folder
- Please **do not download only** Add_Structure.ps1
- The Sources folder **should contain** folder Run_in_Sandbox containing 58 files
- Once you have downloaded the folder structure, **check if files have not be blocked after download**
- Do a right-click on Add_Structure.ps1 and check if needed check Unblocked
- Run Add_Structure.ps1 **with admin rights**
<br/>

## Tools of the host inside the sandbox

Windows Sandbox always starts from a clean image, so nothing you installed on the host is in
there. Instead of installing tools in every session, Run-in-Sandbox mounts folders of the host
**read only** into the sandbox - the sandbox can use them, but never write back to the host.

Mapped automatically when they are found on the host:

| Tool | Appears in the sandbox as |
|---|---|
| Notepad++ | `C:\Program Files\Notepad++` (registered as editor, also for .txt) |
| .NET (5+) | `C:\Program Files\dotnet` (`DOTNET_ROOT` and `PATH` are set) |
| 7-Zip | `C:\Program Files\7-Zip` (only for the 7z/ISO context menus) |

### Adding your own

For a plain folder, `Sandbox_Config.xml` is enough - semicolon separated:

```xml
<HostFolders>C:\Program Files\Git;C:\Program Files\nodejs</HostFolders>
```

Each of them shows up as `C:\HostTools\<folder name>` and is put on `PATH` (including a `bin`
or `cmd` subfolder, as used by Git).

When a tool needs more than that - its own path inside the sandbox, an environment variable such
as `JAVA_HOME`, or a registration as editor - put it in `C:\ProgramData\Run_in_Sandbox\HostTools.json`
(a ready to edit `HostTools.sample.json` sits next to it):

```json
{
  "version": 1,
  "tools": [
    {
      "name": "Java (JDK)",
      "hostPath": "C:\\Program Files\\Eclipse Adoptium\\jdk-21",
      "sandboxPath": "C:\\Program Files\\Java\\jdk",
      "pathDirs": ["bin"],
      "env": { "JAVA_HOME": "{SB}" },
      "exe": "bin\\java.exe",
      "register": ""
    }
  ]
}
```

| Field | Meaning |
|---|---|
| `name` | Used in the log and for the "Edit with …" entry; defaults to the folder name |
| `hostPath` | Folder on the host. Must exist, otherwise the entry is skipped |
| `sandboxPath` | Where it appears inside the sandbox, read only |
| `pathDirs` | Subfolders added to `PATH`; `""` means `sandboxPath` itself |
| `env` | Environment variables; `{SB}` is replaced by `sandboxPath` |
| `exe` | Main program, relative to `sandboxPath`. It gets a shortcut on the desktop of the sandbox; leave it empty for command line tools |
| `shortcut` | Optional. `false` keeps an entry with `exe` off the desktop |
| `register` | `editor` registers it for `.txt` and as "Edit with \<name\>" in the context menu |

Desktop shortcuts are created for Notepad++ of the host and for every entry with `exe`, the
same way the .wsb files of wsb-generator do it. `<HostTool_Shortcuts>False</HostTool_Shortcuts>`
in `Sandbox_Config.xml` turns them off.

A bare JSON array without the `version`/`tools` wrapper is accepted too. Entries without
`hostPath`/`sandboxPath`, and those whose host folder does not exist, are skipped with a warning
in `%TEMP%\RunInSandbox.log` - a dead mapping would otherwise keep the sandbox from starting
at all.

The format matches the host scan of
[wsb-generator](https://github.com/dmatrix68-boop/wsb-generator), which finds .NET, Python,
Node.js, Git, Java, Go, VS Code, 7-Zip, CMake, portable tools from `PATH` and installed programs,
so its export can be dropped in as `HostTools.json`.

This works for tools that just need their folder: .NET, Git, Node.js, Python, the JDK, ffmpeg,
Sysinternals, VS Code. It does **not** work for anything that needs more than files - services
or drivers (Docker, VPN clients, antivirus), COM/GAC registration (Office), Store/MSIX apps - and
not for programs that write into their own installation folder, because the mapping is read only.
.NET Framework 4.x is part of Windows itself and is already in the sandbox.

Every mapped folder is a hole in the isolation: the sandbox can read those files. Keep it to tool
folders and never map data or credential folders.

## Sandbox settings handed over by wsb-generator

`HostTools.json` can also carry the settings of the sandbox itself - memory, vGPU, networking,
clipboard, printers, microphone/webcam and extra shared folders. As long as the file carries them,
they replace the values of `Sandbox_Config.xml` for every sandbox started from the context menu:

```json
{
  "version": 1,
  "tools": [],
  "sandbox": {
    "vGpu": "Enable",
    "networking": "Default",
    "memoryInMB": 8192,
    "audioInput": "Disable",
    "videoInput": "Disable",
    "protectedClient": "Default",
    "printerRedirection": "Disable",
    "clipboardRedirection": "Enable",
    "mappedFolders": [
      { "hostFolder": "D:\\Setups", "sandboxFolder": "C:\\Setups", "readOnly": true }
    ]
  }
}
```

| Field | Meaning |
|---|---|
| `vGpu`, `networking`, `audioInput`, `videoInput`, `protectedClient`, `printerRedirection`, `clipboardRedirection` | `Enable`, `Disable` or `Default` (Windows decides) |
| `memoryInMB` | Memory of the sandbox in MB. `null` or `""` sets no limit, Windows Sandbox picks it |
| `mappedFolders` | Extra host folders. Without `sandboxFolder` a folder lands on the desktop of the sandbox; without `"readOnly": false` it is read only |

Every key that is present wins, every key that is left out keeps its value from
`Sandbox_Config.xml`. To go back to `Sandbox_Config.xml`, remove the `sandbox` section (or the
whole file); a new file replaces the previous settings. Invalid values and folders that do not
exist on the host are skipped with a warning in `%TEMP%\RunInSandbox.log`, which also lists the
settings that were taken from the file.

[wsb-generator](https://github.com/dmatrix68-boop/wsb-generator) writes this section when you
export for Run-in-Sandbox. Windows Sandbox has no setting for the number of processors, so there
is none here either. The logon command is not taken over: Run-in-Sandbox needs it for the file
you right-clicked.

## Running with AppLocker / security baselines

If you are running a hardened Windows install (for example the [OpenIntuneBaseline](https://github.com/SkipToTheEndpoint/OpenIntuneBaseline) or any other configuration that ships AppLocker script rules), Run-in-Sandbox will run into two related problems:
- Some of the scripts under `C:\ProgramData\Run_in_Sandbox\` get blocked outright (you will see them in the AppLocker event log)
- The ones that are not blocked get forced into **ConstrainedLanguage** mode, which breaks the WPF/MahApps dialogs (Intunewin, EXE params, etc.) and can cause errors like `Cannot dot-source this command because it was defined in a different language mode`

Thanks to [@ak47uk](https://github.com/ak47uk) for tracking this down. The fix is to whitelist the install folder in AppLocker's Scripts collection. Add the following rule to your `Scripts.xml`:

```xml
<FilePathRule Id="e23de120-6c05-455a-b585-72939a592234" Name="Run In Sandbox" Description="Whitelists Run In Sandbox scripts" UserOrGroupSid="S-1-1-0" Action="Allow">
  <Conditions>
    <FilePathCondition Path="C:\PROGRAMDATA\RUN_IN_SANDBOX\*" />
  </Conditions>
</FilePathRule>
```

After deploying the updated AppLocker policy, the scripts run in `FullLanguage` mode again and the context menus / dialogs behave normally.
<br/>
<br/>

## Checks before a pull request

Every push runs two checks (`.github/workflows/powershell.yml`). Both can be run locally, exactly
as the CI runs them:

```powershell
Install-Module PSScriptAnalyzer -Scope CurrentUser      # once
pwsh -NoProfile -File .github/scripts/Test-ScriptSyntax.ps1
pwsh -NoProfile -File .github/scripts/Invoke-Analyzer.ps1
```

The syntax check parses every `.ps1`/`.psm1`/`.psd1` file. It is the safety net for the fact that
the context menu starts `RunInSandbox.ps1` with `-WindowStyle Hidden`: a syntax error there means
the user clicks and nothing happens at all, without any message.

PSScriptAnalyzer fails the build on every rule that `PSScriptAnalyzerSettings.psd1` does not
exclude. The excluded rules are only reported as a summary, so the backlog stays visible and the
exclusion list can be shortened over time. Editors like VS Code pick the same settings file up
automatically.

## Star History

[![Star History Chart](https://api.star-history.com/svg?repos=dmatrix68-boop/Run-in-Sandbox&type=Date)](https://www.star-history.com/#dmatrix68-boop/Run-in-Sandbox&Date)
