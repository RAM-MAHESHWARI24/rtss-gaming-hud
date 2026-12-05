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

    # 0 = the panel fits the text. To force a size, set Width in RTSS
    # "symbols" (about 2/3 of the font height each), e.g. 24, and Height
    # in lines.
    Width      = 0
    Height     = 0

    # {TAB} moves to the value column, so every value starts at the same x.
    # The HOT badges sit after the hardware names: that column is as wide
    # as its longest label ("1% / 0.1% LOW"), so there is room for them
    # there without making the panel wider.
    Rows = @(
        '{L:FPS}{TAB}{FPS_BIG}'
        '{L:1% / 0.1% LOW}{TAB}{LOW1_V}{C:Unit}  /  {/C}{LOW01_V}'
        '{L:FRAMETIME}{TAB}{FT}'
        '{GPU_NAME}{HOT_GPU}{TAB}{GPU_TEMP}   {GPU_LOAD}   {GPU_PWR}'
        '{CPU_NAME}{HOT_CPU}{TAB}{CPU_TEMP}   {CPU_LOAD}   {CPU_PWR}'
        '{L:VRAM}{TAB}{VRAM}'
        '{L:RAM}{TAB}{RAM}'
    )
}
