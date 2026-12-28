#Requires -Version 5.1
<#
.SYNOPSIS
    Offline tests of obs\setup-couch-audio.ps1. OBS is not needed and your own
    OBS settings are never touched: every test runs on a made-up settings
    folder in %TEMP%.

        powershell -ExecutionPolicy Bypass -File tests\Test-CouchAudio.ps1

    Exit code 0 = all passed, 1 = something failed.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$repo = Split-Path -Parent $PSScriptRoot
$couch = Join-Path $repo 'obs\setup-couch-audio.ps1'
$work = Join-Path ([IO.Path]::GetTempPath()) ('couch-audio-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$utf8 = New-Object System.Text.UTF8Encoding($false)
$script:passed = 0
$script:failed = New-Object System.Collections.Generic.List[string]

function Assert([bool]$Condition, [string]$Message) {
    if ($Condition) { $script:passed++ } else { $script:failed.Add($Message); Write-Host "  FAIL: $Message" -ForegroundColor Red }
}
function Assert-Throws([scriptblock]$Code, [string]$Pattern, [string]$Message) {
    try { & $Code; Assert $false "$Message (no error)" }
    catch { Assert ($_.Exception.Message -match $Pattern) "$Message -> $($_.Exception.Message)" }
}
function Section([string]$Title) { Write-Host "`n== $Title" -ForegroundColor Cyan }

function New-Src([string]$Name, [string]$Id, [hashtable]$Settings = @{}, [object[]]$Filters = @(), [hashtable]$Extra = @{}) {
    $s = [ordered]@{ prev_ver = 520159234; name = $Name; uuid = [guid]::NewGuid().ToString(); id = $Id; versioned_id = $Id; settings = $Settings
        mixers = 255; sync = 0; flags = 0; volume = 1.0; balance = 0.5; enabled = $true; muted = $false; hotkeys = @{ 'libobs.mute' = @() }; private_settings = @{} }
    foreach ($k in $Extra.Keys) { $s[$k] = $Extra[$k] }
    if ($Filters.Count) { $s.filters = [object[]]$Filters }
    return $s
}
# A settings folder with one collection ("Couch.json") and one profile ("Main"); returns its paths.
function New-Obs([hashtable]$Globals, [object[]]$Sources = @(), [string]$Ini = "[Output]`r`nMode=Advanced`r`n`r`n[AdvOut]`r`nRecTracks=1`r`nRecFormat2=mkv`r`n") {
    $dir = Join-Path $work ([guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path "$dir\basic\scenes", "$dir\basic\profiles\Main" -Force | Out-Null
    [IO.File]::WriteAllText("$dir\user.ini", "[Basic]`r`nProfile=Main`r`nProfileDir=Main`r`nSceneCollection=Couch`r`nSceneCollectionFile=Couch.json`r`n", $utf8)
    [IO.File]::WriteAllText("$dir\basic\profiles\Main\basic.ini", $Ini, (New-Object System.Text.UTF8Encoding($true)))
    $c = [ordered]@{}
    foreach ($k in ($Globals.Keys | Sort-Object)) { $c[$k] = $Globals[$k] }
    $c.current_scene = 'Scene'; $c.name = 'Couch'; $c.groups = @(); $c.saved_projectors = @()
    $c.scene_order = @(@{ name = 'Scene' })
    $scene = New-Src 'Scene' 'scene' @{ items = @(); id_counter = 0 }
    $c.sources = [object[]](@($scene) + $Sources)
    [IO.File]::WriteAllText("$dir\basic\scenes\Couch.json", ($c | ConvertTo-Json -Depth 50), $utf8)
    return @{ Dir = $dir; Coll = "$dir\basic\scenes\Couch.json"; Ini = "$dir\basic\profiles\Main\basic.ini" }
}
function Run($Obs, [hashtable]$More = @{}) {
    $a = @{ ObsConfigDir = $Obs.Dir; Silent = $true; AllowRunningObs = $true }
    foreach ($k in $More.Keys) { $a[$k] = $More[$k] }
    return (& $couch @a *>&1 | Out-String)
}
function Read-Coll($Obs) { return [IO.File]::ReadAllText($Obs.Coll, $utf8) | ConvertFrom-Json }
function Flat($Obs) { return (Read-Coll $Obs | ConvertTo-Json -Depth 50 -Compress) }
function Live($Src) { if ($Src.PSObject.Properties['filters']) { return @($Src.filters | Where-Object { $_.enabled }) } else { return @() } }
function Names($Src) { return ((Live $Src | ForEach-Object { $_.name }) -join ' > ') }
function Filter($Src, [string]$Name) { return ($Src.filters | Where-Object { $_.name -eq $Name } | Select-Object -First 1) }
function Near([double]$A, [double]$B) { return [math]::Abs($A - $B) -lt 0.002 }

$mic = { param($n) New-Src $n 'wasapi_input_capture' @{ device_id = "dev-$n" } }
$desk = { New-Src 'Desktop Audio' 'wasapi_output_capture' @{ device_id = 'default' } }

try {
    if (-not (Test-Path -LiteralPath $couch)) { throw "obs\setup-couch-audio.ps1 does not exist yet" }

    Section 'Two mics and desktop audio'
    $cam = New-Src 'Webcam' 'dshow_input' @{ video_device_id = 'x' } @(New-Src 'ModernHUD Source Record' 'source_record_filter' @{ path = "C:\V'\a" })
    $o = New-Obs @{ DesktopAudioDevice1 = (& $desk); AuxAudioDevice1 = (& $mic 'Mic A'); AuxAudioDevice2 = (& $mic 'Mic B') } @($cam)
    $before = Flat $o; $rawBefore = [IO.File]::ReadAllText($o.Coll, $utf8)
    $out = Run $o
    $c = Read-Coll $o
    foreach ($m in $c.AuxAudioDevice1, $c.AuxAudioDevice2) {
        Assert ((Names $m) -eq 'Couch Noise Suppression > Couch Noise Gate > Couch Compressor > Couch Limiter') "$($m.name): filter order ($(Names $m))"
        $g = (Filter $m 'Couch Noise Gate').settings; $k = (Filter $m 'Couch Compressor').settings; $l = (Filter $m 'Couch Limiter').settings
        Assert ((Filter $m 'Couch Noise Suppression').settings.method -eq 'rnnoise' -and (Filter $m 'Couch Noise Suppression').versioned_id -eq 'noise_suppress_filter_v2') "$($m.name): RNNoise"
        Assert ($g.open_threshold -eq -28 -and $g.close_threshold -eq -34 -and $g.attack_time -eq 5 -and $g.hold_time -eq 300 -and $g.release_time -eq 250) "$($m.name): gate values"
        Assert ($k.ratio -eq 5 -and $k.threshold -eq -26 -and $k.attack_time -eq 1 -and $k.release_time -eq 100 -and $k.output_gain -eq 11 -and $k.sidechain_source -eq 'none') "$($m.name): compressor values"
        Assert ($l.threshold -eq -9 -and $l.release_time -eq 80) "$($m.name): limiter values"
    }
    $d = $c.DesktopAudioDevice1
    Assert ((Names $d) -eq 'Couch Duck 1 > Couch Duck 2 > Couch Game Limiter') "game: filter order ($(Names $d))"
    Assert ((Filter $d 'Couch Duck 1').settings.sidechain_source -eq 'Mic A' -and (Filter $d 'Couch Duck 2').settings.sidechain_source -eq 'Mic B') 'one duck filter per mic'
    $k = (Filter $d 'Couch Duck 2').settings
    Assert ($k.ratio -eq 2 -and $k.threshold -eq -28 -and $k.attack_time -eq 20 -and $k.release_time -eq 400 -and $k.output_gain -eq 0) 'duck values'
    Assert ((Filter $d 'Couch Game Limiter').settings.threshold -eq -9 -and (Filter $d 'Couch Game Limiter').settings.release_time -eq 100) 'game limiter values'
    Assert (Near $d.volume 0.5012) "game fader at -6 dB ($($d.volume))"
    Assert ($c.AuxAudioDevice1.mixers -eq 3 -and $c.AuxAudioDevice2.mixers -eq 5 -and $d.mixers -eq 9) 'tracks: mic 1+2, mic 1+3, game 1+4'
    Assert ([IO.File]::ReadAllText($o.Ini) -match '(?m)^RecTracks=15\s*$') 'the recording gets tracks 1 to 4'
    $w0 = ($before | ConvertFrom-Json).sources | Where-Object { $_.name -eq 'Webcam' } | ConvertTo-Json -Depth 20 -Compress
    Assert (($c.sources | Where-Object { $_.name -eq 'Webcam' } | ConvertTo-Json -Depth 20 -Compress) -eq $w0) 'the webcam and its Source Record filter are untouched'
    $baks = @(Get-ChildItem (Split-Path $o.Coll) -Filter 'Couch.json.before-couch-audio-*')
    Assert ($baks.Count -eq 1 -and [IO.File]::ReadAllText($baks[0].FullName, $utf8) -eq $rawBefore) 'a backup of the collection was made first'
    Assert ($out -match 'Mic A' -and $out -match 'Mic B' -and $out -match 'Desktop Audio') 'it says what it changed'

    Section 'Running it again, other values, undo'
    [void](Run $o); $c = Read-Coll $o
    Assert (@($c.AuxAudioDevice1.filters).Count -eq 4 -and @($c.DesktopAudioDevice1.filters).Count -eq 3 -and (Near $c.DesktopAudioDevice1.volume 0.5012)) 'a second run does not add anything twice'
    [void](Run $o @{ GateOpenDb = -24; MicGainDb = '3,-2.5'; NoDucking = $true; GameFaderDb = -8 }); $c = Read-Coll $o
    Assert ((Filter $c.AuxAudioDevice1 'Couch Noise Gate').settings.open_threshold -eq -24 -and (Filter $c.AuxAudioDevice1 'Couch Noise Gate').settings.close_threshold -eq -30) 'close follows open, 6 dB lower'
    Assert ((Names $c.AuxAudioDevice1) -like 'Couch Gain > *' -and (Filter $c.AuxAudioDevice1 'Couch Gain').settings.db -eq 3 -and (Filter $c.AuxAudioDevice2 'Couch Gain').settings.db -eq -2.5) 'a gain per mic, first in the list'
    Assert ((Names $c.DesktopAudioDevice1) -eq 'Couch Game Limiter' -and (Near $c.DesktopAudioDevice1.volume 0.3981)) 'no ducking, other fader'
    [void](Run $o @{ Remove = $true })
    Assert ((Flat $o) -eq $before) 'undo gives back exactly what was there'
    Assert ([IO.File]::ReadAllText($o.Ini) -match '(?m)^RecTracks=1\s*$') 'undo gives back the recording tracks'
    Assert ((Run $o @{ Remove = $true }) -match 'nothing to undo') 'a second undo has nothing to do'

    Section 'Filters that are already there'
    $m = New-Src 'Mic/Aux' 'wasapi_input_capture' @{} @((New-Src 'ModernHUD Noise Gate' 'noise_gate_filter' @{ open_threshold = -32 }), (New-Src 'My EQ' 'basic_eq_filter' @{ low = 2 }), (New-Src 'Old limiter' 'limiter_filter' @{} @() @{ enabled = $false }))
    $o = New-Obs @{ DesktopAudioDevice1 = (& $desk); AuxAudioDevice1 = $m }; $before = Flat $o
    [void](Run $o); $c = Read-Coll $o
    Assert ((Names $c.AuxAudioDevice1) -eq 'My EQ > Couch Noise Suppression > Couch Noise Gate > Couch Compressor > Couch Limiter') "a second gate is switched off, the EQ stays ($(Names $c.AuxAudioDevice1))"
    Assert ((Names $c.DesktopAudioDevice1) -eq 'Couch Duck 1 > Couch Game Limiter') 'one mic: one duck filter'
    [void](Run $o); [void](Run $o @{ Remove = $true })
    Assert ((Flat $o) -eq $before) 'undo switches the old gate on again and leaves the old limiter off'

    Section 'One stereo receiver for both players'
    $o = New-Obs @{ DesktopAudioDevice1 = (& $desk); AuxAudioDevice1 = (& $mic 'Mic/Aux') }; $before = Flat $o
    [void](Run $o @{ SplitStereoMic = $true }); [void](Run $o @{ SplitStereoMic = $true; MicGainDb = '0,2' }); $c = Read-Coll $o
    Assert ($c.AuxAudioDevice2.name -eq 'Mic/Aux 2' -and $c.AuxAudioDevice2.settings.device_id -eq $c.AuxAudioDevice1.settings.device_id -and $c.AuxAudioDevice2.uuid -ne $c.AuxAudioDevice1.uuid) 'the same device a second time'
    Assert (-not $c.PSObject.Properties['AuxAudioDevice3']) 'and only once after a second run'
    Assert ($c.AuxAudioDevice1.balance -eq 0 -and $c.AuxAudioDevice2.balance -eq 1) 'left for player 1, right for player 2'
    Assert ($c.AuxAudioDevice1.flags -eq 2 -and $c.AuxAudioDevice2.flags -eq 2) 'Mono on, so both voices are in the middle'
    Assert ((Filter $c.AuxAudioDevice1 'Couch Gain').settings.db -eq 6 -and (Filter $c.AuxAudioDevice2 'Couch Gain').settings.db -eq 8) 'the 6 dB lost by Mono come back, plus the own gain'
    Assert ((Filter $c.DesktopAudioDevice1 'Couch Duck 2').settings.sidechain_source -eq 'Mic/Aux 2' -and $c.AuxAudioDevice2.mixers -eq 5) 'player 2 ducks the game and has track 3'
    [void](Run $o @{ Remove = $true })
    Assert ((Flat $o) -eq $before) 'undo takes the second one out again'
    $o = New-Obs @{ DesktopAudioDevice1 = (& $desk); AuxAudioDevice1 = (& $mic 'A'); AuxAudioDevice2 = (& $mic 'B') }
    Assert-Throws { Run $o @{ SplitStereoMic = $true } } 'one mic' 'splitting needs exactly one mic'

    Section 'Which sources it takes'
    $src = @((& $mic 'Couch mic'), (New-Src 'Tekken sound' 'wasapi_process_output_capture' @{ window = 'TEKKEN:Unreal:TekkenGame.exe' }), (New-Src 'Discord' 'wasapi_process_output_capture' @{ window = 'x:y:Discord.exe' }),
        (New-Src 'FIFA' 'game_capture' @{ capture_audio = $true }), (New-Src 'Other game' 'game_capture' @{}))
    $o = New-Obs @{ DesktopAudioDevice1 = (New-Src 'Desktop Audio' 'wasapi_output_capture' @{} @() @{ muted = $true }); AuxAudioDevice1 = (New-Src 'Mic/Aux' 'wasapi_input_capture' @{} @() @{ muted = $true }) } $src
    $before = Flat $o; $out = Run $o; $c = Read-Coll $o; $by = @{}; foreach ($s in $c.sources) { $by[$s.name] = $s }
    Assert ((Names $by['Couch mic']) -like 'Couch Noise Suppression*' -and (Names $c.AuxAudioDevice1) -eq '') 'a mic in the scenes is used, the muted one is not'
    Assert ((Names $by['Tekken sound']) -like 'Couch Duck 1*' -and (Names $by['FIFA']) -like 'Couch Duck 1*') 'game sound: application capture, and game capture with its sound on'
    Assert ((Names $by['Discord']) -eq '' -and (Names $by['Other game']) -eq '' -and (Names $c.DesktopAudioDevice1) -eq '') 'voice chat, silent game captures and muted sources are left alone'
    Assert ($by['Discord'].mixers -eq (255 -band (-bnot 14))) 'voice chat is kept off the three separate tracks'
    [void](Run $o @{ Remove = $true }); Assert ((Flat $o) -eq $before) 'undo'
    [void](Run $o @{ Game = 'tekken'; Mic = 'mic/aux,couch' }); $c = Read-Coll $o; $by = @{}; foreach ($s in $c.sources) { $by[$s.name] = $s }
    Assert ((Names $by['FIFA']) -eq '' -and (Filter $by['Tekken sound'] 'Couch Duck 2').settings.sidechain_source -eq 'Couch mic') 'picked by name, in the given order'
    $o = New-Obs @{ DesktopAudioDevice1 = (& $desk); AuxAudioDevice1 = (& $mic 'M') } @(New-Src 'Tekken sound' 'wasapi_process_output_capture' @{ window = 'a:b:c.exe' })
    Assert ((Run $o) -match 'twice') 'desktop audio plus an application capture: warns that the game is heard twice'

    Section 'Recording settings'
    $o = New-Obs @{ DesktopAudioDevice1 = (& $desk); AuxAudioDevice1 = (& $mic 'M') } @() "[Output]`r`nMode=Simple`r`n[SimpleOutput]`r`nRecQuality=Stream`r`nRecFormat2=flv`r`n"
    $out = Run $o; $ini = [IO.File]::ReadAllText($o.Ini)
    Assert ($ini -match '(?m)^RecTracks=11\s*$' -and $ini -match '(?m)^RecFormat2=mkv\s*$') 'simple mode, one mic: tracks 1, 2 and 4, no FLV'
    Assert ($out -match 'Same as stream') 'says that "Same as stream" records one track only'
    Assert ([IO.File]::ReadAllBytes($o.Ini)[0] -eq 0xEF) 'the file keeps its byte order mark'
    [void](Run $o @{ Remove = $true }); $ini = [IO.File]::ReadAllText($o.Ini)
    Assert ($ini -notmatch 'RecTracks' -and $ini -match '(?m)^RecFormat2=flv\s*$') 'undo removes a line that was not there before'
    [void](Run $o @{ SkipTracks = $true }); $c = Read-Coll $o
    Assert ($c.AuxAudioDevice1.mixers -eq 255 -and [IO.File]::ReadAllText($o.Ini) -notmatch 'RecTracks') '-SkipTracks leaves the tracks alone'

    Section 'Raw tracks for a sound test'
    $o = New-Obs @{ DesktopAudioDevice1 = (& $desk); AuxAudioDevice1 = (& $mic 'A'); AuxAudioDevice2 = (& $mic 'B') }; $before = Flat $o
    [void](Run $o @{ RawTracks = $true }); [void](Run $o @{ RawTracks = $true }); $c = Read-Coll $o
    Assert ($c.AuxAudioDevice3.name -eq 'A raw' -and $c.AuxAudioDevice4.name -eq 'B raw' -and (Names $c.AuxAudioDevice3) -eq '' -and $c.AuxAudioDevice3.settings.device_id -eq 'dev-A') 'a second, unfiltered copy of each mic'
    Assert ($c.AuxAudioDevice3.mixers -eq 16 -and $c.AuxAudioDevice4.mixers -eq 32) 'only on tracks 5 and 6, never on the stream'
    Assert ([IO.File]::ReadAllText($o.Ini) -match '(?m)^RecTracks=63\s*$') 'the recording gets all six tracks'
    Assert ((Filter $c.DesktopAudioDevice1 'Couch Duck 2').settings.sidechain_source -eq 'B' -and @($c.DesktopAudioDevice1.filters).Count -eq 3) 'the copies do not duck the game'
    [void](Run $o); $c = Read-Coll $o
    Assert (-not $c.PSObject.Properties['AuxAudioDevice3'] -and [IO.File]::ReadAllText($o.Ini) -match '(?m)^RecTracks=15\s*$') 'a normal run takes them out again'
    [void](Run $o @{ RawTracks = $true }); [void](Run $o @{ Remove = $true })
    Assert ((Flat $o) -eq $before) 'undo'
    $o = New-Obs @{ DesktopAudioDevice1 = (& $desk); AuxAudioDevice1 = (& $mic 'M') }; [void](Run $o @{ RawTracks = $true; SplitStereoMic = $true }); $c = Read-Coll $o
    Assert ($c.AuxAudioDevice3.balance -eq 0 -and $c.AuxAudioDevice4.balance -eq 1 -and $c.AuxAudioDevice4.flags -eq 2 -and $c.AuxAudioDevice4.name -eq 'M 2 raw') 'with a split stereo mic: one raw track per player'
    Assert-Throws { Run $o @{ RawTracks = $true; SkipTracks = $true } } 'SkipTracks' 'raw tracks need the tracks'

    Section 'Safety'
    $o = New-Obs @{ DesktopAudioDevice1 = (& $desk); AuxAudioDevice1 = (& $mic 'M') }; $before = [IO.File]::ReadAllText($o.Coll)
    $out = Run $o @{ Check = $true }
    Assert ([IO.File]::ReadAllText($o.Coll) -eq $before -and -not (Test-Path "$($o.Dir)\ModernHUD") -and $out -match 'not set up') '-Check only looks'
    & {
        function Get-Process { [pscustomobject]@{ Name = 'obs64'; Id = 1; Path = '' } }
        Assert-Throws { & $couch -ObsConfigDir $o.Dir -Silent *>&1 | Out-Null } 'OBS is running' 'refuses while OBS is open'
        Assert ((& $couch -ObsConfigDir $o.Dir -Check *>&1 | Out-String) -match 'not set up') '-Check works while OBS is open'
    }
    Assert ([IO.File]::ReadAllText($o.Coll) -eq $before) 'nothing was written'
    Assert-Throws { Run (New-Obs @{ DesktopAudioDevice1 = (& $desk) }) } 'No microphone' 'no mic: says so'
    Assert-Throws { Run (New-Obs @{ AuxAudioDevice1 = (& $mic 'M') }) } 'No game sound' 'no game sound: says so'
    Assert-Throws { Run $o @{ Mic = 'nope' } } "No microphone.*nope" 'an unknown mic name: says so'
    $p = Join-Path $work 'portable'; New-Item -ItemType Directory "$p\bin\64bit", "$p\config" -Force | Out-Null
    [IO.File]::WriteAllText("$p\portable_mode.txt", ''); Copy-Item $o.Dir "$p\config\obs-studio" -Recurse
    [void](& $couch -ObsPath $p -Silent -AllowRunningObs *>&1)
    Assert ([IO.File]::ReadAllText("$p\config\obs-studio\basic\scenes\Couch.json") -match 'Couch Duck 1') 'a portable OBS is found through -ObsPath'

    Section 'Together with the other scripts'
    [void](Run $o)
    & (Join-Path $repo 'obs\setup-obs-stream.ps1') -ObsConfigDir $o.Dir -Silent -AllowRunningObs -SkipSourceRecord -SkipStreamSettings -SkipWebcamBorder *>&1 | Out-Null
    Assert ((Names (Read-Coll $o).AuxAudioDevice1) -eq 'Couch Noise Suppression > Couch Noise Gate > Couch Compressor > Couch Limiter') 'setup-obs-stream.ps1 does not add a second mic chain'
    if (Get-Process obs64 -ErrorAction SilentlyContinue) { Write-Host '  skipped: undo-all.ps1 (OBS is open)' -ForegroundColor Yellow }
    else {
        $o = New-Obs @{ DesktopAudioDevice1 = (& $desk); AuxAudioDevice1 = (& $mic 'M') }; $before = Flat $o; [void](Run $o)
        $app = Join-Path $work 'appdata'; New-Item -ItemType Directory $app -Force | Out-Null; Move-Item $o.Dir "$app\obs-studio"
        $o.Coll = "$app\obs-studio\basic\scenes\Couch.json"; $keep = $env:APPDATA
        try { $env:APPDATA = $app; & (Join-Path $repo 'scripts\undo-all.ps1') -ObsOnly -Silent *>&1 | Out-Null } finally { $env:APPDATA = $keep }
        Assert ((Flat $o) -eq $before) 'undo-all.ps1 undoes it too'
    }
    $bytes = [IO.File]::ReadAllBytes($couch)
    Assert (@($bytes | Where-Object { $_ -gt 127 }).Count -eq 0) 'the script is ASCII only'
} catch {
    $script:failed.Add("stopped: $($_.Exception.Message)"); Write-Host "  STOPPED: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)" -ForegroundColor Red
} finally {
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Host "`n$($script:passed) passed, $($script:failed.Count) failed" -ForegroundColor $(if ($script:failed.Count) { 'Red' } else { 'Green' })
exit [int]($script:failed.Count -gt 0)
