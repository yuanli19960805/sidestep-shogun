"""Run with python -B -m unittest discover -s tests. All files are temporary."""
from contextlib import redirect_stdout
import hashlib
import io
import json
from pathlib import Path
import struct
import sys
import tempfile
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "install"))
sys.path.insert(0, str(ROOT / "solver"))
sys.path.insert(0, str(ROOT / "tests"))
import deploy
import detect
import replay
import sidestep_worker
from sources import Cache, REPO, RUNTIME, file_hash, render


def put(root, name, data=b"fake"):
    path = root / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    return path


def capture(root):
    return {f.relative_to(root): file_hash(f) for f in root.rglob("*") if f.is_file()}


class PairedReplay(unittest.TestCase):
    def test_snapshots_match_confirmed_decisions(self):
        transient = dict(type="state", seq=1, hero={"hp": 5}, enemies=[{}], tiles=[{}])
        actual = dict(transient, seq=4, hero={"hp": 4})
        data = [transient, dict(type="analysis", basedOnStateSeq=1),
                dict(event="step_ignored"), actual, dict(type="analysis", basedOnStateSeq=4),
                dict(event="decision", basedOnStateSeq=4), dict(actual, seq=7),
                dict(type="analysis", basedOnStateSeq=7), dict(event="potion")]
        stream = [json.dumps(x).encode() for x in data] + [b'{"type":']
        self.assertEqual(replay.snapshots(stream, 8), [actual])

    def test_paired_damage_and_shield_ranking(self):
        move = dict(dose=None, action=[0, -1, -1, -1])
        other = dict(dose=None, action=[1, -1, -1, -1])
        shield = dict(dose="Shield", action=None)
        cases = [({}, move, other), ({}, other, move), ({}, move, move),
                 ({}, move, shield), ({}, None, other), ({}, move, other)]
        lost = [0, 0, 1, 0]
        block = [0, 0, 0, 1]
        safe = [0, 0, 0, 0]
        with mock.patch.object(replay, "consequence", side_effect=[lost, block, safe, block, None, safe]):
            self.assertEqual(replay.adjudicate(None, cases),
                             ["better", "worse", "same", "reviewPotion", "unavailable", "unresolved"])


class Fixture(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="測試 root ")
        self.addCleanup(temp.cleanup)
        path = Path(temp.name)
        self.scratch = path
        self.game = path / "Steam Library/steamapps/common/遊戲 [One]"
        self.stage = path / "stage"
        self.game.mkdir(parents=True)
        put(self.game, detect.GAME)
        put(self.game, detect.DATA + "/Assembly-CSharp.dll")
        put(self.game, "Mods/other.bin", b"retain")
        put(self.game, "BepInEx/plugins/other.dll", b"retain")
        for item in sorted(deploy.PLUGIN_FILES):
            put(self.stage, item)
        for item in sorted(deploy.SOLVER_FILES):
            put(self.stage, RUNTIME + "/solver/" + item, item.encode())

    def test_nonstandard_library(self):
        other = self.scratch / "Steam"
        lib = self.game.parents[2]
        put(lib, "steamapps/appmanifest_2084000.acf", f'"installdir" "{self.game.name}"'.encode())
        for key in ("path", "1"):
            value = str(lib).replace("\\", "\\\\")
            put(other, "steamapps/libraryfolders.vdf", f'"{key}"  "{value}"'.encode())
            self.assertEqual(detect.game_dir(roots=[other, lib]), self.game.resolve())
        self.assertEqual(detect.game_dir(self.game / detect.GAME), self.game.resolve())
        put(lib, "steamapps/appmanifest_2084000.acf", b'"installdir" "../outside"')
        with self.assertRaises(RuntimeError):
            detect.game_dir(roots=[other])

    def test_duplicate_game_needs_choice(self):
        libs = [self.scratch / "A", self.scratch / "B"]
        for lib in libs:
            game = lib / "steamapps/common/Shogun Showdown"
            put(game, detect.GAME)
            put(game, detect.DATA + "/Assembly-CSharp.dll")
        with self.assertRaisesRegex(RuntimeError, "多份"):
            detect.game_dir(roots=libs)

    def test_install_after_removing_private_loader(self):
        game = self.scratch / "restored"
        (game / detect.CORE).mkdir(parents=True, exist_ok=True)
        self.assertTrue(detect.loader_needed(game))
        put(game, detect.CORE + "/unexpected.dll")
        with self.assertRaises(RuntimeError):
            detect.loader_needed(game)

    def test_incomplete_loader(self):
        with self.assertRaises(RuntimeError):
            detect.loader_needed(self.game)
        put(self.game, "winhttp.dll", b"another loader")
        before = capture(self.game)
        with self.assertRaises(RuntimeError):
            detect.loader_needed(self.game)
        self.assertEqual(capture(self.game), before)

    def test_existing_loader_is_inspected(self):
        for name in ["winhttp.dll", "BepInEx/core/0Harmony.dll", "BepInEx/core/BepInEx.dll",
                     "BepInEx/core/BepInEx.Preloader.dll"]:
            put(self.game, name)
        path = put(self.game, "doorstop_config.ini",
                   b"[General]\nenabled=false\ntarget_assembly=BepInEx/core/BepInEx.Preloader.dll\n")
        with self.assertRaises(RuntimeError):
            detect.loader_needed(self.game)
        path.write_bytes(path.read_bytes().replace(b"false", b"true"))
        with mock.patch.object(detect.subprocess, "run", return_value=mock.Mock(returncode=0, stdout=b"5\n")):
            self.assertFalse(detect.loader_needed(self.game))
        with mock.patch.object(detect.subprocess, "run", return_value=mock.Mock(returncode=0, stdout=b"6\n")):
            with self.assertRaises(RuntimeError):
                detect.loader_needed(self.game)

    def test_collision_and_revert(self):
        put(self.game, "BepInEx/plugins/ShogunStateLogger.dll", b"old logger")
        before = capture(self.game)
        with self.assertRaises(RuntimeError):
            deploy.install(self.game, self.stage)
        self.assertEqual(capture(self.game), before)
        deploy.install(self.game, self.stage, True)
        put(self.stage, "BepInEx/plugins/ShogunStateLogger.dll", b"new logger")
        deploy.install(self.game, self.stage)
        deploy.remove(self.game)
        self.assertEqual(capture(self.game), before)

    def test_same_backup_for_two_targets(self):
        for name in deploy.PLUGIN_FILES:
            put(self.game, name, b"old")
        before = capture(self.game)
        deploy.install(self.game, self.stage, True)
        deploy.remove(self.game)
        self.assertEqual(capture(self.game), before)

    def test_keep_shared_loader_and_data(self):
        put(self.stage, "winhttp.dll", b"loader")
        deploy.install(self.game, self.stage)
        log = put(self.game, RUNTIME + "/state.jsonl", b"local only")
        deploy.remove(self.game)
        self.assertEqual((self.game / "winhttp.dll").read_bytes(), b"loader")
        self.assertEqual(log.read_bytes(), b"local only")

    def test_tampered_receipt(self):
        deploy.install(self.game, self.stage)
        record = self.game / deploy.RECEIPT
        data = json.loads(record.read_bytes())
        data["files"]["Mods/other.bin"] = next(iter(data["files"].values()))
        record.write_text(json.dumps(data), encoding="utf-8")
        before = capture(self.game)
        with self.assertRaises(ValueError):
            deploy.remove(self.game)
        self.assertEqual(capture(self.game), before)

    def test_altered_install_preserved(self):
        deploy.install(self.game, self.stage)
        put(self.game, "BepInEx/plugins/ShogunStateLogger.dll", b"different")
        before = capture(self.game)
        with self.assertRaises(RuntimeError):
            deploy.remove(self.game)
        self.assertEqual(capture(self.game), before)

    def test_interrupted_write_reverts(self):
        before = capture(self.game)
        original = deploy.replace
        n = 0

        def fail_one(path, source):
            nonlocal n
            n += 1
            if n == 4:
                raise PermissionError("simulated lock")
            original(path, source)

        with mock.patch.object(deploy, "replace", side_effect=fail_one):
            with self.assertRaisesRegex(PermissionError, "simulated"):
                deploy.install(self.game, self.stage)
        self.assertEqual(capture(self.game), before)
        self.assertGreater(n, 4)

    def test_confinement(self):
        for name in ("../x", "C:/a", "/a", "a//b", "a/.", "a./b", "x:y", "a\\..\\z"):
            with self.subTest(name=name), self.assertRaises(ValueError):
                deploy.confined(self.game, name)
        for name in ("save.dat", RUNTIME + "/state.jsonl", "Mods/test.dll", RUNTIME + "/solver/../unsafe.py"):
            self.assertFalse(deploy.allowed(name))

    def test_bad_download_not_used(self):
        put(self.scratch, "mismatch", b"bad")
        with self.assertRaises(RuntimeError):
            Cache(self.scratch, True).get(("mismatch", "https://example.invalid", "0" * 64))

    def test_local_edits_require_both_hashes(self):
        raw = b"Version 1\n"
        out = b"Version 2\nMore\n"
        data = {"sha256": hashlib.sha256(raw).hexdigest(), "result": hashlib.sha256(out).hexdigest(),
                "edits": [[1, 1, [[[1, 0, 8], "2"], "More"]]]}
        self.assertEqual(render(raw, data), out)
        with self.assertRaises(ValueError):
            render(raw + b"\n", data)
        with self.assertRaises(ValueError):
            render(raw, dict(data, result="f" * 64))

    def test_worker_many_boards_and_partial_reads(self):
        class Fragmented(io.BytesIO):
            def read(self, n=-1):
                return super().read(min(n, 53))

        def message(data):
            return struct.pack("<I", len(data)) + data
        row = {"label": "棋" * 4096}
        payload = json.dumps(row, ensure_ascii=False).encode()
        sink = io.BytesIO()
        sidestep_worker.exchange(Fragmented(message(payload) * 4), sink, lambda x: x["label"])
        self.assertEqual(sink.getvalue(), message(row["label"].encode()) * 4)
        for corrupt in (b"x", b"\0" * 4, b"\xff" * 4, struct.pack("<I", 512) + b"short"):
            with self.assertRaises(ValueError):
                sidestep_worker.exchange(Fragmented(corrupt), io.BytesIO(), str)

    def test_no_second_hotkey(self):
        for cs in (REPO / "mod").glob("*.cs"):
            self.assertNotIn("Key.F" + "10", cs.read_text(encoding="utf-8"))
        self.assertIn("Key.F9", (REPO / "mod/ContinuousPlay.cs").read_text(encoding="utf-8"))


if __name__ == "__main__":
    with redirect_stdout(io.StringIO()):
        unittest.main()
