# =============================================================================
#  Style: Slim Bar
# =============================================================================
#  A single, compact line across the top centre. The essentials only.
#  Settings are explained in 01-panorama.psd1; tokens in styles\TOKENS.md.
# =============================================================================
@{
    Id          = 'slim-bar'
    Name        = 'Slim Bar'
    Description = 'One-line bar, top centre: FPS, 1% low, GPU, CPU, memory %'

    Anchor     = 'TopCenter'

    # Slightly smaller than the base font so the single line stays short.
    Size       = 90

    Background = 'None'
    Margin     = 4
    Padding    = 0
    Width      = 0
    Height     = 0

    Rows = @(
        '{FPS}   {LOW1}{SEP}{GPU_NAME} {GPU_TEMP} {GPU_LOAD}{HOT_GPU}{SEP}{CPU_NAME} {CPU_TEMP} {CPU_LOAD}{HOT_CPU}{SEP}{L:VRAM} {VRAM_PCT}   {L:RAM} {RAM_PCT}'
    )
}
