#Requires -Version 5.1
<#
.SYNOPSIS
    Installs (or updates) the RTSS Modern HUD Suite.

.DESCRIPTION
    1. Finds RivaTuner Statistics Server (RTSS).
    2. Builds the HUD from config\hud.config.psd1, styles\ and themes\.
    3. Closes RTSS. It must be restarted to load new hotkeys and overlays.
    4. Remembers your current RTSS settings, the first time only, so that
       uninstall.bat can put them back.
    5. Moves the old v1 overlays of this project out of the way.
    6. Copies the new overlays into RTSS\Plugins\Client\Overlays.
    7. Sets the hotkeys, the start-up overlay and the OSD options, and makes
       sure the Overlay Editor and Hotkey Handler plugins are enabled.
    8. Starts RTSS again and prints your hotkeys.

    Only the settings listed in step 7 are changed. Everything else in your
    RTSS configuration is left exactly as it was.

    Running it again after editing config\hud.config.psd1 rebuilds and
    redeploys. That is how you apply changes.

.PARAMETER RtssPath
    RTSS installation folder. Normally detected automatically.

.PARAMETER FpsLimit
    Also set the RTSS framerate limit, e.g. 144. 0 turns the limit off.
    Leave out to keep your current limit.

.PARAMETER KeepLegacy
    Do not remove the overlays installed by version 1 of this project.

.PARAMETER NoRestart
    Do not close or start RTSS. The changes take effect the next time RTSS
    starts.

.PARAMETER Silent
    No questions, no "press Enter" at the end. For scripts.

.PARAMETER ConfigPath
    Use a different settings file instead of config\hud.config.psd1.

.EXAMPLE
    .\install.ps1
    Normal install or update.

.EXAMPLE
    .\install.ps1 -FpsLimit 141
    Install and cap the framerate at 141 FPS.
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$RtssPath = '',
    [int]$FpsLimit = -1,
    [switch]$KeepLegacy,
    [switch]$NoRestart,
    [switch]$Silent,
    [string]$ConfigPath = '',
    # Internal: set when this script relaunched itself as Administrator.
    [switch]$Elevated
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$RepoRoot = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $RepoRoot 'lib\ModernHud.psm1') -Force -DisableNameChecking

$Prefix = Get-HudFilePrefix

# Files version 1 of this project copied into the Overlays folder. They are
# moved into the backup folder (not deleted) unless -KeepLegacy is used.
$LegacyNames = @(
    'Arctic-Edge-TopCenter', 'Legion-RTX3070-130FPS', 'Legion-Stealth-Arctic',
    'Legion-Tactical-Amber', 'Legion-TopCenter-Bar', 'Legion-TopCenter-XL',
    'Neon-Circuit-Compact', 'Neon-Memory-Focus', 'Violet-Performance-Graphs'
)

# RTSS config files this installer edits, relative to the RTSS folder.
$HotkeyCfg = 'Plugins\Client\HotkeyHandler.cfg'
$EditorCfg = 'Plugins\Client\OverlayEditor.cfg'
$GlobalProfile = 'Profiles\Global'
$MainConfig = 'Profiles\Config'

function Wait-ForEnter {
    # Keep the Administrator window open so the result can be read.
    if ($Elevated -and -not $Silent) { [void](Read-Host "`nPress Enter to close this window") }
}

try {
    Write-Host ''
    Write-Host '==================================================================' -ForegroundColor Cyan
    Write-Host '   RTSS Modern HUD Suite - installer' -ForegroundColor White
    Write-Host '==================================================================' -ForegroundColor Cyan
    Write-Host ''

    #region ------------------------------------------------------------ 1. Find RTSS
    $rtss = Find-RtssPath -SuggestedPath $RtssPath -RepoRoot $RepoRoot
    if (-not $rtss) {
        if ($Silent) { throw 'RivaTuner Statistics Server was not found. Pass its folder with -RtssPath.' }
        Write-HudWarn 'RivaTuner Statistics Server was not found automatically.'
        Write-Host '    Install it from https://www.guru3d.com/download/rtss-rivatuner-statistics-server-download/'
        Write-Host '    or type the folder that contains RTSS.exe.'
        while (-not $rtss) {
            $answer = Read-Host 'RTSS folder (empty to cancel)'
            if ([string]::IsNullOrWhiteSpace($answer)) { throw 'Cancelled.' }
            $rtss = Find-RtssPath -SuggestedPath $answer.Trim().Trim('"')
            if (-not $rtss) { Write-HudFail "RTSS.exe is not in '$answer'." }
        }
    }
    Write-HudOk "RTSS found: $rtss"
    #endregion

    #region ------------------------------------------------------------ 2. Administrator rights
    $running = @(Get-RtssProcess).Count -gt 0
    $needAdmin = (-not (Test-FolderWritable -Path $rtss)) -or ($running -and -not $NoRestart)
    if ($needAdmin -and -not (Test-IsAdmin)) {
        if ($Elevated) { throw 'Still no Administrator rights after relaunching. Right-click install.bat and choose "Run as administrator".' }
        Write-HudStep 'RTSS runs as Administrator, so the installer needs Administrator rights to restart it.'
        Write-HudStep 'Windows will ask for permission; the installer continues in a new window.'
        $params = @{}
        foreach ($k in $PSBoundParameters.Keys) { $params[$k] = $PSBoundParameters[$k] }
        $params['RtssPath'] = $rtss
        $code = Invoke-HudElevated -ScriptPath $PSCommandPath -Parameters $params
        if ($code -eq 0) { Write-HudOk 'Installation finished (see the Administrator window for details).' }
        else { Write-HudFail "Installation failed in the Administrator window (exit code $code)." }
        exit $code
    }
    #endregion

    #region ------------------------------------------------------------ 3. Build
    Write-HudStep 'Building the HUD from your settings...'
    $buildArgs = @{ RtssPath = $rtss; FpsLimitHint = $FpsLimit }
    if ($ConfigPath) { $buildArgs['ConfigPath'] = $ConfigPath }
    $build = & (Join-Path $PSScriptRoot 'build.ps1') @buildArgs
    #endregion

    #region ------------------------------------------------------------ 4. Close RTSS
    $wasRunning = $false
    if (-not $NoRestart) {
        Write-HudStep 'Closing RTSS so it can load the new files when it starts again...'
        $wasRunning = Stop-Rtss
    }
    #endregion

    #region ------------------------------------------------------------ 5. Backup and change record
    # The FIRST install creates Backup_ModernHUD_<date> with:
    #   - full copies of the RTSS files we edit (a safety net)
    #   - install-record.psd1: the original value of every setting we change
    # Later runs (updates, switch-hud) add to the same record, so uninstall
    # always returns to the settings from before the very first install.
    $backup = Get-ChildItem -LiteralPath $rtss -Directory -Filter 'Backup_ModernHUD_*' |
        Where-Object { $_.Name -notlike '*-restored' -and (Test-Path -LiteralPath (Join-Path $_.FullName 'install-record.psd1')) } |
        Sort-Object Name -Descending | Select-Object -First 1
    $record = New-Object System.Collections.Generic.List[object]
    $legacyMoved = New-Object System.Collections.Generic.List[string]
    if ($backup) {
        $backupDir = $backup.FullName
        $data = Import-PowerShellDataFile -LiteralPath (Join-Path $backupDir 'install-record.psd1')
        foreach ($e in @($data.Settings)) { if ($e) { $record.Add($e) } }
        foreach ($f in @($data.LegacyFiles)) { if ($f) { $legacyMoved.Add($f) } }
        Write-HudOk "Your original RTSS settings are already saved in $($backup.Name)"
    } else {
        $backupDir = Join-Path $rtss ('Backup_ModernHUD_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
        foreach ($rel in $HotkeyCfg, $EditorCfg, $GlobalProfile, $MainConfig) {
            $src = Join-Path $rtss $rel
            if (Test-Path -LiteralPath $src) {
                $dst = Join-Path $backupDir $rel
                New-Item -ItemType Directory -Path (Split-Path -Parent $dst) -Force | Out-Null
                Copy-Item -LiteralPath $src -Destination $dst -Force
            }
        }
        New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
        Write-HudOk "Saved your current RTSS settings to $(Split-Path -Leaf $backupDir)"
    }

    function Save-Record {
        $settings = @($record | ForEach-Object { $_ })
        $text = @(
            '# Written by install.ps1 (RTSS Modern HUD Suite). uninstall.ps1 reads this'
            '# file to put back every setting the installer changed. Do not edit.'
            (ConvertTo-Psd1Text -Value @{ Settings = $settings; LegacyFiles = @($legacyMoved | ForEach-Object { $_ }) })
        ) -join "`r`n"
        Write-AnsiLines -Path (Join-Path $backupDir 'install-record.psd1') -Lines @($text)
    }

    function Set-RecordedValues([string]$RelPath, [string]$Section, [System.Collections.IDictionary]$Values) {
        # Record each key's value from before the first change, then set it.
        $path = Join-Path $rtss $RelPath
        foreach ($k in $Values.Keys) {
            $known = $record | Where-Object { $_.File -eq $RelPath -and $_.Section -eq $Section -and $_.Key -eq $k }
            if (-not $known) {
                $old = Get-IniValue -Path $path -Section $Section -Key $k
                $record.Add(@{ File = $RelPath; Section = $Section; Key = $k; Existed = ($null -ne $old); Value = [string]$old })
            }
        }
        Save-Record
        Set-IniValues -Path $path -Section $Section -Values $Values
    }
    Save-Record
    #endregion

    #region ------------------------------------------------------------ 6. Old v1 overlays
    $overlayDir = Join-Path $rtss 'Plugins\Client\Overlays'
    New-Item -ItemType Directory -Path $overlayDir -Force | Out-Null
    if (-not $KeepLegacy) {
        $moved = 0
        foreach ($name in $LegacyNames) {
            foreach ($ext in '.ovl', '.ovx') {
                $file = Join-Path $overlayDir ($name + $ext)
                if (Test-Path -LiteralPath $file) {
                    $dst = Join-Path $backupDir ('Plugins\Client\Overlays\' + $name + $ext)
                    New-Item -ItemType Directory -Path (Split-Path -Parent $dst) -Force | Out-Null
                    Move-Item -LiteralPath $file -Destination $dst -Force
                    if (-not $legacyMoved.Contains($name + $ext)) { $legacyMoved.Add($name + $ext) }
                    $moved++
                }
            }
        }
        Save-Record
        if ($moved) { Write-HudOk "Moved $moved old v1 overlay files into the backup folder" }
    }
    #endregion

    #region ------------------------------------------------------------ 7. Copy the new overlays
    # Stop any running AutoScale watcher before replacing the page files.
    Stop-HudWatcher
    # Remove what a previous install of this suite deployed, then copy the
    # fresh build. Only files starting with "ModernHUD" are touched.
    Get-ChildItem -LiteralPath $overlayDir -Filter "$Prefix-*.ovl" -File | Remove-Item -Force
    $pageDir = Join-Path $overlayDir $build.PageDir
    if (Test-Path -LiteralPath $pageDir) { Remove-Item -LiteralPath $pageDir -Recurse -Force }
    Get-ChildItem -LiteralPath $build.OutputDir | Copy-Item -Destination $overlayDir -Recurse -Force
    $watcherDst = Join-Path $pageDir 'Watch-Resolution.ps1'
    if ($build.AutoScale) {
        $watcherSrc = Join-Path $RepoRoot 'tools\Watch-Resolution.ps1'
        if (Test-Path -LiteralPath $watcherSrc) {
            Copy-Item -LiteralPath $watcherSrc -Destination $watcherDst -Force
        }
        Grant-HudPageDirAccess -Path $pageDir
    }
    $count = (Get-ChildItem -LiteralPath $build.OutputDir -Recurse -File).Count
    Write-HudOk "Copied $count files to Plugins\Client\Overlays"
    #endregion

    #region ------------------------------------------------------------ 8. RTSS settings
    $hk = $build.Hotkeys

    # Warn when one of our keys is already used by another RTSS hotkey.
    $ours = @('OSDToggleHotkey', 'LimiterToggleHotkey', 'OVM1Hotkey', 'OVM2Hotkey', 'OVM3Hotkey', 'OVM4Hotkey')
    $current = Get-IniSection -Path (Join-Path $rtss $HotkeyCfg) -Section 'Settings'
    foreach ($key in $current.Keys) {
        if ($key -notmatch 'Hotkey$' -or $ours -contains $key) { continue }
        $code = ([string]$current[$key]).Trim().ToUpperInvariant().PadLeft(8, '0')
        if ($code -eq '00000000') { continue }
        foreach ($h in $hk.Values) {
            if ($h.Code -eq $code) {
                Write-HudWarn "$($h.Text) ($($h.Name)) is also RTSS's $key. Change one of them, or both actions will happen."
            }
        }
    }

    # Hotkey Handler: four overlay-message slots + hide/show + limiter.
    $hotkeys = [ordered]@{
        OSDToggleHotkey     = $hk['HideShow'].Code
        LimiterToggleHotkey = $hk['Limiter'].Code
    }
    for ($i = 1; $i -le 3; $i++) {
        $deck = $build.Decks | Where-Object { $_.Number -eq $i }
        if ($deck) {
            $hotkeys["OVM${i}Hotkey"]  = $hk["Favourite$i"].Code
            $hotkeys["OVM${i}Desc"]    = "$Prefix - $($deck.StyleName)"
            $hotkeys["OVM${i}Message"] = 'Load'                 # load an overlay file
            $hotkeys["OVM${i}Layer"]   = ''
            $hotkeys["OVM${i}Params"]  = $deck.File
        } else {
            # Fewer than three favourites: switch the spare slot off.
            $hotkeys["OVM${i}Hotkey"]  = '00000000'
            $hotkeys["OVM${i}Desc"]    = ''
            $hotkeys["OVM${i}Message"] = ''
            $hotkeys["OVM${i}Layer"]   = ''
            $hotkeys["OVM${i}Params"]  = ''
        }
    }
    # NextTextLine with an empty layer moves every layer's page file to its
    # next line together, which shows the next style (see build.ps1).
    $hotkeys['OVM4Hotkey']  = $hk['NextStyle'].Code
    $hotkeys['OVM4Desc']    = "$Prefix - next style"
    $hotkeys['OVM4Message'] = 'NextTextLine'
    $hotkeys['OVM4Layer']   = ''
    $hotkeys['OVM4Params']  = ''
    Set-RecordedValues $HotkeyCfg 'Settings' $hotkeys

    # Overlay Editor: start on favourite 1.
    Set-RecordedValues $EditorCfg 'Settings' ([ordered]@{ Layout = $build.Decks[0].File })

    # RTSS itself: enable both plugins (fresh RTSS installs ship them off).
    Set-RecordedValues $MainConfig 'Plugins' ([ordered]@{ 'OverlayEditor.dll' = '1'; 'HotkeyHandler.dll' = '1' })

    # On-screen display: turn the OSD on, and turn off RTSS's classic text
    # background, fill and frametime history. The HUD draws its own; leaving
    # them on adds a dark box behind it.
    Set-RecordedValues $GlobalProfile 'OSD' ([ordered]@{ EnableOSD = '1'; EnableBgnd = '0'; EnableFill = '0'; EnableFrametimeHistory = '0' })

    if ($FpsLimit -ge 0) {
        Set-RecordedValues $GlobalProfile 'Framerate' ([ordered]@{ Limit = [string]$FpsLimit })
        if ($FpsLimit -eq 0) { Write-HudOk 'Framerate limit turned off' } else { Write-HudOk "Framerate limit set to $FpsLimit FPS" }
    }
    Write-HudOk 'Hotkeys, start-up overlay and OSD options set'
    #endregion

    #region ------------------------------------------------------------ 9. Start RTSS and AutoScale watcher
    if ($NoRestart) {
        Write-HudWarn 'RTSS was not restarted (-NoRestart). Restart it to see the changes.'
    } else {
        Start-Rtss -RtssPath $rtss
        if ($wasRunning) { Write-HudOk 'RTSS restarted' } else { Write-HudOk 'RTSS started' }
    }
    if ($build.AutoScale) {
        if (Register-HudWatcherTask -ScriptPath $watcherDst) {
            Write-HudOk 'AutoScale watcher registered to start with Windows (720p / 1080p / 1200p / 1440p / 4K)'
        } else {
            Write-HudWarn 'Could not register the AutoScale logon task; you can still run Watch-Resolution.ps1 manually.'
        }
        if (-not $NoRestart) {
            Start-HudWatcher -ScriptPath $watcherDst
            Write-HudOk 'AutoScale watcher started in the background'
        }
    } else {
        Unregister-HudWatcherTask
    }
    #endregion

    #region ------------------------------------------------------------ 10. Cheat sheet
    Write-Host ''
    Write-Host '------------------------------------------------------------------' -ForegroundColor Cyan
    Write-Host '  Installed. In any game:' -ForegroundColor Green
    Write-Host ''
    foreach ($d in $build.Decks) {
        $key = $hk["Favourite$($d.Number)"].Text
        if ($key -ne 'None') { Write-Host ('    {0,-16} {1}' -f $key, $d.StyleName) }
    }
    $styleNames = @{}
    foreach ($s in $build.Styles) { $styleNames[$s.Id] = $s.Name }
    if ($hk['NextStyle'].Text -ne 'None') { Write-Host ('    {0,-16} next style ({1} in the cycle)' -f $hk['NextStyle'].Text, $build.Cycle.Count) }
    if ($hk['HideShow'].Text -ne 'None') { Write-Host ('    {0,-16} hide / show the HUD' -f $hk['HideShow'].Text) }
    if ($hk['Limiter'].Text -ne 'None') { Write-Host ('    {0,-16} framerate limiter on / off' -f $hk['Limiter'].Text) }
    Write-Host ''
    Write-Host ('  Cycle: ' + (($build.Cycle | ForEach-Object { $styleNames[$_] }) -join ' > ')) -ForegroundColor DarkGray
    Write-Host '  Personalise: edit config\hud.config.psd1, then run install.bat again,' -ForegroundColor DarkGray
    Write-Host '  or use scripts\switch-hud.bat. Undo everything: uninstall.bat' -ForegroundColor DarkGray
    Write-Host '------------------------------------------------------------------' -ForegroundColor Cyan
    #endregion

    Wait-ForEnter
    exit 0
}
catch {
    Write-Host ''
    Write-HudFail $_.Exception.Message
    if ($_.InvocationInfo -and $_.InvocationInfo.ScriptName) {
        Write-Host ("    at {0}:{1}" -f (Split-Path -Leaf $_.InvocationInfo.ScriptName), $_.InvocationInfo.ScriptLineNumber) -ForegroundColor DarkGray
    }
    Wait-ForEnter
    exit 1
}
