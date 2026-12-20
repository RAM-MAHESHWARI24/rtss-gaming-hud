#Requires -Version 5.1
<#
.SYNOPSIS
    Checks that build.ps1 produces valid RTSS files. No RTSS or game needed.

.DESCRIPTION
    Copies the repository's build inputs to a temporary folder, builds with a
    fixed screen size and no local overrides, and then checks:
      - every .ovl has as many [SourceN]/[LayerN] sections as it declares
      - every %sensor%, <IF sensor> and dynamic colour uses a declared sensor
      - no Text= value is longer than RTSS can read
      - deck page files: same number of lines, exactly one style visible on
        each line, and each deck starts on its favourite
      - files are Windows-1252 (the degree sign is byte B0, not UTF-8)
      - the hotkey parser, INI merge and settings validation
      - every theme builds

    Run it after editing styles, themes or scripts:
        powershell -ExecutionPolicy Bypass -File tests\Test-Build.ps1

    Exit code 0 = all passed, 1 = something failed.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$repo = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $repo 'lib\ModernHud.psm1') -Force -DisableNameChecking

$script:passed = 0
$script:failed = New-Object System.Collections.Generic.List[string]

function Assert([bool]$Condition, [string]$Message) {
    if ($Condition) { $script:passed++ } else { $script:failed.Add($Message); Write-Host "  FAIL: $Message" -ForegroundColor Red }
}

function Assert-Throws([scriptblock]$Code, [string]$Pattern, [string]$Message) {
    try { & $Code; $script:failed.Add("$Message (no error was raised)"); Write-Host "  FAIL: $Message (no error)" -ForegroundColor Red }
    catch {
        if ($_.Exception.Message -match $Pattern) { $script:passed++ }
        else { $script:failed.Add("$Message (wrong error: $($_.Exception.Message))"); Write-Host "  FAIL: $Message -> $($_.Exception.Message)" -ForegroundColor Red }
    }
}

function Section([string]$Title) { Write-Host "`n== $Title" -ForegroundColor Cyan }

$cp1252 = [System.Text.Encoding]::GetEncoding(1252)
$work = Join-Path ([System.IO.Path]::GetTempPath()) ('modernhud-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))

# Copy only the build inputs, so tests can add broken styles/configs safely.
function New-Sandbox([string]$Name) {
    $dir = Join-Path $work $Name
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    foreach ($item in 'scripts', 'lib', 'styles', 'themes', 'config') {
        Copy-Item -LiteralPath (Join-Path $repo $item) -Destination $dir -Recurse -Force
    }
    $local = Join-Path $dir 'config\hud.config.local.psd1'
    if (Test-Path -LiteralPath $local) { Remove-Item -LiteralPath $local -Force }
    return $dir
}

# Runs a sandbox's build.ps1 with a fixed screen height and no local
# overrides. Returns the build summary or throws the build's error.
function Invoke-SandboxBuild([string]$Sandbox, [string]$ConfigText = '') {
    if ($ConfigText) { Set-Content -LiteralPath (Join-Path $Sandbox 'config\hud.config.psd1') -Value $ConfigText -Encoding ASCII }
    $out = Join-Path $Sandbox 'build'
    $result = & (Join-Path $Sandbox 'scripts\build.ps1') -OutputDir $out -NoLocalConfig -ScreenHeight 1080 -Quiet
    return $result
}

function Read-Ovl([string]$Path) {
    # Minimal INI reader that keeps section order (RTSS's own files are flat).
    $sections = [ordered]@{}
    $current = $null
    foreach ($line in [System.IO.File]::ReadAllLines($Path, $cp1252)) {
        if ($line -match '^\s*;') { continue }
        if ($line -match '^\[(.+)\]$') { $current = $Matches[1]; $sections[$current] = [ordered]@{}; continue }
        if ($current -and $line -match '^([^=]+)=(.*)$') { $sections[$current][$Matches[1]] = $Matches[2] }
    }
    return $sections
}

# Macros RTSS fills in by itself; everything else in %...% must be a source.
# (The first GPU is %GPU%; there is no %GPU1%.)
$builtinMacros = '^(GPU([2-9])?(Full)?|VRAM[2-9]?|Driver[2-9]?|CPU|CPUFull|CPUShort|RAM|Time12|Time24|Date)$'

try {
    # =====================================================================
    Section 'Hotkey parser'
    Assert ((ConvertTo-RtssHotkey 'Ctrl+Shift+1') -eq '00030031') 'Ctrl+Shift+1 -> 00030031'
    Assert ((ConvertTo-RtssHotkey 'Ctrl+Shift+L') -eq '0003004C') 'Ctrl+Shift+L -> 0003004C'
    Assert ((ConvertTo-RtssHotkey 'ctrl + shift + 5') -eq '00030035') 'spaces and lower case accepted'
    Assert ((ConvertTo-RtssHotkey 'Alt+F10') -eq '00040079') 'Alt+F10 -> 00040079'
    Assert ((ConvertTo-RtssHotkey 'Ctrl+Alt+Home') -eq '000E0024') 'Home is an extended key (flag 8)'
    Assert ((ConvertTo-RtssHotkey 'Shift+Num5') -eq '00010065') 'Shift+Num5 -> 00010065'
    Assert ((ConvertTo-RtssHotkey 'None') -eq '00000000') 'None -> 00000000'
    Assert ((ConvertTo-RtssHotkey '') -eq '00000000') 'empty -> 00000000'
    Assert ((ConvertFrom-RtssHotkey '00030031') -eq 'Ctrl+Shift+1') 'reverse 00030031'
    Assert ((ConvertFrom-RtssHotkey '0003004C') -eq 'Ctrl+Shift+L') 'reverse 0003004C'
    Assert-Throws { ConvertTo-RtssHotkey 'F5' } 'needs at least one' 'key without modifier is rejected'
    Assert-Throws { ConvertTo-RtssHotkey 'Ctrl+Shift+Q+W' } 'more than one main key' 'two main keys are rejected'
    Assert-Throws { ConvertTo-RtssHotkey 'Ctrl+Banana' } 'unknown key' 'unknown key is rejected'
    Assert-Throws { ConvertTo-RtssHotkey 'Ctrl+Shift' } 'no main key' 'modifiers only are rejected'

    # =====================================================================
    Section 'INI merge keeps unrelated settings'
    New-Item -ItemType Directory -Path $work -Force | Out-Null
    $ini = Join-Path $work 'HotkeyHandler.cfg'
    $fixture = @(
        '[Settings]',
        'OSDToggleHotkey = 00030046',
        'CaptureOSD=1',
        'ScreenCaptureHotkey=00000000',
        'ScreenCaptureFormat=png',
        'ScreenCaptureQuality=100',
        'OVM1Hotkey=00000000',
        '',
        '[Other]  ',
        'Keep=yes'
    )
    Write-AnsiLines -Path $ini -Lines $fixture
    Set-IniValues -Path $ini -Section 'Settings' -Values ([ordered]@{ OSDToggleHotkey = '00030035'; OVM1Hotkey = '00030031'; OVM1Message = 'Load' })
    $after = Get-IniSection -Path $ini -Section 'Settings'
    Assert ($after['OSDToggleHotkey'] -eq '00030035') 'existing key updated'
    Assert ($after['OVM1Hotkey'] -eq '00030031') 'second existing key updated'
    Assert ($after['OVM1Message'] -eq 'Load') 'missing key appended'
    Assert ($after['CaptureOSD'] -eq '1' -and $after['ScreenCaptureFormat'] -eq 'png' -and $after['ScreenCaptureQuality'] -eq '100') 'unrelated keys kept'
    Assert ((Get-IniValue -Path $ini -Section 'Other' -Key 'Keep') -eq 'yes') 'other section kept (with trailing spaces in header)'
    $raw = [System.IO.File]::ReadAllText($ini, $cp1252)
    Assert ($raw.Contains('OSDToggleHotkey = 00030035')) 'original "Key = value" spacing kept'
    Set-IniValues -Path $ini -Section 'Brand New' -Values ([ordered]@{ A = '1' })
    Assert ((Get-IniValue -Path $ini -Section 'Brand New' -Key 'A') -eq '1') 'missing section appended'

    # =====================================================================
    Section 'Default build'
    $sb = New-Sandbox 'default'
    $summary = Invoke-SandboxBuild $sb
    $out = $summary.OutputDir
    $n = $summary.Cycle.Count
    Assert ($summary.Decks.Count -eq 3) 'three favourite decks'
    Assert ($summary.Standalone.Count -eq (Get-ChildItem (Join-Path $sb 'styles') -Filter '*.psd1').Count) 'one stand-alone overlay per style file'
    Assert ($summary.AutoScale -eq $true) 'AutoScale is enabled by default'
    Assert ($summary.FontHeight -eq -40) 'AutoScale master FontHeight is -40 (4K ceiling)'
    Assert ($summary.InitialTier -eq '1080p') 'AutoScale at 1080p starts on 1080p tier'
    Assert ($summary.TargetFps -eq 60) 'TargetFps Auto without RTSS -> 60'

    foreach ($ovl in Get-ChildItem -LiteralPath $out -Filter '*.ovl') {
        $name = $ovl.Name
        $ini = Read-Ovl $ovl.FullName
        $declaredSources = [int]$ini['General']['Sources']
        $declaredLayers = [int]$ini['General']['Layers']
        $srcSections = @($ini.Keys | Where-Object { $_ -match '^Source\d+$' })
        $layerSections = @($ini.Keys | Where-Object { $_ -match '^Layer\d+$' })
        Assert ($srcSections.Count -eq $declaredSources) "$name : Sources=$declaredSources matches $($srcSections.Count) sections"
        Assert ($layerSections.Count -eq $declaredLayers) "$name : Layers=$declaredLayers matches $($layerSections.Count) sections"
        for ($i = 0; $i -lt $declaredSources; $i++) { Assert ($ini.Contains("Source$i")) "$name : Source$i present" }
        for ($i = 0; $i -lt $declaredLayers; $i++) { Assert ($ini.Contains("Layer$i")) "$name : Layer$i present" }
        Assert ($ini['Master']['Implementation'] -eq '2') "$name : Raster3D renderer"

        $sourceNames = @($srcSections | ForEach-Object { $ini[$_]['Name'] })
        Assert (@($sourceNames | Select-Object -Unique).Count -eq $sourceNames.Count) "$name : source names are unique"

        # Collect every piece of hypertext this overlay can show.
        $texts = New-Object System.Collections.Generic.List[string]
        foreach ($l in $layerSections) {
            $t = $ini[$l]['Text']
            Assert ($t.Length -le 4000) "$name $l : Text is $($t.Length) characters (max 4000)"
            $texts.Add($t)
            foreach ($m in [regex]::Matches($t, '<F=([^>]+)>')) {
                $page = Join-Path $out $m.Groups[1].Value
                Assert (Test-Path -LiteralPath $page) "$name $l : page file $($m.Groups[1].Value) exists"
                if (Test-Path -LiteralPath $page) { foreach ($pl in [System.IO.File]::ReadAllLines($page, $cp1252)) { $texts.Add($pl) } }
            }
        }
        $all = $texts -join "`n"
        foreach ($m in [regex]::Matches($all, '%([A-Za-z0-9 ]+)%')) {
            $macro = $m.Groups[1].Value
            if ($macro -match $builtinMacros) { continue }
            Assert ($sourceNames -contains $macro) "$name : %$macro% is a declared source"
        }
        foreach ($m in [regex]::Matches($all, '<IF !?([^>]+)>')) {
            Assert ($sourceNames -contains $m.Groups[1].Value) "$name : <IF $($m.Groups[1].Value)> is a declared source"
        }
        # Dynamic colours: RTSS itself only understands a number or one of its
        # counters inside (...), so a sensor must be given as its %macro%.
        foreach ($m in [regex]::Matches($all, '\(([^,()]+),\d+\)>')) {
            $src = $m.Groups[1].Value
            $ok = ($src -in 'FR', 'FT', 'FRMIN', 'FRAVG', 'FRMAX', 'FR10L', 'FR01L') -or
                  ($src -match '^%(.+)%$' -and $sourceNames -contains $Matches[1])
            Assert $ok "$name : dynamic colour value '$src' is an RTSS counter or a declared %sensor%"
        }
        # Fields: every <A=n> is closed by <A> before the next one opens
        # (RTSS cannot nest them), and no RTSS tab stops are left.
        foreach ($t in $texts) {
            $open = $false; $nested = $false
            foreach ($m in [regex]::Matches($t, '<A=-?\d+>|<A>')) {
                if ($m.Value -eq '<A>') { $open = $false } else { if ($open) { $nested = $true }; $open = $true }
            }
            Assert (-not $nested -and -not $open) "$name : alignment fields are closed and not nested"
            Assert (-not $t.Contains('\t')) "$name : no RTSS tab stops"
            # RTSS mis-places everything after a field drawn below 20% size
            # (seen on screen at 5%), so the build never goes that small.
            $tiny = @([regex]::Matches($t, '<S=-?(\d+)>') | Where-Object { [int]$_.Groups[1].Value -lt 20 })
            Assert ($tiny.Count -eq 0) "$name : no text sizes below 20%"
        }
        Assert (-not ($all -match 'System\.Object|\{[A-Z_/]+(:[^}]*)?\}')) "$name : no unexpanded tokens or PowerShell leftovers"
        foreach ($m in [regex]::Matches($all, '<C=([^>]*)>')) {
            $first = ($m.Groups[1].Value -split ',')[0]
            Assert ($first -match '^([0-9A-F]{6}|[0-9A-F]{8})$') "$name : colour tag starts with a hex colour ($($m.Value.Substring(0, [Math]::Min(30, $m.Value.Length))))"
        }
    }

    # =====================================================================
    Section 'Deck page files'
    foreach ($deck in $summary.Decks) {
        $k = $deck.Number
        $start = [Array]::IndexOf([string[]]$summary.Cycle, $deck.StyleId)
        $pages = @()
        for ($j = 1; $j -le $n; $j++) { $pages += Join-Path $out ('{0}\fav{1}-{2:D2}-text.txt' -f $summary.PageDir, $k, $j) }
        foreach ($p in $pages) {
            $bytes = [System.IO.File]::ReadAllBytes($p)
            $text = $cp1252.GetString($bytes)
            Assert ($text.EndsWith("`r`n")) "fav$k $(Split-Path -Leaf $p) ends with CRLF"
            $lineCount = ([regex]::Matches($text, "`r`n")).Count
            Assert ($lineCount -eq $n) "fav$k $(Split-Path -Leaf $p) has $lineCount lines (expected $n)"
            Assert (-not ($text -match "(?<!`r)`n")) "fav$k $(Split-Path -Leaf $p) uses CRLF only"
        }
        for ($i = 0; $i -lt $n; $i++) {
            $visible = @()
            for ($j = 0; $j -lt $n; $j++) {
                $lines = [System.IO.File]::ReadAllLines($pages[$j], $cp1252)
                if ($lines[$i] -ne '') { $visible += $j }
            }
            Assert ($visible.Count -eq 1) "fav$k line $i shows exactly one style (shows $($visible.Count))"
            if ($visible.Count -eq 1) {
                Assert ($visible[0] -eq (($start + $i) % $n)) "fav$k line $i shows style $((($start + $i) % $n) + 1)"
            }
        }
        # Glass panels must switch together with their text.
        for ($j = 1; $j -le $n; $j++) {
            $panel = Join-Path $out ('{0}\fav{1}-{2:D2}-panel.txt' -f $summary.PageDir, $k, $j)
            if (Test-Path -LiteralPath $panel) {
                $pl = [System.IO.File]::ReadAllLines($panel, $cp1252)
                $tl = [System.IO.File]::ReadAllLines($pages[$j - 1], $cp1252)
                Assert ($pl.Count -eq $tl.Count) "fav$k panel $j has as many lines as its text"
                for ($i = 0; $i -lt $pl.Count; $i++) { Assert (($pl[$i] -eq '') -eq ($tl[$i] -eq '')) "fav$k panel $j line $i matches its text" }
            }
        }
    }

    # =====================================================================
    Section 'Encoding'
    $panoramaPage = Join-Path $out ('{0}\fav1-01-text.txt' -f $summary.PageDir)
    $bytes = [System.IO.File]::ReadAllBytes($panoramaPage)
    Assert ([Array]::IndexOf($bytes, [byte]0xB0) -ge 0) 'degree sign written as byte B0'
    $hasUtf8Degree = $false
    for ($i = 0; $i -lt $bytes.Length - 1; $i++) { if ($bytes[$i] -eq 0xC2 -and $bytes[$i + 1] -eq 0xB0) { $hasUtf8Degree = $true; break } }
    Assert (-not $hasUtf8Degree) 'no UTF-8 degree sign (C2 B0)'
    Assert (-not ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB)) 'no UTF-8 byte-order mark'
    $scripts = Get-ChildItem -LiteralPath $repo -Recurse -File | Where-Object { $_.Extension -in '.ps1', '.psm1', '.psd1', '.bat' -and $_.FullName -notmatch '\\(build|\.git)\\' }
    foreach ($f in $scripts) {
        $b = [System.IO.File]::ReadAllBytes($f.FullName)
        Assert (-not ($b | Where-Object { $_ -gt 0x7E })) "$($f.Name) is plain ASCII (Windows PowerShell 5.1 safe)"
    }

    # =====================================================================
    Section 'Settings validation'
    $baseConfig = Get-Content -LiteralPath (Join-Path $repo 'config\hud.config.psd1') -Raw
    $cases = @(
        @{ Name = 'duplicate hotkey';        From = "NextStyle  = 'Ctrl+Shift+4'"; To = "NextStyle  = 'Ctrl+Shift+1'"; Error = 'both use' }
        @{ Name = 'hotkey without modifier'; From = "HideShow   = 'Ctrl+Shift+5'"; To = "HideShow   = 'F5'"; Error = 'needs at least one' }
        @{ Name = 'unknown theme';           From = "Theme = 'Arctic'"; To = "Theme = 'Rainbow'"; Error = 'does not exist' }
        @{ Name = 'unknown style in Cycle';  From = "'stealth'`r`n"; To = "'stealth'`r`n        'nope'`r`n"; Error = "no style called 'nope'" }
        @{ Name = 'favourite not in Cycle';  From = "'corner-card', 'fps-only')"; To = "'corner-card', 'nope')"; Error = 'must also be in the Cycle' }
        @{ Name = 'four favourites';         From = "'corner-card', 'fps-only')"; To = "'corner-card', 'fps-only', 'graph')"; Error = '1 to 3 styles' }
        @{ Name = 'bad colour override';     From = 'ColorOverrides = @{}'; To = "ColorOverrides = @{ Fps = 'red' }"; Error = 'not a colour' }
        @{ Name = 'unknown colour name';     From = 'ColorOverrides = @{}'; To = "ColorOverrides = @{ Sky = 'FF0000' }"; Error = 'not a colour name' }
        @{ Name = 'warn above hot';          From = 'GpuWarn  = 75'; To = 'GpuWarn  = 95'; Error = 'must be lower' }
    )
    foreach ($c in $cases) {
        $text = $baseConfig.Replace($c.From, $c.To)
        if ($text -eq $baseConfig) { $text = $baseConfig.Replace($c.From.Replace("`r`n", "`n"), $c.To.Replace("`r`n", "`n")) }
        Assert ($text -ne $baseConfig) "test setup: '$($c.Name)' edit applied"
        $box = New-Sandbox ('cfg-' + ($c.Name -replace '\W', '-'))
        Assert-Throws { Invoke-SandboxBuild $box $text } $c.Error "rejects $($c.Name)"
    }

    $favOnlyCycle = $baseConfig.Replace("'corner-card', 'fps-only')", "'corner-card', 'thermal')")
    $box = New-Sandbox 'cycle-trim'
    $trimmed = $favOnlyCycle -replace "(?m)^\s+'(panorama-xl|slim-bar|graph|graph-plus|benchmark|fps-only|stealth)'\r?\n", ''
    $s2 = Invoke-SandboxBuild $box $trimmed
    Assert ($s2.Cycle.Count -eq 3 -and $s2.Decks[2].StyleId -eq 'thermal') 'shorter Cycle and different favourite build'
    $lines = [System.IO.File]::ReadAllLines((Join-Path $s2.OutputDir 'ModernHUD\fav3-01-text.txt'), $cp1252)
    Assert ($lines.Count -eq 3) 'page files follow the Cycle length'

    # Style-level errors.
    $box = New-Sandbox 'bad-token'
    Set-Content -LiteralPath (Join-Path $box 'styles\99-bad.psd1') -Encoding ASCII -Value "@{ Id = 'bad'; Name = 'Bad'; Rows = @('{FPS} {NOPE}') }"
    Assert-Throws { Invoke-SandboxBuild $box } 'unknown token' 'rejects unknown token'
    $box = New-Sandbox 'bad-anchor'
    Set-Content -LiteralPath (Join-Path $box 'styles\99-bad.psd1') -Encoding ASCII -Value "@{ Id = 'bad'; Name = 'Bad'; Anchor = 'Top'; Rows = @('{FPS}') }"
    Assert-Throws { Invoke-SandboxBuild $box } 'Anchor' 'rejects unknown anchor'
    $box = New-Sandbox 'dup-id'
    Set-Content -LiteralPath (Join-Path $box 'styles\99-dup.psd1') -Encoding ASCII -Value "@{ Id = 'panorama'; Name = 'Dup'; Rows = @('{FPS}') }"
    Assert-Throws { Invoke-SandboxBuild $box } 'already used' 'rejects duplicate style Id'
    $box = New-Sandbox 'brace'
    Set-Content -LiteralPath (Join-Path $box 'styles\99-brace.psd1') -Encoding ASCII -Value "@{ Id = 'brace'; Name = 'Brace'; Rows = @('{FPS} {oops') }"
    Assert-Throws { Invoke-SandboxBuild $box } "'\{' or '\}'" 'rejects a stray brace'

    # =====================================================================
    Section 'AutoScale tiers and watcher'
    $tiersRoot = Join-Path $out 'ModernHUD\tiers'
    foreach ($tierName in '720p', '1080p', '1200p', '1440p', '2160p') {
        $tDir = Join-Path $tiersRoot $tierName
        Assert (Test-Path -LiteralPath $tDir) "tier folder $tierName exists"
        $tFiles = @(Get-ChildItem -LiteralPath $tDir -Filter '*.txt' -File)
        Assert ($tFiles.Count -gt 0) "tier $tierName has page files"
        foreach ($tf in $tFiles) {
            $txt = [System.IO.File]::ReadAllText($tf.FullName, $cp1252)
            $tiny = @([regex]::Matches($txt, '<S=-?(\d+)>') | Where-Object { [int]$_.Groups[1].Value -lt 20 })
            Assert ($tiny.Count -eq 0) "tier $tierName $($tf.Name) : no text sizes below 20%"
        }
    }
    # Glass panel pixel dimensions should scale up from 1080p to 2160p.
    $panel1080 = ([System.IO.File]::ReadAllLines((Join-Path $tiersRoot '1080p\fav1-04-panel.txt'), $cp1252) | Where-Object { $_ }) | Select-Object -First 1
    $panel2160 = ([System.IO.File]::ReadAllLines((Join-Path $tiersRoot '2160p\fav1-04-panel.txt'), $cp1252) | Where-Object { $_ }) | Select-Object -First 1
    $m1080 = [regex]::Match($panel1080, '^<B=(\d+),(\d+),R(\d+)>$')
    $m2160 = [regex]::Match($panel2160, '^<B=(\d+),(\d+),R(\d+)>$')
    Assert ($m1080.Success -and $m2160.Success) 'AutoScale glass panels use pixel-sized <B=w,h,Rr> tags'
    if ($m1080.Success -and $m2160.Success) {
        Assert ([int]$m2160.Groups[1].Value -gt [int]$m1080.Groups[1].Value) '4K glass panel is wider than 1080p panel'
        Assert ([int]$m2160.Groups[2].Value -gt [int]$m1080.Groups[2].Value) '4K glass panel is taller than 1080p panel'
    }
    # Watcher swaps active page files when resolution changes.
    $watcher = Join-Path $repo 'tools\Watch-Resolution.ps1'
    $activeDir = Join-Path $out 'ModernHUD'
    & $watcher -PageDir $activeDir -Once -TestHeight 2160
    Assert (([System.IO.File]::ReadAllText((Join-Path $tiersRoot 'active-tier.txt')).Trim()) -eq '2160p') 'watcher switches to 2160p for 4K game'
    $active4k = [System.IO.File]::ReadAllText((Join-Path $activeDir 'fav1-01-text.txt'), $cp1252)
    $tier4k   = [System.IO.File]::ReadAllText((Join-Path $tiersRoot '2160p\fav1-01-text.txt'), $cp1252)
    Assert ($active4k -ceq $tier4k) 'active page file matches 2160p tier'
    & $watcher -PageDir $activeDir -Once -TestHeight 1080
    Assert (([System.IO.File]::ReadAllText((Join-Path $tiersRoot 'active-tier.txt')).Trim()) -eq '1080p') 'watcher switches to 1080p for 1080p game'
    $active1080 = [System.IO.File]::ReadAllText((Join-Path $activeDir 'fav1-01-text.txt'), $cp1252)
    $tier1080   = [System.IO.File]::ReadAllText((Join-Path $tiersRoot '1080p\fav1-01-text.txt'), $cp1252)
    Assert ($active1080 -ceq $tier1080) 'active page file matches 1080p tier'

    # AutoScale = $false keeps the fixed single-size build.
    $fixedBox = New-Sandbox 'fixed-scale'
    $fixedCfg = (Get-Content -LiteralPath (Join-Path $repo 'config\hud.config.psd1') -Raw).Replace('AutoScale = $true', 'AutoScale = $false')
    $fixedSummary = Invoke-SandboxBuild $fixedBox $fixedCfg
    Assert ($fixedSummary.AutoScale -eq $false) 'AutoScale = $false disables dynamic tiers'
    Assert ($fixedSummary.FontHeight -eq -22) 'AutoScale = $false at 1080p -> FontHeight -22'
    Assert (-not (Test-Path -LiteralPath (Join-Path $fixedSummary.OutputDir 'ModernHUD\tiers'))) 'AutoScale = $false creates no tiers folder'

    # =====================================================================
    Section 'Every theme builds'
    $themes = Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'themes\themes.psd1')
    foreach ($theme in $themes.Keys) {
        $box = New-Sandbox "theme-$theme"
        $r = Invoke-SandboxBuild $box ($baseConfig.Replace("Theme = 'Arctic'", "Theme = '$theme'"))
        Assert ($r.Theme -eq $theme) "theme $theme builds"
    }

    # =====================================================================
    Section 'OBS stream setup script'
    $obsCfg = Join-Path $work 'obs-sandbox'
    $obsProf = Join-Path $obsCfg 'basic\profiles\TestProf'
    $obsScenes = Join-Path $obsCfg 'basic\scenes'
    New-Item -ItemType Directory -Path $obsProf, $obsScenes -Force | Out-Null
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText((Join-Path $obsCfg 'user.ini'), "[Basic]`r`nProfileDir=TestProf`r`nSceneCollectionFile=Main.json`r`n", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $obsCfg 'global.ini'), "[General]`r`nLastVersion=553648131`r`n", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $obsProf 'basic.ini'), "[Output]`r`nMode=Advanced`r`nIPFamily=IPv4+IPv6`r`nNewSocketLoopEnable=false`r`nDynamicBitrate=false`r`n[AdvOut]`r`nEncoder=obs_nvenc_h264_tex`r`nRecFilePath=D:\\Videos`r`nTrack1Bitrate=160`r`nApplyServiceSettings=true`r`n[Video]`r`nBaseCX=2560`r`nBaseCY=1440`r`nOutputCX=2560`r`nOutputCY=1440`r`nFPSCommon=60`r`n[Audio]`r`nSampleRate=44100`r`nChannelSetup=Stereo`r`n", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $obsProf 'streamEncoder.json'), '{"bitrate":16000,"preset2":"p5"}', $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $obsProf 'service.json'), '{"type":"rtmp_common","settings":{"service":"YouTube - RTMPS"}}', $utf8NoBom)

    $sampleScene = @{
        name = 'Main'
        AuxAudioDevice1 = @{ name = 'Mic/Aux'; id = 'wasapi_input_capture'; versioned_id = 'wasapi_input_capture'; mixers = 255; enabled = $true; settings = @{} }
        sources = @(
            @{ name = 'Webcam'; uuid = 'cam-1'; id = 'dshow_input'; versioned_id = 'dshow_input'; mixers = 255; enabled = $true; settings = @{ video_device_id = 'Cam:1' } },
            @{ name = 'Circular Cam'; uuid = 'cc-1'; id = 'scene'; versioned_id = 'scene'; enabled = $true; settings = @{ id_counter = 1; items = @(@{ name = 'Webcam'; source_uuid = 'cam-1'; id = 1; visible = $true; pos = @{ x = 0.0; y = 0.0 }; scale = @{ x = 1.0; y = 1.0 }; pos_rel = @{ x = 0.0; y = 0.0 }; scale_rel = @{ x = 1.0; y = 1.0 } }) }; filters = @(@{ name = 'Old Mask'; id = 'mask_filter'; versioned_id = 'mask_filter_v2'; enabled = $true; settings = @{ image_path = 'old.png' } }) },
            @{ name = 'Main Scene'; uuid = 'ms-1'; id = 'scene'; versioned_id = 'scene'; enabled = $true; settings = @{ id_counter = 1; items = @(@{ name = 'Circular Cam'; source_uuid = 'cc-1'; id = 1; visible = $true; pos = @{ x = 2100.0; y = 0.0 }; scale = @{ x = 0.3; y = 0.25 }; pos_rel = @{ x = 1.1; y = -1.0 }; scale_rel = @{ x = 0.3; y = 0.25 }; crop_left = 100; crop_top = 50; crop_right = 100; crop_bottom = 50 }) } }
        )
        scene_order = @(@{ name = 'Main Scene' }, @{ name = 'Circular Cam' })
        current_scene = 'Main Scene'
    } | ConvertTo-Json -Depth 20
    [System.IO.File]::WriteAllText((Join-Path $obsScenes 'Main.json'), $sampleScene, $utf8NoBom)

    $obsScript = Join-Path $repo 'obs\setup-obs-stream.ps1'
    & $obsScript -ObsConfigDir $obsCfg -UploadMbps 300 -Theme Arctic -SkipPluginInstall -AllowRunningObs -Silent *>$null
    $afterColl = [System.IO.File]::ReadAllText((Join-Path $obsScenes 'Main.json'), $utf8NoBom) | ConvertFrom-Json
    Assert ($afterColl.AuxAudioDevice1.filters.Count -eq 4) 'OBS stream setup adds 4 mic filters'
    Assert ($afterColl.AuxAudioDevice1.filters[1].id -eq 'noise_gate_filter') 'Noise Gate filter added to Mic/Aux'
    $camSrc = $afterColl.sources | Where-Object { $_.name -eq 'Webcam' } | Select-Object -First 1
    Assert ($camSrc.filters[0].id -eq 'source_record_filter') 'Source Record filter added at index 0 of webcam'
    Assert ($camSrc.filters[0].settings.different_audio -eq $true -and $camSrc.filters[0].settings.audio_source -eq 'Mic/Aux') 'Source Record isolates Mic/Aux audio'
    Assert (Test-Path -LiteralPath (Join-Path $obsCfg 'ModernHUD\CircularMask-2560x1440.png')) 'CircularMask-2560x1440.png generated'
    Assert (Test-Path -LiteralPath (Join-Path $obsCfg 'ModernHUD\WebcamBorder-2560x1440.png')) 'WebcamBorder-2560x1440.png generated'
    $mainSc = $afterColl.sources | Where-Object { $_.name -eq 'Main Scene' } | Select-Object -First 1
    $camItem = $mainSc.settings.items[0]
    Assert ([Math]::Abs($camItem.scale.x - $camItem.scale.y) -lt 0.0001) 'Circular camera item enforces 1:1 square scale'
    Assert (-not $camItem.PSObject.Properties['pos_rel']) 'pos_rel cleared so OBS uses updated coordinates'
    Assert ($camItem.scale_filter -eq 'lanczos') 'Circular camera item uses lanczos scale filter'
    $encOut = [System.IO.File]::ReadAllText((Join-Path $obsProf 'streamEncoder.json'), $utf8NoBom) | ConvertFrom-Json
    Assert ($encOut.bitrate -ge 20000 -and $encOut.bitrate -le 51000) "YouTube 1440p60 bitrate tuned ($($encOut.bitrate) kbps)"
    Assert ((Get-IniValue -Path (Join-Path $obsProf 'basic.ini') -Section 'Audio' -Key 'SampleRate') -eq '48000') 'Audio sample rate forced to 48000 Hz'
    Assert ((Get-IniValue -Path (Join-Path $obsProf 'basic.ini') -Section 'Output' -Key 'IPFamily') -eq 'IPv4') 'IPFamily forced to IPv4'
    Assert ((Get-IniValue -Path (Join-Path $obsProf 'basic.ini') -Section 'Output' -Key 'NewSocketLoopEnable') -eq 'true') 'NewSocketLoopEnable turned on'
    Assert ((Get-IniValue -Path (Join-Path $obsProf 'basic.ini') -Section 'Output' -Key 'DynamicBitrate') -eq 'true') 'DynamicBitrate turned on'

    # Idempotent second run + TacticalChamfer mask/border + Twitch cap check.
    [System.IO.File]::WriteAllText((Join-Path $obsProf 'service.json'), '{"type":"rtmp_common","settings":{"service":"Twitch"}}', $utf8NoBom)
    & $obsScript -ObsConfigDir $obsCfg -UploadMbps 300 -Theme Neon -BorderStyle TacticalChamfer -SkipPluginInstall -AllowRunningObs -Silent *>$null
    $twitchEnc = [System.IO.File]::ReadAllText((Join-Path $obsProf 'streamEncoder.json'), $utf8NoBom) | ConvertFrom-Json
    Assert ($twitchEnc.bitrate -le 8000) "Twitch stream bitrate stays safely capped ($($twitchEnc.bitrate) kbps)"
    $chamferMask = [System.Drawing.Bitmap]::FromFile((Join-Path $obsCfg 'ModernHUD\CircularMask-2560x1440.png'))
    try {
        # Top-left corner of S=1152 bounding box is cut off (black) in TacticalChamfer vs filled in GlassCard.
        Assert ($chamferMask.GetPixel(706, 146).R -eq 0) 'TacticalChamfer mask cuts 45-deg corners'
    } finally { $chamferMask.Dispose() }

    # Custom PNG overlay drop-in support (temp file in obs\borders, cleaned up in finally).
    $customTestPng = Join-Path $repo 'obs\borders\_test_custom_frame.png'
    $bmpCustom = New-Object System.Drawing.Bitmap(400, 400, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {
        $gCustom = [System.Drawing.Graphics]::FromImage($bmpCustom)
        try {
            $gCustom.Clear([System.Drawing.Color]::Transparent)
            $pCustom = New-Object System.Drawing.Pen([System.Drawing.Color]::Cyan, 12)
            try { $gCustom.DrawEllipse($pCustom, 20, 20, 360, 360) } finally { $pCustom.Dispose() }
        } finally { $gCustom.Dispose() }
        $bmpCustom.Save($customTestPng, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally { $bmpCustom.Dispose() }
    try {
        & $obsScript -ObsConfigDir $obsCfg -UploadMbps 300 -BorderStyle '_test_custom_frame.png' -SkipPluginInstall -AllowRunningObs -Silent *>$null
        Assert (Test-Path -LiteralPath (Join-Path $obsCfg 'ModernHUD\WebcamBorder-2560x1440.png')) 'Custom PNG border in obs\borders\ applies cleanly'
    } finally {
        Remove-Item -LiteralPath $customTestPng -Force -ErrorAction SilentlyContinue
    }

    # -Remove restores original state cleanly.
    & $obsScript -ObsConfigDir $obsCfg -Remove -AllowRunningObs -Silent *>$null
    $revertedColl = [System.IO.File]::ReadAllText((Join-Path $obsScenes 'Main.json'), $utf8NoBom) | ConvertFrom-Json
    Assert (-not $revertedColl.AuxAudioDevice1.PSObject.Properties['filters']) '-Remove strips ModernHUD mic filters'
    $revertedCam = $revertedColl.sources | Where-Object { $_.name -eq 'Webcam' } | Select-Object -First 1
    Assert (-not $revertedCam.PSObject.Properties['filters']) '-Remove strips ModernHUD Source Record filter'
    Assert (-not (Test-Path -LiteralPath (Join-Path $obsCfg 'ModernHUD\WebcamBorder-2560x1440.png'))) '-Remove deletes generated border PNG'
    Assert ((Get-IniValue -Path (Join-Path $obsProf 'basic.ini') -Section 'Audio' -Key 'SampleRate') -eq '44100') '-Remove restores original basic.ini SampleRate'
    Assert ((Get-IniValue -Path (Join-Path $obsProf 'basic.ini') -Section 'Output' -Key 'IPFamily') -eq 'IPv4+IPv6') '-Remove restores original IPFamily'
}
finally {
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Host ''
if ($script:failed.Count -eq 0) {
    Write-Host "All $($script:passed) checks passed." -ForegroundColor Green
    exit 0
}
Write-Host "$($script:failed.Count) of $($script:passed + $script:failed.Count) checks failed:" -ForegroundColor Red
$script:failed | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
exit 1
