# Contributing

Thanks for helping. New styles, themes, fixes and docs are all welcome.

- **New style:** copy a file in `styles\`, follow [docs/CUSTOMIZING.md](docs/CUSTOMIZING.md#make-your-own-style), and add it to `Cycle` in `config\hud.config.psd1`.
- **New theme:** add a palette to `themes\themes.psd1`.
- **Before a pull request:** run `powershell -File tests\Test-Build.ps1` (all checks must pass), `tests\Test-CouchAudio.ps1` if you changed an OBS script, and `python tests\test_livestream.py` if you changed `obs\livestream`. If you have RTSS, run `tools\Capture-Screenshots.ps1 -Install` to test the hotkeys and refresh the screenshots.
- Keep scripts ASCII-only and working in Windows PowerShell 5.1.
- Bugs and ideas: open an issue using one of the templates.
