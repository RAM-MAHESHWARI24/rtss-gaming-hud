# RTSS Modern HUD Suite

Clean, modern in-game HUDs for **RivaTuner Statistics Server (RTSS)**: ten styles, five colour themes, and keyboard shortcuts to switch between them while you play. Streaming? An optional [OBS scene](#optional-obs-scene-for-streaming) adds a round webcam and a guest camera around your game.

- **Works on any PC.** Your GPU name, CPU name, VRAM and RAM sizes are read live by RTSS. Nothing is hard-coded to one laptop.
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

- the theme, single colours, the font and its size
- the warning temperatures and your target FPS
- which three styles are your favourites, and which styles <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>4</kbd> steps through
- all six hotkeys
- the GPU and CPU names shown, and which GPU to read on laptops with two

Save the file, then double-click `install.bat` again to apply it.

For quick changes without editing files, double-click **`switch-hud.bat`**. It opens a menu for the theme, start style, favourites and FPS limit. It also works from the command line or a desktop shortcut:

```bat
switch-hud.bat -Theme Neon
switch-hud.bat -Start thermal
switch-hud.bat -Favourites "panorama,graph,fps-only"
switch-hud.bat -FpsLimit 141
switch-hud.bat -Reset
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

## Uninstall

Double-click **`uninstall.bat`**. It removes the HUD files and puts back every RTSS setting the installer changed. Settings you changed yourself since then are kept. The backup folder (`Backup_ModernHUD_...` inside your RTSS folder) stays, in case you want anything from it.

To undo **everything** in one go, the HUD and the OBS scene, close OBS and double-click **`undo-all.bat`**. Add `-RtssOnly` or `-ObsOnly` to undo just one part. Your own OBS scenes and sources are never removed.

## Troubleshooting

**The HUD doesn't appear.** Make sure RTSS is running (system tray) and press <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>5</kbd> in case it's hidden. Some games with anti-cheat block all overlays.

**GPU shows 0% or the wrong name.** On laptops with two GPUs, set `GpuIndex = 2` in `config\hud.config.psd1` and run `install.bat` again.

**A value is blank.** Not every PC reports every sensor; laptops often have no GPU fan speed, for example. The 1% and 0.1% lows stay blank for the first few seconds of a game.

**Why only the top-left styles have a glass background.** RTSS can keep a gap only from the left and top screen edges. Styles pinned to the centre, right or bottom get their gap from invisible padding in the text, and a background would cover that padding too, so the box would sit off-centre or touch the screen edge. Glass therefore needs `Anchor = 'TopLeft'`; the see-through styles have none.

**A hotkey does nothing.** Another program may be using the same keys. Pick different ones in `config\hud.config.psd1`.

More in [docs/CUSTOMIZING.md](docs/CUSTOMIZING.md#troubleshooting).

## License

[MIT](LICENSE). Free to use, change and share.
