# =============================================================================
#  Style: Frametime Graph
# =============================================================================
#  FPS, frametime and lows above a live frametime line graph, on a glass
#  panel in the top-left corner. Spikes in the line are stutters.
#  Settings are explained in 01-panorama.psd1; tokens in styles\TOKENS.md.
# =============================================================================
@{
    Id          = 'graph'
    Name        = 'Frametime Graph'
    Description = 'Glass panel, top left: FPS, frametime, lows and a live frametime graph'

    Anchor     = 'TopLeft'
    Size       = 85
    Background = 'Glass'
    Margin     = 12
    Padding    = 12
    Width      = 0
    Height     = 0

    # The graph's height scale follows TargetFps in the config: a flat line
    # near the bottom is smooth, tall spikes are stutters.
    # {FT_GRAPH:24} = graph 24 symbols wide (a symbol is about 2/3 of the
    # font height). Change the number to resize; the panel follows.
    # {TAB} lines the frametime up with the 0.1% low below it.
    Rows = @(
        '{FPS_BIG}{TAB}{FT}'
        '{LOW1}{TAB}{LOW01}'
        '{FT_GRAPH:24}'
    )
}
