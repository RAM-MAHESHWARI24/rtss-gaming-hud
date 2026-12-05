# Style tokens

Each style file in this folder lists its HUD as `Rows`, one string per line of text on screen. Inside a row you write **tokens** in `{CURLY}` braces. When you run `install.bat` or `build.ps1`, each token is replaced with live RTSS data plus the colours from your chosen theme.

Anything that isn't a token is shown as typed: spaces, letters, and even raw RTSS hypertext tags such as `<C=FF0000>`.

Every live number sits in a fixed-width, right-aligned field (3 characters for most values, 2 for temperatures, 4 for clocks). So the text around a number does not move when it changes from `99` to `100`, and the units stay put.

## Framerate

| Token | Shows | Example |
|---|---|---|
| `{FPS}` | Live FPS, coloured by your target (normal / Warn below 90% / Hot below 50%) | `128 FPS` |
| `{FPS_BIG}` | Same, 130% size | **128** FPS |
| `{FPS_HUGE}` | Same, 200% size | **128** FPS |
| `{FPS_V}` | Just the coloured number | `128` |
| `{FPS_N}` | Just the number, with no colour of its own, so you can colour it with `{C:Name}` | `128` |
| `{LOW1}` / `{LOW1_V}` | 1% low with / without its label | `1% LOW 94` |
| `{LOW01}` / `{LOW01_V}` | 0.1% low with / without its label | `0.1% LOW 81` |
| `{AVG}` / `{AVG_V}` | Average FPS with / without its label | `AVG 127` |
| `{MIN_V}` / `{MAX_V}` | Minimum / maximum FPS this session | `61` |
| `{FT}` | Frametime | `7.8 ms` |
| `{FT_GRAPH}` | Filled frametime graph, 20 symbols wide, 2 lines tall | |
| `{FT_GRAPH:28}` | Same, 28 symbols wide (4 to 120) | |

The lows, average, minimum and maximum come from RTSS's own frame statistics. They stay blank for the first few seconds after a game starts.

The graph's scale goes from 0 to 2.5 times your target frame time (between 12 and 50 ms), so a smooth game fills about 40% of it and stutters stand out as spikes. A *symbol* is RTSS's unit of width, about 2/3 of the font height.

## GPU

| Token | Shows |
|---|---|
| `{GPU_NAME}` | GPU name (`GpuName` in the config; `Auto` lets RTSS fill it in, e.g. `RTX 4070`) |
| `{GPU_TEMP}` | Temperature, turns amber at `GpuWarn` and red at `GpuHot` |
| `{GPU_LOAD}` | Usage % |
| `{GPU_PWR}` | Power draw in watts |
| `{GPU_CLK}` | Core clock in MHz |
| `{GPU_MEMCLK}` | Memory clock in MHz |
| `{GPU_FAN}` | Fan speed % (many laptops report nothing here) |
| `{HOT_GPU}` | A red `HOT` badge, shown only while the GPU is at or above `GpuHot` |

A HOT badge keeps its room even while it is hidden, so nothing after it shifts when it appears. Put it where there is spare space, such as after a short name in a label column (see `04-corner-card.psd1`).

## CPU

| Token | Shows |
|---|---|
| `{CPU_NAME}` | CPU name (`CpuName` in the config; `Auto` lets RTSS fill in the short form, e.g. `R7 6800H`) |
| `{CPU_TEMP}` | Temperature, turns amber at `CpuWarn` and red at `CpuHot` |
| `{CPU_LOAD}` | Total usage % |
| `{CPU_PWR}` | Package power in watts |
| `{CPU_CLK}` | Clock in MHz |
| `{HOT_CPU}` | A red `HOT` badge, shown only while the CPU is at or above `CpuHot` |

## Memory

| Token | Shows |
|---|---|
| `{VRAM}` | `used / total GB` of video memory. Turns red at `VramFull` % |
| `{VRAM_PCT}` | Video memory used, in % |
| `{RAM}` | `used / total GB` of system memory |
| `{RAM_PCT}` | System memory used, in % |

## Info

| Token | Shows |
|---|---|
| `{API}` | Graphics API, e.g. `Direct3D12`, `Vulkan` |
| `{RES}` | Game resolution, e.g. `2560x1600` |
| `{TIME}` | Clock, `HH:MM` |

## Layout and colour

| Token | Does |
|---|---|
| `{SEP}` | A thin, semi-transparent divider between groups |
| `{TAB}` | Start the next column. The build measures every row and makes each column as wide as its widest cell, so the columns line up across all rows (used by Panorama, the cards and Thermal Watch) |
| `{L:TEXT}` | A small, muted caption, e.g. `{L:VRAM}` |
| `{DIM:TEXT}` | Text in the theme's `Dim` colour |
| `{C:Name}` ... `{/C}` | Any theme colour by name, e.g. `{C:Hot}ALERT{/C}` |
| `{S:70}` ... `{/S}` | Text size in %. Positive numbers sit at the top of the line, negative numbers (`{S:-70}`) sit on the baseline, which is best for units |
| `{GPU}` | The sensor prefix for your `GpuIndex`, e.g. `GPU1`. Lets you write raw sensor macros that keep working if someone changes `GpuIndex`: `%{GPU} temperature%` |
| `{DEG}` | The degree sign |

## Raw RTSS hypertext

Rows are RTSS hypertext, so every native tag works too. Some useful ones:

- `<FR>`: framerate, `<FT>`: frametime, `<API>`, `<RES>`
- `%CPU usage%`, `%RAM usage percent%`, `%{GPU} fan speed%`: any sensor the build knows about (see `Get-SourceCatalog` in `build.ps1`)
- `%GPU%`, `%CPUShort%`, `%CPU%`, `%VRAM%`, `%RAM%`, `%Driver%`: hardware names and sizes that RTSS fills in itself. For a second GPU use `%GPU2%`, `%VRAM2%` (there is no `%GPU1%`)

The build stops with a clear message if a row contains a token it doesn't know or a character Windows-1252 can't store (emoji, box-drawing lines).
