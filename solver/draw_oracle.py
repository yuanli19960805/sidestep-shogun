"""Reference forecasts with explicit bounds for incomplete exploration."""
from collections import defaultdict
from dataclasses import dataclass
from fractions import Fraction as F
from math import lcm
from draw_model import Pool, _reduce

ZERO, ONE = F(0), F(1)


def _valid(pool, mask):
    if mask is None:
        return pool.candidate_mask
    if type(mask) is not int:
        raise TypeError("mask must be an integer")
    return pool.candidate_mask & mask


def _raw(pool):
    """Return the eligible choices and their weights."""
    w = pool.full_weights
    legal = tuple(0 if not pool.allow_repeat and i == pool.previous else x
                  for i, x in enumerate(w))
    total = sum(legal)
    if not total:
        return ()
    return tuple((i, F(x, total)) for i, x in enumerate(legal) if x)


def _accepted(pool, mask):
    """Compute the distribution of accepted choices."""
    out = [ZERO] * len(pool.names)
    valid_total = sum(w for j, w in enumerate(pool.full_weights) if mask >> j & 1)
    if not valid_total:
        return tuple(out)
    for j, pj in _raw(pool):
        if mask >> j & 1:
            out[j] += pj
        else:
            for i, w in enumerate(pool.full_weights):
                if mask >> i & 1:
                    out[i] += pj * F(w, valid_total)
    return tuple(out)


@dataclass(frozen=True)
class Leaf:
    path: tuple      # Includes rejected candidates.
    pool: Pool
    probability: F
    outcome: int     # Unresolved when negative.


@dataclass(frozen=True)
class Tree:
    accepted: tuple
    pending: tuple
    failures: F      # Exhausted retries.
    fallback: F      # Included in accepted outcomes.
    expanded: int

    @property
    def unresolved(self):
        return self.failures + sum((x.probability for x in self.pending), ZERO)

    @property
    def covered(self):
        return sum((x.probability for x in self.accepted), ZERO)


def raw_tree(pool, valid_mask=None, *, max_rejections=4, max_nodes=4096,
             validator_limit=None, audit_repeats=False):
    """Enumerate bounded paths and retain unresolved mass."""
    for k in (max_nodes, max_rejections):
        if type(k) is not int or k < 0:
            raise ValueError("invalid tree limit")
    if validator_limit is not None and (type(validator_limit) is not int or validator_limit < 1):
        raise ValueError("invalid validator limit")
    mask = _valid(pool, valid_mask)
    first = Leaf((), pool, ONE, -1)
    if not pool.exact or not mask and validator_limit is None:
        return Tree((), (first,), ZERO, ZERO, 0)
    accepted, pending = [], []
    layer = [first]
    failed, fallback = ZERO, ZERO
    expanded = 0
    for depth in range(max_rejections + 1):
        if not layer:
            break
        new_layer = []
        if len(layer) + expanded > max_nodes:
            layer.sort(key=lambda x: x.probability, reverse=True)
        for off, node in enumerate(layer):
            if expanded == max_nodes:
                pending.extend(layer[off:])
                break
            p, m = node.pool, node.probability
            expanded += 1
            if audit_repeats and not p.allow_repeat and p.previous >= 0:
                w = p.full_weights
                loss = m * F(w[p.previous], sum(w))**101
                failed += loss
                m -= loss
            if not m:
                continue
            raw = _raw(p)
            if not raw:
                pending.append(node)
                continue
            for j, chance in raw:
                state = p.advance(j)
                path = node.path + (j,)
                share = m * chance
                if mask >> j & 1:
                    accepted.append(Leaf(path, state, share, j))
                elif validator_limit is not None and len(path) >= validator_limit:
                    # Keep the last recorded state on fallback.
                    fallback += share
                    accepted.append(Leaf(path, state, share, 0))
                else:
                    new_layer.append(Leaf(path, state, share, -1))
        layer = new_layer
        if expanded >= max_nodes:
            break
    pending.extend(layer)
    return Tree(tuple(accepted), tuple(pending), failed, fallback, expanded)


@dataclass(frozen=True)
class Belief:
    # Each state carries a lower bound on its weight.
    states: tuple
    unresolved: F
    template: Pool

    def forecast(self, valid_mask=None, **limits):
        return forecast(self, valid_mask, **limits)


@dataclass(frozen=True)
class Forecast:
    probabilities: tuple       # Lower bounds when unknown_choice is positive.
    posteriors: tuple          # Indexed by observation.
    unresolved: F             # Includes unknown_choice.
    unknown_choice: F
    support: int
    expanded: int

    @property
    def masses(self):
        if self.unknown_choice:
            return (0,) * len(self.probabilities)
        factor = lcm(*(x.denominator for x in self.probabilities))
        return _reduce(tuple(int(x * factor) for x in self.probabilities))

    def bounds(self, index):
        low = self.probabilities[index]
        high = low + (self.unknown_choice if self.support >> index & 1 else ZERO)
        return low, high


def forecast(source, valid_mask=None, *, max_rejections=4, max_nodes=4096, max_states=4096):
    """Update the belief, preserving uncertainty from unexplored paths."""
    if type(max_states) is not int or max_states < 0:
        raise ValueError("invalid state limit")
    if type(max_nodes) is not int or max_nodes < 0:
        raise ValueError("invalid node limit")
    if isinstance(source, Pool):
        source = (Belief(((source, ONE),), ZERO, source) if source.exact
                  else Belief((), ONE, source))
    if not isinstance(source, Belief):
        raise TypeError("need a Pool or Belief")
    if source.unresolved < 0 or sum((m for _, m in source.states), source.unresolved) != ONE:
        raise ValueError("invalid belief mass")
    mask = _valid(source.template, valid_mask)
    n = len(source.template.names)
    outcomes = [ZERO] * n
    latent = [defaultdict(F) for _ in range(n)]
    unknown = source.unresolved
    count = 0
    for p, mass in source.states:
        if (p.names != source.template.names or p.field != source.template.field or
                p.allow_repeat != source.template.allow_repeat or mass < 0):
            raise ValueError("mixed selectors or negative mass")
        if not mass:
            continue
        law = _accepted(p, mask)
        if sum(law) != ONE:
            unknown += mass
            continue
        for j, pj in enumerate(law):
            outcomes[j] += mass * pj
        if count >= max_nodes:
            continue
        tree = raw_tree(p, mask, max_rejections=max_rejections, max_nodes=max_nodes-count)
        count += tree.expanded
        for leaf in tree.accepted:
            latent[leaf.outcome][leaf.pool] += mass * leaf.probability
    beliefs = []
    unresolved = ONE
    support = mask if unknown else 0
    for j, pj in enumerate(outcomes):
        if pj:
            support |= 1 << j
        if not (support >> j & 1):
            beliefs.append(None)
            continue
        # Cap each observation separately.
        selected = sorted(latent[j].items(), key=lambda pair: pair[1], reverse=True)[:max_states]
        represented = sum((m for _, m in selected), ZERO)
        if represented > pj:
            raise AssertionError("expanded mass exceeds marginal")
        unresolved -= represented
        # Use an upper bound on the denominator.
        den = pj + unknown
        beliefs.append(Belief(tuple((p, m/den) for p, m in selected),
                              ONE-represented/den, source.template))
    if sum(outcomes, unknown) != ONE or not ZERO <= unresolved <= ONE:
        raise AssertionError("nonconservative forecast")
    return Forecast(tuple(outcomes), tuple(beliefs), unresolved, unknown, support, count)


def shogun2(previous_pattern, source, **limits):
    """Return a fixed pattern or a forecast when available."""
    if type(previous_pattern) is not int or not 0 <= previous_pattern <= 5:
        return None, None
    if previous_pattern in (2, 4):
        return (4 if previous_pattern == 2 else 5), None
    mask = 7 if previous_pattern in (0, 5) else 7 ^ (1 << (previous_pattern-1))
    return None, forecast(source, mask, **limits)


def legal_mask(kind, *, group=0, enemies=1, center=False, corner=False,
               active_wave=False, target_cursed=False, queue=(), last=None,
               can_dash=True, previous_pattern=None, corrupt=False):
    """Compute the eligible slots for a random choice. Exclude the hero from enemies."""
    banned = 0
    if kind == "ShogunPhase1Boss" and center:
        banned = 1 << 5
    elif kind == "ShogunPhase2Boss":
        if previous_pattern in (None, 2, 4) or previous_pattern not in (0, 1, 3, 5):
            return 0
        return 7 if previous_pattern in (0,5) else 7 ^ (1 << (previous_pattern-1))
    elif kind == "DaisukeBoss" and corrupt and last == "Summon":
        banned = 16
    elif kind == "ReiBoss" and enemies >= 3:
        banned = 1
    elif kind == "IwaoBoss":
        banned = (4 if enemies > 1 else 0) | (16 if active_wave else 0)
    elif kind == "FumikoBoss":
        banned = (4 if target_cursed else 0) | (16 if active_wave else 0)
    elif kind == "NobunagaBoss":
        banned = (8 if enemies >= 3 else 0) | (32 if active_wave else 0)
    elif kind == "BaruBoss" and group == 1:
        banned = (1 if enemies+1 >= 5 else 0) | (4 if active_wave else 0)
    elif kind == "StatueBoss":
        banned = (1031 if queue else 0) | (256 if "CorruptedWaveL2R" in queue else 0)
    elif kind in ("TwinMainBoss", "TwinSideBoss"):
        banned = 8 if group and not last else (1 if not group and not can_dash else 0)
    elif kind == "IeyasuBoss":
        if enemies == 2:
            return 2
        banned = (2 if enemies >= 4 else 0) | (4 if center else 0)
    elif kind == "HideyoshiBoss":
        banned = ((2 if enemies > 2 else 0) | (32 if active_wave else 0)
                  | (81 if center else 0) | (64 if corner else 0)
                  | (128 if enemies == 1 or target_cursed else 0))
    return 4095 ^ banned
