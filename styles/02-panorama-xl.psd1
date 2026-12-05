# =============================================================================
#  Style: Panorama XL
# =============================================================================
#  The Panorama bar at 130% size, for 4K screens, TVs and couch gaming.
#  Settings are explained in 01-panorama.psd1; tokens in styles\TOKENS.md.
# =============================================================================
@{
    Id          = 'panorama-xl'
    Name        = 'Panorama XL'
    Description = 'The Panorama bar at 130% size for 4K and couch gaming'

    Anchor     = 'TopCenter'

    # 130 = 30% bigger than the base font. Try 115 or 150 if you like.
    Size       = 130

    Background = 'None'
    Margin     = 6
    Padding    = 0
    Width      = 0
    Height     = 0

    Rows = @(
        '{FPS_BIG}   {LOW1}{TAB}{SEP}{GPU_NAME}  {GPU_TEMP}  {GPU_LOAD}{HOT_GPU}{TAB}{SEP}{CPU_NAME}  {CPU_TEMP}  {CPU_LOAD}{HOT_CPU}{TAB}{SEP}{L:VRAM} {VRAM}'
        '{AVG}   {LOW01}{TAB}{SEP}{L:PWR} {GPU_PWR}  {L:CLK} {GPU_CLK}{TAB}{SEP}{L:PWR} {CPU_PWR}  {L:CLK} {CPU_CLK}{TAB}{SEP}{L:RAM} {RAM}'
    )
}
