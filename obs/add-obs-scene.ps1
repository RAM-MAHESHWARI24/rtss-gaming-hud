#Requires -Version 5.1
<#
.SYNOPSIS
    Adds a ready-made "ModernHUD Gaming" scene to your existing OBS Studio
    setup: game capture, a round webcam bottom left, and a hidden guest cam.

.DESCRIPTION
    Optional extra for the RTSS Modern HUD Suite. The HUD installer never
    runs this; run it yourself if you stream or record with OBS.

    1. Finds OBS's settings and your current scene collection.
       OBS must be closed: it rewrites the collection file when it exits,
       which would throw away the new scene.
    2. Backs the collection file up next to itself (*.modernhud-backup).
    3. Makes a circle mask that fits your OBS canvas from CircularMask.png
       and saves it in OBS's settings folder (so deleting this repo later
       doesn't break the scene).
    4. Adds these to the collection (all names start with "ModernHUD"):
         ModernHUD Gaming        the scene to stream or record
           Game Capture          any full-screen game; the RTSS HUD is drawn
                                 inside the game, so it shows up on stream
           Display Capture       the desktop, under Game Capture, so the scene is never black;
                                 a game covers it once Game Capture hooks it
           Camera                round webcam, bottom left (the HUD styles
                                 sit at the top and the right)
           Guest Camera          bottom right, hidden; show it when you have a guest and
                                 pick their camera in its source
         ModernHUD Camera / ModernHUD Guest Camera
                                 helper scenes that cut the webcams round
    5. If the Face Tracker plugin (obs-face-tracker) is installed, adds it to
       the webcam so your face stays centred in the circle.

    Your other scenes, sources and settings are not touched. Run it again to
    rebuild the scene; run it with -Remove to take everything back out.

.PARAMETER Camera
    Part of the webcam's name to use, e.g. "Logitech". Default: the first
    camera Windows lists. You can always change it later in OBS.

.PARAMETER Size
    Diameter of the round camera as a percentage of the canvas height.
    Default 25.

.PARAMETER ObsConfigDir
    OBS's settings folder. Default: %APPDATA%\obs-studio, or the portable
    config folder if -ObsPath points to a portable OBS.

.PARAMETER ObsPath
    OBS install folder, only used to look for the Face Tracker plugin and
    portable mode. Normally detected automatically.

.PARAMETER Collection
    Scene collection file name (e.g. "Untitled.json"). Default: the one OBS
    had open last.

.PARAMETER Remove
    Remove everything this script added (the scenes, sources and the mask).

.EXAMPLE
    .\add-obs-scene.ps1

.EXAMPLE
    .\add-obs-scene.ps1 -Camera "Logitech" -Size 30

.EXAMPLE
    .\add-obs-scene.ps1 -Remove
#>
[CmdletBinding()]
param(
    [string]$Camera = '',
    [ValidateRange(5, 60)][int]$Size = 25,
    [string]$ObsConfigDir = '',
    [string]$ObsPath = '',
    [string]$Collection = '',
    [switch]$Remove
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
Add-Type -AssemblyName System.Drawing

$Prefix = 'ModernHUD '
$SceneName = 'ModernHUD Gaming'
# The id OBS gives its main canvas ("libobs.main" in hex), used by OBS 31+.
$MainCanvas = '6c69626f-6273-4c00-9d88-c5136d61696e'

function Write-Step([string]$m) { Write-Host "[*] $m" -ForegroundColor Cyan }
function Write-Ok([string]$m)   { Write-Host "[OK] $m" -ForegroundColor Green }
function Write-Warn2([string]$m) { Write-Host "[!] $m" -ForegroundColor Yellow }

# ---------------------------------------------------------------- find OBS
function Find-ObsPath {
    if ($ObsPath) { return $ObsPath }
    foreach ($k in 'HKLM:\SOFTWARE\OBS Studio', 'HKLM:\SOFTWARE\WOW6432Node\OBS Studio') {
        $v = (Get-ItemProperty $k -ErrorAction SilentlyContinue).'(default)'
        if ($v -and (Test-Path $v)) { return $v }
    }
    $un = Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall' -ErrorAction SilentlyContinue |
        ForEach-Object { Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue } |
        Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -like 'OBS Studio*' } | Select-Object -First 1
    if ($un -and $un.PSObject.Properties['InstallLocation'] -and $un.InstallLocation) { return $un.InstallLocation }
    $p = Get-Process obs64 -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($p -and $p.Path) { return (Split-Path (Split-Path (Split-Path $p.Path))) }
    foreach ($c in "$env:ProgramFiles\obs-studio", "${env:ProgramFiles(x86)}\obs-studio") { if (Test-Path $c) { return $c } }
    return ''
}

$obsDir = Find-ObsPath
if (-not $ObsConfigDir) {
    if ($obsDir -and ((Test-Path (Join-Path $obsDir 'portable_mode.txt')) -or (Test-Path (Join-Path $obsDir 'obs_portable_mode.txt')))) {
        $ObsConfigDir = Join-Path $obsDir 'config\obs-studio'
    } else { $ObsConfigDir = Join-Path $env:APPDATA 'obs-studio' }
}
if (-not (Test-Path (Join-Path $ObsConfigDir 'basic\scenes'))) {
    throw "No OBS settings found in $ObsConfigDir. Start OBS once (so it creates them), close it, and run this again."
}
if (Get-Process obs64, obs32, obs -ErrorAction SilentlyContinue) {
    throw 'OBS is running. Close OBS first: it saves its scenes when it exits and would overwrite the change.'
}

# Which collection and profile OBS had open: [Basic] in user.ini (OBS 31+)
# or global.ini (older).
function Get-ObsBasicValue([string]$Key) {
    foreach ($f in 'user.ini', 'global.ini') {
        $p = Join-Path $ObsConfigDir $f
        if (-not (Test-Path $p)) { continue }
        $inBasic = $false
        foreach ($line in [IO.File]::ReadAllLines($p)) {
            if ($line -match '^\s*\[(.+)\]') { $inBasic = ($Matches[1] -eq 'Basic'); continue }
            if ($inBasic -and $line -match "^\s*$Key\s*=\s*(.*)$") { return $Matches[1].Trim() }
        }
    }
    return ''
}
if (-not $Collection) { $Collection = Get-ObsBasicValue 'SceneCollectionFile' }
if (-not $Collection) { $Collection = 'Untitled.json' }
if ($Collection -notlike '*.json') { $Collection += '.json' }
$collPath = Join-Path $ObsConfigDir "basic\scenes\$Collection"
if (-not (Test-Path $collPath)) { throw "Scene collection not found: $collPath" }

# Canvas size from the profile, so the camera lands in the same place on any
# resolution.
$W = 1920; $H = 1080
$profDir = Get-ObsBasicValue 'ProfileDir'
$basicIni = Join-Path $ObsConfigDir "basic\profiles\$profDir\basic.ini"
if ($profDir -and (Test-Path $basicIni)) {
    $txt = [IO.File]::ReadAllText($basicIni)
    if ($txt -match '(?m)^BaseCX=(\d+)') { $W = [int]$Matches[1] }
    if ($txt -match '(?m)^BaseCY=(\d+)') { $H = [int]$Matches[1] }
}
Write-Ok "OBS settings: $ObsConfigDir (collection $Collection, canvas ${W}x$H)"

# ------------------------------------------------------- load and back up
$utf8 = New-Object System.Text.UTF8Encoding($false)
$json = [IO.File]::ReadAllText($collPath, $utf8) | ConvertFrom-Json
$backup = "$collPath.modernhud-backup"
Copy-Item $collPath $backup -Force
Write-Ok "Backup: $backup"

# Take out anything an earlier run added, so running again rebuilds cleanly.
$json.sources = @($json.sources | Where-Object { -not $_.name.StartsWith($Prefix) -and $_.name -ne $SceneName })
$json.scene_order = @($json.scene_order | Where-Object { -not $_.name.StartsWith($Prefix) -and $_.name -ne $SceneName })
$maskDir = Join-Path $ObsConfigDir 'ModernHUD'

if ($Remove) {
    if ($json.current_scene -like "$Prefix*" -or $json.current_scene -eq $SceneName) {
        $json.current_scene = $json.scene_order[0].name; $json.current_program_scene = $json.current_scene
    }
    [IO.File]::WriteAllText($collPath, ($json | ConvertTo-Json -Depth 100), $utf8)
    if (Test-Path $maskDir) { Remove-Item $maskDir -Recurse -Force }
    Write-Ok "Removed the ModernHUD scenes from $Collection. Start OBS to check."
    return
}
if ($json.scene_order.Count -eq 0) { throw 'This collection has no scenes yet. Add one in OBS first, close OBS, and run this again.' }

# ------------------------------------------------------------- the mask
# CircularMask.png is a white circle on black. OBS stretches a mask over the
# whole scene, so a fixed picture would come out oval on other canvas
# shapes. Instead the circle is cut out and redrawn as a true circle in the
# middle of a canvas-sized picture. White = visible, black = transparent.
$S = [int][Math]::Round(0.8 * $H)          # circle size inside the helper scene
$src = [System.Drawing.Bitmap]::FromFile((Join-Path $PSScriptRoot 'CircularMask.png'))
$x0 = $src.Width; $x1 = 0; $y0 = $src.Height; $y1 = 0
for ($y = 0; $y -lt $src.Height; $y += 2) {
    for ($x = 0; $x -lt $src.Width; $x += 2) {
        if ($src.GetPixel($x, $y).R -gt 128) {
            if ($x -lt $x0) { $x0 = $x }; if ($x -gt $x1) { $x1 = $x }
            if ($y -lt $y0) { $y0 = $y }; if ($y -gt $y1) { $y1 = $y }
        }
    }
}
$mask = New-Object System.Drawing.Bitmap($W, $H)
$g = [System.Drawing.Graphics]::FromImage($mask)
$g.Clear([System.Drawing.Color]::Black)
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$g.DrawImage($src, (New-Object System.Drawing.Rectangle([int](($W - $S) / 2), [int](($H - $S) / 2), $S, $S)),
    (New-Object System.Drawing.Rectangle($x0, $y0, ($x1 - $x0 + 2), ($y1 - $y0 + 2))), [System.Drawing.GraphicsUnit]::Pixel)
$g.Dispose(); $src.Dispose()
New-Item -ItemType Directory -Force $maskDir | Out-Null
$maskPath = Join-Path $maskDir "CircularMask-${W}x$H.png"
$mask.Save($maskPath, [System.Drawing.Imaging.ImageFormat]::Png); $mask.Dispose()
Write-Ok "Circle mask: $maskPath"

# ------------------------------------------------------------- the webcam
# OBS stores a webcam as "Name:" + its device path, with '#' written as
# "#22" and ':' as "#3A".
$cams = @(Get-PnpDevice -Class Camera, Image -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'OK' })
if ($Camera) { $cams = @($cams | Where-Object { $_.FriendlyName -like "*$Camera*" }) }
$camId = ''
if ($cams.Count -gt 0) {
    $c = $cams[0]
    $path = '\\?\' + ($c.InstanceId.ToLower() -replace '\\', '#') + '#{65e8773d-8f56-11d0-a3b9-00a0c9223196}\global'
    $camId = $c.FriendlyName + ':' + ($path.Replace('#', '#22').Replace(':', '#3A'))
    Write-Ok "Webcam: $($c.FriendlyName)"
} else {
    Write-Warn2 'No webcam found. The camera source is added empty: pick your camera in its properties in OBS.'
}

# --------------------------------------------------------- build sources
function New-Uuid { return [guid]::NewGuid().ToString() }
function New-ObsSource([string]$Name, [string]$Id, [hashtable]$Settings, [object[]]$Filters = @()) {
    $s = [ordered]@{
        name = $Name; uuid = (New-Uuid); id = $Id; versioned_id = $Id
        settings = $Settings; mixers = 0; sync = 0; flags = 0; volume = 1.0; balance = 0.5
        enabled = $true; muted = $false; 'push-to-mute' = $false; 'push-to-mute-delay' = 0
        'push-to-talk' = $false; 'push-to-talk-delay' = 0; hotkeys = @{}
        deinterlace_mode = 0; deinterlace_field_order = 0; monitoring_type = 0
        monitoring_enabled = $false; private_settings = @{}
    }
    if ($Id -eq 'scene') { $s.canvas_uuid = $MainCanvas }
    if ($Filters.Count -gt 0) { $s.filters = $Filters }
    return $s
}
function New-ObsFilter([string]$Name, [string]$Id, [string]$VersionedId, [hashtable]$Settings) {
    $f = New-ObsSource $Name $Id $Settings
    $f.versioned_id = $VersionedId; $f.Remove('canvas_uuid')
    return $f
}
# A scene item. Align 5 = top left, 0 = centre. bounds_type 3 = "scale to
# outer bounds" (fill the box, cropping the overflow).
function New-ObsItem($Source, [int]$ItemId, [double]$X, [double]$Y, [bool]$Visible = $true, [hashtable]$Extra = @{}) {
    $i = [ordered]@{
        name = $Source.name; source_uuid = $Source.uuid; visible = $Visible; locked = $false; rot = 0.0
        align = 5; bounds_type = 0; bounds_align = 0; bounds_crop = $false
        crop_left = 0; crop_top = 0; crop_right = 0; crop_bottom = 0; id = $ItemId; group_item_backup = $false
        pos = @{ x = $X; y = $Y }; scale = @{ x = 1.0; y = 1.0 }; bounds = @{ x = 0.0; y = 0.0 }
        scale_filter = 'disable'; blend_method = 'default'; blend_type = 'normal'
        show_transition = @{ duration = 300 }; hide_transition = @{ duration = 300 }; private_settings = @{}
    }
    foreach ($k in $Extra.Keys) { $i[$k] = $Extra[$k] }
    return $i
}
function New-ObsScene([string]$Name, [object[]]$Items, [object[]]$Filters = @()) {
    $hk = [ordered]@{ 'OBSBasic.SelectScene' = @() }
    foreach ($it in $Items) { $hk["libobs.show_scene_item.$($it.id)"] = @(); $hk["libobs.hide_scene_item.$($it.id)"] = @() }
    $s = New-ObsSource $Name 'scene' @{ id_counter = $Items.Count; custom_size = $false; items = $Items } $Filters
    $s.hotkeys = $hk
    return $s
}

$camFilters = @()
$faceTracker = $false
foreach ($d in @(if ($obsDir) { Join-Path $obsDir 'obs-plugins\64bit\obs-face-tracker.dll' }) + "$env:ProgramData\obs-studio\plugins\obs-face-tracker\bin\64bit\obs-face-tracker.dll") {
    if ($d -and (Test-Path $d)) { $faceTracker = $true }
}
if ($faceTracker) {
    $camFilters += New-ObsFilter 'Face Tracker' 'face_tracker_filter' 'face_tracker_filter' @{ aspect = '1:1' }
    Write-Ok 'Face Tracker plugin found: the webcam follows your face.'
}
# Windows lets only one source use a webcam at a time. If the collection
# already has a source for this camera, the new scene shows that one
# (a source can be in many scenes) instead of opening the camera twice.
$webcam = $null
if ($camId) {
    $webcam = $json.sources | Where-Object {
        $_.id -eq 'dshow_input' -and $_.settings.PSObject.Properties['video_device_id'] -and $_.settings.video_device_id -eq $camId
    } | Select-Object -First 1
}
$newSources = @()
if ($webcam) {
    Write-Ok "Using your existing webcam source '$($webcam.name)'."
} else {
    $webcam = New-ObsSource "${Prefix}Webcam" 'dshow_input' @{ video_device_id = $camId; last_video_device_id = $camId } $camFilters
    $webcam.mixers = 255
    $newSources += $webcam
}
$guestcam = New-ObsSource "${Prefix}Guest Webcam" 'dshow_input' @{}
$guestcam.mixers = 255
$game = New-ObsSource "${Prefix}Game Capture" 'game_capture' @{ capture_mode = 'any_fullscreen'; capture_overlays = $true }
# Display Capture needs a monitor id. Copy it from an existing Display
# Capture if there is one; otherwise build it from the first monitor the
# way Windows reports it (\?\DISPLAY#MODEL#instance#{monitor class}).
$monId = ''
$oldDisp = $json.sources | Where-Object { $_.id -eq 'monitor_capture' -and $_.settings.PSObject.Properties['monitor_id'] } | Select-Object -First 1
if ($oldDisp) { $monId = $oldDisp.settings.monitor_id }
else {
    $mon = Get-PnpDevice -Class Monitor -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'OK' } | Select-Object -First 1
    if ($mon) {
        $parts = $mon.InstanceId -split '\'
        if ($parts.Count -eq 3) {
            $inst = $parts[2].ToLower() -replace 'uid(\d+)$', 'UID$1'
            $monId = '\?\DISPLAY#' + $parts[1].ToUpper() + '#' + $inst + '#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}'
        }
    }
}
$display = New-ObsSource "${Prefix}Display Capture" 'monitor_capture' @{ capture_cursor = $true; monitor_id = $monId }

# Helper scenes: the webcam fills a centred S x S square, cut round by the
# mask.
$fill = @{ align = 0; bounds_type = 3; bounds_align = 0; bounds_crop = $true; bounds = @{ x = [double]$S; y = [double]$S } }
$maskFilter = { New-ObsFilter 'Circle Mask' 'mask_filter' 'mask_filter_v2' @{ image_path = ($maskPath -replace '\\', '/'); type = 'mask_color_filter.effect' } }
$camScene = New-ObsScene "${Prefix}Camera" @((New-ObsItem $webcam 1 ($W / 2) ($H / 2) $true $fill)) @(& $maskFilter)
$guestScene = New-ObsScene "${Prefix}Guest Camera" @((New-ObsItem $guestcam 1 ($W / 2) ($H / 2) $true $fill)) @(& $maskFilter)

# Main scene: crop the helper scenes to their circle and shrink them to the
# chosen size, host in the bottom-left corner, guest in the bottom-right corner, flush
# to the edges.
$D = [Math]::Round($H * $Size / 100.0); $m = 0
$k = $D / $S
$crop = @{ crop_left = [int](($W - $S) / 2); crop_right = [int]($W - $S - [int](($W - $S) / 2)); crop_top = [int](($H - $S) / 2); crop_bottom = [int]($H - $S - [int](($H - $S) / 2)); scale = @{ x = $k; y = $k } }
$main = New-ObsScene $SceneName @(
    # Display Capture under Game Capture: you see the desktop until a
    # full-screen game starts, then the game covers it.
    (New-ObsItem $display 1 0 0 $true),
    (New-ObsItem $game 2 0 0 $true),
    (New-ObsItem $camScene 3 $m ($H - $m - $D) $true $crop),
    (New-ObsItem $guestScene 4 ($W - $m - $D) ($H - $m - $D) $false $crop)
)

$json.sources = @($json.sources) + $newSources + @($guestcam, $game, $display, $camScene, $guestScene, $main)
$json.scene_order = @($json.scene_order) + @([pscustomobject]@{ name = $SceneName })
$json.current_scene = $SceneName; $json.current_program_scene = $SceneName

$out = $json | ConvertTo-Json -Depth 100
$null = $out | ConvertFrom-Json   # make sure what we write is valid JSON
[IO.File]::WriteAllText($collPath, $out, $utf8)
Write-Ok "Added the scene '$SceneName' to $Collection."
Write-Host ''
Write-Host 'Start OBS. In the new scene:'
Write-Host '  - Game Capture shows any full-screen game, HUD included.'
Write-Host '  - Guest: click the eye next to "ModernHUD Guest Camera", then pick'
Write-Host '    their camera in "ModernHUD Guest Webcam".'
Write-Host '  - Undo: close OBS and run this script with -Remove.'
