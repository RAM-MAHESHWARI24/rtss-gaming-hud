# =============================================================================
#  Style: Graph Dashboard
# =============================================================================
#  The Corner Card stats with a live frametime graph underneath: FPS, lows,
#  frametime, GPU, CPU, VRAM and RAM in one glass panel, top left.
#  Settings are explained in 01-panorama.psd1; tokens in styles\TOKENS.md.
# =============================================================================
@{
    Id          = 'graph-plus'
    Name        = 'Graph Dashboard'
    Description = 'Glass panel, top left: every stat plus a live frametime graph'

    Anchor     = 'TopLeft'
    Size       = 85
    Background = 'Glass'
    Margin     = 12
    Padding    = 12
    Width      = 0
    Height     = 0

    # Same rows as the Corner Card; the last row is the graph. Change 24 to
    # make the graph wider or narrower (in symbols).
    Rows = @(
        '{L:FPS}{TAB}{FPS_BIG}'
        '{L:1% / 0.1% LOW}{TAB}{LOW1_V}{C:Unit}  /  {/C}{LOW01_V}'
        '{L:FRAMETIME}{TAB}{FT}'
        '{GPU_NAME}{HOT_GPU}{TAB}{GPU_TEMP}   {GPU_LOAD}   {GPU_PWR}'
        '{CPU_NAME}{HOT_CPU}{TAB}{CPU_TEMP}   {CPU_LOAD}   {CPU_PWR}'
        '{L:VRAM}{TAB}{VRAM}'
        '{L:RAM}{TAB}{RAM}'
        '{FT_GRAPH:24}'
    )
}
