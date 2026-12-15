# Customising the RTSS Modern HUD Suite

This guide is for changing what the HUD shows, making your own style or theme, and understanding how the pieces fit together. For everyday changes (theme, favourites, hotkeys, warning temperatures) you only need `config\hud.config.psd1`; its comments explain every setting.

## Contents

1. [How it fits together](#how-it-fits-together)
2. [Change a built-in style](#change-a-built-in-style)
3. [Make your own style](#make-your-own-style)
4. [Make your own theme](#make-your-own-theme)
5. [How the hotkeys switch styles](#how-the-hotkeys-switch-styles)
6. [RTSS hypertext reference](#rtss-hypertext-reference)
7. [Troubleshooting](#troubleshooting)
8. [For contributors](#for-contributors)

## How it fits together

```
config\hud.config.psd1     your settings (theme, font, favourites, hotkeys...)
config\hud.config.local.psd1   quick changes saved by scripts\switch-hud.bat (optional)
styles\NN-name.psd1        one file per HUD style: position, size, rows of tokens
themes\themes.psd1         colour palettes
        |
        |  scripts\build.ps1   (run for you by install.bat and scripts\switch-hud.bat)
        v
build\ModernHUD-Fav1..3.ovl    the overlays the hotkeys load
build\ModernHUD-<style>.ovl    one stand-alone overlay per style
build\ModernHUD\*.txt          page files the Fav overlays read text from
        |
        |  scripts\install.ps1
        v
RTSS\Plugins\Client\Overlays\  + hotkeys in HotkeyHandler.cfg
```

You never edit the `.ovl` files: they are regenerated on every install. Edit the files in `config\`, `styles\` and `themes\`, then run `install.bat`.

All `.psd1` files are plain PowerShell data files: `Key = 'text'`, `Key = 123`, lists as `@('a', 'b')`. Lines starting with `#` are comments. If you make a typo, the installer stops before changing anything and tells you the file and setting.

## Change a built-in style

Open a file in `styles\`, for example `styles\04-corner-card.psd1`:

```powershell
@{
    Id          = 'corner-card'        # name used in Favourites / Cycle
    Name        = 'Corner Card'        # shown in menus and in RTSS
    Description = 'Glass card, top left, one stat per row with aligned values'

    Anchor     = 'TopLeft'   # TopLeft, TopCenter, TopRight, MiddleLeft, Center,
                             # MiddleRight, BottomLeft, BottomCenter, BottomRight
    Size       = 85          # text size in % of the font size from the config
    Background = 'Glass'     # 'Glass' = rounded translucent panel (TopLeft only), 'None' = see-through
    Margin     = 12          # gap between the screen edge and the HUD, in pixels
    Padding    = 12          # gap between the panel edge and the text, in pixels
    Width      = 0           # glass panel width in symbols; 0 = fit the text
    Height     = 0           # glass panel height in lines; 0 = fit the text

    Rows = @(
        '{L:FPS}{TAB}{FPS_BIG}'
        '{L:1% / 0.1% LOW}{TAB}{LOW1_V}{C:Unit}  /  {/C}{LOW01_V}'
        ...
    )
}
```

Each string in `Rows` is one line on screen. Delete a row to hide it, reorder rows, or swap tokens. The full token list is in [`styles/TOKENS.md`](../styles/TOKENS.md). Some examples:

| You want | Write |
| :--- | :--- |
| GPU fan speed in the corner card | add a row `'{L:FAN}{TAB}{GPU_FAN}'` |
| No clocks in Thermal Watch | remove `{GPU_CLK}` and `{CPU_CLK}` from its rows |
| Your own caption | `{L:MY TEXT}` (small and muted) or just type the text |
| A coloured word | `{C:Hot}ALERT{/C}` with any theme colour name |
| A wider frametime graph | `{FT_GRAPH:32}` |
| The time of day | `{TIME}` |

### How the build sizes and places a style

The build measures every row with the real font (through Windows GDI, the way RTSS draws it), using typical values for the live numbers. From that it works out the column widths for `{TAB}`, the size of each glass panel, and the gaps at the screen edges. You normally never set a size by hand.

- **Margin** is the gap to the screen edges the style is pinned to. RTSS itself can only keep a gap at the left and top edges, so for right and bottom anchors the build adds invisible padding to the text instead. That is also why `Glass` panels need `Anchor = 'TopLeft'`.
- **Width / Height** force a glass panel's size, in *symbols* (RTSS's unit of width, about 2/3 of the font height) and lines. Leave them at `0` unless you want several styles to share one panel size.
- **Live numbers** sit in fixed-width fields, so a value going from `99` to `100` never pushes the rest of the row along.

## Make your own style

1. Copy the style file closest to what you want, e.g. `styles\08-fps-only.psd1` to `styles\10-my-style.psd1`. The number only sets the menu order.
2. Change `Id` to something new, using lowercase letters, digits and dashes (e.g. `'my-style'`), and give it a `Name`.
3. Edit `Anchor`, `Size`, `Background` and `Rows`.
4. Add the `Id` to `Cycle` in `config\hud.config.psd1`. To give it its own hotkey, put it in `Favourites` too.
5. Run `install.bat`.

Every style also gets a stand-alone overlay, `ModernHUD-<id>.ovl`. You can open it in RTSS's Overlay Editor (RTSS > Setup > Plugins > OverlayEditor) to preview it and see the generated hypertext.

## Make your own theme

Open `themes\themes.psd1`, copy one theme block, rename it (letters only, e.g. `Ocean`) and change the colours. The header of that file explains what each of the 17 colours is used for. Colours are `'RRGGBB'`, or `'AARRGGBB'` with transparency (`AA` from `00` invisible to `FF` solid). Then set `Theme = 'Ocean'` in the config.

To change one or two colours of an existing theme, use `ColorOverrides` in the config instead:

```powershell
ColorOverrides = @{ Fps = 'FFFFFF'; Glass = 'C0000000' }
```

## How the hotkeys switch styles

RTSS's Hotkey Handler plugin has exactly **four** programmable overlay hotkeys, plus separate keys for hide/show and the framerate limiter. Ten styles don't fit into four keys, so the suite uses a trick:

- Each **favourite overlay** (`ModernHUD-Fav1.ovl` ... `Fav3.ovl`) contains every style in your `Cycle`, each as its own layer at its own screen position.
- A layer doesn't hold its text directly. It shows the **current line** of a page file (`<F=ModernHUD\fav1-04-text.txt>`).
- Every page file has one line per style. In each file, only the line for that layer's own turn has text; the others are empty. So on any given line number, exactly one style is visible.
- **Next style** (<kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>4</kbd>) sends RTSS's `NextTextLine` message to all layers at once. Every layer moves to its next line, which shows the next style. After the last style it wraps to the first.
- **Favourite 1 to 3** load `ModernHUD-Fav1..3.ovl`. Loading an overlay starts every layer at line 1, and each favourite's pages are arranged so that line 1 is that favourite.

Glass panels are layers too, with their own page files, so a panel is only drawn while its style is visible.

The hotkeys live in `RTSS\Plugins\Client\HotkeyHandler.cfg` (`OVM1`...`OVM4`, `OSDToggleHotkey`, `LimiterToggleHotkey`). The installer only changes those keys. Hotkeys are stored as `MMMMVVVV` hex: modifier bits (Shift 1, Ctrl 2, Alt 4) followed by the Windows key code, so <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>1</kbd> is `00030031`. You never need to write these yourself; the config takes plain text like `'Ctrl+Shift+1'`.

RTSS reads its plugin settings only when it starts. That's why the installer restarts RTSS.

## How automatic resolution scaling works

RTSS draws overlays in fixed pixels, so a HUD built for 4K looks oversized in a 1080p game. When `AutoScale = $true` and `FontSize = 'Auto'` in `config\hud.config.psd1`:

- `build.ps1` sets the master `.ovl` font to `-40` (4K) and builds five pre-scaled page-file sets under `ModernHUD\tiers\` (`720p`, `1080p`, `1200p`, `1440p`, `2160p`), scaling both the text (`<S=...>`) and glass panels (`<B=w,h,Rr>`).
- `install.ps1` copies `tools\Watch-Resolution.ps1` into `RTSS\Plugins\Client\Overlays\ModernHUD\`, registers it as a hidden logon scheduled task (`ModernHUD-ResolutionWatcher`), and starts it in the background.
- While RTSS is running, the watcher checks the foreground game's actual physical resolution (using `RTSSSharedMemoryV2`, `EnumDisplaySettings` for exclusive fullscreen, and `GetClientRect` for windowed/borderless) and copies the matching tier's page files into `ModernHUD\`. RTSS re-reads `<F=...>` files on its next refresh cycle (~500 ms), so the HUD resizes live without restarting RTSS or resetting your active style.
- To disable it and use a single fixed size, set `AutoScale = $false` (or a numeric `FontSize`) in `config\hud.config.psd1` and run `install.bat`. `uninstall.bat` stops and removes the watcher and its scheduled task.

## RTSS hypertext reference

Rows can contain raw RTSS hypertext alongside tokens. These are the tags the suite uses, as RTSS 7.3 implements them:

| Tag | Meaning |
| :--- | :--- |
| `<C=RRGGBB>` / `<C=AARRGGBB>` ... `<C>` | Text colour, then back to the default |
| `<C=c1,,max1,c2,min2,max2,c3,min3,(value,0)>` | Colour picked by a live value: `c1` below `max1`, `c2` between `min2` and `max2`, and so on. An empty min or max means "open ended". `value` is an RTSS counter (`FR`, `FT`, `FRAVG`, `FR10L`...) or a sensor written as a macro, e.g. `(%GPU1 temperature%,0)`. The last number is a flag: `0` switches between colours, `1` blends them |
| `<S=70>` / `<S=-70>` ... `<S>` | Text size in %. Positive sizes are drawn as superscript and negative ones as subscript, so small text sits above or below the big numbers, not on their baseline. Fine for short labels like `GB` or `MHz`; keep symbols that must line up with a number (`°C`, `%`, `/`) at full size |
| `<D>` ... `<D>` | Makes the current colour and size the defaults inside the block, so `<C>` and `<S>` return to them. The build adds this for styles whose `Size` isn't 100 |
| `<FR>`, `<FT>` | Framerate, frametime |
| `<FR10L>`, `<FR01L>`, `<FRAVG>`, `<FRMIN>`, `<FRMAX>` | 1% low, 0.1% low, average, minimum, maximum FPS |
| `<API>`, `<RES>`, `<TIME=%H:%M>` | Graphics API, resolution, clock |
| `%GPU%`, `%CPUShort%`, `%CPU%`, `%VRAM%`, `%RAM%`, `%Driver%` | Hardware names and sizes, filled in by RTSS (first GPU; `%GPU2%`, `%VRAM2%`... for the others; there is no `%GPU1%`) |
| `%Sensor name%` | A sensor's current value, e.g. `%GPU1 temperature%` |
| `<IF Source>` ... `<ELSE>` ... `<IF>` | Show the first part while the source is non-zero, otherwise the part after `<ELSE>` (optional). The `HOT` badges use it; the build gives each badge an `<ELSE>` of invisible padding so the layout doesn't shift |
| `<A=-3>\r` ... `<A>` | A field 3 symbols wide. Negative = right-aligned, positive = left-aligned. `\r` makes it use the current text size. Fields can't be nested |
| `<G=Frametime,-W,-H,margin,min,max,flags>` | Graph. Negative width/height are in symbols/lines, min/max in ms. `flags` `1` = filled, `0` = thin line |
| `<B=0,0,R10>` | Filled box covering the layer, with corners rounded by 10 pixels (the glass panels) |
| `\n` | New line. (RTSS's own `\t` jumps to fixed tab stops about 140 px apart; the `{TAB}` token lines columns up properly instead) |

Sensors come from RTSS's built-in hardware monitor (the HAL provider), so no other software is needed. The build adds only the sensors a style uses to each overlay. To use a sensor no token covers, write it as `%Name%` with a name from `Get-SourceCatalog` in `build.ps1`, or add it there. The build warns if a row uses a sensor it doesn't know.

The `.ovl`, `.cfg` and page files are Windows-1252 text. The build stops with a message if a row contains a character that encoding can't store, such as emoji or box-drawing lines.

## Troubleshooting

**The HUD doesn't appear at all**
- RTSS must be running (look for its icon in the system tray). Press <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>5</kbd> in case the HUD is hidden.
- In RTSS, check that *Show On-Screen Display* is on for the game (or the Global profile).
- In RTSS > Setup > Plugins, *OverlayEditor.dll* and *HotkeyHandler.dll* must be ticked. The installer ticks them, but you may have unticked them since.
- Some games with anti-cheat block all overlays.

**A dark box appears behind the HUD.** RTSS's own classic OSD background is on. The installer turns it off (`EnableBgnd`, `EnableFill` in `Profiles\Global`); re-run `install.bat` if it came back.

**The HUD shows integrated-GPU stats, or 0% GPU usage.** Set `GpuIndex = 2` in the config and re-run `install.bat`.

**Some values are blank.** The sensor isn't available on your hardware. GPU fan speed on laptops and CPU power on some Intel systems are common examples. Remove those tokens from the style. The 1% and 0.1% lows, average, minimum and maximum need a few seconds of gameplay before they appear.

**Text sticks out of a glass panel.** A value is longer than the build's typical sample (for example a very long GPU name you typed yourself). Shorten `GpuName` / `CpuName` in the config, or set `Width` (in symbols) in the style file.

**The text is too big or small.** With `AutoScale = $true` (the default), the HUD adjusts automatically for `720p`, `1080p`, `1200p`, `1440p` and `4K` games. To override it with a single fixed size, set `AutoScale = $false` and a numeric `FontSize` in the config (e.g. `-26`), or adjust `Size` in a single style.

**Why only the top-left styles have a glass background.** RTSS can keep a gap only from the left and top screen edges. Styles pinned to the centre, right or bottom get their gap from invisible padding in the text, and a background would cover that padding too, so the box would sit off-centre or touch the screen edge. Glass therefore needs `Anchor = 'TopLeft'`; the see-through styles have none.

**A unit like `°C` or `/` sits lower than its number.** It is in small text (`<S=-70>`), which RTSS draws as subscript. Put it at full size, as the built-in tokens do.

**A hotkey does nothing.** Another program (or another RTSS hotkey; the installer warns about those) may use the same keys. Pick different keys in the config and re-run `install.bat`. Hotkeys only work while RTSS is running.

**The installer stops with an error.** It names the setting or style that's wrong. Nothing in RTSS has been changed at that point. If `switch-hud.bat` caused it, run `switch-hud.bat -Reset`.

**I want my old settings back.** Run `uninstall.bat`. The full copies of your original files are also in `Backup_ModernHUD_<date>` inside the RTSS folder.

## For contributors

- `tests\Test-Build.ps1` builds every theme in a temporary copy of the repository and checks the generated files (section counts, sensors, page-file rotation, encoding, hotkey parsing, INI merging, config validation). Run it before committing:

  ```powershell
  powershell -ExecutionPolicy Bypass -File tests\Test-Build.ps1
  ```

- Keep every `.ps1`, `.psm1`, `.psd1` and `.bat` file plain ASCII. Windows PowerShell 5.1 reads files without a byte-order mark as ANSI, so other characters get garbled. Build the degree sign with `[char]0xB0`.
- Shared helpers (finding RTSS, INI editing, hotkey parsing) live in `lib\ModernHud.psm1`. Each function has comment-based help: `Get-Help Set-IniValues -Full` after `Import-Module .\lib\ModernHud.psm1`.
- Every script has help too: `Get-Help .\scripts\install.ps1 -Full`.
- `tools\Capture-Screenshots.ps1` is the end-to-end test. It starts RTSS's Desktop Overlay Host full screen, presses every hotkey, checks that each style appears in the right place, hides and shows, and saves a cropped screenshot of each style to `docs\screenshots`. Add `-Install` to install the current build first. It needs admin rights once (the overlay host runs elevated) and takes about a minute, during which you shouldn't touch the mouse or keyboard.
