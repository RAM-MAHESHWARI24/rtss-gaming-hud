# RTSS Gaming HUD: modern FPS overlay for RivaTuner Statistics Server

[![Latest release](https://img.shields.io/github/v/release/RAM-MAHESHWARI24/rtss-gaming-hud?sort=semver)](https://github.com/RAM-MAHESHWARI24/rtss-gaming-hud/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![Windows 10/11](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D6)
![RTSS 7.3+](https://img.shields.io/badge/RTSS-7.3%2B-orange)
[![Stars](https://img.shields.io/github/stars/RAM-MAHESHWARI24/rtss-gaming-hud?style=social)](https://github.com/RAM-MAHESHWARI24/rtss-gaming-hud/stargazers)

Clean, modern **in-game performance overlay** for **RivaTuner Statistics Server (RTSS)**: FPS, 1% / 0.1% lows, frametime graph, GPU and CPU temperature, usage, power, clocks, VRAM and RAM. Ten HUD styles, five colour themes, and hotkeys to switch between them while you play. Works with MSI Afterburner's RTSS on any NVIDIA, AMD or Intel PC. Streaming? An optional [OBS scene](#optional-obs-scene-for-streaming) adds a round webcam and a guest camera around your game.

![Panorama HUD: FPS, lows, GPU, CPU, VRAM and RAM in two rows](docs/screenshots/01-panorama.png)

**Install in one line** (PowerShell): `irm https://raw.githubusercontent.com/RAM-MAHESHWARI24/rtss-gaming-hud/main/get.ps1 | iex`. More options under [Install](#install). If it helps you, a star makes it easier for other gamers to find.

- **Works on any PC.** Your GPU name, CPU name, VRAM and RAM sizes are read live by RTSS. Nothing is hard-coded to one laptop.
- **Auto-scales to each game's resolution.** Play one game at 1080p and another at 4K — a tiny background watcher detects the active game's resolution (`720p`, `1080p`, `1200p`, `1440p`, `4K`) and resizes the HUD live without restarting RTSS.
- **Switch in-game.** Jump to three favourite styles or step through all ten, without leaving the game.
- **Warning colours.** Temperatures turn amber, then red with a `HOT` badge, at thresholds you choose. FPS changes colour when it drops below your target.
- **Personalise without touching RTSS.** One commented settings file controls the theme, font, thresholds, favourites and hotkeys.
- **Safe to try.** The installer saves your RTSS settings first and changes only what it needs. `uninstall.bat` puts everything back.

## Install

You need Windows 10 or 11 and [RivaTuner Statistics Server](https://www.guru3d.com/download/rtss-rivatuner-statistics-server-download/) 7.3 or newer (tested with 7.3.7). It ships with MSI Afterburner, or can be installed on its own.

**Option A: one line.** Open PowerShell and paste:

```powershell
irm https://raw.githubusercontent.com/RAM-MAHESHWARI24/rtss-gaming-hud/main/get.ps1 | iex
```

This downloads the suite to `Documents\RTSS-Modern-HUD` and runs the installer. Run the same line again later to update; your settings are kept.

**Option B: download.** Click **Code > Download ZIP** above, extract it anywhere, and double-click **`install.bat`**.

Windows asks for Administrator permission once. RTSS runs as Administrator, so the installer needs the same rights to restart it.

## Hotkeys

| Keys | Action |
| :--- | :--- |
| <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>1</kbd> | Favourite style 1 (default: Panorama) |
| <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>2</kbd> | Favourite style 2 (default: Corner Card) |
| <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>3</kbd> | Favourite style 3 (default: FPS Only) |
| <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>4</kbd> | Next style: steps through all ten |
| <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>5</kbd> | Hide / show the HUD |
| <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>L</kbd> | Framerate limiter on / off |

Every key can be changed in `config\hud.config.psd1`. The installer warns you if one clashes with another RTSS hotkey.

## Styles

| Style | Where | Shows |
| :--- | :--- | :--- |
| **Panorama** | top centre | Two-row bar: FPS, 1% and 0.1% lows, average, GPU and CPU temperature, load, power and clocks, VRAM and RAM |
| **Panorama XL** | top centre | The same bar at 130% size, for 4K screens and couch gaming |
| **Slim Bar** | top centre | One line: FPS, 1% low, GPU, CPU, memory |
| **Corner Card** | top left | Glass card, one stat per row with aligned values |
| **Frametime Graph** | top left | Glass panel with FPS, frametime, lows and a live frametime graph |
| **Graph Dashboard** | top left | Glass panel with every Corner Card stat plus a live frametime graph |
| **Thermal Watch** | top right | GPU and CPU temperature, load, power, clocks and memory, for spotting throttling |
| **Benchmark** | top left | Glass card with live, average, minimum and maximum FPS, lows, frametime, API and resolution |
| **FPS Only** | top right | Large FPS with its 1% low underneath |
| **Stealth** | bottom right | Tiny, dim FPS and temperatures |

Themes: **Arctic** (ice blue, the default), **Neon** (acid green and magenta), **Amber** (cockpit amber), **Violet** (violet and aqua) and **Mono** (white; colour only for warnings).

### Screenshots

All ten styles in the Arctic theme, captured by [`tools/Capture-Screenshots.ps1`](tools/Capture-Screenshots.ps1) while it pressed every hotkey (RTX 3070 laptop, 2560x1600). Shown over a plain background so the text is easy to see; in a game the see-through styles float over the picture.

**Panorama**

![Panorama](docs/screenshots/01-panorama.png)

**Panorama XL**

![Panorama XL](docs/screenshots/02-panorama-xl.png)

**Slim Bar**

![Slim Bar](docs/screenshots/03-slim-bar.png)

| Corner Card | Frametime Graph | Benchmark |
| :---: | :---: | :---: |
| ![Corner Card](docs/screenshots/04-corner-card.png) | ![Frametime Graph](docs/screenshots/05-graph.png) | ![Benchmark](docs/screenshots/07-benchmark.png) |

| Graph Dashboard | Thermal Watch | FPS Only |
| :---: | :---: | :---: |
| ![Graph Dashboard](docs/screenshots/10-graph-plus.png) | ![Thermal Watch](docs/screenshots/06-thermal.png) | ![FPS Only](docs/screenshots/08-fps-only.png) |

![Stealth](docs/screenshots/09-stealth.png)

## Personalise

Open **`config\hud.config.psd1`** in Notepad. Every setting has a comment explaining it. You can change:

- the theme, single colours, the font, its size and automatic resolution scaling (`AutoScale`)
- the warning temperatures and your target FPS
- which three styles are your favourites, and which styles <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>4</kbd> steps through
- all six hotkeys
- the GPU and CPU names shown, and which GPU to read on laptops with two

Save the file, then double-click `install.bat` again to apply it.

For quick changes without editing files, double-click **`scripts\switch-hud.bat`**. It opens a menu for the theme, start style, favourites and FPS limit. It also works from the command line or a desktop shortcut:

```bat
scripts\switch-hud.bat -Theme Neon
scripts\switch-hud.bat -Start thermal
scripts\switch-hud.bat -Favourites "panorama,graph,fps-only"
scripts\switch-hud.bat -FpsLimit 141
scripts\switch-hud.bat -Reset
```

The switcher saves your choices to `config\hud.config.local.psd1`, so updates never overwrite them.

To change what a style shows, or to make your own, see **[docs/CUSTOMIZING.md](docs/CUSTOMIZING.md)**. Each style is a short file in `styles\` written with readable tokens like `{FPS}` and `{GPU_TEMP}`.

## Optional: OBS scene for streaming

If you stream or record with OBS Studio, `obs\add-obs-scene.bat` adds a ready-made scene to your existing OBS setup:

- **Game Capture** of any full-screen game. The HUD is drawn inside the game, so it shows on stream too.
- **A round webcam in the bottom-left corner**, out of the way of the HUD styles at the top and right. It is cut round with `obs\CircularMask.png`, redrawn to fit your OBS canvas.
- **A guest camera in the bottom-right corner, hidden.** Click its eye in OBS when you have a guest and pick their camera.
- **Display Capture underneath**, so you see the desktop until a game starts and Game Capture covers it.
- If the [Face Tracker](https://obsproject.com/forum/resources/face-tracker.1294/) plugin is installed, the webcam follows your face.

Close OBS, then double-click `obs\add-obs-scene.bat`. Your own scenes are not changed and the scene collection is backed up first (`*.modernhud-backup`). Options: `-Camera "Logitech"` picks a webcam by name, `-Size 30` makes the circle bigger (percent of the canvas height), and `-Remove` takes everything back out.

### Stream & camera optimizer (`obs\setup-obs-stream.bat`)

Want cleaner mic audio, crisp full-screen webcam zooms in editing, and tuned streaming settings on any existing OBS setup? Close OBS and double-click **`obs\setup-obs-stream.bat`** (works anywhere OBS is installed, standard or portable):

- **Mic audio filter chain** (`Mic/Aux` and active mic inputs): **RNNoise Noise Suppression** -> **Noise Gate** (cuts couch/TV/keyboard bleed) -> **Compressor (4:1)** -> **Limiter (-3 dB)**.
- **Isolated webcam + clean mic recording**: automatically installs Exeldro's [Source Record](https://github.com/exeldro/obs-source-record) plugin (matching OBS 33+ or older layouts) and attaches it directly to your webcam source. While you stream normally, it saves a separate `.mkv` containing **full-frame uncropped camera + mic audio only** (no game audio) for sharp post-edit zooms and accurate speech recognition.
- **Multiple webcam border overlays (`obs\borders\`)**: choose interactively between 5 themed HUD styles (**CyberHUD**, **NeonPulse**, **TacticalChamfer**, **GlassCard**, **MinimalRing**) or `None` — or drop any custom `.png` overlay into `obs\borders\` and pick it from the menu. Each style pairs automatically with a matching smooth mask (circle, chamfered octagon, or rounded glass card), adopts your HUD theme (`Arctic`, `Neon`, `Amber`, `Violet`, `Mono`, or `-BorderColor`), and scales 1:1 with Lanczos.

  ![Webcam border styles](obs/borders/preview.png)
- **Streaming encoder & bitrate tuning**: detects your GPU (`NVENC HEVC/H.264/AV1`, `AMF`, `QSV`, `x264`), streaming service (`YouTube`, `Twitch`, etc.), and `-UploadMbps` (e.g. `obs\setup-obs-stream.bat -UploadMbps 300`), setting optimal bitrate, 2-second keyframes, `Full Resolution` multipass, and `48 kHz` / `160 kbps` AAC audio.

Everything changed is backed up (`*.pre-stream-setup.bak`). Run `obs\setup-obs-stream.bat -Remove` (or `scripts\undo-all.bat`) to revert cleanly.

### Two players on one couch (`obs\setup-couch-audio.bat`)

Two mics in one room and the game on a TV or speaker? Close OBS and double-click **`obs\setup-couch-audio.bat`**. It finds OBS and sets up only the sound: noise suppression, gate, compressor and limiter on every mic, game sound that gets quieter while somebody talks, and a recording with each mic and the game on its own track. `-SplitStereoMic` is for a receiver that carries both players on one device, `-Check` only looks, `-Remove` undoes it. Level check and a 6-minute sound test: **[docs/OBS-STREAM-AUDIO.md](docs/OBS-STREAM-AUDIO.md)**.

### Streaming with friends (`obs\livestream`)

Streaming with friends? **[obs/livestream](obs/livestream/README.md)** builds a separate scene collection with up to four round cameras (your webcam and a video call), phone or browser games, and separate audio tracks.

## Uninstall

Double-click **`uninstall.bat`**. It removes the HUD files and puts back every RTSS setting the installer changed. Settings you changed yourself since then are kept. The backup folder (`Backup_ModernHUD_...` inside your RTSS folder) stays, in case you want anything from it.

To undo **everything** in one go, the HUD and the OBS scene, close OBS and double-click **`scripts\undo-all.bat`**. Add `-RtssOnly` or `-ObsOnly` to undo just one part. Your own OBS scenes and sources are never removed.

## Troubleshooting

**The HUD doesn't appear.** Make sure RTSS is running (system tray) and press <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>5</kbd> in case it's hidden. Some games with anti-cheat block all overlays.

**GPU shows 0% or the wrong name.** On laptops with two GPUs, set `GpuIndex = 2` in `config\hud.config.psd1` and run `install.bat` again.

**A value is blank.** Not every PC reports every sensor; laptops often have no GPU fan speed, for example. The 1% and 0.1% lows stay blank for the first few seconds of a game.

**Why only the top-left styles have a glass background.** RTSS can keep a gap only from the left and top screen edges. Styles pinned to the centre, right or bottom get their gap from invisible padding in the text, and a background would cover that padding too, so the box would sit off-centre or touch the screen edge. Glass therefore needs `Anchor = 'TopLeft'`; the see-through styles have none.

**The HUD is too big or small in one game.** By default `AutoScale = $true` adjusts the HUD automatically for `720p`, `1080p`, `1200p`, `1440p` and `4K` games within a couple of seconds of switching. If you want one fixed size across all games instead, set `AutoScale = $false` (or a numeric `FontSize`) in `config\hud.config.psd1` and re-run `install.bat`.

**A hotkey does nothing.** Another program may be using the same keys. Pick different ones in `config\hud.config.psd1`.

More in [docs/CUSTOMIZING.md](docs/CUSTOMIZING.md#troubleshooting).

## FAQ

**Does it work with MSI Afterburner?** Yes. Afterburner's on-screen display is drawn by RTSS, which comes with it. Install this suite into that RTSS; Afterburner's own OSD items can stay off, since the HUD reads the sensors itself.

**Does it work on AMD and Intel GPUs and CPUs?** Yes. Names and sensors are read live by RTSS, nothing is hard-coded. On laptops with two GPUs, see `GpuIndex` in Troubleshooting.

**Will it get me banned in online games?** It uses RTSS's normal overlay, the same one Afterburner users run in most games. Some anti-cheat systems block overlays; that is up to the game, not this suite.

**Does the HUD show up in OBS, Discord or ShadowPlay recordings?** With Game Capture, yes: the HUD is drawn inside the game. The [OBS scene](#optional-obs-scene-for-streaming) sets that up for you.

**Does it cost FPS?** No more than RTSS's own OSD; the overlay is refreshed twice a second by default (`RefreshMs` in the config).
## License

[MIT](LICENSE). Free to use, change and share.
