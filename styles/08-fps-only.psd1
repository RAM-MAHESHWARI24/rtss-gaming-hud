# =============================================================================
#  Style: FPS Only
# =============================================================================
#  Just a big framerate and its 1% low in the top-right corner. Ideal for
#  competitive games where you want as little on screen as possible.
#  Settings are explained in 01-panorama.psd1; tokens in styles\TOKENS.md.
# =============================================================================
@{
    Id          = 'fps-only'
    Name        = 'FPS Only'
    Description = 'Top right: large FPS with its 1% low underneath'

    Anchor     = 'TopRight'
    Size       = 100
    Background = 'None'
    Margin     = 10
    Padding    = 0
    Width      = 0
    Height     = 0

    Rows = @(
        '{FPS_BIG}'
        '{LOW1}'
    )
}
