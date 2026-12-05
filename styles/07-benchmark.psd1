# =============================================================================
#  Style: Benchmark
# =============================================================================
#  Everything you need to compare runs: live, average, minimum and maximum
#  FPS, 1% and 0.1% lows, frametime, graphics API and resolution.
#  Settings are explained in 01-panorama.psd1; tokens in styles\TOKENS.md.
#
#  TIP: lows, average, min and max are collected by RTSS since the game
#  started. Restart the game for a clean run.
# =============================================================================
@{
    Id          = 'benchmark'
    Name        = 'Benchmark'
    Description = 'Glass card, top left: live/avg/min/max FPS, lows, frametime, API, resolution'

    Anchor     = 'TopLeft'
    Size       = 85
    Background = 'Glass'
    Margin     = 12
    Padding    = 12
    Width      = 0
    Height     = 0

    Rows = @(
        '{L:FPS}{TAB}{FPS_BIG}'
        '{L:AVERAGE}{TAB}{AVG_V}'
        '{L:MIN / MAX}{TAB}{MIN_V}{C:Unit}  /  {/C}{MAX_V}'
        '{L:1% LOW}{TAB}{LOW1_V}'
        '{L:0.1% LOW}{TAB}{LOW01_V}'
        '{L:FRAMETIME}{TAB}{FT}'
        '{L:API}{TAB}{API}   {RES}'
    )
}
