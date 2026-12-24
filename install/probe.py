"""Exercise the real compiled kernel on synthetic boards. Never open a game or user log."""
import json
from pathlib import Path
import sys


def basic():
    tile = dict(name="Katana", value=2, baseValue=2, cooldown=2, range=[1],
                effect="None", tileEffect="None", closestTargetOnly=True, directional=True)
    hero = dict(kind="Ronin", cell=1, facing="Right", hp=7, maxHp=7, action="Wait",
                queue=[tile], shield=False, special=dict(name="PushSpecialMove", cooldown=3, charge=0))
    foe = dict(kind="Ashigaru", cell=2, facing="Left", hp=1, maxHp=1, shield=False,
               action="Wait", queue=[], traits=[], elite="None", memory={})
    return dict(seq=1, turn=1, room="WaveRoom", autoDepth=10, cells=5, inCamp=False, coins=0,
                hero=hero, enemies=[foe], wave=dict(number=1, total=1, isLast=True, turnsUntilNext=0),
                tiles=[dict(attack=tile, where="AttackQueue", turnsBeforeCharged=0, charged=True)],
                skills=[], potions=[], potionSlots=3, potionCount=0, groundItems=[], traps=[], hazards=[],
                runtime=dict(profile="vanilla", active=0, other=0, incomplete=False, features=[]))


def main(runtime):
    sys.path.insert(0, str(runtime / "solver"))
    import cuda_backend as backend
    _, device = backend.detect_device()
    ordinal, _, name, sm, memory, target = device
    print(f"GPU {ordinal}  {name}  {memory // 1048576} MiB  sm_{sm} → sm_{target}", flush=True)
    source = (runtime / "solver/cuda_search.cu").read_bytes()
    image = backend.kernel_image(target, source)
    if not image.exists():
        print("正在本機編譯 GPU 核心，第一次會較久。", flush=True)
        image.write_bytes(backend.compile_image(target, source).raw)
    answer = backend.answer(basic())
    if "\nBEST 10 Attack " not in answer:
        raise RuntimeError("GPU 實際試算未通過。" + answer.splitlines()[0][:300])
    meta = json.loads(next(x[9:] for x in answer.splitlines() if x.startswith("ANALYSIS ")))
    if (meta["backend"] != "cuda" or meta["searchDepth"] != 10 or
            meta["runtime"]["profile"] != "vanilla" or meta["kernel"] != image.stem):
        raise RuntimeError("試算回報的運算核心或深度不符。")
    bad = basic()
    bad["tiles"][0]["attack"]["name"] = "UnknownTestTile"
    if not backend.answer(bad).startswith("ERROR "):
        raise RuntimeError("無法辨認的武器沒有暫停。")
    print(f"{backend.VERSION}，{meta['submission']}。實際 GPU 試算與未知武器暫停測試通過。", flush=True)


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve())
