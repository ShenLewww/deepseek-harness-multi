#Requires -Version 5.1
<#
.SYNOPSIS
    Create an isolated DeepSeek Harness (Desktop) instance on Windows that can run side-by-side with the primary installation.

.DESCRIPTION
    Isolates three layers so multiple DeepSeek Harness Desktop instances never share credentials, sessions, settings, or Electron single-instance locks:
      1. DSH_HOME & DSH_PROFILE_DIR (credentials, profiles, sessions)
      2. Electron --user-data-dir (window state, cache, requestSingleInstanceLock scope)
      3. Optional full binary copy via robocopy (excluding Uninstall*.exe)

.EXAMPLE
    .\New-DshInstance.ps1 -Name work
    Creates a lightweight shared-binary isolated instance named "work".

.EXAMPLE
    .\New-DshInstance.ps1 -Name lab -Mode Copy -SourceDir "D:\deepseek" -RootDir "D:\dsh-instances"
    Creates a full-copy isolated instance named "lab".
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[a-zA-Z0-9_-]{1,40}$')]
    [string]$Name,

    [Parameter(Mandatory = $false)]
    [ValidateSet('Shared', 'Copy')]
    [string]$Mode = 'Shared',

    [Parameter(Mandatory = $false)]
    [string]$SourceDir = '',

    [Parameter(Mandatory = $false)]
    [string]$RootDir = (Join-Path $env:USERPROFILE 'dsh-instances'),

    [Parameter(Mandatory = $false)]
    [switch]$NoDesktopShortcut,

    [Parameter(Mandatory = $false)]
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Find-DshInstallDir {
    $exeName = 'DeepSeek Harness.exe'
    $candidates = New-Object System.Collections.Generic.List[string]

    # 1. Check standard installation paths
    $commonDirs = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\DeepSeek Harness'),
        (Join-Path $env:LOCALAPPDATA 'Programs\deepseek-harness'),
        (Join-Path $env:ProgramFiles 'DeepSeek Harness'),
        (Join-Path ${env:ProgramFiles(x86)} 'DeepSeek Harness')
    )
    foreach ($dir in $commonDirs) {
        if ($dir -and (Test-Path (Join-Path $dir $exeName))) {
            $candidates.Add($dir)
        }
    }

    # 2. Check Windows Uninstall registry keys
    $regPaths = @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($regPath in $regPaths) {
        $items = Get-ItemProperty -Path $regPath -ErrorAction SilentlyContinue |
            Where-Object {
                ($_.PSObject.Properties['DisplayName'] -and $_.DisplayName -match 'DeepSeek\s*Harness') -or
                ($_.PSObject.Properties['DisplayIcon'] -and $_.DisplayIcon -match 'DeepSeek Harness\.exe')
            }
        foreach ($item in $items) {
            if ($item.PSObject.Properties['InstallLocation'] -and $item.InstallLocation) {
                $loc = $item.InstallLocation.Trim('"')
                if (Test-Path (Join-Path $loc $exeName)) {
                    $candidates.Add($loc)
                }
            }
            if ($item.PSObject.Properties['DisplayIcon'] -and $item.DisplayIcon) {
                $iconPath = ($item.DisplayIcon -split ',')[0].Trim('"')
                if ($iconPath -and (Test-Path $iconPath)) {
                    $parent = Split-Path -Parent $iconPath
                    if (Test-Path (Join-Path $parent $exeName)) {
                        $candidates.Add($parent)
                    }
                }
            }
        }
    }

    # 3. Check running DeepSeek Harness process
    try {
        $running = Get-CimInstance Win32_Process -Filter "Name = 'DeepSeek Harness.exe'" -ErrorAction Stop
        foreach ($proc in $running) {
            if ($proc.ExecutablePath -and (Test-Path $proc.ExecutablePath)) {
                $candidates.Add((Split-Path -Parent $proc.ExecutablePath))
            }
        }
    } catch {
        # Ignore if CIM/WMI query is unavailable in restricted environments
    }

    return ($candidates | Select-Object -Unique | Select-Object -First 1)
}

# Resolve SourceDir
if ([string]::IsNullOrWhiteSpace($SourceDir)) {
    $SourceDir = Find-DshInstallDir
    if ([string]::IsNullOrWhiteSpace($SourceDir)) {
        throw "Could not auto-detect 'DeepSeek Harness.exe'. Please specify -SourceDir `"<path-to-install-dir>`"."
    }
    Write-Host "[Auto-Detected] Primary installation: $SourceDir" -ForegroundColor Cyan
}

$SourceDir = (Resolve-Path -Path $SourceDir).Path
$sourceExe = Join-Path $SourceDir 'DeepSeek Harness.exe'
if (-not (Test-Path $sourceExe)) {
    throw "Cannot find 'DeepSeek Harness.exe' in '$SourceDir'."
}

# Prepare instance directories
$instanceDir = Join-Path $RootDir $Name
$homeDir = Join-Path $instanceDir 'home'
$profileDir = Join-Path $homeDir 'profiles\desktop'
$userDataDir = Join-Path $homeDir 'electron-userdata'
$appDir = Join-Path $instanceDir 'app'

if ((Test-Path $instanceDir) -and (-not $Force)) {
    throw "Instance '$Name' already exists at '$instanceDir'. Use -Force to overwrite or remove it first."
}

New-Item -ItemType Directory -Force -Path $instanceDir, $homeDir, $profileDir, $userDataDir | Out-Null

# Determine target executable path
$targetExe = $sourceExe
if ($Mode -eq 'Copy') {
    Write-Host "[Copy Mode] Copying binaries from '$SourceDir' to '$appDir' (excluding uninstaller)..." -ForegroundColor Yellow
    New-Item -ItemType Directory -Force -Path $appDir | Out-Null

    # Robocopy exit codes 0-7 indicate success; >=8 indicates error
    $roboArgs = @(
        $SourceDir,
        $appDir,
        '/E',
        '/XF', 'Uninstall*.exe',
        '/NFL', '/NDL', '/NJH', '/NJS', '/NC', '/NS', '/NP'
    )
    & robocopy @roboArgs | Out-Null
    $rc = $LASTEXITCODE
    if ($rc -ge 8) {
        throw "robocopy failed with exit code $rc."
    }

    $targetExe = Join-Path $appDir 'DeepSeek Harness.exe'
    if (-not (Test-Path $targetExe)) {
        throw "Copy completed, but '$targetExe' was not found."
    }
    Write-Host "[Copy Mode] Completed successfully." -ForegroundColor Green
}

# Generate isolated launcher .bat (clears inherited DSH_* and ELECTRON_RUN_AS_NODE)
$launcherPath = Join-Path $instanceDir ("start-$Name.bat")
$batLines = @(
    '@echo off',
    'chcp 65001 >nul',
    'setlocal EnableExtensions',
    '',
    ':: Clear inherited DSH_* and Electron Node flags to prevent leaking into primary instance',
    'for /f "delims==" %%V in (''set DSH_ 2^>nul'') do set "%%V="',
    'set "ELECTRON_RUN_AS_NODE="',
    '',
    ":: Isolated environment for instance [$Name]",
    "set `"DSH_HOME=$homeDir`"",
    "set `"DSH_PROFILE_DIR=$profileDir`"",
    '',
    "start `"`" `"$targetExe`" --user-data-dir=`"$userDataDir`""
)
# Write ANSI/UTF-8 without BOM (cmd.exe safe)
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllLines($launcherPath, $batLines, $utf8NoBom)

# Create desktop shortcut (optional)
$shortcutPath = ''
if (-not $NoDesktopShortcut) {
    $desktopDir = [Environment]::GetFolderPath('Desktop')
    $shortcutPath = Join-Path $desktopDir ("DeepSeek Harness ($Name).lnk")
    $wshShell = New-Object -ComObject WScript.Shell
    $shortcut = $wshShell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = $launcherPath
    $shortcut.WorkingDirectory = $instanceDir
    $shortcut.IconLocation = "$targetExe,0"
    $shortcut.WindowStyle = 7  # Minimized cmd flash
    $shortcut.Description = "DeepSeek Harness Isolated Instance ($Name | $Mode)"
    $shortcut.Save()
}

# Save instance metadata
$metaPath = Join-Path $instanceDir 'instance.json'
$meta = [ordered]@{
    name         = $Name
    mode         = $Mode
    sourceDir    = $SourceDir
    instanceDir  = $instanceDir
    homeDir      = $homeDir
    profileDir   = $profileDir
    userDataDir  = $userDataDir
    executable   = $targetExe
    launcher     = $launcherPath
    shortcut     = $shortcutPath
    createdAt    = (Get-Date).ToString('o')
}
[System.IO.File]::WriteAllText($metaPath, ($meta | ConvertTo-Json -Depth 4), $utf8NoBom)

Write-Host ''
Write-Host "========================================" -ForegroundColor Green
Write-Host " Isolated Instance Ready: $Name" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Green
Write-Host " Mode          : $Mode"
Write-Host " Instance Dir  : $instanceDir"
Write-Host " DSH_HOME      : $homeDir"
Write-Host " UserData Dir  : $userDataDir"
Write-Host " Launcher      : $launcherPath"
if ($shortcutPath) {
    Write-Host " Desktop Link  : $shortcutPath"
}
Write-Host ''
Write-Host "Tip: Always launch via the launcher/shortcut (never directly via the copied .exe)." -ForegroundColor Yellow
