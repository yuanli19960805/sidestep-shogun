"""Offline build and one headless engine run. All game data stays on this PC."""
import argparse
from contextlib import contextmanager
from collections import Counter
from statistics import median
import ctypes
from hashlib import sha256
import json
import os
import re
from pathlib import Path
import shutil
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "install"))
import detect
import sources
import setup

ASSEMBLY = Path(detect.DATA) / "Assembly-CSharp.dll"
PROFILE = Path(os.environ["USERPROFILE"]) / "AppData/LocalLow/Roboatino/ShogunShowdown"
SIGN = "sidestep-lab.flag"


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def original_state(game):
    return {p.name: digest(p) for p in [game / ASSEMBLY, *sorted(PROFILE.glob("*.dat"))]}


def copy_engine(game, lab, cache, ongoing):
    if lab.is_relative_to(game) or lab.is_relative_to(PROFILE.resolve()) or lab.exists():
        raise RuntimeError("Use a new folder outside the installation and player profile.")
    lab.mkdir(parents=True)
    (lab / SIGN).write_text("Private engine test. Never merge with game or publish this folder.\n", "utf8")
    profile = lab / "test-profile"
    profile.mkdir()
    for f in ["SaveData.dat", "Options.dat"] + (["RunSaveData.dat"] if ongoing else []):
        if (PROFILE / f).is_file():
            shutil.copyfile(PROFILE / f, profile / f)
    if ongoing and not (profile / "RunSaveData.dat").exists():
        raise RuntimeError("No current run to copy.")
    sources.unpack(cache, lab, True)
    for f in ("UnityPlayer.dll",):
        shutil.copyfile(game / f, lab / f)
    for folder in ["MonoBleedingEdge", "ShogunShowdown_Data"]:
        shutil.copytree(game / folder, lab / folder,
                        ignore=shutil.ignore_patterns("Assembly-CSharp.dll", "*.log", "*.bak", "Log.txt", "*.cache"))
    # Opt in only to the same mechanics fixes, never undo controls, other
    # game content, extra overlays or the mod manager's online updater.
    mods = lab / "Mods"
    mods.mkdir()
    config = lab / detect.DATA / "UnityModManager/Params.xml"
    if config.is_file():
        doc = ET.parse(config)
        for node in doc.getroot().findall("CheckUpdates"):
            node.text = "0"
        for entry in doc.getroot().findall("ModParams/Mod"):
            mid = entry.get("Id")
            if mid != "ShogunShowdownMechanicalFixes" or entry.get("Enabled") != "true":
                entry.set("Enabled", "false")
                continue
            (mods / mid).mkdir()
            for f in ("Info.json", "MechanicalFixes.dll"):
                shutil.copyfile(game / "Mods" / mid / f, mods / mid / f)
        doc.write(config, encoding="utf-8", xml_declaration=True)
    subprocess.run([str(detect.PS), "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
                    "-File", str(HERE / "Isolate.ps1"), "-Original", str(game), "-Lab", str(lab)],
                   check=True, timeout=90)
    if digest(lab / ASSEMBLY) == digest(game / ASSEMBLY):
        raise RuntimeError("No isolation found.")
    # Steam's standard local development launch context. Normal Steam
    # startup, client and ownership checks remain in the game executable.
    (lab / "steam_appid.txt").write_text(detect.STEAM_ID, "ascii")
    memo = {"originals": original_state(game), "isolated": digest(lab / ASSEMBLY), "continue": ongoing}
    (lab / "guard.json").write_text(json.dumps(memo), "utf8")
    print("Isolated test copy prepared", lab, flush=True)


def check(lab, game):
    if (lab == game or lab.is_relative_to(game) or not (lab / SIGN).is_file()
            or not (lab / "test-profile").is_dir() or (lab / "test-profile").is_symlink()):
        raise RuntimeError("No private workspace found.")
    memo = json.loads((lab / "guard.json").read_bytes())
    # The redirection strings baked into the isolated assembly are absolute.
    # A moved copy must never write to the old test profile.
    if str(lab / "test-profile").encode("utf-16-le") not in (lab / ASSEMBLY).read_bytes():
        raise RuntimeError("The private folder moved. Prepare a fresh test folder.")
    if (memo["isolated"] != digest(lab / ASSEMBLY) or memo["originals"] != original_state(game)
            or digest(lab / ASSEMBLY) == digest(game / ASSEMBLY)):
        raise RuntimeError("Test isolation or original profile changed. Create a fresh lab.")
    return memo


def build(game, lab, cache):
    check(lab, game)
    source = lab / "generated"
    sources.compose(cache, source)
    shutil.copyfile(HERE / "EngineRun.cs", source / "mod/EngineRun.cs")
    # The test cannot consume a real launch request or emit one.
    file = source / "mod/ContinuousPlay.cs"
    contents = file.read_text("utf-8")
    start, end = contents.index("    private static readonly string ControlDirectory"), contents.index("    private static readonly string StartRequest")
    contents = contents[:start] + '    private static readonly string ControlDirectory = BepInEx.Paths.GameRootPath;\n' + contents[end:]
    file.write_text(contents, "utf-8")
    logger = source / "mod/StateLogger.cs"
    original = logger.read_text("utf-8")
    modified = original.replace("        instance = this;", "        instance = this;\n        LabPrepare();", 1)
    modified = modified.replace("            RuntimeEnvironment.Refresh();",
                                "            LabTick();\n            if (labDone) return;\n            RuntimeEnvironment.Refresh();", 1)
    if modified.count("LabTick();") != 1:
        raise RuntimeError("Test driver must update once per frame.")
    logger.write_text(modified, "utf-8")
    setup.build_plugins(lab, source, lab, lab / sources.CORE)
    runtime = lab / sources.RUNTIME
    shutil.copytree(source / "solver", runtime / "solver", dirs_exist_ok=True)
    kernel = game / sources.RUNTIME / "solver"
    if (kernel / "cuda_search.cu").is_file() and digest(kernel / "cuda_search.cu") == digest(source / "solver/cuda_search.cu"):
        for binary in kernel.glob("cuda_search_sm*.cubin"):
            shutil.copyfile(binary, runtime / "solver" / binary.name)
    # Copy the launcher last. An incomplete isolation never becomes runnable.
    if not (lab / detect.GAME).exists():
        shutil.copyfile(game / detect.GAME, lab / detect.GAME)
    print("Built private test plugin. Installed files untouched.", flush=True)


@contextmanager
def unity_path(lab):
    # Unity 2021 Mono uses a legacy narrow string conversion for assembly
    # names on some Windows systems. Restrict the alias to the private copy.
    if str(lab).isascii():
        yield lab
        return
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    query = kernel.QueryDosDeviceW
    query.argtypes = [ctypes.c_wchar_p, ctypes.c_wchar_p, ctypes.c_uint]
    query.restype = ctypes.c_uint
    map_drive = kernel.DefineDosDeviceW
    map_drive.argtypes = [ctypes.c_uint, ctypes.c_wchar_p, ctypes.c_wchar_p]
    map_drive.restype = ctypes.c_int
    buf = ctypes.create_unicode_buffer(32768)
    drive = next((x + ":" for x in "ZYXWVUTSRQPONMLKJIHGFED" if
                  not query(x + ":", buf, len(buf)) and ctypes.get_last_error() == 2), None)
    raw = "\\??\\" + str(lab)
    if not drive or not map_drive(1 | 8, drive, raw):
        raise RuntimeError("No temporary ASCII drive alias available for the test copy.")
    try:
        alias = Path(drive + "\\")
        if not os.path.samefile(alias, lab) or not (alias / SIGN).exists():
            raise RuntimeError("Private test folder mismatch.")
        print("Temporary test path", alias, flush=True)
        yield alias
    finally:
        if not map_drive(1 | 2 | 4 | 8, drive, raw):
            raise RuntimeError("Could not release the temporary test alias " + drive)


def run_summary(lab, directory):
    track = (lab / sources.RUNTIME / "state.jsonl") if directory == lab else (directory / "state.jsonl")
    if not track.exists():
        return {}
    counts, items, attacks, clocks, versions = Counter(), Counter(), 0, [], set()
    replayed = prefixes = earlier = limit = peak = peak_idle = 0
    budget_errors = 0
    kernels, actors, route_units, item_reasons = set(), set(), set(), Counter()
    reviews = Counter()
    execution = {}
    camp = False
    # Record actions by the actual (fight, displayed turn), merging free
    # commands. Include enemy friendly fire separately from player attacks.
    turns = {}
    with track.open("rb") as stream:
        for raw in stream:
            if not raw.rstrip().endswith(b"}"):
                continue
            x = json.loads(raw)
            if x.get("type") == "state" and not x.get("inCamp") and x.get("hero"):
                hero = x["hero"]
                if hero.get("kind"):
                    actors.add(str(hero["kind"]))
            if x.get("type") == "event":
                tag = x.get("event")
                if tag == "combat_start":
                    camp = x.get("text") == "Combat begins (camp)"
                if camp:
                    camp = tag != "combat_end"
                    continue
                if tag == "hero_action" and not x.get("source", "").startswith("Evaluator CUDA"):
                    continue
                counts[tag] += 1
                key = (counts["combat_start"], x["turn"])
                if tag == "hero_action":
                    attack = x.get("action") == "Attack"
                    attacks += int(attack)
                    turns[key] = turns.get(key, 0) | 1 | (2 if attack else 0)
                if tag == "hit" and not (x.get("to") or "").startswith("HERO@") and (
                        x.get("shieldBefore") or x["hpBefore"] > x["hpAfter"]):
                    turns[key] = turns.get(key, 0) | 4 | (8 if (x.get("from") or "").startswith("HERO@") else 0)
                if tag == "death" and not (x.get("agent") or "").startswith("HERO@"):
                    turns[key] = turns.get(key, 0) | 4
                if tag == "potion_use":
                    items[x["potion"]] += 1
            if x.get("type") != "analysis":
                continue
            clocks.append(x["seconds"])
            versions.add(x["evaluatorVersion"])
            f = x["forecasts"]
            if x.get("kernel"):
                kernels.add(x["kernel"])
            unit = f["hybrid"]["routeLimit"]
            route_units.add(unit)
            total = sum(f["routes"].values())
            if not (0 < total == f["routeAttempts"] <= f["targetTotal"] == unit):
                budget_errors += 1
            if x.get("depths", {}).get("12") and x["depths"]["12"][0].get("potion"):
                item_reasons[f["selection"]["reason"]] += 1
            mode = f["selection"].get("execution", "search")
            execution.setdefault(mode, []).append(x["seconds"])
            p = f["selection"].get("progress", {})
            for name in ("survivalReview", "escapeReview"):
                v = p.get(name, {})
                reviews[name + "Checks"] += v.get("checks", 0)
                reviews[name + "Selected"] += int(v.get("selected", False))
            reviews["noItemChecks"] += p.get("survivalReview", {}).get("noItemChecks", 0)
            reviews["bossPrefixChecks"] += p.get("bossPrefixChecks", 0)
            reviews["bossPrefixSelected"] += int(bool(p.get("bossPrefixChecks") and
                                                       p.get("targetsBoss") and p.get("prefixOnly")))
            replayed += int(p.get("replay") == "verified")
            prefixes += int(p.get("prefixOnly", False))
            earlier += int(p.get("selectedEarlier", False))
            peak_idle = max(peak_idle, f["hybrid"]["idleTurns"])
            limit = max(limit, unit)
            peak = max(peak, total)
    streaks = {}
    for bit, label in ((2, "withoutAttack"), (4, "withoutEnemyDamageOrShield"),
                       (8, "withoutHeroHitOrShield")):
        previous = None
        span = longest = 0
        for (fight, turn), flags in sorted(turns.items()):
            if not flags & 1:
                continue
            if previous != (fight, turn - 1):
                span = 0
            span = 0 if flags & bit else span + 1
            if span > longest:
                longest = span
                streaks[label] = dict(turns=span, fight=fight, first=turn-span+1, last=turn)
            previous = fight, turn
        if not longest:
            streaks[label] = {"turns": 0}
    result = directory / "outcome.txt"
    end = result.read_text("utf-8-sig").strip() if result.exists() else "running"
    elapsed = re.search(r" rooms=(\d+) combats=(\d+) combatTurns=(\d+) seconds=([0-9.]+)$", end)
    summary = {}
    if elapsed:
        rooms, fights, turns = map(int, elapsed.groups()[:3])
        seconds = float(elapsed[4])
        summary.update(rooms=rooms, fights=fights, combatTurns=turns, seconds=seconds,
                       secondsPerTurn=round(seconds / turns, 3) if turns else None)
    game = directory / "engine-run.log"
    if game.exists():
        text = game.read_text("utf-8-sig")
        selected = re.search(r"Active day=(\d+) hero=(\w+) maxHP=(\d+) corruption=(\w+)", text)
        if selected:
            summary.update(activeDay=int(selected[1]), startingHero=selected[2], startingMaxHP=int(selected[3]),
                           corruptionEverywhere=selected[4] == "True")
        summary.update(weaponsReceived=re.findall(r"(?m)^[\d.]+ Received (\w+)$", text),
                       upgrades=text.count(" Upgrade confirmed "), payments=text.count(" Payment confirmed "),
                       visits=re.findall(r"(?m)^[\d.]+ Room \d+ (\w+) \w+ hp=", text))
    summary["execution"] = {name: {"decisions": len(times), "medianMs": round(1000*median(times), 2),
                                  "seconds": round(sum(times), 3)}
                            for name, times in sorted(execution.items())}
    return {"outcome": end, **summary, "longestStreak": streaks, "solveSeconds": round(sum(clocks), 3),
            "kernels": sorted(kernels), "observedHeroes": sorted(actors),
            "routeUnits": sorted(route_units), "budgetErrors": budget_errors,
            "localReviews": dict(reviews), "itemReasons": dict(item_reasons),
            "versions": sorted(versions), "decisions": len(clocks), "heroActions": counts["hero_action"],
            "attackActions": attacks, "potions": dict(items), "combatStarts": counts["combat_start"],
            "combatEnds": counts["combat_end"], "solverErrors": counts["solver_error"],
            "refusals": counts["step_refused"], "revalidated": replayed, "prefixes": prefixes,
            "earlyChoices": earlier, "peakIdle": peak_idle, "limit": limit, "peakRoutes": peak,
            "p95SolveMs": round(1000*sorted(clocks)[(95*len(clocks)-1)//100], 2) if clocks else None,
            "medianSolveMs": round(1000*median(clocks), 2) if clocks else None}


def run(game, lab, resume, stop_after_tile=False, sprint=False, day=None, hero=None):
    memo = check(lab, game)
    if resume:
        if not (lab / "test-profile/RunSaveData.dat").is_file():
            raise RuntimeError("The test copy has no run to resume.")
        memo["continue"] = True
    if digest(lab / detect.GAME) != digest(game / detect.GAME):
        raise RuntimeError("Unexpected Unity launcher.")
    if (lab / "stop-cuda.request").exists():
        raise RuntimeError("Stop request still pending.")
    if (lab / "engine-run.log").is_file():
        archive = lab / "history" / str(time.time_ns())
        archive.mkdir(parents=True)
        for f in ("boot.log", "outcome.txt", "engine-run.log", "player-test.log", "report.json",
                  "BepInEx/LogOutput.log", sources.RUNTIME + "/state.jsonl"):
            src = lab / f
            if src.is_file():
                src.rename(archive / src.name)
    with unity_path(lab) as alias:
        play_at(game, lab, memo, alias, stop_after_tile, sprint, day, hero)


def play_at(game, lab, memo, alias, stop_after_tile, sprint, day, hero):
    args = [str(alias / detect.GAME), "-batchmode", "-nographics", "-logFile",
            str(alias / "player-test.log"), "-sidestep-lab"]
    if hero is not None:
        args.extend(["-lab-hero", hero])
    if day is not None:
        args.extend(["-lab-day", str(day)])
    if memo["continue"]:
        args.append("-lab-continue")
    if stop_after_tile:
        args.append("-lab-check-tile")
    if sprint:
        args.append("-lab-sprint")
    started = time.monotonic()
    startup = subprocess.STARTUPINFO()
    startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    startup.wShowWindow = subprocess.SW_HIDE
    proc = subprocess.Popen(args, startupinfo=startup, cwd=alias)
    print("Unity test PID", proc.pid, flush=True)
    try:
        for _ in range(45):
            if proc.poll() is not None:
                break
            marker = lab / "engine-run.log"
            if marker.exists() and marker.stat().st_mtime > time.time() - (time.monotonic() - started) - 1:
                break
            time.sleep(1)
        else:
            raise subprocess.TimeoutExpired(args, 45)
        while proc.poll() is None:
            trace = lab / "player-test.log"
            if time.monotonic() - started >= 3600 or (trace.is_file() and trace.stat().st_size > 12500000):
                raise subprocess.TimeoutExpired(args, 3600)
            time.sleep(1)
        code = proc.returncode
    except (subprocess.TimeoutExpired, KeyboardInterrupt):
        (lab / "stop-cuda.request").touch()
        try:
            proc.wait(timeout=4)
        except subprocess.TimeoutExpired:
            proc.terminate()
            proc.wait(timeout=15)
        marker = lab / "stop-cuda.request"
        if marker.exists():
            marker.rename(lab / ("timeout-" + str(time.time_ns()) + ".txt"))
        raise
    finally:
        check(lab, game)
        print("Verified original assembly and save files unchanged.", flush=True)
    print("Unity exit", code, "elapsed", round(time.monotonic() - started, 2), "s", flush=True)
    marker = lab / "outcome.txt"
    if code or not marker.exists() or marker.stat().st_mtime < time.time() - (time.monotonic() - started) - 2:
        raise RuntimeError("No new result. Inspect player-test.log.")
    outcome = marker.read_text("utf-8-sig").strip()
    stop_file = lab / "stop-cuda.request"
    if outcome.startswith("STOP requested") and stop_file.is_file():
        stop_file.rename(lab / ("stopped-" + str(time.time_ns()) + ".txt"))
    report = run_summary(lab, lab)
    (lab / "report.json").write_text(json.dumps(report, indent=2) + "\n", "utf8")
    print(json.dumps(report, ensure_ascii=True))
    if stop_after_tile and outcome.startswith("TILE "):
        return
    if not outcome.startswith(("WIN ", "LOSS ")):
        if outcome.startswith("STOP "):
            raise SystemExit("Engine test paused. See outcome.txt and engine-run.log in the test folder.")
        raise RuntimeError("Test stopped before an engine-reported outcome.")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("action", choices=("prepare", "build", "play", "all"))
    p.add_argument("--dir", required=True, type=Path)
    p.add_argument("--cache", type=Path, default=Path(os.environ["LOCALAPPDATA"]) / "SidestepShogun/cache")
    p.add_argument("--stop-after-tile", action="store_true", help="short check of an actual inventory addition")
    p.add_argument("--sprint", action="store_true", help="remove the test runner frame cap throughout the isolated run")
    p.add_argument("--hero", choices=("Wanderer", "Ronin", "Shadow", "Jujitsuka", "ChainMaster"),
                   help="select a hero in the isolated camp, or verify the hero of a resumed save")
    p.add_argument("--day", type=int, choices=range(1, 8),
                   help="set the day for a new test run, or verify the day of a resumed save")
    p.add_argument("--game", type=Path)
    p.add_argument("--copy-run", action="store_true")
    p.add_argument("--resume", action="store_true", help="resume only the existing test copy's save")
    opts = p.parse_args()
    game = detect.game_dir(opts.game).resolve()
    detect.check_platform(game)
    detect.require_closed(game)
    lab = opts.dir.resolve()
    cache = sources.Cache(opts.cache.resolve(), True)
    if opts.action in ("prepare", "all"):
        copy_engine(game, lab, cache, opts.copy_run)
    if opts.action in ("build", "all"):
        build(game, lab, cache)
    if opts.action in ("play", "all"):
        run(game, lab, opts.resume, opts.stop_after_tile, opts.sprint, opts.day, opts.hero)


if __name__ == "__main__":
    main()
