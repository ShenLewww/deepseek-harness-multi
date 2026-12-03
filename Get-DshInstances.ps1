#Requires -Version 5.1
<#
.SYNOPSIS
    List all isolated DeepSeek Harness Desktop instances created under RootDir.
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$RootDir = (Join-Path $env:USERPROFILE 'dsh-instances')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Test-Path $RootDir)) {
    Write-Host "No instances directory found at '$RootDir'." -ForegroundColor Yellow
    exit 0
}

$runningProcs = @()
$canCheckRunning = $true
try {
    $runningProcs = @(Get-CimInstance Win32_Process -Filter "Name = 'DeepSeek Harness.exe'" -ErrorAction Stop)
} catch {
    $canCheckRunning = $false
}

$metaFiles = @(Get-ChildItem -Path $RootDir -Filter 'instance.json' -Recurse -Depth 2 -ErrorAction SilentlyContinue)

if ($metaFiles.Count -eq 0) {
    Write-Host "No isolated instances found in '$RootDir'." -ForegroundColor Yellow
    exit 0
}

$results = foreach ($file in $metaFiles) {
    $meta = Get-Content -Path $file.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
    $runningState = 'Unknown'
    if ($canCheckRunning) {
        $isRunning = $false
        foreach ($proc in $runningProcs) {
            if ($proc.CommandLine -and $proc.CommandLine.IndexOf($meta.userDataDir, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                $isRunning = $true
                break
            }
        }
        $runningState = if ($isRunning) { 'Yes' } else { 'No' }
    }
    [PSCustomObject]@{
        Name     = $meta.name
        Mode     = $meta.mode
        Running  = $runningState
        HomeDir  = $meta.homeDir
        Launcher = $meta.launcher
    }
}

$results | Format-Table -AutoSize
