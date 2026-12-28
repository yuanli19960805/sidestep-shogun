"""Run with python -B -m unittest discover -s tests. All files are temporary."""
from contextlib import redirect_stdout
import hashlib
import io
import json
from pathlib import Path
import struct
import sys
import tempfile
from types import SimpleNamespace as Data
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "install"))
sys.path.insert(0, str(ROOT / "solver"))
sys.path.insert(0, str(ROOT / "tests"))
import deploy
import detect
import probe
import replay
import sidestep_worker
from sources import BRIDGE, LOCAL_SOURCES, Cache, REPO, RUNTIME, file_hash, render


def put(root, name, data=b"fake"):
    path = root / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    return path


def capture(root):
    return {f.relative_to(root): file_hash(f) for f in root.rglob("*") if f.is_file()}


class PairedReplay(unittest.TestCase):
    def test_each_runtime_uses_its_own_policy(self):
        result = Data(repeated=False, budget=700, attempts=512, best=Data(potion=1), first_covered=2,
                      first_available=2, count=456, risk=Data(attempts=17))
        engine = Data(search=mock.Mock(return_value=result))
        original = engine.search
        requests = []

        def reply(row):
            requests.append(row["autoDepth"])
            engine.search()
            return "ok"

        cb = Data(get_search=lambda: engine, CombatHistory=object, POTION=(None, "Edamame"),
                  STANDARD_DEPTH=10, PLAN_CAPACITY=5000, answer=reply)
        old, = replay.recommend(cb, [{}])
        cb.STANDARD_DEPTH = 12
        result.budget = 2200
        result.extra = Data(attempts=23)
        new, = replay.recommend(cb, [{}])
        self.assertEqual(requests, [10, 12])
        self.assertEqual((old["budget"], new["budget"]), (700, 2200))
        self.assertEqual((old["extraTransitions"], new["extraTransitions"]), (0, 23))
        self.assertIs(engine.search, original)
        result.attempts = result.budget + 1
        with self.assertRaises(ValueError):
            replay.recommend(cb, [{}])

    def test_single_unit_and_legacy_replays(self):
        device = Data(route_unit=2560, slots=4096)
        plan = Data(repeated=False, budget=2560, attempts=2558,
                    extra=Data(first_budget=2560, first_attempts=2048))
        replay.check_budget(Data(), device, plan)
        plan.budget = 7680
        with self.assertRaises(ValueError):
            replay.check_budget(Data(), device, plan)
        replay.check_budget(Data(NORMAL_UNITS=1, DANGER_UNITS=3), device, plan)
        plan.budget = 2560
        plan.extra.first_attempts = 2561
        with self.assertRaises(ValueError):
            replay.check_budget(Data(), device, plan)

    def test_referee_needs_observed_mechanics(self):
        state = Data(enemies=[])
        inspect = mock.Mock(return_value=(Data(invalid=False, chance_count=0, unknown=0, units=[Data(hp=5)]),
                                          Data(revived=0, lost=0, shield_breaks=0)))
        cb = Data(state_from_log=lambda row: state, MoveCode=lambda *args: args,
                  get_search=lambda: Data(inspect=inspect), MOVE=["Attack"])
        row = probe.basic()
        row["runtime"]["features"] = ["mechanics"]
        action = [0, -1, -1, -1]
        self.assertIsNone(replay.consequence(cb, row, action))
        inspect.assert_not_called()
        cb.mechanical_fixes_active = lambda board: "mechanics" in board["runtime"]["features"]
        self.assertEqual(replay.consequence(cb, row, action), [0, 0, 0, 0, 0])
        self.assertIs(inspect.call_args.kwargs["mechanical_fixes"], True)
        event = inspect.return_value[1]
        event.hits, event.lost = 1, 3
        self.assertEqual(replay.consequence(cb, row, action), [0, 0, 1, 3, 0])

    def test_snapshots_match_confirmed_decisions(self):
        transient = dict(type="state", seq=1, hero={"hp": 5}, enemies=[{}], tiles=[{}])
        actual = dict(transient, seq=4, hero={"hp": 4})
        data = [transient, dict(type="analysis", basedOnStateSeq=1),
                dict(event="step_ignored"), actual, dict(type="analysis", basedOnStateSeq=4),
                dict(event="decision", basedOnStateSeq=4), dict(actual, seq=7),
                dict(type="analysis", basedOnStateSeq=7), dict(event="potion")]
        stream = [json.dumps(x).encode() for x in data] + [b'{"type":']
        self.assertEqual(replay.snapshots(stream, 8), [actual])

    def test_paired_item_outcomes(self):
        death = [1, 0, 1, 1, 0, 0, 2, 0, 2]
        slower = [1, 0, 1, 1, 3, 1, 9, 1, 5]
        wound = [0, 0, 1, 2, 0, 0, 2, 1, 2]
        saved = [0, 0, 1, 1, 1, 0, 3, 1, 2]
        clean = [0, 0, 0, 0, 1, 0, 3, 1, 2]
        self.assertEqual(replay.compare_fights(death, slower), "worse")
        self.assertEqual(replay.compare_fights(death, saved), "better")
        self.assertEqual(replay.compare_fights(wound, saved), "worse")
        self.assertEqual(replay.compare_fights(wound, clean), "better")
        self.assertEqual(replay.compare_fights(death, None), "unresolved")

    def test_paired_damage_and_shield_ranking(self):
        move = dict(dose=None, action=[0, -1, -1, -1])
        other = dict(dose=None, action=[1, -1, -1, -1])
        shield = dict(dose="Shield", action=None)
        cases = [({}, move, other), ({}, other, move), ({}, move, move),
                 ({}, move, shield), ({}, None, other), ({}, move, other)]
        lost = [0, 0, 1, 1, 0]
        block = [0, 0, 0, 0, 1]
        safe = [0, 0, 0, 0, 0]
        with mock.patch.object(replay, "consequence", side_effect=[lost, block, safe, block, None, safe]):
            self.assertEqual(replay.adjudicate(None, cases),
                             ["better", "worse", "same", "unresolved", "unavailable", "unresolved"])
        # Within surviving outcomes, minimize hits before gross health loss.
        with mock.patch.object(replay, "consequence", side_effect=[[0, 0, 2, 2, 0], [0, 0, 1, 3, 0]]):
            self.assertEqual(replay.adjudicate(None, cases[:1]), ["better"])


class Package(unittest.TestCase):
    def test_only_combat_and_full_run_keys(self):
        for cs in (REPO / "mod").glob("*.cs"):
            self.assertNotRegex(cs.read_text(encoding="utf-8"), r"\bKey\.F(?!(?:9|11)\b)\d+\b")
        controls = (REPO / "mod/ContinuousPlay.cs").read_text(encoding="utf-8")
        self.assertIn("Key.F9", controls)
        self.assertIn("Key.F11", controls)
        self.assertIn('if (runPress && fullRun) return PauseAutomation("F11");', controls)
        self.assertIn('if (combatPress && autoplay) return PauseAutomation("F9");', controls)
        run = (REPO / "mod/FullRun.cs").read_text(encoding="utf-8")
        self.assertIn("runSaveData.hasRunInProgress", run)
        for blocked in ("Application.Quit", "captureDeltaTime", "lastSelectedDay =", "DeleteStored", "LabPrepare"):
            self.assertNotIn(blocked, run)
        self.assertIn('"start-cuda.request"', controls)
        self.assertNotIn('"start.request"', controls)

    def test_patch_only_bridge(self):
        lock = json.loads((REPO / "bridge/upstream.json").read_bytes())
        self.assertEqual(set(lock["files"]), BRIDGE)
        self.assertRegex(lock["revision"], r"^[a-f0-9]{40}$")
        for name, recipe in lock["files"].items():
            with self.subTest(name=name):
                self.assertFalse((REPO / name).exists())
                self.assertRegex(recipe["sha256"], r"^[a-f0-9]{64}$")
                self.assertRegex(recipe["result"], r"^[a-f0-9]{64}$")
        self.assertFalse((REPO / "solver/cuda-toolkit.path").exists())

    def test_runtime_inventory(self):
        sources = {file.relative_to(REPO).as_posix() for folder in ("mod", "solver")
                   for file in (REPO / folder).iterdir() if file.suffix in (".cs", ".cu", ".py")}
        self.assertEqual(sources, LOCAL_SOURCES)
        self.assertTrue(BRIDGE.isdisjoint(LOCAL_SOURCES))
        self.assertNotIn("solver/evaluator.py", BRIDGE)
        self.assertEqual(deploy.SOLVER_FILES, {Path(s).name for s in sources | BRIDGE if s.startswith("solver/")})

    def test_single_unit_probe(self):
        self.assertEqual(probe.CUDA_VERSION, "CUDA " + deploy.RELEASE)
        self.assertEqual(probe.basic()["autoDepth"], 12)
        plan = dict(zeroUseUnhurtWin="found", modeledUnhurtWin=True, uses=0, potion=None,
                    hpLost=0, hits=0, turns=1)
        ledger = dict(primary=300, siblings=5, review=12, extension=0, dice_trials=0)
        stats = dict(hybrid={"hardware": {"maxUnits": 1}}, routeAttempts=317, targetTotal=800,
                     routes=ledger, selection={"reason": "save"})
        meta = dict(evaluatorVersion=probe.CUDA_VERSION, backend="cuda", kernel="test",
                    searchDepth=12, depths={"12": [plan]}, runtime={"profile": "vanilla"}, forecasts=stats)

        def validate(fields, depth=12):
            text = f"VERSION {probe.CUDA_VERSION}\nBEST {depth} Attack -1 0 Attack\nANALYSIS " + json.dumps(fields)
            return probe.validate(text, "test", 800)

        self.assertEqual(validate(meta), meta)
        for bad in (None, {}, dict(ledger, siblings=6), dict(ledger, extension=-1, review=13)):
            with self.subTest(routes=bad), self.assertRaises(RuntimeError):
                validate(dict(meta, forecasts=dict(stats, routes=bad)))
        for change in (dict(uses=1), dict(potion="CoolUp"), dict(turns=2), dict(hits=1),
                       dict(modeledUnhurtWin=False), dict(zeroUseUnhurtWin="notFound")):
            with self.subTest(plan=change), self.assertRaises(RuntimeError):
                validate(dict(meta, depths={"12": [dict(plan, **change)]}))
        with self.assertRaises(RuntimeError):
            validate(dict(meta, forecasts=dict(stats, selection=dict(reason="preventDeath"))))
        for updates in (dict(targetTotal=799), dict(targetTotal=2400), dict(routeAttempts=801), dict(routeAttempts=0), dict(hybrid=None)):
            with self.subTest(updates=updates), self.assertRaises(RuntimeError):
                validate(dict(meta, forecasts=dict(stats, **updates)))
        for changes in (dict(searchDepth=10), dict(depths={"10": [{}]}), dict(kernel="stale")):
            with self.subTest(changes=changes), self.assertRaises(RuntimeError):
                validate(dict(meta, **changes))
        with self.assertRaises(RuntimeError):
            validate(meta, depth=10)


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

    @unittest.skipUnless(sys.platform == "win32", "Windows file sharing")
    def test_exclusive_setup_and_launch(self):
        import setup
        exe = self.game / detect.GAME
        with mock.patch.object(setup, "require_closed"):
            with setup.exclusive(self.game):
                self.assertEqual(exe.read_bytes(), b"fake")
                with self.assertRaisesRegex(RuntimeError, "同一遊戲"), setup.exclusive(self.game):
                    self.fail("concurrent installation")
                with setup.exclusive(self.game, writing=True):
                    with self.assertRaises(PermissionError):
                        exe.read_bytes()
            with setup.exclusive(self.game):
                self.assertEqual(exe.read_bytes(), b"fake")

    @unittest.skipUnless(sys.platform == "win32", "Windows file sharing")
    def test_game_starts_during_build(self):
        import setup
        before = capture(self.game)
        with mock.patch.object(setup, "require_closed", side_effect=[None, RuntimeError("game opened")]), \
             mock.patch.object(setup, "check_platform"), mock.patch.object(setup, "check_driver"), \
             mock.patch.object(setup, "loader_needed", return_value=False), \
             mock.patch.object(setup, "build", return_value=self.stage), self.assertRaisesRegex(RuntimeError, "game opened"):
            setup.main(["Install", "--game", str(self.game), "--cache", str(self.scratch), "--offline"])
        self.assertEqual(capture(self.game), before)

    def test_interrupt_just_after_replace(self):
        before = capture(self.game)
        original = deploy.replace
        fired = False

        def interrupt(path, source):
            nonlocal fired
            original(path, source)
            if not fired:
                fired = True
                raise KeyboardInterrupt

        with mock.patch.object(deploy, "replace", side_effect=interrupt), self.assertRaises(KeyboardInterrupt):
            deploy.install(self.game, self.stage)
        self.assertEqual(capture(self.game), before)

    def test_rollback_keeps_newer_external_edit(self):
        old = put(self.game, "BepInEx/plugins/ShogunStateLogger.dll", b"old")
        original = deploy.replace
        recovery = self.scratch / "recovery"

        def fail(path, source):
            if path == self.game / deploy.RECEIPT:
                old.write_bytes(b"new external content")
                raise PermissionError("receipt locked")
            original(path, source)

        real_temp = tempfile.mkdtemp
        def redirect(*args, **kwargs):
            if kwargs.get("prefix") == "sidestep-recovery-":
                return str(recovery)
            return real_temp(*args, **kwargs)

        with mock.patch.object(deploy, "replace", side_effect=fail), \
             mock.patch.object(tempfile, "mkdtemp", side_effect=redirect), \
             self.assertRaisesRegex(RuntimeError, "還原"):
            deploy.install(self.game, self.stage, True)
        self.assertEqual(old.read_bytes(), b"new external content")
        self.assertEqual((recovery / old.relative_to(self.game)).read_bytes(), b"old")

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

    def test_retired_helpers_verified_before_upgrade(self):
        deploy.install(self.game, self.stage)
        receipt = self.game / deploy.RECEIPT
        old = json.loads(receipt.read_bytes())
        for name in deploy.RETIRED:
            self.assertFalse(deploy.allowed(name))
            path = put(self.game, name, b"prior")
            old["files"][name] = dict(hash=file_hash(path), before=None)
        receipt.write_text(json.dumps(old), encoding="utf-8")
        path.write_bytes(b"modified")
        before = capture(self.game)
        with self.assertRaises(RuntimeError):
            deploy.install(self.game, self.stage)
        self.assertEqual(capture(self.game), before)
        path.write_bytes(b"prior")
        deploy.install(self.game, self.stage)
        for name in deploy.RETIRED:
            self.assertFalse((self.game / name).exists())
            self.assertNotIn(name, deploy.receipt(self.game))

    def test_upgrade_v9_receipt(self):
        self.check_upgrade_from("9.0.0")

    def test_upgrade_v10_receipt(self):
        self.check_upgrade_from("10.0.0")

    def test_upgrade_v10_patch_receipt(self):
        self.check_upgrade_from("10.0.1")

    def test_upgrade_v101_receipt(self):
        self.check_upgrade_from("10.1.0")

    def test_upgrade_v1011_receipt(self):
        self.check_upgrade_from("10.1.1")

    def test_upgrade_v1012_receipt(self):
        self.check_upgrade_from("10.1.2")

    def test_reuse_matching_runtime_kernel_only_on_reinstall(self):
        image = RUNTIME + "/solver/cuda_search_sm80-222222222222.cubin"
        path = put(self.game, image, b"compiled image")
        put(self.stage, image, b"compiled image")
        before = capture(self.game)
        with self.assertRaises(RuntimeError):
            deploy.install(self.game, self.stage)
        self.assertEqual(capture(self.game), before)
        (self.stage / image).unlink()
        deploy.install(self.game, self.stage)
        put(self.stage, image, b"compiled image")
        deploy.install(self.game, self.stage)
        self.assertNotIn(image, deploy.receipt(self.game))
        self.assertEqual(path.read_bytes(), b"compiled image")
        put(self.stage, image, b"different image")
        current = capture(self.game)
        with self.assertRaises(RuntimeError):
            deploy.install(self.game, self.stage, True)
        self.assertEqual(capture(self.game), current)
        deploy.remove(self.game)
        self.assertEqual(capture(self.game), before)

    def check_upgrade_from(self, previous):
        before = capture(self.game)
        deploy.install(self.game, self.stage)
        receipt = self.game / deploy.RECEIPT
        record = json.loads(receipt.read_bytes())
        record["release"] = previous
        receipt.write_text(json.dumps(record), encoding="utf-8")
        put(self.stage, RUNTIME + "/solver/cuda_search.cu", b"new kernel")
        deploy.install(self.game, self.stage)
        self.assertEqual(json.loads(receipt.read_bytes())["release"], deploy.RELEASE)
        self.assertEqual((self.game / RUNTIME / "solver/cuda_search.cu").read_bytes(), b"new kernel")
        deploy.remove(self.game)
        self.assertEqual(capture(self.game), before)

    def test_upgrade_unversioned_receipt(self):
        before = capture(self.game)
        old_image = RUNTIME + "/solver/cuda_search_sm80-111111111111.cubin"
        new_image = RUNTIME + "/solver/cuda_search_sm80-222222222222.cubin"
        put(self.stage, old_image)
        deploy.install(self.game, self.stage)
        receipt = self.game / deploy.RECEIPT
        record = json.loads(receipt.read_bytes())
        del record["release"]
        receipt.write_text(json.dumps(record), encoding="utf-8")
        (self.stage / old_image).unlink()
        put(self.stage, new_image)
        deploy.install(self.game, self.stage)
        self.assertFalse((self.game / old_image).exists())
        self.assertTrue((self.game / new_image).is_file())
        self.assertEqual(json.loads(receipt.read_bytes())["release"], deploy.RELEASE)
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

    def test_keep_reconfigured_loader(self):
        (self.game / "BepInEx/plugins/other.dll").unlink()
        put(self.stage, "winhttp.dll", b"loader")
        put(self.stage, "doorstop_config.ini", b"original")
        deploy.install(self.game, self.stage)
        config = put(self.game, "doorstop_config.ini", b"customized")
        deploy.remove(self.game)
        self.assertEqual(config.read_bytes(), b"customized")
        self.assertEqual((self.game / "winhttp.dll").read_bytes(), b"loader")
        self.assertFalse((self.game / deploy.RECEIPT).exists())

    def test_replace_legacy_is_limited_to_plugin_files(self):
        put(self.game, "BepInEx/plugins/ShogunStateLogger.dll", b"previous")
        put(self.game, RUNTIME + "/solver/rules.py", b"unmanaged")
        before = capture(self.game)
        with self.assertRaises(RuntimeError):
            deploy.install(self.game, self.stage, True)
        self.assertEqual(capture(self.game), before)

    def test_corrupt_backup_stops_upgrade_and_removal(self):
        plugin = "BepInEx/plugins/ShogunStateLogger.dll"
        put(self.game, plugin, b"legacy")
        deploy.install(self.game, self.stage, True)
        put(self.game, deploy.backup_name(deploy.receipt(self.game)[plugin]["before"]), b"corrupt")
        before = capture(self.game)
        with self.assertRaises(RuntimeError):
            deploy.install(self.game, self.stage, True)
        with self.assertRaises(RuntimeError):
            deploy.remove(self.game)
        self.assertEqual(capture(self.game), before)

    def test_removal_rollback_retains_installed_and_original_files(self):
        put(self.game, "BepInEx/plugins/ShogunStateLogger.dll", b"legacy")
        before = capture(self.game)
        deploy.install(self.game, self.stage, True)
        installed = capture(self.game)
        original = deploy.replace

        def locked(path, source):
            if path == self.game / deploy.RECEIPT and source is None:
                raise PermissionError("locked receipt")
            original(path, source)

        with mock.patch.object(deploy, "replace", side_effect=locked):
            with self.assertRaisesRegex(PermissionError, "locked receipt"):
                deploy.remove(self.game)
        self.assertEqual(capture(self.game), installed)
        deploy.remove(self.game)
        self.assertEqual(capture(self.game), before)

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


if __name__ == "__main__":
    with redirect_stdout(io.StringIO()):
        unittest.main()
