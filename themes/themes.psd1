# =============================================================================
#  RTSS Modern HUD Suite - colour themes
# =============================================================================
#
#  Pick a theme in config\hud.config.psd1 (Theme = 'Arctic'), or run:
#      .\switch-hud.ps1 -Theme Neon
#
#  HOW COLOURS ARE WRITTEN
#    'RRGGBB'    solid colour, e.g. 'FF0000' is pure red
#    'AARRGGBB'  colour with transparency; AA = 00 (invisible) .. FF (solid)
#                e.g. 'B0000000' is black at about 70% opacity
#
#  WHAT EACH COLOUR IS USED FOR
#    Fps      the big live framerate number (when FPS is at or near target)
#    Low      1% low and 0.1% low framerates
#    Avg      average framerate
#    Gpu      GPU name and GPU values while temperature is normal
#    Cpu      CPU name and CPU values while temperature is normal
#    Vram     video memory readout
#    Ram      system memory readout
#    Label    small captions such as "GPU", "PWR", "AVG"
#    Value    neutral numbers (power, clocks, frametime)
#    Unit     small unit text such as "FPS", "W", "MHz"
#    Divider  the thin separator between groups (keep it semi-transparent)
#    Warn     "getting warm / below target" colour
#    Hot      "throttling / far below target" colour, also the HOT badge
#    Graph    frametime graph line
#    Glass    background panel of card-style HUDs (keep it semi-transparent)
#    Edge     reserved for a panel outline (not used by the built-in styles)
#    Dim      the Stealth style's low-key text
#
#  ADD YOUR OWN THEME
#    Copy one block below, rename it (letters only, e.g. 'Ocean'), change the
#    colours, then set Theme = 'Ocean' in config\hud.config.psd1.
#    Every theme must define all 17 colours listed above.
# =============================================================================
@{
    # Ice-blue framerate, NVIDIA-style green GPU, azure CPU. The original look.
    Arctic = @{
        Fps     = '00E5FF'
        Low     = '88FF20'
        Avg     = '20B8FF'
        Gpu     = '76E000'
        Cpu     = '20B8FF'
        Vram    = '76E000'
        Ram     = '20B8FF'
        Label   = '7FA7C4'
        Value   = 'E6F2FF'
        Unit    = '9FB8CC'
        Divider = '6060A0D0'
        Warn    = 'FFB800'
        Hot     = 'FF3B3B'
        Graph   = '00E5FF'
        Glass   = 'B0081018'
        Edge    = '4000E5FF'
        Dim     = 'A0B8C8D8'
    }

    # Cyberpunk: acid green and hot magenta.
    Neon = @{
        Fps     = '39FF14'
        Low     = 'FF2BD6'
        Avg     = '00F0FF'
        Gpu     = '39FF14'
        Cpu     = '00F0FF'
        Vram    = '39FF14'
        Ram     = '00F0FF'
        Label   = '9A8CC8'
        Value   = 'F2F2FF'
        Unit    = 'A99CD6'
        Divider = '60B04DFF'
        Warn    = 'FFD60A'
        Hot     = 'FF2E63'
        Graph   = 'FF2BD6'
        Glass   = 'B80D0618'
        Edge    = '50FF2BD6'
        Dim     = 'A0C8B8E8'
    }

    # Tactical amber, like a cockpit display.
    Amber = @{
        Fps     = 'FFB000'
        Low     = 'FFD580'
        Avg     = 'FFC94D'
        Gpu     = 'FFB000'
        Cpu     = 'FF8C2B'
        Vram    = 'FFB000'
        Ram     = 'FF8C2B'
        Label   = 'B8956A'
        Value   = 'FFF1DC'
        Unit    = 'C9A87A'
        Divider = '60FFB000'
        Warn    = 'FFE066'
        Hot     = 'FF4040'
        Graph   = 'FFB000'
        Glass   = 'B8140E06'
        Edge    = '50FFB000'
        Dim     = 'A0E0C8A0'
    }

    # Soft violet and aqua.
    Violet = @{
        Fps     = 'C77DFF'
        Low     = '7CF5FF'
        Avg     = 'E0AAFF'
        Gpu     = 'B388FF'
        Cpu     = '7CF5FF'
        Vram    = 'B388FF'
        Ram     = '7CF5FF'
        Label   = '9A8CB8'
        Value   = 'F4EEFF'
        Unit    = 'B3A6D1'
        Divider = '60C77DFF'
        Warn    = 'FFC857'
        Hot     = 'FF4D6D'
        Graph   = 'C77DFF'
        Glass   = 'B8100A1C'
        Edge    = '50C77DFF'
        Dim     = 'A0D0C0E8'
    }

    # Clean white on black. Colour only appears for warnings.
    Mono = @{
        Fps     = 'FFFFFF'
        Low     = 'D0D0D0'
        Avg     = 'E8E8E8'
        Gpu     = 'FFFFFF'
        Cpu     = 'FFFFFF'
        Vram    = 'E0E0E0'
        Ram     = 'E0E0E0'
        Label   = '9A9A9A'
        Value   = 'FFFFFF'
        Unit    = 'B0B0B0'
        Divider = '60FFFFFF'
        Warn    = 'FFC400'
        Hot     = 'FF4444'
        Graph   = 'FFFFFF'
        Glass   = 'B0000000'
        Edge    = '40FFFFFF'
        Dim     = 'A0C0C0C0'
    }
}
