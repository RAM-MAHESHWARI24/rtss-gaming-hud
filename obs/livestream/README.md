# Livestream scenes with up to four cameras

A Python script that builds a new OBS scene collection for streaming with friends: your webcam and up to three people
from a video call, each as a round camera with a ring and a name, on top of the game. It is separate from
`add-obs-scene.bat`, which adds one simple scene to the collection you already have.
It has its own voice filters and webcam recording, so don't run `setup-obs-stream.bat` (for a setup you already have) on
this collection.

You get three scenes:

| Scene | Shows |
|---|---|
| **PC game** | A browser game in its own window, up to four cameras, and a hidden *Whole screen* source for everything else |
| **Phone game** | A phone mirrored with [scrcpy](https://github.com/Genymobile/scrcpy), you and one friend |
| **Phone game solo** | The phone and you. The call can't be heard here |

- The game picture is never cropped. If it isn't 16:9 it gets bars.
- Each person is one block. Move, resize or hide it in one go. If a friend's camera freezes, open their block and show *cam off*.
- Voices get noise suppression (your mic), a compressor and a limiter, so quiet and loud people are about even.
- Recordings keep the sounds apart: track 1 is the stream, 2 your mic, 3 the call, 4 the game.

## Set up

You need Windows, OBS 31 or newer, Python 3.10 or newer, and a 1920x1080 canvas.

1. In OBS, open **Tools > WebSocket Server Settings** and switch the server on.
2. In this folder run:

   ```
   pip install -r requirements.txt
   copy config.example.json config.json
   python livestream.py art
   python livestream.py scenes
   python livestream.py check
   ```

3. Optional: `python livestream.py settings` makes a streaming profile with the encoder and bitrate from `config.json`.
   Add your stream key yourself in **Settings > Stream**.
4. Optional: close OBS and run `python livestream.py group`. The camera blocks become real OBS groups and leave the
   Scenes list. Nothing moves on screen.

Your own scenes, collections and profiles are not changed. To remove this one, pick another collection in OBS, then
**Scene Collection > Remove**.

## Before you go live

- `launchers\call_window.bat` opens the call in its own Brave profile and `launchers\game_window.bat` opens the game in
  its own Edge profile. Both keep drawing while another window covers them; a normal browser window can go black.
- OBS finds these windows by program. Keep Brave for the call and Edge for the game, or change `call_window` and
  `game_window`.
- Friends' cameras are cut out of the call window. The `crop` values fit a 1920x1008 window with one friend in the
  middle. For your call, adjust **Square crop** in the filters of *P2 cam*, *P3 cam* and *P4 cam*.
- *Whole screen* shows everything on your display, notifications too. Turn on Do Not Disturb first.

## config.json

| Setting | Meaning |
|---|---|
| `obs_dir` | OBS settings folder. Empty = `%APPDATA%\obs-studio` |
| `websocket` | Address and port. The password is read from OBS's settings |
| `collection`, `profile` | Names of the new scene collection and profile |
| `webcam` | Part of the webcam's name. Empty = the first one, `none` = a grey placeholder |
| `people` | One to four. The first is always `ME`. `crop` = left, right, top, bottom in the call window |
| `call_window`, `game_window`, `phone_window` | `title:class:program`, as OBS writes it |
| `game_volume` | 0 to 1 |
| `record_webcam_to` | A folder: also record the webcam alone, without the circle. Needs the [Source Record](https://obsproject.com/forum/resources/source-record.1285/) plugin |
| `encoder` | `obs_x264` (processor), `obs_nvenc_h264_tex` (NVIDIA), `obs_qsv11_v2` (Intel), `h264_texture_amf` (AMD) |
| `encoder_settings` | Written as they are to the profile's `streamEncoder.json` |

## Back up OBS

`python livestream.py backup D:\obs-backup` copies your profiles and scene collections without the stream key, account
sign-ins and WebSocket password. Look through the copy before you share it: scene collections contain file paths,
device names and window titles.

## Tests

`python tests\test_livestream.py` from the repository's main folder. It doesn't need OBS.
