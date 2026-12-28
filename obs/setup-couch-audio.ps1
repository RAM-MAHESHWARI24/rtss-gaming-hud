#Requires -Version 5.1
<#
.SYNOPSIS
    Sets up the sound of an OBS stream where two people play on one couch:
    clean, even voices, no clipping, and the game gets quieter while somebody
    talks.

.DESCRIPTION
    Finds OBS Studio (installed or portable) and its current scene collection,
    then changes only the sound:

      Every microphone   RNNoise > Noise Gate > Compressor > Limiter
      Game sound         one ducking Compressor per microphone > Limiter,
                         mixer fader at -6 dB
      Recording          track 1 everything, track 2 mic 1, track 3 mic 2,
                         track 4 game

    Your scenes, cameras and streaming settings are not touched. Filters of
    the same kind that are already there are switched off, not deleted. The
    scene collection is backed up first (*.before-couch-audio-<time>), and
    -Remove puts everything back.

    OBS must be closed, because it overwrites its files when it exits. The
    numbers fit a microphone that peaks at -15 to -10 dB when you talk
    normally: see docs\OBS-STREAM-AUDIO.md for the level check and the test.

.PARAMETER Mic
    Names (or parts of names) of the microphones, player 1 first, separated by
    commas. Default: every microphone in the collection that is not muted.

.PARAMETER Game
    Names (or parts of names) of the game sound sources. Default: Desktop
    Audio, application captures (not Discord and the like) and game captures
    with their sound on.

.PARAMETER SplitStereoMic
    For a wireless receiver that shows up as ONE microphone with player 1 on
    the left and player 2 on the right: makes two microphones out of it.

.PARAMETER MicGainDb
    Extra gain per microphone in dB, separated by commas ("3,-2").

.PARAMETER GateOpenDb
    The gate opens above this level. Set it about 5 dB above the loudest game
    sound that still reaches the microphone.

.PARAMETER GateCloseDb
    The gate closes below this level. Default: 6 dB under GateOpenDb.

.PARAMETER GameFaderDb
    Mixer fader of the game sound.

.PARAMETER NoDucking
    Leave the ducking out.

.PARAMETER SkipTracks
    Leave the audio tracks and the recording settings alone.

.PARAMETER RawTracks
    For a sound test: also records each microphone without filters, on tracks
    5 and 6. They are not on the stream. Run the script again without it when
    the test is done.

.PARAMETER Check
    Only show what is there. Changes nothing, OBS may be open.

.PARAMETER Remove
    Undo everything this script changed.

.PARAMETER ObsPath
    Folder of OBS, if it is not found by itself.

.EXAMPLE
    .\setup-couch-audio.ps1

.EXAMPLE
    .\setup-couch-audio.ps1 -SplitStereoMic -MicGainDb "0,3" -GateOpenDb -30
#>
[CmdletBinding()]
param(
    [string[]]$Mic = @(),
    [string[]]$Game = @(),
    [switch]$SplitStereoMic,
    [string]$MicGainDb = '',
    [ValidateRange(-90, 0)][double]$GateOpenDb = -28,
    [ValidateRange(-96, 0)][double]$GateCloseDb = 0,
    [ValidateRange(-60, 0)][double]$GameFaderDb = -6,
    [switch]$NoDucking,
    [switch]$SkipTracks,
    [switch]$RawTracks,
    [string]$Collection = '',
    [string]$Profile = '',
    [string]$ObsPath = '',
    [string]$ObsConfigDir = '',
    [switch]$Check,
    [switch]$Remove,
    [switch]$Silent,
    [switch]$AllowRunningObs
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$Prefix = 'Couch '
$MaxMics = 4
$Utf8 = New-Object System.Text.UTF8Encoding($false)
# OBS filters that would do the same job a second time
$MicJobs = 'noise_suppress_filter', 'nvidia_audiofx_filter', 'noise_gate_filter', 'expander_filter', 'upward_compressor_filter', 'compressor_filter', 'limiter_filter'
$GameJobs = 'compressor_filter', 'limiter_filter'
$ChatApps = 'discord|teams|zoom|skype|whatsapp|telegram|teamspeak|ts3client|slack|facetime'
$ForceMono = 2              # OBS_SOURCE_FLAG_FORCE_MONO

function Write-Step([string]$m)  { Write-Host "[*] $m" -ForegroundColor Cyan }
function Write-Ok([string]$m)    { Write-Host "[OK] $m" -ForegroundColor Green }
function Write-Warn2([string]$m) { Write-Host "[!] $m" -ForegroundColor Yellow }

# ------------------------------------------------------------ find OBS
function Find-ObsPath {
    foreach ($k in 'HKLM:\SOFTWARE\OBS Studio', 'HKLM:\SOFTWARE\WOW6432Node\OBS Studio') {
        $v = (Get-ItemProperty $k -ErrorAction SilentlyContinue).'(default)'
        if ($v -and (Test-Path -LiteralPath $v)) { return $v }
    }
    $p = Get-Process obs64, obs32 -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($p -and $p.Path) { return (Split-Path (Split-Path (Split-Path $p.Path))) }
    foreach ($c in "$env:ProgramFiles\obs-studio", "${env:ProgramFiles(x86)}\obs-studio", "$env:LOCALAPPDATA\Programs\obs-studio", 'D:\Program Files\obs-studio', 'D:\obs-studio') {
        if (Test-Path -LiteralPath (Join-Path $c 'bin\64bit\obs64.exe') -ErrorAction SilentlyContinue) { return $c }
    }
    try {       # custom folder: follow the shortcut
        $shell = New-Object -ComObject WScript.Shell
        foreach ($dir in 'CommonPrograms', 'Programs', 'Desktop', 'CommonDesktopDirectory') {
            $root = [Environment]::GetFolderPath($dir)
            if (-not $root) { continue }
            foreach ($l in @(Get-ChildItem -LiteralPath $root -Recurse -Filter '*OBS*.lnk' -ErrorAction SilentlyContinue)) {
                $t = $shell.CreateShortcut($l.FullName).TargetPath
                if ($t -match 'obs(64|32)\.exe$' -and (Test-Path -LiteralPath $t)) { return (Split-Path (Split-Path (Split-Path $t))) }
            }
        }
    } catch { Write-Verbose $_.Exception.Message }
    return ''
}

function Get-IniValue([string]$Path, [string]$Section, [string]$Key) {
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $cur = ''
    foreach ($line in [IO.File]::ReadAllLines($Path, $Utf8)) {
        if ($line -match '^\s*\[(.+?)\]\s*$') { $cur = $Matches[1]; continue }
        if ($cur -eq $Section -and $line -match '^\s*([^=]+?)\s*=(.*)$' -and $Matches[1] -eq $Key) { return $Matches[2].Trim() }
    }
    return $null
}

# Value $null takes the line out. The rest of the file, and its byte order mark, stay as they are.
function Set-IniValue([string]$Path, [string]$Section, [string]$Key, $Value) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    $bom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    $out = New-Object System.Collections.Generic.List[string]
    $cur = ''; $done = ($null -eq $Value); $insert = -1
    foreach ($line in [IO.File]::ReadAllLines($Path, $Utf8)) {
        if ($line -match '^\s*\[(.+?)\]\s*$') { $cur = $Matches[1] }
        elseif ($cur -eq $Section -and $line -match '^\s*([^=]+?)\s*=' -and $Matches[1] -eq $Key) {
            if (-not $done) { $out.Add("$Key=$Value"); $done = $true }
            continue
        }
        $out.Add($line)
        if ($cur -eq $Section -and $line.Trim()) { $insert = $out.Count }
    }
    if (-not $done) {
        if ($insert -ge 0) { $out.Insert($insert, "$Key=$Value") } else { $out.Add("[$Section]"); $out.Add("$Key=$Value") }
    }
    [IO.File]::WriteAllText($Path, (($out -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($bom)))
}

# -------------------------------------------------------- scene collection
function Get-Prop($Obj, [string]$Name, $Default = $null) {
    if ($Obj -and $Obj.PSObject.Properties[$Name]) { return $Obj.$Name }
    return $Default
}
function Set-Prop($Obj, [string]$Name, $Value) {
    if ($Obj.PSObject.Properties[$Name]) { $Obj.$Name = $Value } else { $Obj | Add-Member -NotePropertyName $Name -NotePropertyValue $Value }
}
function Get-Filters($Src) { return @(Get-Prop $Src 'filters' @() | Where-Object { $_ }) }
function Set-Filters($Src, [object[]]$Filters) {
    if ($Filters.Count) { Set-Prop $Src 'filters' ([object[]]$Filters) } else { $Src.PSObject.Properties.Remove('filters') }
}
function Get-Id($Src) { return (Get-Prop $Src 'uuid' $Src.name) }

# Every source that can carry sound: the devices of Settings > Audio first, then the ones in the scenes.
function Get-SoundSources($Coll) {
    foreach ($slot in 'DesktopAudioDevice1', 'DesktopAudioDevice2', 'AuxAudioDevice1', 'AuxAudioDevice2', 'AuxAudioDevice3', 'AuxAudioDevice4') {
        $s = Get-Prop $Coll $slot
        if ($s) { $s }
    }
    foreach ($s in @($Coll.sources)) { if ($s.id -like 'wasapi_*' -or ($s.id -eq 'game_capture' -and (Get-Prop $s.settings 'capture_audio' $false))) { $s } }
}
function Test-Chat($Src) { return ((Get-Prop $Src.settings 'window' '') + ' ' + $Src.name) -match $ChatApps }
function Select-Sources([object[]]$From, [string[]]$Wanted, [scriptblock]$Default) {
    $names = @($Wanted | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if (-not $names.Count) { return @($From | Where-Object { (Get-Prop $_ 'enabled' $true) -and -not (Get-Prop $_ 'muted' $false) } | Where-Object $Default) }
    $hit = @()
    foreach ($n in $names) {
        foreach ($s in $From) { if ($s.name.IndexOf($n, [StringComparison]::OrdinalIgnoreCase) -ge 0 -and $hit -notcontains $s) { $hit += $s } }
    }
    return $hit
}

# The same microphone once more, in a free slot of Settings > Audio. Returns the copy; $slots collects the slot name.
function Copy-Mic($Coll, $Src, [string]$Name, $Slots) {
    $slot = 'AuxAudioDevice1', 'AuxAudioDevice2', 'AuxAudioDevice3', 'AuxAudioDevice4' | Where-Object { -not (Get-Prop $Coll $_) } | Select-Object -First 1
    if (-not $slot) { throw 'All four Mic/Auxiliary devices of OBS are in use: free one in Settings > Audio first.' }
    $new = $Src | ConvertTo-Json -Depth 50 | ConvertFrom-Json
    $new.name = $Name
    Set-Prop $new 'uuid' ([guid]::NewGuid().ToString())
    Set-Prop $Coll $slot $new
    [void]$Slots.Add($slot)
    return $new
}

function New-Filter([string]$Name, [string]$Id, [hashtable]$Settings, [string]$Version = $Id) {
    return [pscustomobject][ordered]@{
        name = $Prefix + $Name; uuid = [guid]::NewGuid().ToString(); id = $Id; versioned_id = $Version; settings = [pscustomobject]$Settings
        mixers = 255; sync = 0; flags = 0; volume = 1.0; balance = 0.5; enabled = $true; muted = $false
        'push-to-mute' = $false; 'push-to-mute-delay' = 0; 'push-to-talk' = $false; 'push-to-talk-delay' = 0
        hotkeys = [pscustomobject]@{}; deinterlace_mode = 0; deinterlace_field_order = 0; monitoring_type = 0; private_settings = [pscustomobject]@{}
    }
}
function New-Compressor([string]$Name, [double]$Ratio, [double]$Threshold, [int]$Attack, [int]$Release, [double]$Gain, [string]$Listen = 'none') {
    return New-Filter $Name 'compressor_filter' @{ ratio = $Ratio; threshold = $Threshold; attack_time = $Attack; release_time = $Release; output_gain = $Gain; sidechain_source = $Listen }
}
function New-Limiter([string]$Name, [double]$Threshold, [int]$Release) { return New-Filter $Name 'limiter_filter' @{ threshold = $Threshold; release_time = $Release } }

# Puts one collection (in memory) and its recording settings (on disk) back to how they were before the first run.
function Undo-Changes($Coll, $Saved) {
    foreach ($slot in @($Saved.added)) { if ($slot) { $Coll.PSObject.Properties.Remove($slot) } }
    foreach ($o in @($Saved.sources)) {
        $s = Get-SoundSources $Coll | Where-Object { (Get-Id $_) -eq $o.id } | Select-Object -First 1
        if (-not $s) { continue }
        $keep = @(Get-Filters $s | Where-Object { -not $_.name.StartsWith($Prefix) })
        foreach ($f in $keep) { if (@($o.switchedOff) -contains (Get-Id $f)) { $f.enabled = $true } }
        Set-Filters $s $keep
        foreach ($p in 'volume', 'mixers', 'flags', 'balance') { Set-Prop $s $p $o.$p }
    }
    foreach ($i in @($Saved.ini)) { if ($i -and (Test-Path -LiteralPath $i.path)) { Set-IniValue $i.path $i.section $i.key $i.value } }
}
function Add-Chain($Src, [string[]]$SameJob, [object[]]$Filters, $Saved) {
    $mine = $Saved.sources | Where-Object { $_.id -eq (Get-Id $Src) } | Select-Object -First 1
    $there = Get-Filters $Src
    foreach ($f in $there) {
        if ($SameJob -contains $f.id -and (Get-Prop $f 'enabled' $true)) {
            $f.enabled = $false
            if ($mine) { $mine.switchedOff += (Get-Id $f) }
            Write-Host "       switched off: $($f.name) (does the same job)"
        }
    }
    Set-Filters $Src ($there + $Filters)
}

# ---------------------------------------------------------------- main
Write-Host "`n=== OBS couch sound: voices, gate, limiter, ducking ===`n" -ForegroundColor White

if (-not $ObsConfigDir) {
    if (-not $ObsPath) { $ObsPath = Find-ObsPath }
    $ObsConfigDir = Join-Path $env:APPDATA 'obs-studio'
    if ($ObsPath) {
        foreach ($f in 'portable_mode.txt', 'obs_portable_mode.txt') {
            if (Test-Path -LiteralPath (Join-Path $ObsPath $f)) { $ObsConfigDir = Join-Path $ObsPath 'config\obs-studio' }
        }
        Write-Ok "OBS: $ObsPath"
    }
}
if (-not (Test-Path -LiteralPath (Join-Path $ObsConfigDir 'basic\scenes'))) {
    throw "No OBS settings in $ObsConfigDir. Start OBS once, close it, and run this again (or give the folder of OBS with -ObsPath)."
}
if (-not $Check -and -not $AllowRunningObs) {
    while (Get-Process obs64, obs32 -ErrorAction SilentlyContinue) {
        if ($Silent) { throw 'OBS is running. Close it first: it overwrites its files when it exits.' }
        [void](Read-Host 'OBS is open. Close it, then press Enter (Ctrl+C = stop)')
    }
}

if (-not $Collection) { $Collection = Get-IniValue (Join-Path $ObsConfigDir 'user.ini') 'Basic' 'SceneCollectionFile' }
if (-not $Collection) { $Collection = Get-IniValue (Join-Path $ObsConfigDir 'global.ini') 'Basic' 'SceneCollectionFile' }
if (-not $Collection) { $Collection = Get-ChildItem (Join-Path $ObsConfigDir 'basic\scenes') -Filter '*.json' | Select-Object -First 1 -ExpandProperty Name }
if ($Collection -notlike '*.json') { $Collection += '.json' }
$collPath = Join-Path $ObsConfigDir "basic\scenes\$Collection"
if (-not (Test-Path -LiteralPath $collPath)) { throw "Scene collection not found: $collPath" }
if (-not $Profile) { $Profile = Get-IniValue (Join-Path $ObsConfigDir 'user.ini') 'Basic' 'ProfileDir' }
if (-not $Profile) { $Profile = Get-IniValue (Join-Path $ObsConfigDir 'global.ini') 'Basic' 'ProfileDir' }
$iniPath = if ($Profile) { Join-Path $ObsConfigDir "basic\profiles\$Profile\basic.ini" } else { '' }
Write-Ok "Scene collection: $Collection   Profile: $Profile"

$coll = [IO.File]::ReadAllText($collPath, $Utf8) | ConvertFrom-Json
$statePath = Join-Path $ObsConfigDir 'ModernHUD\couch-audio.json'
$state = if (Test-Path -LiteralPath $statePath) { [IO.File]::ReadAllText($statePath, $Utf8) | ConvertFrom-Json } else { [pscustomobject]@{} }
$saved = Get-Prop $state $Collection

function Save-All {
    $text = $coll | ConvertTo-Json -Depth 100
    [void]($text | ConvertFrom-Json)
    New-Item -ItemType Directory -Path (Split-Path $statePath) -Force | Out-Null
    [IO.File]::WriteAllText($statePath, ($state | ConvertTo-Json -Depth 20), $Utf8)
    [IO.File]::WriteAllText($collPath, $text, $Utf8)
}

if ($Remove) {
    if (-not $saved) { Write-Ok "Couch sound is not set up in ${Collection}: nothing to undo."; return }
    Undo-Changes $coll $saved
    $state.PSObject.Properties.Remove($Collection)
    Save-All
    if (-not @($state.PSObject.Properties).Count) { Remove-Item -LiteralPath $statePath -Force }
    Write-Ok "Undone in ${Collection}: filters, faders, tracks and recording settings are as before."
    return
}

if ($Check) {
    Write-Step $(if ($saved) { 'Couch sound is set up here. Sound sources:' } else { 'Couch sound is not set up here yet. Sound sources:' })
    foreach ($s in @(Get-SoundSources $coll)) {
        $kind = if ($s.id -eq 'wasapi_input_capture') { 'mic ' } elseif (Test-Chat $s) { 'chat' } else { 'game' }
        $tracks = @(1..6 | Where-Object { [int]$s.mixers -band (1 -shl ($_ - 1)) }) -join ','
        $db = if ([double]$s.volume -gt 0) { [math]::Round(20 * [math]::Log10([double]$s.volume), 1) } else { '-inf' }
        Write-Host "  $kind  $($s.name)   fader $db dB   tracks $tracks$(if (Get-Prop $s 'muted' $false) { '   MUTED' })"
        foreach ($f in (Get-Filters $s)) { Write-Host "          $(if (Get-Prop $f 'enabled' $true) { 'on ' } else { 'off' })  $($f.name)" }
    }
    return
}

# Every run starts from the original state, so new values replace old ones and nothing is there twice.
if ($saved) { Undo-Changes $coll $saved }
else {
    $bak = "$collPath.before-couch-audio-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    Copy-Item -LiteralPath $collPath -Destination $bak
}

$sound = @(Get-SoundSources $coll)
$mics = @(Select-Sources @($sound | Where-Object { $_.id -eq 'wasapi_input_capture' }) $Mic { $true })
$games = @(Select-Sources @($sound | Where-Object { $_.id -ne 'wasapi_input_capture' }) $Game { -not (Test-Chat $_) })
$asked = if ($Mic.Count) { " with the name $($Mic -join ', ')" } else { ' that is not muted' }
if (-not $mics.Count) { throw "No microphone$asked in $Collection. Add it in OBS (Settings > Audio > Mic/Auxiliary Audio), close OBS and run this again. -Check lists what is there." }
$asked = if ($Game.Count) { " with the name $($Game -join ', ')" } else { ' that is not muted' }
if (-not $games.Count) { throw "No game sound$asked in $Collection. Switch on Desktop Audio in OBS (Settings > Audio) or add an Application Audio Capture of the game, close OBS and run this again." }
if ($mics.Count -gt $MaxMics) { throw "$($mics.Count) microphones found, at most $MaxMics work. Name yours with -Mic `"name 1,name 2`"." }

if ($RawTracks -and $SkipTracks) { throw '-RawTracks does not go with -SkipTracks.' }
$now = [pscustomobject]@{ added = @(); sources = @(); ini = @() }
$added = New-Object System.Collections.ArrayList
$now.sources = @(foreach ($s in $sound) {
    [pscustomobject]@{ id = (Get-Id $s); name = $s.name; volume = $s.volume; mixers = $s.mixers; flags = $s.flags; balance = $s.balance; switchedOff = @() }
})

$baseGain = 0.0
if ($SplitStereoMic) {
    if ($mics.Count -ne 1) { throw "-SplitStereoMic makes two microphones out of one, so it needs exactly one mic, not $($mics.Count) ($(@($mics | ForEach-Object { $_.name }) -join ', ')). Pick it with -Mic." }
    $second = Copy-Mic $coll $mics[0] "$($mics[0].name) 2" $added
    $side = 0.0
    foreach ($m in $mics[0], $second) {          # OBS applies Balance first, then Mono: each voice ends up in the middle
        Set-Prop $m 'balance' $side; Set-Prop $m 'flags' ([int]$m.flags -bor $ForceMono); $side = 1.0
    }
    $mics = @($mics[0], $second)
    $baseGain = 6.0                              # Mono halves a voice that is on one side only
}

$raw = @()
if ($RawTracks) {
    if ($mics.Count -gt 2) { throw '-RawTracks works with one or two microphones.' }
    foreach ($m in $mics) {
        $c = Copy-Mic $coll $m "$($m.name) raw" $added
        Set-Filters $c @()
        $raw += $c
    }
}
$now.added = @($added)

$gains = @($MicGainDb -split ',' | Where-Object { $_.Trim() } | ForEach-Object { [double]::Parse($_.Trim(), [Globalization.CultureInfo]::InvariantCulture) })
if (-not $PSBoundParameters.ContainsKey('GateCloseDb')) { $GateCloseDb = $GateOpenDb - 6 }
if ($GateCloseDb -ge $GateOpenDb) { throw "GateCloseDb ($GateCloseDb) must be below GateOpenDb ($GateOpenDb)." }

for ($i = 0; $i -lt $mics.Count; $i++) {
    $gain = $baseGain + $(if ($i -lt $gains.Count) { $gains[$i] } else { 0 })
    Write-Ok "Mic $($i + 1): $($mics[$i].name)$(if ($gain) { "   gain $gain dB" })   gate $GateOpenDb / $GateCloseDb dB"
    $chain = @()
    if ($gain) { $chain += New-Filter 'Gain' 'gain_filter' @{ db = [double]$gain } }
    $chain += New-Filter 'Noise Suppression' 'noise_suppress_filter' @{ method = 'rnnoise' } 'noise_suppress_filter_v2'
    $chain += New-Filter 'Noise Gate' 'noise_gate_filter' @{ open_threshold = $GateOpenDb; close_threshold = $GateCloseDb; attack_time = 5; hold_time = 300; release_time = 250 }
    $chain += New-Compressor 'Compressor' 5 -26 1 100 11      # 1 ms: a slower one lets the start of a shout clip
    $chain += New-Limiter 'Limiter' -9 80
    Add-Chain $mics[$i] $MicJobs $chain $now
}
foreach ($g in $games) {
    Write-Ok "Game: $($g.name)   fader $GameFaderDb dB$(if (-not $NoDucking) { '   ducks while a mic talks' })"
    $chain = @()
    if (-not $NoDucking) { for ($i = 0; $i -lt $mics.Count; $i++) { $chain += New-Compressor "Duck $($i + 1)" 2 -28 20 400 0 $mics[$i].name } }
    $chain += New-Limiter 'Game Limiter' -9 100
    Add-Chain $g $GameJobs $chain $now
    Set-Prop $g 'volume' ([math]::Pow(10, $GameFaderDb / 20))
}

# ----------------------------------------------------- recording tracks
if (-not $SkipTracks) {
    $trackOf = 2, 3, 5, 6                        # mic 1 to 4; track 4 is the game
    $mask = 1 + 8
    for ($i = 0; $i -lt $mics.Count; $i++) { $bit = 1 -shl ($trackOf[$i] - 1); Set-Prop $mics[$i] 'mixers' (1 + $bit); $mask = $mask -bor $bit }
    foreach ($g in $games) { Set-Prop $g 'mixers' (1 + 8) }
    for ($i = 0; $i -lt $raw.Count; $i++) { $bit = 16 -shl $i; Set-Prop $raw[$i] 'mixers' $bit; $mask = $mask -bor $bit }
    foreach ($s in $sound) {
        if ($mics -notcontains $s -and $games -notcontains $s) { Set-Prop $s 'mixers' ([int]$s.mixers -band (-bnot (($mask - 1) -bor 14))) }
    }
    if ($iniPath -and (Test-Path -LiteralPath $iniPath)) {
        $advanced = (Get-IniValue $iniPath 'Output' 'Mode') -eq 'Advanced'
        $section = if ($advanced) { 'AdvOut' } else { 'SimpleOutput' }
        $new = [ordered]@{ RecTracks = "$($mask -bor [int]('0' + (Get-IniValue $iniPath $section 'RecTracks')))" }
        if ((Get-IniValue $iniPath $section 'RecFormat2') -eq 'flv') { $new.RecFormat2 = 'mkv' }      # FLV holds one track
        foreach ($k in $new.Keys) {
            $now.ini += [pscustomobject]@{ path = $iniPath; section = $section; key = $k; value = (Get-IniValue $iniPath $section $k) }
            Set-IniValue $iniPath $section $k $new[$k]
        }
        Write-Ok 'Recording: track 1 everything, 2 mic 1, 3 mic 2, 4 game. The stream gets track 1.'
        if ($raw.Count) { Write-Ok 'Sound test: tracks 5 and 6 are the microphones without filters (not on the stream).' }
        $quality = Get-IniValue $iniPath 'SimpleOutput' 'RecQuality'
        if (-not $advanced -and (-not $quality -or $quality -eq 'Stream')) {
            Write-Warn2 'Recording Quality is "Same as stream": OBS then records track 1 only. For the sound test set Settings > Output > Recording Quality to "High Quality".'
        }
        if ($advanced -and (Get-IniValue $iniPath 'AdvOut' 'RecType') -eq 'FFmpeg') { Write-Warn2 'Recording type is "Custom Output (FFmpeg)": set it to Standard (Settings > Output > Recording) to get the separate tracks.' }
    } else { Write-Warn2 'No profile settings found: tick tracks 1 to 4 yourself in Settings > Output > Recording.' }
}

Set-Prop $state $Collection $now
Save-All

# -------------------------------------------------------------- advice
if (@($games | Where-Object { $_.id -eq 'wasapi_output_capture' }).Count -and @($games | Where-Object { $_.id -ne 'wasapi_output_capture' }).Count) {
    Write-Warn2 'Desktop Audio and a capture of the game are both on, so the game is heard twice. Mute one of them in OBS.'
}
$devices = @($mics | ForEach-Object { Get-Prop $_.settings 'device_id' 'default' })
if (-not $SplitStereoMic -and @($devices | Select-Object -Unique).Count -lt $devices.Count) { Write-Warn2 'Two of the microphones use the same device, so that voice is heard twice. Pick another device or mute one.' }
if ($mics.Count -eq 1) { Write-Warn2 'Only one microphone. If your receiver carries both players on it (left / right), run this again with -SplitStereoMic.' }
foreach ($s in $mics + $games) { if (Get-Prop $s 'muted' $false) { Write-Warn2 "$($s.name) is muted in OBS." } }

Write-Host ''
Write-Ok 'Done. Now set the levels once (docs\OBS-STREAM-AUDIO.md):'
Write-Host '  1. Mic filters off (eye icons), talk normally: the meter peaks at -15 to -10. Change it on the receiver or in Windows.'
Write-Host '  2. Only Noise Suppression on, nobody talks, game loud: each mic stays under -34. If not, turn the speaker down.'
Write-Host '  3. All filters on: the game drops about 9 dB while somebody talks.'
Write-Host '  Undo: run this with -Remove'
