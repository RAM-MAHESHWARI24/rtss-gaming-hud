# Style tokens

Each style file in this folder lists its HUD as `Rows`, one string per line of text on screen. Inside a row you write **tokens** in `{CURLY}` braces. When you run `install.bat` or `build.ps1`, each token is replaced with live RTSS data plus the colours from your chosen theme.

Anything that isn't a token is shown as typed: spaces, letters, and even raw RTSS hypertext tags such as `<C=FF0000>`.

## Framerate

| Token | Shows | Example |
|---|---|---|
| `{FPS}` | Live FPS, coloured by your target (normal / Warn below 90% / Hot below 50%) | `128 FPS` |
| `{FPS_BIG}` | Same, 130% size | **128** FPS |
| `{FPS_HUGE}` | Same, 200% size | **128** FPS |
| `{FPS_V}` | Just the coloured number | `128` |
| `{LOW1}` / `{LOW1_V}` | 1% low with / without its label | `1% LOW 94` |
| `{LOW01}` / `{LOW01_V}` | 0.1% low with / without its label | `0.1% LOW 81` |
| `{AVG}` / `{AVG_V}` | Average FPS with / without its label | `AVG 127` |
| `{MIN_V}` / `{MAX_V}` | Minimum / maximum FPS this session | `61` |
| `{FT}` | Frametime | `7.8 ms` |
| `{FT_GRAPH}` | Frametime line graph, 20 characters wide, 2 rows tall | |
| `{FT_GRAPH:28}` | Same, 28 characters wide | |

The lows, average, minimum and maximum come from RTSS's own frame statistics. They stay blank for the first few seconds after a game starts.

## GPU

| Token | Shows |
|---|---|
| `{GPU_NAME}` | GPU name (`GpuName` in the config; `Auto` lets RTSS fill it in) |
| `{GPU_TEMP}` | Temperature, turns amber at `GpuWarn` and red at `GpuHot` |
| `{GPU_LOAD}` | Usage % |
| `{GPU_PWR}` | Power draw in watts |
| `{GPU_CLK}` | Core clock in MHz |
| `{GPU_MEMCLK}` | Memory clock in MHz |
| `{GPU_FAN}` | Fan speed % (many laptops report nothing here) |
| `{HOT_GPU}` | A red `HOT` badge, shown only while the GPU is at or above `GpuHot` |

## CPU

| Token | Shows |
|---|---|
| `{CPU_NAME}` | CPU name (`CpuName` in the config) |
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
| `{API}` | Graphics API, e.g. `D3D12`, `Vulkan` |
| `{RES}` | Game resolution, e.g. `2560x1600` |
| `{TIME}` | Clock, `HH:MM` |

## Layout and colour

| Token | Does |
|---|---|
| `{SEP}` | A thin, semi-transparent divider between groups |
| `{TAB}` | Jump to the next column. RTSS lines columns up across all rows of the style (used by the card styles) |
| `{L:TEXT}` | A small, muted caption, e.g. `{L:VRAM}` |
| `{DIM:TEXT}` | Text in the theme's `Dim` colour |
| `{C:Name}` ... `{/C}` | Any theme colour by name, e.g. `{C:Hot}ALERT{/C}` |
| `{S:70}` ... `{/S}` | Text size in %. Positive numbers sit at the top of the line, negative numbers (`{S:-70}`) sit on the baseline, which is best for units |
| `{GPU}` | The sensor prefix for your `GpuIndex`, e.g. `GPU1`. Lets you write raw sensor macros that keep working if someone changes `GpuIndex`: `%{GPU} temperature%` |
| `{DEG}` | The degree sign |

## Raw RTSS hypertext

Rows are RTSS hypertext, so every native tag works too. Two useful ones:

- `<FR>`: framerate, `<FT>`: frametime, `<API>`, `<RES>`
- `%CPU usage%`, `%RAM usage percent%`, `%{GPU} fan speed%`: any sensor the build knows about (see `Get-SourceCatalog` in `build.ps1`)

The build stops with a clear message if a row contains a token it doesn't know or a character Windows-1252 can't store (emoji, box-drawing lines).
