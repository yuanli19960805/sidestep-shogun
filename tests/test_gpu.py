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


def case(name):
    return json.loads((ROOT / "tests/cases.json").read_bytes())[name]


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


def exposed(shield):
    """The attack lands while the hero loads the only tile."""
    row = basic()
    row.update(cells=2, turn=3, wave=None)
    row["hero"].update(cell=0, queue=[], shield=shield,
                       special=dict(name="NoSpecialMove", cooldown=0, charge=0, enabled=False))
    tile = row["tiles"][0]
    tile.update(where="HandTileContainer")
    row["enemies"][0].update(cell=1, action="Attack", queue=[dict(tile["attack"])],
                             memory=dict(firstTurn=False))
    return row


def auto(row, *, reset=True):
    device = solver.get_search()
    if reset:
        device.history = solver.CombatHistory()
    response = solver.answer(row)
    if response.startswith("ERROR"):
        raise AssertionError(response.splitlines()[0])
    info = json.loads(next(s[9:] for s in response.splitlines() if s.startswith("ANALYSIS ")))
    if set(info["depths"]) != {str(F9_DEPTH)} or info["autoplayMode"] != "standard":
        raise AssertionError("Unexpected F9 response")
    best, stats = info["depths"][str(F9_DEPTH)][0], info["forecasts"]
    zero = best["modeledUnhurtWin"] and not best["uses"]
    if best["zeroUseUnhurtWin"] != ("found" if zero else "notFound"):
        raise AssertionError(best)
    if zero and (best["potion"] or best["consumablePlan"] or "\nPOTION " in response):
        raise AssertionError("Item dispatched on a zero-use win")
    h, extra = stats["hybrid"], stats["extraSearch"]
    hw = h["hardware"]
    unit = device.route_unit
    blocks = min(device.active_blocks.values(), default=None)
    if (hw["smCount"], hw["blocksPerSM"], hw["blockThreads"], hw["scratchSlots"], hw["routeUnit"]) != (
            device.sm_count, blocks, solver.BLOCK_THREADS, device.slots, unit):
        raise AssertionError(hw)
    limit, attempts = stats["targetTotal"], stats["routeAttempts"]
    issued = [line for line in response.splitlines() if line.startswith(("BEST ", "POTION "))]
    if (len(issued) != 1 or issued[0].startswith("POTION ") != bool(best["potion"])
            or ("mirror" in stats) or not stats["selection"]["requiresNewSnapshot"]
            or set(stats["routes"]) != {"primary", "siblings", "review", "extension", "dice_trials"}
            or attempts != sum(stats["routes"].values()) or stats["stages"][0]["allowPotions"]
            or [x["name"] for x in stats["stages"]] != ["zero", "rescue", "review"]):
        raise AssertionError((issued, stats["selection"], stats["routes"]))
    if not (unit == solver.hardware_unit(device.sm_count, tuple(device.active_blocks.values()), device.slots)
            and hw["maxUnits"] == 1 and limit == h["routeLimit"] == unit
            and hw["mode"] == "normal"
            and extra["baselineBudget"] == unit
            and extra["passes"] == extra["transitions"] == h["dangerEdges"] == 0
            and stats["comparisonDepth"] in (12, 16)
            and 0 < extra["baselineAttempts"] <= extra["baselineBudget"]
            and extra["baselineAttempts"] <= attempts <= limit
            and stats["budgetUnused"] == limit - attempts
            and attempts == sum(stage["evaluated"] for stage in stats["stages"])):
        raise AssertionError((hw, extra, stats["stages"], attempts, limit))
    return best, stats


@unittest.skipIf(solver is None, "Run this file directly with a runtime directory")
class Host(unittest.TestCase):
    def test_shield_requires_an_identical_paid_opening(self):
        report = solver.SearchReport()
        report.compared_depth = 12
        z, p = report.baseline, report.best
        for line in (z, p):
            line.length = line.turns = 12
            line.actions[0] = solver.MoveCode(4, 2, -1, -1)
            line.first_paid = line.alive = 1
            line.covered, line.split, line.span, line.samples = 3, 2, 4, 4
        z.lost = z.first_lost = 2
        p.potion, p.intact = solver.SHIELD, 3
        p.uses = p.first_shield_breaks = p.shield_breaks = p.dose_at = 1
        self.assertTrue(solver.protects_window(report, p))
        self.assertFalse(solver.prepared_after_dose(p))
        for obj, key, value in ((p, "first_paid", 0), (z, "first_paid", 0),
                                (p, "intact", 2), (p, "covered", 2), (p, "split", 1),
                                (z, "samples", 3), (p, "samples", 3), (z, "model_unknown", 8),
                                (p.actions[0], "a", 1), (report.selection, "zero_intact", 1)):
            original = getattr(obj, key)
            setattr(obj, key, value)
            self.assertFalse(solver.protects_window(report, p), key)
            setattr(obj, key, original)

    def test_overdue_wave_does_not_disguise_a_loop(self):
        history = solver.CombatHistory()
        data, plan = solver.Input(), solver.Plan()
        plan.length = 1

        def note(seq, wave):
            data.board.wave = wave
            history.note_command(dict(seq=seq, turn=seq), data, plan)
            self.assertEqual(data.board.wave, wave)

        data.board.units[0].hp = 3
        note(1, 1)
        note(2, 0)
        note(2, 0)  # A second solve of a single frame is not a move.
        data.board.units[0].hp = 2
        note(3, -1)
        data.board.units[0].hp = 3
        note(4, -2)
        with self.assertRaisesRegex(solver.CudaUnavailable, "repeated identical"):
            note(5, -3)
        self.assertEqual(data.board.wave, -3)

    def check_layout(self, slots):
        # Inspect types without allocating the entire device buffer.
        fields = dict(solver.output_layout(slots)._fields_)
        self.assertEqual(fields["plans"]._length_, slots)
        for name in ("table", "pair_table"):
            size = fields[name]._length_
            self.assertEqual(size, 2 * slots)
            self.assertEqual(size & (size - 1), 0)
            self.assertLess(size, 1 << 31)

    def test_storage_and_occupancy(self):
        gib = 1 << 30
        self.assertEqual(len(solver.Output().by_window), solver.MAIN_LIMIT + 1)
        for sms, total, free, slots in ((8, 8, 6, 4096), (24, 8, 6, 8192), (64, 8, 6, 16384),
                                        (128, 24, 20, 32768), (128, 24, 1, 8192), (128, 2, 2, 8192)):
            with self.subTest(sms=sms, total=total, free=free):
                self.assertEqual(solver.storage_slots(sms, total * gib, free * gib), slots)
                self.check_layout(slots)
        for bad in (2048, 6144, solver.MAX_SLOTS + 1, solver.MAX_SLOTS * 2):
            with self.assertRaises(ValueError):
                solver.output_layout(bad)
        self.assertEqual(solver.hardware_unit(20, (4, 3, 6), 8192), 20 * 3 * 64)
        self.assertEqual(solver.hardware_unit(20, (), 8192), 20 * 4 * 64)
        self.assertEqual(solver.hardware_unit(20, (0, 3), 8192), 20 * 4 * 64)
        self.assertEqual(solver.hardware_unit(40, (8, 6), 8192), 8192)

    def test_large_sm_counts_and_memory_limits(self):
        gib = 1 << 30
        self.assertEqual(solver.MAX_SLOTS, 1 << 26)
        for sms, total, free, slots, unit in (
                (10, 3, 2, 4096, 2560),
                (128, 24, 20, 32768, 32768),
                (129, 32, 24, 65536, 33024),
                (170, 32, 24, 65536, 43520),
                (170, 32, 7, 65536, 43520),
                (170, 32, 6, 32768, 32768),
                (170, 32, 2, 16384, 16384),
                (170, 12, 10, 32768, 32768),
                (300, 64, 32, 131072, 76800)):
            with self.subTest(sms=sms, total=total, free=free):
                size = solver.storage_slots(sms, total * gib, free * gib)
                self.assertEqual(size, slots)
                self.assertEqual(solver.hardware_unit(sms, (5, 4, 6, 4), size), unit)
                self.assertLessEqual(unit, size)
        for slots in (65536, solver.MAX_SLOTS):
            self.check_layout(slots)

    def test_continuation_context_and_limits(self):
        row = {"combatEpoch": 3, "potions": ["Edamame", "Shield"], "coins": 10,
               "enemies": [{"memory": {"actorId": 9}}]}
        original = solver.continuation_context(row)
        for diff in ({"combatEpoch": 4}, {"coins": 11}, {"potions": ["Shield", "Edamame"]},
                     {"groundItems": [{"cell": 3}]}, {"enemies": [{"memory": {"actorId": 12}}]}):
            self.assertNotEqual(original, solver.continuation_context({**row, **diff}))
        line = solver.Plan()
        line.alive = 1
        line.length = 4
        line.arrival = 2*512+3
        self.assertTrue(solver.prepared_route(line))
        for field in ("shield_breaks", "first_pickups", "uses", "potion", "sampled_events",
                      "reply_partial", "lost", "hits", "revived"):
            setattr(line, field, 1)
            self.assertFalse(solver.prepared_route(line), field)
            setattr(line, field, 0)
        line.split = 4
        line.samples = line.span = 2
        self.assertTrue(solver.prepared_route(line))
        line.split = 3
        self.assertFalse(solver.prepared_route(line))
        line.split = 4
        line.samples = 1
        self.assertFalse(solver.prepared_route(line))

    def test_a_completed_fight_is_protected_after_turn_three(self):
        r = solver.SearchReport()
        r.compared_depth = 12
        z, p = r.baseline, r.best
        r.selection.mixed_target = 1
        z.alive = z.hits = z.lost = z.complete = 1
        z.length = z.turns = z.covered = 4
        p.potion = p.alive = p.uses = 1
        p.length = p.turns = p.covered = 12
        self.assertIsNone(solver.authorization_reason(r, p))
        p.complete = 1
        self.assertEqual(solver.authorization_reason(r, p), 1)

    def test_forced_opening_can_save_hp_in_a_won_fight(self):
        r = solver.SearchReport()
        r.compared_depth = 12
        r.selection.forced_hit = r.selection.mixed_target = 1
        z, p = r.baseline, r.best
        for line in (z, p):
            line.alive = line.complete = line.first_paid = 1
            line.length = line.turns = line.covered = 12
        z.first_lost = z.first_hits = 1
        z.lost, z.hits = 3, 2
        p.potion, p.lost = solver.SHIELD, 2
        p.first_shield_breaks = p.shield_breaks = p.hits = p.uses = 1
        self.assertEqual(solver.authorization_reason(r, p), 1)
        for field, value in (("complete", 0), ("first_lost", 1), ("lost", 3),
                             ("uses", 2), ("revived", 1), ("model_unknown", 8)):
            original = getattr(p, field)
            setattr(p, field, value)
            self.assertIsNone(solver.authorization_reason(r, p), field)
            setattr(p, field, original)
        r.selection.zero_intact = 1
        self.assertIsNone(solver.authorization_reason(r, p))

    def test_local_survival_requires_a_paid_turn_and_audited_reply(self):
        r = solver.SearchReport()
        r.compared_depth = 12
        z, p, s = r.baseline, r.best, r.selection
        z.length = z.turns = z.covered = z.lost = z.hits = 1
        p.length = p.potion = p.alive = p.uses = p.turns = p.covered = p.checkpoint = 1
        p.first_lost = p.lost = 2
        s.immediate = s.emergency = s.mixed_target = 1
        s.rescue_checks = r.review = 9
        s.rescue_outcomes = 6
        self.assertEqual(solver.authorization_reason(r, p), 4)
        for obj, field, value in ((z, "alive", 1), (z, "turns", 2), (z, "split", 1),
                                  (p, "alive", 0), (p, "collected", 1), (p, "turns", 0),
                                  (p, "potion", solver.DICE), (p, "uses", 2), (p, "model_unknown", 2),
                                  (s, "immediate", 0), (s, "rescue_outcomes", 0),
                                  (s, "rescue_checks", 8), (r, "review", 8)):
            old = getattr(obj, field)
            setattr(obj, field, value)
            self.assertIsNone(solver.authorization_reason(r, p), field)
            setattr(obj, field, old)

        # The item changes the support of the draw. Both sets must close.
        z.split = p.split = 1
        z.span = z.samples = 7
        p.span = p.samples = 6
        s.rescue_checks = 19
        s.lethal_checks = 185
        r.review = 204
        self.assertEqual(solver.authorization_reason(r, p), 4)
        for obj, field in ((z, "samples"), (p, "samples"), (r, "review")):
            setattr(obj, field, getattr(obj, field) - 1)
            self.assertIsNone(solver.authorization_reason(r, p), field)
            setattr(obj, field, getattr(obj, field) + 1)
        s.lethal_checks = 0
        self.assertIsNone(solver.authorization_reason(r, p))

    def test_after_dose_prefix_requires_one_item_and_no_early_reveal(self):
        p = solver.Plan()
        p.length = 5
        p.potion = p.uses = p.alive = 1
        p.safe_paid = 2
        self.assertTrue(solver.prepared_after_dose(p))
        p.split = p.samples = p.span = 2
        self.assertTrue(solver.prepared_after_dose(p))
        for name, changed in (("uses", 2), ("split", 1), ("samples", 1), ("safe_paid", 0),
                              ("collected", 1), ("reply_partial", 1), ("potion", solver.DICE)):
            saved = getattr(p, name)
            setattr(p, name, changed)
            self.assertFalse(solver.prepared_after_dose(p), name)
            setattr(p, name, saved)
        p.before[1] = 2
        self.assertFalse(solver.prepared_after_dose(p))

    def test_packed_cost_agrees_with_reply_and_reroll_order(self):
        p = solver.Plan()
        p.alive = 1
        p.hits = p.lost = 2
        p.response = 3 << 16 | 1 << 8 | 1
        self.assertEqual(solver.protected_risk(p), (0, 0, 3, 1, 1))
        self.assertEqual(solver.reply_cost(p.response), dict(dead=False, revivals=0, hpLost=3, hits=1, shieldBreaks=1))
        self.assertEqual(solver.dice_risk(3 << 8 | 1), (3, 1))
        self.assertEqual(solver.dice_risk(solver.DICE_DEATH | 7 << 8 | 4), (2055, 4))
        p.response = 0
        p.light_cost = 1023 << 16 | 254 << 8
        self.assertEqual(solver.protected_risk(p), (0, 0, 1023, 255, 0))

    def test_device_selection_never_crosses_architecture_family(self):
        # Host-only arithmetic. No driver load or secondary compilation.
        for sm, native in ((100, 100), (103, 100), (120, 120), (121, 120)):
            selected = solver.choose_device([(0, 0, "candidate", sm, 32 << 30)], (61, 86, 100, 120))
            self.assertEqual(selected[-1], str(native))
        with self.assertRaises(solver.CudaUnavailable):
            solver.choose_device([(0, 0, "candidate", 120, 32 << 30)], (61, 86, 100))

    def test_fresh_continuation_retains_only_equal_cost_wins(self):
        report = solver.SearchReport()
        report.hybrid.checked = report.hybrid.warm = 1
        for route, slot in ((report.certified, 2), (report.best, 4)):
            route.length = route.turns = 6
            route.alive = route.complete = 1
            route.actions[0].kind = 4
            route.actions[0].a = slot
        report.best.continued = 1
        self.assertEqual(solver.guard_decision(report).actions[0].a, 4)
        report.hybrid.checked = 0
        self.assertEqual(solver.guard_decision(report).actions[0].a, 2)
        report.hybrid.checked = 1
        for field in ("shield_breaks", "hits", "lost", "revived", "reply_partial",
                      "model_unknown", "turns", "length", "policy_equips"):
            report.best = report.certified
            report.best.continued = 1
            report.best.actions[0].a = 4
            setattr(report.best, field, getattr(report.best, field) + 2)
            self.assertEqual(solver.guard_decision(report).actions[0].a, 2, field)

    def test_saved_win_survives_item_override(self):
        for code, name in enumerate(solver.POTION[1:], 1):
            with self.subTest(potion=name):
                report = solver.SearchReport()
                saved, other = report.certified, report.best
                saved.complete = saved.alive = other.complete = other.alive = 1
                saved.length = saved.turns = 4
                saved.shield_breaks = 1
                other.length = other.turns = other.uses = other.trade = 1
                other.potion = code
                self.assertTrue(solver.zero_item_finish(report))
                self.assertFalse(solver.zero_item_finish(report, shields_ok=False))
                winner = solver.guard_decision(report)
                self.assertEqual((winner.turns, winner.shield_breaks, winner.uses), (4, 1, 0))
                self.assertEqual(winner.consumables(), [])
                self.assertEqual(report.runner.potion, code)

    def test_commands_then_loads_then_turns(self):
        # A free action still counts as a command. Compare the worst policy costs.
        for costs, other in (((2, 1, 2), (3, 0, 1)),
                             ((3, 0, 3), (3, 1, 1)),
                             ((3, 1, 1), (3, 1, 2))):
            with self.subTest(saved=costs, candidate=other):
                report = solver.SearchReport()
                for plan, values in ((report.certified, costs), (report.best, other)):
                    plan.complete = plan.alive = plan.length = 1
                    plan.policy_commands, plan.policy_equips, plan.turns = values
                self.assertEqual(solver.finish_cost(solver.guard_decision(report)), (0, 0) + costs)

    def test_unconfirmed_and_inconsistent_finishes(self):
        report = solver.SearchReport()
        plan = report.best
        plan.complete = plan.alive = plan.turns = 1
        plan.length = 2
        for field in ("sampled_events", "reply_partial", "hits", "revived", "lost"):
            with self.subTest(field=field):
                setattr(plan, field, 1)
                self.assertFalse(solver.zero_item_finish(report))
                setattr(plan, field, 0)
        plan.split = plan.samples = 1
        plan.span = 2
        self.assertFalse(solver.zero_item_finish(report))
        plan.samples = 2
        self.assertTrue(solver.zero_item_finish(report))
        plan.before[1] = 1
        with self.assertRaises(solver.CudaUnavailable):
            solver.guard_decision(report)

    def test_same_name_stock_and_timing(self):
        p = solver.Plan()
        p.length = p.uses = 2
        p.potion = p.before[1] = solver.POTION.index("CoolUp")
        self.assertTrue(solver.valid_doses(p, ["CoolUp", "CoolUp"]))
        self.assertFalse(solver.valid_doses(p, ["CoolUp", "Shield"]))
        p.before[1] = 0
        p.uses = 1
        later = solver.Plan.from_buffer_copy(p)
        later.potion, later.before[1], later.delay = 0, p.potion, 1
        self.assertLess(solver.finish_order(later), solver.finish_order(p))
        later.length += 1
        self.assertGreater(solver.finish_order(later), solver.finish_order(p))

    def test_f9_only(self):
        row = basic()
        self.assertEqual(F9_DEPTH, solver.STANDARD_DEPTH)
        del row["autoDepth"]
        requests = [row] + [dict(row, autoDepth=n) for n in (True, 1, 2, 3, 4, 8, 10, 16, str(F9_DEPTH))]
        requests += [dict(basic(), autoMode=mode) for mode in ("fast", "normal")]
        requests.append(dict(basic(), autoplayBackend="cpu"))
        for request in requests:
            with self.subTest(depth=request.get("autoDepth"), mode=request.get("autoMode")):
                self.assertIn("ERROR CUDA paused: expected a standard F9 combat request", solver.answer(request))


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
        self.assertEqual(h["dangerTurnLimit"], 0)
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

    def test_finish_and_saved_shield(self):
        best, stats = auto(basic())
        self.assertEqual((best["commands"], best["loads"], best["turns"]), (1, 0, 1))
        self.assertEqual(stats["selection"]["reason"], "save")
        saved, stats = auto(case("SaveShield"))
        self.assertEqual((saved["uses"], saved["shieldBreaks"], saved["hpLost"]), (0, 1, 0))
        self.assertEqual(stats["stages"][1]["evaluated"], 0)

    def test_single_budget(self):
        for hits, shield, row in ((0, 0, basic()), (0, 1, exposed(True)), (1, 0, exposed(False))):
            with self.subTest(hits=hits, shield=shield):
                best, stats = auto(row)
                h = stats["hybrid"]
                self.assertEqual(h["hardware"]["maxUnits"], 1)
                self.assertEqual(h["suffixSeeds"], 0)
                self.assertLessEqual(h["unthinnedPaidTurns"], h["deepestPaidTurn"])
                self.assertEqual(best["zeroUseUnhurtWin"], "notFound" if hits else "found")
                self.assertEqual(best["firstHits"], hits)
                self.assertEqual(best["firstShieldBreaks"], shield)

    def test_no_item_to_save_shield_or_free_slot(self):
        row = exposed(True)
        row.update(potions=["MassIce", "Edamame", "MassCurse"], potionCount=3,
                   groundItems=[dict(name="Shield", cell=0)])
        best, _ = auto(row)
        self.assertEqual(best["zeroUseUnhurtWin"], "found", best)
        self.assertEqual((best["firstShieldBreaks"], best["uses"]), (1, 0))
        self.assertFalse(best["freedSlotForUpgrade"])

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
        self.assertEqual(stats["selection"]["reason"], "protectWindow")
        row["hero"]["shield"] = True
        row.update(potions=[], potionCount=0, seq=row["seq"] + 1)
        follow, _ = auto(row, reset=False)
        self.assertEqual((follow["line"][0], follow["firstHpLost"], follow["uses"]), ("MoveLeft", 0, 0))
        self.assertGreater(stats["routeAttempts"], 0)
        self.assertLessEqual(stats["routeAttempts"], stats["targetTotal"])
        self.assertEqual(stats["targetTotal"], device.route_unit)
        self.assertTrue(stats["hybrid"])

    def test_runtime_switch(self):
        row = basic()
        self.assertIn('"profile":"vanilla"', solver.answer(row))
        row.update(seq=2, runtime=dict(profile="modded", active=1, features=["elite"]))
        self.assertIn('"profile":"modded"', solver.answer(row))

    def test_advance_cooldown_and_live_guard(self):
        row = case("Delay")
        device = solver.get_search()
        device.history = solver.CombatHistory()
        data = solver.encode(solver.state_from_log(row))
        report = device.search(data, snapshot=row)
        p = solver.guard_decision(report, row)
        self.assertFalse(report.selection.immediate)
        self.assertEqual((report.baseline.alive, report.baseline.turns), (0, 2))
        self.assertEqual((solver.POTION[p.potion], p.uses, p.hits, p.turns), ("CoolUp", 1, 0, 2))
        self.assertEqual([m.kind for m in p.actions[:p.length]], [4, 5])
        self.assertTrue(solver.confirmed_unhurt(p))
        self.assertFalse(solver.item_allowed(report, p, dict(row)))
        for field in ("seq", "turn", "combatEpoch"):
            row[field] += 1
            self.assertFalse(solver.item_allowed(report, p, row))
            row[field] -= 1
        row["potions"][0] = "Shield"
        self.assertFalse(solver.item_allowed(report, p, row))
        row["potions"][0] = "CoolUp"
        p.uses = 0
        self.assertFalse(solver.item_allowed(report, p, row))
        p.uses = 1
        self.assertTrue(solver.item_allowed(report, p, row))
        device.history = solver.CombatHistory()
        self.assertFalse(solver.item_allowed(report, p, row))

    def test_known_risks_only(self):
        for name in ("mod", "incomplete", "UnknownEffect", "UnknownQueue", "Nobu_Unknown", "Shinobi_None_prev"):
            with self.subTest(name=name):
                response = solver.answer(case(name))
                self.assertTrue(response.startswith("ERROR CUDA paused:"), response[:150])
                self.assertFalse(any(s.startswith(("BEST ", "POTION ")) for s in response.splitlines()))

    def test_reroll_requires_a_fresh_board(self):
        row = case("control")
        row["potions"] = ["D6"]
        row["enemies"][0].update(traits=[], elite="None")
        solver.get_search().history = solver.CombatHistory()
        response = solver.answer(row)
        commands = [s for s in response.splitlines() if s.startswith(("POTION ", "BEST ", "ORDER ", "REPLACE "))]
        self.assertEqual(len(commands), 1, response[:200])
        self.assertTrue(commands[0].startswith("POTION D6 "))
        info = json.loads(next(s[9:] for s in response.splitlines() if s.startswith("ANALYSIS ")))
        d, stats = info["dice"], info["forecasts"]
        self.assertTrue(d["requiresObservation"] and d["used"])
        self.assertEqual((d["outcomes"], d["checked"], d["reserved"], d["paidHorizon"]), (2, 2, 2, 1))
        self.assertEqual(d["probabilities"], "unknown")
        self.assertEqual(stats["routes"]["dice_trials"], 2)
        self.assertLessEqual(sum(stats["routes"].values()), stats["targetTotal"])
        self.assertEqual(stats["routeAttempts"], sum(stats["routes"].values()))
        self.assertEqual(stats["selection"]["scope"], "observeAgain")
        self.assertFalse(info["depths"][str(F9_DEPTH)][0]["modeledUnhurtWin"])

    def test_baru_order(self):
        for base in ("volley", "bomb"):
            # The PDF mirrors the cells AND reverses the rows. Check each
            # symmetry separately, without an extra search for the row swap.
            for mirrored, toward in ((False, "MoveRight"), (True, "MoveLeft")):
                with self.subTest(base=base, mirrored=mirrored):
                    row = case(base + str(mirrored))
                    reordered = dict(row, enemies=row["enemies"][::-1])
                    self.assertEqual(bytes(solver.encode(solver.state_from_log(row))),
                                     bytes(solver.encode(solver.state_from_log(reordered))))
                    best, _ = auto(row)
                    self.assertTrue(best["modeledUnhurtWin"])
                    self.assertEqual((best["specialMoveSteps"], best["commands"]), ([1], 2))
                    self.assertEqual(best["line"], [toward + " (Swap)", "Attack Katana"])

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
                self.assertTrue(best["modeledUnhurtWin"])
                self.assertEqual(best["turns"], paid)

if __name__ == "__main__":
    unittest.main()
