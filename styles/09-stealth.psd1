# =============================================================================
#  Style: Stealth
# =============================================================================
#  A tiny, dim readout in the bottom-right corner that you only notice when
#  you look for it. Uses the theme's "Dim" colour; temperatures still turn
#  amber and red when hot.
#  Settings are explained in 01-panorama.psd1; tokens in styles\TOKENS.md.
# =============================================================================
@{
    Id          = 'stealth'
    Name        = 'Stealth'
    Description = 'Bottom right: tiny, dim FPS and temperatures'

    Anchor     = 'BottomRight'
    Size       = 70
    Background = 'None'
    Margin     = 8
    Padding    = 0
    Width      = 0
    Height     = 0

    # <FR> is the raw RTSS framerate tag. {DIM:...} paints text in the Dim colour.
    Rows = @(
        '{C:Dim}<FR>{S:-70} FPS{/S}{/C}   {GPU_TEMP}   {CPU_TEMP}'
    )
}
