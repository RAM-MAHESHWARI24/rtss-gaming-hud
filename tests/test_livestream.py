"""Offline tests for obs/livestream/livestream.py: a stand-in for OBS that remembers what it was told. OBS is not needed.

  python tests/test_livestream.py
"""
import copy, itertools, json, sys, tempfile, unittest, uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "obs" / "livestream"))
import livestream as L  # noqa: E402

L.time.sleep = lambda s: None


class FakeOBS:
    """Answers the obs-websocket requests the script uses, for one scene collection at a time."""
    def __init__(self, live=False):
        self.live, self.cols, self.cur, self.ids = live, {"Mine": self.new()}, "Mine", itertools.count(1)
        self.profiles, self.profile, self.params, self.plugins = ["Mine"], "Mine", {}, []

    @staticmethod
    def new():
        return {"scenes": {"Scene": []}, "inputs": {"Mic/Aux": {"kind": "wasapi_input_capture", "settings": {}}}, "filters": {}, "groups": set()}

    def __call__(self, name, d=None):
        d = d or {}; c = self.cols[self.cur]
        item = lambda: next(i for i in c["scenes"][d["sceneName"]] if i["sceneItemId"] == d["sceneItemId"])

        def add(source):
            i = {"sourceName": source, "sceneItemId": next(self.ids), "sceneItemEnabled": d["sceneItemEnabled"], "isGroup": source in c["groups"], "sceneItemTransform": {
                "cropLeft": 0, "cropRight": 0, "cropTop": 0, "cropBottom": 0, "scaleX": 1, "scaleY": 1, "sourceWidth": 1920, "sourceHeight": 1080}}
            c["scenes"][d["sceneName"]].append(i); return {"sceneItemId": i["sceneItemId"]}

        match name:
            case "GetStreamStatus" | "GetRecordStatus": return {"outputActive": self.live}
            case "GetSceneCollectionList": return {"sceneCollections": list(self.cols), "currentSceneCollectionName": self.cur}
            case "CreateSceneCollection": self.cur = d["sceneCollectionName"]; self.cols[self.cur] = self.new()
            case "GetSceneList": return {"scenes": [{"sceneName": s} for s in c["scenes"]]}
            case "CreateScene":
                assert d["sceneName"] not in c["scenes"]; c["scenes"][d["sceneName"]] = []
            case "SetSceneName": c["scenes"][d["newSceneName"]] = c["scenes"].pop(d["sceneName"])
            case "GetSpecialInputs": return {"mic1": "Mic/Aux" if "Mic/Aux" in c["inputs"] else None, "desktop1": None}
            case "RemoveInput": del c["inputs"][d["inputName"]]
            case "GetInputList": return {"inputs": [{"inputName": n, "inputKind": i["kind"]} for n, i in c["inputs"].items()]}
            case "CreateInput":
                assert d["inputName"] not in c["inputs"]
                c["inputs"][d["inputName"]] = {"kind": d["inputKind"], "settings": dict(d["inputSettings"]), "tracks": {str(n): True for n in range(1, 7)}}
                return add(d["inputName"])
            case "CreateSceneItem":
                assert d["sourceName"] in c["inputs"] or d["sourceName"] in c["scenes"]; return add(d["sourceName"])
            case "GetSceneItemList" | "GetGroupSceneItemList": return {"sceneItems": c["scenes"][d["sceneName"]]}
            case "SetSceneItemTransform": item()["sceneItemTransform"].update(d["sceneItemTransform"])
            case "SetInputSettings": c["inputs"][d["inputName"]]["settings"].update(d["inputSettings"])
            case "SetInputAudioTracks": c["inputs"][d["inputName"]]["tracks"] = d["inputAudioTracks"]
            case "GetInputAudioTracks": return {"inputAudioTracks": c["inputs"][d["inputName"]]["tracks"]}
            case "SetInputVolume": c["inputs"][d["inputName"]]["volume"] = d["inputVolumeMul"]
            case "GetInputPropertiesListPropertyItems":
                return {"propertyItems": [{"itemName": "[Select]", "itemValue": "", "itemEnabled": True}, {"itemName": "Laptop camera", "itemValue": "dev1", "itemEnabled": True},
                                          {"itemName": "USB Camera", "itemValue": "dev2", "itemEnabled": True}]}
            case "GetSourceFilterKindList": return {"sourceFilterKinds": self.plugins}
            case "CreateSourceFilter": c["filters"].setdefault(d["sourceName"], []).append({"filterName": d["filterName"], "filterSettings": d["filterSettings"]})
            case "GetSourceFilterList": return {"filters": c["filters"].get(d["sourceName"], [])}
            case "GetProfileList": return {"profiles": self.profiles, "currentProfileName": self.profile}
            case "CreateProfile": self.profiles.append(d["profileName"]); self.profile = d["profileName"]
            case "SetCurrentProfile": self.profile = d["profileName"]; self.params["Output", "Mode"] = "Simple"        # as real OBS can do
            case "SetProfileParameter": self.params[d["parameterCategory"], d["parameterName"]] = d["parameterValue"]
            case "SetVideoSettings" | "SetCurrentProgramScene": pass
            case _: raise AssertionError(f"unknown request {name}")
        return {}


class Case(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory(); self.addCleanup(t.cleanup); self.dir = Path(t.name)
        self.cfg = L.load_config(); self.cfg.update(art_dir=self.dir, obs_dir=self.dir / "obs")
        for n in ("circle_mask", "circle_mask_canvas", "ring_ME", "ring_P2", "ring_P3", "ring_P4"):
            (self.dir / f"{n}.png").touch()

    def built(self):
        o = FakeOBS(); L.build_scenes(self.cfg, o); return o, o.cols["Livestream"]


class Scenes(Case):
    def test_builds_what_check_expects(self):
        o, c = self.built()
        self.assertEqual(L.check(self.cfg, o), [])
        self.assertTrue({L.PC, L.PHONE, L.SOLO, "CAM ME", "CAM P4"} <= set(c["scenes"]))

    def test_your_collection_is_untouched(self):
        o, _ = self.built(); self.assertEqual(o.cols["Mine"], FakeOBS.new())

    def test_existing_collection_is_never_changed(self):
        o, c = self.built(); before = copy.deepcopy(c)
        with self.assertRaises(SystemExit): L.build_scenes(self.cfg, o)
        self.assertEqual(c, before)

    def test_nothing_happens_while_live(self):
        o = FakeOBS(live=True)
        for f in (L.build_scenes, L.stream_settings):
            with self.assertRaises(SystemExit): f(self.cfg, o)
        self.assertEqual((list(o.cols), o.profiles), (["Mine"], ["Mine"]))

    def test_missing_art_stops_first(self):
        (self.dir / "ring_P3.png").unlink(); o = FakeOBS()
        with self.assertRaisesRegex(SystemExit, "ring_P3"): L.build_scenes(self.cfg, o)
        self.assertEqual(list(o.cols), ["Mine"])

    def test_solo_has_no_call_and_covers_start_hidden(self):
        _, c = self.built(); self.assertNotIn(L.CALL, [i["sourceName"] for i in c["scenes"][L.SOLO]])
        hidden = {i["sourceName"] for s in c["scenes"].values() for i in s if not i["sceneItemEnabled"]}
        self.assertEqual(hidden, {L.SCREEN, "P2 cam off", "P3 cam off", "P4 cam off"})

    def test_webcam_by_name(self):
        self.assertEqual(self.built()[1]["inputs"][L.WEBCAM]["settings"]["video_device_id"], "dev1")
        self.cfg["webcam"] = "usb"; self.assertEqual(self.built()[1]["inputs"][L.WEBCAM]["settings"]["video_device_id"], "dev2")

    def test_webcam_recording_needs_the_plugin(self):
        self.cfg["record_webcam_to"] = str(self.dir / "cam"); o = FakeOBS()
        self.assertIn("Source Record", L.build_scenes(self.cfg, o)[-1]); o = FakeOBS(); o.plugins = ["source_record_filter"]; L.build_scenes(self.cfg, o)
        self.assertEqual([f["filterName"] for f in o.cols["Livestream"]["filters"][L.WEBCAM]], ["Source Record"]); self.assertEqual(L.check(self.cfg, o), [])

    def test_two_people(self):
        self.cfg["people"] = self.cfg["people"][:2]; o, c = self.built()
        self.assertEqual(L.check(self.cfg, o), []); self.assertNotIn("CAM P3", c["scenes"])

    def test_check_sees_each_problem(self):
        def tr(c, scene, source, **k): next(i for i in c["scenes"][scene] if i["sourceName"] == source)["sceneItemTransform"].update(k)
        for word, spoil in {
            "cropped": lambda c: tr(c, L.PC, L.GAME, cropLeft=100),
            "off the screen": lambda c: tr(c, L.PC, "CAM P3", positionX=1900),
            "behind the game": lambda c: c["scenes"][L.PC].insert(0, c["scenes"][L.PC].pop()) or c["scenes"][L.PC].sort(key=lambda i: i["sourceName"] != "CAM P2"),
            "audio tracks": lambda c: c["inputs"][L.MIC].update(tracks={"1": True}),
            "missing": lambda c: c["scenes"].pop(L.SOLO),
            "should hold": lambda c: c["scenes"]["CAM P2"].pop(0),
            "filters": lambda c: c["filters"][L.CALL].pop(),
            "crop or mask of its own": lambda c: c["filters"].update({L.WEBCAM: [{"filterName": "Circle"}]}),
        }.items():
            with self.subTest(word):
                o, c = self.built(); spoil(c); self.assertIn(word, " | ".join(L.check(self.cfg, o)))


class Profile(Case):
    def test_profile(self):
        d = self.dir / "obs/basic/profiles/Live"; d.mkdir(parents=True); (d / "basic.ini").write_text("[General]\nName=Livestream\n")
        o = FakeOBS(); L.stream_settings(self.cfg, o)
        self.assertEqual((o.profile, o.params["Output", "Mode"], o.params["AdvOut", "RecTracks"]), ("Livestream", "Advanced", "15"))
        self.assertEqual(json.loads((d / "streamEncoder.json").read_text())["bitrate"], 8000)


def saved_collection():
    """A small scene collection in the format OBS saves: two scenes that share the block CAM ME."""
    def item(n, name, uid, x, y, w=0, h=0, crop=(0, 0), scale=1.0):
        return {"name": name, "source_uuid": uid, "id": n, "visible": True, "rot": 0.0, "align": 5, "bounds_type": 2 if w else 0, "pos": {"x": x, "y": y}, "scale": {"x": scale, "y": scale},
                "bounds": {"x": w, "y": h}, "crop_left": 0, "crop_top": 0, "crop_right": crop[0], "crop_bottom": crop[1]}
    def scene(name, uid, items): return {"name": name, "uuid": uid, "id": "scene", "versioned_id": "scene", "hotkeys": {}, "settings": {"items": items, "custom_size": False}}
    block = scene("CAM ME", "u-me", [item(1, "ring", "u-ring", 30, 10, 200, 200), item(2, "name", "u-name", 0, 214, 260, 52)])
    return {"name": "Livestream", "scene_order": [{"name": n} for n in ("PC game", "Phone game", "CAM ME")], "sources": [
        block, scene("PC game", "u-pc", [item(1, "game", "u-game", 0, 0, 1920, 1080), item(2, "CAM ME", "u-me", 1648, 12, crop=(1660, 814))]),
        scene("Phone game", "u-ph", [item(1, "CAM ME", "u-me", 100, 50, crop=(1660, 814), scale=0.5)]), {"name": "ring", "uuid": "u-ring", "id": "image_source"}]}


def on_screen(d, scene):
    """Where every picture ends up, looking through blocks and groups."""
    by = {s["uuid"]: s for s in d["sources"] + d.get("groups", [])}; out = {}
    for it in next(s for s in d["sources"] if s["name"] == scene)["settings"]["items"]:
        src = by.get(it["source_uuid"], {})
        if it["bounds_type"]: out[it["name"]] = L.item_box(it); continue
        for k in src["settings"]["items"]:
            s = it["scale"]["x"]; out[k["name"]] = tuple(it["pos"][a] + (v - it[c]) * s for a, c, v in zip("xyxy", ("crop_left", "crop_top") * 2, L.item_box(k)))
    return out


class Groups(Case):
    def test_groups_move_nothing(self):
        old = saved_collection(); new = L.group_blocks(copy.deepcopy(old))
        for s in ("PC game", "Phone game"):
            self.assertEqual(on_screen(new, s), on_screen(old, s))
        self.assertEqual([g["name"] for g in new["groups"]], ["CAM ME", "CAM ME (Phone game)"]); self.assertEqual(len({g["uuid"] for g in new["groups"]}), 2)
        self.assertEqual([(g["id"], g["settings"]["cx"], g["settings"]["cy"]) for g in new["groups"]], [("group", 260, 256)] * 2)
        self.assertNotIn("CAM ME", [s["name"] for s in new["sources"]] + [o["name"] for o in new["scene_order"]])
        self.assertEqual(L.group_blocks(copy.deepcopy(new)), new)
        uuid.UUID(new["groups"][1]["uuid"])

    def test_rotated_block_is_refused(self):
        d = saved_collection(); d["sources"][1]["settings"]["items"][1]["rot"] = 5.0
        with self.assertRaises(ValueError): L.group_blocks(d)

    def test_file_keeps_a_copy(self):
        d = self.dir / "obs/basic/scenes"; d.mkdir(parents=True); f = d / "a.json"; f.write_text(json.dumps(saved_collection()))
        L.group_file(self.cfg); self.assertEqual(json.loads(next(d.glob("*.before-groups-*")).read_text()), saved_collection()); self.assertIn("groups", json.loads(f.read_text()))


class Backup(Case):
    def test_no_secret_leaves(self):
        o = self.dir / "obs"
        for name, text in {"user.ini": "[General]\n", "basic/profiles/A/basic.ini": "[YouTube]\nRefreshToken=SECRET1\nToken=SECRET2\nName=A\n", "basic/scenes/s.json": "{}", "logs/x.txt": "SECRET3",
                           "basic/profiles/A/service.json": '{"settings": {"key": "SECRET4", "server": "auto"}}', "plugin_config/obs-websocket/config.json": '{"server_password": "SECRET5", "server_port": 4455}'}.items():
            p = o / name; p.parent.mkdir(parents=True, exist_ok=True); p.write_text(text)
        out = self.dir / "copy"; files = L.backup(o, out); self.assertEqual(len(files), 5)
        everything = "".join(p.read_text() for p in out.rglob("*") if p.is_file()); self.assertNotIn("SECRET", everything); self.assertIn("4455", everything); self.assertIn("Name=A", everything)
        with self.assertRaises(SystemExit): L.backup(o, out)


class Config(Case):
    def test_config(self):
        f = self.dir / "c.json"; f.write_text('{"people": [{"id": "P2", "color": "#fff000"}]}')
        with self.assertRaises(SystemExit): L.load_config(f)
        self.assertEqual(L.abgr("#5CC8FF"), 0xFFFFC85C)


if __name__ == "__main__":
    unittest.main()
