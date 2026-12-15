#Requires -Version 5.1
<#
.SYNOPSIS
    Quick changes without editing files: theme, favourite styles, start
    style and FPS limit. Then rebuilds and restarts RTSS.

.DESCRIPTION
    Your choices are saved to config\hud.config.local.psd1. That file
    overrides config\hud.config.psd1, is never touched by updates (git
    ignores it), and can be deleted at any time to go back to the defaults
    (or use -Reset).

    Without parameters a small menu opens. With parameters it applies them
    straight away, for example from a desktop shortcut.

.PARAMETER Theme
    Colour theme, e.g. Arctic, Neon, Amber, Violet, Mono.

.PARAMETER Favourites
    One to three style names for the favourite hotkeys, comma separated,
    e.g. "panorama,graph,fps-only".

.PARAMETER Start
    Style the HUD starts with. It becomes favourite 1.

.PARAMETER FpsLimit
    RTSS framerate limit. 0 turns the limit off.

.PARAMETER Reset
    Delete your local choices and go back to config\hud.config.psd1.

.PARAMETER List
    Show the available themes and styles and exit.

.PARAMETER NoRestart
    Save and rebuild, but do not restart RTSS.

.PARAMETER RtssPath
    RTSS installation folder. Normally detected automatically.

.EXAMPLE
    .\switch-hud.ps1
    Opens the menu.

.EXAMPLE
    .\switch-hud.ps1 -Theme Neon -Start thermal
    Neon colours; the HUD starts on Thermal Watch.

.EXAMPLE
    .\switch-hud.ps1 -FpsLimit 141
#>
[CmdletBinding()]
param(
    [string]$Theme = '',
    [string[]]$Favourites = @(),
    [string]$Start = '',
    [int]$FpsLimit = -1,
    [switch]$Reset,
    [switch]$List,
    [switch]$NoRestart,
    [string]$RtssPath = ''
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$RepoRoot = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $RepoRoot 'lib\ModernHud.psm1') -Force -DisableNameChecking

$localPath = Join-Path $RepoRoot 'config\hud.config.local.psd1'
$themes = Import-PowerShellDataFile -LiteralPath (Join-Path $RepoRoot 'themes\themes.psd1')
$styles = [ordered]@{}
foreach ($f in Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'styles') -Filter '*.psd1' | Sort-Object Name) {
    $s = Import-PowerShellDataFile -LiteralPath $f.FullName
    $styles[$s.Id] = $s
}

function Get-LocalSettings {
    if (Test-Path -LiteralPath $localPath) { return (Import-PowerShellDataFile -LiteralPath $localPath) }
    return @{}
}

function Save-LocalSettings([hashtable]$Settings) {
    $text = @(
        '# Your quick changes, saved by switch-hud.ps1.'
        '# Anything here overrides config\hud.config.psd1. Delete this file (or'
        '# run switch-hud.bat and choose "Reset") to go back to those settings.'
        (ConvertTo-Psd1Text -Value $Settings)
    ) -join "`r`n"
    Write-AnsiLines -Path $localPath -Lines @($text)
}

function Resolve-Style([string]$Name) {
    $id = $styles.Keys | Where-Object { $_ -ieq $Name.Trim() } | Select-Object -First 1
    if (-not $id) { throw "There is no style called '$Name'. Available: $($styles.Keys -join ', ')" }
    return $id
}

function Show-List {
    Write-Host ''
    Write-Host 'Themes:' -ForegroundColor Yellow
    Write-Host ('  ' + (($themes.Keys | Sort-Object) -join ', '))
    Write-Host ''
    Write-Host 'Styles:' -ForegroundColor Yellow
    foreach ($id in $styles.Keys) { Write-Host ('  {0,-13} {1}' -f $id, $styles[$id].Description) }
    Write-Host ''
}

function Read-Choice([string]$Prompt, [string[]]$Options) {
    # Numbered menu; returns the chosen option or $null for "back".
    for ($i = 0; $i -lt $Options.Count; $i++) { Write-Host ('   {0,2}) {1}' -f ($i + 1), $Options[$i]) }
    while ($true) {
        $a = Read-Host "$Prompt (number, Enter = back)"
        if ([string]::IsNullOrWhiteSpace($a)) { return $null }
        $n = 0
        if ([int]::TryParse($a, [ref]$n) -and $n -ge 1 -and $n -le $Options.Count) { return $Options[$n - 1] }
        Write-HudWarn 'Please type one of the numbers shown.'
    }
}

try {
    if ($List) { Show-List; exit 0 }

    if ($Reset) {
        if (Test-Path -LiteralPath $localPath) { Remove-Item -LiteralPath $localPath -Force; Write-HudOk 'Local choices deleted; using config\hud.config.psd1 again.' }
        else { Write-HudOk 'There were no local choices to delete.' }
    }

    $local = Get-LocalSettings
    $effective = Import-HudConfig -RepoRoot $RepoRoot
    $changed = [bool]$Reset
    $limit = $FpsLimit

    # ---- parameters (no menu)
    if ($Theme) {
        $t = $themes.Keys | Where-Object { $_ -ieq $Theme } | Select-Object -First 1
        if (-not $t) { throw "There is no theme called '$Theme'. Available: $($themes.Keys -join ', ')" }
        $local['Theme'] = $t; $changed = $true
    }
    if ($Favourites.Count -gt 0) {
        # "-Favourites a,b" arrives as one string when run through a .bat file.
        $favs = @($Favourites | ForEach-Object { $_ -split ',' } | Where-Object { $_.Trim() } | ForEach-Object { Resolve-Style $_ })
        if ($favs.Count -gt 3) { throw 'Choose at most three favourites.' }
        $local['Favourites'] = $favs; $changed = $true
    }
    if ($Start) {
        $id = Resolve-Style $Start
        $current = @(if ($local.ContainsKey('Favourites')) { $local['Favourites'] } else { $effective['Favourites'] })
        $rest = @($current | Where-Object { $_ -ne $id })
        $local['Favourites'] = @(@($id) + $rest | Select-Object -First 3); $changed = $true
    }
    if ($limit -ge 0) { $changed = $true }

    # ---- menu
    $interactive = -not ($Theme -or $Favourites.Count -or $Start -or $FpsLimit -ge 0 -or $Reset)
    if ($interactive) {
        while ($true) {
            $effective = Merge-HudHashtable -Base (Import-HudConfig -RepoRoot $RepoRoot -NoLocal) -Override $local
            $favNames = @($effective['Favourites'] | ForEach-Object { if ($styles.Contains($_)) { $styles[$_].Name } else { $_ } })
            Write-Host ''
            Write-Host '==================================================================' -ForegroundColor Cyan
            Write-Host '   RTSS Modern HUD Suite - quick switch' -ForegroundColor White
            Write-Host '==================================================================' -ForegroundColor Cyan
            Write-Host "   Theme:       $($effective['Theme'])"
            Write-Host "   Favourites:  $($favNames -join '  /  ')   (first one = start style)"
            if ($limit -ge 0) { Write-Host "   FPS limit:   $limit (will be set)" }
            Write-Host ''
            $action = Read-Choice 'Choose' @('Change colour theme', 'Change start style', 'Change all three favourites', 'Set FPS limit', 'Reset to defaults', 'Apply and restart RTSS', 'Quit without applying')
            switch ($action) {
                'Change colour theme' {
                    $t = Read-Choice 'Theme' @($themes.Keys | Sort-Object)
                    if ($t) { $local['Theme'] = $t; $changed = $true }
                }
                'Change start style' {
                    $opts = @($styles.Keys | ForEach-Object { '{0,-13} {1}' -f $_, $styles[$_].Description })
                    $c = Read-Choice 'Start style' $opts
                    if ($c) {
                        $id = ($c -split '\s+')[0]
                        $rest = @($effective['Favourites'] | Where-Object { $_ -ne $id })
                        $local['Favourites'] = @(@($id) + $rest | Select-Object -First 3); $changed = $true
                    }
                }
                'Change all three favourites' {
                    $opts = @($styles.Keys | ForEach-Object { '{0,-13} {1}' -f $_, $styles[$_].Description })
                    $picked = @()
                    for ($k = 1; $k -le 3; $k++) {
                        Write-Host "Favourite $k (Enter = stop here):"
                        $c = Read-Choice "Favourite $k" $opts
                        if (-not $c) { break }
                        $picked += ($c -split '\s+')[0]
                    }
                    if ($picked.Count -gt 0) { $local['Favourites'] = @($picked | Select-Object -Unique); $changed = $true }
                }
                'Set FPS limit' {
                    $a = Read-Host 'FPS limit (e.g. 60, 141; 0 = no limit; Enter = keep)'
                    $n = 0
                    if ([int]::TryParse($a, [ref]$n) -and $n -ge 0 -and $n -le 1000) { $limit = $n; $changed = $true }
                    elseif ($a) { Write-HudWarn 'Not a number between 0 and 1000; nothing changed.' }
                }
                'Reset to defaults' {
                    $local = @{}; $changed = $true
                    if (Test-Path -LiteralPath $localPath) { Remove-Item -LiteralPath $localPath -Force }
                    Write-HudOk 'Back to the settings in config\hud.config.psd1.'
                }
                'Apply and restart RTSS' { break }
                'Quit without applying' { Write-Host 'Nothing changed.'; exit 0 }
                default { }
            }
            if ($action -eq 'Apply and restart RTSS') { break }
        }
    }

    if (-not $changed) { Write-Host 'Nothing to change.'; exit 0 }

    # Favourites must also be in the Cycle; add any that are missing.
    $effective = Merge-HudHashtable -Base (Import-HudConfig -RepoRoot $RepoRoot -NoLocal) -Override $local
    if ($local.ContainsKey('Favourites')) {
        $cycle = @($effective['Cycle'])
        $missing = @($local['Favourites'] | Where-Object { $cycle -notcontains $_ })
        if ($missing.Count) { $local['Cycle'] = @($cycle + $missing) }
    }

    if ($local.Count -gt 0) { Save-LocalSettings $local; Write-HudOk 'Saved your choices to config\hud.config.local.psd1' }

    # Rebuild, redeploy and restart RTSS (asks for Administrator rights).
    $installArgs = @{}
    if ($limit -ge 0) { $installArgs['FpsLimit'] = $limit }
    if ($NoRestart) { $installArgs['NoRestart'] = $true }
    if ($RtssPath) { $installArgs['RtssPath'] = $RtssPath }
    & (Join-Path $PSScriptRoot 'install.ps1') @installArgs
    exit $LASTEXITCODE
}
catch {
    Write-HudFail $_.Exception.Message
    exit 1
}
