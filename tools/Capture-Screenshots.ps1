#Requires -Version 5.1
<#
.SYNOPSIS
    Tests every hotkey of the installed HUD and saves a screenshot of every
    style, for the README.

.DESCRIPTION
    Needs RTSS running with the Modern HUD installed (run install.bat first).

    1. Opens RTSS's Desktop Overlay Host full screen with a plain background.
       This is a small 3D window that ships with RTSS; RTSS draws the HUD on
       it exactly as in a game. Nothing from your desktop is captured.
    2. Clicks it, so the simulated key presses go to it and not to another
       program.
    3. Presses Favourite 1, then Next style through the whole Cycle,
       Favourite 2, Favourite 3, Hide/Show twice and Limiter twice. After
       each press it captures the screen and checks what changed: the HUD
       must appear in the corner its style is anchored to, Next must return
       to the start after a full cycle, Hide must remove the HUD, and so on.
    4. Saves one cropped PNG per style to docs\screenshots.
    5. Closes the overlay host and restores its settings.

    Do not touch the mouse or keyboard while it runs (about a minute).

.PARAMETER OutputDir
    Where to save the PNG files. Default: docs\screenshots.

.PARAMETER FullFramesDir
    Optional folder for the uncropped captures (for checking the tool).

.PARAMETER Background
    Background colour as RRGGBB. Mid tones show both the see-through text
    and the dark glass panels. Default: 344254 (slate).

.PARAMETER HookTimeout
    Seconds to wait for RTSS to start drawing on the overlay host. RTSS
    waits 15 seconds before it hooks the host by default.

.PARAMETER RtssPath
    RTSS installation folder. Normally detected automatically.

    The overlay host runs as Administrator (with UIAccess), so this script
    asks for Administrator rights too: otherwise Windows would block its
    clicks and key presses to the host, and it could not close the host.

.PARAMETER Install
    Run install.ps1 first (silently, in the same Administrator session), so
    a changed style can be rebuilt, installed and photographed with a single
    permission prompt.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\Capture-Screenshots.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\Capture-Screenshots.ps1 -Install
#>
[CmdletBinding()]
param(
    [string]$OutputDir = '',
    [string]$FullFramesDir = '',
    [string]$Background = '344254',
    [int]$HookTimeout = 60,
    [string]$RtssPath = '',
    [switch]$Install,
    # Internal: set when the script relaunched itself as Administrator.
    [switch]$Elevated,
    [string]$LogPath = ''
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$repo = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $repo 'lib\ModernHud.psm1') -Force -DisableNameChecking
Add-Type -AssemblyName System.Drawing, System.Windows.Forms

if (-not $OutputDir) { $OutputDir = Join-Path $repo 'docs\screenshots' }
if ($Background -notmatch '^[0-9A-Fa-f]{6}$') { throw 'Background must be RRGGBB, e.g. 344254.' }

if (-not (Test-IsAdmin)) {
    # Run again as Administrator and show its log here when it finishes.
    $log = Join-Path ([IO.Path]::GetTempPath()) ('modernhud-capture-' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.log')
    $params = @{}
    foreach ($k in $PSBoundParameters.Keys) { $params[$k] = $PSBoundParameters[$k] }
    $params['OutputDir'] = (New-Item -ItemType Directory -Path $OutputDir -Force).FullName
    if ($FullFramesDir) { $params['FullFramesDir'] = (New-Item -ItemType Directory -Path $FullFramesDir -Force).FullName }
    $params['LogPath'] = $log
    Write-HudStep 'The overlay host runs as Administrator; Windows will ask for permission once.'
    $code = Invoke-HudElevated -ScriptPath $PSCommandPath -Parameters $params
    if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log | Write-Host; Remove-Item -LiteralPath $log -Force }
    exit $code
}
if ($LogPath) { Start-Transcript -LiteralPath $LogPath -Force | Out-Null }
# Errors before the overlay host starts: report them and stop.
trap { Write-HudFail $_.Exception.Message; if ($LogPath) { Stop-Transcript | Out-Null }; exit 1 }

#region ---------------------------------------------------------------- Native helpers
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

public static class HudShot
{
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
    [StructLayout(LayoutKind.Sequential)] struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT { public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Explicit)] struct INPUTUNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
    [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public INPUTUNION u; }

    [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint count, INPUT[] inputs, int size);
    [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint mapType);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);

    static uint Send(INPUT input) { return SendInput(1, new INPUT[] { input }, Marshal.SizeOf(typeof(INPUT))); }

    // Key down/up with both the virtual-key and the scan code: RTSS's hotkey
    // listener uses DirectInput, which works with scan codes.
    public static uint Key(ushort vk, bool up, bool extended)
    {
        INPUT i = new INPUT();
        i.type = 1;
        i.u.ki.wVk = vk;
        i.u.ki.wScan = (ushort)MapVirtualKey(vk, 0);
        i.u.ki.dwFlags = (up ? 2u : 0u) | (extended ? 1u : 0u);
        return Send(i);
    }

    public static uint Click()
    {
        INPUT down = new INPUT(); down.type = 0; down.u.mi.dwFlags = 0x0002;
        INPUT up = new INPUT(); up.type = 0; up.u.mi.dwFlags = 0x0004;
        return Send(down) + Send(up);
    }

    public static uint ForegroundProcessId()
    {
        uint pid;
        GetWindowThreadProcessId(GetForegroundWindow(), out pid);
        return pid;
    }

    public static Bitmap Capture(int width, int height)
    {
        Bitmap b = new Bitmap(width, height, PixelFormat.Format32bppArgb);
        using (Graphics g = Graphics.FromImage(b))
        {
            g.CopyFromScreen(0, 0, 0, 0, new Size(width, height), CopyPixelOperation.SourceCopy);
        }
        return b;
    }

    // Smallest rectangle holding every pixel that differs from the
    // background colour by more than the threshold. Empty if none does.
    public static Rectangle Changed(Bitmap b, Color bg, int threshold)
    {
        BitmapData d = b.LockBits(new Rectangle(0, 0, b.Width, b.Height), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        int minX = int.MaxValue, minY = int.MaxValue, maxX = -1, maxY = -1;
        byte[] row = new byte[d.Stride];
        for (int y = 0; y < b.Height; y++)
        {
            Marshal.Copy(new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), row, 0, d.Stride);
            for (int x = 0; x < b.Width; x++)
            {
                int o = x * 4;
                if (Math.Abs(row[o] - bg.B) > threshold || Math.Abs(row[o + 1] - bg.G) > threshold || Math.Abs(row[o + 2] - bg.R) > threshold)
                {
                    if (x < minX) minX = x;
                    if (x > maxX) maxX = x;
                    if (y < minY) minY = y;
                    if (y > maxY) maxY = y;
                }
            }
        }
        b.UnlockBits(d);
        if (maxX < 0) return Rectangle.Empty;
        return Rectangle.FromLTRB(minX, minY, maxX + 1, maxY + 1);
    }
}
'@
#endregion

#region ---------------------------------------------------------------- Helpers
$results = New-Object System.Collections.Generic.List[object]
function Add-Result([string]$Check, [bool]$Ok, [string]$Detail) {
    $results.Add([pscustomobject]@{ Check = $Check; Result = $(if ($Ok) { 'PASS' } else { 'FAIL' }); Detail = $Detail })
    if ($Ok) { Write-HudOk "$Check  $Detail" } else { Write-HudFail "$Check  $Detail" }
}

function Get-Overlap($a, $b) {
    # Intersection over union of two rectangles (1 = identical, 0 = apart).
    if ($a.IsEmpty -or $b.IsEmpty) { return 0 }
    $i = [System.Drawing.Rectangle]::Intersect($a, $b)
    if ($i.IsEmpty) { return 0 }
    $inter = [double]$i.Width * $i.Height
    return $inter / ([double]$a.Width * $a.Height + [double]$b.Width * $b.Height - $inter)
}

function Test-Anchor($Rect, [string]$Anchor) {
    # Is the changed area in the part of the screen the style is pinned to?
    if ($Rect.IsEmpty) { return $false }
    $cx = $Rect.X + $Rect.Width / 2.0
    $cy = $Rect.Y + $Rect.Height / 2.0
    $okX = switch -Wildcard ($Anchor) {
        '*Left'   { $Rect.Left -lt 0.1 * $script:W }
        '*Right'  { $Rect.Right -gt 0.9 * $script:W }
        default   { [Math]::Abs($cx - $script:W / 2.0) -lt 0.05 * $script:W }
    }
    $okY = switch -Wildcard ($Anchor) {
        'Top*'    { $Rect.Top -lt 0.1 * $script:H }
        'Bottom*' { $Rect.Bottom -gt 0.9 * $script:H }
        default   { [Math]::Abs($cy - $script:H / 2.0) -lt 0.1 * $script:H }
    }
    return ($okX -and $okY)
}

function Format-Rect($r) { if ($r.IsEmpty) { return '(nothing)' } return ('{0}x{1} at {2},{3}' -f $r.Width, $r.Height, $r.X, $r.Y) }

function Ensure-Foreground {
    # Key presses go to the foreground window; make sure that is the host,
    # not an editor or browser that would react to Ctrl+Shift+L and friends.
    if ([HudShot]::ForegroundProcessId() -eq $script:hostProc.Id) { return }
    [void][HudShot]::SetCursorPos([int]($script:W / 2), [int]($script:H / 2))
    Start-Sleep -Milliseconds 150
    [void][HudShot]::Click()
    Start-Sleep -Milliseconds 600
    if ([HudShot]::ForegroundProcessId() -ne $script:hostProc.Id) {
        throw 'Could not bring the overlay host to the front, so no keys were sent. Close other full-screen or always-on-top windows and try again.'
    }
}

function Send-Hotkey([string]$Name) {
    $code = $script:hotkeys[$Name]
    if ($code -eq '00000000') { throw "Hotkey $Name is set to None." }
    $value = [Convert]::ToUInt32($code, 16)
    $mods = ($value -shr 16) -band 0xFFFF
    $vk = [uint16]($value -band 0xFFFF)
    Ensure-Foreground
    $held = @()
    if ($mods -band 2) { $held += 0x11 }   # Ctrl
    if ($mods -band 1) { $held += 0x10 }   # Shift
    if ($mods -band 4) { $held += 0x12 }   # Alt
    foreach ($m in $held) { [void][HudShot]::Key([uint16]$m, $false, $false); Start-Sleep -Milliseconds 40 }
    Start-Sleep -Milliseconds 60
    [void][HudShot]::Key($vk, $false, [bool]($mods -band 8))
    Start-Sleep -Milliseconds 150
    [void][HudShot]::Key($vk, $true, [bool]($mods -band 8))
    Start-Sleep -Milliseconds 60
    [array]::Reverse($held)
    foreach ($m in $held) { [void][HudShot]::Key([uint16]$m, $true, $false); Start-Sleep -Milliseconds 40 }
    # The HUD refreshes every RefreshMs (500 by default); give it two cycles.
    Start-Sleep -Milliseconds 1400
}

function Get-Frame([string]$Label) {
    $bmp = [HudShot]::Capture($script:W, $script:H)
    $rect = [HudShot]::Changed($bmp, $script:bg, 16)
    if ($FullFramesDir) {
        New-Item -ItemType Directory -Path $FullFramesDir -Force | Out-Null
        $bmp.Save((Join-Path $FullFramesDir ("{0:D2}-{1}.png" -f $script:frameNo, $Label)), [System.Drawing.Imaging.ImageFormat]::Png)
    }
    $script:frameNo++
    return [pscustomobject]@{ Bitmap = $bmp; Rect = $rect }
}

function Save-Crop($Frame, [string]$Path) {
    $pad = 24
    $r = [System.Drawing.Rectangle]::FromLTRB(
        [Math]::Max(0, $Frame.Rect.Left - $pad), [Math]::Max(0, $Frame.Rect.Top - $pad),
        [Math]::Min($script:W, $Frame.Rect.Right + $pad), [Math]::Min($script:H, $Frame.Rect.Bottom + $pad))
    $crop = $Frame.Bitmap.Clone($r, $Frame.Bitmap.PixelFormat)
    $crop.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
    $crop.Dispose()
}
#endregion

#region ---------------------------------------------------------------- Setup
$rtss = Find-RtssPath -SuggestedPath $RtssPath -RepoRoot $repo
if (-not $rtss) { throw 'RTSS was not found.' }
if ($Install) {
    Write-HudStep 'Installing the current build first...'
    $global:LASTEXITCODE = 0
    & (Join-Path $repo 'scripts\install.ps1') -RtssPath $rtss -Silent
    if ($LASTEXITCODE -ne 0) { throw "install.ps1 failed (exit code $LASTEXITCODE)." }
    # RTSS has just restarted, which can take several seconds. Wait for it,
    # then give it a moment to load its plugins.
    $deadline = (Get-Date).AddSeconds(30)
    while (@(Get-RtssProcess).Count -eq 0 -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 500 }
    Start-Sleep -Seconds 5
}
if (@(Get-RtssProcess).Count -eq 0) { throw 'RTSS is not running. Start it (or run install.bat) first.' }
$layout = Get-IniValue -Path (Join-Path $rtss 'Plugins\Client\OverlayEditor.cfg') -Section 'Settings' -Key 'Layout'
if ($layout -notlike "$(Get-HudFilePrefix)-*") { throw "The Modern HUD is not the active overlay (Layout=$layout). Run install.bat first." }

$config = Import-HudConfig -RepoRoot $repo
$cycle = @($config.Cycle)
$favourites = @($config.Favourites)
$styleInfo = @{}
foreach ($f in Get-ChildItem -LiteralPath (Join-Path $repo 'styles') -Filter '*.psd1') {
    $s = Import-PowerShellDataFile -LiteralPath $f.FullName
    $anchor = 'TopLeft'; if ($s.ContainsKey('Anchor')) { $anchor = $s.Anchor }
    $styleInfo[$s.Id] = @{ Name = $s.Name; Anchor = $anchor; File = [IO.Path]::GetFileNameWithoutExtension($f.Name) }
}
$hotkeys = @{}
foreach ($k in 'Favourite1', 'Favourite2', 'Favourite3', 'NextStyle', 'HideShow', 'Limiter') {
    $text = 'None'; if ($config.Hotkeys.ContainsKey($k)) { $text = $config.Hotkeys[$k] }
    $hotkeys[$k] = ConvertTo-RtssHotkey -Combo $text
}

[void][HudShot]::SetProcessDPIAware()
$screen = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$script:W = $screen.Width
$script:H = $screen.Height
$script:bg = [System.Drawing.Color]::FromArgb([Convert]::ToInt32($Background.Substring(0, 2), 16), [Convert]::ToInt32($Background.Substring(2, 2), 16), [Convert]::ToInt32($Background.Substring(4, 2), 16))
$script:frameNo = 0
New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null

$hostExe = Join-Path $rtss 'DesktopOverlayHost.exe'
$hostCfg = Join-Path $rtss 'DesktopOverlayHost.cfg'
if (-not (Test-Path -LiteralPath $hostExe)) { throw 'DesktopOverlayHost.exe is missing from the RTSS folder (it ships with RTSS 7.3.4 and newer).' }
if (Get-Process -Name 'DesktopOverlayHost*' -ErrorAction SilentlyContinue) { throw 'The Desktop Overlay Host is already running. Close it first.' }
$cfgBackup = $null
if (Test-Path -LiteralPath $hostCfg) { $cfgBackup = [IO.File]::ReadAllBytes($hostCfg) }
$cursor = New-Object HudShot+POINT
[void][HudShot]::GetCursorPos([ref]$cursor)
$script:hostProc = $null
#endregion

try {
    # Full screen, opaque, always on top. BgndColor is a Windows COLORREF,
    # which stores the colour as BBGGRR. TimerPeriod is how often the host
    # draws a frame, in ms: its default of 33 (30 FPS) would show a red,
    # below-target framerate and a pinned frametime graph, so it draws
    # every 7 ms (about 144 FPS, or the RTSS framerate limit if lower),
    # like a game would.
    $colorRef = '00' + $Background.Substring(4, 2) + $Background.Substring(2, 2) + $Background.Substring(0, 2)
    Set-IniValues -Path $hostCfg -Section 'Settings' -Values ([ordered]@{
        WindowX = 0; WindowY = 0; WindowW = $W; WindowH = $H; Maximized = 0
        Transparent = 0; Topmost = 1; LockPos = 1; ColorKey = 0
        BgndColor = $colorRef.ToUpperInvariant(); Alpha = '000000FF'; SuspendInIdle = 0
        TimerPeriod = 7
    })

    Write-HudStep "Starting the overlay host ($W x $H). Please don't touch the mouse or keyboard for about a minute."
    $script:hostProc = Start-Process -FilePath $hostExe -WorkingDirectory $rtss -PassThru

    # Wait until the host is on screen before clicking it. The middle of the
    # screen is never covered by a style, so it shows the background colour
    # once the host is up. This also proves the screen capture can see it.
    $near = $false
    $deadline = (Get-Date).AddSeconds(15)
    while (-not $near -and (Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 500
        $probe = [HudShot]::Capture($W, $H)
        $mid = $probe.GetPixel([int]($W / 2), [int]($H / 2))
        $probe.Dispose()
        $near = ([Math]::Abs($mid.R - $bg.R) -le 4) -and ([Math]::Abs($mid.G - $bg.G) -le 4) -and ([Math]::Abs($mid.B - $bg.B) -le 4)
    }
    if (-not $near) { throw ("The screen capture does not show the overlay host (centre pixel is {0:X2}{1:X2}{2:X2}, expected {3})." -f $mid.R, $mid.G, $mid.B, $Background) }
    Ensure-Foreground

    Write-HudStep "Waiting for RTSS to draw on the overlay host (up to $HookTimeout s)..."
    $deadline = (Get-Date).AddSeconds($HookTimeout)
    $seen = $false
    while ((Get-Date) -lt $deadline) {
        $f = Get-Frame 'waiting'
        $f.Bitmap.Dispose()
        if (-not $f.Rect.IsEmpty) { $seen = $true; break }
        Start-Sleep -Seconds 1
    }
    if (-not $seen) { throw 'RTSS did not draw anything on the overlay host. Is the HUD switched on (Ctrl+Shift+5)?' }
    Start-Sleep -Seconds 3   # let the framerate statistics settle

    $rects = @{}
    $n = $cycle.Count

    # 1. Favourite 1, then Next through the whole cycle.
    $start = [Array]::IndexOf($cycle, $favourites[0])
    Send-Hotkey 'Favourite1'
    for ($step = 0; $step -le $n; $step++) {
        if ($step -gt 0) { Send-Hotkey 'NextStyle' }
        $id = $cycle[($start + $step) % $n]
        $info = $styleInfo[$id]
        $frame = Get-Frame $id
        if ($step -lt $n) {
            $how = $(if ($step -eq 0) { 'Favourite 1' } else { 'Next style' })
            Add-Result "$how -> $($info.Name)" (Test-Anchor $frame.Rect $info.Anchor) ("{0}, expected {1}" -f (Format-Rect $frame.Rect), $info.Anchor)
            if (-not $frame.Rect.IsEmpty) {
                Save-Crop $frame (Join-Path $OutputDir ($info.File + '.png'))
                $rects[$id] = $frame.Rect
            }
        } else {
            $ov = Get-Overlap $frame.Rect $rects[$id]
            Add-Result "Next style wraps back to $($info.Name)" ($ov -gt 0.6) ("overlap with first capture {0:P0}" -f $ov)
        }
        $frame.Bitmap.Dispose()
    }

    # 2. Favourites 2 and 3 jump straight to their style.
    for ($k = 2; $k -le [Math]::Min(3, $favourites.Count); $k++) {
        Send-Hotkey "Favourite$k"
        $id = $favourites[$k - 1]
        $frame = Get-Frame "fav$k"
        $ov = Get-Overlap $frame.Rect $rects[$id]
        Add-Result "Favourite $k -> $($styleInfo[$id].Name)" ($ov -gt 0.6) ("overlap with its cycle capture {0:P0}" -f $ov)
        $frame.Bitmap.Dispose()
    }

    # 3. Hide / show.
    Send-Hotkey 'HideShow'
    $frame = Get-Frame 'hidden'
    Add-Result 'Hide/Show hides the HUD' ($frame.Rect.IsEmpty) ("changed area: {0}" -f (Format-Rect $frame.Rect))
    $frame.Bitmap.Dispose()
    Send-Hotkey 'HideShow'
    $frame = Get-Frame 'shown'
    Add-Result 'Hide/Show shows it again' (-not $frame.Rect.IsEmpty) ("changed area: {0}" -f (Format-Rect $frame.Rect))
    $frame.Bitmap.Dispose()

    # 4. Limiter: pressed twice so it ends as it started. Its effect is not
    #    visible on the overlay host, so this only checks the HUD survives.
    Send-Hotkey 'Limiter'
    Send-Hotkey 'Limiter'
    $frame = Get-Frame 'limiter'
    Add-Result 'Limiter pressed twice (state unchanged)' (-not $frame.Rect.IsEmpty) 'HUD still visible'
    $frame.Bitmap.Dispose()

    # Leave the HUD on favourite 1.
    Send-Hotkey 'Favourite1'
}
catch {
    Add-Result 'Run' $false $_.Exception.Message
}
finally {
    if ($script:hostProc -and -not $script:hostProc.HasExited) { Stop-Process -Id $script:hostProc.Id -Force -ErrorAction SilentlyContinue }
    if ($null -ne $cfgBackup) { [IO.File]::WriteAllBytes($hostCfg, $cfgBackup) }
    [void][HudShot]::SetCursorPos($cursor.X, $cursor.Y)
}

Write-Host ''
$results | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
$failed = @($results | Where-Object { $_.Result -eq 'FAIL' }).Count
if ($failed) { Write-HudFail "$failed check(s) failed." } else { Write-HudOk "All $($results.Count) checks passed. Screenshots: $OutputDir" }
if ($LogPath) { Stop-Transcript | Out-Null }
if ($failed) { exit 1 }
exit 0
