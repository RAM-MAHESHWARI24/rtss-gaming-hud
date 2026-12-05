# =============================================================================
#  Style: Corner Card
# =============================================================================
#  A rounded glass panel in the top-left corner with one stat per row and
#  the values lined up in a column.
#  Settings are explained in 01-panorama.psd1; tokens in styles\TOKENS.md.
# =============================================================================
@{
    Id          = 'corner-card'
    Name        = 'Corner Card'
    Description = 'Glass card, top left, one stat per row with aligned values'

    Anchor     = 'TopLeft'
    Size       = 85

    # A semi-transparent rounded panel (theme colour "Glass") behind the text.
    Background = 'Glass'

    # 12 px gap from the screen corner, 12 px of padding inside the panel.
    Margin     = 12
    Padding    = 12

    # 0 = automatic. If the panel is too narrow or too wide for your
    # hardware names, set Width to a number of characters, e.g. 26.
    Width      = 0
    Height     = 0

    # {TAB} moves to the value column, so every value starts at the same x.
    Rows = @(
        '{L:FPS}{TAB}{FPS_BIG}'
        '{L:1% / 0.1% LOW}{TAB}{LOW1_V}{C:Unit}  /  {/C}{LOW01_V}'
        '{L:FRAMETIME}{TAB}{FT}'
        '{GPU_NAME}{TAB}{GPU_TEMP}   {GPU_LOAD}   {GPU_PWR}{HOT_GPU}'
        '{CPU_NAME}{TAB}{CPU_TEMP}   {CPU_LOAD}   {CPU_PWR}{HOT_CPU}'
        '{L:VRAM}{TAB}{VRAM}'
        '{L:RAM}{TAB}{RAM}'
    )
}
