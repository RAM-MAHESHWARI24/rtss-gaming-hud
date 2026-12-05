# =============================================================================
#  Style: Thermal Watch
# =============================================================================
#  Temperatures, load, power and clocks for GPU and CPU in the top-right
#  corner. Useful for spotting thermal throttling on laptops.
#  Settings are explained in 01-panorama.psd1; tokens in styles\TOKENS.md.
# =============================================================================
@{
    Id          = 'thermal'
    Name        = 'Thermal Watch'
    Description = 'Top right: GPU and CPU temperature, load, power, clocks and memory'

    Anchor     = 'TopRight'
    Size       = 85
    Background = 'None'
    Margin     = 10
    Padding    = 0
    Width      = 0
    Height     = 0

    # Lines are right-aligned because the HUD hugs the right edge.
    Rows = @(
        '{GPU_NAME}   {GPU_TEMP}{HOT_GPU}   {GPU_LOAD}   {GPU_PWR}   {GPU_CLK}'
        '{CPU_NAME}   {CPU_TEMP}{HOT_CPU}   {CPU_LOAD}   {CPU_PWR}   {CPU_CLK}'
        '{L:VRAM} {VRAM}   {L:RAM} {RAM}'
        '{FPS}'
    )
}
