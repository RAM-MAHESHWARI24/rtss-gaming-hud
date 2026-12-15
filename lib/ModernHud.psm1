#Requires -Version 5.1
<#
.SYNOPSIS
    Shared helper functions for the RTSS Modern HUD Suite.

.DESCRIPTION
    install.ps1, uninstall.ps1, switch-hud.ps1, build.ps1 and the tests all
    import this module, so every "how do we find RTSS / read an INI file /
    encode a hotkey" question has exactly one answer.

    You normally never need to edit this file. To change how the HUD looks,
    edit config\hud.config.psd1, styles\*.psd1 or themes\themes.psd1 instead.

    IMPORTANT FOR EDITORS: keep this file pure ASCII. Windows PowerShell 5.1
    reads .ps1/.psm1 files without a byte-order mark as ANSI, so characters
    like a check mark or a degree sign would turn into garbage. Where we need
    the degree sign we build it with [char]0xB0 instead.
#>

Set-StrictMode -Version 2.0

# RTSS reads every overlay (.ovl), page (.txt) and config (.cfg) file as
# Windows-1252 ("ANSI"). Writing UTF-8 instead breaks the degree sign.
$script:Cp1252 = [System.Text.Encoding]::GetEncoding(1252)

# Prefix of every file this suite deploys. Used to clean up and uninstall
# without touching anyone else's overlays.
$script:FilePrefix = 'ModernHUD'

#region ---------------------------------------------------------------- Console output

function Write-HudStep {
    <# .SYNOPSIS Prints a "[*] doing something" progress line. #>
    param([Parameter(Mandatory)][string]$Message)
    Write-Host "[*] $Message" -ForegroundColor Cyan
}

function Write-HudOk {
    <# .SYNOPSIS Prints a green "[OK] ..." success line. #>
    param([Parameter(Mandatory)][string]$Message)
    Write-Host "[OK] $Message" -ForegroundColor Green
}

function Write-HudWarn {
    <# .SYNOPSIS Prints a yellow "[!] ..." warning line. #>
    param([Parameter(Mandatory)][string]$Message)
    Write-Host "[!] $Message" -ForegroundColor Yellow
}

function Write-HudFail {
    <# .SYNOPSIS Prints a red "[X] ..." error line. #>
    param([Parameter(Mandatory)][string]$Message)
    Write-Host "[X] $Message" -ForegroundColor Red
}

#endregion

#region ---------------------------------------------------------------- Text files (Windows-1252)

function Get-HudFilePrefix {
    <# .SYNOPSIS Returns the file-name prefix ("ModernHUD") used for every deployed file. #>
    return $script:FilePrefix
}

function Read-AnsiLines {
    <#
    .SYNOPSIS
        Reads a text file as Windows-1252 and returns its lines.
    .PARAMETER Path
        File to read. Returns an empty array if the file does not exist.
    #>
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return @() }
    return , [System.IO.File]::ReadAllLines($Path, $script:Cp1252)
}

function Write-AnsiLines {
    <#
    .SYNOPSIS
        Writes lines to a file as Windows-1252, ending EVERY line with CRLF.
    .DESCRIPTION
        The trailing CRLF on the last line matters for HUD page files: RTSS
        counts lines with a C++ "read line until end of file" loop, and an
        unterminated empty last line would not be counted. That would put
        the page files out of step with each other.
    .PARAMETER Path
        Destination file. Parent folders are created if needed.
    .PARAMETER Lines
        The lines to write (without line endings).
    #>
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][string[]]$Lines
    )
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $text = ($Lines | ForEach-Object { $_ + "`r`n" }) -join ''
    $bytes = $script:Cp1252.GetBytes($text)
    [System.IO.File]::WriteAllBytes($Path, $bytes)
}

function Test-Cp1252Safe {
    <#
    .SYNOPSIS
        Returns $true if a string survives a round trip through Windows-1252.
    .DESCRIPTION
        Characters outside Windows-1252 (emoji, box-drawing lines...) are
        silently replaced with "?" on save. The build calls this so you get
        a clear error instead of a broken HUD.
    #>
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    $round = $script:Cp1252.GetString($script:Cp1252.GetBytes($Text))
    return ($round -ceq $Text)
}

#endregion

#region ---------------------------------------------------------------- INI files

function Get-IniValue {
    <#
    .SYNOPSIS
        Reads one value from an INI-style file (RTSS configs and profiles).
    .PARAMETER Path
        INI file. Returns $null if the file, section or key is missing.
    .PARAMETER Section
        Section name without brackets, e.g. 'Settings'.
    .PARAMETER Key
        Key name, e.g. 'Layout'. Matching is case-insensitive.
    .EXAMPLE
        Get-IniValue -Path "$rtss\Profiles\Global" -Section Framerate -Key Limit
    #>
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Section,
        [Parameter(Mandatory)][string]$Key
    )
    $current = $null
    foreach ($line in (Read-AnsiLines -Path $Path)) {
        if ($line -match '^\s*\[(.+?)\]\s*$') { $current = $Matches[1].Trim(); continue }
        if ($current -ne $null -and $current -ieq $Section -and $line -match '^\s*([^=;]+?)\s*=(.*)$') {
            if ($Matches[1].Trim() -ieq $Key) { return $Matches[2].Trim() }
        }
    }
    return $null
}

function Set-IniValues {
    <#
    .SYNOPSIS
        Sets keys inside one section of an INI file and keeps everything else.
    .DESCRIPTION
        This is a merge, not an overwrite. Lines you did not ask to change
        (other keys, other sections, comments, odd spacing) are preserved
        exactly. Existing keys keep their own "Key = " spacing style; only the
        value after "=" changes. Missing keys are appended to the end of the
        section. A missing section is appended to the end of the file.
    .PARAMETER Path
        INI file. Created if it does not exist.
    .PARAMETER Section
        Section name without brackets.
    .PARAMETER Values
        Ordered dictionary of Key -> Value to set.
    .EXAMPLE
        Set-IniValues -Path $cfg -Section Settings -Values ([ordered]@{ Layout = 'ModernHUD-Fav1.ovl' })
    #>
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Section,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Values
    )
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($l in (Read-AnsiLines -Path $Path)) { $lines.Add($l) }

    $pending = [ordered]@{}
    foreach ($k in $Values.Keys) { $pending[$k] = [string]$Values[$k] }

    $sectionStart = -1   # index of the [Section] header line
    $sectionEnd = -1     # index of the last non-blank line inside the section
    $current = $null

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s*\[(.+?)\]\s*$') {
            $current = $Matches[1].Trim()
            if ($current -ieq $Section -and $sectionStart -lt 0) { $sectionStart = $i; $sectionEnd = $i }
            continue
        }
        if ($current -ne $null -and $current -ieq $Section) {
            if ($line.Trim() -ne '') { $sectionEnd = $i }
            if ($line -match '^(\s*([^=;]+?)\s*=\s*)(.*)$') {
                $prefix = $Matches[1]; $name = $Matches[2].Trim()
                $hit = $null
                foreach ($k in $pending.Keys) { if ($k -ieq $name) { $hit = $k; break } }
                if ($hit) {
                    $lines[$i] = $prefix + $pending[$hit]
                    $pending.Remove($hit)
                }
            }
        }
    }

    if ($pending.Count -gt 0) {
        $newLines = @()
        foreach ($k in $pending.Keys) { $newLines += "$k=$($pending[$k])" }
        if ($sectionStart -lt 0) {
            if ($lines.Count -gt 0 -and $lines[$lines.Count - 1].Trim() -ne '') { $lines.Add('') }
            $lines.Add("[$Section]")
            foreach ($n in $newLines) { $lines.Add($n) }
        } else {
            $lines.InsertRange($sectionEnd + 1, [string[]]$newLines)
        }
    }

    Write-AnsiLines -Path $Path -Lines $lines.ToArray()
}

function Remove-IniValues {
    <#
    .SYNOPSIS
        Deletes keys from one section of an INI file and keeps everything else.
    .DESCRIPTION
        Used by uninstall.ps1 for settings that did not exist before the HUD
        was installed, so RTSS falls back to its own default again.
    .PARAMETER Path
        INI file. Nothing happens if it does not exist.
    .PARAMETER Section
        Section name without brackets.
    .PARAMETER Keys
        Key names to delete (case-insensitive).
    #>
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Section,
        [Parameter(Mandatory)][string[]]$Keys
    )
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $kept = New-Object System.Collections.Generic.List[string]
    $current = $null
    foreach ($line in (Read-AnsiLines -Path $Path)) {
        if ($line -match '^\s*\[(.+?)\]\s*$') { $current = $Matches[1].Trim(); $kept.Add($line); continue }
        if ($current -ne $null -and $current -ieq $Section -and $line -match '^\s*([^=;]+?)\s*=') {
            $name = $Matches[1].Trim()
            if ($Keys | Where-Object { $_ -ieq $name }) { continue }
        }
        $kept.Add($line)
    }
    Write-AnsiLines -Path $Path -Lines $kept.ToArray()
}

function Get-IniSection {
    <#
    .SYNOPSIS
        Returns all Key=Value pairs of one section as an ordered dictionary.
    #>
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Section
    )
    $result = [ordered]@{}
    $current = $null
    foreach ($line in (Read-AnsiLines -Path $Path)) {
        if ($line -match '^\s*\[(.+?)\]\s*$') { $current = $Matches[1].Trim(); continue }
        if ($current -ne $null -and $current -ieq $Section -and $line -match '^\s*([^=;]+?)\s*=(.*)$') {
            $result[$Matches[1].Trim()] = $Matches[2].Trim()
        }
    }
    return $result
}

#endregion

#region ---------------------------------------------------------------- Hotkeys

# Windows virtual-key codes for the keys you can name in config\hud.config.psd1.
# Letters A-Z, digits 0-9 and F1-F24 are generated in code below.
$script:NamedKeys = @{
    'SPACE' = 0x20; 'PAGEUP' = 0x21; 'PGUP' = 0x21; 'PAGEDOWN' = 0x22; 'PGDN' = 0x22
    'END' = 0x23; 'HOME' = 0x24; 'LEFT' = 0x25; 'UP' = 0x26; 'RIGHT' = 0x27; 'DOWN' = 0x28
    'INSERT' = 0x2D; 'INS' = 0x2D; 'DELETE' = 0x2E; 'DEL' = 0x2E
    'NUM0' = 0x60; 'NUM1' = 0x61; 'NUM2' = 0x62; 'NUM3' = 0x63; 'NUM4' = 0x64
    'NUM5' = 0x65; 'NUM6' = 0x66; 'NUM7' = 0x67; 'NUM8' = 0x68; 'NUM9' = 0x69
    'NUMMULTIPLY' = 0x6A; 'NUMPLUS' = 0x6B; 'NUMMINUS' = 0x6D; 'NUMDECIMAL' = 0x6E; 'NUMDIVIDE' = 0x6F
    'SCROLLLOCK' = 0x91; 'PAUSE' = 0x13
    ';' = 0xBA; 'SEMICOLON' = 0xBA; '=' = 0xBB; 'EQUALS' = 0xBB; ',' = 0xBC; 'COMMA' = 0xBC
    '-' = 0xBD; 'MINUS' = 0xBD; '.' = 0xBE; 'PERIOD' = 0xBE; '/' = 0xBF; 'SLASH' = 0xBF
    '`' = 0xC0; 'BACKTICK' = 0xC0; '[' = 0xDB; 'LBRACKET' = 0xDB; '\' = 0xDC; 'BACKSLASH' = 0xDC
    ']' = 0xDD; 'RBRACKET' = 0xDD; "'" = 0xDE; 'QUOTE' = 0xDE
}

# Keys Windows reports as "extended" (E0 prefix). RTSS's hotkey listener adds
# an extra 0x8 flag to the modifier bits for these, so the stored code must
# carry it too or the hotkey never matches.
$script:ExtendedKeys = @(0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x2D, 0x2E, 0x6F)

function ConvertTo-RtssHotkey {
    <#
    .SYNOPSIS
        Converts readable text like 'Ctrl+Shift+1' into the 8-digit hex code
        RTSS stores in HotkeyHandler.cfg.
    .DESCRIPTION
        RTSS hotkey codes are 0xMMMMVVVV:
          MMMM = modifier bits   Shift = 1, Ctrl = 2, Alt = 4, Extended key = 8
          VVVV = Windows virtual-key code of the main key
        Examples: Ctrl+Shift+1 -> 00030031, Ctrl+Shift+L -> 0003004C.
        An empty string or 'None' returns 00000000 (hotkey disabled).
    .PARAMETER Combo
        Modifiers and one key joined with '+'. Modifiers: Ctrl, Shift, Alt.
        Keys: A-Z, 0-9, F1-F24, Num0-Num9, Home, End, PageUp, PageDown,
        Insert, Delete, Left, Right, Up, Down, and , . / ; ' [ ] \ - = `
    .EXAMPLE
        ConvertTo-RtssHotkey 'Ctrl+Shift+5'   # -> 00030035
    #>
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Combo)

    $text = $Combo.Trim()
    if ($text -eq '' -or $text -ieq 'none') { return '00000000' }

    # Split on '+' but allow the '+' key itself to be written as 'Plus'.
    $parts = $text -split '\s*\+\s*' | Where-Object { $_ -ne '' }
    if (-not $parts) { throw "Hotkey '$Combo' is empty." }

    $mods = 0
    $vk = $null
    foreach ($p in $parts) {
        $u = $p.ToUpperInvariant()
        switch -regex ($u) {
            '^(CTRL|CONTROL)$' { $mods = $mods -bor 2; continue }
            '^SHIFT$'          { $mods = $mods -bor 1; continue }
            '^ALT$'            { $mods = $mods -bor 4; continue }
            default {
                if ($null -ne $vk) { throw "Hotkey '$Combo' has more than one main key ('$p'). Use one key plus Ctrl/Shift/Alt." }
                if ($u -match '^[A-Z]$' -or $u -match '^[0-9]$') { $vk = [int][char]$u }
                elseif ($u -match '^F([1-9]|1[0-9]|2[0-4])$') { $vk = 0x6F + [int]$Matches[1] }
                elseif ($u -eq 'PLUS') { $vk = 0xBB }
                elseif ($script:NamedKeys.ContainsKey($u)) { $vk = $script:NamedKeys[$u] }
                else { throw "Hotkey '$Combo': unknown key '$p'. See the Hotkeys section of config\hud.config.psd1 for the key names you can use." }
            }
        }
    }
    if ($null -eq $vk) { throw "Hotkey '$Combo' has modifiers but no main key." }
    if ($mods -eq 0) { throw "Hotkey '$Combo' needs at least one of Ctrl, Shift or Alt, otherwise it would fire while you type or play." }
    if ($script:ExtendedKeys -contains $vk) { $mods = $mods -bor 8 }

    return ('{0:X4}{1:X4}' -f $mods, $vk)
}

function ConvertFrom-RtssHotkey {
    <#
    .SYNOPSIS
        Turns an RTSS hex hotkey code back into readable text (for messages).
    .EXAMPLE
        ConvertFrom-RtssHotkey '00030031'   # -> Ctrl+Shift+1
    #>
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Hex)
    if ([string]::IsNullOrWhiteSpace($Hex)) { return 'None' }
    $value = [Convert]::ToUInt32($Hex.Trim(), 16)
    if ($value -eq 0) { return 'None' }
    $mods = ($value -shr 16) -band 0xFFFF
    $vk = $value -band 0xFFFF
    $names = @()
    if ($mods -band 2) { $names += 'Ctrl' }
    if ($mods -band 1) { $names += 'Shift' }
    if ($mods -band 4) { $names += 'Alt' }
    $keyName = $null
    if (($vk -ge 0x30 -and $vk -le 0x39) -or ($vk -ge 0x41 -and $vk -le 0x5A)) { $keyName = [string][char]$vk }
    elseif ($vk -ge 0x70 -and $vk -le 0x87) { $keyName = 'F' + ($vk - 0x6F) }
    else {
        foreach ($k in $script:NamedKeys.Keys) {
            if ($script:NamedKeys[$k] -eq $vk -and $k.Length -gt 1) { $keyName = $k; break }
        }
        if (-not $keyName) { $keyName = ('VK{0:X2}' -f $vk) }
    }
    $names += $keyName
    return ($names -join '+')
}

#endregion

#region ---------------------------------------------------------------- RTSS location and process

function Test-RtssFolder {
    <# .SYNOPSIS Returns $true if the folder contains RTSS.exe. #>
    param([AllowEmptyString()][string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    return (Test-Path -LiteralPath (Join-Path $Path 'RTSS.exe'))
}

function Find-RtssPath {
    <#
    .SYNOPSIS
        Finds the RivaTuner Statistics Server installation folder.
    .DESCRIPTION
        Checks, in order:
          1. The path you passed in (-SuggestedPath)
          2. The registry key the RTSS installer writes:
             HKLM\SOFTWARE\WOW6432Node\Unwinder\RTSS  ->  InstallDir
          3. The RTSS uninstall entry (DisplayIcon / UninstallString)
          4. The parent folder of this repository (if you cloned it inside RTSS)
          5. Common install folders on drives C: to E:
        Returns $null if nothing is found.
    .PARAMETER SuggestedPath
        Optional folder to try first.
    .PARAMETER RepoRoot
        Folder of this repository, used for check 4.
    #>
    param([string]$SuggestedPath = '', [string]$RepoRoot = '')

    if (Test-RtssFolder $SuggestedPath) { return (Resolve-Path -LiteralPath $SuggestedPath).Path }

    foreach ($key in 'HKLM:\SOFTWARE\WOW6432Node\Unwinder\RTSS', 'HKLM:\SOFTWARE\Unwinder\RTSS', 'HKCU:\SOFTWARE\Unwinder\RTSS') {
        $props = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
        if ($props -and ($props.PSObject.Properties.Name -contains 'InstallDir') -and (Test-RtssFolder $props.InstallDir)) {
            return (Resolve-Path -LiteralPath $props.InstallDir).Path
        }
    }

    foreach ($key in 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\RTSS', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\RTSS') {
        $props = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
        if ($props -and ($props.PSObject.Properties.Name -contains 'UninstallString')) {
            $dir = Split-Path -Parent ($props.UninstallString.Trim('"'))
            if (Test-RtssFolder $dir) { return (Resolve-Path -LiteralPath $dir).Path }
        }
    }

    if ($RepoRoot) {
        $parent = Split-Path -Parent $RepoRoot
        if (Test-RtssFolder $parent) { return (Resolve-Path -LiteralPath $parent).Path }
    }

    foreach ($drive in 'C:', 'D:', 'E:') {
        foreach ($sub in 'Program Files (x86)\RivaTuner Statistics Server', 'Program Files\RivaTuner Statistics Server') {
            $dir = Join-Path $drive $sub
            if (Test-RtssFolder $dir) { return $dir }
        }
    }
    return $null
}

function Test-IsAdmin {
    <# .SYNOPSIS Returns $true if the current PowerShell runs as Administrator. #>
    $id = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object System.Security.Principal.WindowsPrincipal($id)).IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-FolderWritable {
    <#
    .SYNOPSIS
        Returns $true if we can create files in a folder.
    .DESCRIPTION
        RTSS is often installed under "Program Files (x86)", which needs
        Administrator rights to write to. We test by creating and deleting a
        small temporary file.
    #>
    param([Parameter(Mandatory)][string]$Path)
    $probe = Join-Path $Path ('.modernhud-write-test-' + [guid]::NewGuid().ToString('N'))
    try {
        [System.IO.File]::WriteAllText($probe, 'x')
        Remove-Item -LiteralPath $probe -Force
        return $true
    } catch {
        return $false
    }
}

function Get-RtssProcess {
    <# .SYNOPSIS Returns the running RTSS.exe process(es), if any. #>
    return @(Get-Process -Name 'RTSS' -ErrorAction SilentlyContinue)
}

function Stop-Rtss {
    <#
    .SYNOPSIS
        Closes RivaTuner Statistics Server and waits for it to exit.
    .DESCRIPTION
        RTSS plugins read their config files only when RTSS starts, and RTSS
        rewrites Profiles\Config when it exits. So we always stop RTSS before
        changing files and start it again afterwards.
        Returns $true if RTSS was running.
    #>
    $procs = @(Get-RtssProcess)
    if ($procs.Count -eq 0) { return $false }
    # RTSS normally lives in the system tray with no main window, so a polite
    # close request only helps when its window happens to be open.
    $asked = $false
    foreach ($p in $procs) {
        if ($p.MainWindowHandle -ne [IntPtr]::Zero) {
            try { $p.CloseMainWindow() | Out-Null; $asked = $true } catch { }
        }
    }
    if ($asked) {
        $deadline = (Get-Date).AddSeconds(4)
        while (@(Get-RtssProcess).Count -gt 0 -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 250 }
    }
    foreach ($p in (Get-RtssProcess)) {
        try { Stop-Process -Id $p.Id -Force -ErrorAction Stop }
        catch { throw "Could not close RTSS (it runs as Administrator). Close it from the system tray, or run this script as Administrator, then try again." }
    }
    $deadline = (Get-Date).AddSeconds(5)
    while (@(Get-RtssProcess).Count -gt 0 -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 200 }
    Start-Sleep -Milliseconds 300
    return $true
}

function Start-Rtss {
    <#
    .SYNOPSIS
        Starts RTSS.exe from the given installation folder.
    .DESCRIPTION
        RTSS always asks for Administrator rights. From an elevated script it
        starts directly; otherwise Windows shows its usual permission prompt.
    #>
    param([Parameter(Mandatory)][string]$RtssPath)
    Start-Process -FilePath (Join-Path $RtssPath 'RTSS.exe') -WorkingDirectory $RtssPath | Out-Null
}

function Invoke-HudElevated {
    <#
    .SYNOPSIS
        Runs a script again as Administrator, with the same parameters, and
        returns its exit code.
    .DESCRIPTION
        RTSS runs as Administrator, so only an Administrator can close and
        restart it, and RTSS is often installed in a folder only an
        Administrator can write to. Windows shows its permission prompt; the
        script then runs in a new window, which stays open at the end so you
        can read the result.
    .PARAMETER ScriptPath
        The .ps1 file to run.
    .PARAMETER Parameters
        The original script's $PSBoundParameters.
    #>
    param(
        [Parameter(Mandatory)][string]$ScriptPath,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Parameters
    )
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $ScriptPath))
    foreach ($k in $Parameters.Keys) {
        $v = $Parameters[$k]
        if ($v -is [System.Management.Automation.SwitchParameter]) {
            if ($v.IsPresent) { $argList += "-$k" }
        } elseif ($v -is [array]) {
            $argList += "-$k"; $argList += ('"{0}"' -f ($v -join ','))
        } else {
            # A trailing backslash would escape the closing quote; double it.
            $s = ([string]$v).Replace('"', '')
            if ($s.EndsWith('\')) { $s += '\' }
            $argList += "-$k"; $argList += ('"{0}"' -f $s)
        }
    }
    $argList += '-Elevated'
    try {
        # Not "Start-Process -Wait": that also waits for every program the
        # script starts, and the script starts RTSS, which keeps running.
        $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -Verb RunAs -PassThru
    } catch {
        throw 'Administrator permission was not given. It is needed to close and restart RTSS (which runs as Administrator) and to write into its folder.'
    }
    $null = $p.Handle   # keep the process handle so ExitCode is readable afterwards
    $p.WaitForExit()
    return $p.ExitCode
}

#endregion

#region ---------------------------------------------------------------- Config loading

function Merge-HudHashtable {
    <#
    .SYNOPSIS
        Deep-merges two hashtables; values in -Override win.
    .DESCRIPTION
        Nested hashtables are merged key by key, so a local override file
        only has to contain the settings you actually changed.
    #>
    param(
        [Parameter(Mandatory)][hashtable]$Base,
        [Parameter(Mandatory)][hashtable]$Override
    )
    $result = @{}
    foreach ($k in $Base.Keys) { $result[$k] = $Base[$k] }
    foreach ($k in $Override.Keys) {
        if ($result.ContainsKey($k) -and $result[$k] -is [hashtable] -and $Override[$k] -is [hashtable]) {
            $result[$k] = Merge-HudHashtable -Base $result[$k] -Override $Override[$k]
        } else {
            $result[$k] = $Override[$k]
        }
    }
    return $result
}

function Import-HudConfig {
    <#
    .SYNOPSIS
        Loads config\hud.config.psd1 and applies config\hud.config.local.psd1 on top.
    .DESCRIPTION
        hud.config.psd1 holds the documented defaults. switch-hud.ps1 writes
        your choices to hud.config.local.psd1 (ignored by git), so pulling a
        new version of this repository never conflicts with your settings.
    .PARAMETER RepoRoot
        Repository folder.
    .PARAMETER ConfigPath
        Optional: use this file instead of config\hud.config.psd1 (tests).
    .PARAMETER NoLocal
        Ignore hud.config.local.psd1.
    #>
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [string]$ConfigPath = '',
        [switch]$NoLocal
    )
    if (-not $ConfigPath) { $ConfigPath = Join-Path $RepoRoot 'config\hud.config.psd1' }
    if (-not (Test-Path -LiteralPath $ConfigPath)) { throw "Config file not found: $ConfigPath" }
    $config = Import-PowerShellDataFile -LiteralPath $ConfigPath

    $localPath = Join-Path (Split-Path -Parent $ConfigPath) 'hud.config.local.psd1'
    if (-not $NoLocal -and (Test-Path -LiteralPath $localPath)) {
        $local = Import-PowerShellDataFile -LiteralPath $localPath
        $config = Merge-HudHashtable -Base $config -Override $local
    }
    return $config
}

function ConvertTo-Psd1Text {
    <#
    .SYNOPSIS
        Serialises a hashtable (strings, numbers, booleans, arrays, nested
        hashtables) back into PowerShell data-file text.
    .DESCRIPTION
        Used by switch-hud.ps1 to write config\hud.config.local.psd1.
    #>
    param([Parameter(Mandatory)][AllowNull()][AllowEmptyString()][AllowEmptyCollection()]$Value, [int]$Indent = 0)
    if ($null -eq $Value) { return "''" }
    $pad = ' ' * $Indent
    if ($Value -is [hashtable] -or $Value -is [System.Collections.Specialized.OrderedDictionary]) {
        $lines = @('@{')
        foreach ($k in ($Value.Keys | Sort-Object)) {
            $lines += "$pad    $k = " + (ConvertTo-Psd1Text -Value $Value[$k] -Indent ($Indent + 4))
        }
        $lines += "$pad}"
        return ($lines -join "`r`n")
    }
    if ($Value -is [array]) {
        $items = @($Value | ForEach-Object { ConvertTo-Psd1Text -Value $_ -Indent $Indent })
        return '@(' + ($items -join ', ') + ')'
    }
    if ($Value -is [bool]) { if ($Value) { return '$true' } else { return '$false' } }
    if ($Value -is [int] -or $Value -is [long] -or $Value -is [double]) { return [string]$Value }
    return "'" + ([string]$Value -replace "'", "''") + "'"
}

#endregion

#region ---------------------------------------------------------------- Text measuring and hardware names

# The build measures text the way RTSS draws it, so it can size glass panels
# and line up columns. RTSS places each character using the font's GDI
# "ABC" widths (space before the glyph, the glyph, space after it), but
# never lets a glyph touch or overlap its neighbours: a side shorter than
# 1 px counts as 1 px. Spaces keep their normal width. Text smaller than
# the font is the full-size characters shrunk, each rounded to whole
# pixels. Checked on screen with RTSS 7.3.7 at 70%, 85%, 100% and 130%:
# within 1-2 px for every label the styles use, where plain GDI text width
# can be 6 px short (e.g. "RTX 3070").
if (-not ('HudTextGdi' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class HudTextGdi
{
    [StructLayout(LayoutKind.Sequential)] struct ABC { public int A; public uint B; public int C; }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct TEXTMETRIC
    {
        public int tmHeight, tmAscent, tmDescent, tmInternalLeading, tmExternalLeading, tmAveCharWidth,
                   tmMaxCharWidth, tmWeight, tmOverhang, tmDigitizedAspectX, tmDigitizedAspectY;
        public char tmFirstChar, tmLastChar, tmDefaultChar, tmBreakChar;
        public byte tmItalic, tmUnderlined, tmStruckOut, tmPitchAndFamily, tmCharSet;
    }
    [DllImport("gdi32.dll", CharSet = CharSet.Unicode)]
    static extern IntPtr CreateFont(int h, int w, int esc, int orient, int weight, uint italic, uint underline,
        uint strike, uint charset, uint outPrec, uint clipPrec, uint quality, uint pitch, string face);
    [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr hdc);
    [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr hdc, IntPtr obj);
    [DllImport("gdi32.dll", CharSet = CharSet.Unicode)] static extern bool GetCharABCWidthsW(IntPtr hdc, uint first, uint last, [Out] ABC[] abc);
    [DllImport("gdi32.dll", CharSet = CharSet.Unicode)] static extern bool GetTextMetrics(IntPtr hdc, out TEXTMETRIC tm);

    static IntPtr dc = IntPtr.Zero;
    static readonly Dictionary<string, IntPtr> fonts = new Dictionary<string, IntPtr>();
    static readonly Dictionary<string, int> advances = new Dictionary<string, int>();

    static string Use(string face, int px, int weight)
    {
        if (dc == IntPtr.Zero) dc = CreateCompatibleDC(IntPtr.Zero);
        string key = face + "|" + px + "|" + weight;
        IntPtr f;
        if (!fonts.TryGetValue(key, out f))
        {
            // Negative height = character (em) height, like RTSS's FontHeight.
            // DEFAULT_CHARSET, ANTIALIASED_QUALITY.
            f = CreateFont(-Math.Max(1, px), 0, 0, 0, weight, 0, 0, 0, 1, 0, 0, 4, 0, face);
            fonts[key] = f;
        }
        SelectObject(dc, f);
        return key;
    }

    static int Advance(string key, char ch)
    {
        string k = key + "|" + (int)ch;
        int adv;
        if (!advances.TryGetValue(k, out adv))
        {
            ABC[] abc = new ABC[1];
            GetCharABCWidthsW(dc, ch, ch, abc);
            if (ch == ' ' || ch == (char)160) adv = abc[0].A + (int)abc[0].B + abc[0].C;
            else adv = Math.Max(1, abc[0].A) + (int)abc[0].B + Math.Max(1, abc[0].C);
            advances[k] = adv;
        }
        return adv;
    }

    public static int Width(string face, int px, int weight, string text)
    {
        if (string.IsNullOrEmpty(text)) return 0;
        string key = Use(face, px, weight);
        int total = 0;
        foreach (char ch in text) total += Advance(key, ch);
        return total;
    }

    // Text drawn smaller than its font: RTSS shrinks each character of the
    // full-size font and rounds its width to whole pixels.
    public static int ScaledWidth(string face, int px, int weight, string text, double scale)
    {
        if (string.IsNullOrEmpty(text)) return 0;
        string key = Use(face, px, weight);
        int total = 0;
        foreach (char ch in text) total += (int)Math.Round(Advance(key, ch) * scale, MidpointRounding.AwayFromZero);
        return total;
    }

    public static int LineHeight(string face, int px, int weight)
    {
        Use(face, px, weight);
        TEXTMETRIC tm;
        GetTextMetrics(dc, out tm);
        return tm.tmHeight;
    }
}
'@
}

function Measure-HudTextPx {
    <#
    .SYNOPSIS
        Width in pixels of plain text as RTSS draws it in the given font.
    .PARAMETER Height
        Character height in pixels (RTSS FontHeight without the minus sign).
    .PARAMETER Scale
        For text RTSS draws smaller than the font (a size below 100%):
        each character's width is scaled by this and rounded, as RTSS does.
    #>
    param(
        [Parameter(Mandatory)][string]$Face,
        [Parameter(Mandatory)][int]$Height,
        [Parameter(Mandatory)][int]$Weight,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Text,
        [double]$Scale = 1.0
    )
    if ($Scale -ne 1.0) { return [HudTextGdi]::ScaledWidth($Face, $Height, $Weight, $Text, $Scale) }
    return [HudTextGdi]::Width($Face, $Height, $Weight, $Text)
}

function Get-HudLineHeightPx {
    <#
    .SYNOPSIS
        Height in pixels of one line of text, which is also the height RTSS
        uses for one "line" of a layer box (ExtentY).
    #>
    param([Parameter(Mandatory)][string]$Face, [Parameter(Mandatory)][int]$Height, [Parameter(Mandatory)][int]$Weight)
    return [HudTextGdi]::LineHeight($Face, $Height, $Weight)
}

function ConvertTo-RtssCpuName {
    <#
    .SYNOPSIS
        Shortens a CPU brand string the same way RTSS does for its %CPU% and
        %CPUShort% macros (copied from the RTSS SDK, HAL.cpp PackCPUString).
    .EXAMPLE
        ConvertTo-RtssCpuName 'AMD Ryzen 7 6800H with Radeon Graphics' -Short   # R7 6800H
    #>
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Name, [switch]$Short)
    $s = $Name
    foreach ($cut in 'AMD', 'Quad-Core', 'Six-Core', 'Eight-Core', ' 6-Core', ' 8-Core', ' 12-Core', ' 16-Core', ' 24-Core', ' 32-Core',
                     'Processor', 'with Radeon Graphics', 'Intel(R)', 'Core(TM)2 Duo', 'Core(TM)2 Quad', 'Core(TM)', 'CPU',
                     '11th Gen', '12th Gen', '13th Gen', 'Intel Core') {
        $s = $s.Replace($cut, '')
    }
    if ($Short) {
        $s = $s.Replace('Ryzen 3', 'R3').Replace('Ryzen 5', 'R5').Replace('Ryzen 7', 'R7').Replace('Ryzen 9', 'R9').Replace('Ryzen Threadripper', 'TR')
        $at = $s.IndexOf('@')
        if ($at -ge 0) { $s = $s.Substring(0, $at) }
    }
    return (($s -replace ' {2,}', ' ').Trim())
}

function ConvertTo-RtssGpuName {
    <#
    .SYNOPSIS
        Shortens a GPU name the same way RTSS does for its %GPU% macro
        (copied from the RTSS SDK, HAL.cpp PackGPUString).
    .EXAMPLE
        ConvertTo-RtssGpuName 'NVIDIA GeForce RTX 3070 Laptop GPU'   # RTX 3070
    #>
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Name)
    $s = $Name
    foreach ($cut in 'Intel(R)', 'Graphics', 'NVIDIA', 'GeForce', 'ATI', 'AMD', 'Radeon', 'Series', '(TM)', 'Laptop GPU') {
        $s = $s.Replace($cut, '')
    }
    return (($s -replace ' {2,}', ' ').Trim())
}

function Get-HudHardwareInfo {
    <#
    .SYNOPSIS
        Reads CPU, GPU and memory details from Windows, used only to estimate
        how wide RTSS's hardware names and totals will be on screen. RTSS
        itself fills in the real values while the HUD runs.
    .OUTPUTS
        Object with CpuName, Gpus (full names, in the order RTSS numbers
        them: NVIDIA, then AMD, then others), GpuMemoryGB (same order) and
        RamGB. Missing values fall back to typical ones.
    #>
    $info = [pscustomobject]@{ CpuName = 'Intel Core i7-13700K'; Gpus = @('NVIDIA GeForce RTX 4070'); GpuMemoryGB = @(12.0); RamGB = 32.0 }
    try {
        $cpu = Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop | Select-Object -First 1
        if ($cpu -and $cpu.Name) { $info.CpuName = ([string]$cpu.Name).Trim() }
    } catch { }
    try {
        $sticks = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop)
        $total = ($sticks | Measure-Object -Property Capacity -Sum).Sum
        if ($total) { $info.RamGB = [Math]::Round($total / 1GB, 1) }
    } catch { }
    try {
        $names = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop | ForEach-Object { [string]$_.Name } | Where-Object { $_ })
        # RTSS's hardware monitor lists NVIDIA cards first (NVAPI), then AMD
        # (ADL), then the rest, so on a laptop GPU1 is the discrete card.
        $rank = { param($n) if ($n -match 'NVIDIA') { 0 } elseif ($n -match 'AMD|Radeon') { 1 } else { 2 } }
        $ordered = @($names | Sort-Object { & $rank $_ })
        if ($ordered.Count) {
            $info.Gpus = $ordered
            $mem = @()
            $class = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
            foreach ($n in $ordered) {
                $gb = 0.0
                foreach ($key in @(Get-ChildItem -Path $class -ErrorAction SilentlyContinue)) {
                    $p = Get-ItemProperty -Path $key.PSPath -ErrorAction SilentlyContinue
                    if ($p -and ($p.PSObject.Properties.Name -contains 'DriverDesc') -and $p.DriverDesc -eq $n -and
                        ($p.PSObject.Properties.Name -contains 'HardwareInformation.qwMemorySize')) {
                        $gb = [Math]::Round([double]$p.'HardwareInformation.qwMemorySize' / 1GB, 1)
                        break
                    }
                }
                if ($gb -le 0) { $gb = 12.0 }
                $mem += $gb
            }
            $info.GpuMemoryGB = $mem
        }
    } catch { }
    return $info
}

#endregion

#region ---------------------------------------------------------------- AutoScale resolution watcher

$script:WatcherTaskName = 'ModernHUD-ResolutionWatcher'

function Grant-HudPageDirAccess {
    <#
    .SYNOPSIS
        Grants local users Modify permission on the ModernHUD page-file folder
        so the background resolution watcher can swap tier files without UAC.
    #>
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    try {
        $acl = Get-Acl -LiteralPath $Path
        $users = New-Object System.Security.Principal.SecurityIdentifier([System.Security.Principal.WellKnownSidType]::BuiltinUsersSid, $null)
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule(
            $users,
            [System.Security.AccessControl.FileSystemRights]::Modify,
            ([System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [System.Security.AccessControl.InheritanceFlags]::ObjectInherit),
            [System.Security.AccessControl.PropagationFlags]::None,
            [System.Security.AccessControl.AccessControlType]::Allow
        )
        $acl.AddAccessRule($rule)
        Set-Acl -LiteralPath $Path -AclObject $acl
    } catch { }
}

function Stop-HudWatcher {
    <#
    .SYNOPSIS
        Signals any running Watch-Resolution.ps1 background process to exit.
    #>
    try {
        $ev = [System.Threading.EventWaitHandle]::OpenExisting('Local\ModernHUD_ResolutionWatcher_Stop')
        [void]$ev.Set()
        $ev.Dispose()
        Start-Sleep -Milliseconds 400
    } catch { }
}

function Start-HudWatcher {
    <#
    .SYNOPSIS
        Starts Watch-Resolution.ps1 hidden in the background.
    #>
    param([Parameter(Mandatory)][string]$ScriptPath)
    if (-not (Test-Path -LiteralPath $ScriptPath)) { return }
    $psExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $argStr = "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$ScriptPath`""
    Start-Process -FilePath $psExe -ArgumentList $argStr -WindowStyle Hidden | Out-Null
}

function Register-HudWatcherTask {
    <#
    .SYNOPSIS
        Registers a hidden logon Scheduled Task for Watch-Resolution.ps1 so
        AutoScale starts automatically with Windows (including on battery).
    #>
    param([Parameter(Mandatory)][string]$ScriptPath)
    if (-not (Test-Path -LiteralPath $ScriptPath)) { return $false }
    try {
        $psExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $argStr = "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$ScriptPath`""
        $action = New-ScheduledTaskAction -Execute $psExe -Argument $argStr
        $trigger = New-ScheduledTaskTrigger -AtLogOn
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Days 0) -MultipleInstances IgnoreNew
        Register-ScheduledTask -TaskName $script:WatcherTaskName -Action $action -Trigger $trigger -Settings $settings -Description 'RTSS Modern HUD automatic resolution scaling watcher' -Force | Out-Null
        return $true
    } catch {
        return $false
    }
}

function Unregister-HudWatcherTask {
    <#
    .SYNOPSIS
        Removes the ModernHUD-ResolutionWatcher Scheduled Task if present.
    #>
    try {
        $t = Get-ScheduledTask -TaskName $script:WatcherTaskName -ErrorAction SilentlyContinue
        if ($t) { Unregister-ScheduledTask -TaskName $script:WatcherTaskName -Confirm:$false -ErrorAction SilentlyContinue }
    } catch { }
}

#endregion

Export-ModuleMember -Function *-*
