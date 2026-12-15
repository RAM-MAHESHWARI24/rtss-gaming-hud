#Requires -Version 5.1
<#
.SYNOPSIS
    Undoes everything the suite's scripts changed on this PC: the RTSS HUD
    and the optional OBS scene.

.DESCRIPTION
    Runs the two undo steps the suite already has, one after the other:

    1. RTSS (uninstall.ps1): deletes the ModernHUD overlays, puts your
       hotkeys, start-up overlay, OSD options, plugins and framerate limit
       back to how they were before the first install, and restores the v1
       overlays the installer moved aside.
    2. OBS (obs\add-obs-scene.ps1 -Remove): takes the "ModernHUD Gaming"
       scene, its helper scenes and sources, and the generated circle mask
       back out of your scene collection. Sources that were yours before
       (e.g. a webcam the scene reused) stay. OBS must be closed.

    A step with nothing to undo is skipped. The backups the scripts made
    (RTSS\Backup_ModernHUD_*, *.modernhud-backup next to the OBS collection)
    are kept, so you can still copy files back by hand.

.PARAMETER RtssOnly
    Only undo the RTSS changes.

.PARAMETER ObsOnly
    Only undo the OBS changes.

.PARAMETER Silent
    No questions.

.EXAMPLE
    .\undo-all.ps1

.EXAMPLE
    .\undo-all.ps1 -ObsOnly
#>
[CmdletBinding()]
param(
    [switch]$RtssOnly,
    [switch]$ObsOnly,
    [switch]$Silent
)
$ErrorActionPreference = 'Stop'
if ($RtssOnly -and $ObsOnly) { throw 'Use -RtssOnly or -ObsOnly, not both.' }
$failed = @()

# ------------------------------------------------------------------ RTSS
if (-not $ObsOnly) {
    Write-Host '=== RTSS HUD ===' -ForegroundColor Cyan
    try {
        $rtssArgs = @{}
        if ($Silent) { $rtssArgs.Silent = $true }
        & (Join-Path $PSScriptRoot 'uninstall.ps1') @rtssArgs
    } catch {
        Write-Host "[!] RTSS: $($_.Exception.Message)" -ForegroundColor Yellow
        $failed += 'RTSS'
    }
}

# ------------------------------------------------------------------- OBS
if (-not $RtssOnly) {
    Write-Host '=== OBS scene ===' -ForegroundColor Cyan
    $collections = Join-Path $env:APPDATA 'obs-studio\basic\scenes'
    $hasScene = (Test-Path $collections) -and
        [bool](Get-ChildItem $collections -Filter *.json -ErrorAction SilentlyContinue | Select-String -SimpleMatch '"ModernHUD Gaming"' -List)
    if (-not $hasScene) {
        Write-Host '[OK] No ModernHUD scene in OBS: nothing to undo.' -ForegroundColor Green
    } else {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        try { & (Join-Path $repoRoot 'obs\add-obs-scene.ps1') -Remove }
        catch {
            Write-Host "[!] OBS: $($_.Exception.Message)" -ForegroundColor Yellow
            $failed += 'OBS'
        }
    }
}

Write-Host ''
if ($failed.Count -gt 0) {
    Write-Host "Not undone: $($failed -join ', '). Fix the problem above and run this again." -ForegroundColor Yellow
    exit 1
}
Write-Host 'All done.' -ForegroundColor Green
