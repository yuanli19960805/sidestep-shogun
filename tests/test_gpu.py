"""Optional tests with assembled sources. Requires no player records."""
from pathlib import Path
import json
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "install"))
from probe import basic, F9_DEPTH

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


def ambush():
    row = basic()
    row.update(cells=7, turn=3, wave=None, potions=["CoolUp", "MassCurse", "Shield"], potionCount=3)
    row["hero"].update(kind="Wanderer", cell=3, hp=1, maxHp=5, queue=[],
                       special=dict(name="SwapSpecialMove", cooldown=3, charge=0, charged=False))
    foe = row["enemies"][0]
    attack = dict(row["tiles"][0]["attack"], cooldown=3)
    foe.update(cell=2, hp=4, maxHp=4, facing="Right", action="Attack", queue=[attack],
               memory=dict(firstTurn=False))
    row["enemies"].append(dict(foe, cell=4, facing="Left", elite="Heavy"))
    row["tiles"] = [
        dict(attack=dict(attack, tileEffect="FreePlay"), where="HandTileContainer",
             turnsBeforeCharged=2, charged=False),
        dict(attack=dict(attack, name="Arrow", range=list(range(1, 11))), where="HandTileContainer",
             turnsBeforeCharged=2, charged=False),
    ]
    return row


def cornered_monk(hp=1):
    row = basic()
    row.update(cells=7, turn=4, wave=None, skills=[dict(name="TwoFacedDancer", level=1)])
    row["hero"].update(kind="Monk", cell=0, hp=1, maxHp=5, queue=[], freeFlipUsed=False,
                       special=dict(name="SharpTurnSpecialMove", cooldown=3, charge=0, charged=False))
    tile = row["tiles"][0]
    tile.update(where="HandTileContainer", turnsBeforeCharged=3, charged=False)
    tile["attack"].update(cooldown=3)
    row["enemies"][0].update(cell=1, hp=hp, maxHp=hp, action="Attack", queue=[tile["attack"]],
                             memory=dict(firstTurn=False))
    return row


def auto(row):
    device = solver.get_search()
    device.history = solver.CombatHistory()
    device._speed = 100
    response = solver.answer(row)
    if response.startswith("ERROR"):
        raise AssertionError(response.splitlines()[0])
    info = json.loads(next(s[9:] for s in response.splitlines() if s.startswith("ANALYSIS ")))
    return info["depths"][str(F9_DEPTH)][0], info["forecasts"]


@unittest.skipIf(solver is None, "Run this file directly with a runtime directory")
class Device(unittest.TestCase):
    def test_intent_and_special_step_boundaries(self):
        row = basic()
        row["enemies"][0].update(action="PlayTile", tileToPlay="UndocumentedModAttack")
        self.assertIn("ERROR CUDA paused: unknown enemy tile", solver.answer(row))
        plan = solver.Plan()
        plan.special_steps = 1 << 31
        plan.special_high = (1 << 15) | 1
        self.assertEqual([i for i in range(48) if plan.used_special(i)], [31, 32, 47])

    def test_mindfulness_duel(self):
        row = basic()
        row.update(cells=2, turn=3, wave=None, skills=[dict(name="Mindfulness", level=1)])
        row["hero"].update(cell=0, hp=1, maxHp=1, queue=[],
                           special=dict(name="NoSpecialMove", cooldown=0, charge=0))
        row["enemies"][0].update(cell=1, elite="Quick", memory=dict(firstTurn=False))
        tile = row["tiles"][0]
        tile.update(where="HandTileContainer", turnsBeforeCharged=4, charged=False)
        tile["attack"].update(value=1, baseValue=1, cooldown=4, tileEffect="FreePlay")
        best, stats = auto(row)
        self.assertEqual(best["line"][:3], ["Wait", "Wait", "Attack Katana"])
        self.assertTrue(best["modeledUnhurtWin"])
        self.assertEqual(best["turns"], 3)
        self.assertFalse(best["hits"])
        self.assertEqual(stats["firstActions"]["covered"], stats["firstActions"]["available"])
        h = stats["hybrid"]
        self.assertEqual(h["dangerTurnLimit"], 24)
        self.assertEqual(h["frontierEdges"], stats["riskSearch"]["attempts"] + h["dangerEdges"])

    def test_three_items_before_lethal_attack(self):
        row = ambush()
        best, stats = auto(row)
        doses = best["consumablePlan"]
        self.assertEqual(len(doses), 3, best)
        self.assertCountEqual([u["potion"] for u in doses], row["potions"])
        self.assertEqual([u["beforeAction"] for u in doses], [1, 1, 1])
        self.assertEqual([u["commitNow"] for u in doses], [True, False, False])
        self.assertEqual(best["potion"], doses[0]["potion"])
        self.assertTrue(best["modeledUnhurtWin"], best)
        self.assertEqual((best["turns"], best["firstShieldBreaks"], best["hits"]), (4, 1, 0))
        # Once a swap can move the front enemy, one item suffices.
        row["enemies"][1]["elite"] = "None"
        easier, _ = auto(row)
        self.assertTrue(easier["modeledUnhurtWin"], easier)
        self.assertEqual((easier["potion"], easier["uses"]), ("CoolUp", 1))

    def test_free_turn_kick(self):
        for hp in (1, 3):
            with self.subTest(hp=hp):
                best, stats = auto(cornered_monk(hp))
                self.assertEqual(best["line"], ["Flip"] * (2 * hp))
                self.assertTrue(best["modeledUnhurtWin"], best)
                self.assertEqual((best["turns"], best["hits"], best["hpLost"]), (0, 0, 0))
                self.assertEqual(stats["hybrid"]["unthinnedPaidTurns"], 0)

    def test_controlled_budget_and_feedback(self):
        _, stats = auto(basic())
        self.assertLess(stats["targetTotal"], solver.PLAN_CAPACITY)
        self.assertLessEqual(stats["routeAttempts"], stats["targetTotal"])
        h = stats["hybrid"]
        self.assertEqual(h["feedbackPercent"], 100)
        self.assertEqual(h["suffixSeeds"], 0)
        self.assertLessEqual(h["unthinnedPaidTurns"], h["deepestPaidTurn"])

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
        self.assertIn(f"BEST {F9_DEPTH} Attack", solver.answer(row))
        row["tiles"][0]["attack"]["name"] = "OutOfScope"
        self.assertIn("ERROR CUDA paused:", solver.answer(row))

    def test_reinforcement(self):
        row = flank()
        answer = solver.answer(row)
        self.assertIn(f"BEST {F9_DEPTH} PlayTile 0", answer, answer[:140])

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
        self.assertGreater(stats["routeAttempts"], 0)
        self.assertLessEqual(stats["routeAttempts"], stats["targetTotal"])
        self.assertLessEqual(stats["targetTotal"], solver.PLAN_CAPACITY)
        self.assertTrue(stats["hybrid"])

    def test_runtime_switch(self):
        row = basic()
        self.assertIn('"profile":"vanilla"', solver.answer(row))
        row.update(seq=2, runtime=dict(profile="modded", active=1, features=["elite"]))
        self.assertIn('"profile":"modded"', solver.answer(row))

    def test_mirror_respects_unknown_mod_and_capacity(self):
        row = basic()
        _, stats = auto(row)
        proof = stats["mirror"]
        self.assertEqual((proof["status"], proof["worstPaid"]), ("proven", 1))
        self.assertTrue(proof["verifiedExemplar"])
        row["runtime"] = dict(profile="modded", active=1, other=1, features=[])
        _, stats = auto(row)
        self.assertEqual(stats["mirror"]["status"], "unknown")
        self.assertFalse(stats["mirror"]["policyFirstApplied"])
        self.assertEqual(stats["mirror"]["stop"], "unverifiedModProfile")
        device = solver.get_search()
        old = getattr(device, "_mirror_test", None)
        try:
            device._mirror_test = dict(nodes=1, edges=1)
            _, stats = auto(basic())
            self.assertEqual(stats["mirror"]["status"], "unknown")
            self.assertFalse(stats["mirror"]["policyFirstApplied"])
        finally:
            device._mirror_test = old

    def test_patience_charges_on_paid_turns(self):
        for effect, paid in (("None", 4), ("FreePlay", 3)):
            with self.subTest(effect=effect):
                row = basic()
                row.update(cells=7, wave=None)
                row["hero"].update(cell=3, facing="Left", queue=[], hp=5, maxHp=5)
                row["hero"]["special"]["enabled"] = False
                row["enemies"][0].update(kind="TwinTachi", cell=2, facing="Right", hp=2, maxHp=2,
                                         memory=dict(firstTurn=False))
                tile = row["tiles"][0]
                tile.update(where="HandTileContainer")
                tile["attack"].update(name="BladeOfPatience", value=0, baseValue=0,
                                      cooldown=6, tileEffect=effect)
                best, stats = auto(row)
                self.assertEqual(best["line"][0], "PlayTile BladeOfPatience")
                self.assertEqual(best["hpLost"], 0)
                self.assertEqual(stats["mirror"]["status"], "proven")
                self.assertEqual(stats["mirror"]["worstPaid"], paid)

    def test_manual_depths(self):
        row = basic()
        del row["autoDepth"]
        reply = solver.answer(row)
        for depth in range(1, 5):
            self.assertIn(f"BEST {depth} Attack", reply, reply[:170])


if __name__ == "__main__":
    unittest.main()
