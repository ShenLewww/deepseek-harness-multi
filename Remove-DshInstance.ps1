#Requires -Version 5.1
<#
.SYNOPSIS
    Cleanly remove an isolated DeepSeek Harness Desktop instance without touching the primary installation.
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[a-zA-Z0-9_-]{1,40}$')]
    [string]$Name,

    [Parameter(Mandatory = $false)]
    [string]$RootDir = (Join-Path $env:USERPROFILE 'dsh-instances'),

    [Parameter(Mandatory = $false)]
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$instanceDir = Join-Path $RootDir $Name
$metaPath = Join-Path $instanceDir 'instance.json'

if (-not (Test-Path $instanceDir)) {
    throw "Instance '$Name' was not found at '$instanceDir'."
}

$meta = $null
if (Test-Path $metaPath) {
    $meta = Get-Content -Path $metaPath -Raw -Encoding UTF8 | ConvertFrom-Json
}

# Safety check: refuse to delete if this isolated instance is still running
$targetUserData = if ($meta -and $meta.userDataDir) { $meta.userDataDir } else { Join-Path $instanceDir 'home\electron-userdata' }
try {
    $runningProcs = @(Get-CimInstance Win32_Process -Filter "Name = 'DeepSeek Harness.exe'" -ErrorAction Stop)
    foreach ($proc in $runningProcs) {
        if ($proc.CommandLine -and $proc.CommandLine.IndexOf($targetUserData, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
            throw "Instance '$Name' appears to be running (PID $($proc.ProcessId)). Please close it before removing."
        }
    }
} catch [Microsoft.Management.Infrastructure.CimException] {
    # Ignore if CIM/WMI query is unavailable in restricted environments
}

if (-not $Force) {
    $confirm = Read-Host "Delete isolated instance '$Name' at '$instanceDir'? (y/N)"
    if ($confirm -notin @('y', 'Y', 'yes', 'YES')) {
        Write-Host 'Cancelled.' -ForegroundColor Yellow
        exit 0
    }
}

# Remove desktop shortcut if recorded
if ($meta -and $meta.shortcut -and (Test-Path $meta.shortcut)) {
    Remove-Item -Path $meta.shortcut -Force
    Write-Host "[Removed] Shortcut: $($meta.shortcut)" -ForegroundColor Cyan
}

Remove-Item -Path $instanceDir -Recurse -Force
Write-Host "[Removed] Instance directory: $instanceDir" -ForegroundColor Green
Write-Host "Primary DeepSeek Harness installation was not modified." -ForegroundColor Gray
