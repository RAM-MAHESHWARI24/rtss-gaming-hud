#Requires -Version 5.1
<#
.SYNOPSIS
    Builds the RTSS overlay files from your settings, the style files and the
    colour themes.

.DESCRIPTION
    Reads:
      config\hud.config.psd1        your settings (plus hud.config.local.psd1)
      styles\*.psd1                 one file per HUD style
      themes\themes.psd1            colour palettes
    Writes, into the build folder:
      ModernHUD-<style>.ovl         one stand-alone overlay per style, handy for
                                    opening in RTSS's Overlay Editor
      ModernHUD-Fav1.ovl .. Fav3    the "decks" the hotkeys load. Each deck
                                    contains every style in your Cycle list
                                    and starts on one of your favourites
      ModernHUD\fav<k>-<nn>-*.txt   the page files the decks read their text from

    HOW THE "NEXT STYLE" HOTKEY WORKS
      RTSS has only four programmable overlay hotkeys, so we cannot give every
      style its own key. Instead, each deck has one layer per style, anchored
      where that style belongs on screen. Each layer shows one line of its own
      page file using the <F=file.txt> tag. Every page file has one line per
      style, and only one line of each file has content, so exactly one style
      is visible at a time. The "NextTextLine" overlay message, sent by the
      Next-style hotkey, moves every layer to its next line together. That
      makes the next style appear.

    You normally don't run this directly: install.bat and switch-hud.bat call it.

.PARAMETER OutputDir
    Where to write the files. Default: the "build" folder next to this script.
    Everything already in that folder is deleted first.

.PARAMETER RtssPath
    RTSS installation folder. Only used to read your framerate limit when
    TargetFps = 'Auto'. Optional.

.PARAMETER FpsLimitHint
    Use this framerate limit instead of reading it from RTSS when
    TargetFps = 'Auto'. install.ps1 passes its -FpsLimit here. -1 = unused.

.PARAMETER ConfigPath
    Use a different settings file (used by the tests).

.PARAMETER NoLocalConfig
    Ignore config\hud.config.local.psd1.

.PARAMETER ScreenHeight
    Pretend the screen is this many pixels tall when FontSize = 'Auto'
    (used by the tests). 0 = detect.

.PARAMETER Quiet
    Print nothing except errors.

.EXAMPLE
    .\build.ps1
    Builds into .\build using your settings.

.OUTPUTS
    An object describing what was built. install.ps1 uses it.
#>
[CmdletBinding()]
param(
    [string]$OutputDir = '',
    [string]$RtssPath = '',
    [int]$FpsLimitHint = -1,
    [string]$ConfigPath = '',
    [switch]$NoLocalConfig,
    [int]$ScreenHeight = 0,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$RepoRoot = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $RepoRoot 'lib\ModernHud.psm1') -Force -DisableNameChecking

if (-not $OutputDir) { $OutputDir = Join-Path $RepoRoot 'build' }

$Prefix    = Get-HudFilePrefix          # "ModernHUD" - every deployed file starts with this
$PageDir   = $Prefix                    # sub-folder of Plugins\Client\Overlays for page files
$Deg       = [string][char]0xB0         # degree sign, written as byte 0xB0 in Windows-1252
$MaxText   = 4000                       # OverlayEditor reads Text= into a 4096-byte buffer

# Every theme must define these colours (see themes\themes.psd1).
$ThemeKeys = @('Fps', 'Low', 'Avg', 'Gpu', 'Cpu', 'Vram', 'Ram', 'Label', 'Value', 'Unit',
               'Divider', 'Warn', 'Hot', 'Graph', 'Glass', 'Edge', 'Dim')

# Screen anchor name -> RTSS sticky position number. RTSS pins the matching
# point of the layer box to the matching point of the screen (0 = top-left
# corner of the box to the top-left corner of the screen, and so on).
$Anchors = [ordered]@{
    TopLeft = 0; TopCenter = 1; TopRight = 2
    MiddleLeft = 3; Center = 4; MiddleRight = 5
    BottomLeft = 6; BottomCenter = 7; BottomRight = 8
}

function Write-Info([string]$Message) { if (-not $Quiet) { Write-HudStep $Message } }

#region ---------------------------------------------------------------- Validation helpers

function Assert-Hex([string]$Value, [string]$What) {
    if ($Value -notmatch '^([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$') {
        throw "$What = '$Value' is not a colour. Use RRGGBB (e.g. 'FF0000') or AARRGGBB (e.g. 'B0000000')."
    }
}

function Get-Setting([hashtable]$Table, [string]$Key, $Default) {
    if ($Table.ContainsKey($Key) -and $null -ne $Table[$Key]) { return $Table[$Key] }
    return $Default
}

#endregion

#region ---------------------------------------------------------------- 1. Load settings, themes, styles

$config = Import-HudConfig -RepoRoot $RepoRoot -ConfigPath $ConfigPath -NoLocal:$NoLocalConfig
$themes = Import-PowerShellDataFile -LiteralPath (Join-Path $RepoRoot 'themes\themes.psd1')

$styles = [ordered]@{}
foreach ($file in (Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'styles') -Filter '*.psd1' | Sort-Object Name)) {
    $s = Import-PowerShellDataFile -LiteralPath $file.FullName
    $where = "styles\$($file.Name)"
    foreach ($req in 'Id', 'Name', 'Rows') {
        if (-not $s.ContainsKey($req) -or -not $s[$req]) { throw "$where is missing '$req'." }
    }
    if ($s.Id -notmatch '^[a-z0-9-]+$') { throw "$where : Id '$($s.Id)' may only contain lowercase letters, digits and dashes." }
    if ($styles.Contains($s.Id)) { throw "$where : Id '$($s.Id)' is already used by styles\$($styles[$s.Id].File)." }

    $anchor = [string](Get-Setting $s 'Anchor' 'TopLeft')
    if (-not $Anchors.Contains($anchor)) { throw "$where : Anchor '$anchor' must be one of: $($Anchors.Keys -join ', ')." }
    $bg = [string](Get-Setting $s 'Background' 'None')
    if ($bg -notin 'None', 'Glass') { throw "$where : Background must be 'None' or 'Glass'." }
    if ($bg -eq 'Glass' -and $anchor -ne 'TopLeft') {
        # RTSS moves a layer by its left/top margins after pinning it, so a
        # panel can only keep its gap from the screen edge in the top-left.
        throw "$where : Background = 'Glass' works only with Anchor = 'TopLeft' (RTSS cannot keep a gap between a panel and the right or bottom edge). Use Background = 'None' for other positions."
    }

    $styles[$s.Id] = @{
        Id          = $s.Id
        Name        = [string]$s.Name
        Description = [string](Get-Setting $s 'Description' '')
        Anchor      = $anchor
        Size        = [int](Get-Setting $s 'Size' 100)
        Glass       = ($bg -eq 'Glass')
        Margin      = [int](Get-Setting $s 'Margin' 0)
        Padding     = [int](Get-Setting $s 'Padding' 0)
        Width       = [int](Get-Setting $s 'Width' 0)
        Height      = [int](Get-Setting $s 'Height' 0)
        Rows        = @($s.Rows)
        File        = $file.Name
    }
}
if ($styles.Count -eq 0) { throw 'No style files found in the styles folder.' }

#endregion

#region ---------------------------------------------------------------- 2. Validate and resolve settings

# --- Theme
$themeName = [string](Get-Setting $config 'Theme' 'Arctic')
$themeMatch = $themes.Keys | Where-Object { $_ -ieq $themeName } | Select-Object -First 1
if (-not $themeMatch) { throw "Theme '$themeName' does not exist. Available: $($themes.Keys -join ', ')." }
$T = @{}
foreach ($k in $ThemeKeys) {
    if (-not $themes[$themeMatch].ContainsKey($k)) { throw "Theme '$themeMatch' in themes\themes.psd1 is missing the colour '$k'." }
    Assert-Hex $themes[$themeMatch][$k] "Theme $themeMatch colour $k"
    $T[$k] = $themes[$themeMatch][$k].ToUpperInvariant()
}
$overrides = Get-Setting $config 'ColorOverrides' @{}
foreach ($k in $overrides.Keys) {
    $key = $ThemeKeys | Where-Object { $_ -ieq $k } | Select-Object -First 1
    if (-not $key) { throw "ColorOverrides: '$k' is not a colour name. Use one of: $($ThemeKeys -join ', ')." }
    Assert-Hex $overrides[$k] "ColorOverrides.$k"
    $T[$key] = ([string]$overrides[$k]).ToUpperInvariant()
}

# --- GPU index and names
$gpuIndex = [int](Get-Setting $config 'GpuIndex' 1)
if ($gpuIndex -lt 1 -or $gpuIndex -gt 8) { throw "GpuIndex must be between 1 and 8 (it is $gpuIndex)." }
$G = "GPU$gpuIndex"

$gpuNameSetting = [string](Get-Setting $config 'GpuName' 'Auto')
# RTSS names the first GPU %GPU% and the others %GPU2%, %GPU3%...
# (there is no %GPU1%), although the sensors are "GPU1 ...", "GPU2 ...".
if ($gpuIndex -eq 1) { $gpuMacro = '%GPU%' } else { $gpuMacro = "%GPU$gpuIndex%" }
if ($gpuNameSetting -ieq 'Auto') { $gpuName = $gpuMacro } else { $gpuName = $gpuNameSetting }
$cpuNameSetting = [string](Get-Setting $config 'CpuName' 'AutoShort')
if ($cpuNameSetting -ieq 'Auto') { $cpuName = '%CPU%' }
elseif ($cpuNameSetting -ieq 'AutoShort') { $cpuName = '%CPUShort%' }
else { $cpuName = $cpuNameSetting }

# --- Font and AutoScale
$fontFace = [string](Get-Setting $config 'FontFace' 'Bahnschrift')
$fontWeight = [int](Get-Setting $config 'FontWeight' 700)
if ($fontWeight -lt 100 -or $fontWeight -gt 900) { throw "FontWeight must be between 100 and 900 (it is $fontWeight)." }
$fontSizeSetting = Get-Setting $config 'FontSize' 'Auto'
$autoScaleSetting = [bool](Get-Setting $config 'AutoScale' $false)
$autoScale = $autoScaleSetting -and ([string]$fontSizeSetting -ieq 'Auto')

$AutoScaleTiers = @(
    [pscustomobject]@{ Name = '720p';  MinHeight = 0;    FontHeight = -18 }
    [pscustomobject]@{ Name = '1080p'; MinHeight = 900;  FontHeight = -22 }
    [pscustomobject]@{ Name = '1200p'; MinHeight = 1200; FontHeight = -26 }
    [pscustomobject]@{ Name = '1440p'; MinHeight = 1440; FontHeight = -32 }
    [pscustomobject]@{ Name = '2160p'; MinHeight = 2160; FontHeight = -40 }
)
$initialTierName = ''

if ([string]$fontSizeSetting -ieq 'Auto') {
    $height = $ScreenHeight
    if ($height -le 0) {
        try {
            $height = (Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop |
                Where-Object { $_.CurrentVerticalResolution } |
                Measure-Object -Property CurrentVerticalResolution -Maximum).Maximum
        } catch { $height = 0 }
        if (-not $height) { $height = 1080 }
    }
    if ($autoScale) {
        $initialTier = @($AutoScaleTiers | Where-Object { $height -ge $_.MinHeight }) | Select-Object -Last 1
        if (-not $initialTier) { $initialTier = $AutoScaleTiers[0] }
        $initialTierName = $initialTier.Name
        # Master .ovl uses the 4K ceiling (-40) so every tier shrinks cleanly
        # via <S=...> tags in the page files without restarting RTSS.
        $fontHeight = -40
        $fontNote = "AutoScale, starts at $initialTierName"
    } else {
        if ($height -ge 2160) { $fontHeight = -40 }
        elseif ($height -ge 1440) { $fontHeight = -32 }
        elseif ($height -ge 1200) { $fontHeight = -26 }
        else { $fontHeight = -22 }
        $fontNote = "Auto for ${height}p"
    }
} else {
    $fontHeight = - [Math]::Abs([int]$fontSizeSetting)
    if ($fontHeight -gt -8 -or $fontHeight -lt -120) { throw "FontSize must be 'Auto' or a number between -8 and -120 (it is $fontSizeSetting)." }
    $fontNote = 'from config'
}

# --- Measuring (used to size glass panels and line up columns)
# RTSS measures boxes and fixed-width fields in "symbols" and "lines". One
# line is the font's line height. One symbol is 0.659 x the font height:
# measured on screen with RTSS 7.3.7 (21.1 px at FontHeight -32, Bahnschrift
# Bold). Text widths come from the font's Windows (GDI) glyph metrics, used
# the way RTSS uses them (see Measure-HudTextPx in lib\ModernHud.psm1).
$basePx  = [Math]::Abs($fontHeight)
$symPx   = 0.659 * $basePx
$linePx  = [double](Get-HudLineHeightPx -Face $fontFace -Height $basePx -Weight $fontWeight)
$hw      = Get-HudHardwareInfo
$gpuSlot = [Math]::Min($gpuIndex, $hw.Gpus.Count) - 1
# What RTSS will print for each macro, so the build knows how wide it is.
$MacroSamples = @{
    '%GPU%'       = (ConvertTo-RtssGpuName $hw.Gpus[0])
    '%GPUFull%'   = $hw.Gpus[0]
    '%CPU%'       = (ConvertTo-RtssCpuName $hw.CpuName)
    '%CPUShort%'  = (ConvertTo-RtssCpuName $hw.CpuName -Short)
    '%CPUFull%'   = $hw.CpuName
    '%RAM%'       = ('{0}GB' -f [Math]::Round($hw.RamGB))
    '%VRAM%'      = ('{0}GB' -f [Math]::Round($hw.GpuMemoryGB[0]))
    '%Driver%'    = '566.36'
}
for ($i = 1; $i -lt $hw.Gpus.Count; $i++) {
    $MacroSamples["%GPU$($i + 1)%"] = ConvertTo-RtssGpuName $hw.Gpus[$i]
    $MacroSamples["%GPU$($i + 1)Full%"] = $hw.Gpus[$i]
    $MacroSamples["%VRAM$($i + 1)%"] = '{0}GB' -f [Math]::Round($hw.GpuMemoryGB[$i])
}
$vramTotalSample = $hw.GpuMemoryGB[$gpuSlot].ToString('0.0', [Globalization.CultureInfo]::InvariantCulture)
$ramTotalSample  = ([double]$hw.RamGB).ToString('0.0', [Globalization.CultureInfo]::InvariantCulture)

# --- Target FPS (for FPS colours and graph scale)
$targetSetting = Get-Setting $config 'TargetFps' 'Auto'
$targetFps = 0
if ([string]$targetSetting -ieq 'Auto') {
    if ($FpsLimitHint -ge 0) {
        $targetFps = $FpsLimitHint
    } elseif ($RtssPath) {
        $limit = Get-IniValue -Path (Join-Path $RtssPath 'Profiles\Global') -Section 'Framerate' -Key 'Limit'
        if ($limit -match '^\d+$') { $targetFps = [int]$limit }
    }
    if ($targetFps -le 0) { $targetFps = 60 }
} else {
    $targetFps = [int]$targetSetting
    if ($targetFps -lt 20 -or $targetFps -gt 1000) { throw "TargetFps must be 'Auto' or a number between 20 and 1000 (it is $targetSetting)." }
}
$fpsWarnBelow = [int][Math]::Round($targetFps * 0.9)
$fpsHotBelow  = [int][Math]::Round($targetFps * 0.5)
# Frametime graph ceiling in ms: 2.5x the target frame time, kept within 12..50 ms.
$graphMaxMs = [int][Math]::Min(50, [Math]::Max(12, [Math]::Ceiling(2500.0 / $targetFps)))

# --- Thresholds
$th = Get-Setting $config 'Thresholds' @{}
$gpuWarn  = [int](Get-Setting $th 'GpuWarn' 75)
$gpuHot   = [int](Get-Setting $th 'GpuHot' 85)
$cpuWarn  = [int](Get-Setting $th 'CpuWarn' 80)
$cpuHot   = [int](Get-Setting $th 'CpuHot' 90)
$vramFull = [int](Get-Setting $th 'VramFull' 95)
if ($gpuWarn -ge $gpuHot) { throw "Thresholds: GpuWarn ($gpuWarn) must be lower than GpuHot ($gpuHot)." }
if ($cpuWarn -ge $cpuHot) { throw "Thresholds: CpuWarn ($cpuWarn) must be lower than CpuHot ($cpuHot)." }
$showBadges = [bool](Get-Setting $config 'ShowHotBadges' $true)

$refreshMs = [int](Get-Setting $config 'RefreshMs' 500)
if ($refreshMs -lt 100 -or $refreshMs -gt 5000) { throw "RefreshMs must be between 100 and 5000 (it is $refreshMs)." }

# --- Cycle and favourites
$cycle = @((Get-Setting $config 'Cycle' @($styles.Keys)) | ForEach-Object { [string]$_ })
if ($cycle.Count -eq 0) { throw 'Cycle must list at least one style.' }
$seen = @{}
foreach ($id in $cycle) {
    if (-not $styles.Contains($id)) { throw "Cycle: there is no style called '$id'. Available: $($styles.Keys -join ', ')." }
    if ($seen.ContainsKey($id)) { throw "Cycle lists '$id' twice." }
    $seen[$id] = $true
}
$favourites = @((Get-Setting $config 'Favourites' @($cycle[0])) | ForEach-Object { [string]$_ })
if ($favourites.Count -lt 1 -or $favourites.Count -gt 3) { throw "Favourites must list 1 to 3 styles (it lists $($favourites.Count))." }
foreach ($id in $favourites) {
    if ($cycle -notcontains $id) { throw "Favourites: '$id' must also be in the Cycle list." }
}

# --- Hotkeys (parsed here so a typo fails the build, not the install)
$hotkeyNames = 'Favourite1', 'Favourite2', 'Favourite3', 'NextStyle', 'HideShow', 'Limiter'
$hk = Get-Setting $config 'Hotkeys' @{}
$hotkeys = [ordered]@{}
$usedCodes = @{}
foreach ($name in $hotkeyNames) {
    $text = [string](Get-Setting $hk $name 'None')
    try { $code = ConvertTo-RtssHotkey -Combo $text }
    catch { throw "Hotkeys.$name : $($_.Exception.Message)" }
    if ($code -ne '00000000') {
        if ($usedCodes.ContainsKey($code)) { throw "Hotkeys: $name and $($usedCodes[$code]) both use '$text'. Give each a different key." }
        $usedCodes[$code] = $name
    }
    $hotkeys[$name] = [pscustomobject]@{ Name = $name; Text = $text; Code = $code }
}

#endregion

#region ---------------------------------------------------------------- 3. Sensor catalogue

function Get-SourceCatalog {
    <#
    .SYNOPSIS
        Every sensor ("data source") a style may use, keyed by the name used
        in %Name% macros, dynamic colours and <IF Name> tags.
    .DESCRIPTION
        The build adds only the sources a deck or style actually uses to its
        .ovl file. The HAL provider is RTSS's built-in hardware monitor, so no
        extra software is needed.
    #>
    $c = [ordered]@{}
    $add = {
        param($name, $units, $format, $formula, $id)
        $c[$name] = [pscustomobject]@{ Name = $name; Units = $units; Format = $format; Formula = $formula; Id = $id }
    }
    & $add "$G temperature"          "${Deg}C" '%.0f' ''          "$G temperature"
    & $add "$G usage"                '%'       '%.0f' ''          "$G usage"
    & $add "$G power"                'W'       '%.0f' ''          "$G power"
    & $add "$G clock"                'MHz'     '%.0f' ''          "$G clock"
    & $add "$G memory clock"         'MHz'     '%.0f' ''          "$G memory clock"
    & $add "$G fan speed"            '%'       '%.0f' ''          "$G fan speed"
    & $add "$G memory usage"         'GB'      '%.1f' 'x/1024'    "$G memory usage"
    & $add "$G total memory"         'GB'      '%.1f' 'x/1024'    "$G total memory"
    & $add "$G memory usage percent" '%'       '%.0f' ''          "$G memory usage percent"
    & $add 'CPU temperature'         "${Deg}C" '%.0f' ''          'CPU temperature'
    & $add 'CPU usage'               '%'       '%.0f' ''          'CPU usage'
    & $add 'CPU power'               'W'       '%.0f' ''          'CPU power'
    & $add 'CPU clock'               'MHz'     '%.0f' ''          'CPU clock'
    & $add 'RAM usage'               'GB'      '%.1f' 'x/1024'    'RAM usage'
    & $add 'Total RAM'               'GB'      '%.1f' 'x/1024'    'Total RAM'
    & $add 'RAM usage percent'       '%'       '%.0f' ''          'RAM usage percent'
    # Hidden on/off sources for the HOT badges: same sensor, but the formula
    # turns it into 1 (hot) or 0 (fine). <IF GpuHot> shows text only when 1.
    # (Names have no spaces because <IF ...> stops reading at a space.)
    & $add 'GpuHot'                  ''        '%.0f' "x>=$gpuHot" "$G temperature"
    & $add 'CpuHot'                  ''        '%.0f' "x>=$cpuHot" 'CPU temperature'
    return $c
}
$catalog = Get-SourceCatalog

#endregion

#region ---------------------------------------------------------------- 4. Token expansion

function Format-DynColor([string]$Value, [object[]]$Ranges) {
    # RTSS dynamic colour: <C=colour,min,max,colour,min,max,...(value,flags)>
    # An empty min/max means "open ended". RTSS itself only understands a
    # number or one of its own counters (FR, FT, FRAVG...) as the value, so a
    # sensor is passed as its %macro%: the Overlay Editor replaces it with the
    # live reading before RTSS reads the tag, e.g. (%GPU1 temperature%,0)
    # becomes (72,0). Flags 0 = solid colours, no blending between ranges.
    $parts = foreach ($r in $Ranges) { '{0},{1},{2}' -f $r[0], $r[1], $r[2] }
    return '<C=' + ($parts -join ',') + "($Value,0)>"
}

function Small([string]$Text, [string]$Colour) {
    # Small text sitting on the baseline: units such as "FPS", "W", "%".
    return "<C=$($T[$Colour])><S=-70>$Text<S><C>"
}

function Fld([int]$Symbols, [string]$Value) {
    # A live number in a fixed-width, right-aligned field: <A=-3>...<A> is
    # 3 "symbols" wide whatever the value, so numbers don't make the rest of
    # the line jump about as they change (99 -> 100) and columns stay lined
    # up. The \r right after the tag is an invisible character that makes RTSS
    # size the field in the current font size (RTSS's own text tables do the
    # same).
    return "<A=-$Symbols>\r$Value<A>"
}

function Get-GraphColour([string]$Colour) {
    # The frametime graph is drawn filled, so make it a little see-through.
    if ($Colour.Length -eq 8) { return $Colour }
    return "C0$Colour"
}

$dynFps  = Format-DynColor 'FR' @(@($T.Hot, '', $fpsHotBelow), @($T.Warn, $fpsHotBelow, $fpsWarnBelow), @($T.Fps, $fpsWarnBelow, ''))
$dynGpuT = Format-DynColor "%$G temperature%" @(@($T.Gpu, '', $gpuWarn), @($T.Warn, $gpuWarn, $gpuHot), @($T.Hot, $gpuHot, ''))
$dynCpuT = Format-DynColor '%CPU temperature%' @(@($T.Cpu, '', $cpuWarn), @($T.Warn, $cpuWarn, $cpuHot), @($T.Hot, $cpuHot, ''))
$dynVram = Format-DynColor "%$G memory usage percent%" @(@($T.Vram, '', $vramFull), @($T.Hot, $vramFull, ''))

function Resolve-Token([string]$Name, [string]$Arg) {
    # Returns the RTSS hypertext for one {TOKEN}, or $null if unknown.
    # Every token resets its own colour/size at the end, so tokens can be
    # placed anywhere without "leaking" style into the text after them.
    switch -CaseSensitive ($Name) {
        # ---- framerate
        # (Numbers sit in fixed-width fields, see Fld: 3 = up to "999",
        # 2 for temperatures, 4 for clocks.)
        'FPS_V'    { return $dynFps + (Fld 3 '<FR>') + '<C>' }
        'FPS_N'    { return (Fld 3 '<FR>') }
        'FPS'      { return $dynFps + (Fld 3 '<FR>') + '<C>' + (Small ' FPS' 'Unit') }
        'FPS_BIG'  { return "$dynFps<S=130>" + (Fld 3 '<FR>') + '<S><C>' + (Small ' FPS' 'Unit') }
        'FPS_HUGE' { return "$dynFps<S=200>" + (Fld 3 '<FR>') + '<S><C>' + (Small ' FPS' 'Unit') }
        'LOW1_V'   { return "<C=$($T.Low)>" + (Fld 3 '<FR10L>') + '<C>' }
        'LOW1'     { return (Small '1% LOW ' 'Label') + "<C=$($T.Low)>" + (Fld 3 '<FR10L>') + '<C>' }
        'LOW01_V'  { return "<C=$($T.Low)>" + (Fld 3 '<FR01L>') + '<C>' }
        'LOW01'    { return (Small '0.1% LOW ' 'Label') + "<C=$($T.Low)>" + (Fld 3 '<FR01L>') + '<C>' }
        'AVG_V'    { return "<C=$($T.Avg)>" + (Fld 3 '<FRAVG>') + '<C>' }
        'AVG'      { return (Small 'AVG ' 'Label') + "<C=$($T.Avg)>" + (Fld 3 '<FRAVG>') + '<C>' }
        'MIN_V'    { return "<C=$($T.Value)>" + (Fld 3 '<FRMIN>') + '<C>' }
        'MAX_V'    { return "<C=$($T.Value)>" + (Fld 3 '<FRMAX>') + '<C>' }
        'FT'       { return "<C=$($T.Value)>" + (Fld 3 '<FT>') + '<C>' + (Small ' ms' 'Unit') }
        'FT_GRAPH' {
            $w = 20
            if ($Arg) {
                if ($Arg -notmatch '^\d+$' -or [int]$Arg -lt 4 -or [int]$Arg -gt 120) { throw "{FT_GRAPH:$Arg}: width must be a number from 4 to 120." }
                $w = [int]$Arg
            }
            # <G=source,width,height,margin,min,max,flags>: negative width and
            # height are symbols and lines, min/max are milliseconds, flags
            # 1 = filled (an area chart, easier to read than a thin line).
            return "<C=$(Get-GraphColour $T.Graph)><G=Frametime,-$w,-2,1,0,$graphMaxMs,1><C>"
        }
        # ---- GPU
        'GPU'        { return $G }
        'GPU_NAME'   { return "<C=$($T.Gpu)>$gpuName<C>" }
        'GPU_TEMP'   { return $dynGpuT + (Fld 2 "%$G temperature%") + "${Deg}C<C>" }
        'GPU_LOAD'   { return "<C=$($T.Gpu)>" + (Fld 3 "%$G usage%") + '%<C>' }
        'GPU_PWR'    { return "<C=$($T.Value)>" + (Fld 3 "%$G power%") + '<C>' + (Small 'W' 'Unit') }
        'GPU_CLK'    { return "<C=$($T.Value)>" + (Fld 4 "%$G clock%") + '<C>' + (Small 'MHz' 'Unit') }
        'GPU_MEMCLK' { return "<C=$($T.Value)>" + (Fld 4 "%$G memory clock%") + '<C>' + (Small 'MHz' 'Unit') }
        'GPU_FAN'    { return "<C=$($T.Value)>" + (Fld 3 "%$G fan speed%") + '<C>' + (Small '%' 'Unit') }
        'HOT_GPU'    { if ($showBadges) { return "<IF GpuHot><C=$($T.Hot)><S=-70> HOT<S><C><IF>" } else { return '' } }
        # ---- CPU
        'CPU_NAME'   { return "<C=$($T.Cpu)>$cpuName<C>" }
        'CPU_TEMP'   { return $dynCpuT + (Fld 2 '%CPU temperature%') + "${Deg}C<C>" }
        'CPU_LOAD'   { return "<C=$($T.Cpu)>" + (Fld 3 '%CPU usage%') + '%<C>' }
        'CPU_PWR'    { return "<C=$($T.Value)>" + (Fld 3 '%CPU power%') + '<C>' + (Small 'W' 'Unit') }
        'CPU_CLK'    { return "<C=$($T.Value)>" + (Fld 4 '%CPU clock%') + '<C>' + (Small 'MHz' 'Unit') }
        'HOT_CPU'    { if ($showBadges) { return "<IF CpuHot><C=$($T.Hot)><S=-70> HOT<S><C><IF>" } else { return '' } }
        # ---- memory
        'VRAM'     { return $dynVram + (Fld 3 "%$G memory usage%") + "/%$G total memory%<S=-70> GB<S><C>" }
        'VRAM_PCT' { return $dynVram + (Fld 3 "%$G memory usage percent%") + '%<C>' }
        'RAM'      { return "<C=$($T.Ram)>" + (Fld 3 '%RAM usage%') + '/%Total RAM%<S=-70> GB<S><C>' }
        'RAM_PCT'  { return "<C=$($T.Ram)>" + (Fld 3 '%RAM usage percent%') + '%<C>' }
        # ---- info
        'API'  { return "<C=$($T.Value)><API><C>" }
        'RES'  { return "<C=$($T.Value)><RES><C>" }
        'TIME' { return "<C=$($T.Value)><TIME=%H:%M><C>" }
        # ---- layout and colour
        'SEP' { return "<C=$($T.Divider)>   |   <C>" }
        'TAB' { return '\t' }
        'DEG' { return $Deg }
        'L'   { return (Small $Arg 'Label') }
        'DIM' { return "<C=$($T.Dim)>$Arg<C>" }
        'C' {
            $key = $ThemeKeys | Where-Object { $_ -ieq $Arg } | Select-Object -First 1
            if (-not $key) { throw "{C:$Arg}: '$Arg' is not a theme colour. Use one of: $($ThemeKeys -join ', ')." }
            return "<C=$($T[$key])>"
        }
        '/C' { return '<C>' }
        'S' {
            if ($Arg -notmatch '^-?\d+$') { throw "{S:$Arg}: size must be a whole number of percent, e.g. {S:70} or {S:-70}." }
            return "<S=$Arg>"
        }
        '/S' { return '<S>' }
    }
    return $null
}

function Expand-StyleRow([string]$Row, [string]$Where) {
    $unknown = New-Object System.Collections.Generic.List[string]
    $evaluator = [System.Text.RegularExpressions.MatchEvaluator] {
        param($m)
        $value = Resolve-Token -Name $m.Groups[1].Value -Arg $m.Groups[2].Value
        if ($null -eq $value) { $unknown.Add($m.Value); return $m.Value }
        return $value
    }
    try {
        $out = [regex]::Replace($Row, '\{(/?[A-Za-z][A-Za-z0-9_]*)(?::([^{}]*))?\}', $evaluator)
    } catch {
        # Errors thrown inside the evaluator arrive wrapped; show the real message.
        $inner = $_.Exception
        while ($inner.InnerException) { $inner = $inner.InnerException }
        throw "$Where : $($inner.Message)"
    }
    if ($unknown.Count -gt 0) { throw "$Where : unknown token(s) $($unknown -join ', '). See styles\TOKENS.md for the full list." }
    if ($out -match '[{}]') { throw "$Where : a '{' or '}' is not part of a valid token. Tokens look like {FPS} or {L:TEXT}." }
    foreach ($m in [regex]::Matches($out, '%([A-Za-z][A-Za-z0-9 ]*)%')) {
        # RTSS fills in only sensors this overlay declares; a name the build
        # does not know would silently show nothing.
        $name = $m.Groups[1].Value
        # Built-in hardware macros from RTSS (HAL.cpp). The first GPU has no
        # number: %GPU%, %VRAM%, %Driver%; the others are %GPU2%, %VRAM2%...
        if ($name -notmatch '^(GPU([2-9])?(Full)?|VRAM[2-9]?|Driver[2-9]?|CPU|CPUFull|CPUShort|RAM|Time12|Time24|Date)$' -and -not $catalog.Contains($name)) {
            Write-HudWarn "$Where : %$name% is not a sensor the build knows, so it will show nothing. Known sensors: $($catalog.Keys -join ', ')."
        }
    }
    if (-not (Test-Cp1252Safe -Text $out)) { throw "$Where : contains a character that RTSS cannot display (emoji, box-drawing lines...). Use plain letters, digits and Windows-1252 symbols." }
    return $out
}

#endregion

#region ---------------------------------------------------------------- 5. Measuring and lining up

# Stand-in text for RTSS's live counters, so the build knows how much room
# they need where they are not inside a fixed-width field.
$TagSamples = @{
    '<FR>' = '144'; '<FR10L>' = '144'; '<FR01L>' = '144'; '<FRAVG>' = '144'; '<FRMIN>' = '144'; '<FRMAX>' = '144'
    '<FT>' = '16.7'; '<FC>' = '12345'; '<API>' = 'Direct3D12'; '<ARCH>' = 'x64'; '<RES>' = '2560x1440'
    '<APP>' = 'game.exe'; '<EXE>' = 'game.exe'
}

function Get-MacroSample([string]$Macro) {
    # A typical value for a %macro% (with the % signs), or $null if RTSS
    # will not replace it.
    if ($MacroSamples.ContainsKey($Macro)) { return $MacroSamples[$Macro] }
    $name = $Macro.Trim('%')
    if (-not $catalog.Contains($name)) { return $null }
    if ($name -match 'total memory$') { return $vramTotalSample }
    if ($name -eq 'Total RAM') { return $ramTotalSample }
    if ($name -match 'temperature$') { return '88' }
    if ($name -match 'clock$') { return '2850' }
    if ($name -match 'memory usage$|^RAM usage$') { return '10.5' }
    return '100'
}

function Get-LayerFontPx([double]$Scale) {
    # A layer's Size makes RTSS draw that layer with its own font, rounded
    # DOWN to whole pixels: 130% of 32 px is 41 px, not 41.6 (measured).
    return [int][Math]::Floor($basePx * $Scale + 1e-9)
}

function Get-LayerSymPx([double]$Scale) {
    # One symbol (field and box unit) in a layer of that Size.
    return 0.659 * (Get-LayerFontPx $Scale)
}

function Get-TextFont([bool]$AtLayer, [double]$Scale) {
    # How RTSS draws text of a given size (measured on screen with RTSS
    # 7.3.7). Returns @(fontPx, shrink, symbolPx):
    #   bigger than 100% (a layer's Size or <S=n>): a font of its own,
    #     floor(FontHeight x size) px, with symbols of 0.659 x that;
    #   a layer's Size below 100%: the base font's characters shrunk to
    #     floor(FontHeight x Size) px, symbols 0.659 x that;
    #   <S=n> below 100: the base font shrunk by exactly n%, symbols too.
    $floorPx = Get-LayerFontPx $Scale
    if ($Scale -ge 1) { return @($floorPx, 1.0, (0.659 * $floorPx)) }
    if ($AtLayer) { return @($basePx, ($floorPx / $basePx), (0.659 * $floorPx)) }
    return @($basePx, $Scale, ($symPx * $Scale))
}

function Measure-HudRun([System.Text.StringBuilder]$Run, [object[]]$Font) {
    # Width in pixels of plain text that is all one size. Empties $Run.
    if ($Run.Length -eq 0) { return 0.0 }
    $w = Measure-HudTextPx -Face $fontFace -Height $Font[0] -Weight $fontWeight -Text $Run.ToString() -Scale $Font[1]
    [void]$Run.Clear()
    return [double]$w
}

function Measure-HudText([string]$Text, [double]$LayerScale) {
    # Returns @(width, height) in pixels of one row of RTSS hypertext drawn
    # in a layer whose Size is $LayerScale (0.85 = 85%). It follows what RTSS
    # does on screen (checked with RTSS 7.3.7):
    #   Size    the layer's own text size (see Get-TextFont for how RTSS
    #           turns sizes into fonts and symbol widths);
    #   <S=n>   is n% of the base font (not of the layer);
    #   <S>     goes back to the layer's own size;
    #   <A=n>   a field is exactly |n| symbols wide, in the size it starts in;
    #   <G=..>  a graph with negative width/height is that many symbols/lines;
    #   <IF x>a<ELSE>b<IF>  only one branch shows, so it takes the room of
    #           the wider one.
    $scale = $LayerScale; $atLayer = $true; $tall = $LayerScale; $width = 0.0; $graphH = 0.0
    $inField = $false
    $run = New-Object System.Text.StringBuilder; $runFont = Get-TextFont $true $LayerScale
    $ifStart = $null; $thenW = $null
    foreach ($m in [regex]::Matches($Text, '<[^<>]*>|%[A-Za-z][A-Za-z0-9 ]*%|\\[rntb]|.')) {
        $v = $m.Value
        if ($inField) {
            # A field's content takes no extra room, but a size set inside
            # it is still in effect after it.
            if ($v -eq '<A>') { $inField = $false }
            elseif ($v -match '^<S=(-?\d+)>$') { $scale = [Math]::Abs([int]$Matches[1]) / 100.0; $atLayer = $false }
            elseif ($v -eq '<S>') { $scale = $LayerScale; $atLayer = $true }
            continue
        }
        $plain = $null
        $sym = (Get-TextFont $atLayer $scale)[2]
        if ($v.Length -gt 1 -and $v[0] -eq '<') {
            if ($v -match '^<IF[ >]' -or $v -eq '<ELSE>') {
                $width += Measure-HudRun $run $runFont
                if ($v -eq '<ELSE>') {
                    if ($null -ne $ifStart) { $thenW = $width - $ifStart; $width = $ifStart }
                } elseif ($v -eq '<IF>') {
                    if ($null -ne $ifStart -and $null -ne $thenW) { $width = $ifStart + [Math]::Max($thenW, $width - $ifStart) }
                    $ifStart = $null; $thenW = $null
                } else {
                    $ifStart = $width; $thenW = $null
                }
                continue
            }
            if ($v -match '^<S=(-?\d+)>$') { $scale = [Math]::Abs([int]$Matches[1]) / 100.0; $atLayer = $false; continue }
            if ($v -eq '<S>') { $scale = $LayerScale; $atLayer = $true; continue }
            if ($v -match '^<A=(-?\d+)>$') {
                $width += [Math]::Abs([int]$Matches[1]) * $sym
                $tall = [Math]::Max($tall, $scale); $inField = $true; continue
            }
            if ($v -match '^<G=[^,>]*,(-?\d+),(-?\d+)') {
                $gw = [double]$Matches[1]; $gh = [double]$Matches[2]
                if ($gw -lt 0) { $gw = - $gw * $sym }
                if ($gh -lt 0) { $gh = - $gh * $linePx * $scale }
                $width += $gw; $graphH = [Math]::Max($graphH, $gh); continue
            }
            if ($TagSamples.ContainsKey($v)) { $plain = $TagSamples[$v] }
            elseif ($v -match '^<TIME') { $plain = '23:59' }
            else { continue }   # colours, <IF>, <D>, <B>... take no room
        } elseif ($v.Length -gt 1 -and $v[0] -eq '%') {
            $plain = Get-MacroSample $v
            if ($null -eq $plain) { $plain = $v }   # just text with two % signs in it
        } elseif ($v.Length -eq 2 -and $v[0] -eq '\') {
            continue   # \r and friends are invisible
        } else {
            $plain = $v
        }
        $font = Get-TextFont $atLayer $scale
        if ($font[0] -ne $runFont[0] -or $font[1] -ne $runFont[1]) { $width += Measure-HudRun $run $runFont; $runFont = $font }
        [void]$run.Append($plain)
        $tall = [Math]::Max($tall, $scale)
    }
    $width += Measure-HudRun $run $runFont
    return @($width, [Math]::Max($linePx * $tall, $graphH))
}

function Format-Pad([double]$Px, [double]$Scale) {
    # Invisible padding $Px pixels wide (to a fraction of a pixel) in a layer
    # of that Size, made of empty fields, which RTSS places exactly: whole
    # symbols at the layer's size, then symbols at 20% (4.2 px each at the
    # default font), then one symbol at 20-40% for the rest. (Sizes below
    # 20% are avoided: RTSS mis-places fields at very small sizes.)
    if ($Px -lt 0.5) { return '' }
    $sym = Get-LayerSymPx $Scale
    $fine = $symPx * 0.2
    $k = [int][Math]::Floor($Px / $sym)
    $rest = $Px - $k * $sym
    $j = [int][Math]::Floor($rest / $fine)
    $rest -= $j * $fine
    $t = 0   # size of the last symbol, in %
    if ($rest -ge 0.1) {
        if ($j -eq 0 -and $k -gt 0) {
            $k--; $rest += $sym
            $j = [int][Math]::Floor($rest / $fine); $rest -= $j * $fine
        }
        if ($j -gt 0) { $j--; $rest += $fine; $t = [int][Math]::Round($rest / ($symPx * 0.01)) }
        elseif ($rest -ge $fine / 2) { $t = 20 }
    }
    $out = ''
    if ($k -gt 0) { $out = "<A=$k>\r <A>" }
    if ($j -gt 0) { $out += "<S=20><A=$j>\r <A>" }
    if ($t -gt 0) { $out += "<S=$t><A=1>\r <A>" }
    if ($j -gt 0 -or $t -gt 0) { $out += '<S>' }
    return $out
}

function Add-ConditionalPad([string]$Row, [double]$Scale) {
    # A badge such as <IF GpuHot> HOT<IF> shows its text only some of the
    # time. Give it an <ELSE> of invisible padding just as wide, so whatever
    # follows (the next column, the panel's edge, a right-pinned HUD) stays
    # where it is when the badge comes and goes. Blocks that already have
    # an <ELSE> are left alone, and so are blocks inside a fixed-width field
    # (such as a {TAB} column): the field keeps its width anyway.
    $out = New-Object System.Text.StringBuilder
    $last = 0
    foreach ($m in [regex]::Matches($Row, '<IF (!?[^<> ]+)>((?:(?!<IF[ >]|<ELSE>).)*?)<IF>')) {
        [void]$out.Append($Row.Substring($last, $m.Index - $last))
        $before = $Row.Substring(0, $m.Index)
        $pad = ''
        if ($before.LastIndexOf('<A=') -le $before.LastIndexOf('<A>')) {
            $pad = Format-Pad (Measure-HudText $m.Groups[2].Value $Scale)[0] $Scale
        }
        if ($pad -eq '') { [void]$out.Append($m.Value) }
        else { [void]$out.Append('<IF ' + $m.Groups[1].Value + '>' + $m.Groups[2].Value + '<ELSE>' + $pad + '<IF>') }
        $last = $m.Index + $m.Length
    }
    [void]$out.Append($Row.Substring($last))
    return $out.ToString()
}

function Format-Columns([string[]]$Rows, [double]$Scale) {
    # {TAB} splits a row into columns. Every column except a row's last one
    # is made as wide as the widest cell in that column, so the next column
    # starts at the same place in every row. (RTSS's own tab stops are fixed,
    # every ~140 px, so a long label would push its value to the next stop.)
    # A cell of plain text goes into a fixed-width field, which RTSS lines up
    # exactly. A cell with live numbers already uses fields, and RTSS cannot
    # put a field inside a field, so it is padded with empty fields instead
    # (Format-Pad), sized from the cell's measured width.
    $cells = New-Object System.Collections.Generic.List[object]
    $hasTabs = $false
    foreach ($r in $Rows) {
        $c = @($r -split '\\t')
        if ($c.Count -gt 1) { $hasTabs = $true }
        $cells.Add($c)
    }
    if (-not $hasTabs) { return [pscustomobject]@{ Rows = $Rows; Columns = $false } }
    $sym = Get-LayerSymPx $Scale
    $colW = @{}
    foreach ($c in $cells) {
        for ($j = 0; $j -lt $c.Count - 1; $j++) {
            $w = (Measure-HudText $c[$j] $Scale)[0]
            if (-not $colW.ContainsKey($j) -or $colW[$j] -lt $w) { $colW[$j] = $w }
        }
    }
    $colSym = @{}
    foreach ($j in @($colW.Keys)) { $colSym[$j] = [int][Math]::Ceiling(($colW[$j] + 0.6 * $sym) / $sym) }
    $out = @()
    foreach ($c in $cells) {
        $row = ''
        for ($j = 0; $j -lt $c.Count; $j++) {
            if ($j -eq $c.Count - 1) { $row += $c[$j] }
            elseif ($c[$j] -notmatch '<A=') { $row += "<A=$($colSym[$j])>\r" + $c[$j] + '<A>' }
            else {
                # The padding must start at the layer's own size.
                $sizes = [regex]::Matches($c[$j], '<S(=-?\d+)?>')
                $reset = ''
                if ($sizes.Count -gt 0 -and $sizes[$sizes.Count - 1].Value -ne '<S>') { $reset = '<S>' }
                $row += $c[$j] + $reset + (Format-Pad ($colSym[$j] * $sym - (Measure-HudText $c[$j] $Scale)[0]) $Scale)
            }
        }
        $out += $row
    }
    return [pscustomobject]@{ Rows = $out; Columns = $true }
}

#endregion

#region ---------------------------------------------------------------- 6. Render every style

function Scale-RowSizes([string]$Row, [double]$Multiplier) {
    # Scales every <S=n> tag inside a row by $Multiplier (used by AutoScale
    # tiers). Keeps the sign and clamps magnitude to >= 20 so RTSS never hits
    # its small-size field-placement bug.
    if ([Math]::Abs($Multiplier - 1.0) -lt 0.0001) { return $Row }
    return [regex]::Replace($Row, '<S=(-?\d+)>', {
        param($m)
        $n = [int]$m.Groups[1].Value
        $mag = [int][Math]::Max(20, [Math]::Round([Math]::Abs($n) * $Multiplier))
        if ($n -lt 0) { return "<S=-$mag>" }
        return "<S=$mag>"
    })
}

function Render-AllStyles([double]$TierMultiplier, [bool]$DynamicScale) {
    # How RTSS places a layer (measured on screen): it pins the layer to its
    # anchor, then moves the text by the layer's LEFT and TOP margins. So for a
    # top or left edge the margin is a gap, as expected, but for a right or
    # bottom edge it pushes the text off the screen. The build therefore only
    # uses the left/top margins, and makes the gap at the right edge with
    # invisible padding at the end of each row instead.
    $result = [ordered]@{}
    foreach ($id in $styles.Keys) {
        $s = $styles[$id]
        $effPct = [int][Math]::Max(20, [Math]::Round($s.Size * $TierMultiplier))
        $scale = $effPct / 100.0
        $rows = @()
        for ($i = 0; $i -lt $s.Rows.Count; $i++) {
            $expanded = Expand-StyleRow -Row ([string]$s.Rows[$i]) -Where "styles\$($s.File) row $($i + 1)"
            if ($DynamicScale) { $expanded = Scale-RowSizes $expanded $TierMultiplier }
            $rows += $expanded
        }
        # Columns first: a column cell that holds a HOT badge becomes one
        # fixed-width field, which is exact. Badges elsewhere then get their
        # invisible stand-in.
        $cols = Format-Columns $rows $scale
        $rows = @(foreach ($r in $cols.Rows) { Add-ConditionalPad $r $scale })

        $sizes = @(foreach ($r in $rows) { , (Measure-HudText $r $scale) })
        $contentW = ($sizes | ForEach-Object { $_[0] } | Measure-Object -Maximum).Maximum
        $contentH = ($sizes | ForEach-Object { $_[1] } | Measure-Object -Sum).Sum

        $right  = $s.Anchor -like '*Right'
        $center = $s.Anchor -in 'TopCenter', 'Center', 'BottomCenter'
        if (-not $s.Glass) {
            # RTSS starts every row at the left of the layer. For a style pinned
            # to the right (or centre) pad the shorter rows so they end (or are
            # centred) where the longest one does. Not for column styles: that
            # would undo the columns.
            if (-not $cols.Columns -and ($right -or $center)) {
                for ($i = 0; $i -lt $rows.Count; $i++) {
                    $pad = $contentW - $sizes[$i][0]
                    if ($center) { $pad = $pad / 2 }
                    $rows[$i] = (Format-Pad $pad $scale) + $rows[$i]
                }
            }
            $edgeMargin = if ($DynamicScale) { [Math]::Max(2, [int][Math]::Round($s.Margin * $TierMultiplier)) } else { $s.Margin }
            if ($right -and $edgeMargin -gt 0) {
                $gap = Format-Pad $edgeMargin $scale
                for ($i = 0; $i -lt $rows.Count; $i++) { $rows[$i] += $gap }
            }
            if ($s.Anchor -like 'Bottom*' -and $edgeMargin -gt 0) {
                # The gap at the bottom edge: one more row holding just a space,
                # in a size whose line is about Margin pixels tall (>= 20%).
                $k = [int][Math]::Max(20, [Math]::Round(100.0 * $edgeMargin / $linePx))
                $rows += "<S=$k> "
                $contentH += $linePx * $k / 100.0
            }
        }

        # Rows are joined with a literal \n; RTSS turns it into a line break.
        $text = $rows -join '\n'
        if ($DynamicScale) {
            # In AutoScale mode the .ovl layer keeps Size=100 and each tier's
            # page file sets its own size via <S=effPct><D>...<D><S>.
            if ($effPct -ne 100) { $text = "<S=$effPct><D>$text<D><S>" }
        } elseif ($s.Size -ne 100) {
            # The layer's Size wraps this text as <S=85>...<S>. Inside it, every
            # <S> reset (after a small unit such as "W") would jump back to 100%.
            # <D>...<D> makes the layer's own size the default for that block,
            # the same trick RTSS uses for its text tables.
            $text = "<D>$text<D>"
        }
        if ($text.Length -gt $MaxText) {
            throw "styles\$($s.File) is too long for RTSS ($($text.Length) characters after expansion, maximum $MaxText). Remove a few tokens."
        }

        $r = [ordered]@{ Style = $s; Text = $text; BgTag = '<B=0,0,R10>'; Sticky = $Anchors[$s.Anchor]; ContentW = $contentW; ContentH = $contentH; LayerSize = $(if ($DynamicScale) { 100 } else { $s.Size }) }
        if ($s.Glass) {
            if ($DynamicScale) {
                # Dynamic glass panel: ExtentX/Y stay 0 in the .ovl and each
                # tier draws an exact pixel-sized rounded box <B=w,h,Rrad> from
                # its panel page file, so the box resizes cleanly with the text.
                $textPadY = [Math]::Max(0, $s.Padding - [int][Math]::Round(($linePx - $basePx) * 0.7))
                $fillW = [int][Math]::Ceiling($contentW + 2 * $s.Padding)
                $fillH = [int][Math]::Ceiling($contentH + 2 * $textPadY)
                if ($s.Width -gt 0)  { $fillW = [int][Math]::Ceiling($s.Width * $symPx * $TierMultiplier) }
                if ($s.Height -gt 0) { $fillH = [int][Math]::Ceiling($s.Height * $linePx * $TierMultiplier) }
                $rad = [int][Math]::Max(6, [Math]::Round(10 * $TierMultiplier))
                $r.BgTag = "<B=$fillW,$fillH,R$rad>"
                $r.ExtentX = 0
                $r.ExtentY = 0
                $r.PanelMargins = @($s.Margin, $s.Margin, 0, 0)
                $r.TextMargins = @(($s.Margin + $s.Padding), ($s.Margin + $textPadY), 0, 0)
            } else {
                # The panel's box is measured in whole symbols and lines; the panel
                # layer's right/bottom margins trim the fill to the exact size.
                # Text has empty space above capitals and below the baseline built
                # in, so the top/bottom padding is reduced by that much to look even.
                $padY = [Math]::Max(0, $s.Padding - [int][Math]::Round(($linePx - $basePx) * $scale))
                $fillW = $contentW + 2 * $s.Padding
                $fillH = $contentH + 2 * $padY
                if ($s.Width -gt 0) { $boxW = $s.Width; $fillW = $boxW * $symPx - 2 * $s.Margin }
                else { $boxW = [int][Math]::Ceiling(($s.Margin + $fillW) / $symPx) }
                if ($s.Height -gt 0) { $boxH = $s.Height; $fillH = $boxH * $linePx - 2 * $s.Margin }
                else { $boxH = [int][Math]::Ceiling(($s.Margin + $fillH) / $linePx) }
                $r.ExtentX = - $boxW
                $r.ExtentY = - $boxH
                $r.PanelMargins = @($s.Margin, $s.Margin,
                    [Math]::Max(0, [int][Math]::Floor($boxW * $symPx - $s.Margin - $fillW)),
                    [Math]::Max(0, [int][Math]::Floor($boxH * $linePx - $s.Margin - $fillH)))
                $r.TextMargins = @(($s.Margin + $s.Padding), ($s.Margin + $padY), 0, 0)
            }
        } else {
            # See-through styles need no box: RTSS sizes the layer to its text.
            $r.ExtentX = 0
            $r.ExtentY = 0
            $ml = 0; $mt = 0
            if ($s.Anchor -like '*Left') { $ml = $s.Margin }
            if ($s.Anchor -like 'Top*') { $mt = $s.Margin }
            $r.TextMargins = @($ml, $mt, 0, 0)
        }
        $result[$id] = [pscustomobject]$r
    }
    return $result
}

$renderedByTier = [ordered]@{}
if ($autoScale) {
    foreach ($tier in $AutoScaleTiers) {
        $mult = [Math]::Abs($tier.FontHeight) / [double]$basePx
        $renderedByTier[$tier.Name] = Render-AllStyles -TierMultiplier $mult -DynamicScale $true
    }
    $rendered = $renderedByTier[$initialTierName]
} else {
    $rendered = Render-AllStyles -TierMultiplier 1.0 -DynamicScale $false
}

#endregion

#region ---------------------------------------------------------------- 7. Overlay file writer

function Get-UsedSources([string[]]$Texts) {
    # Pick the catalogue sources that appear in any of the texts.
    $all = $Texts -join "`n"
    $used = @()
    foreach ($name in $catalog.Keys) {
        # (Dynamic colours name their sensor as a %macro% too, so they are
        # covered by the first test.)
        if ($all.Contains("%$name%") -or $all -match ('<IF !?' + [regex]::Escape($name) + '>')) {
            $used += $catalog[$name]
        }
    }
    return $used
}

function New-LayerSet([object]$R, [string]$BgText, [string]$FgText) {
    # The layers for one style. Glass styles get two layers: a rounded panel
    # behind and the text in front, both pinned to the same spot.
    # Margins are (left, top, right, bottom) in pixels, from section 6.
    $s = $R.Style
    $layers = @()
    if ($s.Glass) {
        # <B=0,0,R10> fills the layer's box, minus its margins, with the
        # layer's text colour and rounded corners: that is the panel.
        $m = $R.PanelMargins
        $layers += [ordered]@{
            Name = "$($s.Name) (glass panel)"; Text = $BgText
            PositionSticky = $R.Sticky; ExtentX = $R.ExtentX; ExtentY = $R.ExtentY; ExtentOrigin = 0
            TextColor = $T.Glass
            MarginLeft = $m[0]; MarginTop = $m[1]; MarginRight = $m[2]; MarginBottom = $m[3]
        }
    }
    # See-through styles have no box (ExtentX/Y = 0): RTSS sizes the layer to
    # its text and pins that to the anchor.
    $m = $R.TextMargins
    $layers += [ordered]@{
        Name = $s.Name; Text = $FgText
        PositionSticky = $R.Sticky; ExtentX = $R.ExtentX; ExtentY = $R.ExtentY; ExtentOrigin = 0
        Size = $R.LayerSize
        MarginLeft = $m[0]; MarginTop = $m[1]; MarginRight = $m[2]; MarginBottom = $m[3]
    }
    return , $layers
}

function Format-IniText([string]$Text) {
    # Windows trims spaces from INI values unless the value is quoted.
    if ($Text -ne $Text.Trim()) { return '"' + $Text + '"' }
    return $Text
}

function Write-Overlay([string]$Path, [string]$Title, [string[]]$Header, [object[]]$Sources, [object[]]$Layers) {
    $Sources = @($Sources | Where-Object { $null -ne $_ })
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($h in $Header) { $lines.Add("; $h") }
    $lines.Add('[Master]')
    $lines.Add('Implementation=2')               # 2 = Raster3D: smooth, GPU-rendered text
    $lines.Add("FontFace=$fontFace")
    $lines.Add("FontHeight=$fontHeight")
    $lines.Add("FontWeight=$fontWeight")
    $lines.Add('ZoomRatio=1')
    $lines.Add('[Settings]')
    $lines.Add("Name=$Title")
    $lines.Add("RefreshPeriod=$refreshMs")
    $lines.Add('LockUserSettings=1')             # keep our font even if the RTSS zoom slider moves
    $lines.Add('EmbeddedImage=')
    $lines.Add('PingAddr=')
    $lines.Add('[General]')
    $lines.Add("Sources=$($Sources.Count)")
    $lines.Add('Tables=0')
    $allLayers = @($Layers) + @([ordered]@{
        # Same as RTSS's own layouts: parks the text cursor so other apps'
        # OSD text (if any) does not land on top of the HUD.
        Name = 'Cursor placeholder'; Text = '" \b"'; PositionX = 0; PositionY = 0; ExtentX = 0; ExtentY = 0; ExtentOrigin = 0
    })
    $lines.Add("Layers=$($allLayers.Count)")
    for ($i = 0; $i -lt $Sources.Count; $i++) {
        $src = $Sources[$i]
        $lines.Add("[Source$i]")
        $lines.Add("Name=$($src.Name)")
        $lines.Add("Units=$($src.Units)")
        $lines.Add("Format=$($src.Format)")
        $lines.Add("Formula=$($src.Formula)")
        $lines.Add('Provider=HAL')
        $lines.Add("ID=$($src.Id)")
    }
    for ($i = 0; $i -lt $allLayers.Count; $i++) {
        $layer = $allLayers[$i]
        $lines.Add("[Layer$i]")
        foreach ($k in $layer.Keys) {
            $v = $layer[$k]
            if ($k -eq 'Text') { if ($v -ne '" \b"') { $v = Format-IniText $v } }
            elseif ($k -eq 'Size' -and [int]$v -eq 100) { continue }
            elseif ($k -like 'Margin*' -and [int]$v -eq 0) { continue }
            $lines.Add("$k=$v")
        }
    }
    Write-AnsiLines -Path $Path -Lines $lines.ToArray()
}

#endregion

#region ---------------------------------------------------------------- 8. Write files

if (Test-Path -LiteralPath $OutputDir) {
    Get-ChildItem -LiteralPath $OutputDir -Force | Remove-Item -Recurse -Force
} else {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}
$pageOut = Join-Path $OutputDir $PageDir
New-Item -ItemType Directory -Path $pageOut -Force | Out-Null

$generatedBy = "Generated by build.ps1 (RTSS Modern HUD Suite). Theme: $themeMatch. Do not edit this file:"
$standalone = @()

# 8a. One stand-alone overlay per style (all styles, not just the Cycle).
foreach ($id in $rendered.Keys) {
    $r = $rendered[$id]
    $layers = New-LayerSet -R $r -BgText $r.BgTag -FgText $r.Text
    $sources = @(Get-UsedSources @($r.Text))
    $file = "$Prefix-$id.ovl"
    Write-Overlay -Path (Join-Path $OutputDir $file) -Title "$Prefix - $($r.Style.Name)" `
        -Header @($generatedBy, "edit styles\$($r.Style.File) and config\hud.config.psd1, then run install.bat.") `
        -Sources $sources -Layers $layers
    $standalone += $file
}

# 8b. Decks: one per favourite. Same pages, rotated to start on that favourite.
$n = $cycle.Count
$allTexts = @($cycle | ForEach-Object { $rendered[$_].Text })
$deckSources = @(Get-UsedSources $allTexts)
$decks = @()

function Write-DeckPages([System.Collections.IDictionary]$TierRendered, [string]$DestDir) {
    for ($k = 0; $k -lt $favourites.Count; $k++) {
        $deckNo = $k + 1
        $start = [Array]::IndexOf($cycle, $favourites[$k])
        for ($j = 0; $j -lt $n; $j++) {
            $r = $TierRendered[$cycle[$j]]
            $stem = 'fav{0}-{1:D2}' -f $deckNo, ($j + 1)
            # Page file line i shows style (start + i) mod n. So line 0 is the
            # favourite, and every press of Next moves one style further.
            $fgLines = @(); $bgLines = @()
            for ($i = 0; $i -lt $n; $i++) {
                if ((($start + $i) % $n) -eq $j) { $fgLines += $r.Text; $bgLines += $r.BgTag }
                else { $fgLines += ''; $bgLines += '' }
            }
            Write-AnsiLines -Path (Join-Path $DestDir "$stem-text.txt") -Lines $fgLines
            if ($r.Style.Glass) { Write-AnsiLines -Path (Join-Path $DestDir "$stem-panel.txt") -Lines $bgLines }
        }
    }
}

Write-DeckPages -TierRendered $rendered -DestDir $pageOut
if ($autoScale) {
    $tiersRoot = Join-Path $pageOut 'tiers'
    foreach ($tier in $AutoScaleTiers) {
        $tierDir = Join-Path $tiersRoot $tier.Name
        New-Item -ItemType Directory -Path $tierDir -Force | Out-Null
        Write-DeckPages -TierRendered $renderedByTier[$tier.Name] -DestDir $tierDir
    }
    Write-AnsiLines -Path (Join-Path $tiersRoot 'active-tier.txt') -Lines @($initialTierName)
}

for ($k = 0; $k -lt $favourites.Count; $k++) {
    $deckNo = $k + 1
    $layers = @()
    for ($j = 0; $j -lt $n; $j++) {
        $r = $rendered[$cycle[$j]]
        $base = '{0}\fav{1}-{2:D2}' -f $PageDir, $deckNo, ($j + 1)
        $layers += New-LayerSet -R $r -BgText "<F=$base-panel.txt>" -FgText "<F=$base-text.txt>"
    }
    $file = "$Prefix-Fav$deckNo.ovl"
    $favName = $styles[$favourites[$k]].Name
    Write-Overlay -Path (Join-Path $OutputDir $file) -Title "$Prefix - Favourite $deckNo ($favName first)" `
        -Header @($generatedBy, "edit config\hud.config.psd1 and styles\*.psd1, then run install.bat.",
                  "This deck shows one style at a time; the Next-style hotkey steps through: $($cycle -join ', ').") `
        -Sources $deckSources -Layers $layers
    $decks += [pscustomobject]@{ Number = $deckNo; File = $file; StyleId = $favourites[$k]; StyleName = $favName }
}

if (-not $Quiet) {
    Write-HudOk ("Built {0} styles ({1} in the hotkey cycle) with theme {2}, font {3} {4} ({5}), target {6} FPS" -f `
        $standalone.Count, $n, $themeMatch, $fontFace, $fontHeight, $fontNote, $targetFps)
}

#endregion

# Summary for install.ps1 / switch-hud.ps1 / tests.
[pscustomobject]@{
    OutputDir   = (Resolve-Path -LiteralPath $OutputDir).Path
    PageDir     = $PageDir
    Theme       = $themeMatch
    FontFace    = $fontFace
    FontHeight  = $fontHeight
    AutoScale   = $autoScale
    InitialTier = $initialTierName
    Tiers       = $(if ($autoScale) { @($AutoScaleTiers | ForEach-Object { $_.Name }) } else { @() })
    TargetFps   = $targetFps
    GpuIndex    = $gpuIndex
    Cycle       = $cycle
    Favourites  = $favourites
    Decks       = $decks
    Standalone  = $standalone
    Styles      = @($styles.Values | ForEach-Object { [pscustomobject]@{ Id = $_.Id; Name = $_.Name; Description = $_.Description; File = $_.File } })
    Hotkeys     = $hotkeys
}
