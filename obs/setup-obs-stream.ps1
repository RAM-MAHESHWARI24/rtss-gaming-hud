#Requires -Version 5.1
<#
.SYNOPSIS
    Configures OBS Studio on any Windows PC for crisp streams, clean mic
    audio, a polished circular webcam border, and isolated webcam + mic
    recording via Source Record.

.DESCRIPTION
    Optional companion to the RTSS Modern HUD Suite. Works with any OBS Studio
    installation (standard or portable, any path) and any existing scenes.
    OBS must be closed before running, because OBS overwrites its profile and
    scene files when it exits.

    What it sets up (every step can be skipped or customized):
      1. Mic audio chain (on Mic/Aux and any active mic inputs):
           - RNNoise Noise Suppression (built into OBS; cuts fan/room hum)
           - Noise Gate (rejects couch/TV/keyboard bleed between sentences)
           - Compressor (4:1, evens out quiet speech vs loud reactions)
           - Limiter (-3 dB ceiling, prevents clipping)
      2. Source Record plugin + webcam + clean mic recording:
           - Installs Exeldro's obs-source-record plugin into the proper folder
             for your OBS version (OBS 33+ ProgramData layout or OBS <=32).
           - Adds "ModernHUD Source Record" at filter index 0 of your webcam
             so it records full-frame uncropped camera video (.mkv) paired
             with ONLY your mic audio (zero game audio) whenever you stream
             or record. Great for crisp full-screen zooms and speech-to-text.
      3. Webcam mask & multiple HUD border styles:
           - Includes 5 built-in HUD styles (CyberHUD, NeonPulse,
             TacticalChamfer, GlassCard, MinimalRing) plus None, and picks up
             any custom .png overlays placed in obs\borders\.
           - Interactive menu lets you pick which overlay style to install
             (preview sheet at obs\borders\preview.png).
           - Automatically pairs each style with its matching mask shape
             (circle, chamfered octagon, or rounded glass card), renders at
             your exact OBS canvas resolution, and adopts your ModernHUD
             theme (Arctic, Neon, Amber, Violet, Mono, or custom hex).
           - Upgrades existing masked circular camera scenes (like
             "Circular Camera" or "ModernHUD Camera") or wraps a raw webcam
             item cleanly as a true 1:1 square with Lanczos scaling.
      4. Streaming / YouTube encoder & bitrate optimization:
           - Reads your active service (YouTube, Twitch, etc.) and GPU
             (NVIDIA NVENC HEVC/H.264/AV1, AMD AMF, Intel QSV, or x264),
             calculates a safe high-quality bitrate from -UploadMbps, enables
             Two-Pass Full Resolution / P6 where supported, 2s keyframes,
             160 kbps AAC Track 1, and 48 kHz sample rate.

    Backs up every edited file (*.pre-stream-setup.bak + ModernHUD snapshot).
    Run with -Remove to undo everything this script changed.

.PARAMETER UploadMbps
    Your internet upload speed in Mbps (e.g. 300). If omitted interactively,
    you are prompted once (Enter = 100 Mbps). With -Silent, defaults to 100.

.PARAMETER Theme
    Border ring colour theme: Auto (reads config\hud.config*.psd1 if found,
    else Arctic), Arctic, Neon, Amber, Violet, Mono, or None (mask only).

.PARAMETER BorderStyle
    Webcam overlay style to install: CyberHUD, NeonPulse, TacticalChamfer,
    GlassCard, MinimalRing, None, or the filename of a custom .png in
    obs\borders\. If omitted interactively, prompts with a numbered menu.
    With -Silent, defaults to CyberHUD.

.PARAMETER BorderColor
    Custom hex colour for the webcam border ring (e.g. "#00E5FF"). Overrides
    -Theme colours when set.

.PARAMETER CamSize
    Circle diameter as a percentage of canvas height (default 24).

.PARAMETER Corner
    Where to keep/place the webcam in main scenes: Keep (preserves your
    current corner inside screen bounds), TopRight, BottomLeft, BottomRight,
    or TopLeft.

.PARAMETER Camera
    Substring of your webcam source or device name (optional).

.PARAMETER Mic
    Substring of your microphone source name (optional).

.PARAMETER GateOpenDb
    Noise Gate open threshold in dB (default -32). Raise toward -26 if TV
    speakers still open the gate; lower toward -38 if soft speech is cut.

.PARAMETER GateCloseDb
    Noise Gate close threshold in dB (default -40).

.PARAMETER SourceRecordMode
    When Source Record runs: StreamingOrRecording (default), Streaming, or
    Recording.

.PARAMETER RecordDir
    Folder where Source Record writes webcam .mkv files. Defaults to your
    OBS recording folder (or Videos).

.PARAMETER StreamCodec
    Preferred streaming codec for YouTube/compatible services: Auto (default;
    picks HEVC on RTX 20+/RX 6000+/Arc, H264 otherwise), HEVC, H264, or AV1.

.PARAMETER ObsPath
    OBS install folder (auto-detected if omitted).

.PARAMETER ObsConfigDir
    OBS settings folder (auto-detected: %APPDATA%\obs-studio or portable).

.PARAMETER Profile
    OBS profile folder name (defaults to currently active profile).

.PARAMETER Collection
    Scene collection JSON name (defaults to currently active collection).

.PARAMETER PluginZipPath
    Optional local path to an obs-source-record Windows release .zip for
    offline installation.

.PARAMETER SkipMicFilters
    Skip adding microphone audio filters.

.PARAMETER SkipSourceRecord
    Skip adding Source Record filter to the webcam.

.PARAMETER SkipStreamSettings
    Skip modifying streaming encoder / bitrate / audio sample rate settings.

.PARAMETER SkipWebcamBorder
    Skip generating/upgrading the circular webcam mask and border.

.PARAMETER SkipPluginInstall
    Do not download or install obs-source-record even if missing.

.PARAMETER Remove
    Undo everything this script added/modified and restore backed-up settings.

.PARAMETER Silent
    Non-interactive mode (uses defaults without prompting).

.EXAMPLE
    .\setup-obs-stream.ps1 -UploadMbps 300 -BorderStyle CyberHUD

.EXAMPLE
    .\setup-obs-stream.ps1 -Theme Neon -BorderStyle NeonPulse -GateOpenDb -30 -GateCloseDb -38

.EXAMPLE
    .\setup-obs-stream.ps1 -Remove
#>
[CmdletBinding()]
param(
    [ValidateRange(0, 100000)][int]$UploadMbps = 0,
    [ValidateSet('Auto', 'Arctic', 'Neon', 'Amber', 'Violet', 'Mono', 'None')][string]$Theme = 'Auto',
    [string]$BorderStyle = '',
    [string]$BorderColor = '',
    [ValidateRange(5, 60)][int]$CamSize = 24,
    [ValidateSet('Keep', 'TopRight', 'BottomLeft', 'BottomRight', 'TopLeft')][string]$Corner = 'Keep',
    [string]$Camera = '',
    [string]$Mic = '',
    [ValidateRange(-96, 0)][double]$GateOpenDb = -32.0,
    [ValidateRange(-96, 0)][double]$GateCloseDb = -40.0,
    [ValidateSet('StreamingOrRecording', 'Streaming', 'Recording')][string]$SourceRecordMode = 'StreamingOrRecording',
    [string]$RecordDir = '',
    [ValidateSet('Auto', 'HEVC', 'H264', 'AV1')][string]$StreamCodec = 'Auto',
    [string]$ObsPath = '',
    [string]$ObsConfigDir = '',
    [string]$Profile = '',
    [string]$Collection = '',
    [string]$PluginZipPath = '',
    [switch]$SkipMicFilters,
    [switch]$SkipSourceRecord,
    [switch]$SkipStreamSettings,
    [switch]$SkipWebcamBorder,
    [switch]$SkipPluginInstall,
    [switch]$Remove,
    [switch]$Silent,
    [switch]$AllowRunningObs
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.IO.Compression.FileSystem

$Prefix = 'ModernHUD '
$MainCanvas = '6c69626f-6273-4c00-9d88-c5136d61696e'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-Step([string]$m)  { Write-Host "[*] $m" -ForegroundColor Cyan }
function Write-Ok([string]$m)    { Write-Host "[OK] $m" -ForegroundColor Green }
function Write-Warn2([string]$m) { Write-Host "[!] $m" -ForegroundColor Yellow }

# ---------------------------------------------------------------- helpers
function New-Uuid { return [guid]::NewGuid().ToString() }

function Test-DirWritable([string]$Dir) {
    try {
        if (-not (Test-Path -LiteralPath $Dir)) { New-Item -ItemType Directory -Path $Dir -Force | Out-Null }
        $probe = Join-Path $Dir ('.write-test-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
        [IO.File]::WriteAllText($probe, 'ok')
        Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
        return $true
    } catch { return $false }
}

function Find-ObsPath {
    if ($ObsPath -and (Test-Path -LiteralPath $ObsPath)) { return $ObsPath }
    foreach ($k in 'HKLM:\SOFTWARE\OBS Studio', 'HKLM:\SOFTWARE\WOW6432Node\OBS Studio') {
        $v = (Get-ItemProperty $k -ErrorAction SilentlyContinue).'(default)'
        if ($v -and (Test-Path -LiteralPath $v)) { return $v }
    }
    $un = Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall' -ErrorAction SilentlyContinue |
        ForEach-Object { Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue } |
        Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -like 'OBS Studio*' } |
        Select-Object -First 1
    if ($un -and $un.PSObject.Properties['InstallLocation'] -and $un.InstallLocation -and (Test-Path -LiteralPath $un.InstallLocation)) {
        return $un.InstallLocation.TrimEnd('\')
    }
    $p = Get-Process obs64, obs32, obs -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($p -and $p.Path) { return (Split-Path (Split-Path (Split-Path $p.Path))) }
    foreach ($c in @(
        "$env:ProgramFiles\obs-studio",
        "${env:ProgramFiles(x86)}\obs-studio",
        "$env:LOCALAPPDATA\Programs\obs-studio",
        'C:\UserInstalledProgram\obs-studio',
        'D:\Program Files\obs-studio'
    )) {
        if ($c -and (Test-Path -LiteralPath (Join-Path $c 'bin\64bit\obs64.exe'))) { return $c }
    }
    # Scan Start Menu / Desktop shortcuts as final fallback for custom installs.
    $shell = $null
    try {
        $shell = New-Object -ComObject WScript.Shell
        $lnkDirs = @(
            [Environment]::GetFolderPath('CommonPrograms'),
            [Environment]::GetFolderPath('Programs'),
            [Environment]::GetFolderPath('Desktop')
        )
        foreach ($ld in $lnkDirs) {
            if (-not $ld -or -not (Test-Path -LiteralPath $ld)) { continue }
            $lnks = Get-ChildItem -LiteralPath $ld -Recurse -Filter '*OBS*.lnk' -ErrorAction SilentlyContinue
            foreach ($l in $lnks) {
                $target = $shell.CreateShortcut($l.FullName).TargetPath
                if ($target -and $target -match 'obs(64|32)?\.exe$' -and (Test-Path -LiteralPath $target)) {
                    return (Split-Path (Split-Path (Split-Path $target)))
                }
            }
        }
    } catch {} finally {
        if ($shell) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell) }
    }
    return ''
}

function Get-ObsMajorVersion([string]$Dir, [string]$ConfigDir) {
    foreach ($rel in 'bin\64bit\obs64.exe', 'bin\32bit\obs32.exe') {
        if ($Dir) {
            $exe = Join-Path $Dir $rel
            if (Test-Path -LiteralPath $exe) {
                $vi = (Get-Item -LiteralPath $exe).VersionInfo
                if ($vi.ProductMajorPart -gt 0) { return [int]$vi.ProductMajorPart }
                if ($vi.FileMajorPart -gt 0) { return [int]$vi.FileMajorPart }
            }
        }
    }
    $gIni = Join-Path $ConfigDir 'global.ini'
    if (Test-Path -LiteralPath $gIni) {
        $raw = [IO.File]::ReadAllText($gIni, $Utf8NoBom)
        if ($raw -match '(?m)^\s*LastVersion\s*=\s*(\d+)') {
            return ([int64]$Matches[1] -shr 24)
        }
    }
    return 33
}

function Get-ObsBasicValue([string]$ConfigDir, [string]$Key) {
    foreach ($f in 'user.ini', 'global.ini') {
        $p = Join-Path $ConfigDir $f
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $inBasic = $false
        foreach ($line in [IO.File]::ReadAllLines($p, $Utf8NoBom)) {
            if ($line -match '^\s*\[(.+)\]') { $inBasic = ($Matches[1].Trim() -eq 'Basic'); continue }
            if ($inBasic -and $line -match "^\s*$Key\s*=\s*(.*)$") { return $Matches[1].Trim() }
        }
    }
    return ''
}

function Get-IniVal([string]$Path, [string]$Section, [string]$Key) {
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $cur = $null
    foreach ($line in [IO.File]::ReadAllLines($Path, $Utf8NoBom)) {
        if ($line -match '^\s*\[(.+?)\]\s*$') { $cur = $Matches[1].Trim(); continue }
        if ($cur -ne $null -and $cur -ieq $Section -and $line -match '^\s*([^=;]+?)\s*=(.*)$') {
            if ($Matches[1].Trim() -ieq $Key) { return $Matches[2].Trim() }
        }
    }
    return $null
}

function Set-IniVals([string]$Path, [string]$Section, [System.Collections.IDictionary]$Values) {
    $lines = New-Object System.Collections.Generic.List[string]
    if (Test-Path -LiteralPath $Path) {
        foreach ($l in [IO.File]::ReadAllLines($Path, $Utf8NoBom)) { $lines.Add($l) }
    }
    $pending = [ordered]@{}
    foreach ($k in $Values.Keys) { $pending[$k] = [string]$Values[$k] }

    $secStart = -1; $secEnd = -1; $cur = $null
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s*\[(.+?)\]\s*$') {
            $cur = $Matches[1].Trim()
            if ($cur -ieq $Section -and $secStart -lt 0) { $secStart = $i; $secEnd = $i }
            continue
        }
        if ($cur -ne $null -and $cur -ieq $Section) {
            if ($line.Trim() -ne '') { $secEnd = $i }
            if ($line -match '^(\s*([^=;]+?)\s*=\s*)(.*)$') {
                $prefix = $Matches[1]; $name = $Matches[2].Trim()
                $hit = $null
                foreach ($k in $pending.Keys) { if ($k -ieq $name) { $hit = $k; break } }
                if ($hit) { $lines[$i] = $prefix + $pending[$hit]; $pending.Remove($hit) }
            }
        }
    }
    if ($pending.Count -gt 0) {
        $add = @()
        foreach ($k in $pending.Keys) { $add += "$k=$($pending[$k])" }
        if ($secStart -lt 0) {
            if ($lines.Count -gt 0 -and $lines[$lines.Count - 1].Trim() -ne '') { $lines.Add('') }
            $lines.Add("[$Section]")
            foreach ($a in $add) { $lines.Add($a) }
        } else {
            $lines.InsertRange($secEnd + 1, [string[]]$add)
        }
    }
    $text = ($lines -join "`r`n") + "`r`n"
    [IO.File]::WriteAllText($Path, $text, $Utf8NoBom)
}

function Set-JsonProp($Obj, [string]$Name, $Value) {
    if ($Obj.PSObject.Properties[$Name]) { $Obj.$Name = $Value }
    else { $Obj | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force }
}

function Get-JsonProp($Obj, [string]$Name, $Default = $null) {
    if ($Obj -and $Obj.PSObject.Properties[$Name]) { return $Obj.$Name }
    return $Default
}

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
    if ($Filters.Count -gt 0) { $s.filters = [object[]]$Filters }
    return [pscustomobject]$s
}

function New-ObsFilter([string]$Name, [string]$Id, [string]$VersionedId, [hashtable]$Settings, [bool]$Enabled = $true) {
    $f = New-ObsSource $Name $Id $Settings
    $f.versioned_id = $VersionedId
    $f.enabled = $Enabled
    $f.PSObject.Properties.Remove('canvas_uuid')
    return $f
}

function New-ObsItem($Source, [int]$ItemId, [double]$X, [double]$Y, [bool]$Visible = $true, [hashtable]$Extra = @{}) {
    $i = [ordered]@{
        name = $Source.name; source_uuid = $Source.uuid; visible = $Visible; locked = $false; rot = 0.0
        align = 5; bounds_type = 0; bounds_align = 0; bounds_crop = $false
        crop_left = 0; crop_top = 0; crop_right = 0; crop_bottom = 0; id = $ItemId; group_item_backup = $false
        pos = [pscustomobject]@{ x = [double]$X; y = [double]$Y }
        scale = [pscustomobject]@{ x = 1.0; y = 1.0 }
        bounds = [pscustomobject]@{ x = 0.0; y = 0.0 }
        scale_filter = 'disable'; blend_method = 'default'; blend_type = 'normal'
        show_transition = [pscustomobject]@{ duration = 300 }
        hide_transition = [pscustomobject]@{ duration = 300 }
        private_settings = @{}
    }
    foreach ($k in $Extra.Keys) { $i[$k] = $Extra[$k] }
    return [pscustomobject]$i
}

function New-ObsScene([string]$Name, [object[]]$Items, [object[]]$Filters = @()) {
    $hk = [ordered]@{ 'OBSBasic.SelectScene' = @() }
    foreach ($it in $Items) { $hk["libobs.show_scene_item.$($it.id)"] = @(); $hk["libobs.hide_scene_item.$($it.id)"] = @() }
    $s = New-ObsSource $Name 'scene' @{ id_counter = $Items.Count; custom_size = $false; items = [object[]]$Items } $Filters
    $s.hotkeys = $hk
    return $s
}

function ConvertFrom-QtIniPath([string]$Val) {
    if (-not $Val) { return '' }
    return ($Val -replace '\\\\', '\')
}

function Get-VideoHardwareInfo {
    $names = @()
    try {
        $names = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | ForEach-Object { $_.Name })
    } catch {
        $names = @(Get-WmiObject Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
    }
    $joined = ($names -join ' | ')
    if ($joined -match 'NVIDIA') {
        $tier = 'GTX'
        if ($joined -match 'RTX\s*(40|50)\d\d') { $tier = 'RTX40Plus' }
        elseif ($joined -match 'RTX\s*(20|30)\d\d|RTX\s*A\d+|Quadro\s*RTX') { $tier = 'RTX20_30' }
        elseif ($joined -match 'GTX\s*16\d\d') { $tier = 'GTX16' }
        return @{ Vendor = 'NVIDIA'; Tier = $tier; Name = ($names | Where-Object { $_ -match 'NVIDIA' } | Select-Object -First 1) }
    }
    if ($joined -match 'Radeon|AMD') {
        $tier = 'AMF'
        if ($joined -match 'RX\s*(6|7|8|9)\d\d\d') { $tier = 'AMF_Modern' }
        return @{ Vendor = 'AMD'; Tier = $tier; Name = ($names | Where-Object { $_ -match 'Radeon|AMD' } | Select-Object -First 1) }
    }
    if ($joined -match 'Intel.*Arc') {
        return @{ Vendor = 'Intel'; Tier = 'Arc'; Name = ($names | Where-Object { $_ -match 'Intel' } | Select-Object -First 1) }
    }
    if ($joined -match 'Intel') {
        return @{ Vendor = 'Intel'; Tier = 'QSV'; Name = ($names | Where-Object { $_ -match 'Intel' } | Select-Object -First 1) }
    }
    return @{ Vendor = 'CPU'; Tier = 'x264'; Name = $joined }
}

function Resolve-BorderColors([string]$ChosenTheme, [string]$CustomHex) {
    if ($CustomHex) {
        $hex = $CustomHex.Trim().TrimStart('#').ToUpperInvariant()
        if ($hex -notmatch '^[0-9A-F]{6}$') { throw "BorderColor '$CustomHex' must be 6 hex digits like #00E5FF." }
        $r = [Convert]::ToInt32($hex.Substring(0, 2), 16)
        $g = [Convert]::ToInt32($hex.Substring(2, 2), 16)
        $b = [Convert]::ToInt32($hex.Substring(4, 2), 16)
        $c1 = [System.Drawing.Color]::FromArgb(255, $r, $g, $b)
        $c2 = [System.Drawing.Color]::FromArgb(255, [Math]::Max(0, [int]($r * 0.72)), [Math]::Max(0, [int]($g * 0.78)), [Math]::Min(255, [int]($b * 1.05)))
        return @{ Primary = $c1; Secondary = $c2; Bezel = [System.Drawing.Color]::FromArgb(240, 8, 14, 22); Label = "#$hex" }
    }

    $tName = $ChosenTheme
    if ($tName -eq 'Auto') {
        $tName = 'Arctic'
        $repoRoot = Split-Path -Parent $PSScriptRoot
        foreach ($cfgFile in 'config\hud.config.local.psd1', 'config\hud.config.psd1') {
            $p = Join-Path $repoRoot $cfgFile
            if (Test-Path -LiteralPath $p) {
                try {
                    $d = Import-PowerShellDataFile -LiteralPath $p
                    if ($d.ContainsKey('Theme') -and $d.Theme) { $tName = [string]$d.Theme; break }
                } catch {}
            }
        }
    }

    $palettes = @{
        Arctic = @{ C1 = '00E5FF'; C2 = '20B8FF'; Bz = '081018' }
        Neon   = @{ C1 = '39FF14'; C2 = 'FF2BD6'; Bz = '0D0618' }
        Amber  = @{ C1 = 'FFB000'; C2 = 'FF8C2B'; Bz = '140E06' }
        Violet = @{ C1 = 'C77DFF'; C2 = '7CF5FF'; Bz = '100A1C' }
        Mono   = @{ C1 = 'FFFFFF'; C2 = 'B8C4D0'; Bz = '0A0A0C' }
    }
    if (-not $palettes.ContainsKey($tName)) { $tName = 'Arctic' }
    $pal = $palettes[$tName]
    $parseHex = {
        param([string]$h)
        [System.Drawing.Color]::FromArgb(255,
            [Convert]::ToInt32($h.Substring(0, 2), 16),
            [Convert]::ToInt32($h.Substring(2, 2), 16),
            [Convert]::ToInt32($h.Substring(4, 2), 16))
    }
    $bz = & $parseHex $pal.Bz
    return @{
        Primary   = (& $parseHex $pal.C1)
        Secondary = (& $parseHex $pal.C2)
        Bezel     = [System.Drawing.Color]::FromArgb(240, $bz.R, $bz.G, $bz.B)
        Label     = $tName
    }
}

function New-ChamferPath([float]$x, [float]$y, [float]$w, [float]$h, [float]$cut) {
    $gp = New-Object System.Drawing.Drawing2D.GraphicsPath
    $pts = [System.Drawing.PointF[]]@(
        (New-Object System.Drawing.PointF(($x + $cut), $y)),
        (New-Object System.Drawing.PointF(($x + $w - $cut), $y)),
        (New-Object System.Drawing.PointF(($x + $w), ($y + $cut))),
        (New-Object System.Drawing.PointF(($x + $w), ($y + $h - $cut))),
        (New-Object System.Drawing.PointF(($x + $w - $cut), ($y + $h))),
        (New-Object System.Drawing.PointF(($x + $cut), ($y + $h))),
        (New-Object System.Drawing.PointF($x, ($y + $h - $cut))),
        (New-Object System.Drawing.PointF($x, ($y + $cut)))
    )
    $gp.AddPolygon($pts)
    return $gp
}

function New-RoundedRectPath([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
    $gp = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $r * 2.0
    $gp.AddArc($x, $y, $d, $d, 180, 90)
    $gp.AddArc(($x + $w - $d), $y, $d, $d, 270, 90)
    $gp.AddArc(($x + $w - $d), ($y + $h - $d), $d, $d, 0, 90)
    $gp.AddArc($x, ($y + $h - $d), $d, $d, 90, 90)
    $gp.CloseFigure()
    return $gp
}

function Get-CustomBorderFiles {
    $dir = Join-Path $PSScriptRoot 'borders'
    if (-not (Test-Path -LiteralPath $dir)) { return @() }
    return @(Get-ChildItem -LiteralPath $dir -Filter '*.png' -File | Where-Object {
        $_.Name -ine 'preview.png' -and $_.Name -notlike '*.mask.png'
    } | Sort-Object Name)
}

function Resolve-BorderSelection([string]$InputStyle) {
    $builtIns = @('CyberHUD', 'NeonPulse', 'TacticalChamfer', 'GlassCard', 'MinimalRing', 'None')
    if (-not $InputStyle) { return @{ Kind = 'BuiltIn'; Name = 'CyberHUD'; CustomPath = ''; CustomMask = '' } }
    $hit = $builtIns | Where-Object { $_ -ieq $InputStyle } | Select-Object -First 1
    if ($hit) { return @{ Kind = 'BuiltIn'; Name = $hit; CustomPath = ''; CustomMask = '' } }

    # Check custom PNG by filename or full path
    $cand = if (Test-Path -LiteralPath $InputStyle) { $InputStyle } else { Join-Path (Join-Path $PSScriptRoot 'borders') $InputStyle }
    if (-not (Test-Path -LiteralPath $cand) -and ($InputStyle -notlike '*.png')) {
        $cand2 = Join-Path (Join-Path $PSScriptRoot 'borders') "$InputStyle.png"
        if (Test-Path -LiteralPath $cand2) { $cand = $cand2 }
    }
    if (Test-Path -LiteralPath $cand) {
        $base = [IO.Path]::ChangeExtension($cand, $null).TrimEnd('.')
        $maskCand = "$base.mask.png"
        return @{
            Kind       = 'Custom'
            Name       = [IO.Path]::GetFileNameWithoutExtension($cand)
            CustomPath = (Resolve-Path -LiteralPath $cand).Path
            CustomMask = if (Test-Path -LiteralPath $maskCand) { $maskCand } else { '' }
        }
    }
    throw "Unknown BorderStyle '$InputStyle'. Choose CyberHUD, NeonPulse, TacticalChamfer, GlassCard, MinimalRing, None, or a .png file in obs\borders\."
}

function New-MaskAndBorderPngs([int]$W, [int]$H, [int]$S, [int]$P, [string]$MaskOut, [string]$BorderOut, [hashtable]$Colors, $StyleInfo) {
    $dir = Split-Path -Parent $MaskOut
    New-Item -ItemType Directory -Force -Path $dir | Out-Null

    $cx = $W / 2.0; $cy = $H / 2.0; $r = $S / 2.0
    $x0 = $cx - $r; $y0 = $cy - $r
    $B = $S + (2 * $P)
    $bx0 = $cx - ($B / 2.0); $by0 = $cy - ($B / 2.0)

    # 1. Matching anti-aliased mask (white = visible webcam, black = transparent)
    $mb = New-Object System.Drawing.Bitmap($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {
        $mg = [System.Drawing.Graphics]::FromImage($mb)
        try {
            $mg.Clear([System.Drawing.Color]::Black)
            $mg.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
            $mg.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
            $mg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            if ($StyleInfo.Kind -eq 'Custom' -and $StyleInfo.CustomMask) {
                $cm = [System.Drawing.Bitmap]::FromFile($StyleInfo.CustomMask)
                try {
                    if ([Math]::Abs($cm.Width - $cm.Height) / [double][Math]::Max(1, $cm.Width) -le 0.15) {
                        $mg.DrawImage($cm, [float]$bx0, [float]$by0, [float]$B, [float]$B)
                    } else {
                        $mg.DrawImage($cm, 0.0, 0.0, [float]$W, [float]$H)
                    }
                } finally { $cm.Dispose() }
            } else {
                $wb = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
                try {
                    if ($StyleInfo.Name -eq 'TacticalChamfer') {
                        $gp = New-ChamferPath $x0 $y0 $S $S ([Math]::Round($S * 0.14))
                        try { $mg.FillPath($wb, $gp) } finally { $gp.Dispose() }
                    } elseif ($StyleInfo.Name -eq 'GlassCard') {
                        $gp = New-RoundedRectPath $x0 $y0 $S $S ([Math]::Round($S * 0.09))
                        try { $mg.FillPath($wb, $gp) } finally { $gp.Dispose() }
                    } else {
                        $mg.FillEllipse($wb, [float]$x0, [float]$y0, [float]$S, [float]$S)
                    }
                } finally { $wb.Dispose() }
            }
        } finally { $mg.Dispose() }
        $mb.Save($MaskOut, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally { $mb.Dispose() }

    if (-not $BorderOut -or $StyleInfo.Name -eq 'None') { return }

    # 2. Border overlay PNG
    $bb = New-Object System.Drawing.Bitmap($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {
        $bg = [System.Drawing.Graphics]::FromImage($bb)
        try {
            $bg.Clear([System.Drawing.Color]::Transparent)
            $bg.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
            $bg.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
            $bg.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
            $bg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic

            if ($StyleInfo.Kind -eq 'Custom') {
                $cb = [System.Drawing.Bitmap]::FromFile($StyleInfo.CustomPath)
                try {
                    if ([Math]::Abs($cb.Width - $cb.Height) / [double][Math]::Max(1, $cb.Width) -le 0.15) {
                        $bg.DrawImage($cb, [float]$bx0, [float]$by0, [float]$B, [float]$B)
                    } else {
                        $bg.DrawImage($cb, 0.0, 0.0, [float]$W, [float]$H)
                    }
                } finally { $cb.Dispose() }
            } else {
                $c1 = $Colors.Primary; $c2 = $Colors.Secondary; $darkBezel = $Colors.Bezel
                switch ($StyleInfo.Name) {
                    'CyberHUD' {
                        for ($step = 16; $step -ge 1; $step--) {
                            $t = $step / 16.0; $a = [int](72 * [Math]::Pow(1.0 - $t, 2.0))
                            $sp = $S * (0.03 + 0.045 * $t); $sr = $r + ($S * 0.025) + ($sp * 0.25)
                            $shPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb($a, 0, 0, 0), [float]$sp)
                            try { $bg.DrawEllipse($shPen, [float]($cx - $sr), [float]($cy - $sr), [float](2 * $sr), [float](2 * $sr)) } finally { $shPen.Dispose() }
                        }
                        for ($g = 5; $g -ge 1; $g--) {
                            $gt = $g / 5.0; $ga = [int](44 * (1.0 - $gt * 0.7)); $gr = $r + $S * 0.026
                            $gp = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb($ga, $c1), [float]($S * (0.016 + 0.028 * $gt)))
                            try { $bg.DrawEllipse($gp, [float]($cx - $gr), [float]($cy - $gr), [float](2 * $gr), [float](2 * $gr)) } finally { $gp.Dispose() }
                        }
                        $armorR = $r + $S * 0.012
                        $ap = New-Object System.Drawing.Pen($darkBezel, [float]($S * 0.032))
                        try { $bg.DrawEllipse($ap, [float]($cx - $armorR), [float]($cy - $armorR), [float](2 * $armorR), [float](2 * $armorR)) } finally { $ap.Dispose() }
                        $ip = New-Object System.Drawing.Pen($c1, [float]($S * 0.006))
                        try { $bg.DrawEllipse($ip, [float]$x0, [float]$y0, [float]$S, [float]$S) } finally { $ip.Dispose() }
                        for ($deg = 0; $deg -lt 360; $deg += 10) {
                            $rad = $deg * [Math]::PI / 180.0; $isMajor = ($deg % 30 -eq 0)
                            $rIn = $r + $S * $(if ($isMajor) { 0.008 } else { 0.013 })
                            $rOut = $r + $S * $(if ($isMajor) { 0.024 } else { 0.020 })
                            $col = if ($isMajor) { $c1 } else { [System.Drawing.Color]::FromArgb(145, $c2) }
                            $tp = New-Object System.Drawing.Pen($col, [float]($S * $(if ($isMajor) { 0.0045 } else { 0.0025 })))
                            try {
                                $bg.DrawLine($tp, [float]($cx + $rIn * [Math]::Cos($rad)), [float]($cy + $rIn * [Math]::Sin($rad)),
                                                  [float]($cx + $rOut * [Math]::Cos($rad)), [float]($cy + $rOut * [Math]::Sin($rad)))
                            } finally { $tp.Dispose() }
                        }
                        $arcR = $r + $S * 0.034
                        $arcRect = New-Object System.Drawing.RectangleF([float]($cx - $arcR), [float]($cy - $arcR), [float](2 * $arcR), [float](2 * $arcR))
                        $arcPen1 = New-Object System.Drawing.Pen($c1, [float]($S * 0.012)); $arcPen1.StartCap = 'Round'; $arcPen1.EndCap = 'Round'
                        $arcPen2 = New-Object System.Drawing.Pen($c2, [float]($S * 0.008))
                        try {
                            foreach ($sa in 25, 115, 205, 295) { $bg.DrawArc($arcPen1, $arcRect, [float]$sa, 40.0) }
                            foreach ($sa in 75, 165, 255, 345) { $bg.DrawArc($arcPen2, $arcRect, [float]$sa, 20.0) }
                        } finally { $arcPen1.Dispose(); $arcPen2.Dispose() }
                        $brR = $r + $S * 0.048
                        $brPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(245, 255, 255, 255), [float]($S * 0.007))
                        $brGlow = New-Object System.Drawing.Pen($c1, [float]($S * 0.014))
                        $rectBr = New-Object System.Drawing.RectangleF([float]($cx - $brR), [float]($cy - $brR), [float](2 * $brR), [float](2 * $brR))
                        try {
                            foreach ($a in 34, 124, 214, 304) { $bg.DrawArc($brGlow, $rectBr, [float]$a, 22.0); $bg.DrawArc($brPen, $rectBr, [float]$a, 22.0) }
                        } finally { $brPen.Dispose(); $brGlow.Dispose() }
                    }
                    'NeonPulse' {
                        for ($step = 18; $step -ge 1; $step--) {
                            $t = $step / 18.0; $a = [int](72 * [Math]::Pow(1.0 - $t, 2.0))
                            $sp = $S * (0.025 + 0.05 * $t); $sr = $r + $S * 0.015
                            $shPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb($a, 0, 0, 0), [float]$sp)
                            try { $bg.DrawEllipse($shPen, [float]($cx - $sr), [float]($cy - $sr), [float](2 * $sr), [float](2 * $sr)) } finally { $shPen.Dispose() }
                        }
                        for ($g = 8; $g -ge 1; $g--) {
                            $gt = $g / 8.0; $ga = [int](52 * [Math]::Pow(1.0 - $gt * 0.75, 1.5)); $gr = $r + $S * 0.012
                            $gRect = New-Object System.Drawing.RectangleF([float]($cx - $gr), [float]($cy - $gr), [float](2 * $gr), [float](2 * $gr))
                            $gb = New-Object System.Drawing.Drawing2D.LinearGradientBrush($gRect, [System.Drawing.Color]::FromArgb($ga, $c1), [System.Drawing.Color]::FromArgb($ga, $c2), 45.0)
                            try {
                                $gp = New-Object System.Drawing.Pen($gb, [float]($S * (0.016 + 0.042 * $gt)))
                                try { $bg.DrawEllipse($gp, $gRect) } finally { $gp.Dispose() }
                            } finally { $gb.Dispose() }
                        }
                        $bp = New-Object System.Drawing.Pen($darkBezel, [float]($S * 0.018))
                        try { $bg.DrawEllipse($bp, [float]$x0, [float]$y0, [float]$S, [float]$S) } finally { $bp.Dispose() }
                        $nr = $r + $S * 0.012
                        $nRect = New-Object System.Drawing.RectangleF([float]($cx - $nr), [float]($cy - $nr), [float](2 * $nr), [float](2 * $nr))
                        $nb = New-Object System.Drawing.Drawing2D.LinearGradientBrush($nRect, $c1, $c2, 45.0)
                        try {
                            $np = New-Object System.Drawing.Pen($nb, [float]($S * 0.018))
                            try { $bg.DrawEllipse($np, $nRect) } finally { $np.Dispose() }
                        } finally { $nb.Dispose() }
                        $corePen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(190, 255, 255, 255), [float]($S * 0.0045))
                        try { $bg.DrawEllipse($corePen, $nRect) } finally { $corePen.Dispose() }
                        $orbR = $r + $S * 0.036
                        $orbRect = New-Object System.Drawing.RectangleF([float]($cx - $orbR), [float]($cy - $orbR), [float](2 * $orbR), [float](2 * $orbR))
                        $op1 = New-Object System.Drawing.Pen($c1, [float]($S * 0.008)); $op1.StartCap = 'Round'; $op1.EndCap = 'Round'
                        $op2 = New-Object System.Drawing.Pen($c2, [float]($S * 0.008)); $op2.StartCap = 'Round'; $op2.EndCap = 'Round'
                        try { $bg.DrawArc($op1, $orbRect, 305.0, 110.0); $bg.DrawArc($op2, $orbRect, 125.0, 110.0) }
                        finally { $op1.Dispose(); $op2.Dispose() }
                        $nb2 = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
                        $nbg = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(180, $c1))
                        try {
                            foreach ($ang in 305, 55, 125, 235) {
                                $rad = $ang * [Math]::PI / 180.0
                                $nx = $cx + $orbR * [Math]::Cos($rad); $ny = $cy + $orbR * [Math]::Sin($rad); $nd = $S * 0.020
                                $bg.FillEllipse($nbg, [float]($nx - $nd * 0.9), [float]($ny - $nd * 0.9), [float]($nd * 1.8), [float]($nd * 1.8))
                                $bg.FillEllipse($nb2, [float]($nx - $nd * 0.45), [float]($ny - $nd * 0.45), [float]($nd * 0.9), [float]($nd * 0.9))
                            }
                        } finally { $nb2.Dispose(); $nbg.Dispose() }
                    }
                    'TacticalChamfer' {
                        $cut = [Math]::Round($S * 0.14)
                        for ($step = 16; $step -ge 1; $step--) {
                            $t = $step / 16.0; $a = [int](72 * [Math]::Pow(1.0 - $t, 2.0)); $pad = $S * (0.015 + 0.036 * $t)
                            $spPath = New-ChamferPath ($x0 - $pad) ($y0 - $pad) ($S + 2 * $pad) ($S + 2 * $pad) ($cut + $pad * 0.4)
                            $shPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb($a, 0, 0, 0), [float]($S * 0.028))
                            try { $bg.DrawPath($shPen, $spPath) } finally { $shPen.Dispose(); $spPath.Dispose() }
                        }
                        for ($g = 5; $g -ge 1; $g--) {
                            $gt = $g / 5.0; $ga = [int](42 * (1.0 - $gt * 0.65)); $pad = $S * 0.014
                            $gpPath = New-ChamferPath ($x0 - $pad) ($y0 - $pad) ($S + 2 * $pad) ($S + 2 * $pad) ($cut + $pad * 0.4)
                            $gp = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb($ga, $c1), [float]($S * (0.016 + 0.028 * $gt)))
                            try { $bg.DrawPath($gp, $gpPath) } finally { $gp.Dispose(); $gpPath.Dispose() }
                        }
                        $platePad = $S * 0.010
                        $platePath = New-ChamferPath ($x0 - $platePad) ($y0 - $platePad) ($S + 2 * $platePad) ($S + 2 * $platePad) ($cut + $platePad * 0.4)
                        $pp = New-Object System.Drawing.Pen($darkBezel, [float]($S * 0.042)); $pp.LineJoin = 'Miter'
                        try { $bg.DrawPath($pp, $platePath) } finally { $pp.Dispose(); $platePath.Dispose() }
                        $inPath = New-ChamferPath $x0 $y0 $S $S $cut
                        $gradB = New-Object System.Drawing.Drawing2D.LinearGradientBrush((New-Object System.Drawing.RectangleF($x0, $y0, $S, $S)), $c1, $c2, 45.0)
                        try {
                            $ip = New-Object System.Drawing.Pen($gradB, [float]($S * 0.012)); $ip.LineJoin = 'Miter'
                            try { $bg.DrawPath($ip, $inPath) } finally { $ip.Dispose() }
                        } finally { $gradB.Dispose(); $inPath.Dispose() }
                        $oPad = $S * 0.032; $ox = $x0 - $oPad; $oy = $y0 - $oPad; $ow = $S + 2 * $oPad; $ocut = $cut + $oPad * 0.45
                        $cPen = New-Object System.Drawing.Pen($c1, [float]($S * 0.015)); $cPen.LineJoin = 'Miter'
                        $arm = $S * 0.11
                        try {
                            $bg.DrawLines($cPen, [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF($ox, ($oy + $ocut + $arm))), (New-Object System.Drawing.PointF($ox, ($oy + $ocut))), (New-Object System.Drawing.PointF(($ox + $ocut), $oy)), (New-Object System.Drawing.PointF(($ox + $ocut + $arm), $oy))))
                            $bg.DrawLines($cPen, [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF(($ox + $ow - $ocut - $arm), $oy)), (New-Object System.Drawing.PointF(($ox + $ow - $ocut), $oy)), (New-Object System.Drawing.PointF(($ox + $ow), ($oy + $ocut))), (New-Object System.Drawing.PointF(($ox + $ow), ($oy + $ocut + $arm)))))
                            $bg.DrawLines($cPen, [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF($ox, ($oy + $ow - $ocut - $arm))), (New-Object System.Drawing.PointF($ox, ($oy + $ow - $ocut))), (New-Object System.Drawing.PointF(($ox + $ocut), ($oy + $ow))), (New-Object System.Drawing.PointF(($ox + $ocut + $arm), ($oy + $ow)))))
                            $bg.DrawLines($cPen, [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF(($ox + $ow - $ocut - $arm), ($oy + $ow))), (New-Object System.Drawing.PointF(($ox + $ow - $ocut), ($oy + $ow))), (New-Object System.Drawing.PointF(($ox + $ow), ($oy + $ow - $ocut))), (New-Object System.Drawing.PointF(($ox + $ow), ($oy + $ow - $ocut - $arm)))))
                        } finally { $cPen.Dispose() }
                        $barW = $S * 0.24; $barH = $S * 0.016
                        $barBrush = New-Object System.Drawing.SolidBrush($c1)
                        try {
                            $bg.FillRectangle($barBrush, [float]($cx - $barW / 2), [float]($y0 + $S + $S * 0.020), [float]$barW, [float]$barH)
                            $bg.FillRectangle($barBrush, [float]($cx - $barW * 0.35), [float]($y0 - $S * 0.036), [float]($barW * 0.7), [float]($barH * 0.85))
                        } finally { $barBrush.Dispose() }
                    }
                    'GlassCard' {
                        $rad = [Math]::Round($S * 0.09)
                        for ($step = 16; $step -ge 1; $step--) {
                            $t = $step / 16.0; $a = [int](68 * [Math]::Pow(1.0 - $t, 2.0)); $pad = $S * (0.018 + 0.036 * $t)
                            $sp = New-RoundedRectPath ($x0 - $pad) ($y0 - $pad) ($S + 2 * $pad) ($S + 2 * $pad) ($rad + $pad * 0.5)
                            $shPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb($a, 0, 0, 0), [float]($S * 0.025))
                            try { $bg.DrawPath($shPen, $sp) } finally { $shPen.Dispose(); $sp.Dispose() }
                        }
                        $gPad = $S * 0.012
                        $gp = New-RoundedRectPath ($x0 - $gPad) ($y0 - $gPad) ($S + 2 * $gPad) ($S + 2 * $gPad) ($rad + $gPad * 0.5)
                        $gpPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(228, 8, 16, 24), [float]($S * 0.036))
                        try { $bg.DrawPath($gpPen, $gp) } finally { $gpPen.Dispose(); $gp.Dispose() }
                        $ePad = $S * 0.026
                        $ep = New-RoundedRectPath ($x0 - $ePad) ($y0 - $ePad) ($S + 2 * $ePad) ($S + 2 * $ePad) ($rad + $ePad * 0.5)
                        $eRect = New-Object System.Drawing.RectangleF([float]($x0 - $ePad), [float]($y0 - $ePad), [float]($S + 2 * $ePad), [float]($S + 2 * $ePad))
                        $eBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($eRect, $c1, $c2, 45.0)
                        try {
                            $epPen = New-Object System.Drawing.Pen($eBrush, [float]($S * 0.011))
                            try { $bg.DrawPath($epPen, $ep) } finally { $epPen.Dispose() }
                        } finally { $eBrush.Dispose(); $ep.Dispose() }
                        $inP = New-RoundedRectPath $x0 $y0 $S $S $rad
                        $inPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(145, 255, 255, 255), [float]($S * 0.0035))
                        try { $bg.DrawPath($inPen, $inP) } finally { $inPen.Dispose(); $inP.Dispose() }
                        $pillW = $S * 0.28; $pillH = $S * 0.015
                        $pb = New-Object System.Drawing.SolidBrush($c1)
                        try {
                            $pp = New-RoundedRectPath ($cx - $pillW / 2) ($y0 - $S * 0.034) $pillW $pillH ($pillH / 2)
                            try { $bg.FillPath($pb, $pp) } finally { $pp.Dispose() }
                            $pp2 = New-RoundedRectPath ($cx - $pillW * 0.35) ($y0 + $S + $S * 0.020) ($pillW * 0.7) ($pillH * 0.9) ($pillH * 0.45)
                            try { $bg.FillPath($pb, $pp2) } finally { $pp2.Dispose() }
                        } finally { $pb.Dispose() }
                    }
                    default {
                        # MinimalRing
                        $ringW = [Math]::Max(8.0, [Math]::Round($S * 0.014))
                        $bezelW = [Math]::Max(4.0, [Math]::Round($S * 0.006))
                        $shadowSpan = [Math]::Round($S * 0.042)
                        $ringCenterR = $r + ($ringW * 0.35)
                        for ($step = 18; $step -ge 1; $step--) {
                            $t = $step / 18.0; $a = [int]([Math]::Round(62 * [Math]::Pow(1.0 - $t, 2.2)))
                            if ($a -lt 1) { continue }
                            $spread = $ringW + ($shadowSpan * $t); $sr = $ringCenterR + ($spread * 0.35)
                            $penS = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb($a, 0, 0, 0), [float]$spread)
                            try { $bg.DrawEllipse($penS, [float]($cx - $sr), [float]($cy - $sr), [float](2 * $sr), [float](2 * $sr)) } finally { $penS.Dispose() }
                        }
                        for ($gstep = 6; $gstep -ge 1; $gstep--) {
                            $gt = $gstep / 6.0; $gAlpha = [int]([Math]::Round(34 * [Math]::Pow(1.0 - $gt, 1.8)))
                            $gSpread = $ringW + ($S * 0.018 * $gt); $gr = $ringCenterR + ($S * 0.003 * $gt)
                            $gRect = New-Object System.Drawing.RectangleF([float]($cx - $gr), [float]($cy - $gr), [float](2 * $gr), [float](2 * $gr))
                            $gBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($gRect, [System.Drawing.Color]::FromArgb($gAlpha, $c1), [System.Drawing.Color]::FromArgb($gAlpha, $c2), 45.0)
                            try {
                                $gPen = New-Object System.Drawing.Pen($gBrush, [float]$gSpread)
                                try { $bg.DrawEllipse($gPen, $gRect) } finally { $gPen.Dispose() }
                            } finally { $gBrush.Dispose() }
                        }
                        $bezelR = $r - 1.0
                        $bPen = New-Object System.Drawing.Pen($darkBezel, [float]$bezelW)
                        try { $bg.DrawEllipse($bPen, [float]($cx - $bezelR), [float]($cy - $bezelR), [float](2 * $bezelR), [float](2 * $bezelR)) } finally { $bPen.Dispose() }
                        $gradRect = New-Object System.Drawing.RectangleF([float]($cx - $ringCenterR - $ringW), [float]($cy - $ringCenterR - $ringW), [float](2 * ($ringCenterR + $ringW)), [float](2 * ($ringCenterR + $ringW)))
                        $gradBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($gradRect, $c1, $c2, 45.0)
                        try {
                            $rPen = New-Object System.Drawing.Pen($gradBrush, [float]$ringW)
                            try { $bg.DrawEllipse($rPen, [float]($cx - $ringCenterR), [float]($cy - $ringCenterR), [float](2 * $ringCenterR), [float](2 * $ringCenterR)) } finally { $rPen.Dispose() }
                        } finally { $gradBrush.Dispose() }
                    }
                }
            }
        } finally { $bg.Dispose() }
        $bb.Save($BorderOut, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally { $bb.Dispose() }
}

function Find-SourceRecordDll([string]$ObsDir, [string]$ConfigDir) {
    $candidates = @(
        'C:\ProgramData\obs-studio\plugins\source-record\source-record.dll',
        'C:\ProgramData\obs-studio\plugins\obs-source-record\bin\64bit\source-record.dll',
        (Join-Path $ConfigDir 'plugins\source-record\source-record.dll')
    )
    if ($ObsDir) {
        $candidates += @(
            (Join-Path $ObsDir 'obs-plugins\64bit\source-record.dll'),
            (Join-Path $ObsDir 'plugins\source-record\source-record.dll')
        )
    }
    foreach ($c in $candidates) { if ($c -and (Test-Path -LiteralPath $c)) { return $c } }
    return ''
}

function Install-SourceRecordPlugin([string]$ObsDir, [string]$ConfigDir, [int]$ObsMajor, [bool]$IsPortable, [string]$LocalZip) {
    $existing = Find-SourceRecordDll $ObsDir $ConfigDir
    if ($existing) {
        Write-Ok "Source Record plugin already installed: $existing"
        return $true
    }

    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('obs-sr-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    try {
        $zipFile = Join-Path $tmp 'source-record.zip'
        if ($LocalZip -and (Test-Path -LiteralPath $LocalZip)) {
            Copy-Item -LiteralPath $LocalZip -Destination $zipFile -Force
        } else {
            Write-Step 'Downloading latest obs-source-record plugin from GitHub...'
            $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/exeldro/obs-source-record/releases/latest' -Headers @{ 'User-Agent' = 'RTSS-Modern-HUD' }
            $asset = $null
            if ($ObsMajor -ge 33) {
                $asset = $rel.assets | Where-Object { $_.name -like '*windows-OBS33*.zip' } | Select-Object -First 1
            }
            if (-not $asset) {
                $asset = $rel.assets | Where-Object { $_.name -like '*windows*.zip' -and $_.name -notlike '*OBS33*' } | Select-Object -First 1
            }
            if (-not $asset) { throw 'Could not find a Windows .zip asset in obs-source-record release.' }
            $oldProg = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
            try { Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zipFile -UseBasicParsing }
            finally { $ProgressPreference = $oldProg }
            Write-Ok "Downloaded $($asset.name) ($($rel.tag_name))"
        }

        $zip = [IO.Compression.ZipFile]::OpenRead($zipFile)
        try {
            $hasObs33Layout = @($zip.Entries | Where-Object { $_.FullName -like 'plugins/source-record/*' }).Count -gt 0
            if ($ObsMajor -ge 33 -and $hasObs33Layout) {
                $targetRoot = if ($IsPortable) { Join-Path $ConfigDir 'plugins\source-record' } else { 'C:\ProgramData\obs-studio\plugins\source-record' }
                if (-not (Test-DirWritable $targetRoot)) { $targetRoot = Join-Path $ConfigDir 'plugins\source-record' }
                New-Item -ItemType Directory -Path $targetRoot -Force | Out-Null
                foreach ($entry in $zip.Entries) {
                    if ($entry.FullName -notlike 'plugins/source-record/*' -or $entry.FullName.EndsWith('/')) { continue }
                    $relPath = $entry.FullName.Substring('plugins/source-record/'.Length) -replace '/', '\'
                    $dest = Join-Path $targetRoot $relPath
                    New-Item -ItemType Directory -Path (Split-Path -Parent $dest) -Force | Out-Null
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $dest, $true)
                    Unblock-File -LiteralPath $dest -ErrorAction SilentlyContinue
                }
                Write-Ok "Installed Source Record (OBS $ObsMajor layout) into $targetRoot"
            } else {
                $targetRoot = if ($ObsDir -and (Test-DirWritable $ObsDir)) { $ObsDir } else { Join-Path $ConfigDir 'plugins\obs-source-record' }
                $useLegacyPluginFolder = ($targetRoot -ne $ObsDir)
                foreach ($entry in $zip.Entries) {
                    if ($entry.FullName.EndsWith('/')) { continue }
                    $fn = $entry.FullName
                    if ($fn -like 'obs-plugins/32bit/*') { continue }
                    if ($useLegacyPluginFolder) {
                        if ($fn -like 'obs-plugins/64bit/*') {
                            $relPath = 'bin\64bit\' + ($fn.Substring('obs-plugins/64bit/'.Length) -replace '/', '\')
                        } elseif ($fn -like 'data/obs-plugins/source-record/*') {
                            $relPath = 'data\' + ($fn.Substring('data/obs-plugins/source-record/'.Length) -replace '/', '\')
                        } else { continue }
                    } else {
                        $relPath = $fn -replace '/', '\'
                    }
                    $dest = Join-Path $targetRoot $relPath
                    New-Item -ItemType Directory -Path (Split-Path -Parent $dest) -Force | Out-Null
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $dest, $true)
                    Unblock-File -LiteralPath $dest -ErrorAction SilentlyContinue
                }
                Write-Ok "Installed Source Record into $targetRoot"
            }
        } finally { $zip.Dispose() }
        return $true
    } finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# --------------------------------------------------------------- main
Write-Host ''
Write-Host '==================================================================' -ForegroundColor Cyan
Write-Host '   RTSS Modern HUD Suite - OBS stream & camera optimizer' -ForegroundColor White
Write-Host '==================================================================' -ForegroundColor Cyan
Write-Host ''

$obsDir = Find-ObsPath
if (-not $ObsConfigDir) {
    if ($obsDir -and ((Test-Path -LiteralPath (Join-Path $obsDir 'portable_mode.txt')) -or (Test-Path -LiteralPath (Join-Path $obsDir 'obs_portable_mode.txt')))) {
        $ObsConfigDir = Join-Path $obsDir 'config\obs-studio'
        $isPortable = $true
    } else {
        $ObsConfigDir = Join-Path $env:APPDATA 'obs-studio'
        $isPortable = $false
    }
} else {
    $isPortable = ($obsDir -and $ObsConfigDir.StartsWith($obsDir, [StringComparison]::OrdinalIgnoreCase))
}

if (-not (Test-Path -LiteralPath (Join-Path $ObsConfigDir 'basic\scenes'))) {
    throw "No OBS settings found in $ObsConfigDir. Launch OBS once so it creates its settings, close it, and run this script again."
}
if (-not $AllowRunningObs -and (Get-Process obs64, obs32, obs -ErrorAction SilentlyContinue)) {
    throw 'OBS is currently running. Close OBS first (OBS overwrites its config and scene files when it exits).'
}

$obsMajor = Get-ObsMajorVersion $obsDir $ObsConfigDir
if (-not $Collection) { $Collection = Get-ObsBasicValue $ObsConfigDir 'SceneCollectionFile' }
if (-not $Collection) {
    $firstColl = Get-ChildItem (Join-Path $ObsConfigDir 'basic\scenes') -Filter '*.json' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($firstColl) { $Collection = $firstColl.Name } else { $Collection = 'Untitled.json' }
}
if ($Collection -notlike '*.json') { $Collection += '.json' }
$collPath = Join-Path $ObsConfigDir "basic\scenes\$Collection"
if (-not (Test-Path -LiteralPath $collPath)) { throw "Scene collection not found: $collPath" }

if (-not $Profile) { $Profile = Get-ObsBasicValue $ObsConfigDir 'ProfileDir' }
if (-not $Profile) {
    $firstProf = Get-ChildItem (Join-Path $ObsConfigDir 'basic\profiles') -Directory -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($firstProf) { $Profile = $firstProf.Name } else { $Profile = 'Untitled' }
}
$profDirPath = Join-Path $ObsConfigDir "basic\profiles\$Profile"
$basicIni = Join-Path $profDirPath 'basic.ini'
$encoderJsonPath = Join-Path $profDirPath 'streamEncoder.json'
$serviceJsonPath = Join-Path $profDirPath 'service.json'

$modernHudDir = Join-Path $ObsConfigDir 'ModernHUD'
$backupStatePath = Join-Path $modernHudDir 'obs-stream-backup.json'

# --------------------------------------------------------------- -Remove
if ($Remove) {
    Write-Step "Removing ModernHUD stream optimizations from $Collection / $Profile..."
    $json = [IO.File]::ReadAllText($collPath, $Utf8NoBom) | ConvertFrom-Json

    # Strip ModernHUD * filters from AuxAudioDevice* and all sources.
    foreach ($prop in 'AuxAudioDevice1', 'AuxAudioDevice2', 'AuxAudioDevice3', 'DesktopAudioDevice1', 'DesktopAudioDevice2') {
        $dev = Get-JsonProp $json $prop
        if ($dev -and (Get-JsonProp $dev 'filters')) {
            $kept = @($dev.filters | Where-Object { -not $_.name.StartsWith($Prefix) })
            if ($kept.Count -gt 0) { $dev.filters = [object[]]$kept }
            else { $dev.PSObject.Properties.Remove('filters') }
        }
    }
    foreach ($src in @($json.sources)) {
        if (Get-JsonProp $src 'filters') {
            $kept = @($src.filters | Where-Object { -not $_.name.StartsWith($Prefix) })
            if ($kept.Count -gt 0) { $src.filters = [object[]]$kept }
            else { $src.PSObject.Properties.Remove('filters') }
        }
    }

    if (Test-Path -LiteralPath $backupStatePath) {
        $bk = [IO.File]::ReadAllText($backupStatePath, $Utf8NoBom) | ConvertFrom-Json

        # Restore any upgraded circular camera scenes before dropping ModernHUD scenes.
        foreach ($up in @(Get-JsonProp $bk 'upgradedMaskScenes' @())) {
            $sc = $json.sources | Where-Object { $_.id -eq 'scene' -and $_.name -eq $up.sceneName } | Select-Object -First 1
            if ($sc) {
                $sc.settings.items = [object[]]$up.origItems
                if (Get-JsonProp $up 'origFilters') { Set-JsonProp $sc 'filters' ([object[]]$up.origFilters) }
            }
        }
        # Restore any wrapped raw webcam items.
        foreach ($wr in @(Get-JsonProp $bk 'wrappedRawCamItems' @())) {
            $sc = $json.sources | Where-Object { $_.id -eq 'scene' -and $_.name -eq $wr.sceneName } | Select-Object -First 1
            if ($sc) {
                for ($idx = 0; $idx -lt $sc.settings.items.Count; $idx++) {
                    if ($sc.settings.items[$idx].id -eq $wr.itemId) {
                        $sc.settings.items[$idx] = $wr.origItem
                    }
                }
            }
        }
        # Restore modified scene item transforms.
        foreach ($mi in @(Get-JsonProp $bk 'modifiedSceneItems' @())) {
            $sc = $json.sources | Where-Object { $_.id -eq 'scene' -and $_.name -eq $mi.sceneName } | Select-Object -First 1
            if ($sc) {
                for ($idx = 0; $idx -lt $sc.settings.items.Count; $idx++) {
                    if ($sc.settings.items[$idx].id -eq $mi.itemId) {
                        $sc.settings.items[$idx] = $mi.origItem
                    }
                }
            }
        }
        # Restore basic.ini keys and streamEncoder.json.
        if (Test-Path -LiteralPath $basicIni) {
            foreach ($secProp in $bk.origBasicIni.PSObject.Properties) {
                $vals = [ordered]@{}
                foreach ($kProp in $secProp.Value.PSObject.Properties) {
                    if ($null -ne $kProp.Value) { $vals[$kProp.Name] = [string]$kProp.Value }
                }
                if ($vals.Count -gt 0) { Set-IniVals $basicIni $secProp.Name $vals }
            }
        }
        if (Get-JsonProp $bk 'hadStreamEncoder' $false) {
            $encBak = "$encoderJsonPath.pre-stream-setup.bak"
            if (Test-Path -LiteralPath $encBak) { Copy-Item -LiteralPath $encBak -Destination $encoderJsonPath -Force }
        } elseif (Test-Path -LiteralPath $encoderJsonPath) {
            Remove-Item -LiteralPath $encoderJsonPath -Force -ErrorAction SilentlyContinue
        }
        Remove-Item -LiteralPath $backupStatePath -Force -ErrorAction SilentlyContinue
    }

    # Drop ModernHUD Cutout / Border / Camera artifacts added by this script.
    $json.sources = [object[]]@($json.sources | Where-Object {
        -not ($_.name.StartsWith("${Prefix}Cutout - ") -or $_.name -eq "${Prefix}Webcam Border" -or
              $_.name -eq "${Prefix}Stream Camera" -or $_.name -eq "${Prefix}Stream Camera Cutout")
    })
    $json.scene_order = [object[]]@($json.scene_order | Where-Object {
        -not ($_.name.StartsWith("${Prefix}Cutout - ") -or $_.name -eq "${Prefix}Stream Camera" -or $_.name -eq "${Prefix}Stream Camera Cutout")
    })

    $outJson = $json | ConvertTo-Json -Depth 100
    $null = $outJson | ConvertFrom-Json
    [IO.File]::WriteAllText($collPath, $outJson, $Utf8NoBom)

    foreach ($pat in 'WebcamBorder-*.png', 'CircularMask-*.png') {
        Get-ChildItem -LiteralPath $modernHudDir -Filter $pat -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    }
    Write-Ok "Reverted stream setup changes in $Collection and $Profile."
    return
}

# ------------------------------------------------------- interactive prompts
if (-not $SkipStreamSettings -and $UploadMbps -eq 0) {
    if ($Silent) {
        $UploadMbps = 100
    } else {
        $ans = Read-Host 'Your internet upload speed in Mbps (press Enter for 100)'
        if ([string]::IsNullOrWhiteSpace($ans)) { $UploadMbps = 100 }
        elseif ($ans.Trim() -match '^\d+$') { $UploadMbps = [int]$ans.Trim() }
        else { throw "Invalid upload speed '$ans'. Enter a whole number like 100 or 300." }
    }
}

if (-not $SkipWebcamBorder -and -not $BorderStyle) {
    if ($Theme -eq 'None' -and -not $BorderColor) {
        $BorderStyle = 'None'
    } elseif ($Silent) {
        $BorderStyle = 'CyberHUD'
    } else {
        $customFiles = @(Get-CustomBorderFiles)
        $menu = @(
            @{ Label = 'CyberHUD        - Segmented sci-fi ring with radar ticks & brackets (Recommended)'; Value = 'CyberHUD' },
            @{ Label = 'NeonPulse       - Multi-layer neon glow ring with orbital arcs & nodes'; Value = 'NeonPulse' },
            @{ Label = 'TacticalChamfer - Octagonal chamfered esports frame with corner chevrons'; Value = 'TacticalChamfer' },
            @{ Label = 'GlassCard       - Rounded-square HUD glass frame matching RTSS Corner Card'; Value = 'GlassCard' },
            @{ Label = 'MinimalRing     - Clean thin gradient ring & drop shadow'; Value = 'MinimalRing' },
            @{ Label = 'None            - Clean mask cutout only, no border'; Value = 'None' }
        )
        foreach ($cf in $customFiles) {
            $menu += @{ Label = "Custom: $($cf.Name)"; Value = $cf.Name }
        }
        Write-Host ''
        Write-Host 'Choose a webcam border overlay (see obs\borders\preview.png):' -ForegroundColor Cyan
        for ($idx = 0; $idx -lt $menu.Count; $idx++) {
            Write-Host ("  [{0}] {1}" -f ($idx + 1), $menu[$idx].Label)
        }
        $pick = Read-Host "Pick [1-$($menu.Count)] (Enter = 1 CyberHUD)"
        if ([string]::IsNullOrWhiteSpace($pick)) {
            $BorderStyle = 'CyberHUD'
        } elseif ($pick.Trim() -match '^\d+$' -and [int]$pick.Trim() -ge 1 -and [int]$pick.Trim() -le $menu.Count) {
            $BorderStyle = $menu[[int]$pick.Trim() - 1].Value
        } else {
            $BorderStyle = $pick.Trim()
        }

        if ($BorderStyle -ne 'None' -and $Theme -eq 'Auto' -and -not $BorderColor) {
            Write-Host 'Colour theme: [1] Auto/Arctic  [2] Neon  [3] Amber  [4] Violet  [5] Mono' -ForegroundColor Cyan
            $tpick = Read-Host 'Pick theme [1-5] (Enter = Auto)'
            switch ($tpick.Trim()) {
                '2' { $Theme = 'Neon' }
                '3' { $Theme = 'Amber' }
                '4' { $Theme = 'Violet' }
                '5' { $Theme = 'Mono' }
            }
        }
    }
}
if ($Theme -eq 'None' -and -not $BorderColor) { $BorderStyle = 'None' }

$W = 1920; $H = 1080; $OutW = 1920; $OutH = 1080; $Fps = 60
if (Test-Path -LiteralPath $basicIni) {
    $v = Get-IniVal $basicIni 'Video' 'BaseCX';   if ($v) { $W = [int]$v }
    $v = Get-IniVal $basicIni 'Video' 'BaseCY';   if ($v) { $H = [int]$v }
    $v = Get-IniVal $basicIni 'Video' 'OutputCX'; if ($v) { $OutW = [int]$v } else { $OutW = $W }
    $v = Get-IniVal $basicIni 'Video' 'OutputCY'; if ($v) { $OutH = [int]$v } else { $OutH = $H }
    $v = Get-IniVal $basicIni 'Video' 'FPSCommon'; if ($v) { $Fps = [int]$v }
}
$gpu = Get-VideoHardwareInfo
Write-Ok "OBS $obsMajor detected ($ObsConfigDir)"
Write-Ok "Profile: $Profile | Collection: $Collection | Canvas: ${W}x${H} -> ${OutW}x${OutH} @ ${Fps}fps | GPU: $($gpu.Name)"

# ------------------------------------------------------- backups (first run)
New-Item -ItemType Directory -Path $modernHudDir -Force | Out-Null
if (-not (Test-Path -LiteralPath "$collPath.pre-stream-setup.bak")) {
    Copy-Item -LiteralPath $collPath -Destination "$collPath.pre-stream-setup.bak" -Force
}
if ((Test-Path -LiteralPath $basicIni) -and -not (Test-Path -LiteralPath "$basicIni.pre-stream-setup.bak")) {
    Copy-Item -LiteralPath $basicIni -Destination "$basicIni.pre-stream-setup.bak" -Force
}
if ((Test-Path -LiteralPath $encoderJsonPath) -and -not (Test-Path -LiteralPath "$encoderJsonPath.pre-stream-setup.bak")) {
    Copy-Item -LiteralPath $encoderJsonPath -Destination "$encoderJsonPath.pre-stream-setup.bak" -Force
}

$json = [IO.File]::ReadAllText($collPath, $Utf8NoBom) | ConvertFrom-Json

$backupState = $null
if (Test-Path -LiteralPath $backupStatePath) {
    $backupState = [IO.File]::ReadAllText($backupStatePath, $Utf8NoBom) | ConvertFrom-Json
} else {
    $backupState = [pscustomobject]@{
        collPath           = $collPath
        profileDir         = $Profile
        hadStreamEncoder   = (Test-Path -LiteralPath $encoderJsonPath)
        origBasicIni       = [pscustomobject]@{
            Output = [pscustomobject]@{
                Mode                = (Get-IniVal $basicIni 'Output' 'Mode')
                IPFamily            = (Get-IniVal $basicIni 'Output' 'IPFamily')
                NewSocketLoopEnable = (Get-IniVal $basicIni 'Output' 'NewSocketLoopEnable')
                DynamicBitrate      = (Get-IniVal $basicIni 'Output' 'DynamicBitrate')
            }
            AdvOut = [pscustomobject]@{
                Encoder             = (Get-IniVal $basicIni 'AdvOut' 'Encoder')
                Track1Bitrate       = (Get-IniVal $basicIni 'AdvOut' 'Track1Bitrate')
                ApplyServiceSettings = (Get-IniVal $basicIni 'AdvOut' 'ApplyServiceSettings')
            }
            Audio  = [pscustomobject]@{
                SampleRate   = (Get-IniVal $basicIni 'Audio' 'SampleRate')
                ChannelSetup = (Get-IniVal $basicIni 'Audio' 'ChannelSetup')
            }
        }
        upgradedMaskScenes = @()
        wrappedRawCamItems = @()
        modifiedSceneItems = @()
    }
}

# ------------------------------------------------------- 1. Mic filters
$micDevices = @()
foreach ($prop in 'AuxAudioDevice1', 'AuxAudioDevice2', 'AuxAudioDevice3') {
    $d = Get-JsonProp $json $prop
    if ($d -and (Get-JsonProp $d 'id') -eq 'wasapi_input_capture' -and (Get-JsonProp $d 'enabled' $true)) {
        $micDevices += $d
    }
}
foreach ($s in @($json.sources)) {
    if ($s.id -eq 'wasapi_input_capture' -and $s.enabled) { $micDevices += $s }
}
if ($Mic) {
    $micDevices = @($micDevices | Where-Object { $_.name -like "*$Mic*" })
}
$primaryMicName = if ($micDevices.Count -gt 0) { $micDevices[0].name } else { 'Mic/Aux' }
$primaryMicTrack = 1
if ($micDevices.Count -gt 0 -and $micDevices[0].mixers -gt 0) {
    for ($t = 1; $t -le 6; $t++) {
        if (($micDevices[0].mixers -band (1 -shl ($t - 1))) -ne 0) { $primaryMicTrack = $t; break }
    }
}

if (-not $SkipMicFilters) {
    if ($micDevices.Count -eq 0) {
        Write-Warn2 'No active microphone input source found in this scene collection; skipping mic filters.'
    } else {
        if ($GateCloseDb -gt $GateOpenDb) {
            $tmpDb = $GateCloseDb; $GateCloseDb = $GateOpenDb - 8.0
            Write-Warn2 "Adjusted GateCloseDb from $tmpDb to $GateCloseDb so it stays below GateOpenDb ($GateOpenDb)."
        }
        foreach ($m in $micDevices) {
            if (@(Get-JsonProp $m 'filters' @() | Where-Object { $_ -and $_.name.StartsWith('Couch ') }).Count -gt 0) {
                Write-Ok "Mic '$($m.name)' keeps its filters from setup-couch-audio.ps1."
                continue
            }
            $existingFilters = @()
            if (Get-JsonProp $m 'filters') {
                $existingFilters = @($m.filters | Where-Object { -not $_.name.StartsWith($Prefix) })
            }
            $newMicFilters = @(
                (New-ObsFilter "${Prefix}Noise Suppression" 'noise_suppress_filter' 'noise_suppress_filter_v2' @{
                    method = 'rnnoise'
                }),
                (New-ObsFilter "${Prefix}Noise Gate" 'noise_gate_filter' 'noise_gate_filter' @{
                    open_threshold  = [double]$GateOpenDb
                    close_threshold = [double]$GateCloseDb
                    attack_time     = 15
                    hold_time       = 250
                    release_time    = 180
                }),
                (New-ObsFilter "${Prefix}Compressor" 'compressor_filter' 'compressor_filter' @{
                    ratio            = 4.0
                    threshold        = -18.0
                    attack_time      = 6
                    release_time     = 60
                    output_gain      = 3.0
                    sidechain_source = 'none'
                }),
                (New-ObsFilter "${Prefix}Limiter" 'limiter_filter' 'limiter_filter' @{
                    threshold    = -3.0
                    release_time = 60
                })
            )
            Set-JsonProp $m 'filters' ([object[]]($newMicFilters + $existingFilters))
            Write-Ok "Mic filters set on '$($m.name)': RNNoise -> Gate ($GateOpenDb / $GateCloseDb dB) -> Compressor (4:1) -> Limiter (-3 dB)"
        }
    }
}

# ------------------------------------------------------- 2. Source Record
$allWebcams = @($json.sources | Where-Object {
    $_.id -eq 'dshow_input' -and $_.settings -and (Get-JsonProp $_.settings 'video_device_id')
})
if ($Camera) {
    $allWebcams = @($allWebcams | Where-Object { $_.name -like "*$Camera*" -or $_.settings.video_device_id -like "*$Camera*" })
}
$primaryCam = $allWebcams | Select-Object -First 1

if (-not $SkipSourceRecord) {
    if (-not $SkipPluginInstall) {
        $null = Install-SourceRecordPlugin $obsDir $ObsConfigDir $obsMajor $isPortable $PluginZipPath
    }
    if (-not $primaryCam) {
        Write-Warn2 'No active webcam source (dshow_input) found; skipping Source Record filter.'
    } else {
        if (-not $RecordDir) {
            $recIni = Get-IniVal $basicIni 'AdvOut' 'RecFilePath'
            if (-not $recIni) { $recIni = Get-IniVal $basicIni 'SimpleOutput' 'FilePath' }
            $RecordDir = ConvertFrom-QtIniPath $recIni
            if (-not $RecordDir) { $RecordDir = [Environment]::GetFolderPath('MyVideos') }
        }
        New-Item -ItemType Directory -Path $RecordDir -Force -ErrorAction SilentlyContinue | Out-Null

        $modeInt = switch ($SourceRecordMode) {
            'Streaming'            { 2 }
            'Recording'            { 3 }
            default                { 4 } # StreamingOrRecording
        }

        $srSettings = [ordered]@{
            record_mode         = $modeInt
            path                = $RecordDir
            filename_formatting = '%CCYY-%MM-%DD %hh-%mm-%ss - Webcam'
            rec_format          = 'mkv'
            audio_encoder       = 'ffmpeg_aac'
            audio_bitrate       = 160
            different_audio     = $true
            audio_track         = $primaryMicTrack
            audio_source        = $primaryMicName
        }
        switch ($gpu.Vendor) {
            'NVIDIA' {
                $srSettings.encoder      = 'nvenc'
                $srSettings.rate_control = 'CQP'
                $srSettings.cqp          = 20
                $srSettings.preset       = 'p5'
                $srSettings.preset2      = 'p5'
                $srSettings.multipass    = 'qres'
                $srSettings.profile      = 'high'
                $srSettings.lookahead    = $false
            }
            'AMD' {
                $srSettings.encoder      = 'amd'
                $srSettings.rate_control = 'CQP'
                $srSettings.qp_i         = 20
                $srSettings.qp_p         = 20
            }
            'Intel' {
                $srSettings.encoder      = 'qsv'
                $srSettings.rate_control = 'ICQ'
                $srSettings.icq_quality  = 20
            }
            default {
                $srSettings.encoder      = 'x264'
                $srSettings.rate_control = 'CRF'
                $srSettings.crf          = 20
                $srSettings.preset       = 'veryfast'
            }
        }

        $srFilter = New-ObsFilter "${Prefix}Source Record" 'source_record_filter' 'source_record_filter' $srSettings
        $otherCamFilters = @()
        if (Get-JsonProp $primaryCam 'filters') {
            $otherCamFilters = @($primaryCam.filters | Where-Object { $_.name -ne "${Prefix}Source Record" -and $_.id -ne 'source_record_filter' })
        }
        # Place Source Record first so it captures full 16:9 uncropped camera before Face Tracker or masks.
        Set-JsonProp $primaryCam 'filters' ([object[]](@($srFilter) + $otherCamFilters))
        Write-Ok "Source Record added to '$($primaryCam.name)' -> $RecordDir\... - Webcam.mkv (mode: $SourceRecordMode, audio: $primaryMicName only)"
    }
}

# ------------------------------------------------------- 3. Mask & Border
if (-not $SkipWebcamBorder) {
    $styleInfo = Resolve-BorderSelection $BorderStyle
    $S = [int][Math]::Round(0.8 * $H)
    $P = [int][Math]::Ceiling($S * 0.085)
    $B = $S + (2 * $P)
    $maskPath = Join-Path $modernHudDir "CircularMask-${W}x${H}.png"
    $borderPath = if ($styleInfo.Name -eq 'None') { '' } else { Join-Path $modernHudDir "WebcamBorder-${W}x${H}.png" }
    $colors = Resolve-BorderColors $Theme $BorderColor
    New-MaskAndBorderPngs $W $H $S $P $maskPath $borderPath $colors $styleInfo
    Write-Ok "Generated crisp mask ($($styleInfo.Name)): $maskPath"
    if ($borderPath) {
        $themeDesc = if ($styleInfo.Kind -eq 'Custom') { 'custom PNG' } else { $colors.Label }
        Write-Ok "Generated webcam border '$($styleInfo.Name)' ($themeDesc): $borderPath"
    }

    # Ensure single reusable border image source exists if border is enabled.
    $borderSource = $null
    if ($borderPath) {
        $borderSource = $json.sources | Where-Object { $_.name -eq "${Prefix}Webcam Border" -and $_.id -eq 'image_source' } | Select-Object -First 1
        if ($borderSource) {
            $borderSource.settings.file = ($borderPath -replace '\\', '/')
        } else {
            $borderSource = New-ObsSource "${Prefix}Webcam Border" 'image_source' @{ file = ($borderPath -replace '\\', '/') }
            $json.sources = [object[]](@($json.sources) + @($borderSource))
        }
    } else {
        $json.sources = [object[]]@($json.sources | Where-Object { $_.name -ne "${Prefix}Webcam Border" })
    }

    # Find existing masked camera scenes (e.g. "Circular Camera", "ModernHUD Camera", guest scenes).
    $maskedCamScenes = @($json.sources | Where-Object {
        $_.id -eq 'scene' -and -not $_.name.StartsWith("${Prefix}Cutout - ") -and $_.name -ne "${Prefix}Stream Camera Cutout" -and (
            ((Get-JsonProp $_ 'filters') -and @($_.filters | Where-Object { $_.id -eq 'mask_filter' -or $_.id -eq 'mask_filter_v2' }).Count -gt 0) -or
            (@($_.settings.items | Where-Object { $_.name -like "${Prefix}Cutout - *" }).Count -gt 0)
        )
    })

    $upgradedSceneNames = @()
    foreach ($camScene in $maskedCamScenes) {
        $cutoutName = "${Prefix}Cutout - $($camScene.name)"
        $alreadyUpgraded = @($camScene.settings.items | Where-Object { $_.name -eq $cutoutName }).Count -gt 0
        $existingCutout = $json.sources | Where-Object { $_.id -eq 'scene' -and $_.name -eq $cutoutName } | Select-Object -First 1

        if (-not $alreadyUpgraded) {
            # Save original scene layout + mask filter once for -Remove.
            $alreadySaved = @($backupState.upgradedMaskScenes | Where-Object { $_.sceneName -eq $camScene.name }).Count -gt 0
            if (-not $alreadySaved) {
                $backupState.upgradedMaskScenes = @($backupState.upgradedMaskScenes) + @([pscustomobject]@{
                    sceneName   = $camScene.name
                    origItems   = $camScene.settings.items
                    origFilters = (Get-JsonProp $camScene 'filters' @())
                })
            }
            $innerItems = @($camScene.settings.items)
            # Normalize webcam item inside cutout to 1:1 square centered at (W/2, H/2)
            $normItems = @()
            $nextId = 1
            foreach ($it in $innerItems) {
                $copy = $it | ConvertTo-Json -Depth 50 | ConvertFrom-Json
                Set-JsonProp $copy 'id' ($nextId++)
                Set-JsonProp $copy 'align' 0
                Set-JsonProp $copy 'bounds_type' 3
                Set-JsonProp $copy 'bounds_align' 0
                Set-JsonProp $copy 'bounds_crop' $true
                Set-JsonProp $copy 'crop_left' 0
                Set-JsonProp $copy 'crop_top' 0
                Set-JsonProp $copy 'crop_right' 0
                Set-JsonProp $copy 'crop_bottom' 0
                Set-JsonProp $copy 'pos' ([pscustomobject]@{ x = ($W / 2.0); y = ($H / 2.0) })
                Set-JsonProp $copy 'scale' ([pscustomobject]@{ x = 1.0; y = 1.0 })
                Set-JsonProp $copy 'bounds' ([pscustomobject]@{ x = [double]$S; y = [double]$S })
                Set-JsonProp $copy 'scale_filter' 'lanczos'
                foreach ($relProp in 'pos_rel', 'scale_rel', 'bounds_rel', 'scale_ref') {
                    if ($copy.PSObject.Properties[$relProp]) { $copy.PSObject.Properties.Remove($relProp) }
                }
                $normItems += $copy
            }
            $maskFilter = New-ObsFilter 'Circle Mask' 'mask_filter' 'mask_filter_v2' @{
                image_path = ($maskPath -replace '\\', '/')
                type       = 'mask_color_filter.effect'
            }
            if ($existingCutout) {
                $existingCutout.settings.items = [object[]]$normItems
                $existingCutout.settings.id_counter = $nextId - 1
                Set-JsonProp $existingCutout 'filters' ([object[]]@($maskFilter))
                $cutoutScene = $existingCutout
            } else {
                $cutoutScene = New-ObsScene $cutoutName $normItems @($maskFilter)
                $json.sources = [object[]](@($json.sources) + @($cutoutScene))
            }
        } else {
            $cutoutScene = $existingCutout
            if ($cutoutScene) {
                foreach ($cf in @(Get-JsonProp $cutoutScene 'filters' @())) {
                    if ($cf.id -eq 'mask_filter' -or $cf.id -eq 'mask_filter_v2') {
                        $cf.settings.image_path = ($maskPath -replace '\\', '/')
                    }
                }
            }
        }

        # Strip old mask filter off the wrapper scene and place Cutout + Border inside it.
        if (Get-JsonProp $camScene 'filters') {
            $keptSceneFilters = @($camScene.filters | Where-Object { $_.id -ne 'mask_filter' -and $_.id -ne 'mask_filter_v2' })
            if ($keptSceneFilters.Count -gt 0) { $camScene.filters = [object[]]$keptSceneFilters }
            else { $camScene.PSObject.Properties.Remove('filters') }
        }
        $wrapperItems = @((New-ObsItem $cutoutScene 1 0 0 $true))
        if ($borderSource) { $wrapperItems += (New-ObsItem $borderSource 2 0 0 $true) }
        $camScene.settings.items = [object[]]$wrapperItems
        $camScene.settings.id_counter = $wrapperItems.Count
        $upgradedSceneNames += $camScene.name
        Write-Ok "Upgraded camera scene '$($camScene.name)' with clean circle mask & border."
    }

    # If the user has NO masked camera scene yet, wrap raw webcam items in main scenes cleanly.
    if ($upgradedSceneNames.Count -eq 0 -and $primaryCam) {
        $cutoutName = "${Prefix}Stream Camera Cutout"
        $wrapName = "${Prefix}Stream Camera"
        $camNorm = New-ObsItem $primaryCam 1 ($W / 2.0) ($H / 2.0) $true @{
            align = 0; bounds_type = 3; bounds_align = 0; bounds_crop = $true
            bounds = [pscustomobject]@{ x = [double]$S; y = [double]$S }; scale_filter = 'lanczos'
        }
        $maskFilter = New-ObsFilter 'Circle Mask' 'mask_filter' 'mask_filter_v2' @{
            image_path = ($maskPath -replace '\\', '/')
            type       = 'mask_color_filter.effect'
        }
        $cutoutScene = New-ObsScene $cutoutName @($camNorm) @($maskFilter)
        $wrapItems = @((New-ObsItem $cutoutScene 1 0 0 $true))
        if ($borderSource) { $wrapItems += (New-ObsItem $borderSource 2 0 0 $true) }
        $wrapScene = New-ObsScene $wrapName $wrapItems
        $json.sources = [object[]](@($json.sources) + @($cutoutScene, $wrapScene))

        foreach ($sc in @($json.sources | Where-Object { $_.id -eq 'scene' -and $_.name -notin @($cutoutName, $wrapName) })) {
            foreach ($it in @($sc.settings.items)) {
                if ($it.source_uuid -eq $primaryCam.uuid) {
                    $backupState.wrappedRawCamItems = @($backupState.wrappedRawCamItems) + @([pscustomobject]@{
                        sceneName = $sc.name; itemId = $it.id
                        origItem  = ($it | ConvertTo-Json -Depth 50 | ConvertFrom-Json)
                    })
                    $it.name = $wrapScene.name
                    $it.source_uuid = $wrapScene.uuid
                }
            }
        }
        $upgradedSceneNames += $wrapName
        Write-Ok "Created '$wrapName' wrapping '$($primaryCam.name)' with circular mask & border."
    }

    # Normalize crop, 1:1 scale, Lanczos filtering, and corner margin in main scenes.
    $cropLeft = [int][Math]::Floor(($W - $B) / 2.0)
    $cropRight = $W - $B - $cropLeft
    $cropTop = [int][Math]::Floor(($H - $B) / 2.0)
    $cropBottom = $H - $B - $cropTop
    $targetD = [Math]::Round($H * ($CamSize / 100.0))
    $k = $targetD / [double]$S
    $scaledBox = $B * $k
    $margin = [Math]::Round($H * 0.012) # ~17px at 1440p

    foreach ($sc in @($json.sources | Where-Object { $_.id -eq 'scene' })) {
        # Determine content bounds (if scene has Display Capture, keep cam inside its horizontal span).
        $minX = 0.0; $maxX = [double]$W; $minY = 0.0; $maxY = [double]$H
        $dispItem = $sc.settings.items | Where-Object { $_.visible -and $_.name -like '*Display*' } | Select-Object -First 1
        $dispScale = Get-JsonProp $dispItem 'scale'
        $dispPos = Get-JsonProp $dispItem 'pos'
        if ($dispItem -and $dispScale -and $dispPos -and $dispScale.x -gt 0.1 -and $dispScale.x -lt 1.0 -and $dispPos.x -gt 0) {
            # e.g. 2560x1600 Display Capture scaled by 0.9 at x=128 sits inside [128..2432]
            $minX = [double]$dispPos.x
            $maxX = [double]$W - [double]$dispPos.x
        }

        foreach ($it in @($sc.settings.items)) {
            if ($upgradedSceneNames -notcontains $it.name) { continue }
            $alreadySavedItem = @($backupState.modifiedSceneItems | Where-Object { $_.sceneName -eq $sc.name -and $_.itemId -eq $it.id }).Count -gt 0
            if (-not $alreadySavedItem) {
                $backupState.modifiedSceneItems = @($backupState.modifiedSceneItems) + @([pscustomobject]@{
                    sceneName = $sc.name; itemId = $it.id
                    origItem  = ($it | ConvertTo-Json -Depth 50 | ConvertFrom-Json)
                })
            }

            # Detect current corner before resetting geometry if -Corner Keep
            $targetCorner = $Corner
            if ($targetCorner -eq 'Keep') {
                $oldPos = Get-JsonProp $it 'pos'
                $cxOld = if ($oldPos) { [double]$oldPos.x } else { 0.0 }
                $cyOld = if ($oldPos) { [double]$oldPos.y } else { 0.0 }
                $isRight = ($cxOld -ge ($W * 0.45))
                $isBottom = ($cyOld -ge ($H * 0.45))
                if ($isRight -and -not $isBottom) { $targetCorner = 'TopRight' }
                elseif ($isRight -and $isBottom) { $targetCorner = 'BottomRight' }
                elseif (-not $isRight -and $isBottom) { $targetCorner = 'BottomLeft' }
                else { $targetCorner = 'TopLeft' }
            }

            Set-JsonProp $it 'align' 5
            Set-JsonProp $it 'bounds_type' 0
            Set-JsonProp $it 'bounds' ([pscustomobject]@{ x = 0.0; y = 0.0 })
            Set-JsonProp $it 'crop_left' $cropLeft
            Set-JsonProp $it 'crop_right' $cropRight
            Set-JsonProp $it 'crop_top' $cropTop
            Set-JsonProp $it 'crop_bottom' $cropBottom
            Set-JsonProp $it 'scale' ([pscustomobject]@{ x = [double]$k; y = [double]$k })
            Set-JsonProp $it 'scale_filter' 'lanczos'
            foreach ($relProp in 'pos_rel', 'scale_rel', 'bounds_rel', 'scale_ref') {
                if ($it.PSObject.Properties[$relProp]) { $it.PSObject.Properties.Remove($relProp) }
            }

            $newX = switch ($targetCorner) {
                'TopRight'    { $maxX - $scaledBox - $margin }
                'BottomRight' { $maxX - $scaledBox - $margin }
                default       { $minX + $margin }
            }
            $newY = switch ($targetCorner) {
                'BottomLeft'  { $maxY - $scaledBox - $margin }
                'BottomRight' { $maxY - $scaledBox - $margin }
                default       { $minY + $margin }
            }
            Set-JsonProp $it 'pos' ([pscustomobject]@{ x = [Math]::Round($newX, 1); y = [Math]::Round($newY, 1) })
        }
    }
}

# ------------------------------------------------------- 4. Stream settings
if (-not $SkipStreamSettings -and (Test-Path -LiteralPath $basicIni)) {
    $svcName = 'Custom'
    if (Test-Path -LiteralPath $serviceJsonPath) {
        try {
            $svcObj = [IO.File]::ReadAllText($serviceJsonPath, $Utf8NoBom) | ConvertFrom-Json
            if ($svcObj.settings -and (Get-JsonProp $svcObj.settings 'service')) {
                $svcName = [string]$svcObj.settings.service
            }
        } catch {}
    }

    $isYouTube = ($svcName -like 'YouTube*')
    $isTwitch = ($svcName -like 'Twitch*')
    $safeCapKbps = [int][Math]::Floor($UploadMbps * 1000 * 0.70)

    # Pick codec
    $chosenCodec = $StreamCodec
    if ($chosenCodec -eq 'Auto') {
        if ($isYouTube -and ($gpu.Tier -in 'RTX20_30', 'RTX40Plus', 'AMF_Modern', 'Arc')) {
            $chosenCodec = 'HEVC'
        } else {
            $chosenCodec = 'H264'
        }
    }
    if ($isTwitch -and $chosenCodec -ne 'H264') { $chosenCodec = 'H264' }

    # Pick bitrate for resolution + fps + codec + service
    if ($isTwitch) {
        $targetKbps = if ($OutH -ge 1080 -and $Fps -ge 50) { 8000 } elseif ($OutH -ge 1080) { 6000 } else { 4500 }
        $maxServiceKbps = 8000
    } elseif ($isYouTube) {
        $maxServiceKbps = 51000
        if ($chosenCodec -in 'HEVC', 'AV1') {
            $targetKbps = if ($OutH -ge 2160 -and $Fps -ge 50) { 38000 }
                          elseif ($OutH -ge 2160) { 28000 }
                          elseif ($OutH -ge 1440 -and $Fps -ge 50) { 24000 }
                          elseif ($OutH -ge 1440) { 16000 }
                          elseif ($OutH -ge 1080 -and $Fps -ge 50) { 12000 }
                          else { 9000 }
        } else {
            $targetKbps = if ($OutH -ge 2160 -and $Fps -ge 50) { 45000 }
                          elseif ($OutH -ge 2160) { 35000 }
                          elseif ($OutH -ge 1440 -and $Fps -ge 50) { 30000 }
                          elseif ($OutH -ge 1440) { 20000 }
                          elseif ($OutH -ge 1080 -and $Fps -ge 50) { 16000 }
                          else { 10000 }
        }
    } else {
        $maxServiceKbps = 25000
        $targetKbps = if ($OutH -ge 1440 -and $Fps -ge 50) { 20000 } elseif ($OutH -ge 1080 -and $Fps -ge 50) { 12000 } else { 8000 }
    }
    $finalBitrate = [Math]::Max(3000, [Math]::Min($targetKbps, [Math]::Min($safeCapKbps, $maxServiceKbps)))

    # Map to OBS encoder ID + streamEncoder.json
    $encId = 'obs_x264'
    $encCfg = [ordered]@{ bitrate = $finalBitrate; keyint_sec = 2; rate_control = 'CBR' }
    if ($gpu.Vendor -eq 'NVIDIA') {
        if ($chosenCodec -eq 'AV1' -and $gpu.Tier -eq 'RTX40Plus') {
            $encId = 'obs_nvenc_av1_tex'
            $encCfg.preset = 'p6'; $encCfg.preset2 = 'p6'; $encCfg.tune = 'hq'; $encCfg.multipass = 'fullres'; $encCfg.bf = 2; $encCfg.lookahead = $false; $encCfg.psycho_aq = $true
        } elseif ($chosenCodec -eq 'HEVC' -and $gpu.Tier -ne 'GTX') {
            $encId = 'obs_nvenc_hevc_tex'
            $encCfg.preset = 'p6'; $encCfg.preset2 = 'p6'; $encCfg.profile = 'main'; $encCfg.tune = 'hq'; $encCfg.multipass = 'fullres'
            $encCfg.bf = if ($gpu.Tier -in 'RTX20_30', 'RTX40Plus', 'GTX16') { 2 } else { 0 }
            $encCfg.lookahead = $false; $encCfg.psycho_aq = $true
        } else {
            $encId = 'obs_nvenc_h264_tex'
            $encCfg.preset = 'p6'; $encCfg.preset2 = 'p6'; $encCfg.profile = 'high'; $encCfg.tune = 'hq'; $encCfg.multipass = 'fullres'
            $encCfg.bf = 2; $encCfg.lookahead = $false; $encCfg.psycho_aq = $true
        }
    } elseif ($gpu.Vendor -eq 'AMD') {
        $encId = if ($chosenCodec -eq 'HEVC') { 'h265_texture_amf' } else { 'h264_texture_amf' }
        $encCfg.preset = 'quality'
        $encCfg.profile = if ($chosenCodec -eq 'HEVC') { 'main' } else { 'high' }
    } elseif ($gpu.Vendor -eq 'Intel') {
        $encId = if ($chosenCodec -eq 'HEVC') { 'obs_qsv11_hevc' } else { 'obs_qsv11' }
        $encCfg.target_usage = 'TU2'
    } else {
        $encId = 'obs_x264'
        $encCfg.preset = 'veryfast'; $encCfg.profile = 'high'
    }

    Set-IniVals $basicIni 'Output' ([ordered]@{
        Mode                = 'Advanced'
        IPFamily            = 'IPv4'
        NewSocketLoopEnable = 'true'
        DynamicBitrate      = 'true'
    })
    Set-IniVals $basicIni 'AdvOut' ([ordered]@{
        Encoder              = $encId
        Track1Bitrate        = 160
        ApplyServiceSettings = 'true'
    })
    Set-IniVals $basicIni 'Audio' ([ordered]@{
        SampleRate   = 48000
        ChannelSetup = 'Stereo'
    })
    [IO.File]::WriteAllText($encoderJsonPath, ($encCfg | ConvertTo-Json -Depth 10), $Utf8NoBom)
    Write-Ok "Streaming tuned for $svcName ($($UploadMbps) Mbps upload): $encId @ $finalBitrate kbps CBR (DynamicBitrate + IPv4 + NewSocketLoop), 2s keyframes, 48 kHz / 160 kbps AAC"

    # Warn if streaming over Realtek RTL8852* Wi-Fi with Leisure Power Save active.
    try {
        $wifiUp = Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.InterfaceDescription -match 'RTL8852' } | Select-Object -First 1
        if ($wifiUp) {
            $lps = Get-NetAdapterAdvancedProperty -Name $wifiUp.Name -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -match 'Leisure Power Save' } | Select-Object -First 1
            if ($lps -and $lps.DisplayValue -ne 'Disabled') {
                Write-Warn2 "$($wifiUp.InterfaceDescription) has 'Leisure Power Save = $($lps.DisplayValue)'. Set it to Disabled in Device Manager (or use Ethernet) to avoid Wi-Fi upload drops."
            }
        }
    } catch {}
}

# ------------------------------------------------------- save JSON + backup
$outColl = $json | ConvertTo-Json -Depth 100
$null = $outColl | ConvertFrom-Json
[IO.File]::WriteAllText($collPath, $outColl, $Utf8NoBom)
[IO.File]::WriteAllText($backupStatePath, ($backupState | ConvertTo-Json -Depth 100), $Utf8NoBom)

Write-Host ''
Write-Ok 'All OBS changes applied cleanly.'
Write-Host 'Next steps:' -ForegroundColor Cyan
Write-Host '  1. Start OBS Studio and check Tools / Sources -> Filters on Mic and Webcam.'
Write-Host '  2. Test speaking with your game audio playing: adjust Noise Gate Open/Close dB if needed.'
Write-Host "  3. Do a 15s test record/stream and verify the '... - Webcam.mkv' file has full-frame cam + mic only."
Write-Host '  4. Run this script with -Remove anytime to undo.'
