"""Optional tests with assembled sources. Requires no player records."""
from pathlib import Path
import json
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "install"))
from probe import basic

if __name__ == "__main__" and len(sys.argv) > 1:
    RUNTIME = Path(sys.argv.pop(1)).resolve()
    sys.path.insert(0, str(RUNTIME / "solver"))
    import cuda_backend as solver
else:
    solver = None


def flank():
    row = basic()
    hero = row["hero"]
    hero.update(cell=0, queue=[])
    hero["special"].update(charge=3, charged=True)
    units = row["enemies"]
    units[0].update(cell=3, hp=4, maxHp=4, action="PlayTile", tileToPlay="Katana", elite="Heavy")
    units.append(dict(units[0], kind="Sniper", cell=4, tileToPlay="Volley",
                      memory=dict(firstTurn=False, lastTilePlayed="Volley")))
    row["wave"] = dict(number=2, total=4, isLast=False, turnsUntilNext=1, nextBlockedByCrowding=False)
    row["tiles"] = []
    for name, value, offsets in (("Spear", 2, [1, 2]), ("SmokeBomb", 1, [1, 2, 3, 4])):
        attack = dict(name=name, value=value, cooldown=5, range=offsets,
                      closestTargetOnly=name != "Spear", directional=True)
        row["tiles"].append(dict(attack=attack, where="HandTileContainer", turnsBeforeCharged=0, charged=True))
    return row


def boss_board(kind, cell, hero_cell, action):
    row = basic()
    row.update(cells=7, room="BossRoom", wave=None)
    row["hero"].update(cell=hero_cell, facing="Left", queue=[])
    row["tiles"][0].update(where="HandTileContainer")
    row["enemies"][0].update(kind=kind, cell=cell, hp=32, maxHp=32, action=action,
                             memory=dict(firstTurn=False, corrupted=False))
    return row


def auto(row):
    device = solver.get_search()
    device.history = solver.CombatHistory()
    response = solver.answer(row)
    if response.startswith("ERROR"):
        raise AssertionError(response.splitlines()[0])
    info = json.loads(next(s[9:] for s in response.splitlines() if s.startswith("ANALYSIS ")))
    return info["depths"]["10"][0], info["forecasts"]


@unittest.skipIf(solver is None, "Run this file directly with a runtime directory")
class Device(unittest.TestCase):
    def test_choose_adapter(self):
        devices = [(0, 0, "older", 61, 3000), (1, 1, "newer", 86, 12000), (2, 2, "other", 170, 24000)]
        targets = (60, 61, 80, 86)
        self.assertEqual(solver.choose_device(devices, targets)[0], 1)
        self.assertEqual(solver.choose_device(devices, targets, "0")[-1], "61")
        self.assertEqual(solver.choose_device(devices, (60, 80))[-1], "80")
        with self.assertRaises(solver.CudaUnavailable):
            solver.choose_device(devices, targets, 2)
        with self.assertRaises(solver.CudaUnavailable):
            solver.choose_device([], targets)

    def test_adjacent_and_unknown(self):
        row = basic()
        self.assertIn("BEST 10 Attack", solver.answer(row))
        row["tiles"][0]["attack"]["name"] = "OutOfScope"
        self.assertIn("ERROR CUDA paused:", solver.answer(row))

    def test_reinforcement(self):
        row = flank()
        answer = solver.answer(row)
        self.assertIn("BEST 10 PlayTile 0", answer, answer[:140])

    def test_telegraphed_dash_and_spear(self):
        row = boss_board("IwaoBoss", 4, 6, "Attack")
        # An independent delayed hit also covers the last square.
        row.update(potions=["Shield"], potionCount=1, hazards=[dict(damage=1, groups=[[6]])])
        template = row["tiles"][0]["attack"]
        row["enemies"][0].update(facing="Right", queue=[
            dict(template, name="Dash", value=None, baseValue=None, range=[]),
            dict(template, name="Spear", closestTargetOnly=False, range=[1, 2])])
        device = solver.get_search()
        for hazards, expected in (([], [2, 2, 2, 2, 0, 0, 0, 0]),
                                  (row["hazards"], [3, 2, 3, 3, 1, 0, 1, 1])):
            state = solver.state_from_log(dict(row, hazards=hazards))
            loss = []
            for option in (0, solver.POTION.index("Shield")):
                for code in ((0, -1), (1, -1), (3, -1), (4, 0)):
                    move = solver.MoveCode(*code, -1, -1)
                    _, events = device.inspect(state, move, potion=option)
                    loss.append(events.lost)
            self.assertEqual(loss, expected)
        best, stats = auto(row)
        self.assertEqual(best["potion"], "Shield")
        self.assertEqual(best["line"][0], "MoveLeft")
        self.assertEqual(best["firstHpLost"], 0)
        self.assertEqual(best["firstShieldBreaks"], 1)
        self.assertLessEqual(stats["routeAttempts"], 3600)

    def test_runtime_switch(self):
        row = basic()
        self.assertIn('"profile":"vanilla"', solver.answer(row))
        row.update(seq=2, runtime=dict(profile="modded", active=1, features=["elite"]))
        self.assertIn('"profile":"modded"', solver.answer(row))

    def test_manual_depths(self):
        row = basic()
        del row["autoDepth"]
        reply = solver.answer(row)
        for depth in range(1, 5):
            self.assertIn(f"BEST {depth} Attack", reply, reply[:170])


if __name__ == "__main__":
    unittest.main()
