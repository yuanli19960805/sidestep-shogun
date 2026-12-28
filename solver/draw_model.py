"""Decode exact weights for the GPU, preserving slots for unknown draw pools."""
from dataclasses import dataclass
from math import gcd, isclose, isfinite, log2
from struct import pack

F32_MAX = (2**24 - 1) * 2**104


@dataclass(frozen=True)
class Pool:
    field: str
    names: tuple
    previous: int
    allow_repeat: bool
    candidate_mask: int
    base: tuple
    exponents: tuple


def _reduce(weights):
    div = gcd(*weights) or 1
    return tuple(w // div for w in weights)


@dataclass(frozen=True)
class _Spec:
    field: str
    names: tuple
    normal: tuple
    corrupt: tuple
    repeat: bool


def _spec(names, normal, corrupt=None, *, repeat=False, field="attacksGen"):
    return _Spec(field, tuple(names.split()), normal, corrupt or normal, repeat)


_TWINS = (
    _spec("ShadowDash Dash", (100,100), repeat=True, field="flankAttackGen"),
    _spec("Spear Swirl Tetsubo MeteorHammer", (100,100,100,0), (100,100,100,50),
          repeat=True, field="frontalAttackGen"),
)

_SPECS = {
    "DaisukeBoss": (_spec("Summon Katana Tetsubo Swirl Charge",
                           (100,75,0,75,100), (100,0,75,75,100)),),
    "ShogunPhase2Boss": (_spec("dashAttack dashBackAndMirror corruptedBarrage",
                               (100,100,100), repeat=True, field="patternGen"),),
    "ShogunPhase1Boss": (_spec("Katana Spear Swirl Charge DragonPunch Mirror",
                               (100,)*6, repeat=True),),
    "ShogunSummoner": (_spec("Summon ShieldAllied", (100,100), repeat=True),),
    "BaruBoss": (
        _spec("Swirl Spear", (100,0), (100,100), repeat=True, field="offensiveAttacksGen"),
        _spec("Summon Volley CorruptedWaveL2R", (200,100,0), (200,100,100),
              field="barricatedAttacksGen"),
    ),
    "TwinMainBoss": _TWINS,
    "TwinSideBoss": _TWINS,
    "FumikoBoss": (_spec("Spear Swirl Curse BlazingSuisei CorruptedWaveL2R",
                          (100,100,10,0,0), (100,100,10,100,100), repeat=True),),
    "IwaoBoss": (_spec("Spear EarthImpale Summon Dash CorruptedWaveL2R",
                        (100,100,25,0,0), (100,100,25,25,100)),),
    "ReiBoss": (_spec("BackCharge Charge DragonPunch", (100,75,75)),),
    "HideyoshiBoss": (_spec("centralCellDamage summon backChargeMirrorSpear bombAndGoAway "
                            "swirlMirrorSwirl corruptedWave doubleMeteorHammer curse",
                            (100,150,100,100,100,0,0,0), (100,200,100,100,100,200,100,100),
                            field="patternGen"),),
    "IeyasuBoss": (_spec("BladeOfPatience Summon Origin Nagiboku",
                          (100,100,1,0), (100,100,1,30), field="patternGen"),),
    "StatueBoss": (_spec("Arrow Shuriken GrapplingHook Katana Spear ShadowKama EarthImpale "
                         "Tetsubo CorruptedWaveL2R BlazingSuisei Kunai DragonPunch",
                         (100,)*8+(0,0,0,0), (100,)*8+(200,50,50,100), repeat=True),),
    "NobunagaBoss": (_spec("Spear Tetsubo Swirl Summon ShadowDash CorruptedWaveL2R TwinTessen Curse",
                           (100,100,100,50,1,0,0,0), (100,100,100,100,1,200,100,1)),),
    "GenericBoss": (_spec("Summon Katana Swirl Charge", (100,)*4),),
    "CorruptedSoulBoss": (_spec("Ashigaru TwinTachi Strider YariMaster Guardian Archer Charger "
                                "Sniper Grappler ShadowDasher Kabukai",
                                (100,100,100,100,50,30,30,20,10,10,10), field="enemyToSummonGen"),),
}


def _mask(weights):
    return sum(1 << i for i, weight in enumerate(weights) if weight > 0)


def _decode(spec, raw, corrupted, cap):
    n = len(spec.names)
    variants = ((spec.corrupt,) if corrupted is True else (spec.normal,) if corrupted is False
                else (spec.normal, spec.corrupt))
    if not isinstance(raw, dict) or raw.get("allowRepeat") is not spec.repeat:
        return None
    prev, names, values = raw.get("previous"), raw.get("choices"), raw.get("weights")
    if (type(prev) is not int or not -1 <= prev < n
            or not isinstance(names, (list, tuple)) or tuple(names) != spec.names
            or not isinstance(values, (list, tuple)) or len(values) != n
            or any(type(w) not in (int, float) or not 0 <= w <= F32_MAX * 1.000001
                   or not isfinite(w) for w in values)):
        return None
    support = _mask(values)
    base = next((v for v in variants if _mask(v) == support), None)
    if not base or (prev >= 0 and not base[prev]):
        return None
    # Validate optional metadata as a pair.
    if "base" in raw or "factor" in raw:
        observed, factor = raw.get("base"), raw.get("factor")
        if (type(factor) not in (int, float) or factor != 2
                or not isinstance(observed, (list, tuple)) or len(observed) != n
                or any(type(v) not in (int, float) or not 0 <= v <= 3
                       or pack("<f", v) != pack("<f", b / 100)
                       for v, b in zip(observed, base))):
            return None
    # Recover exponents before rounding large weights.
    ages = []
    for b, w in zip(base, values):
        if not b:
            ages.append(0)
            continue
        if w < 0.009:
            return None
        age = round(log2(w * 100 / b))
        if age < 0 or not isclose(w, (b << age) / 100, rel_tol=1e-6):
            return None
        ages.append(age)
    if sum(b << age for b, age in zip(base, ages)) > 100 * F32_MAX:
        return None
    if prev < 0:
        if any(ages):
            return None
    elif ages[prev] or any(b and i != prev and ages[i] == 0 for i, b in enumerate(base)):
        return None
    if cap is not None and max(ages) > cap:
        return None
    return Pool(spec.field, spec.names, prev, spec.repeat, support, _reduce(base), tuple(ages))


def pools_for(enemy, *, max_exponent=None):
    """Decode the snapshot without clipping exponents."""
    if max_exponent is not None and (type(max_exponent) is not int or max_exponent < 0):
        raise ValueError("invalid exponent limit")
    if not isinstance(enemy, dict) or not isinstance(enemy.get("kind"), str):
        return ()
    kind = enemy["kind"]
    memory = enemy.get("memory")
    memory = memory if isinstance(memory, dict) else {}
    draws = memory.get("drawPools")
    draws = draws if isinstance(draws, dict) else {}
    corrupt = memory.get("corrupted")
    if corrupt is not None and type(corrupt) is not bool:
        corrupt, draws = None, {}
    if corrupt is None and kind in ("DaisukeBoss", "IwaoBoss") and isinstance(enemy.get("traits"), list):
        corrupt = bool(enemy["traits"])
    return tuple(_decode(spec, draws.get(spec.field), corrupt, max_exponent)
                 for spec in _SPECS.get(kind, ()))
