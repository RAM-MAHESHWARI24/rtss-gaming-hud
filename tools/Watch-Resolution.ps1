#Requires -Version 5.1
<#
.SYNOPSIS
    Background watcher that adjusts the Modern HUD scale to match the
    running game's resolution (720p, 1080p, 1200p, 1440p, 2160p).

.DESCRIPTION
    When AutoScale = $true in config\hud.config.psd1, build.ps1 generates
    pre-scaled page files under ModernHUD\tiers\<tier>\. This watcher polls
    the active game window (using RTSSSharedMemoryV2 to identify hooked games,
    plus physical monitor and client-area dimensions) and copies the matching
    tier's page files into ModernHUD\. RTSS OverlayEditor re-reads <F=...>
    page files on every refresh cycle, so the HUD resizes live without
    restarting RTSS or losing your active style.

    install.ps1 registers this script as a hidden logon task and starts it
    automatically. uninstall.ps1 stops and removes it.

.PARAMETER PageDir
    Folder containing the active ModernHUD page files and the "tiers"
    subfolder. Defaults to the folder this script lives in.

.PARAMETER PollMs
    How often to check while RTSS is running, in milliseconds. Default: 1500.

.PARAMETER Once
    Detect and apply once, then exit. Useful for testing or manual refresh.

.PARAMETER TestHeight
    Pretend the detected resolution height is this many pixels (used by tests
    and manual verification). 0 = detect from the live system.

.PARAMETER LogPath
    Optional log file path for troubleshooting.

.PARAMETER Stop
    Signal any running Watch-Resolution.ps1 instance to exit cleanly.
#>
[CmdletBinding()]
param(
    [string]$PageDir = '',
    [int]$PollMs = 1500,
    [switch]$Once,
    [int]$TestHeight = 0,
    [string]$LogPath = '',
    [switch]$Stop
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$StopEventName = 'Local\ModernHUD_ResolutionWatcher_Stop'
$MutexName     = 'Local\ModernHUD_ResolutionWatcher'

if ($Stop) {
    try {
        $ev = [System.Threading.EventWaitHandle]::OpenExisting($StopEventName)
        [void]$ev.Set()
        $ev.Dispose()
    } catch {
        # Not running.
    }
    exit 0
}

if (-not $PageDir) { $PageDir = $PSScriptRoot }
$TiersDir = Join-Path $PageDir 'tiers'
if (-not (Test-Path -LiteralPath $TiersDir)) {
    throw "AutoScale tiers folder not found: $TiersDir"
}

$Tiers = @(
    [pscustomobject]@{ Name = '720p';  MinHeight = 0 }
    [pscustomobject]@{ Name = '1080p'; MinHeight = 900 }
    [pscustomobject]@{ Name = '1200p'; MinHeight = 1200 }
    [pscustomobject]@{ Name = '1440p'; MinHeight = 1440 }
    [pscustomobject]@{ Name = '2160p'; MinHeight = 2160 }
)

function Write-WatchLog([string]$Message) {
    if (-not $LogPath) { return }
    try {
        $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
        [System.IO.File]::AppendAllText($LogPath, $line + "`r`n")
    } catch { }
}

function Resolve-TierName([int]$Height) {
    $chosen = $Tiers[0].Name
    foreach ($t in $Tiers) {
        if ($Height -ge $t.MinHeight) {
            if (Test-Path -LiteralPath (Join-Path $TiersDir $t.Name)) {
                $chosen = $t.Name
            }
        }
    }
    return $chosen
}

function Get-ActiveTierName {
    $marker = Join-Path $TiersDir 'active-tier.txt'
    if (Test-Path -LiteralPath $marker) {
        try { return ([System.IO.File]::ReadAllText($marker)).Trim() } catch { }
    }
    return ''
}

function Set-ActiveTier([string]$TierName) {
    $srcDir = Join-Path $TiersDir $TierName
    if (-not (Test-Path -LiteralPath $srcDir)) { return $false }
    $files = Get-ChildItem -LiteralPath $srcDir -Filter '*.txt' -File
    foreach ($f in $files) {
        $dst = Join-Path $PageDir $f.Name
        # Retry briefly in case RTSS is mid-read on this file.
        for ($try = 0; $try -lt 4; $try++) {
            try {
                [System.IO.File]::Copy($f.FullName, $dst, $true)
                break
            } catch {
                Start-Sleep -Milliseconds 30
            }
        }
    }
    try {
        [System.IO.File]::WriteAllText((Join-Path $TiersDir 'active-tier.txt'), $TierName + "`r`n")
    } catch { }
    Write-WatchLog "Switched HUD scale tier to $TierName ($($files.Count) page files)"
    return $true
}

# Only load Win32/RTSS native helpers when live detection is needed.
if ($TestHeight -le 0) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO.MemoryMappedFiles;
using System.Runtime.InteropServices;

public static class HudResProbe
{
    private const uint MONITOR_DEFAULTTONEAREST = 2;
    private const int  ENUM_CURRENT_SETTINGS  = -1;
    private const uint RTSS_SIGNATURE         = 0x52545353; // 'RTSS'

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    public struct MONITORINFOEX
    {
        public int cbSize;
        public RECT rcMonitor;
        public RECT rcWork;
        public uint dwFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string szDevice;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    public struct DEVMODE
    {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string dmDeviceName;
        public short dmSpecVersion;
        public short dmDriverVersion;
        public short dmSize;
        public short dmDriverExtra;
        public int dmFields;
        public int dmPositionX;
        public int dmPositionY;
        public int dmDisplayOrientation;
        public int dmDisplayFixedOutput;
        public short dmColor;
        public short dmDuplex;
        public short dmYResolution;
        public short dmTTOption;
        public short dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel;
        public int dmPelsWidth;
        public int dmPelsHeight;
        public int dmDisplayFlags;
        public int dmDisplayFrequency;
        public int dmICMMethod;
        public int dmICMIntent;
        public int dmMediaType;
        public int dmDitherType;
        public int dmReserved1;
        public int dmReserved2;
        public int dmPanningWidth;
        public int dmPanningHeight;
    }

    [DllImport("user32.dll")]
    private static extern bool SetProcessDpiAwarenessContext(IntPtr dpiContext);

    [DllImport("user32.dll")]
    private static extern bool SetProcessDPIAware();

    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);

    [DllImport("user32.dll")]
    private static extern bool IsIconic(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool GetClientRect(IntPtr hWnd, out RECT lpRect);

    [DllImport("user32.dll")]
    private static extern IntPtr MonitorFromWindow(IntPtr hwnd, uint dwFlags);

    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    private static extern bool GetMonitorInfo(IntPtr hMonitor, ref MONITORINFOEX lpmi);

    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    private static extern bool EnumDisplaySettings(string lpszDeviceName, int iModeNum, ref DEVMODE lpDevMode);

    public static void EnableDpiAwareness()
    {
        try
        {
            // DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = -4
            if (SetProcessDpiAwarenessContext(new IntPtr(-4))) return;
        }
        catch { }
        try { SetProcessDPIAware(); } catch { }
    }

    public static HashSet<uint> GetHookedPids()
    {
        var pids = new HashSet<uint>();
        try
        {
            using (var mmf = MemoryMappedFile.OpenExisting("RTSSSharedMemoryV2", MemoryMappedFileRights.Read))
            using (var acc = mmf.CreateViewAccessor(0, 0, MemoryMappedFileAccess.Read))
            {
                uint sig = acc.ReadUInt32(0);
                if (sig != RTSS_SIGNATURE) return pids;
                uint appEntrySize = acc.ReadUInt32(8);
                uint appArrOffset = acc.ReadUInt32(12);
                uint appArrSize   = acc.ReadUInt32(16);
                if (appEntrySize < 4 || appArrSize == 0 || appArrSize > 512) return pids;
                long cap = acc.Capacity;
                for (uint i = 0; i < appArrSize; i++)
                {
                    long off = (long)appArrOffset + (long)i * (long)appEntrySize;
                    if (off + 4 > cap) break;
                    uint pid = acc.ReadUInt32(off);
                    if (pid != 0) pids.Add(pid);
                }
            }
        }
        catch { }
        return pids;
    }

    public static int GetActiveHeight()
    {
        IntPtr hWnd = GetForegroundWindow();
        if (hWnd == IntPtr.Zero) return 0;
        if (IsIconic(hWnd)) return -1; // minimized: keep current tier

        uint pid = 0;
        GetWindowThreadProcessId(hWnd, out pid);

        int monitorH = 0;
        IntPtr hMon = MonitorFromWindow(hWnd, MONITOR_DEFAULTTONEAREST);
        if (hMon != IntPtr.Zero)
        {
            var mi = new MONITORINFOEX();
            mi.cbSize = Marshal.SizeOf(typeof(MONITORINFOEX));
            if (GetMonitorInfo(hMon, ref mi))
            {
                var dm = new DEVMODE();
                dm.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
                if (EnumDisplaySettings(mi.szDevice, ENUM_CURRENT_SETTINGS, ref dm) && dm.dmPelsHeight > 0)
                {
                    monitorH = dm.dmPelsHeight;
                }
                else
                {
                    monitorH = mi.rcMonitor.Bottom - mi.rcMonitor.Top;
                }
            }
        }

        int clientH = 0;
        RECT rc;
        if (GetClientRect(hWnd, out rc))
        {
            clientH = rc.Bottom - rc.Top;
        }

        // If the foreground window is hooked by RTSS (a running game), prefer
        // its client height when windowed (smaller than monitor) and monitor
        // height when exclusive/borderless fullscreen.
        var hooked = GetHookedPids();
        bool isHooked = (pid != 0 && hooked.Contains(pid));
        if (isHooked)
        {
            if (clientH >= 360 && (monitorH <= 0 || clientH < monitorH)) return clientH;
            if (monitorH > 0) return monitorH;
            return clientH;
        }

        // Not a hooked game (or shared memory unavailable): follow the active
        // monitor's physical resolution (handles exclusive fullscreen mode
        // switches even if RTSSSharedMemoryV2 is not readable).
        if (monitorH > 0) return monitorH;
        if (clientH >= 360) return clientH;
        return 0;
    }
}
'@
    [HudResProbe]::EnableDpiAwareness()
}

if ($Once) {
    $h = if ($TestHeight -gt 0) { $TestHeight } else { [HudResProbe]::GetActiveHeight() }
    if ($h -le 0) { exit 0 }
    $target = Resolve-TierName $h
    $current = Get-ActiveTierName
    if ($target -ne $current) { [void](Set-ActiveTier $target) }
    exit 0
}

# Single-instance guard for background mode.
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, $MutexName, [ref]$createdNew)
if (-not $createdNew) {
    $mutex.Dispose()
    exit 0
}

$stopEvent = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::ManualReset, $StopEventName)
$stopEvent.Reset() | Out-Null

try {
    $currentTier = Get-ActiveTierName
    $pendingTier = ''
    $pendingHits = 0
    Write-WatchLog "Watcher started (PageDir=$PageDir, initial=$currentTier)"

    while ($true) {
        $rtssRunning = @(Get-Process -Name 'RTSS' -ErrorAction SilentlyContinue).Count -gt 0
        $waitMs = if ($rtssRunning) { $PollMs } else { 5000 }

        if ($rtssRunning) {
            $h = [HudResProbe]::GetActiveHeight()
            if ($h -gt 0) {
                $desired = Resolve-TierName $h
                if ($desired -ne $currentTier) {
                    if ($desired -eq $pendingTier) {
                        $pendingHits++
                    } else {
                        $pendingTier = $desired
                        $pendingHits = 1
                    }
                    # Require 2 consecutive readings (~3s) before swapping to
                    # avoid thrashing during loading screens / mode switches.
                    if ($pendingHits -ge 2) {
                        if (Set-ActiveTier $desired) {
                            $currentTier = $desired
                        }
                        $pendingTier = ''
                        $pendingHits = 0
                    }
                } else {
                    $pendingTier = ''
                    $pendingHits = 0
                }
            }
        }

        if ($stopEvent.WaitOne($waitMs)) {
            Write-WatchLog 'Watcher received stop signal; exiting.'
            break
        }
    }
}
finally {
    $stopEvent.Dispose()
    try { $mutex.ReleaseMutex() } catch { }
    $mutex.Dispose()
}
