# OBS Audio, Source Record & Desktop Audio Ducking Plan

Notes for verifying microphone gating and deciding on **Desktop Audio ducking** when streaming from a couch with TV speakers via [`obs\setup-obs-stream.bat`](../obs/setup-obs-stream.bat).

## 1. Current Verified Baseline

- **Mic filter chain (`Mic/Aux`):**
  1. `ModernHUD Noise Suppression` (RNNoise)
  2. `ModernHUD Noise Gate` (open `-32 dB`, close `-40 dB`)
  3. `ModernHUD Compressor` (`4:1`)
  4. `ModernHUD Limiter` (`-3 dB` ceiling)
- **Isolated webcam + mic recording (`ModernHUD Source Record`):**
  Saves a separate `.mkv` containing full-frame uncropped webcam video paired with **`Mic/Aux` only** (zero Desktop Audio). Because this track already excludes game audio, adding or skipping Desktop Audio ducking on the stream mix will **not** affect your separate edit/speech-recognition recording.
- **Desktop Audio ducking status:**
  **Not enabled yet** (`Desktop Audio` stays un-ducked by default until tested with real TV speakers from the couch).

## 2. Couch + TV Pre-Check (Required Before Pushing Ducking)

With **TV speakers** instead of headphones, enabling sidechain ducking without checking gate bleed first can cause a **"pumping / breathing" volume loop**:

```text
Loud TV audio opens Mic Noise Gate
  -> Sidechain ducks Desktop Audio
    -> TV gets quieter -> Mic Noise Gate closes
      -> Desktop Audio swells back up -> repeats
```

Before enabling Desktop Audio ducking in OBS or pushing ducking defaults into [`obs\setup-obs-stream.ps1`](../obs/setup-obs-stream.ps1), run this quick check in the real room:

1. Sit at your normal **couch** position with the **TV** at your usual gaming volume (including loud combat, gunfire, or dialogue).
2. Stay silent for 20-30 seconds and watch the **`Mic/Aux` meter** in OBS (or record a short unlisted test).
3. Decide based on what `Mic/Aux` does during loud TV scenes:
   - **Stays completely silent / gated between your speech:** Safe to enable gentle Desktop Audio ducking.
   - **Occasionally opens from TV speakers:** First tighten the gate (for example `-GateOpenDb -26 -GateCloseDb -34`) and re-check. If loud TV scenes still leak in, **skip automatic ducking** and instead lower the `Desktop Audio` mixer slider by `-6` to `-8 dB` permanently for zero pumping risk.

## 3. Planned Sidechain Ducking Settings (Post-Check)

Once couch TV gating is confirmed clean, the planned filter on `Desktop Audio` (`DesktopAudioDevice1`) is an OBS **Compressor** (`compressor_filter`) sidechained to `Mic/Aux` with gentle values (soft ~4-6 dB dip when speaking, without chopping cutscenes):

| Setting | Planned Value | Why |
| :--- | :--- | :--- |
| **Ratio** | `3:1` to `3.5:1` | Gentle dip rather than hard mute |
| **Threshold** | `-28 dB` to `-25 dB` | Triggers reliably on speech, ignores soft mic breath |
| **Attack** | `20 ms` | Smooth transition at the start of speech |
| **Release** | `350 ms` | Avoids choppy swelling between words |
| **Output Gain** | `0 dB` | Keeps normal game volume untouched when silent |
| **Sidechain/Ducking Source** | `Mic/Aux` | Keys only off your filtered mic |

When verified live on the couch, add this to [`obs\setup-obs-stream.ps1`](../obs/setup-obs-stream.ps1) with an opt-out switch (such as `-SkipAudioDucking`) and matching coverage in [`tests\Test-Build.ps1`](../tests/Test-Build.ps1).
