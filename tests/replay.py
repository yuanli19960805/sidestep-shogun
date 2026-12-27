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
    if result.repeated or not 0 < result.attempts <= result.budget:
        raise ValueError("Invalid main search budget or non-empty history")
    unit = getattr(engine, "route_unit", None)
    if unit is None:
        # Earlier reference builds have a single fixed capacity.
        if result.budget > cb.PLAN_CAPACITY:
            raise ValueError("Search exceeds reference capacity")
        return
    # Older references export their own multipliers. Current builds use one unit.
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
    board, event = cb.get_search().inspect(state, cb.MoveCode(*action), **options)
    if board.invalid or board.chance_count or board.unknown & ~1:
        return None
    if cb.MOVE[action[0]] == "Flip" and board.free_flip_used:
        return None
    return [int(board.units[0].hp <= 0), event.revived, getattr(event, "hits", 0), event.lost, event.shield_breaks]


def adjudicate(cb, rows):
    results = []
    for row, left, right in rows:
        if left is None or right is None:
            results.append("unavailable")
        elif (left["dose"], left["action"]) == (right["dose"], right["action"]):
            results.append("same")
        elif left["dose"] or right["dose"]:
            # A potion requires a fresh decision before the next command.
            results.append("reviewPotion")
        else:
            a = consequence(cb, row, left["action"])
            b = consequence(cb, row, right["action"])
            if a is None or b is None:
                results.append("unresolved")
            else:
                results.append("better" if b < a else "worse" if b > a else "tie")
    return results


def child(mode, directory):
    sys.path.insert(0, str(directory / "solver"))
    import cuda_backend as cb
    task = {"policy": recommend, "referee": adjudicate}[mode]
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
    summary = separate(old, "referee", list(zip(rows, a, b)))
    print("盤面數", len(rows), "真實戰鬥場數未計算")
    for label, data in (("基準", a), ("候選", b)):
        totals = {k: sum(v[k] for v in data if v) for k in
                  ("covered", "available", "routes", "budget", "distinct", "risk", "extraTransitions")}
        known = [v["zeroUseWin"] for v in data if v and v["zeroUseWin"] is not None]
        totals["zeroUseWin"] = sum(known) if known else None
        print(label, totals)
    print("首步比較", dict(Counter(summary)))
    for row, verdict in zip(rows, summary):
        if verdict in ("worse", "reviewPotion", "unresolved", "unavailable"):
            print("需複查", row.get("seq"), verdict)
    missing = any(x is None or x["covered"] != x["available"] for x in a + b)
    if missing or "worse" in summary:
        return 1
    if set(summary) & {"reviewPotion", "unresolved"}:
        return 2
    return 0


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "--child":
        child(sys.argv[2], Path(sys.argv[3]))
    else:
        raise SystemExit(main())
