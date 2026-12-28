# OBS sound: two players on one couch

Two ways to set up the sound of a stream. Use one of them:

| Script | For |
| :--- | :--- |
| [`obs\setup-couch-audio.bat`](../obs/setup-couch-audio.bat) | two people in one room, the game on a TV or speaker: both mics, ducking, separate recording tracks. **This page.** |
| [`obs\setup-obs-stream.bat`](../obs/setup-obs-stream.bat) | one person: mic filters, webcam border, webcam recording, encoder settings. No ducking. It leaves microphones alone that the couch script has set up. |

## 1. Run it

Close OBS, then double-click `obs\setup-couch-audio.bat`. It finds OBS (installed or portable) and the current scene collection, makes a backup, and changes only the sound:

| Source | Filters, in this order |
| :--- | :--- |
| Each microphone | RNNoise > Noise Gate (open -28, close -34, attack 5, hold 300, release 250) > Compressor (5:1, -26 dB, attack **1 ms**, release 100, gain +11) > Limiter (-9 dB, release 80) |
| Game sound, fader -6 dB | one ducking Compressor per microphone (2:1, -28 dB, attack 20, release 400, Sidechain/Ducking Source = that mic) > Limiter (-9 dB, release 100) |
| Recording | track 1 everything, 2 mic 1, 3 mic 2, 4 game. The stream gets track 1 |

| Option | |
| :--- | :--- |
| `-Check` | only shows the microphones and game sources it finds, and their filters. OBS may be open |
| `-SplitStereoMic` | one receiver, one device, player 1 left and player 2 right: makes two microphones out of it |
| `-Mic "name 1,name 2"`, `-Game "name"` | pick sources by name |
| `-MicGainDb "3,-2"`, `-GateOpenDb -30`, `-GameFaderDb -8`, `-NoDucking` | other values. Running it again replaces the old ones |
| `-RawTracks` | for the sound test: also records the microphones without filters on tracks 5 and 6 (not on the stream) |
| `-Remove` | puts everything back |

If you rename a microphone in OBS, run the script again: OBS finds the ducking source by its name.

## 2. Set the levels (once, 2 minutes)

The numbers fit a microphone that peaks at **-15 to -10 dB** when you talk normally.

1. Filters of both mics off (the eye icons). Talk normally and look at the meter. Change the gain on the receiver or in Windows, not with the OBS fader. Both players the same; a shout stays under -3.
2. Only *Couch Noise Suppression* on, nobody talks, a loud fight on the TV. What the meter shows now is the **leak**. It should stay under **-34**. If not: turn the TV down or bring the microphones closer to the mouth. Only if that is not possible, open the gate later: `-GateOpenDb` = leak + 5.
3. All filters on. The game drops about 9 dB while somebody talks and comes back in half a second.

**Why the leak matters most.** Ducking changes only the game sound inside OBS; the TV in the room stays as loud as it is. Game sound that gets in through a microphone is not ducked at all, and when it is loud enough to open the gate, the stream's game sound dips although nobody talks.

## 3. Sound test (6 minutes, unlisted)

Run `obs\setup-couch-audio.bat -RawTracks` (plus your other options), and in OBS tick Settings > General > *Automatically record when streaming*. TV at the usual volume, the same during the whole test. Say the number out loud before each part.

| Part | Length | What |
| :--- | :--- | :--- |
| start | | clap three times |
| 1 | 20 s | nobody talks, game paused |
| 2 | 40 s | nobody talks, **loudest fight of the game** |
| 3 | 20 s | player 1 talks normally, game paused |
| 4 | 20 s | player 2 the same |
| 5 | 30 s | player 1 talks, game loud |
| 6 | 30 s | player 2 the same |
| 7 | 30 s | both talk at once, game loud |
| 8 | 15 s | both shout as after a win |
| 9 | 20 s | both talk quietly, game on |
| 10 | 2 min | play a normal round |

What a good result looks like: nothing at 0 dB in part 8, the game about 9 dB lower in parts 5 to 7 and not lower in part 2, no swallowed words in part 9, both voices equally loud in parts 3 and 4. Run the script again without `-RawTracks` afterwards.
