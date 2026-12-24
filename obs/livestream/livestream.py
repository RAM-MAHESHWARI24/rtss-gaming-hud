"""Livestream scenes for OBS Studio: a game with up to four round cameras on it, each person one movable block.

  python livestream.py art        draw the circle masks, rings and "cam off" cards (art_dir)
  python livestream.py scenes     OBS open: make a NEW scene collection with the scenes, cameras and sound
  python livestream.py settings   OBS open: make (or update) a streaming profile: encoder, bitrate, audio tracks
  python livestream.py check      OBS open: is everything as this script built it?
  python livestream.py group      OBS closed: turn the camera blocks into real OBS groups (optional)
  python livestream.py backup DIR copy your OBS settings to DIR, without the stream key and the passwords

Settings come from config.json next to this file (copy config.example.json; README.md explains each line).
Nothing you already have in OBS is changed: 'scenes' stops if a collection of that name exists, 'group' keeps a copy.
"""
import argparse, copy, datetime, json, math, os, re, shutil, subprocess, sys, time, uuid
from pathlib import Path

HERE = Path(__file__).resolve().parent
W, H = 1920, 1080                       # canvas
CIRCLE, BLOCK_W, BLOCK_H, PAD = 200, 260, 256, 12
CAM_W, CAM_H = 1280, 720                # webcam size; its centre square is shown
PC, PHONE, SOLO = "PC game", "Phone game", "Phone game solo"
BG, GAME, PHONE_CAP, SCREEN = "Background", "Game window", "Phone screen", "Whole screen"
MIC, CALL, PC_AUDIO, PHONE_AUDIO = "ME mic", "Call voices", "PC game audio", "Phone game audio"
WEBCAM, ROUND = "ME webcam", "ME webcam (circle)"
REDACTED = "<left out of the backup>"
COMPRESSOR = {"ratio": 5.0, "threshold": -26.0, "attack_time": 6, "release_time": 60, "output_gain": 12.0, "sidechain_source": "none"}
LIMITER = {"threshold": -4.0, "release_time": 50}
NAMESPACE = uuid.UUID("0b51e7a5-0000-4000-8000-000000000001")      # fixed: the same group gets the same id every time


def load_config(path=None):
    cfg = json.loads((HERE / "config.example.json").read_text(encoding="utf-8"))
    p = Path(path) if path else HERE / "config.json"
    if p.exists():
        cfg.update(json.loads(p.read_text(encoding="utf-8-sig")))
    elif path:
        sys.exit(f"{p} not found")
    ids = [x["id"] for x in cfg["people"]]
    if not ids or ids[0] != "ME" or len(ids) > 4 or len(set(ids)) != len(ids):
        sys.exit('config "people": 1 to 4 different ids, the first one "ME"')
    cfg["obs_dir"] = Path(cfg["obs_dir"] or Path(os.environ.get("APPDATA", "")) / "obs-studio")
    cfg["art_dir"] = (HERE / cfg["art_dir"]).resolve()
    return cfg


def abgr(color):
    r, g, b = (int(color.lstrip("#")[i:i + 2], 16) for i in (0, 2, 4))
    return 0xFF000000 | b << 16 | g << 8 | r


# ---------------------------------------------------------------- art
def make_art(cfg):
    from PIL import Image, ImageDraw, ImageFont
    out = cfg["art_dir"]; out.mkdir(parents=True, exist_ok=True)
    size, ss = 512, 4                   # drawn 4x larger, then scaled down: smooth edges
    big = size * ss

    def save(img, name, to=(size, size)):
        img.resize(to, Image.LANCZOS).save(out / name)

    def disc(px, inset):
        img = Image.new("RGBA", (px, px), (0, 0, 0, 0))
        ImageDraw.Draw(img).ellipse((inset, inset, px - 1 - inset, px - 1 - inset), fill=(255, 255, 255, 255))
        return img

    save(disc(big, 10 * ss), "circle_mask.png")                     # the camera ends under its ring: no dark edge
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))                # the same for a whole scene: disc in its top-left square
    canvas.paste(disc(CAM_H * ss, 14 * ss).resize((CAM_H, CAM_H), Image.LANCZOS), (0, 0))
    canvas.save(out / "circle_mask_canvas.png")
    ring, font = 22 * ss, ImageFont.truetype(cfg["font"], 150 * ss)
    for p in cfg["people"]:
        img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
        ImageDraw.Draw(img).ellipse((ring // 2, ring // 2, big - ring // 2, big - ring // 2), outline=p["color"], width=ring)
        save(img, f"ring_{p['id']}.png")
        if p["id"] != "ME":
            img = Image.new("RGBA", (big, big), (0, 0, 0, 0)); d = ImageDraw.Draw(img)
            d.ellipse((0, 0, big - 1, big - 1), fill="#0B0E14")
            d.text((big / 2, big / 2), p["id"], font=font, fill=p["color"], anchor="mm")
            save(img, f"cam_off_{p['id']}.png")
    return sorted(p.name for p in out.glob("*.png"))


# ---------------------------------------------------------------- OBS connection
def connect(cfg):
    """A function request(name, data) for the running OBS. The password comes from OBS's own settings file."""
    import logging
    import obsws_python
    logging.getLogger("obsws_python").setLevel(logging.CRITICAL)
    f = cfg["obs_dir"] / "plugin_config" / "obs-websocket" / "config.json"
    if not f.exists():
        sys.exit("OBS WebSocket is off: in OBS open Tools > WebSocket Server Settings and switch the server on")
    pw = json.loads(f.read_text(encoding="utf-8")).get("server_password", "")
    try:
        cl = obsws_python.ReqClient(host=cfg["websocket"]["host"], port=cfg["websocket"]["port"], password=pw, timeout=20)
    except Exception as e:
        sys.exit(f"can't reach OBS ({type(e).__name__}): is it open, with Tools > WebSocket Server Settings switched on?")
    return lambda name, data=None: cl.send(name, data or {}, raw=True)


def not_live(req):
    if req("GetStreamStatus")["outputActive"] or req("GetRecordStatus")["outputActive"]:
        sys.exit("OBS is streaming or recording: nothing changed")


# ---------------------------------------------------------------- scenes
class Builder:
    def __init__(self, req):
        self.req, self.inputs, self.scenes = req, set(), set()

    def scene(self, name):
        self.req("CreateScene", {"sceneName": name}); self.scenes.add(name)

    def item(self, scene, source, kind=None, settings=None, visible=True):
        """Show a source in a scene: the shared one if it exists, else a new one."""
        if source in self.inputs or source in self.scenes:
            return self.req("CreateSceneItem", {"sceneName": scene, "sourceName": source, "sceneItemEnabled": visible})["sceneItemId"]
        self.inputs.add(source)
        return self.req("CreateInput", {"sceneName": scene, "inputName": source, "inputKind": kind, "inputSettings": settings or {}, "sceneItemEnabled": visible})["sceneItemId"]

    def place(self, scene, item, x, y, w, h, center=False, **more):
        self.req("SetSceneItemTransform", {"sceneName": scene, "sceneItemId": item, "sceneItemTransform": {
            "positionX": x, "positionY": y, "alignment": 0 if center else 5, "boundsType": "OBS_BOUNDS_SCALE_INNER",
            "boundsWidth": w, "boundsHeight": h, "boundsAlignment": 0, **more}})

    def filter(self, source, name, kind, settings):
        self.req("CreateSourceFilter", {"sourceName": source, "filterName": name, "filterKind": kind, "filterSettings": settings})

    def sound(self, scene, name, tracks, kind, settings, volume=None):
        new = name not in self.inputs
        self.item(scene, name, kind, settings)
        if new:
            self.req("SetInputAudioTracks", {"inputName": name, "inputAudioTracks": {str(t): t in tracks for t in range(1, 7)}})
            if volume is not None:
                self.req("SetInputVolume", {"inputName": name, "inputVolumeMul": volume})
        return new


def window(match, **more):
    return {"window": match, "priority": 2, **more}         # 2 = any window of that program


def pick_webcam(req, want):
    items = req("GetInputPropertiesListPropertyItems", {"inputName": WEBCAM, "propertyName": "video_device_id"})["propertyItems"]
    items = [i for i in items if i["itemValue"]]
    return next((i for i in items if want.lower() in i["itemName"].lower()), None)


def build_scenes(cfg, req):
    not_live(req)
    art = lambda name: str(cfg["art_dir"] / name).replace("\\", "/")
    missing = [n for n in ("circle_mask.png", "circle_mask_canvas.png", *(f"ring_{p['id']}.png" for p in cfg["people"])) if not Path(art(n)).exists()]
    if missing:
        sys.exit(f"run 'livestream.py art' first (missing {', '.join(missing)})")
    name = cfg["collection"]; before = req("GetSceneCollectionList")
    if name in before["sceneCollections"]:
        sys.exit(f"the scene collection '{name}' already exists: nothing changed. Rename or remove it in OBS, or set another \"collection\" in config.json")
    req("CreateSceneCollection", {"sceneCollectionName": name})
    for _ in range(40):
        if req("GetSceneCollectionList")["currentSceneCollectionName"] == name:
            break
        time.sleep(0.25)
    else:
        sys.exit("OBS did not switch to the new collection: nothing else changed")
    b = Builder(req)
    first = req("GetSceneList")["scenes"][0]["sceneName"]
    req("SetSceneName", {"sceneName": first, "newSceneName": PC}); b.scenes.add(PC)
    for n in req("GetSpecialInputs").values():      # every sound is its own source here, so no global Desktop / Mic
        if n:
            req("RemoveInput", {"inputName": n})
    notes = []

    # my webcam: the source itself stays clean (it can be recorded on its own), a scene around it cuts the circle
    b.scene(ROUND); edge = (CAM_W - CAM_H) // 2
    if cfg["webcam"] == "none":
        cam = b.item(ROUND, WEBCAM, "color_source_v3", {"color": 0xFF40362E, "width": CAM_W, "height": CAM_H})
    else:
        cam = b.item(ROUND, WEBCAM, "dshow_input", {"res_type": 1, "resolution": f"{CAM_W}x{CAM_H}"})
        dev = pick_webcam(req, cfg["webcam"])
        if dev:
            req("SetInputSettings", {"inputName": WEBCAM, "inputSettings": {"video_device_id": dev["itemValue"]}})
        else:
            notes.append(f"no webcam found: choose one in the properties of '{WEBCAM}'")
    b.place(ROUND, cam, 0, 0, CAM_H, CAM_H, cropLeft=edge, cropRight=edge)
    b.filter(ROUND, "Circle", "mask_filter_v2", {"type": "mask_alpha_filter.effect", "image_path": art("circle_mask_canvas.png")})

    # one block per person: round camera + ring + name (+ a hidden card for a camera that is off)
    side = (BLOCK_W - CIRCLE) / 2
    for p in cfg["people"]:
        who, block = p["id"], f"CAM {p['id']}"
        b.scene(block)
        if who == "ME":
            cam = b.item(block, ROUND); b.place(block, cam, side, 0, CIRCLE, CIRCLE, cropRight=W - CAM_H, cropBottom=H - CAM_H)
        else:
            src = f"{who} cam"; left, right, top, bottom = p["crop"]
            cam = b.item(block, src, "window_capture", window(cfg["call_window"], method=2, cursor=False, client_area=True))
            b.filter(src, "Square crop", "crop_filter", {"relative": True, "left": left, "right": right, "top": top, "bottom": bottom})
            b.filter(src, "Circle", "mask_filter_v2", {"type": "mask_alpha_filter.effect", "image_path": art("circle_mask.png")})
            b.place(block, cam, side, 0, CIRCLE, CIRCLE)
            b.place(block, b.item(block, f"{who} cam off", "image_source", {"file": art(f"cam_off_{who}.png")}, visible=False), side, 0, CIRCLE, CIRCLE)
        b.place(block, b.item(block, f"{who} ring", "image_source", {"file": art(f"ring_{who}.png")}), side, 0, CIRCLE, CIRCLE)
        text = b.item(block, f"{who} name", "text_gdiplus_v3", {
            "text": who, "color": abgr(p["color"]), "font": {"face": cfg["font_face"], "size": 48}, "outline": True, "outline_size": 6, "outline_color": abgr("#0B0E14")})
        b.place(block, text, BLOCK_W / 2, CIRCLE + 4 + (BLOCK_H - CIRCLE - 4) / 2, BLOCK_W, BLOCK_H - CIRCLE - 4, center=True)

    everyone = [p["id"] for p in cfg["people"]]
    right = W - PAD - BLOCK_W
    spots = {"ME": (right, PAD), **dict(zip([i for i in everyone if i != "ME"], [(PAD, PAD), (PAD, 2 * PAD + BLOCK_H), (right, 2 * PAD + BLOCK_H)], strict=False))}
    for scene, who in ((PC, everyone), (PHONE, everyone[:2]), (SOLO, ["ME"])):
        if scene != PC:
            b.scene(scene)
        b.place(scene, b.item(scene, BG, "color_source_v3", {"color": abgr("#0B0E14"), "width": W, "height": H}), 0, 0, W, H)
        if scene == PC:
            b.place(scene, b.item(scene, GAME, "window_capture", window(cfg["game_window"], method=2, cursor=True, client_area=True)), 0, 0, W, H)
            b.place(scene, b.item(scene, SCREEN, "monitor_capture", {"capture_cursor": True}, visible=False), 0, 0, W, H)
            mons = req("GetInputPropertiesListPropertyItems", {"inputName": SCREEN, "propertyName": "monitor_id"})["propertyItems"]
            mons = [m for m in mons if m["itemEnabled"] and m["itemValue"] not in ("", "DUMMY")]
            if mons:
                req("SetInputSettings", {"inputName": SCREEN, "inputSettings": {"monitor_id": mons[0]["itemValue"]}})
        else:
            b.place(scene, b.item(scene, PHONE_CAP, "window_capture", window(cfg["phone_window"], method=2, cursor=False, client_area=True)), 0, 0, W, H)
        for i in who:
            x, y = spots[i]
            req("SetSceneItemTransform", {"sceneName": scene, "sceneItemId": b.item(scene, f"CAM {i}"), "sceneItemTransform": {
                "positionX": x, "positionY": y, "alignment": 5, "boundsType": "OBS_BOUNDS_NONE", "scaleX": 1, "scaleY": 1,
                "cropLeft": 0, "cropTop": 0, "cropRight": W - BLOCK_W, "cropBottom": H - BLOCK_H}})     # a tight box is easy to drag
        # sound: track 1 = the stream, 2 = me, 3 = the call, 4 = the game
        if b.sound(scene, MIC, (1, 2), "wasapi_input_capture", {"device_id": cfg["mic"]}):
            b.filter(MIC, "Noise suppression", "noise_suppress_filter_v2", {"method": "rnnoise"})
            voice_filters(b, MIC)
        if len(who) > 1 and b.sound(scene, CALL, (1, 3), "wasapi_process_output_capture", window(cfg["call_window"])):
            voice_filters(b, CALL)
        b.sound(scene, PC_AUDIO if scene == PC else PHONE_AUDIO, (1, 4), "wasapi_process_output_capture",
                window(cfg["game_window" if scene == PC else "phone_window"]), cfg["game_volume"])
    if cfg["record_webcam_to"]:
        if "source_record_filter" in req("GetSourceFilterKindList")["sourceFilterKinds"]:
            Path(cfg["record_webcam_to"]).mkdir(parents=True, exist_ok=True)
            b.filter(WEBCAM, "Source Record", "source_record_filter", {     # 4 = whenever OBS streams or records
                "record_mode": 4, "path": cfg["record_webcam_to"], "filename_formatting": "%CCYY-%MM-%DD %hh-%mm-%ss webcam", "rec_format": "mkv",
                "different_audio": True, "audio_source": MIC, "audio_track": 0})
        else:
            notes.append("the Source Record plugin is not installed: the webcam is not recorded on its own")
    req("SetCurrentProgramScene", {"sceneName": PC})
    return [f"built '{name}': {PC}, {PHONE}, {SOLO}", f"your old scenes: Scene Collection > {before['currentSceneCollectionName']}", *notes]


def voice_filters(b, name):
    b.filter(name, "Compressor", "compressor_filter", COMPRESSOR)
    b.filter(name, "Limiter", "limiter_filter", LIMITER)


# ---------------------------------------------------------------- check
def check(cfg, req):
    """What differs from what 'scenes' built (also after 'group'). Empty = all right."""
    bad = []
    say = lambda ok, text: None if ok else bad.append(text)
    cur = req("GetSceneCollectionList")["currentSceneCollectionName"]
    if cur != cfg["collection"]:
        return [f"OBS shows the collection '{cur}', not '{cfg['collection']}'"]
    scenes = {s["sceneName"] for s in req("GetSceneList")["scenes"]}

    def items(name, group=False):
        try:
            return {i["sourceName"]: i for i in req("GetGroupSceneItemList" if group else "GetSceneItemList", {"sceneName": name})["sceneItems"]}
        except Exception:
            return {}

    filters = lambda s: [f["filterName"] for f in req("GetSourceFilterList", {"sourceName": s})["filters"]]
    everyone = [p["id"] for p in cfg["people"]]
    for scene, who, main in ((PC, everyone, GAME), (PHONE, everyone[:2], PHONE_CAP), (SOLO, ["ME"], PHONE_CAP)):
        have = items(scene)
        if scene not in scenes or not have:
            say(False, f"scene '{scene}' is missing"); continue
        order = list(have)
        if main not in have:
            say(False, f"{scene}: '{main}' is missing")
        else:
            t = have[main]["sceneItemTransform"]
            say(not any(t[k] for k in ("cropLeft", "cropRight", "cropTop", "cropBottom")), f"{scene}: '{main}' is cropped")
        for i in who:
            block = next((n for n in (f"CAM {i}", f"CAM {i} ({scene})") if n in have), None)
            if not block:
                say(False, f"{scene}: no camera block for {i}"); continue
            it = have[block]; inner = items(block, bool(it.get("isGroup")))
            need = [ROUND if i == "ME" else f"{i} cam", f"{i} ring", f"{i} name"] + ([] if i == "ME" else [f"{i} cam off"])
            say(all(n in inner for n in need), f"{scene}: {block} should hold {', '.join(need)}")
            say(main not in have or order.index(block) > order.index(main), f"{scene}: {block} is behind the game")
            t = it["sceneItemTransform"]
            w, h = (t["sourceWidth"] - t["cropLeft"] - t["cropRight"]) * t["scaleX"], (t["sourceHeight"] - t["cropTop"] - t["cropBottom"]) * t["scaleY"]
            say(-1 <= t["positionX"] <= W - w + 1 and -1 <= t["positionY"] <= H - h + 1, f"{scene}: {block} is partly off the screen")
        for n in (MIC, *([CALL] if len(who) > 1 else []), PC_AUDIO if scene == PC else PHONE_AUDIO):
            say(n in have, f"{scene}: no '{n}'")
        say(scene != SOLO or CALL not in have, f"{scene}: the call is heard in the solo scene")
    inputs = {i["inputName"] for i in req("GetInputList")["inputs"]}
    for n, want in ((MIC, [1, 2]), (CALL, [1, 3]), (PC_AUDIO, [1, 4]), (PHONE_AUDIO, [1, 4])):
        if n in inputs:
            on = sorted(int(k) for k, v in req("GetInputAudioTracks", {"inputName": n})["inputAudioTracks"].items() if v)
            say(on == want, f"'{n}' is on audio tracks {on}, not {want}")
    for n, want in ((MIC, ["Noise suppression", "Compressor", "Limiter"]), (CALL, ["Compressor", "Limiter"]), (ROUND, ["Circle"])):
        if n in inputs or n in scenes:
            say(filters(n) == want, f"'{n}' has the filters {filters(n)}, not {want}")
    if WEBCAM in inputs:
        say(not {"Circle", "Square crop"} & set(filters(WEBCAM)), f"'{WEBCAM}' has a crop or mask of its own: its recording would show it")
    return bad


# ---------------------------------------------------------------- streaming profile
def stream_settings(cfg, req):
    not_live(req)
    name = cfg["profile"]; p = req("GetProfileList"); old = p["currentProfileName"]
    if name not in p["profiles"]:
        req("CreateProfile", {"profileName": name})
    elif old != name:
        req("SetCurrentProfile", {"profileName": name})
    time.sleep(1)
    if req("GetProfileList")["currentProfileName"] != name:
        sys.exit("OBS did not switch to the profile: nothing changed")
    want = {("AdvOut", "Encoder"): cfg["encoder"], ("AdvOut", "TrackIndex"): "1", ("AdvOut", "RecType"): "Standard", ("AdvOut", "RecFormat2"): "mkv",
            ("AdvOut", "RecEncoder"): "none",        # record what is streamed: no second encode
            ("AdvOut", "RecTracks"): "15",           # tracks 1 to 4
            **{("AdvOut", f"Track{n}Bitrate"): "160" for n in range(1, 5)}, ("Audio", "SampleRate"): "48000",
            ("Output", "DynBitrate"): "true",        # weak Wi-Fi lowers the bitrate instead of dropping frames
            ("Output", "Reconnect"): "true", ("Output", "RetryDelay"): "2", ("Output", "MaxRetries"): "25", ("Output", "Mode"): "Advanced"}
    if cfg["record_dir"]:
        want["AdvOut", "RecFilePath"] = cfg["record_dir"]
    put = lambda c, k, v: req("SetProfileParameter", {"parameterCategory": c, "parameterName": k, "parameterValue": v})
    for (c, k), v in want.items():
        put(c, k, v)
    req("SetVideoSettings", {"baseWidth": W, "baseHeight": H, "outputWidth": W, "outputHeight": H, "fpsNumerator": 60, "fpsDenominator": 1})
    folder = next((d for d in (cfg["obs_dir"] / "basic" / "profiles").iterdir() if profile_name(d / "basic.ini") == name), None)
    if not folder:
        sys.exit(f"no folder for the profile '{name}' in {cfg['obs_dir']}")
    (folder / "streamEncoder.json").write_text(json.dumps(cfg["encoder_settings"]), encoding="utf-8")
    other = next((x for x in req("GetProfileList")["profiles"] if x != name), None)
    if other:                                        # OBS reads the encoder file when it loads the profile
        req("SetCurrentProfile", {"profileName": other}); time.sleep(1.5)
        req("SetCurrentProfile", {"profileName": name}); time.sleep(1.5)
    put("Output", "Mode", "Advanced")                # loading a profile can put this back to Simple
    return [f"profile '{name}': {cfg['encoder']}, {cfg['encoder_settings'].get('bitrate')} kbps", "add your stream key in Settings > Stream",
            *([f"your old profile: Profile > {old}"] if old != name else [])]


def profile_name(ini):
    m = re.search(r"^Name=(.*)$", ini.read_text(encoding="utf-8-sig"), re.M) if ini.exists() else None
    return m.group(1).strip() if m else None


# ---------------------------------------------------------------- groups (OBS closed)
def set_rel(it):
    """OBS 31 and later also save positions relative to the canvas; keep both the same."""
    it["pos_rel"] = {"x": (2 * it["pos"]["x"] - W) / H, "y": 2 * it["pos"]["y"] / H - 1}
    it["scale_rel"] = dict(it["scale"])
    it["bounds_rel"] = {"x": 2 * it["bounds"]["x"] / H, "y": 2 * it["bounds"]["y"] / H}
    it["scale_ref"] = {"x": float(W), "y": float(H)}


def item_box(it):
    w, h, a = it["bounds"]["x"], it["bounds"]["y"], it["align"]
    x = it["pos"]["x"] - (0 if a & 1 else w if a & 2 else w / 2)
    y = it["pos"]["y"] - (0 if a & 4 else h if a & 8 else h / 2)
    return x, y, x + w, y + h


def group_blocks(d):
    """Turn every scene named 'CAM ...' into an OBS group in each scene that shows it. Nothing moves on screen.
    A group lives in one scene only, so the second scene gets its own copy: 'CAM ME (Phone game)'."""
    groups = d.setdefault("groups", [])
    blocks = {s["uuid"]: s for s in d["sources"] if s["id"] == "scene" and s["name"].startswith("CAM ")}
    used = set()
    for sc in [s for s in d["sources"] if s["id"] == "scene" and s["uuid"] not in blocks]:
        for n, it in enumerate(sc["settings"]["items"]):
            block = blocks.get(it["source_uuid"])
            if not block:
                continue
            if it["bounds_type"] or it.get("rot"):
                raise ValueError(f"{sc['name']}: {block['name']} was rotated or has a bounding box: reset its transform first")
            g = copy.deepcopy(block); kids = g["settings"]["items"]
            if not kids or any(not k["bounds_type"] for k in kids):
                raise ValueError(f"{block['name']}: every item in it needs a bounding box")
            boxes = [item_box(k) for k in kids]
            x0, y0 = min(b[0] for b in boxes), min(b[1] for b in boxes)
            for k in kids:
                k["pos"] = {"x": k["pos"]["x"] - x0, "y": k["pos"]["y"] - y0}; set_rel(k)
            g["id"] = g["versioned_id"] = "group"; g["hotkeys"] = {}
            g["settings"].update(custom_size=True, cx=math.ceil(max(b[2] for b in boxes) - x0), cy=math.ceil(max(b[3] for b in boxes) - y0))
            if block["uuid"] in used:
                g["name"] = f"{block['name']} ({sc['name']})"; g["uuid"] = str(uuid.uuid5(NAMESPACE, g["name"]))
            used.add(block["uuid"]); groups.append(g)
            new = copy.deepcopy(it); s = it["scale"]
            new.update(name=g["name"], source_uuid=g["uuid"], crop_left=0, crop_top=0, crop_right=0, crop_bottom=0,
                       pos={"x": it["pos"]["x"] + (x0 - it["crop_left"]) * s["x"], "y": it["pos"]["y"] + (y0 - it["crop_top"]) * s["y"]})
            set_rel(new); sc["settings"]["items"][n] = new
    names = {blocks[u]["name"] for u in used}
    d["sources"] = [s for s in d["sources"] if s["uuid"] not in used]
    d["scene_order"] = [o for o in d["scene_order"] if o["name"] not in names]
    return d


def obs_running():
    return "obs64.exe" in subprocess.run(["tasklist", "/FI", "IMAGENAME eq obs64.exe"], capture_output=True, text=True).stdout


def group_file(cfg):
    for path in sorted((cfg["obs_dir"] / "basic" / "scenes").glob("*.json")):
        raw = path.read_text(encoding="utf-8")
        d = json.loads(raw)
        if d.get("name") == cfg["collection"]:
            break
    else:
        sys.exit(f"no scene collection '{cfg['collection']}': run 'livestream.py scenes' first, then close OBS")
    d = group_blocks(d)
    keep = path.with_name(f"{path.name}.before-groups-{datetime.datetime.now():%Y%m%d-%H%M%S}")
    keep.write_text(raw, encoding="utf-8")
    tmp = path.with_name(path.name + ".new"); tmp.write_text(json.dumps(d, indent=4, ensure_ascii=False), encoding="utf-8"); os.replace(tmp, path)
    return [f"groups: {', '.join(g['name'] for g in d['groups'])}", f"copy of the old file: {keep}"]


# ---------------------------------------------------------------- backup
def backup(src, dst):
    """Profiles, scene collections and settings files, in OBS's own folder layout, so a restore is a copy back."""
    src, dst = Path(src), Path(dst)
    if dst.exists() and any(dst.iterdir()):
        sys.exit(f"{dst} is not empty: nothing copied")
    files = [src / "global.ini", src / "user.ini", *src.glob("basic/profiles/*/*.ini"), *src.glob("basic/profiles/*/*.json"),
             *src.glob("basic/scenes/*.json"), src / "plugin_config" / "obs-websocket" / "config.json"]
    done = []
    for f in files:
        if not f.is_file():
            continue
        rel = f.relative_to(src); out = dst / rel; out.parent.mkdir(parents=True, exist_ok=True)
        if f.name == "service.json" or rel.parts[0] == "plugin_config":
            d = json.loads(f.read_text(encoding="utf-8")); s = d.get("settings", {})
            for box, key in ((s, "key"), (s, "password"), (s, "bearer_token"), (d, "server_password")):
                if box.get(key):
                    box[key] = REDACTED
            out.write_text(json.dumps(d, indent=4), encoding="utf-8")
        elif f.name == "basic.ini":                  # connected accounts keep their sign-in here
            out.write_text(re.sub(r"(?im)^(\w*(?:token|cookie|password|secret)\w*)=.+$", rf"\1={REDACTED}", f.read_text(encoding="utf-8-sig")), encoding="utf-8")
        else:
            shutil.copy2(f, out)
        done.append(rel.as_posix())
    return done


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("cmd", choices=["art", "scenes", "settings", "check", "group", "backup"])
    ap.add_argument("dir", nargs="?", help="backup: the folder to copy to")
    ap.add_argument("--config", help="another settings file than config.json")
    a = ap.parse_args(); cfg = load_config(a.config)
    if a.cmd == "art":
        print(f"{cfg['art_dir']}: {', '.join(make_art(cfg))}")
    elif a.cmd == "backup":
        if not a.dir:
            sys.exit("backup needs a folder: livestream.py backup D:\\obs-backup")
        print(f"{len(backup(cfg['obs_dir'], a.dir))} files copied to {a.dir}, without the stream key and the passwords")
    elif a.cmd == "group":
        if obs_running():
            sys.exit("close OBS first: it writes this file when it exits")
        print("\n".join(group_file(cfg)))
    elif a.cmd == "check":
        bad = check(cfg, connect(cfg)); print("\n".join(bad) or "all right"); sys.exit(1 if bad else 0)
    else:
        print("\n".join({"scenes": build_scenes, "settings": stream_settings}[a.cmd](cfg, connect(cfg))))


if __name__ == "__main__":
    main()
