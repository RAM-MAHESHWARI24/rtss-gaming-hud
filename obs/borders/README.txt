OBS Webcam Border Overlays
===========================

Open preview.png to see the 5 built-in border styles side by side:
  1. CyberHUD        - Segmented sci-fi ring with radar ticks & corner brackets
  2. NeonPulse       - Dual neon glow ring with orbital arcs & glowing nodes
  3. TacticalChamfer - Octagonal chamfered esports frame with corner chevrons
  4. GlassCard       - Rounded-square HUD glass bezel matching RTSS Corner Card
  5. MinimalRing     - Clean thin gradient ring & drop shadow

Each built-in style renders natively at your OBS canvas resolution and matches
your RTSS Modern HUD colour theme (Arctic, Neon, Amber, Violet, Mono, or custom).

Using Your Own Custom PNG Border
--------------------------------
Drop any transparent PNG overlay into this folder (obs\borders\), e.g.:
  MyStreamBorder.png

When you run obs\setup-obs-stream.bat, it appears automatically in the border
picker menu (or pass -BorderStyle MyStreamBorder.png).

Optional custom mask: if your frame is not circular, place a matching black
and white mask beside it named MyStreamBorder.mask.png (white = visible cam,
black = transparent).
