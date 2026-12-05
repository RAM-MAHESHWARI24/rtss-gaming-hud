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
    # A small table: {TAB} starts the value column, which the build lines up
    # across all rows. HOT badges go last so they don't shift the columns.
    Rows = @(
        '{GPU_NAME}{TAB}{GPU_TEMP}  {GPU_LOAD}  {GPU_PWR}  {GPU_CLK}{HOT_GPU}'
        '{CPU_NAME}{TAB}{CPU_TEMP}  {CPU_LOAD}  {CPU_PWR}  {CPU_CLK}{HOT_CPU}'
        '{L:VRAM}{TAB}{VRAM}'
        '{L:RAM}{TAB}{RAM}'
        '{L:FPS}{TAB}{FPS}'
    )
}
