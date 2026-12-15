# =============================================================================
#  RTSS Modern HUD Suite - YOUR SETTINGS
# =============================================================================
#
#  This is the one file you edit to personalise the HUD.
#
#  HOW TO EDIT
#    1. Open this file in any text editor (Notepad is fine).
#    2. Change the values after the "=" signs. Keep the quotes around text.
#       Lines starting with # are comments and are ignored.
#    3. Save, then run install.bat again (or switch-hud.bat). The installer
#       rebuilds the HUD from this file and restarts RTSS for you.
#
#  QUICK CHANGES WITHOUT EDITING
#    switch-hud.bat opens a menu for theme, favourites, start style and FPS
#    cap. It saves your choices to config\hud.config.local.psd1, which
#    overrides this file and is never overwritten by updates.
#
#  IF SOMETHING BREAKS
#    The installer stops with a message that names the bad setting. You can
#    always restore this file from GitHub or delete hud.config.local.psd1.
# =============================================================================
@{
    # -------------------------------------------------------------------------
    #  HARDWARE NAMES SHOWN ON THE HUD
    # -------------------------------------------------------------------------

    # Text shown before the GPU stats.
    #   'Auto'  = let RTSS fill in your GPU name, shortened (e.g. "RTX 3070",
    #             "RX 7800 XT"). This works on every PC without editing.
    #   anything else is shown as typed, e.g. 'RTX 4080 SUPER' or 'GPU'.
    GpuName = 'Auto'

    # Text shown before the CPU stats.
    #   'Auto'      = full short name from RTSS, e.g. "Ryzen 7 6800H", "i7-13700H"
    #   'AutoShort' = extra compact, e.g. "R7 6800H"
    #   anything else is shown as typed, e.g. 'CPU'.
    CpuName = 'AutoShort'

    # Which GPU to read sensors from. 1 = first GPU RTSS detects.
    # Gaming laptops often have two GPUs. If the HUD shows 0% GPU usage while
    # gaming, or a GPU name you don't recognise, set this to 2.
    GpuIndex = 1

    # -------------------------------------------------------------------------
    #  FONT
    # -------------------------------------------------------------------------

    # Any font installed in Windows. Bahnschrift ships with Windows 10/11 and
    # reads well at a glance. Other good picks: 'Segoe UI Semibold', 'Consolas'.
    FontFace = 'Bahnschrift'

    # Text height. 'Auto' picks from your screen height:
    #   1080p -> -22   1200p -> -26   1440p/1600p -> -32   4K -> -40
    # Or set a number yourself. Negative numbers are normal here; -32 is
    # bigger than -22. Each style can scale itself up or down from this.
    FontSize = 'Auto'

    # Automatically scale the HUD to match each running game's resolution
    # (720p, 1080p, 1200p, 1440p, 4K). Uses a tiny background watcher that
    # detects the active game's resolution and swaps the HUD size live without
    # restarting RTSS. Only applies when FontSize = 'Auto'.
    AutoScale = $true

    # 400 = regular, 600 = semi-bold, 700 = bold.
    FontWeight = 700

    # -------------------------------------------------------------------------
    #  COLOURS
    # -------------------------------------------------------------------------

    # Colour theme: 'Arctic', 'Neon', 'Amber', 'Violet' or 'Mono'.
    # Themes live in themes\themes.psd1, where you can also add your own.
    Theme = 'Arctic'

    # Change single colours of the chosen theme without making a new theme.
    # Use any colour name from themes\themes.psd1. Examples:
    #   ColorOverrides = @{ Fps = 'FFFFFF'; Glass = 'C0000000' }
    ColorOverrides = @{}

    # -------------------------------------------------------------------------
    #  WARNING COLOURS
    # -------------------------------------------------------------------------

    # Your usual framerate target. FPS turns the Warn colour below 90% of
    # this and the Hot colour below 50%.
    #   'Auto' = use the framerate limit set in RTSS (60 if none is set)
    #   or a number, e.g. 144
    TargetFps = 'Auto'

    # Temperatures in degrees Celsius. At "Warn" the number turns amber;
    # at "Hot" it turns red and a HOT badge appears.
    # Laptop GPUs usually throttle around 85-87 C, desktop GPUs around 83 C.
    # Most CPUs are designed to run up to 95-100 C.
    Thresholds = @{
        GpuWarn  = 75
        GpuHot   = 85
        CpuWarn  = 80
        CpuHot   = 90
        VramFull = 95   # percent of video memory in use before VRAM turns red
    }

    # Show the small "HOT" badge next to an overheating GPU or CPU.
    ShowHotBadges = $true

    # How often the numbers refresh, in milliseconds. 500 = twice a second.
    RefreshMs = 500

    # -------------------------------------------------------------------------
    #  STYLES AND SWITCHING
    # -------------------------------------------------------------------------
    #
    #  Style names (each is a file in the styles folder):
    #    panorama      two-row bar, top centre (all key stats)
    #    panorama-xl   the same bar, larger, for 4K or couch gaming
    #    slim-bar      one-row bar, top centre
    #    corner-card   glass card, top left, one stat per row
    #    graph         FPS plus a live frametime graph, top left
    #    graph-plus    every stat plus the frametime graph, top left
    #    thermal       temperatures, power and clocks, top right
    #    benchmark     average, minimum, maximum and lows, top left
    #    fps-only      just the framerate, top right
    #    stealth       tiny and dim, bottom right

    # The three styles you can jump to directly (hotkeys Favourite1..3).
    # The HUD starts on the first one.
    Favourites = @('panorama', 'corner-card', 'fps-only')

    # Every style the "Next style" hotkey steps through, in this order.
    # Remove a name to skip that style. Your favourites must be in this list.
    Cycle = @(
        'panorama'
        'panorama-xl'
        'slim-bar'
        'corner-card'
        'graph'
        'graph-plus'
        'thermal'
        'benchmark'
        'fps-only'
        'stealth'
    )

    # -------------------------------------------------------------------------
    #  HOTKEYS
    # -------------------------------------------------------------------------
    #
    #  Write each as modifiers plus one key, joined with "+".
    #    Modifiers: Ctrl, Shift, Alt (at least one is required)
    #    Keys:      A-Z, 0-9, F1-F24, Num0-Num9, Home, End, PageUp, PageDown,
    #               Insert, Delete, Left, Right, Up, Down,
    #               and the symbol keys  , . / ; ' [ ] \ - = `
    #  Use 'None' to turn a hotkey off.
    #
    #  RTSS has only four programmable overlay hotkeys (Favourite1-3 and
    #  NextStyle use them). HideShow and Limiter use separate built-in slots.
    #  RTSS does not block the keys from reaching your game, so avoid
    #  combinations your games use.
    Hotkeys = @{
        Favourite1 = 'Ctrl+Shift+1'   # jump to the first style in Favourites
        Favourite2 = 'Ctrl+Shift+2'   # jump to the second
        Favourite3 = 'Ctrl+Shift+3'   # jump to the third
        NextStyle  = 'Ctrl+Shift+4'   # step to the next style in Cycle
        HideShow   = 'Ctrl+Shift+5'   # hide / show the whole HUD
        Limiter    = 'Ctrl+Shift+L'   # turn the RTSS framerate limiter on / off
    }
}
