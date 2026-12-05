# =============================================================================
#  Style: Panorama
# =============================================================================
#  Two-row bar across the top centre of the screen showing every key stat:
#  framerate and lows, GPU, CPU, video memory and system memory.
#
#  HOW TO EDIT
#    Change a setting below, save, and run install.bat (or switch-hud.bat).
#    Tokens like {FPS} are explained in styles\TOKENS.md.
#
#  MAKE YOUR OWN STYLE
#    Copy this file to a new name such as 10-my-style.psd1, change Id and
#    Name, then add the Id to Cycle (and optionally Favourites) in
#    config\hud.config.psd1.
# =============================================================================
@{
    # Unique name used in config\hud.config.psd1 (Favourites and Cycle).
    # Lowercase letters, digits and dashes only.
    Id = 'panorama'

    # Display name shown in menus and in the RTSS hotkey list.
    Name = 'Panorama'

    # One-line description shown by switch-hud.bat.
    Description = 'Two-row bar, top centre: FPS, lows, GPU, CPU, VRAM, RAM'

    # Where the HUD sticks to the screen:
    #   TopLeft, TopCenter, TopRight, MiddleLeft, MiddleRight,
    #   BottomLeft, BottomCenter, BottomRight
    Anchor = 'TopCenter'

    # Size in percent of the base font (FontSize in the config). 100 = normal.
    Size = 100

    # 'None'  = text floats over the game, fully see-through
    # 'Glass' = rounded, semi-transparent panel behind the text. Works only
    #           with Anchor = 'TopLeft': RTSS cannot keep a gap between a
    #           panel and the right or bottom edge of the screen.
    Background = 'None'

    # Gap between the HUD and the screen edges it sticks to, in pixels.
    Margin = 4

    # Space between the glass panel's edge and the text, in pixels
    # (only used when Background = 'Glass').
    Padding = 0

    # Glass panel size. 0 = fit the text (recommended). To force a size, set
    # Width in RTSS "symbols" (one symbol is about 2/3 of the font height)
    # and Height in lines. Not used when Background = 'None'.
    Width  = 0
    Height = 0

    # The lines of text, top to bottom. {SEP} draws a thin divider. {TAB}
    # starts a new column: the build lines columns up across the rows, so the
    # dividers of both rows sit at the same place.
    Rows = @(
        # Row 1: live FPS, 1% low | GPU name, temp, load | CPU name, temp, load | VRAM used / total
        '{FPS_BIG}   {LOW1}{TAB}{SEP}{GPU_NAME}  {GPU_TEMP}  {GPU_LOAD}{HOT_GPU}{TAB}{SEP}{CPU_NAME}  {CPU_TEMP}  {CPU_LOAD}{HOT_CPU}{TAB}{SEP}{L:VRAM} {VRAM}'

        # Row 2: average, 0.1% low | GPU power, clock | CPU power, clock | RAM used / total
        '{AVG}   {LOW01}{TAB}{SEP}{L:PWR} {GPU_PWR}  {L:CLK} {GPU_CLK}{TAB}{SEP}{L:PWR} {CPU_PWR}  {L:CLK} {CPU_CLK}{TAB}{SEP}{L:RAM} {RAM}'
    )
}
