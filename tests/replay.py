"""Local, paired F9 replay check. No upload and no connection to the game."""
from collections import Counter
from pathlib import Path
import argparse
import hashlib
import json
import subprocess
import sys
from unittest.mock import patch


def snapshots(stream, limit):
    """Accept a logged decision, not intermediate queue animations."""
    unique = {}
    state = None
    ready = False
    for line in stream:
        try:
            value = json.loads(line)
        except (ValueError, UnicodeError):
            state, ready = None, False
            continue
        if not isinstance(value, dict):
            continue
        if value.get("type") == "state":
            state, ready = value, False
        elif state and value.get("type") == "analysis":
            ready = value.get("basedOnStateSeq") == state.get("seq")
        elif state and ready and (value.get("event") in ("decision", "potion") or
                                 value.get("text", "").startswith("Potion: ")):
            if (state.get("hero") and state["hero"].get("hp", 0) > 0 and state.get("enemies") and
                    state.get("tiles") and value.get("basedOnStateSeq", state.get("seq")) == state.get("seq")):
                identity = {k: v for k, v in state.items() if k not in ("time", "seq", "turn")}
                digest = hashlib.sha256(json.dumps(identity, sort_keys=True).encode()).digest()
                unique.setdefault(digest, state)
            state, ready = None, False
    return [unique[k] for k in sorted(unique)[:limit]]


def check_budget(cb, engine, result):
    if hasattr(result, "selection") and result.attempts != (
            result.primary + result.siblings + result.review + result.extension + result.dice_trials):
        raise ValueError("Route counters do not balance")
    if result.repeated or not 0 < result.attempts <= result.budget:
        raise ValueError("Invalid main search budget or non-empty history")
    unit = getattr(engine, "route_unit", None)
    if unit is None:
        # Earlier reference builds have a single fixed capacity.
        if result.budget > cb.PLAN_CAPACITY:
            raise ValueError("Search exceeds reference capacity")
        return
    if hasattr(cb, "FOLLOW_ROUTE"):
        s, first = result.selection, result.extra
        if (s.stop or result.review or result.extension or result.budget != unit or unit > engine.slots
                or not 0 < first.first_attempts <= first.first_budget <= unit
                or first.first_attempts > result.attempts
                or s.zero_routes + s.mixed_routes + result.dice_trials != result.attempts):
            raise ValueError("Invalid fresh-search allocation")
        return
    # Older references export their own multipliers.
    normal = getattr(cb, "NORMAL_UNITS", 1)
    danger = getattr(cb, "DANGER_UNITS", 1)
    baseline = result.extra.first_budget
    if not ((normal, danger) in ((1, 1), (1, 3), (2, 8)) and 0 < unit <= engine.slots
            and result.budget in (unit, normal * unit, danger * unit)
            and baseline in (unit, normal * unit) and baseline <= result.budget
            and 0 < result.extra.first_attempts <= min(baseline, result.attempts)):
        raise ValueError("Invalid route allocation")


def recommend(cb, rows):
    engine = cb.get_search()
    initial_speed = getattr(engine, "_speed", None)
    original = engine.search
    plans = []

    def observe(*args, **options):
        result = original(*args, **options)
        plans.append(result)
        return result

    answers = []
    for row in rows:
        # Let each release select its own default F9 mode.
        engine.history = cb.CombatHistory()
        if initial_speed is not None:
            engine._speed = initial_speed
        plans.clear()
        request = dict(row, autoDepth=cb.STANDARD_DEPTH, autoplayBackend="cuda", sidestepUnqueue=1)
        request.pop("autoMode", None)
        with patch.object(engine, "search", observe):
            response = cb.answer(request)
        if response.startswith("ERROR") or len(plans) != 1:
            answers.append(None)
            continue
        result = plans[0]
        check_budget(cb, engine, result)
        plan = result.best
        zero = None
        if hasattr(cb, "confirmed_unhurt"):
            zero = cb.confirmed_unhurt(plan) and not plan.uses
            if zero and (plan.potion or plan.consumables() or "\nPOTION " in response):
                raise ValueError("Item dispatched on a zero-use win")
            if hasattr(cb, "zero_item_finish") and cb.zero_item_finish(result) and not zero:
                raise ValueError("Saved zero-use win was discarded")
        action = None
        if not plan.potion:
            m = plan.actions[0]
            action = [m.kind, m.a, m.b, m.c]
        answers.append(dict(action=action, dose=cb.POTION[plan.potion], zeroUseWin=zero,
                            covered=result.first_covered, available=result.first_available,
                            routes=result.attempts, budget=result.budget, distinct=result.count,
                            risk=result.risk.attempts,
                            extraTransitions=getattr(getattr(result, "extra", None), "attempts", 0)))
    return answers


def consequence(cb, row, action):
    """Resolve one committed paid command under the fixed reference rules."""
    if (not action or len(action) != 4 or not 0 <= action[0] <= 5 or
            any(i < -1 or i >= len(row["tiles"]) for i in action[1:]) or
            (action[0] in (4, 5) and action[1] < 0)):
        return None
    if action[0] == 4 and row["tiles"][action[1]].get("attack", {}).get("tileEffect") == "FreePlay":
        return None
    parsed = prepare_board(cb, row)
    if parsed is None:
        return None
    state, options = parsed
    board, event = cb.get_search().inspect(state, cb.MoveCode(*action), **options)
    if board.invalid or board.chance_count or board.unknown & ~1:
        return None
    if cb.MOVE[action[0]] == "Flip" and board.free_flip_used:
        return None
    return [int(board.units[0].hp <= 0), event.revived, getattr(event, "hits", 0), event.lost, event.shield_breaks]


def prepare_board(cb, row):
    state = cb.state_from_log(row)
    for enemy in state.enemies:
        for queued in enemy.queue:
            if queued.name in ("1701018", "SkyShot") and queued.target_cell is None:
                queued.target_cell = state.hero.cell
    options = dict(skills={s["name"]: s.get("level", 1) for s in row.get("skills", ()) if isinstance(s, dict)},
                   coins=row.get("coins", 0), free_flip_used=row["hero"].get("freeFlipUsed", True),
                   retaliation={e["cell"]: e["retaliation"] for e in row["enemies"] if e.get("retaliation")})
    if hasattr(cb, "mechanical_fixes_active"):
        options["mechanical_fixes"] = cb.mechanical_fixes_active(row)
    elif "mechanics" in ((row.get("runtime") or {}).get("features") or ()):
        return None  # An older referee cannot resolve this mod's rules.
    if hasattr(cb, "observed_sato_tile"):
        options["last_sato_tile"] = cb.observed_sato_tile(row, state)
    return state, options


def stock(cb, board):
    return [name for i, name in enumerate(cb.POTION) if i for _ in range(board.stock[i])]


def follow(cb, row, first, limit=48):
    """Replay the commitment, then solve each observed board afresh in the same simulator.

    No wire commands are issued. Stop at unobserved draws, including D6, instead of
    inventing a continuation. This mode deliberately discards prior route hints.
    """
    trace = []
    def finish(reason, score=None):
        return dict(stop=reason, steps=trace, score=score)

    if first is None or not hasattr(cb, "authorization_reason"):
        return finish("unavailable")
    cb.validate_snapshot(row)
    state, options = prepare_board(cb, row)
    data = cb.encode(state, **options)
    engine = cb.get_search()
    engine.history = cb.CombatHistory()
    seen = set()
    turns = doses = hits = lost = revivals = shields = loads = 0
    for step in range(limit):
        before = data.board
        key = hashlib.blake2s(bytes(data)).hexdigest()
        if key in seen:
            return finish("cycle")
        seen.add(key)
        if not step:
            dose, action = first["dose"], first["action"]
        else:
            # This is a new device input, never a suffix of the old forecast.
            result = engine.search(data)
            check_budget(cb, engine, result)
            p = result.best
            if (cb.authorization_reason(result, p) != result.selection.reason
                    or not cb.valid_doses(p, stock(cb, before))):
                return finish("invalidSelection")
            dose = cb.POTION[p.potion]
            m = p.actions[0]
            action = None if dose else [m.kind, m.a, m.b, m.c]
        if bool(dose) == bool(action):
            return finish("invalidCommitment")
        if dose:
            if dose not in stock(cb, before):
                return finish("missingItem")
            code = cb.POTION.index(dose)
            if code == cb.DICE or (data.duel.bonus & 4 and
                                    (before.living.consumed < 0 or before.living.consumed % 2)):
                return finish("observationRequired")
            move = cb.MoveCode(-1, -1, -1, -1)
            doses += 1
        else:
            if (len(action) != 4 or action[0] not in (0, 1, 2, 3, 4, 5, 8)
                    or any(i < -1 or i >= before.tiles_count for i in action[1:])
                    or action[0] in (4, 5, 8) and action[1] < 0):
                return finish("unsupportedAction")
            code, move = 0, cb.MoveCode(*action)
            queued = before.queue[:before.queued]
            if action[0] == 4:
                loads += 1
            if action[0] == 5:
                slots = [i for i in action[1:] if i >= 0]
                if len(set(slots)) != len(slots):
                    return finish("invalidOrder")
                loads += sum(i not in queued for i in slots)
        board, event = engine.inspect(data, move, potion=code)
        if board.invalid or board.consumptions != int(bool(dose)):
            return finish("invalidTransition")
        paid = not dose and not (move.kind == 8 or move.kind == 3 and board.free_flip_used
                                 or move.kind == 4 and before.tiles[move.a].free_play)
        turns += int(paid)
        revivals += event.revived
        hits += event.hits
        lost += event.lost
        shields += event.shield_breaks
        hero = board.units[0]
        trace.append(dict(snapshot=key, step=step + 1, turn=row["turn"] + turns, paidTurns=turns,
                          command=dose or cb.MOVE[move.kind], action=action, hp=hero.hp,
                          shield=bool(hero.shield), inventory=stock(cb, board),
                          hits=hits, hpLost=lost, revivals=revivals, shieldBreaks=shields))
        if (board.unknown or board.chance_count or board.sampled or board.uncertain_loot
                or board.lights_guessed or board.latent):
            return finish("observationRequired")
        if hero.hp <= 0 or board.won:
            score = [int(hero.hp <= 0), revivals, hits, lost, doses, shields, len(trace), loads, turns]
            return finish("death" if hero.hp <= 0 else "win", score)
        if board.wave_landed:
            return finish("waveBoundary")
        # Clear only per-forecast counters. Preserve actual charges, statuses,
        # attacked slots, free actions and the current inventory.
        for attr in ("collected", "picked_mask", "first_item", "first_cell", "acquired_value",
                     "opened_slot", "spent_value", "trade", "consumptions", "statue_space"):
            setattr(board, attr, 0)
        for unit in board.units[:board.count]:
            unit.moved = 0
        data.board = board
    return finish("commandLimit")


def compare_fights(a, b):
    if a is None or b is None:
        return "unresolved"
    if a[0] and b[0]:
        # Do not spend to move a loss further into the future.
        a, b = (a[4], -a[8]), (b[4], -b[8])
    elif not a[0] and not b[0] and a[1] == b[1] and any(a[2:4]) and any(b[2:4]):
        # Partial mitigation alone is not worth an additional item.
        a, b = (a[4], a), (b[4], b)
    return "better" if b < a else "worse" if b > a else "tie"


def adjudicate(cb, rows):
    results = []
    for row, left, right in rows:
        if left is None or right is None:
            results.append("unavailable")
        elif (left["dose"], left["action"]) == (right["dose"], right["action"]):
            results.append("same")
        elif left["dose"] or right["dose"]:
            # Compare two actual outcomes under one fixed continuation policy.
            try:
                a = follow(cb, row, left)
                b = follow(cb, row, right)
                results.append(compare_fights(a["score"], b["score"]))
            except (ValueError, KeyError, RuntimeError):
                results.append("unresolved")
        else:
            a = consequence(cb, row, left["action"])
            b = consequence(cb, row, right["action"])
            if a is None or b is None:
                results.append("unresolved")
            else:
                results.append("better" if b < a else "worse" if b > a else "tie")
    return results


def trace_cases(cb, rows):
    traces = []
    for row in rows:
        first, = recommend(cb, [row])
        traces.append(follow(cb, row, first))
    return traces


def trace_main(argv):
    parser = argparse.ArgumentParser(description="Trace synthetic cases one commitment at a time")
    parser.add_argument("runtime", type=Path)
    parser.add_argument("names", nargs="+")
    args = parser.parse_args(argv)
    cases = json.loads(Path(__file__).with_name("cases.json").read_bytes())
    if not set(args.names) <= cases.keys():
        parser.error("known cases: " + ", ".join(cases))
    traces = separate(args.runtime.resolve(), "trace", [cases[k] for k in args.names])
    print(json.dumps(dict(zip(args.names, traces)), indent=2))
    return int(any(t["score"] is None for t in traces))


def child(mode, directory):
    sys.path.insert(0, str(directory / "solver"))
    import cuda_backend as cb
    task = {"policy": recommend, "referee": adjudicate, "trace": trace_cases}[mode]
    print(json.dumps(task(cb, json.load(sys.stdin))))


def separate(directory, mode, rows):
    # Only use trusted runtimes. Each gets a separate CUDA context.
    executable = directory / "python" / "python.exe"
    p = subprocess.run([str(executable), "-I", "-B", "-X", "utf8", str(Path(__file__).resolve()),
                        "--child", mode, str(directory)], input=json.dumps(rows).encode(),
                       stdout=subprocess.PIPE, check=True)
    result = json.loads(p.stdout)
    if len(result) != len(rows):
        raise ValueError("Incomplete worker response")
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("log", type=Path)
    parser.add_argument("--limit", type=int, default=64)
    args = parser.parse_args()
    if args.limit <= 0:
        parser.error("limit must be positive")
    with args.log.open("rb") as stream:
        rows = snapshots(stream, args.limit)
    if not rows:
        parser.error("no combat decisions in this log")
    old, new = args.reference.resolve(), args.candidate.resolve()
    a = separate(old, "policy", rows)
    b = separate(new, "policy", rows)
    summary = separate(new, "referee", list(zip(rows, a, b)))
    print("盤面數", len(rows), "真實戰鬥場數未計算")
    for label, data in (("基準", a), ("候選", b)):
        totals = {k: sum(v[k] for v in data if v) for k in
                  ("covered", "available", "routes", "budget", "distinct", "risk", "extraTransitions")}
        known = [v["zeroUseWin"] for v in data if v and v["zeroUseWin"] is not None]
        totals["zeroUseWin"] = sum(known) if known else None
        print(label, totals)
    print("首步比較", dict(Counter(summary)))
    for row, verdict in zip(rows, summary):
        if verdict in ("worse", "unresolved", "unavailable"):
            print("需複查", row.get("seq"), verdict)
    missing = any(x is None or x["covered"] != x["available"] for x in a + b)
    if missing or "worse" in summary:
        return 1
    if "unresolved" in summary:
        return 2
    return 0


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "--child":
        child(sys.argv[2], Path(sys.argv[3]))
    elif sys.argv[1:2] == ["--trace"]:
        raise SystemExit(trace_main(sys.argv[2:]))
    else:
        raise SystemExit(main())
