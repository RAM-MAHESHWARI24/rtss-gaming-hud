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
Import-Module (Join-Path $PSScriptRoot 'lib\ModernHud.psm1') -Force -DisableNameChecking

if (-not $OutputDir) { $OutputDir = Join-Path $PSScriptRoot 'build' }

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

$config = Import-HudConfig -RepoRoot $PSScriptRoot -ConfigPath $ConfigPath -NoLocal:$NoLocalConfig
$themes = Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'themes\themes.psd1')

$styles = [ordered]@{}
foreach ($file in (Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'styles') -Filter '*.psd1' | Sort-Object Name)) {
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
if ($gpuNameSetting -ieq 'Auto') { $gpuName = "%$G%" } else { $gpuName = $gpuNameSetting }
$cpuNameSetting = [string](Get-Setting $config 'CpuName' 'AutoShort')
if ($cpuNameSetting -ieq 'Auto') { $cpuName = '%CPU%' }
elseif ($cpuNameSetting -ieq 'AutoShort') { $cpuName = '%CPUShort%' }
else { $cpuName = $cpuNameSetting }

# --- Font
$fontFace = [string](Get-Setting $config 'FontFace' 'Bahnschrift')
$fontWeight = [int](Get-Setting $config 'FontWeight' 700)
if ($fontWeight -lt 100 -or $fontWeight -gt 900) { throw "FontWeight must be between 100 and 900 (it is $fontWeight)." }
$fontSizeSetting = Get-Setting $config 'FontSize' 'Auto'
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
    if ($height -ge 2160) { $fontHeight = -40 }
    elseif ($height -ge 1440) { $fontHeight = -32 }
    elseif ($height -ge 1200) { $fontHeight = -26 }
    else { $fontHeight = -22 }
    $fontNote = "Auto for ${height}p"
} else {
    $fontHeight = - [Math]::Abs([int]$fontSizeSetting)
    if ($fontHeight -gt -8 -or $fontHeight -lt -120) { throw "FontSize must be 'Auto' or a number between -8 and -120 (it is $fontSizeSetting)." }
    $fontNote = 'from config'
}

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

function Format-DynColor([string]$Source, [object[]]$Ranges) {
    # RTSS dynamic colour: <C=colour,min,max,colour,min,max,...,(source,flags)>
    # An empty min/max means "open ended". The last range always has an empty
    # max, so the text before "(" ends with a comma, matching RTSS's own files.
    $parts = foreach ($r in $Ranges) { '{0},{1},{2}' -f $r[0], $r[1], $r[2] }
    return '<C=' + ($parts -join ',') + "($Source,0)>"
}

function Small([string]$Text, [string]$Colour) {
    # Small text sitting on the baseline: units such as "FPS", "W", "%".
    return "<C=$($T[$Colour])><S=-70>$Text<S><C>"
}

$dynFps  = Format-DynColor 'Framerate' @(@($T.Hot, '', $fpsHotBelow), @($T.Warn, $fpsHotBelow, $fpsWarnBelow), @($T.Fps, $fpsWarnBelow, ''))
$dynGpuT = Format-DynColor "$G temperature" @(@($T.Gpu, '', $gpuWarn), @($T.Warn, $gpuWarn, $gpuHot), @($T.Hot, $gpuHot, ''))
$dynCpuT = Format-DynColor 'CPU temperature' @(@($T.Cpu, '', $cpuWarn), @($T.Warn, $cpuWarn, $cpuHot), @($T.Hot, $cpuHot, ''))
$dynVram = Format-DynColor "$G memory usage percent" @(@($T.Vram, '', $vramFull), @($T.Hot, $vramFull, ''))

function Resolve-Token([string]$Name, [string]$Arg) {
    # Returns the RTSS hypertext for one {TOKEN}, or $null if unknown.
    # Every token resets its own colour/size at the end, so tokens can be
    # placed anywhere without "leaking" style into the text after them.
    switch -CaseSensitive ($Name) {
        # ---- framerate
        'FPS_V'    { return "$dynFps<FR><C>" }
        'FPS'      { return "$dynFps<FR><C>" + (Small ' FPS' 'Unit') }
        'FPS_BIG'  { return "$dynFps<S=130><FR><S><C>" + (Small ' FPS' 'Unit') }
        'FPS_HUGE' { return "$dynFps<S=200><FR><S><C>" + (Small ' FPS' 'Unit') }
        'LOW1_V'   { return "<C=$($T.Low)><FR10L><C>" }
        'LOW1'     { return (Small '1% LOW ' 'Label') + "<C=$($T.Low)><FR10L><C>" }
        'LOW01_V'  { return "<C=$($T.Low)><FR01L><C>" }
        'LOW01'    { return (Small '0.1% LOW ' 'Label') + "<C=$($T.Low)><FR01L><C>" }
        'AVG_V'    { return "<C=$($T.Avg)><FRAVG><C>" }
        'AVG'      { return (Small 'AVG ' 'Label') + "<C=$($T.Avg)><FRAVG><C>" }
        'MIN_V'    { return "<C=$($T.Value)><FRMIN><C>" }
        'MAX_V'    { return "<C=$($T.Value)><FRMAX><C>" }
        'FT'       { return "<C=$($T.Value)><FT><C>" + (Small ' ms' 'Unit') }
        'FT_GRAPH' {
            $w = 20
            if ($Arg) {
                if ($Arg -notmatch '^\d+$' -or [int]$Arg -lt 4 -or [int]$Arg -gt 120) { throw "{FT_GRAPH:$Arg}: width must be a number from 4 to 120." }
                $w = [int]$Arg
            }
            # <G=source,width,height,margin,min,max,flags>; negative sizes are
            # character cells; min/max are milliseconds; flags 0 = thin line.
            return "<C=$($T.Graph)><G=Frametime,-$w,-2,1,0,$graphMaxMs,0><C>"
        }
        # ---- GPU
        'GPU'        { return $G }
        'GPU_NAME'   { return "<C=$($T.Gpu)>$gpuName<C>" }
        'GPU_TEMP'   { return "$dynGpuT%$G temperature%<S=-70>${Deg}C<S><C>" }
        'GPU_LOAD'   { return "<C=$($T.Gpu)>%$G usage%<S=-70>%<S><C>" }
        'GPU_PWR'    { return "<C=$($T.Value)>%$G power%<C>" + (Small 'W' 'Unit') }
        'GPU_CLK'    { return "<C=$($T.Value)>%$G clock%<C>" + (Small 'MHz' 'Unit') }
        'GPU_MEMCLK' { return "<C=$($T.Value)>%$G memory clock%<C>" + (Small 'MHz' 'Unit') }
        'GPU_FAN'    { return "<C=$($T.Value)>%$G fan speed%<C>" + (Small '%' 'Unit') }
        'HOT_GPU'    { if ($showBadges) { return "<IF GpuHot><C=$($T.Hot)><S=-70> HOT<S><C><IF>" } else { return '' } }
        # ---- CPU
        'CPU_NAME'   { return "<C=$($T.Cpu)>$cpuName<C>" }
        'CPU_TEMP'   { return "$dynCpuT%CPU temperature%<S=-70>${Deg}C<S><C>" }
        'CPU_LOAD'   { return "<C=$($T.Cpu)>%CPU usage%<S=-70>%<S><C>" }
        'CPU_PWR'    { return "<C=$($T.Value)>%CPU power%<C>" + (Small 'W' 'Unit') }
        'CPU_CLK'    { return "<C=$($T.Value)>%CPU clock%<C>" + (Small 'MHz' 'Unit') }
        'HOT_CPU'    { if ($showBadges) { return "<IF CpuHot><C=$($T.Hot)><S=-70> HOT<S><C><IF>" } else { return '' } }
        # ---- memory
        'VRAM'     { return "$dynVram%$G memory usage%<S=-70> / <S>%$G total memory%<S=-70> GB<S><C>" }
        'VRAM_PCT' { return "$dynVram%$G memory usage percent%<S=-70>%<S><C>" }
        'RAM'      { return "<C=$($T.Ram)>%RAM usage%<S=-70> / <S>%Total RAM%<S=-70> GB<S><C>" }
        'RAM_PCT'  { return "<C=$($T.Ram)>%RAM usage percent%<S=-70>%<S><C>" }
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
        if ($name -notmatch '^(GPU\d+|CPU|CPUShort)$' -and -not $catalog.Contains($name)) {
            Write-HudWarn "$Where : %$name% is not a sensor the build knows, so it will show nothing. Known sensors: $($catalog.Keys -join ', ')."
        }
    }
    if (-not (Test-Cp1252Safe -Text $out)) { throw "$Where : contains a character that RTSS cannot display (emoji, box-drawing lines...). Use plain letters, digits and Windows-1252 symbols." }
    return $out
}

#endregion

#region ---------------------------------------------------------------- 5. Size estimation

# Rough widths of live values, in character cells, used to size layer boxes.
$MacroWidths = @(
    @{ Pattern = '^%GPU\d+%$';           Width = 9 }
    @{ Pattern = '^%CPUShort%$';         Width = 8 }
    @{ Pattern = '^%CPU%$';              Width = 13 }
    @{ Pattern = ' temperature%$';       Width = 2 }
    @{ Pattern = ' percent%$';           Width = 2 }
    @{ Pattern = ' fan speed%$';         Width = 2 }
    @{ Pattern = ' usage%$';             Width = 3.5 }
    @{ Pattern = ' power%$';             Width = 3 }
    @{ Pattern = 'clock%$';              Width = 4 }
    @{ Pattern = 'memory usage%$';       Width = 4 }
    @{ Pattern = 'total memory%$';       Width = 4 }
    @{ Pattern = '^%RAM usage%$';        Width = 4 }
    @{ Pattern = '^%Total RAM%$';        Width = 4 }
)
$TagWidths = @{ '<FR>' = 3; '<FR10L>' = 3; '<FR01L>' = 3; '<FRAVG>' = 3; '<FRMIN>' = 3; '<FRMAX>' = 3; '<FT>' = 3.5; '<API>' = 5; '<RES>' = 9 }

function Measure-Segment([string]$Text) {
    # Returns @(width, height) of one piece of hypertext, in base-font cells.
    $scale = 1.0; $width = 0.0; $height = 1.0
    $tokens = [regex]::Matches($Text, '<[^<>]*>|%[A-Za-z0-9 ]+%|.')
    foreach ($t in $tokens) {
        $v = $t.Value
        if ($v.Length -gt 1 -and $v[0] -eq '<') {
            if ($v -match '^<S=(-?\d+)>$') { $scale = [Math]::Abs([int]$Matches[1]) / 100.0; $height = [Math]::Max($height, $scale); continue }
            if ($v -eq '<S>') { $scale = 1.0; continue }
            if ($v -match '^<G=[^,]+,-(\d+),-(\d+)') { $width += [int]$Matches[1]; $height = [Math]::Max($height, [int]$Matches[2]); continue }
            if ($v -match '^<TIME') { $width += 5 * $scale; continue }
            if ($TagWidths.ContainsKey($v)) { $width += $TagWidths[$v] * $scale }
            continue
        }
        if ($v.Length -gt 1 -and $v[0] -eq '%') {
            $known = $false
            foreach ($mw in $MacroWidths) { if ($v -match $mw.Pattern) { $width += $mw.Width * $scale; $known = $true; break } }
            if ($known) { continue }
            # Not a macro, just text that happens to contain two % signs.
            foreach ($ch in $v.ToCharArray()) { if (' .,:;|!il1/%'.Contains([string]$ch)) { $width += 0.5 * $scale } else { $width += 1.0 * $scale } }
            continue
        }
        if (' .,:;|!il1/'.Contains($v)) { $width += 0.5 * $scale } else { $width += 1.0 * $scale }
    }
    return @($width, $height)
}

function Measure-Rows([string[]]$Rows) {
    # Rows may contain \t (tab) column breaks; RTSS lines tab columns up
    # across all rows of a layer, so measure each column separately.
    $colWidths = @{}
    $totalHeight = 0.0
    foreach ($row in $Rows) {
        $cols = $row -split '\\t'
        $rowHeight = 1.0
        for ($i = 0; $i -lt $cols.Count; $i++) {
            $m = Measure-Segment $cols[$i]
            if (-not $colWidths.ContainsKey($i) -or $colWidths[$i] -lt $m[0]) { $colWidths[$i] = $m[0] }
            $rowHeight = [Math]::Max($rowHeight, $m[1])
        }
        $totalHeight += $rowHeight
    }
    $width = 0.0
    foreach ($k in $colWidths.Keys) { $width += $colWidths[$k] }
    $width += 1.5 * ($colWidths.Count - 1)   # gap between tab columns
    return @($width, $totalHeight)
}

#endregion

#region ---------------------------------------------------------------- 6. Render every style

$rendered = [ordered]@{}
foreach ($id in $styles.Keys) {
    $s = $styles[$id]
    $rows = @()
    for ($i = 0; $i -lt $s.Rows.Count; $i++) {
        $rows += Expand-StyleRow -Row ([string]$s.Rows[$i]) -Where "styles\$($s.File) row $($i + 1)"
    }
    # Rows are joined with a literal \n; RTSS turns it into a line break.
    $text = $rows -join '\n'
    if ($s.Size -ne 100) {
        # The layer's Size wraps this text as <S=85>...<S>. Inside it, every
        # <S> reset (after a small unit such as "W") would jump back to 100%.
        # <D>...<D> makes the layer's own size the default for that block,
        # the same trick RTSS uses for its text tables.
        $text = "<D>$text<D>"
    }
    if ($text.Length -gt $MaxText) {
        throw "styles\$($s.File) is too long for RTSS ($($text.Length) characters after expansion, maximum $MaxText). Remove a few tokens."
    }

    $scale = $s.Size / 100.0
    $size = Measure-Rows $rows
    $cellPx = [Math]::Abs($fontHeight) * 0.5         # approximate width of one character cell
    $linePx = [Math]::Abs($fontHeight)               # approximate line height
    if ($s.Glass) {
        $inset = 2 * ($s.Margin + $s.Padding)
        $autoW = [int][Math]::Ceiling($size[0] * $scale + $inset / $cellPx + 1)
        $autoH = [int][Math]::Ceiling($size[1] * $scale + $inset / $linePx)
    } else {
        # See-through styles: the box is invisible, so be generous.
        $autoW = [int][Math]::Ceiling($size[0] * $scale + 2 * $s.Margin / $cellPx + 4)
        $autoH = [int][Math]::Ceiling($size[1] * $scale + 2 * $s.Margin / $linePx + 1)
    }
    $w = $autoW; if ($s.Width -gt 0) { $w = $s.Width }
    $h = $autoH; if ($s.Height -gt 0) { $h = $s.Height }

    $rendered[$id] = [pscustomobject]@{
        Style   = $s
        Text    = $text
        Sticky  = $Anchors[$s.Anchor]
        ExtentX = - $w
        ExtentY = - $h
    }
}

#endregion

#region ---------------------------------------------------------------- 7. Overlay file writer

function Get-UsedSources([string[]]$Texts) {
    # Pick the catalogue sources that appear in any of the texts.
    $all = $Texts -join "`n"
    $used = @()
    foreach ($name in $catalog.Keys) {
        if ($all.Contains("%$name%") -or $all.Contains("($name,") -or $all -match ('<IF !?' + [regex]::Escape($name) + '>')) {
            $used += $catalog[$name]
        }
    }
    return $used
}

function New-LayerSet([object]$R, [string]$BgText, [string]$FgText) {
    # The layers for one style. Glass styles get two layers: a rounded panel
    # behind and the text in front, both pinned to the same spot.
    $s = $R.Style
    $layers = @()
    if ($s.Glass) {
        $layers += [ordered]@{
            Name = "$($s.Name) (glass panel)"; Text = $BgText
            PositionSticky = $R.Sticky; ExtentX = $R.ExtentX; ExtentY = $R.ExtentY; ExtentOrigin = 0
            TextColor = $T.Glass
            MarginLeft = $s.Margin; MarginTop = $s.Margin; MarginRight = $s.Margin; MarginBottom = $s.Margin
        }
        $inner = $s.Margin + $s.Padding
        $layers += [ordered]@{
            Name = $s.Name; Text = $FgText
            PositionSticky = $R.Sticky; ExtentX = $R.ExtentX; ExtentY = $R.ExtentY; ExtentOrigin = 0
            Size = $s.Size
            MarginLeft = $inner; MarginTop = $inner; MarginRight = $inner; MarginBottom = $inner
        }
    } else {
        # ExtentOrigin aligns the text inside its box: same number as the
        # anchor, so a top-right HUD is right-aligned, a centred one centred.
        $layers += [ordered]@{
            Name = $s.Name; Text = $FgText
            PositionSticky = $R.Sticky; ExtentX = $R.ExtentX; ExtentY = $R.ExtentY; ExtentOrigin = $R.Sticky
            Size = $s.Size
            MarginLeft = $s.Margin; MarginTop = $s.Margin; MarginRight = $s.Margin; MarginBottom = $s.Margin
        }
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
    $layers = New-LayerSet -R $r -BgText '<B=0,0,R10>' -FgText $r.Text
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
for ($k = 0; $k -lt $favourites.Count; $k++) {
    $deckNo = $k + 1
    $start = [Array]::IndexOf($cycle, $favourites[$k])
    $layers = @()
    for ($j = 0; $j -lt $n; $j++) {
        $r = $rendered[$cycle[$j]]
        $base = '{0}\fav{1}-{2:D2}' -f $PageDir, $deckNo, ($j + 1)
        # Page file line i shows style (start + i) mod n. So line 0 is the
        # favourite, and every press of Next moves one style further.
        $fgLines = @(); $bgLines = @()
        for ($i = 0; $i -lt $n; $i++) {
            if ((($start + $i) % $n) -eq $j) { $fgLines += $r.Text; $bgLines += '<B=0,0,R10>' }
            else { $fgLines += ''; $bgLines += '' }
        }
        Write-AnsiLines -Path (Join-Path $OutputDir "$base-text.txt") -Lines $fgLines
        if ($r.Style.Glass) { Write-AnsiLines -Path (Join-Path $OutputDir "$base-panel.txt") -Lines $bgLines }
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
    TargetFps   = $targetFps
    GpuIndex    = $gpuIndex
    Cycle       = $cycle
    Favourites  = $favourites
    Decks       = $decks
    Standalone  = $standalone
    Styles      = @($styles.Values | ForEach-Object { [pscustomobject]@{ Id = $_.Id; Name = $_.Name; Description = $_.Description; File = $_.File } })
    Hotkeys     = $hotkeys
}
