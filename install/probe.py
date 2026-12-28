"""Exercise the real compiled kernel on synthetic boards. Never open a game or user log."""
import json
from pathlib import Path
import sys

F9_DEPTH = 12  # Request and reply slot. The primary search uses 12 paid turns.
CUDA_VERSION = "CUDA 10.1.2"


def basic():
    tile = dict(name="Katana", value=2, baseValue=2, cooldown=2, range=[1],
                effect="None", tileEffect="None", closestTargetOnly=True, directional=True)
    hero = dict(kind="Ronin", cell=1, facing="Right", hp=7, maxHp=7, action="Wait",
                queue=[tile], shield=False, special=dict(name="PushSpecialMove", cooldown=3, charge=0))
    foe = dict(kind="Ashigaru", cell=2, facing="Left", hp=1, maxHp=1, shield=False,
               action="Wait", queue=[], traits=[], elite="None", memory={})
    return dict(seq=1, turn=1, room="WaveRoom", autoDepth=F9_DEPTH, sidestepUnqueue=1, cells=5, inCamp=False, coins=0,
                hero=hero, enemies=[foe], wave=dict(number=1, total=1, isLast=True, turnsUntilNext=0),
                tiles=[dict(attack=tile, where="AttackQueue", turnsBeforeCharged=0, charged=True)],
                skills=[], potions=[], potionSlots=3, potionCount=0, groundItems=[], traps=[], hazards=[],
                runtime=dict(profile="vanilla", active=0, other=0, incomplete=False, features=[]))


def validate(answer, kernel, capacity):
    lines = answer.splitlines()
    if (not lines or lines[0] != "VERSION " + CUDA_VERSION or
            not any(s.startswith(f"BEST {F9_DEPTH} Attack ") for s in lines)):
        raise RuntimeError("GPU 試算版本或動作不符。" + answer[:180])
    meta = json.loads(next((s[9:] for s in lines if s.startswith("ANALYSIS ")), "null"))
    if (not meta or meta["backend"] != "cuda" or meta["evaluatorVersion"] != CUDA_VERSION or
            meta["searchDepth"] != F9_DEPTH or not meta["depths"].get(str(F9_DEPTH)) or
            meta["runtime"]["profile"] != "vanilla" or meta["kernel"] != kernel):
        raise RuntimeError("試算回報的運算核心、環境或深度不符。")
    stats = meta["forecasts"]
    if (not isinstance(stats.get("hybrid"), dict) or not stats["hybrid"] or
            not 0 < stats["routeAttempts"] <= stats["targetTotal"] == capacity):
        raise RuntimeError("主搜尋的試算結果與顯卡路線上限不符。")
    plan = meta["depths"][str(F9_DEPTH)][0]
    ledger = stats.get("routes") or {}
    if (not stats["hybrid"].get("hardware", {}).get("maxUnits") == 1 or
            set(ledger) != {"primary", "siblings", "review", "extension", "dice_trials"} or
            any(type(v) is not int or v < 0 for v in ledger.values()) or
            sum(ledger.values()) != stats["routeAttempts"] or
            (stats.get("selection") or {}).get("reason") != "save"):
        raise RuntimeError("GPU 搜尋的預算或選擇理由不符。")
    if (plan.get("zeroUseUnhurtWin") != "found" or plan.get("modeledUnhurtWin") is not True or
            (plan.get("turns"), plan.get("uses"), plan.get("hits"), plan.get("hpLost")) != (1, 0, 0, 0)
            or plan.get("potion") or any(line.startswith("POTION ") for line in lines)):
        raise RuntimeError("未能驗證範例盤面的一回合零消耗無傷解，已停止安裝。")
    return meta


def main(runtime):
    sys.path.insert(0, str(runtime / "solver"))
    import cuda_backend as backend
    _, device = backend.detect_device()
    ordinal, _, name, sm, memory, target = device
    print(f"GPU {ordinal}  {name}  {memory // 1048576} MiB  sm_{sm} → sm_{target}", flush=True)
    print("正在準備 GPU 核心，第一次編譯會較久。", flush=True)
    search = backend.get_search()
    print(f"{search.sm_count} SM，每次決策的主搜尋上限為 {search.route_unit:,} 條路線。", flush=True)
    meta = validate(backend.answer(basic()), search.kernel_id, search.route_unit)
    bad = basic()
    bad["tiles"][0]["attack"]["name"] = "UnknownTestTile"
    if not backend.answer(bad).startswith("ERROR "):
        raise RuntimeError("無法辨認的武器沒有暫停。")
    print(f"{backend.VERSION}，{meta['submission']}。GPU 已驗證一回合無傷解與未知武器暫停功能。", flush=True)


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve())
