#Requires -Version 5.1
<#
.SYNOPSIS
    Removes the RTSS Modern HUD Suite and puts your RTSS settings back.

.DESCRIPTION
    1. Closes RTSS.
    2. Deletes every ModernHUD file from RTSS\Plugins\Client\Overlays.
    3. Puts back each setting install.ps1 changed (hotkeys, start-up overlay,
       OSD options, plugins, framerate limit) to its value from before the
       first install. Settings you changed yourself since then are kept.
    4. Puts back the v1 overlays the installer moved out of the way.
    5. Renames the backup folder to "...-restored" and starts RTSS again.

    The backup folder is kept, so you can still copy files back by hand.

.PARAMETER RtssPath
    RTSS installation folder. Normally detected automatically.

.PARAMETER Backup
    Name of the Backup_ModernHUD_* folder to restore from. Default: the
    newest one that has not been restored yet.

.PARAMETER NoRestart
    Do not close or start RTSS.

.PARAMETER Silent
    No questions, no "press Enter" at the end.

.EXAMPLE
    .\uninstall.ps1
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$RtssPath = '',
    [string]$Backup = '',
    [switch]$NoRestart,
    [switch]$Silent,
    # Internal: set when this script relaunched itself as Administrator.
    [switch]$Elevated
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$RepoRoot = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $RepoRoot 'lib\ModernHud.psm1') -Force -DisableNameChecking
$Prefix = Get-HudFilePrefix

function Wait-ForEnter {
    if ($Elevated -and -not $Silent) { [void](Read-Host "`nPress Enter to close this window") }
}

try {
    Write-Host ''
    Write-Host '==================================================================' -ForegroundColor Cyan
    Write-Host '   RTSS Modern HUD Suite - uninstaller' -ForegroundColor White
    Write-Host '==================================================================' -ForegroundColor Cyan
    Write-Host ''

    # 1. Find RTSS and get Administrator rights if needed (see install.ps1).
    $rtss = Find-RtssPath -SuggestedPath $RtssPath -RepoRoot $RepoRoot
    if (-not $rtss) { throw 'RivaTuner Statistics Server was not found. Pass its folder with -RtssPath.' }
    Write-HudOk "RTSS found: $rtss"

    $running = @(Get-RtssProcess).Count -gt 0
    $needAdmin = (-not (Test-FolderWritable -Path $rtss)) -or ($running -and -not $NoRestart)
    if ($needAdmin -and -not (Test-IsAdmin)) {
        if ($Elevated) { throw 'Still no Administrator rights after relaunching. Right-click uninstall.bat and choose "Run as administrator".' }
        Write-HudStep 'RTSS runs as Administrator; Windows will ask for permission to continue in a new window.'
        $params = @{}
        foreach ($k in $PSBoundParameters.Keys) { $params[$k] = $PSBoundParameters[$k] }
        $params['RtssPath'] = $rtss
        $code = Invoke-HudElevated -ScriptPath $PSCommandPath -Parameters $params
        if ($code -eq 0) { Write-HudOk 'Uninstall finished (see the Administrator window for details).' }
        else { Write-HudFail "Uninstall failed in the Administrator window (exit code $code)." }
        exit $code
    }

    # 2. Pick the backup.
    $candidates = Get-ChildItem -LiteralPath $rtss -Directory -Filter 'Backup_ModernHUD_*' |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'install-record.psd1') }
    if ($Backup) {
        $chosen = $candidates | Where-Object { $_.Name -eq $Backup } | Select-Object -First 1
        if (-not $chosen) { throw "Backup '$Backup' not found in $rtss. Available: $(($candidates | ForEach-Object Name) -join ', ')" }
    } else {
        $chosen = $candidates | Where-Object { $_.Name -notlike '*-restored' } | Sort-Object Name -Descending | Select-Object -First 1
    }
    if (-not $chosen) {
        Write-HudWarn 'No install record found. The HUD files will be removed, but RTSS settings cannot be put back automatically.'
    }

    # 3. Stop the AutoScale watcher (if running) and close RTSS.
    Stop-HudWatcher
    Unregister-HudWatcherTask
    $wasRunning = $false
    if (-not $NoRestart) { $wasRunning = Stop-Rtss }

    # 4. Remove the HUD files.
    $overlayDir = Join-Path $rtss 'Plugins\Client\Overlays'
    $removed = 0
    if (Test-Path -LiteralPath $overlayDir) {
        foreach ($f in Get-ChildItem -LiteralPath $overlayDir -Filter "$Prefix-*.ovl" -File) { Remove-Item -LiteralPath $f.FullName -Force; $removed++ }
        $pageDir = Join-Path $overlayDir $Prefix
        if (Test-Path -LiteralPath $pageDir) { Remove-Item -LiteralPath $pageDir -Recurse -Force; $removed++ }
    }
    Write-HudOk "Removed $removed HUD files and folders"

    if ($chosen) {
        $data = Import-PowerShellDataFile -LiteralPath (Join-Path $chosen.FullName 'install-record.psd1')

        # 5. Put every recorded setting back: the old value if there was one,
        #    otherwise delete the key so RTSS uses its default again.
        $restored = 0
        $groups = @($data.Settings) | Where-Object { $_ } | Group-Object { '{0}|{1}' -f $_.File, $_.Section }
        foreach ($g in $groups) {
            $first = $g.Group[0]
            $path = Join-Path $rtss $first.File
            $put = [ordered]@{}
            $drop = @()
            foreach ($e in $g.Group) {
                if ($e.Existed) { $put[$e.Key] = $e.Value } else { $drop += $e.Key }
            }
            if ($put.Count) { Set-IniValues -Path $path -Section $first.Section -Values $put }
            if ($drop.Count) { Remove-IniValues -Path $path -Section $first.Section -Keys $drop }
            $restored += $g.Count
        }
        Write-HudOk "Put back $restored RTSS settings"

        # 6. Bring back the v1 overlays that were moved aside.
        $back = 0
        foreach ($name in @($data.LegacyFiles) | Where-Object { $_ }) {
            $src = Join-Path $chosen.FullName ('Plugins\Client\Overlays\' + $name)
            $dst = Join-Path $overlayDir $name
            if ((Test-Path -LiteralPath $src) -and -not (Test-Path -LiteralPath $dst)) { Copy-Item -LiteralPath $src -Destination $dst; $back++ }
        }
        if ($back) { Write-HudOk "Restored $back old overlay files" }

        # 7. Mark the backup as used, so a later install records afresh.
        if ($chosen.Name -notlike '*-restored') {
            Rename-Item -LiteralPath $chosen.FullName -NewName ($chosen.Name + '-restored')
            Write-HudOk "Backup kept as $($chosen.Name)-restored"
        }
    }

    if ($NoRestart) { Write-HudWarn 'RTSS was not restarted (-NoRestart).' }
    elseif ($wasRunning) { Start-Rtss -RtssPath $rtss; Write-HudOk 'RTSS restarted' }

    Write-Host ''
    Write-HudOk 'The Modern HUD has been removed.'
    Wait-ForEnter
    exit 0
}
catch {
    Write-Host ''
    Write-HudFail $_.Exception.Message
    Wait-ForEnter
    exit 1
}
