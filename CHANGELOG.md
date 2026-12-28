# Changelog

## Unreleased

### Added
- `obs\setup-couch-audio.bat`: sound for two players in one room. Mic chain without clipped shouts, ducking per microphone, a stereo receiver split into two microphones, separate recording tracks, raw tracks for a sound test, full undo (`-Remove`, also through `scripts\undo-all.bat`). Offline tests in `tests\Test-CouchAudio.ps1`.
- `obs\livestream`: a Python script that builds an OBS scene collection for streaming with friends: up to four round cameras, scenes for browser and phone games, evened-out voices, separate audio tracks, a streaming profile and an OBS settings backup without keys. Offline tests in `tests\test_livestream.py`.

## 2.2.0 (2026-12)

### Added
- Automatic per-game resolution scaling (`AutoScale = $true` in `config\hud.config.psd1`): `build.ps1` now generates five resolution tiers (`720p`, `1080p`, `1200p`, `1440p`, `2160p`) with matching text and glass-panel sizes.
- `tools\Watch-Resolution.ps1`: lightweight, DPI-aware background watcher that detects the active game's resolution (via `RTSSSharedMemoryV2`, display mode and window client rect) and swaps the HUD scale live without restarting RTSS or losing your active style.
- `install.ps1` deploys the watcher, grants non-admin write access to the `ModernHUD` page folder, registers a hidden logon scheduled task (`ModernHUD-ResolutionWatcher`), and starts it automatically. `uninstall.ps1` stops and removes it cleanly.
- AutoScale and watcher coverage in `tests\Test-Build.ps1`.

## 2.1.0 (2026-12)

### Added
- Optional OBS extra (`obs\add-obs-scene.bat`): adds a scene with game capture, a round webcam in the bottom-left corner and a hidden guest camera in the bottom-right corner to your existing OBS setup.
- `undo-all.bat`: undoes everything the scripts changed, the RTSS HUD and the OBS scene, in one go.

## 2.0.0 (2026-12)

A rewrite. The HUD is now built on your own PC from a settings file, so it shows your hardware and can be personalised without editing RTSS files.

### Added
- Ten styles: Panorama, Panorama XL, Slim Bar, Corner Card, Frametime Graph, Graph Dashboard, Thermal Watch, Benchmark, FPS Only, Stealth.
- Five colour themes: Arctic, Neon, Amber, Violet, Mono. Add your own in `themes\themes.psd1`.
- Hotkeys: <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>1</kbd>/<kbd>2</kbd>/<kbd>3</kbd> jump to three favourite styles, <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>4</kbd> steps through all styles, <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>5</kbd> hides/shows the HUD. All keys are configurable.
- `config\hud.config.psd1`: one commented file for theme, font, warning temperatures, target FPS, favourites, cycle order, hotkeys, GPU selection.
- Style files with readable tokens (`{FPS}`, `{GPU_TEMP}`, `{VRAM}`...) instead of raw RTSS hypertext. Token reference in `styles\TOKENS.md`.
- `HOT` badges next to an overheating GPU or CPU.
- `uninstall.bat`: removes the HUD and puts back every RTSS setting the installer changed.
- `switch-hud.bat`: menu and command-line options for theme, start style, favourites and FPS limit.
- One-line web install (`get.ps1`).
- `tests\Test-Build.ps1`: offline checks of the generated files.
- `tools\Capture-Screenshots.ps1`: end-to-end test on the real RTSS. It presses every hotkey on the Desktop Overlay Host, checks where each style appears, and saves the screenshots in `docs\screenshots`.
- Columns line up exactly: the build measures every row with the real font and sizes `{TAB}` columns and glass panels to fit. Live numbers sit in fixed-width fields, so nothing shifts when a value gains a digit.
- Filled frametime graph, scaled to your target FPS.
- Graph Dashboard style: all the Corner Card stats plus the frametime graph.
- `°C`, `%` and the `/` in VRAM and RAM are full size, so they line up with their numbers instead of dropping below them.
- MIT `LICENSE` file.

### Changed
- GPU/CPU names and VRAM/RAM totals are read live by RTSS instead of being hard-coded for one laptop.
- The installer finds RTSS through its registry entry, asks for Administrator rights when needed, and enables the Overlay Editor and Hotkey Handler plugins.
- Hotkeys are merged into `HotkeyHandler.cfg` instead of overwriting it, so screenshot and other settings are kept. Clashes with other RTSS hotkeys are reported.
- Font size follows your screen resolution unless you set it.
- Customisation guide rewritten as `docs\CUSTOMIZING.md`.

### Removed
- The nine fixed v1 layouts. The installer moves the old files into its backup folder; `uninstall.bat` brings them back.
- `.ovx` files (not needed) and `push-to-github.bat`.
- The v1 screenshots; `docs\screenshots` now holds one PNG per v2 style.

## 1.0.0

First release: nine hand-written layouts for a Ryzen 7 6800H / RTX 3070 laptop, installer and switcher scripts.
