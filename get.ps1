<#
.SYNOPSIS
    One-line installer for the RTSS Modern HUD Suite.

.DESCRIPTION
    Paste this into PowerShell:

        irm https://raw.githubusercontent.com/RAM-MAHESHWARI24/rtss-gaming-hud/main/get.ps1 | iex

    It downloads the latest version from GitHub into
    Documents\RTSS-Modern-HUD and runs install.ps1 from there. Keep that
    folder: it holds your settings (config\hud.config.psd1), switch-hud.bat
    and uninstall.bat.

    Running it again updates the suite. Your config\hud.config.psd1 and
    config\hud.config.local.psd1 are kept; everything else is replaced.

    Prefer to read before you run? Download the ZIP from GitHub instead and
    double-click install.bat. It does exactly the same.

.PARAMETER InstallDir
    Where to put the suite. Default: Documents\RTSS-Modern-HUD.

.PARAMETER Branch
    Git branch or tag to download. Default: main.

.PARAMETER NoInstall
    Only download; do not run install.ps1.
#>
[CmdletBinding()]
param(
    [string]$InstallDir = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'RTSS-Modern-HUD'),
    [string]$Branch = 'main',
    [switch]$NoInstall
)

# NOTE: no "exit" in this file. It usually runs inside your own PowerShell
# window through "iex", and "exit" would close that window. For the same
# reason everything runs inside & { } so no settings leak into that window.
& {
    $ErrorActionPreference = 'Stop'
    $repo = 'RAM-MAHESHWARI24/rtss-gaming-hud'

    # Windows PowerShell 5.1 may default to old TLS versions GitHub refuses.
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $temp = Join-Path ([IO.Path]::GetTempPath()) ('modernhud-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $temp -Force | Out-Null
    try {
        $zip = Join-Path $temp 'suite.zip'
        $url = "https://github.com/$repo/archive/$Branch.zip"
        Write-Host "[*] Downloading $url" -ForegroundColor Cyan
        $old = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'   # the progress bar makes downloads very slow in 5.1
        try { Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing } finally { $ProgressPreference = $old }

        Expand-Archive -LiteralPath $zip -DestinationPath $temp -Force
        $src = Get-ChildItem -LiteralPath $temp -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'scripts\install.ps1') } | Select-Object -First 1
        if (-not $src) { throw 'The download does not look like the RTSS Modern HUD Suite (scripts\install.ps1 missing).' }

        # Keep the user's own settings when updating.
        $keep = @('config\hud.config.psd1', 'config\hud.config.local.psd1')
        New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
        foreach ($item in Get-ChildItem -LiteralPath $src.FullName -Recurse -File) {
            $rel = $item.FullName.Substring($src.FullName.Length + 1)
            $dst = Join-Path $InstallDir $rel
            if (($keep -contains $rel) -and (Test-Path -LiteralPath $dst)) { continue }
            New-Item -ItemType Directory -Path (Split-Path -Parent $dst) -Force | Out-Null
            Copy-Item -LiteralPath $item.FullName -Destination $dst -Force
        }
        Get-ChildItem -LiteralPath $InstallDir -Recurse -File | Unblock-File
        Write-Host "[OK] Files are in $InstallDir" -ForegroundColor Green
    }
    finally {
        Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
    }

    if ($NoInstall) { Write-Host "Run install.bat in that folder when you are ready."; return }

    # Run the installer in its own PowerShell, so your execution policy does
    # not need changing.
    $installer = Join-Path $InstallDir 'scripts\install.ps1'
    $p = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $installer)) -NoNewWindow -Wait -PassThru
    if ($p.ExitCode -eq 0) {
        Write-Host ''
        Write-Host "Your settings file: $(Join-Path $InstallDir 'config\hud.config.psd1')" -ForegroundColor Cyan
        Write-Host "Quick switcher:     $(Join-Path $InstallDir 'scripts\switch-hud.bat')" -ForegroundColor Cyan
    } else {
        Write-Host "[X] The installer reported a problem (exit code $($p.ExitCode))." -ForegroundColor Red
    }
}
