"""Decode draw pools while distinguishing exact weights from packed estimates."""
from dataclasses import dataclass
from math import gcd, isclose, isfinite, log2
from struct import pack

MAX_MASS = 30_000
F32_MAX = (2**24 - 1) * 2**104


@dataclass(frozen=True)
class Pool:
    field: str
    names: tuple
    weights: tuple
    previous: int
    allow_repeat: bool
    known: bool
    candidate_mask: int
    base: tuple = ()
    exponents: tuple = ()
    max_exponent: int | None = None

    @property
    def exact(self):
        return bool(self.base) and len(self.base) == len(self.exponents) == len(self.names)

    @property
    def packable(self):
        return self.exact and (self.max_exponent is None or max(self.exponents) <= self.max_exponent)

    @property
    def full_weights(self):
        """Return weights without transport rounding."""
        if not self.exact:
            return (0,) * len(self.names)
        return tuple(b << age for b, age in zip(self.base, self.exponents))

    def advance(self, index):
        """Advance one eligible draw, including a rejected candidate."""
        if not self.exact:
            raise ValueError("selector memory unavailable")
        if (type(index) is not int or not 0 <= index < len(self.names)
                or not self.base[index] or not self.allow_repeat and self.previous == index):
            raise ValueError("ineligible raw choice")
        ages = tuple(age + 1 if b and j != index else 0
                     for j, (b, age) in enumerate(zip(self.base, self.exponents)))
        return _make(self.field, self.names, index, self.allow_repeat, self.base, ages, self.max_exponent)

    @property
    def masses(self):
        return self.after_mask(self.candidate_mask)

    def after_mask(self, valid):
        """Return relative weights for the next accepted choice."""
        weights = self.full_weights if self.exact else self.weights
        good = tuple(w if valid >> i & 1 else 0 for i, w in enumerate(weights))
        if not self.allow_repeat and self.previous >= 0 and good[self.previous]:
            total = sum(good)
            rejected = sum(weights) - total
            good = tuple(w * (rejected + (total if i != self.previous else 0))
                         for i, w in enumerate(good))
        return _reduce(good)

    def forecast(self, valid_mask=None, **limits):
        """Build a reference forecast on demand."""
        from draw_oracle import forecast
        return forecast(self, valid_mask, **limits)


def _make(field, names, previous, repeat, base, ages, cap):
    weights = _reduce(tuple(b << e for b, e in zip(base, ages)))
    total = sum(weights)
    known = total <= MAX_MASS
    support = _mask(base)
    if not known:
        budget = MAX_MASS - support.bit_count()
        weights = tuple(1 + w * budget // total if w else 0 for w in weights)
    return Pool(field, names, weights, previous, repeat, known, support, base, ages, cap)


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
    unknown = Pool(spec.field, spec.names, (0,) * n, -1, spec.repeat, False,
                   _mask(variants[0]) | _mask(variants[-1]), max_exponent=cap)
    if not isinstance(raw, dict) or raw.get("allowRepeat") is not spec.repeat:
        return unknown
    prev, names, values = raw.get("previous"), raw.get("choices"), raw.get("weights")
    if (type(prev) is not int or not -1 <= prev < n
            or not isinstance(names, (list, tuple)) or tuple(names) != spec.names
            or not isinstance(values, (list, tuple)) or len(values) != n
            or any(type(w) not in (int, float) or not 0 <= w <= F32_MAX * 1.000001
                   or not isfinite(w) for w in values)):
        return unknown
    support = _mask(values)
    base = next((v for v in variants if _mask(v) == support), None)
    if not base or (prev >= 0 and not base[prev]):
        return unknown
    # Validate optional metadata as a pair.
    if "base" in raw or "factor" in raw:
        observed, factor = raw.get("base"), raw.get("factor")
        if (type(factor) not in (int, float) or factor != 2
                or not isinstance(observed, (list, tuple)) or len(observed) != n
                or any(type(v) not in (int, float) or not 0 <= v <= 3
                       or pack("<f", v) != pack("<f", b / 100)
                       for v, b in zip(observed, base))):
            return unknown
    # Recover exponents before rounding large weights.
    ages = []
    for b, w in zip(base, values):
        if not b:
            ages.append(0)
            continue
        if w < 0.009:
            return unknown
        age = round(log2(w * 100 / b))
        if age < 0 or not isclose(w, (b << age) / 100, rel_tol=1e-6):
            return unknown
        ages.append(age)
    if sum(b << age for b, age in zip(base, ages)) > 100 * F32_MAX:
        return unknown
    if prev < 0:
        if any(ages):
            return unknown
    elif ages[prev] or any(b and i != prev and ages[i] == 0 for i, b in enumerate(base)):
        return unknown
    return _make(spec.field, spec.names, prev, spec.repeat, _reduce(base), tuple(ages), cap)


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
