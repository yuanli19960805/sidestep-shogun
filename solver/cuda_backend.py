"""CUDA search inputs, execution, and result validation."""
import ctypes as C
import functools
from draw_model import pools_for
from encounter_inputs import Living, Duel, encode_encounter
import hashlib
import json
import os
import time
from pathlib import Path
from typing import NamedTuple

from enemy_ai import TILES as ENEMY_TILES, make_attack
from rules import Attack, RETIRED_ENEMY, state_from_log as _read_state, unmodeled_content


class CudaUnavailable(RuntimeError):
    pass


class UnsupportedBoard(ValueError):
    pass


DEPTH, CELLS, UNITS, TILES, RANGE, ARENA_EFFECTS, STACK = 24, 12, 13, 10, 24, 16, 3
MAIN_LIMIT = 16
STANDARD_DEPTH = 12
BLOCK_THREADS = 64
DEFAULT_SLOTS = 4096   # Also used by the rescue frontier.
MAX_SLOTS = 67108864
MIRROR_NODES = 24_576
MIRROR_EDGES = 147_456
MIRROR_ARCS = 1_572_864
ACTION_CAP = 2 * DEPTH
VERSION = "CUDA 10.1.1"
try:
    from sidestep_worker import report_progress
except ImportError:
    def report_progress():
        pass
MAX_FIRST = 4 + TILES * (STACK + 1) + TILES * (TILES - 1) ** 2
POTION_ARMS = 9
DICE_OUTCOME_LIMIT = 1024
I, P, D, N = C.c_int32, C.c_void_p, C.c_uint64, C.c_size_t


def integers(names):
    return [(name, I) for name in names.split()]


class AttackDef(C.Structure):
    _fields_ = integers("kind value first direction effect target count") + [("offsets", I * RANGE), ("reach", C.c_uint)]


class Shot(C.Structure):
    _fields_ = integers("id value target effect")


class Tile(C.Structure):
    _fields_ = [("shot", Shot)] + integers("charge cooldown free_play base")


class Unit(C.Structure):
    _fields_ = integers("kind cell facing hp maximum flags action shield curse poison ice count next last ai_wait ai_full moved "
                        "first_turn pattern previous_pattern ai_count ai_act ai_flag phase retaliation retaliation_effect "
                        "stun burn blind guard counter counter_effect") + [
        ("source", C.c_uint8), ("summons", C.c_uint8), ("copied", C.c_int8), ("summon_cursor", C.c_int8),
        ("queue", Shot * STACK)
    ]


class Trap(C.Structure):
    _fields_ = integers("cell damage effect caltrop")


class Hazard(C.Structure):
    _fields_ = integers("damage heals_boss count effect arrows owner") + [("groups", D * CELLS)]


class Board(C.Structure):
    _fields_ = [("units", Unit * UNITS), ("tiles", Tile * TILES), ("traps", Trap * ARENA_EFFECTS),
                ("hazards", Hazard * ARENA_EFFECTS)] + integers("count cells tiles_count queued") + [
        ("queue", I * STACK)
    ] + integers("special swap_charge swap_cooldown two_way shadow wave held last won wave_landed boosted potions "
                 "trap_count hazard_count lights lights_guessed previous_hp invalid free_flip_used feather coins scenario chance_count chance_span first_span unknown") + [
        ("stock", I * 9), ("drops", I * 48)
    ] + integers("drop_count bag_slots bag_count collected picked_mask uncertain_loot "
                 "first_item first_cell acquired_value opened_slot spent_value trade consumptions smoke_mask statue_mode statue_space copy_slot copy_weight") + [
        ("stream", C.c_uint32)
    ] + integers("latent draws rejected sampled") + [("ages", (C.c_uint8*12)*8), ("previous", C.c_int8*8), ("living",Living)]


STANDARD = ("Unknown", "Katana", "Spear", "Swirl", "Arrow", "Volley", "Charge", "GrapplingHook", "Shuriken",
            "SmokeBomb", "Curse", "Summon", "EarthImpale", "Dash", "DragonPunch", "BackCharge", "Shield",
            "ShieldAllied", "CopycatMirror", "UnknownCopy", "BossSwap", "CorruptedExplosion", "OriginOfSymmetry",
            "TwinTessen", "TurnAround", "MeteorHammer", "SwapToss", "Barricade", "BladeOfPatience", "Mirror",
            "Bomb", "CorruptedWaveL2R", "CorruptedWaveR2L", "Maku", "CorruptedBarrage", "Nagiboku",
            "TaintedTriad", "CorruptedPulse", "Tetsubo", "TwinFrontalDraw", "ShadowDash", "Kunai", "BlazingSuisei", "ShadowKama")


class DrawPool(C.Structure):
    _fields_ = [("base", I*12), ("tiles", I*12)] + integers("repeat mask")


class Input(C.Structure):
    _fields_ = [("board", Board), ("defs", AttackDef * 96), ("standard", I * len(STANDARD)), ("kinds", I * 96)] + integers(
        "sniper close backstab mono dynamic friendly collision swap_damage swap_poison reactive triple recharge kobushi "
        "chilling_combo curse_combo curse_swap free_flip overflow_guard central chilling_blood iron_skin karma mindfulness mechanical_fixes last_sato_tile pool_count intent_pools") + [("pools", DrawPool*8), ("duel",Duel), ("reserve_items", I)]


class MoveCode(C.Structure):
    _fields_ = integers("kind a b c")


class Plan(C.Structure):
    _fields_ = [("actions", MoveCode * ACTION_CAP)] + integers(
        "length potion lost first_lost clear alive score shield_breaks first_shield_breaks revived root "
        "special_steps special_high progress first_progress continued statue_value statue_fell "
        "hits first_hits turns uses split span horizon boundary model_unknown urgent readiness complete samples scenario_index "
        "collected pickup_mask pickup_at pickup_cell pickup_type secondary secondary_at trade stock_gain first_pickups potion_healing response light_cost reply_partial first_revived "
        "mass clean_mass hit_mass lost_mass enemy_mass observed_draws hidden_retries sampled_events spawn_count wave_count spawn_trials projected_coins projected_items") + [("before", C.c_uint * ACTION_CAP)] + integers("policy_commands policy_equips")

    def used_special(self, index):
        bits = self.special_high if index >= 32 else self.special_steps
        return bool(bits & (1 << (index & 31)))

    def consumables(self):
        events = []
        if self.potion:
            events.append({"potion": POTION[self.potion], "beforeAction": 1 if self.length else None,
                           "source": "held", "commitNow": True})
        for i, code in enumerate(self.before[:self.length]):
            while code:
                events.append({"potion": POTION[code & 15], "beforeAction": i + 1,
                               "source": "projectedPickup" if code & 16 else "held", "commitNow": False})
                code >>= 5
        return events


class DeviceRequest(C.Structure):
    _fields_ = [("data", Input), ("hint", Plan)] + integers(
        "depth budget reserved force_progress seq turn room prev_action reset held_count adaptive")


class Opening(C.Structure):
    _fields_ = [("first", MoveCode), ("seconds", I)]


class Openings(C.Structure):
    _fields_ = [("items", Opening * MAX_FIRST)] + integers("count pairs")


class RiskReport(C.Structure):
    _fields_ = integers(
        "cause roots attempts completed depth kept discarded uncertain improved "
        "initial_alive initial_hits initial_lost initial_shields initial_revived initial_uses "
        "initial_first_lost initial_first_shields wait_lost wait_shields peak paired width replayed")


class ExtraReport(C.Structure):
    _fields_ = integers("flags target rounds active attempts completed deepest next_due "
                        "improved exposed delayed elite cutoff checked partial certified stable settled "
        "layouts reply_shield width pruned_lights draws draw_roots draw_warnings draw_trials draw_partial light_partial light_audited "
        "first_budget first_attempts batches bonus_unique bonus_adopted safety_rounds safety_edges safety_cuts")


class HybridReport(C.Structure):
    _fields_ = integers(
        "tier requested nominal idle remaining warm checked warm_lanes "
        "edges selected retained merged dominated bounded skipped overflow stochastic invalid avoided unknown "
        "prefix_actions prefix_paid truncated_at lost_at deepest_turns max_nodes "
        "short_edges mid_edges long_edges scout_edges potion_pairs stalled_guard recovered gaps full_frontiers triple_moves big_moves")


class SearchReport(C.Structure):
    _fields_ = [("best", Plan)] + integers(
        "count full clear dead first_available first_covered pairs_available pairs_covered potions_covered "
        "dice_baseline dice_outcomes dice_checked dice_worst "
        "budget attempts duplicates transitions primary siblings review extension bundles deferred finalists rechecked compared_depth peak_depth roots_truncated beam_promotions incomplete repeated dice_trials first_candidates second_candidates discarded staged safe_groups min_reviews max_reviews") + [("runner", Plan), ("risk", RiskReport), ("extra", ExtraReport), ("hybrid", HybridReport), ("certified", Plan)]


@functools.lru_cache(maxsize=4)
def output_layout(slots):
    if not DEFAULT_SLOTS <= slots <= MAX_SLOTS or slots & (slots - 1):
        raise ValueError("invalid CUDA storage class")
    capacity = slots
    # Linear probing on the device requires a power-of-two table.
    table_size = 1 << (2 * capacity - 1).bit_length()
    class Output(C.Structure):
        _anonymous_ = ("report",)
        _fields_ = [("report", SearchReport), ("plans", Plan * capacity), ("table", I * table_size),
                    ("pair_table", I * table_size), ("roots_seen", I * (MAX_FIRST * POTION_ARMS))]
    return Output


Output = output_layout(DEFAULT_SLOTS)


class Events(C.Structure):
    _fields_ = integers("lost damage kills shields exact streak heal wasted reload pending_ice pending_curse ice_picks "
                        "curse_picks shield_breaks revived hero_tile special_used attack_id blocked hits")


MOVE = ("Wait", "MoveLeft", "MoveRight", "Flip", "PlayTile", "Attack", "FlipLeft", "FlipRight", "Unqueue")
KIND = ("Hero", "Ashigaru", "YariMaster", "Guardian", "TwinTachi", "Archer", "Sniper", "Charger", "Strider",
        "Grappler", "ShadowDasher", "BlightCharger", "Shinobi", "Warden", "Summoner", "Barricade", "DaisukeBoss",
        "IwaoBoss", "ReiBoss", "Thorns", "CorruptedProgeny", "Shielder", "Kabukai", "Swapper", "ShogunSummoner",
        "KowaBoss", "StatueBoss", "TwinMainBoss", "TwinSideBoss", "FumikoBoss", "BaruBoss", "IeyasuBoss",
        "HideyoshiBoss", "NobunagaBoss", "SatoBoss", "ShogunPhase1Boss", "ShogunPhase2Boss", "CorruptedSoulBoss")
SPECIAL = ("SwapSpecialMove", "PushSpecialMove", "ThrowSpecialMove", "PhaseSpecialMove", "SwapTossSpecialMove",
           "SharpTurnSpecialMove", "NarutoLeapSpecialMove", "NoSpecialMove")
SPECIAL_LABEL = ("Swap", "Push", "Throw", "Phase", "Swap Toss", "Sharp Turn", "Crashing Leap", "None")
POTION = (None, "Edamame", "CoolUp", "MassPoison", "MassCurse", "Shield", "RainOfMirrors", "MassIce", "D6")
DICE = POTION.index("D6")
EFFECT = ("None", "Curse", "Poison", "Ice", "DoubleStrike", "PerfectStrike", "Shockwave", "1702001")
OBSERVED_SKILLS = {"RogueRetail", "ComboBoon", "ComboDeal", "OddCurse", "SeiryuScale"}
CUDA_SKILLS = OBSERVED_SKILLS | {"CursingMove", "TwoFacedDancer", "OverflowGuard", "CentralDominion",
                                "ChillingBlood", "FenghuangFeather", "IronSkin", "Karma", "Mindfulness"}
ATTACK_KIND = {
    "Unknown": 0, "UnknownCopy": 0, "Charge": 2, "BackCharge": 3, "Dash": 4, "ShadowDash": 5, "BackShadowDash": 6,
    "MeteorHammer": 7, "SmokeBomb": 8, "BackSmokeBomb": 8, "Bo": 9, "ShadowKama": 10, "TurnAround": 11, "Sai": 12,
    "Crossbow": 13, "BladeOfPatience": 14, "Lightning": 15, "ScarStrike": 16, "BlazingSuisei": 17, "Mirror": 18,
    "OriginOfSymmetry": 19, "SwapToss": 20, "GrapplingHook": 21, "Curse": 22, "Summon": 23, "Shield": 24,
    "Barricade": 25, "DragonPunch": 26, "Tanegashima": 27, "TwinTessen": 28, "Hookblade": 29, "Kunai": 30,
    "SignatureMove": 31, "Trap": 32, "Bomb": 33, "ShieldAllied": 34, "BossSwap": 35, "CopycatMirror": 36,
    "Maku": 37, "CorruptedWaveL2R": 38, "CorruptedWaveR2L": 39, "CorruptedBarrage": 40, "CorruptedExplosion": 41,
    "Nagiboku": 42, "Chakram": 43, "KiPush": 44, "Mon": 45, "Thorns": 46, "TaintedTriad": 47, "CorruptedPulse": 48,
    "TwinFrontalDraw": 49,
}
ATTACK_KIND.update(dict.fromkeys(
    ("Arrow", "BackStrike", "EarthImpale", "Katana", "Shuriken", "Spear", "Swirl", "Tetsubo", "Volley"), 1))

# Preserve numeric tile IDs in replies.
EXPANDED_WEAPONS = (
    "Jitte", "Kusarigama", "Tonfa", "Nunchaku", "Otsuchi", "Fukiya", "Ozutsu",
    "Jump", "Backstep", "PlayerBomb", "ShinobiAxe", "Throw", "Swap", "GaleSlash",
    "PlayerBarricade", "Torch", "FrostShield", "SkyShot", "Makibishi", "Metsubushi",
    "Claw", "CorruptedReach", "Backflip",
)
for offset, weapon in enumerate(EXPANDED_WEAPONS):
    ATTACK_KIND[str(1701001 + offset)] = ATTACK_KIND[weapon] = 50 + offset


def index_of(choices, value, label):
    try:
        return choices.index(value)
    except ValueError as error:
        raise UnsupportedBoard(f"{label} {value}") from error


def state_from_log(row):
    """Decode a snapshot while preserving observed intent."""
    state = _read_state(row)
    runtime = row.get("runtime")
    state.weapons_expanded = ("weapons" in (runtime.get("features") or ())
                              if isinstance(runtime, dict) else
                              any(ATTACK_KIND.get(t.attack.name, 0) >= 50 for t in state.tiles))
    state.profile_known = state.weapons_expanded or (isinstance(runtime, dict) and
                          "features" in runtime and not runtime.get("incomplete", False))
    state.dynamic_boost_active = row["hero"].get("dynamicBoostActive") is True
    # Only attach metadata to unique actor matches.
    state.encounter_row = row
    state.hero_guards = row["hero"]
    state.enemy_guards = {}
    for raw in row.get("enemies", ()):
        # Match airborne actors by projected cell.
        location = raw.get("cell")
        if raw.get("kind") == "CorruptedSoulBoss" and (raw.get("soul") or {}).get("up"):
            location = raw["soul"].get("cell")
        key = (location, raw.get("kind"))
        state.enemy_guards[key] = raw if key not in state.enemy_guards else {}
    # Slot IDs distinguish identical tiles.
    slots = row["hero"].get("queueDeckIndices")
    raw_queue = row["hero"].get("queue", ())
    state.physical_queue_known = "queueDeckIndices" in row["hero"]
    if state.physical_queue_known:
        if (not isinstance(slots, list) or len(slots) != len(raw_queue) or
                any(type(i) is not int or not 0 <= i < len(row["tiles"]) for i in slots) or
                len(set(slots)) != len(slots) or
                set(slots) != {i for i, t in enumerate(state.tiles) if t.in_queue} or
                any(row["tiles"][i]["attack"] != q for i, q in zip(slots, raw_queue))):
            raise UnsupportedBoard("inconsistent physical attack queue")
        state.queue_tiles = [state.tiles[i] for i in slots]
    elif len(raw_queue) > 1:
        # Only reorder the queue on a complete match.
        available = [i for i, t in enumerate(state.tiles[:len(row["tiles"])]) if t.in_queue]
        matched = []
        for q in raw_queue:
            i = next((i for i in available if row["tiles"][i]["attack"] == q), None)
            if i is None:
                break
            matched.append(state.tiles[i])
            available.remove(i)
        if len(matched) == len(raw_queue):
            state.queue_tiles = matched
    # A temporary charge cannot supply the base value.
    for raw, tile in zip(row["tiles"], state.tiles):
        if tile.attack.name == "BladeOfPatience" and raw["attack"].get("baseValue") is None:
            tile.base_value = 0 if tile.in_queue else tile.attack.value
    floor = iter(state.enemies)
    for raw in row["enemies"]:
        hovering = raw["kind"] == "CorruptedSoulBoss" and (raw.get("soul") or {}).get("up")
        unit = state.soul if hovering else next(floor, None)
        if unit is None or unit.kind != raw["kind"]:
            raise UnsupportedBoard("inconsistent enemy list")
        name = raw.get("tileToPlay")
        if raw.get("action") != "PlayTile" or name is None or name == "":
            continue
        if not isinstance(name, str) or name not in ATTACK_KIND:
            raise UnsupportedBoard(f"unknown enemy tile: {name}")
        # A tile ID alone cannot describe an attack.
        if name not in ENEMY_TILES and name != "TwinFrontalDraw":
            raise UnsupportedBoard(f"no enemy attack template for {name}")
        unit.tile_to_play = name
    return state


def mechanical_fixes_active(row):
    info = row.get("runtime")
    return isinstance(info, dict) and "mechanics" in (info.get("features") or [])


def observed_sato_tile(row, state):
    bosses = [u for u in row.get("enemies", ()) if u.get("kind") == "SatoBoss"]
    if len(bosses) != 1 or len(row["tiles"]) != len(state.tiles):
        return -2
    queued = [t.attack.name for t in state.tiles if t.in_queue]
    # Duplicate names require verified queue slots.
    if (sorted(queued) != sorted(a.name for a in state.hero.queue) or
            (len(queued) != len(set(queued)) and not getattr(state, "physical_queue_known", False))):
        return -2
    slot = bosses[0].get("lastSatoTile")
    return slot if type(slot) is int and -1 <= slot < len(state.tiles) else -2


def encode(state, *, skills=None, coins=0, free_flip_used=None, retaliation=None, mechanical_fixes=False,
           last_sato_tile=-2):
    """Pack the snapshot and attack templates for CUDA."""
    enemies = state.enemies if state.soul is None else [*state.enemies, state.soul]
    if not 1 <= state.cells <= CELLS or len(enemies) >= UNITS or len(state.tiles) > TILES:
        raise UnsupportedBoard("board exceeds the CUDA model's capacity")
    if len(state.traps) > ARENA_EFFECTS or len(state.hazards) > ARENA_EFFECTS:
        raise UnsupportedBoard("too many active arena effects")

    if state.lit_cells is not None and any(not 0 <= c < state.cells for c in state.lit_cells):
        raise UnsupportedBoard("light outside the board")
    if state.hero.hp <= 0 or state.hero.max_hp <= 0 or state.hero.hp > state.hero.max_hp:
        raise UnsupportedBoard("invalid hero health")
    skills = skills or {}
    data = Input()
    board = data.board
    names, ids = {}, {}

    def attack_id(a):
        if a.target_cell is not None and not 0 <= a.target_cell < state.cells:
            raise UnsupportedBoard("target outside the board")
        if a.name not in ATTACK_KIND or len(a.range) > RANGE or a.value < 0:
            raise UnsupportedBoard(f"attack {a.name}")
        variant = (a.name, tuple(a.range), a.first_target, a.directional)
        if variant in ids:
            return ids[variant]
        i = len(ids)
        if i >= len(data.defs):
            raise UnsupportedBoard("too many distinct attack definitions")
        ids[variant] = i
        data.kinds[i] = names.setdefault(a.name, len(names))
        target = a.target_cell if a.target_cell is not None else -1
        d = data.defs[i]
        d.kind, d.value, d.first, d.direction = ATTACK_KIND[a.name], a.value, a.first_target, a.directional
        d.effect, d.target, d.count = index_of(EFFECT, a.effect or "None", "tile effect"), target, len(a.range)
        d.offsets[:len(a.range)] = a.range
        # Relative cells fit in 23 bits. Preserve offset order for blockers,
        # pierce, non-contiguous reach, negative offsets and repeated hits.
        if all(-CELLS < offset < CELLS for offset in a.range):
            for offset in a.range:
                d.reach |= 1 << (CELLS - 1 + offset)
            if d.first and d.count and all(x == j + 1 for j, x in enumerate(a.range)):
                d.reach |= 1 << (2 * CELLS)
        return i

    def base_attack(name):
        if name in ENEMY_TILES:
            return make_attack("", name, "None")
        if name == "TwinFrontalDraw":
            return Attack(name, 4, [1, 2, 3])
        return Attack(name if name in ("Unknown", "UnknownCopy") else "Unknown", 0, [])

    def shot(a):
        return Shot(attack_id(a), a.value, a.target_cell if a.target_cell is not None else -1,
                    index_of(EFFECT, a.effect or "None", "tile effect"))

    for i, name in enumerate(STANDARD):
        data.standard[i] = attack_id(base_attack(name))
    thorns = next((tile.attack for tile in state.tiles if tile.attack.name == "Thorns"), None)
    retaliation = retaliation or {}
    units = [state.hero, *enemies]
    for i, a in enumerate(units):
        if not 0 <= a.cell < state.cells or a.facing not in (-1, 1):
            raise UnsupportedBoard("invalid unit position")
        if i and (len(a.queue) > STACK or a.elite not in ("None", "Heavy", "Quick", "DoubleStrike", "ReactiveShield", "Corrupted")):
            raise UnsupportedBoard(f"enemy trait {a.elite} or queue")
        u = board.units[i]
        player_wall = a.kind in ("1701015", "PlayerBarricade")
        u.kind = index_of(KIND, "Barricade" if player_wall else a.kind, "enemy") if i else 0
        u.cell, u.facing, u.hp, u.maximum = a.cell, a.facing, a.hp, a.max_hp
        fixed = not a.movable or a.kind in ("StatueBoss", "Summoner", "ShogunSummoner")
        u.flags = (fixed | (a.freezable << 1) | ((a.elite == "Quick") << 2) |
                   ((a.elite == "ReactiveShield") << 3) | (a.inanimate << 4) | ((a.elite == "DoubleStrike") << 5) |
                   ((i > 0 and a.kind.endswith("Boss")) << 6) | (a.corrupted << 7) |
                   ((a.elite == "Corrupted") << 8) | (a.up << 9) | ((a.elite == "Heavy") << 13))
        u.shield, u.curse, u.poison, u.ice = a.shield, a.curse, a.poison, a.ice
        guard = (getattr(state,"enemy_guards",{}).get((a.cell,a.kind),{}) if i
                 else getattr(state,"hero_guards",{}))
        if guard.get("frostGuard") is True:
            u.guard |= 2
            u.shield = 0  # Temporary guard occupies this slot.
        if guard.get("tonfaGuard") is True:
            u.guard |= 1
            value = guard.get("tonfaDamage")
            effect = guard.get("tonfaEffect")
            if type(value) is int and value>=0 and effect in EFFECT:
                u.counter = value
                u.counter_effect = EFFECT.index(effect)
            else:
                # Missing metadata leaves the action unverified.
                u.flags |= 65536
            src = guard.get("tonfaIndex")
            if not i and type(src) is int and 0 <= src < len(state.tiles):
                u.guard |= (src+1)<<2
        if player_wall:
            u.flags = (u.flags & ~2) | 16 | 2048  # INANIMATE | PLAYER_WALL
        if getattr(state, "weapons_expanded", False):
            if not i:
                u.flags |= 16384  # WEAPONS_EXPANDED
            elif a.kind == "Barricade":
                u.flags &= ~2
        u.first_turn = a.first_turn
        if i:
            u.action = index_of(MOVE, a.action, "intent")
            memory = guard.get("memory") or {}
            if u.action==4 and a.intent_effect in EFFECT:
                u.flags |= (EFFECT.index(a.intent_effect)+1)<<23
            if a.kind == "FumikoBoss" and type(memory.get("summonPatternCooldown")) is int:
                u.flags |= 1<<27
            u.source, u.summon_cursor = i, -1
            slot = guard.get("lastKabukaiTile")
            u.copied = slot if a.kind=="Kabukai" and type(slot) is int and -1<=slot<len(state.tiles) else -2
            if memory.get("drawPools") and a.kind != "GenericBoss":
                pools = pools_for(guard, max_exponent=254)
                if any(d.packable for d in pools) and data.pool_count+len(pools)<=len(data.pools):
                    u.flags |= (data.pool_count+1)<<17
                    for d in pools:
                        dest = data.pools[data.pool_count]
                        data.pool_count += 1
                        if not d.packable:
                            continue
                        if d.field!="enemyToSummonGen":data.intent_pools|=1<<(data.pool_count-1)
                        dest.mask = d.candidate_mask
                        dest.repeat = d.allow_repeat
                        dest.base[:len(d.names)] = d.base
                        board.ages[data.pool_count-1][:len(d.names)] = d.exponents
                        board.previous[data.pool_count-1] = d.previous
                        if d.field=="enemyToSummonGen":
                            dest.tiles[:len(d.names)] = [KIND.index(n) for n in d.names]
                        elif d.field!="patternGen":
                            dest.tiles[:len(d.names)] = [STANDARD.index(n) for n in d.names]
            if a.tile_to_play and a.tile_to_play not in ATTACK_KIND:
                raise UnsupportedBoard(f"telegraphed tile {a.tile_to_play}")
            u.count = len(a.queue)
            u.next = attack_id(base_attack(a.tile_to_play)) if a.tile_to_play else -1
            u.last = attack_id(base_attack(a.last_tile)) if a.last_tile else -1
            u.ai_wait = a.ai_wait if a.ai_wait is not None else -1
            u.ai_full = a.ai_wait_full if a.ai_wait_full is not None else -1
            u.pattern = a.pattern if a.pattern is not None else -1
            u.previous_pattern = a.prev_pattern if a.prev_pattern is not None else -1
            u.ai_count = a.ai_count if a.ai_count is not None else -1
            u.ai_act = a.ai_act if a.ai_act is not None else -1
            u.ai_flag = int(a.ai_flag) if a.ai_flag is not None else -1
            u.phase = a.phase or 0
            u.queue[:u.count] = [shot(t) for t in a.queue]
            if a.kind == "Thorns":
                saved = retaliation.get(a.cell)
                u.retaliation = max(0, saved["damage"]) if saved else thorns.value if thorns else 0
                effect = saved["effect"] if saved else thorns.effect if thorns else "None"
                u.retaliation_effect = index_of(EFFECT, effect or "None", "Thorns effect")
    for i, t in enumerate(state.tiles):
        base_value = t.base_value
        if base_value is None:
            base_value = 0 if t.attack.name in ("Chakram", "BladeOfPatience") else 3
            if ATTACK_KIND.get(t.attack.name, 0) >= 50:
                base_value = t.attack.value
        free = 2 if t.free_play and t.attack.name == "BladeOfPatience" else int(t.free_play)
        board.tiles[i] = Tile(shot(t.attack), t.charge, t.cooldown, free, base_value)
        if t.attack.name in ("SmokeBomb","BackSmokeBomb"):
            board.smoke_mask |= 1 << i
    if not getattr(state, "profile_known", False) and any(a.kind in ("SatoBoss", "Kabukai") for a in enemies):
        board.units[0].flags |= 32768  # Unknown runtime profile.
    if len(state.queue_tiles) > STACK:
        raise UnsupportedBoard("hero queue is too long")
    indices = {id(t): i for i, t in enumerate(state.tiles)}
    if len(indices)!=len(state.tiles) or len({id(t) for t in state.queue_tiles})!=len(state.queue_tiles):
        raise UnsupportedBoard("duplicate tile object or queued tile")
    if any(id(t) not in indices for t in state.queue_tiles):
        raise UnsupportedBoard("missing queued tile")
    board.queue[:len(state.queue_tiles)] = [indices[id(t)] for t in state.queue_tiles]
    board.count, board.cells, board.tiles_count, board.queued = len(units), state.cells, len(state.tiles), len(state.queue_tiles)
    board.special = index_of(SPECIAL, state.special, "special move")
    board.swap_charge, board.swap_cooldown, board.two_way = state.swap_charge, state.swap_cooldown, state.two_way_swap
    # A negative two_way flag disables the special move regardless of charge.
    if (state.special == "SwapTossSpecialMove" and str(state.hero.kind) in ("1704002", "Naruto")
            and not state.two_way_swap):
        board.two_way = 2
    if not state.special_enabled or state.special == "NoSpecialMove":
        board.two_way = -1
    dash = state.hero.kind == "Shadow" or (
        str(state.hero.kind) in ("1704002", "Naruto") and state.special == "PhaseSpecialMove")
    board.shadow = dash if state.phase_dash is None else bool(state.phase_dash)
    board.wave = 999 if state.turns_until_wave is None else state.turns_until_wave
    # Zero means open, negative means observed blocked, positive gives a known limit.
    board.held = (state.wave_held_at or 0) if state.wave_limit_known else -(state.wave_held_at or 0)
    board.last, board.won = state.last_wave, state.fight_won
    if state.sato_room:
        board.units[0].flags |= 4096  # SATO_ROOM
    board.trap_count, board.hazard_count = len(state.traps), len(state.hazards)
    # Infer missing trap types only when the deck is unambiguous.
    deck = {tile.attack.name for tile in state.tiles}
    caltrops_only = bool(deck & {"1701019", "Makibishi"}) and "Trap" not in deck
    for i, t in enumerate(state.traps):
        if not 0 <= t["cell"] < state.cells:
            raise UnsupportedBoard("trap outside the board")
        board.traps[i] = Trap(t["cell"], t["damage"], index_of(EFFECT, t["effect"] or "None", "trap effect"),
                              2 if t.get("enemyOwned") else int(t.get("makibishi", caltrops_only)))
    for i, h in enumerate(state.hazards):
        groups = h["groups"]
        if not groups or len(groups) > CELLS or any(len(cells) > CELLS or any(not 0 <= c < state.cells for c in cells) for cells in groups):
            raise UnsupportedBoard("arena effect extends beyond the supported grid")
        hazard = board.hazards[i]
        hazard.damage, hazard.heals_boss, hazard.count = h["damage"], h.get("heals_boss", True), len(groups)
        hazard.effect = index_of(EFFECT, h.get("effect") or "None", "hazard effect")
        arrows = h.get("arrows", 0)
        if type(arrows) is not int or not 0 <= arrows <= 9 or (arrows and (hazard.heals_boss or any(groups))):
            raise UnsupportedBoard("invalid delayed arrow volley")
        hazard.arrows = arrows
        # Missing owner data stays unknown.
        owner = h.get("owner", -1)
        if type(owner) is not int or not RETIRED_ENEMY <= owner < len(units):
            raise UnsupportedBoard("invalid delayed attack owner")
        origin = h.get("ownerCell")
        if origin is not None:
            if owner != RETIRED_ENEMY or type(origin) is not int or not 0 <= origin < board.cells:
                raise UnsupportedBoard("invalid delayed attack origin")
            owner -= 1 + origin
        hazard.owner = owner
        for j, cells in enumerate(groups):
            if not hazard.heals_boss and not hazard.arrows:
                # The kernel expects cells in grid order.
                cells = sorted(cells)
            hazard.groups[j] = sum((cell + 1) << (4 * offset) for offset, cell in enumerate(cells))
    board.lights = -1 if state.lit_cells is None else sum(1 << c for c in set(state.lit_cells))
    board.lights_guessed = state.lights_guessed
    board.previous_hp = state.nobunaga_hp_last_turn if state.nobunaga_hp_last_turn is not None else -1
    board.bag_count = len(state.potions)
    if state.visible_slots and state.visible_count is not None and state.visible_count != board.bag_count:
        raise UnsupportedBoard("potion slots are still changing")
    slots = state.visible_slots if state.visible_slots else max(state.potion_slots, board.bag_count)
    if not board.bag_count <= slots <= 15:
        raise UnsupportedBoard("invalid potion capacity")
    board.bag_slots = slots
    for item in state.potions:
        kind = index_of(POTION, item, "potion")
        if kind == 0:
            raise UnsupportedBoard("empty held potion")
        board.potions |= 1 << kind
        board.stock[kind] += 1
    if len(state.ground_items) > len(board.drops):
        raise UnsupportedBoard("too many ground items")
    for item in state.ground_items:
        cell = item.get("cell")
        if type(cell) is not int or not 0 <= cell < state.cells:
            raise UnsupportedBoard("ground item outside the grid")
        name = item.get("name")
        if item.get("contactTimedOut") or (not item.get("canPickUp", True) and board.bag_count < slots):
            board.unknown |= 64
            continue
        if name not in POTION[1:]:
            board.unknown |= 64
            board.drops[board.drop_count] = 0x100 | cell
        else:
            board.drops[board.drop_count] = (POTION.index(name) << 4) | cell
        board.drop_count += 1
    data.sniper, data.close, data.backstab = state.sniper_bonus, state.close_bonus, state.backstab_bonus
    data.mono, data.dynamic, data.friendly = state.mono_bonus, state.dynamic_bonus, state.friendly_bonus
    data.collision, data.swap_damage, data.swap_poison = state.chikara_bonus, state.swap_damage, state.special_poison
    data.reactive, data.triple, data.recharge, data.kobushi = (
        state.reactive_shield, state.triple_heal, state.combo_recharge, state.kobushi_combo)
    data.chilling_combo, data.curse_combo = state.chilling_combo, state.combo_curse
    # Preserve skill order when assigning branch indices.
    skill_order = tuple(skills)
    if data.chilling_combo and data.curse_combo and "ChillingCombo" in skills and "ComboCurse" in skills:
        if skill_order.index("ComboCurse") < skill_order.index("ChillingCombo"):
            data.curse_combo = 2
    data.mechanical_fixes = int(mechanical_fixes)
    data.last_sato_tile = (last_sato_tile if type(last_sato_tile) is int and
                           -1 <= last_sato_tile < len(state.tiles) and
                           sum(e.kind == "SatoBoss" for e in enemies) == 1 else -2)
    data.curse_swap = int("CursingMove" in skills)
    # Avoid applying an earlier effect twice.
    if data.swap_damage and "DamagingMove" in skills:
        before = skill_order[:skill_order.index("DamagingMove")]
        if "CursingMove" in before:
            data.curse_swap = 2
        if data.swap_poison and "MamushiMove" in before:
            data.swap_poison = 2
    # Track action cost separately from skill ownership.
    hero = getattr(state, "hero_guards", {})
    dancer = "TwoFacedDancer" in skills
    free = hero.get("turnAroundIsFree", dancer)
    if type(free) is not bool:
        raise UnsupportedBoard("invalid free turn flag")
    data.free_flip = (1 if dancer else 2) if free else 0
    if free_flip_used is None:
        free_flip_used = hero.get("freeFlipUsed", False)
    board.free_flip_used = int(free and dancer and bool(free_flip_used))
    board.boosted = int(bool(data.dynamic) and getattr(state, "dynamic_boost_active", False))
    data.overflow_guard = "OverflowGuard" in skills
    data.central = skills.get("CentralDominion", 0)
    data.chilling_blood = "ChillingBlood" in skills
    data.iron_skin = "IronSkin" in skills
    data.karma = "Karma" in skills
    data.mindfulness = "Mindfulness" in skills
    board.feather = "FenghuangFeather" in skills
    board.coins = coins
    board.chance_span = 1
    if any(e.kind == "StatueBoss" for e in state.enemies):
        board.statue_mode = 2 if any(e.kind == "Summoner" for e in state.enemies) else 1
    encode_encounter(getattr(state,"encounter_row",None),state,data,KIND,POTION)
    return data


def bind(lib, name, *arguments):
    function = getattr(lib, name)
    function.argtypes = arguments
    function.restype = C.c_int
    return function


def check(result, operation):
    if result:
        raise CudaUnavailable(f"{operation} returned {result}")


def nvrtc_path():
    hint = Path(__file__).with_name("cuda-toolkit.path")
    configured = hint.read_text(encoding="utf-8-sig").strip() if hint.is_file() else None
    roots = (Path(__file__).resolve().parent.parent / "nvrtc", configured,
             os.environ.get("CUDA_PATH_V12_9"), os.environ.get("CUDA_PATH_V12_2"),
             os.environ.get("CUDA_PATH"))
    for root in roots:
        if root:
            dll = Path(root) / "bin"
            if (dll / "nvrtc64_120_0.dll").is_file():
                return dll.resolve()
    raise CudaUnavailable("CUDA Toolkit 12 NVRTC was not found")


def compiler_targets():
    dll = nvrtc_path()
    with os.add_dll_directory(str(dll)):
        compiler = C.CDLL(str(dll / "nvrtc64_120_0.dll"))
        count = I()
        check(bind(compiler, "nvrtcGetNumSupportedArchs", C.POINTER(I))(C.byref(count)), "NVRTC arch count")
        values = (I * count.value)()
        check(bind(compiler, "nvrtcGetSupportedArchs", C.POINTER(I))(values), "NVRTC architectures")
        return tuple(values)


def choose_device(candidates, targets, override=None):
    """Choose a compatible device by memory and compute capability."""
    matches = []
    for ordinal, dev, name, sm, size in candidates:
        if override is not None and str(ordinal) != str(override):
            continue
        # Native binaries require a matching major architecture.
        arch = max((a for a in targets if a // 10 == sm // 10 and a <= sm), default=None)
        if arch is not None:
            matches.append((size, sm, -ordinal, dev, name, arch))
    if not matches:
        raise CudaUnavailable("No compatible NVIDIA adapter. Check the driver and SIDESTEP_DEVICE.")
    size, sm, neg_index, dev, name, arch = max(matches)
    return -neg_index, dev, name, sm, size, str(arch)


def detect_device():
    drv = C.WinDLL("nvcuda.dll", winmode=0x800)
    check(bind(drv, "cuInit", C.c_uint)(0), "cuInit")
    count, dev, size = I(), I(), N()
    check(bind(drv, "cuDeviceGetCount", C.POINTER(I))(C.byref(count)), "CUDA device count")
    attribute = bind(drv, "cuDeviceGetAttribute", C.POINTER(I), I, I)
    adapters = []
    for ordinal in range(count.value):
        check(bind(drv, "cuDeviceGet", C.POINTER(I), I)(C.byref(dev), ordinal), "cuDeviceGet")
        major, minor, name = I(), I(), C.create_string_buffer(128)
        check(attribute(C.byref(major), 75, dev), "CUDA compute major")
        check(attribute(C.byref(minor), 76, dev), "CUDA compute minor")
        check(bind(drv, "cuDeviceGetName", P, I, I)(name, len(name), dev), "cuDeviceGetName")
        check(bind(drv, "cuDeviceTotalMem_v2", C.POINTER(N), I)(C.byref(size), dev), "CUDA memory")
        adapters.append((ordinal, dev.value, name.value.decode("utf-8", "replace"),
                         10 * major.value + minor.value, size.value))
    return drv, choose_device(adapters, compiler_targets(), os.environ.get("SIDESTEP_DEVICE"))


def compile_image(architecture, content):
    dll = nvrtc_path()
    with os.add_dll_directory(str(dll)):
        lib = C.CDLL(str(dll / "nvrtc64_120_0.dll"))
        major, minor = I(), I()
        check(bind(lib, "nvrtcVersion", C.POINTER(I), C.POINTER(I))(C.byref(major), C.byref(minor)), "nvrtcVersion")
        companion = dll / f"nvrtc-builtins64_{major.value}{minor.value}.dll"
        # Load the companion library when the toolkit is outside PATH.
        if companion.is_file():
            C.CDLL(str(companion))
        program = P()
        check(bind(lib, "nvrtcCreateProgram", C.POINTER(P), C.c_char_p, C.c_char_p, I, P, P)(
            C.byref(program), content, b"cuda_search.cu", 0, None, None), "nvrtcCreateProgram")
        try:
            options = [f"--gpu-architecture=sm_{architecture}".encode(), b"--std=c++14",
                       b"--device-as-default-execution-space"]
            if (major.value, minor.value) >= (12, 9):
                options.extend((b"--split-compile=4", b"--Ofast-compile=min"))
            flags = (C.c_char_p * len(options))(*options)
            result = bind(lib, "nvrtcCompileProgram", P, I, C.POINTER(C.c_char_p))(program, len(flags), flags)
            if result:
                length = N()
                bind(lib, "nvrtcGetProgramLogSize", P, C.POINTER(N))(program, C.byref(length))
                log = C.create_string_buffer(length.value)
                bind(lib, "nvrtcGetProgramLog", P, P)(program, log)
                raise CudaUnavailable(log.value.decode("utf-8", "replace").strip())
            length = N()
            check(bind(lib, "nvrtcGetCUBINSize", P, C.POINTER(N))(program, C.byref(length)), "nvrtcGetCUBINSize")
            image = C.create_string_buffer(length.value)
            check(bind(lib, "nvrtcGetCUBIN", P, P)(program, image), "nvrtcGetCUBIN")
            return image
        finally:
            bind(lib, "nvrtcDestroyProgram", C.POINTER(P))(C.byref(program))


def kernel_image(architecture, source):
    digest = hashlib.sha256(source).hexdigest()[:12]
    return Path(__file__).with_name(f"cuda_search_sm{architecture}-{digest}.cubin")


def storage_slots(sms, total, free):
    """Size power-of-two buffers separately from the runtime search budget."""
    slots = DEFAULT_SLOTS
    allowed = min(total // 8, free // 4)
    while slots < MAX_SLOTS and slots < sms * 256 and 2 * slots * (28 << 10) <= allowed:
        slots *= 2
    return slots


def hardware_unit(sms, blocks, slots):
    # Use the lowest occupancy across rollout kernels.
    per_sm = min(blocks) if blocks and min(blocks) > 0 else 4
    return min(slots, max(1, sms) * per_sm * BLOCK_THREADS)


def zero_item_finish(report, *, shields_ok=True):
    for p in (report.certified, report.best):
        if (p.length and not p.uses and not p.potion and confirmed_unhurt(p)
                and (shields_ok or finish_cost(p)[1] == 0)):
            return True
    return False


class CombatHistory:
    """Session identity for the device history."""
    __slots__ = ()


class CudaSearch:
    def __init__(self):
        self.history = CombatHistory()
        drv, selected = detect_device()
        self.driver = drv
        self.ordinal, device, self.name, self.sm, self.memory, architecture = selected
        self.device = I(device)
        self.context, self.module = P(), P()
        check(bind(drv, "cuDevicePrimaryCtxRetain", C.POINTER(P), I)(C.byref(self.context), self.device),
              "cuDevicePrimaryCtxRetain")
        self.current = bind(drv, "cuCtxSetCurrent", P)
        check(self.current(self.context), "cuCtxSetCurrent")
        check(bind(drv, "cuCtxSetLimit", I, N)(0, 49152), "CUDA thread stack")
        sms, free, total = I(), N(), N()
        check(bind(drv, "cuDeviceGetAttribute", C.POINTER(I), I, I)(
            C.byref(sms), 16, self.device), "CUDA multiprocessor count")
        if sms.value < 1:
            raise CudaUnavailable("invalid CUDA multiprocessor count")
        self.sm_count = sms.value
        check(bind(drv, "cuMemGetInfo_v2", C.POINTER(N), C.POINTER(N))(
            C.byref(free), C.byref(total)), "CUDA memory available")
        self.slots = storage_slots(self.sm_count, total.value, free.value)
        self.output_type = output_layout(self.slots)
        source = Path(__file__).with_name("cuda_search.cu").read_bytes()
        if self.slots != DEFAULT_SLOTS:
            # Include the memory layout in the cache key.
            source = f"#define SIDESTEP_SLOTS {self.slots}\n".encode("ascii") + source
        compiled = kernel_image(architecture, source)
        if compiled.is_file():
            image = C.create_string_buffer(compiled.read_bytes())
        else:
            image = compile_image(architecture, source)
            tmp = compiled.with_suffix(f".{os.getpid()}.tmp")
            try:
                tmp.write_bytes(image.raw)
                os.replace(tmp, compiled)
            except OSError:
                tmp.unlink(missing_ok=True)
        check(bind(drv, "cuModuleLoadData", C.POINTER(P), P)(
            C.byref(self.module), image), "cuModuleLoadData")
        self.functions = {}
        for n in ("dice_baseline", "assess_dice",
                  "choose_dice", "inspect_step", "inspect_draws", "inspect_paths", "layout", "v8_begin", "v8_openings", "v8_pack",
                  "v8_seed", "v8_layer", "v8_reserve", "v8_outcomes", "v8_reduce", "v8_schedule",
                  "v8_focus", "v8_choose", "v8_end", "risk_begin", "risk_expand",
                     "risk_refill", "risk_keep", "risk_merge", "risk_advance", "risk_finish", "extra_probe",
                     "breadth_begin", "breadth_finish", "breadth_publish", *MIRROR_FUNCTIONS):
            f = P()
            check(bind(drv, "cuModuleGetFunction", C.POINTER(P), P, C.c_char_p)(C.byref(f), self.module, n.encode()), n)
            self.functions[n] = f
        self.active_blocks = {}
        if hasattr(drv, "cuOccupancyMaxActiveBlocksPerMultiprocessor"):
            occupancy = bind(drv, "cuOccupancyMaxActiveBlocksPerMultiprocessor", C.POINTER(I), P, I, N)
            for name in ("v8_seed", "v8_layer", "v8_focus", "v8_outcomes"):
                blocks = I()
                check(occupancy(C.byref(blocks), self.functions[name], BLOCK_THREADS, 0),
                      "CUDA occupancy " + name)
                if blocks.value < 1:
                    raise CudaUnavailable("kernel cannot run with the selected CUDA block size")
                self.active_blocks[name] = blocks.value
        self.route_unit = hardware_unit(self.sm_count, tuple(self.active_blocks.values()), self.slots)
        self.alloc = bind(drv, "cuMemAlloc_v2", C.POINTER(D), N)
        self.free = bind(drv, "cuMemFree_v2", D)
        self.upload = bind(drv, "cuMemcpyHtoD_v2", D, P, N)
        self.download = bind(drv, "cuMemcpyDtoH_v2", P, D, N)
        self.launch = bind(drv, "cuLaunchKernel", P, I, I, I, I, I, I, I, P, P, P)
        self.clear = bind(drv, "cuMemsetD8_v2", D, C.c_ubyte, N)
        self.architecture = architecture
        self.kernel_id = compiled.stem
        self._init_pipeline()

    def buffer(self, size):
        pointer = D()
        check(self.alloc(C.byref(pointer), size), "cuMemAlloc")
        return pointer

    def call(self, name, count, threads, *args):
        # Extra blocks only share the work inside a route. Each kernel
        # keeps the same logical route count and seeds, including tail batches.
        if name in ("v8_layer", "v8_focus", "v8_outcomes", "v8_seed"):
            count *= 4
        pointers = (P * len(args))(*(C.addressof(arg) for arg in args))
        check(self.launch(self.functions[name], (count + threads - 1) // threads, 1, 1,
                          threads, 1, 1, 0, getattr(self, "stream", None), pointers, None), name)

    def _init_pipeline(self):
        """Allocate session buffers and prepare graph execution."""
        self.graph_exec = P()
        self.stream = None
        self._last_history = None
        self._auto = None
        self.graph_note = None
        self._allocated = []
        sizes = (D * 11)()
        probe = self.buffer(C.sizeof(sizes))
        try:
            self.call("layout", 1, 1, probe)
            check(self.download(C.byref(sizes), probe, C.sizeof(sizes)), "read layout")
        finally:
            self.free(probe)
        expected = tuple(C.sizeof(t) for t in (Board, Input, Events, Plan, self.output_type, DeviceRequest))
        if expected != tuple(sizes[:6]) or (sizes[8], sizes[10]) != (C.sizeof(Openings), C.sizeof(SearchReport)):
            raise CudaUnavailable(f"CUDA structure mismatch: {list(sizes)} host={expected}")
        self.work_bytes = int(sizes[6])
        self.history_bytes = int(sizes[7])
        self.layout = list(sizes)

    def _init_auto(self):
        if self._auto is not None:
            return
        drv = self.driver
        sizes = (C.sizeof(DeviceRequest), C.sizeof(Openings) * POTION_ARMS, self.work_bytes,
                 C.sizeof(self.output_type), self.history_bytes)
        self.reserved_bytes = sum(sizes)
        ptrs = []
        try:
            for size in sizes:
                ptrs.append(self.buffer(size))
            check(self.clear(ptrs[-1], 0, self.history_bytes), "reset history")
            self._auto = tuple(ptrs)
        except Exception:
            for ptr in ptrs:
                self.free(ptr)
            raise
        self._allocated.extend(ptrs)
        self.graph_stream, self.graph = P(), P()
        try:
            self.async_clear = bind(drv, "cuMemsetD8Async", D, C.c_ubyte, N, P)
            self.async_upload = bind(drv, "cuMemcpyHtoDAsync_v2", D, P, N, P)
            self.async_download = bind(drv, "cuMemcpyDtoHAsync_v2", P, D, N, P)
            self.launch_graph = bind(drv, "cuGraphLaunch", P, P)
            self.stream_wait = bind(drv, "cuStreamSynchronize", P)
            self.begin_capture = bind(drv, "cuStreamBeginCapture_v2", P, I)
            self.end_capture = bind(drv, "cuStreamEndCapture", P, C.POINTER(P))
            self.instantiate = bind(drv, "cuGraphInstantiateWithFlags", C.POINTER(P), P, D)
            host_alloc = bind(drv, "cuMemHostAlloc", C.POINTER(P), N, C.c_uint)
            pinned = P()
            check(host_alloc(C.byref(pinned), C.sizeof(DeviceRequest) + C.sizeof(SearchReport), 0),
                  "pin CUDA buffers")
            self.inbox = pinned
            self.outbox = P(pinned.value + C.sizeof(DeviceRequest))
            check(bind(drv, "cuStreamCreate", C.POINTER(P), C.c_uint)(C.byref(self.graph_stream), 0),
                  "create graph stream")
            check(self.begin_capture(self.graph_stream, 1), "begin CUDA graph capture")
            self.stream = self.graph_stream
            try:
                self._enqueue(capture=True)
            finally:
                self.stream = None
                status = self.end_capture(self.graph_stream, C.byref(self.graph))
            check(status, "end CUDA graph capture")
            check(self.instantiate(C.byref(self.graph_exec), self.graph, 0), "instantiate CUDA graph")
        except (CudaUnavailable, AttributeError) as error:
            # Fall back to direct launches.
            self.graph_note = str(error)
            self.graph_exec = P()
            self.stream = None

    def _enqueue(self, *, capture):
        q, pool, work, result, history = self._auto
        if capture:
            check(self.async_upload(q, self.inbox, C.sizeof(DeviceRequest), self.stream), "capture snapshot")
            check(self.async_clear(result, 0, C.sizeof(self.output_type), self.stream), "capture reset")
        else:
            check(self.clear(result, 0, C.sizeof(self.output_type)), "reset output")
        lanes = self.route_unit
        self.call("v8_begin", POTION_ARMS, POTION_ARMS, q, pool, work, result, history)
        self.call("v8_openings", MAX_FIRST * POTION_ARMS, BLOCK_THREADS, q, pool, work)
        self.call("v8_pack", 1, 1, q, pool, work, result)
        for phase in (0, 1, 2):
            if phase == 0:
                self.call("v8_seed", lanes, BLOCK_THREADS, q, pool, work, result)
                for level in range(2):
                    self.call("v8_layer", lanes, BLOCK_THREADS, q, pool, work, result, I(level))
            else:
                self.call("v8_schedule", 1, 1, q, work, result, I(phase))
                self.call("v8_focus", lanes, BLOCK_THREADS, q, pool, work, result)
            self.call("v8_reserve", 1, 1, work, result)
            self.call("v8_outcomes", lanes, BLOCK_THREADS, q, pool, work, result)
            self.call("v8_reduce", 1, 1, work, result)
        self.call("v8_choose", 1, 1, q, work, result)
        self.call("risk_begin", 128, 128, q, pool, work, result)
        for level in range(2 * MAIN_LIMIT):
            self.call("risk_expand", 2048, 64, q, pool, work, result, I(level))
            self.call("risk_refill", 128, 128, work, result, I(level))
            self.call("risk_keep", 2048, 64, q, work, I(level))
            self.call("risk_merge", 2048, 64, q, work, result, I(level))
            self.call("risk_advance", 128, 128, q, work, result, I(level))
        self.call("risk_finish", 1, 1, q, work, result)
        self.call("dice_baseline", POTION_ARMS, POTION_ARMS, q, result)
        self.call("assess_dice", DICE_OUTCOME_LIMIT, 64, q, result)
        self.call("choose_dice", 1, 1, result)
        self.call("v8_end", 1, 1, q, pool, result, history)
        self.call("extra_probe", 1, 1, q, work, result, history)
        if capture:
            check(self.async_download(self.outbox, result, C.sizeof(SearchReport), self.stream),
                  "capture recommendation")

    def _fill_unit(self, report):
        # Tail batches complete the same unit, including any chance groups.
        base = self.route_unit
        if not (0 <= report.attempts <= report.extra.first_budget == report.budget == base):
            raise CudaUnavailable("invalid initial search allocation")
        q, pool, work, result, history = self._auto
        start = time.perf_counter()
        reason = None
        lanes = base
        for _ in range(19):
            if report.attempts >= base:
                break
            before = report.attempts
            self.call("breadth_begin", 1, 1, q, work, result)
            self.call("v8_seed", lanes, BLOCK_THREADS, q, pool, work, result)
            for level in range(2):
                self.call("v8_layer", lanes, BLOCK_THREADS, q, pool, work, result, I(level))
            self.call("v8_reserve", 1, 1, work, result)
            self.call("v8_outcomes", lanes, BLOCK_THREADS, q, pool, work, result)
            self.call("v8_reduce", 1, 1, work, result)
            self.call("breadth_finish", 1, 1, work, result)
            check(self.download(C.byref(report), result, C.sizeof(report)), "read breadth counters")
            report_progress()
            if not (before <= report.attempts <= report.budget == base):
                raise CudaUnavailable("invalid supplemental search allocation")
            if report.attempts == before:
                reason = reason or "noMoreRoutes"
                break
        else:
            if report.attempts < report.budget:
                reason = reason or "batchLimit"
        if report.extra.batches:
            self.call("breadth_publish", 1, 1, q, pool, work, result, history)
            check(self.download(C.byref(report), result, C.sizeof(report)), "read joint decision")
        end = time.perf_counter()
        report.extra_timing = {
            "scoutSeconds": 0.0,
            "breadthSeconds": round(end - start, 4),
            "baselineComplete": report.attempts >= base,
            "stopReason": reason or "targetReached",
        }
        return end - start

    def search(self, inp, *, require_progress=False, prior=None, keep_plans=False, snapshot=None):
        check(self.current(self.context), "cuCtxSetCurrent")
        self._init_auto()
        req = DeviceRequest()
        req.data = inp
        req.data.reserve_items = 1
        req.depth = STANDARD_DEPTH
        req.budget = self.route_unit
        req.adaptive = int(snapshot is not None)
        req.force_progress = require_progress
        req.seq = req.turn = -1
        req.reset = self.history is not self._last_history
        self._last_history = self.history
        if prior is not None and 0 < prior.length <= ACTION_CAP:
            req.hint = prior
        if snapshot is not None and type(snapshot.get("turn")) is int and type(snapshot.get("seq")) is int:
            req.seq, req.turn = snapshot["seq"], snapshot["turn"]
            room = (snapshot.get("room"), snapshot.get("progression"), (snapshot.get("wave") or {}).get("number"),
                    snapshot["hero"].get("kind"), False, snapshot.get("runtime"), snapshot.get("combatEpoch", 0))
            req.room = int.from_bytes(hashlib.blake2s(json.dumps(room, sort_keys=True).encode(), digest_size=4).digest(),
                                      "little", signed=True)
            action = snapshot["hero"].get("action")
            req.prev_action = MOVE.index(action) if action in MOVE else -1
            held = snapshot.get("potions") or []
            for i, name in enumerate(POTION[1:-1]):
                req.held_count |= min(15, held.count(name)) << (i * 4)
        q, _, _, result, _ = self._auto
        submitted = time.perf_counter()
        proof = None
        b = inp.board
        if (snapshot is not None and (b.last or b.wave == 999) and not keep_plans
                and not getattr(self, "_mirror_test", None) and not b.won):
            # Only a replayed, item-free and shield-free win can bypass
            # rollouts. A failed certificate never changes journal state.
            check(self.upload(q, C.byref(req), C.sizeof(req)), "upload endgame")
            check(self.clear(result, 0, C.sizeof(SearchReport)), "reset endgame")
            report = SearchReport()
            probe = mirror_check(self, report, snapshot, command_limit=4 if b.count <= 3 else 3)
            if probe and probe.get("policyFirstApplied"):
                if (not confirmed_unhurt(report.best) or report.best.uses or
                        finish_cost(report.best)[1] or probe.get("status") != "proven"):
                    raise CudaUnavailable("invalid short finish")
                proof = probe
        if not proof and self.graph_exec:
            C.memmove(self.inbox, C.byref(req), C.sizeof(req))
            check(self.launch_graph(self.graph_exec, self.graph_stream), "submit CUDA graph")
            check(self.stream_wait(self.graph_stream), "complete CUDA graph")
            report = SearchReport.from_buffer_copy(C.string_at(self.outbox, C.sizeof(SearchReport)))
        elif not proof:
            check(self.upload(q, C.byref(req), C.sizeof(req)), "upload request")
            self._enqueue(capture=False)
            report = SearchReport()
            check(self.download(C.byref(report), result, C.sizeof(report)), "read decision")
        main_ms = (time.perf_counter() - submitted) * 1000
        report_progress()
        if proof:
            mirror = proof
            main_ms = max(0.0, main_ms - proof["seconds"] * 1000)
            extra_elapsed = 0.0
            timing = dict(scoutSeconds=0.0, breadthSeconds=0.0, baselineComplete=False,
                          stopReason="shortFinish")
        else:
            extra_elapsed = self._fill_unit(report)
            timing = getattr(report, "extra_timing", {})
            mirror = mirror_check(self, report, snapshot)
        if (not proof and report.hybrid.checked and report.hybrid.warm and not prior
                and not mirror.get("policyFirstApplied")
                and not any(m.get("policyFirstApplied") for m in mirror.get("boundedLoss", ()))):
            # Compare only plans evaluated on this snapshot. A newly adopted
            # AND-OR policy already has its own replay and publication guard.
            start = time.perf_counter()
            self.call("keep_route",128,128,q,self._auto[2],result,self._auto[4])
            check(self.download(C.byref(report),result,C.sizeof(report)), "read continuation")
            main_ms += (time.perf_counter() - start) * 1000
        if not report.count or not report.staged or not (report.best.length or report.best.potion):
            raise CudaUnavailable("GPU found no complete playable candidate on this board")
        if (not 0 < report.attempts <= report.budget == req.budget == self.route_unit or report.count > report.attempts or
                report.attempts != report.primary + report.siblings + report.review + report.extension + report.dice_trials):
            raise CudaUnavailable("inconsistent device route budget")
        permit = getattr(report, "_item_permit", None)
        if keep_plans:
            report = self.output_type()
            check(self.download(C.byref(report), result, C.sizeof(report)), "read diagnostic plans")
        report._item_permit = permit
        report.mirror = mirror
        guard_decision(report, snapshot)
        report.extra_seconds = extra_elapsed
        report.main_ms = main_ms
        report.extra_timing = timing
        report.hardware = {
            "smCount": self.sm_count, "blockThreads": BLOCK_THREADS,
            "blocksPerSM": min(self.active_blocks.values(), default=None),
            "routeUnit": self.route_unit, "scratchSlots": self.slots,
            "maxUnits": report.budget // self.route_unit,
            "mode": "normal",
        }
        cap = report.extra.first_budget
        # All stages share one unit. Unspent shares can move between stages.
        # The opening allocation includes chance siblings. With no live
        # horizon to extend, paired review can spend all remaining lanes.
        opening = cap * 4 // 5
        reserve = (cap - opening) // 2 if report.extension else 0
        breadth = min(opening, cap * 3 // 5) if report.siblings else opening
        budgets = [breadth, opening - breadth, cap - opening - reserve, reserve]
        spent = [report.primary, report.siblings + report.dice_trials, report.review, report.extension]
        report.stages = [{"name": name, "target": target, "evaluated": used, "allowPotions": False}
                         for name, target, used in zip(("breadth", "chance", "review", "extension"), budgets, spent)]
        if proof:
            report.stages = [dict(name="shortFinish", target=report.budget, evaluated=1, allowPotions=False)]
            report.hardware["mode"] = "shortFinish"
        return report

    def inspect(self, state, move, *, potion=0, scenario=0, simulation_seed=0, **skills):
        """Trace one simulated turn."""
        check(self.current(self.context), "cuCtxSetCurrent")
        inp, board, events = (Input.from_buffer_copy(state) if isinstance(state,Input) else encode(state,**skills)), Board(), Events()
        if not 0 <= scenario <= 0x7fffffff:
            raise ValueError("invalid local scenario index")
        inp.board.scenario = scenario
        inp.board.stream = simulation_seed
        buffers = []
        try:
            for item in (inp, board, events):
                buffers.append(self.buffer(C.sizeof(item)))
            check(self.upload(buffers[0], C.byref(inp), C.sizeof(inp)), "upload test board")
            self.call("inspect_step", 1, 1, *buffers, move, I(potion))
            check(self.download(C.byref(board), buffers[1], C.sizeof(board)), "read simulated board")
            check(self.download(C.byref(events), buffers[2], C.sizeof(events)), "read simulated events")
            return board, events
        finally:
            for buf in buffers:
                self.free(buf)


@functools.lru_cache(maxsize=1)
def get_search():
    return CudaSearch()


def move_label(state, code):
    name = MOVE[code.kind]
    if name in ("PlayTile", "Unqueue"):
        return f"{name} {state.tiles[code.a].attack.name}"
    if name == "Attack":
        return name + " " + " > ".join(state.tiles[i].attack.name for i in (code.a, code.b, code.c) if i >= 0)
    return name


def uncertainty(bits):
    return [desc for flag,desc in ((1,"reinforcements"), (2,"summon"), (4,"unknownAction"), (8,"furtherChance"),
                                   (16,"bossTransition"), (32,"reroll"), (64,"groundContact"), (128,"lightDraw"), (256,"unrevealedDraw"), (512,"freeKickLimit")) if flag & bits]


def decision_reason(a,b,repeating):
    if b.length and confirmed_unhurt(a):
        if not confirmed_unhurt(b):
            return "unhurtFinish"
        for reason, left, right in zip(("uses", "deferItem", "shield_breaks", "commands", "equips", "turns"),
                                        finish_order(a), finish_order(b)):
            if left != right:
                return reason
    if a.potion==DICE:
        return "policyReroll"
    if not b.length:
        return "onlyComparableRoot"
    if a.alive!=b.alive:
        return "survival"
    if not a.alive and a.turns!=b.turns:
        return "delayLethal"
    if a.revived != b.revived:
        return "revived"
    if confirmed_unhurt(a) != confirmed_unhurt(b):
        return "unhurtFinish"
    if (a.samples > 1 or b.samples > 1) and (a.model_unknown ^ b.model_unknown) & 8:
        return "unresolvedDraw"
    if (a.mass or b.mass) and not ((a.model_unknown|b.model_unknown)&(2|4|8|16|128|256)):
        def quantities(plan):
            if plan.mass:
                return plan.clean_mass, plan.hit_mass, plan.lost_mass
            return int(plan.alive and not (plan.revived or plan.hits or plan.lost)), plan.hits, plan.lost
        for reason, lhs, rhs in zip(("unhurtProbability", "expectedHits", "expectedHpLost"),
                                    quantities(a), quantities(b)):
            if lhs * (b.mass or 1) != rhs * (a.mass or 1):
                return reason
    for key in ("hits","lost","uses","shield_breaks","first_hits","first_lost","first_shield_breaks",
                "immediateProgress","statue_value","complete","clear","turns","trade","collected","stock_gain","pickup_at","readiness","first_progress","boundary",
                "model_unknown","urgent","continued","progress","score","length","root"):
        if key=="uses":
            if a.uses!=b.uses:
                return "uses"
            if bool(a.potion)!=bool(b.potion):
                return "deferItem"
            if (repeating and not (a.boundary or b.boundary or a.split or b.split) and
                    bool(a.clear or a.progress) != bool(b.clear or b.progress)):
                return "escapeLoop"
            continue
        if key=="immediateProgress":
            if repeating and a.alive and (a.first_progress==1)!=(b.first_progress==1):
                return key
            continue
        if key=="boundary":
            if bool(a.boundary and a.model_unknown&(1|16|128))!=bool(b.boundary and b.model_unknown&(1|16|128)):
                return key
            continue
        if key in ("turns","readiness") and not a.clear:
            continue
        if key in ("collected","pickup_at") and a.complete:
            continue
        if key=="model_unknown" and bool(a.model_unknown)==bool(b.model_unknown):
            continue
        if key=="continued" and repeating:
            continue
        if getattr(a,key)!=getattr(b,key):
            return key
    return "tie"


def risk_metrics(r):
    reasons = [reason for bit, reason in (
        (1,"forecastDamage"), (2,"forecastShieldBreak"), (4,"deathOrRevival"),
        (8,"dangerAtCutoff"), (16,"immediateThreat"), (32,"recheckConsumable"),
        (64,"lowHP"), (128,"partlyKnownVolley"), (256,"iwaoWaveDash")) if r.cause & bit]
    return {"triggered": bool(r.cause), "reasons": reasons, "roots": r.roots,
            "attempts": r.attempts, "unit": "additional candidate transitions",
            "completed": r.completed, "actionLayers": r.depth, "width": r.width,
            "retained": r.kept, "peakFrontier": r.peak, "omittedByCap": r.discarded,
            "uncertainSkipped": r.uncertain, "verificationSteps": r.replayed,
            "comparedWithoutItem": r.paired == 1, "improved": bool(r.improved),
            "withoutItemStatus": {0:"notRequested", 1:"compared", -1:"moveUnavailable",
                                  -2:"unresolvedDraw", -3:"shortHorizon", -4:"incomparable"}[r.paired],
            "initialSurvived": bool(r.initial_alive), "initialHits": r.initial_hits,
            "initialHpLost": r.initial_lost, "initialShieldBreaks": r.initial_shields,
            "initialRevivals": r.initial_revived, "initialUses": r.initial_uses,
            "initialFirstHpLost": r.initial_first_lost, "initialFirstShieldBreaks": r.initial_first_shields,
            "waitHpLost": r.wait_lost, "waitShieldBreaks": r.wait_shields}


def reply_cost(v):
    return {"dead": bool(v & (1 << 28)), "revivals": (v >> 26) & 3, "hits": (v >> 18) & 255,
            "hpLost": (v >> 8) & 1023, "shieldBreaks": v & 255}


def dice_risk(v):
    """Separate hit counts from the existing health field."""
    if v is None:
        return None, None
    severity, rest = divmod(v, 1 << 18)
    hits, hp = divmod(rest, 1024)
    return severity * 1024 + hp, hits if severity < 4 else None


def confirmed_unhurt(p):
    return bool(p.complete and p.alive and not (p.hits or p.lost or p.revived or p.reply_partial or
                p.sampled_events or p.model_unknown & ~64 or p.response >= 256 or p.light_cost >= 256) and
                (not p.split or 0 < p.span <= p.samples))


def finish_cost(p):
    # A policy may cost more than its displayed branch.
    shields = min(255, max(p.shield_breaks + p.light_cost,
                          p.first_shield_breaks + p.response if p.response else 0))
    if p.policy_commands:
        return p.uses, shields, p.policy_commands, p.policy_equips, p.turns
    # Include implicit tile loads when available.
    equips = p.policy_equips or sum(code.kind == 4 for code in p.actions[:p.length])
    return p.uses, shields, p.length + p.uses, equips, p.turns


def finish_order(plan):
    uses, *rest = finish_cost(plan)
    return uses, bool(plan.potion), *rest


class ItemProof(NamedTuple):
    snapshot: object
    key: tuple
    plan: bytes
    forced_hits: int
    outcomes: int
    saves_life: bool


def item_key(row):
    return ((row or {}).get("seq"), (row or {}).get("turn"), tuple((row or {}).get("potions") or ()))


def item_allowed(report, plan, snapshot):
    if not plan.potion:
        return not plan.before[0]
    proof = getattr(report, "_item_permit", None)
    return bool(isinstance(proof, ItemProof) and proof.snapshot is snapshot
                and proof.key == item_key(snapshot) and proof.plan == bytes(plan)
                and 0 < plan.potion < len(POTION) and POTION[plan.potion] in proof.key[2]
                and plan.uses >= 1 and proof.outcomes >= 1 and proof.forced_hits > 0
                and (0 <= plan.hits < proof.forced_hits or proof.saves_life))


def guard_decision(report, snapshot=None):
    """Validate the selected plan against the saved win before dispatch."""
    saved, candidate = report.certified, report.best
    if saved.length and confirmed_unhurt(saved) and item_allowed(report, saved, snapshot) and (
            not confirmed_unhurt(candidate) or finish_order(saved) < finish_order(candidate)):
        report.runner = candidate
        report.best = saved
    best = report.best
    if not item_allowed(report, best, snapshot):
        raise CudaUnavailable("missing or stale item proof")
    if confirmed_unhurt(best):
        if not 0 < best.length <= ACTION_CAP or (best.before[0] and not best.potion):
            raise CudaUnavailable("unusable first command in verified plan")
        if best.uses < len(best.consumables()):
            raise CudaUnavailable("consumable count below verified command count")
        if best.uses == 0 and (best.potion or any(best.before[:best.length])):
            raise CudaUnavailable("unexpected item in a zero-use finish")
    return best


def irreversible_uncertain(result):
    p = result.best
    commits = p.potion or p.uses or p.first_hits or p.first_lost or p.first_shield_breaks or p.first_revived
    incomplete = (not p.complete or p.model_unknown or p.reply_partial or result.incomplete or
                  result.extra.partial)
    return bool(commits and incomplete)


def auto_metrics(result):
    x = result.extra
    h = result.hybrid
    # Only reply risk uses the packed encoding.
    cutoff_hp, cutoff_hits = dice_risk(x.cutoff) if x.flags & 128 else (x.cutoff, None)
    reasons = [name for bit, name in ((1,"damage"), (2,"shield"), (4,"exposedAtCutoff"),
               (8,"repetition"), (16,"eliteThreat"), (32,"kowaSmoke"), (64,"delayedCommitment"),
               (128,"replyBeyondCutoff"), (256,"nobunagaReply")) if x.flags & bit]
    return {
        "hybrid": {
            "tier": h.tier, "routeLimit": result.budget, "mainTurns": h.nominal,
            "hardware": getattr(result, "hardware", None),
            "extensionTurns": MAIN_LIMIT, "dangerTurnLimit": 0,
            "mainMs": round(getattr(result, "main_ms", 0.0), 2),
            "idleTurns": h.idle, "delayRemaining": h.remaining,
            "repeatGuard": bool(h.stalled_guard),
            "delayDecision": {2: "timelyRoute", 3: "limitReached", 4: "noEarlierFeasibleProgress"}.get(h.stalled_guard),
            "predictionMatched": bool(h.checked),
            "suffixAvailable": bool(h.warm), "suffixSeeds": h.warm_lanes,
            "frontierEdges": h.edges, "beamCandidates": h.selected,
            "retainedStates": h.retained, "frontierPeak": h.max_nodes,
            "exactMerges": h.merged, "dominated": h.dominated, "costBounds": h.bounded,
            "untriedEdges": h.skipped, "beamDrops": h.overflow,
            "recoveredSlots": h.recovered, "fullFrontiers": h.full_frontiers, "modelGapVisits": h.gaps,
            "randomEdgesDeferred": h.stochastic, "ineligible": h.invalid,
            "policyCuts": h.avoided, "unknownEdges": h.unknown,
            "openingPairsTried": h.potion_pairs, "deepestPaidTurn": h.deepest_turns,
            "openingTriplesTried": h.triple_moves, "openingFourOrMoreTried": h.big_moves,
            "unthinnedActionLayers": h.prefix_actions, "unthinnedPaidTurns": h.prefix_paid,
            "firstCapacityCut": h.truncated_at or None, "firstModelGap": h.lost_at or None,
            "baseEdgesByTurn": [h.short_edges, h.mid_edges, h.long_edges],
            "dangerEdges": h.scout_edges, "scope": "frontier visits within the standard search"},
        "extraSearch": {"reasons": reasons, "seconds": round(getattr(result,"extra_seconds",0.0),4),
            **getattr(result, "extra_timing", {}),
            "irreversibleUncertain": irreversible_uncertain(result),
            "partialPasses": x.partial, "cutoffReplyRisk": cutoff_hp, "cutoffReplyHits": cutoff_hits, "passes": x.rounds,
            "width": x.width, "lightLayouts": x.layouts, "cutoffShieldCost": x.reply_shield,
            "unsafeLightContinuations": x.pruned_lights,
            "drawKinds": x.draws, "drawOpenings": x.draw_roots, "drawRiskOpenings": x.draw_warnings,
            "drawChecks": x.draw_trials, "incompleteDrawOpenings": x.draw_partial,
            "incompleteLightTests": x.light_partial, "alternativeLightLayouts": x.light_audited,
            "selectedDrawCost": reply_cost(result.best.response),
            "selectedLightCost": reply_cost(result.best.light_cost),
            "incompleteSelectedResponse": bool(result.best.reply_partial),
            "targetTurns": x.target, "actionLayers": x.deepest, "transitions": x.attempts,
            "rechecked": x.checked, "finished": x.completed, "productiveByTurn": x.next_due,
            "elites": x.elite, "lateProgress": bool(x.delayed), "adopted": bool(x.improved),
            "safeContinuationFound": bool(x.certified), "stableUntilSpawn": bool(x.settled),
            "injuryFreePasses": x.safety_rounds, "injuryFreeEdges": x.safety_edges,
            "injuryFreeCuts": x.safety_cuts, "baselineAttempts": x.first_attempts,
            "baselineBudget": x.first_budget,
            "supplementalBatches": x.batches, "supplementalUnique": x.bonus_unique,
            "supplementalAdopted": bool(x.bonus_adopted)},
        "targetTotal": result.budget, "routeAttempts": result.attempts, "budgetUnused": result.budget - result.attempts,
        "stageBudgetsFlexible":True, "firstCostUnit":"through first turn including free prefixes",
        "budgetUnit": "route including matching scenarios and rechecks",
        "evaluated": result.count, "duplicates": result.duplicates, "stepTransitions": result.transitions,
        "multiOutcomeGroups": result.bundles, "extraOutcomes": result.siblings, "skippedGroups": result.deferred,
        "incomplete": result.incomplete, "model": "hardware-sized rollouts + observable replies + exact frontier merges + stratified beam",
        "firstMovesProbed": result.first_candidates, "ineffectiveOrInvalid": result.discarded,
        "secondMovesProbed": result.second_candidates, "rootCapOmissions": result.roots_truncated,
        "protectiveRoutes": result.safe_groups, "beamPromotions": result.beam_promotions,
        "pickedBy": ("extendedResponse" if x.improved else "delayLimit" if h.stalled_guard in (2, 3)
                     else decision_reason(result.best, result.runner, result.repeated)),
        "finalists": result.finalists, "reviewedRoots": result.rechecked,
        "pairedTrialsPerRoot": result.min_reviews, "comparisonDepth": result.compared_depth,
        "deepestTurn": result.peak_depth, "riskExtension": result.extension,
        "riskSearch": risk_metrics(result.risk),
        "alternative": None if not result.runner.length else {
            "action": MOVE[result.runner.actions[0].kind], "potion": POTION[result.runner.potion],
            "survived": bool(result.runner.alive), "hits": result.runner.hits, "hpLost": result.runner.lost,
            "shieldBreaks": result.runner.shield_breaks, "uses": result.runner.uses
        },
    }


def answer(row):
    start = time.perf_counter()
    depth = STANDARD_DEPTH
    try:
        if (not isinstance(row, dict) or type(row.get("autoDepth")) is not int or row["autoDepth"] != depth
                or row.get("autoMode", "standard") != "standard" or row.get("autoplayBackend", "cuda") != "cuda"):
            raise UnsupportedBoard("expected a standard F9 combat request")
        unknown = [entry for entry in unmodeled_content(row)
                   if entry != "Nagiboku is non-lethal" and
                   not (entry.startswith("special move ") and entry[13:] in SPECIAL) and
                   not entry.endswith(" effect 1702001") and
                   not (entry.startswith("attack ") and entry[7:] in ATTACK_KIND) and
                   not (entry.startswith("skill ") and entry[6:] in CUDA_SKILLS) and
                   not entry.endswith(" ice")]
        if unknown:
            raise UnsupportedBoard(", ".join(unknown))
        state = state_from_log(row)
        for enemy in state.enemies:
            for queued in enemy.queue:
                if queued.name in ("1701018", "SkyShot") and queued.target_cell is None:
                    queued.target_cell = state.hero.cell
        skills = {skill["name"]: skill.get("level", 1) for skill in row.get("skills", ()) if isinstance(skill, dict)}
        data = encode(state, skills=skills, coins=row.get("coins", 0),
                      mechanical_fixes=mechanical_fixes_active(row),
                      last_sato_tile=observed_sato_tile(row, state),
                      free_flip_used=row["hero"].get("freeFlipUsed", True),
                      retaliation={enemy["cell"]: enemy["retaliation"] for enemy in row["enemies"]
                                   if enemy.get("retaliation")})
        cuda = get_search()
        report_progress()
        result = cuda.search(data, snapshot=row)
        best = guard_decision(result, row)
        lines = [f"VERSION {VERSION}"]
        labels = write_plan(lines, depth, state, best, result, row)
        repeating = bool(result.repeated)
    except (CudaUnavailable, UnsupportedBoard, OSError, AttributeError, OverflowError, KeyError, TypeError, ValueError, IndexError) as error:
        reason = " ".join(str(error).splitlines())
        return f"ERROR CUDA paused: {reason}\nREPORT\nCUDA paused on this board."

    entries = {}
    reroll_only = best.potion==DICE and not best.length
    entries[str(depth)] = [{"line": labels, "hpLost": best.lost, "firstHpLost": best.first_lost, "revivals": best.revived,
                            "specialMoveSteps": [i + 1 for i in range(best.length) if best.used_special(i)],
                            "hits": best.hits if best.hits>=0 else None, "firstHits": best.first_hits if best.first_hits>=0 else None, "uses": best.uses, "turns": best.turns,
                            "shieldBreaks": None if reroll_only else best.shield_breaks,
                            "firstShieldBreaks": None if reroll_only else best.first_shield_breaks,
                            "resolvedFight": bool(best.complete), "waveBoundary": bool(best.boundary and not best.model_unknown & 512),
                            "modeledUnhurtWin": confirmed_unhurt(best),
                            "zeroUseUnhurtWin": "found" if confirmed_unhurt(best) and not best.uses else "notFound",
                            "commands": finish_cost(best)[2], "loads": finish_cost(best)[3],
                            "outcomeScope": "resolved" if best.complete else
                                            "observationBoundary" if best.boundary else
                                            "unresolved" if best.model_unknown or best.reply_partial else "horizon",
                            "potion": POTION[best.potion], "projectedPotionHealing": best.potion_healing,
                            "consumablePlan": best.consumables(),
                            "groundItemsPicked": best.collected, "pickupFirstAction": best.first_pickups,
                            "firstPickup": None if not best.pickup_at else {
                                "name": POTION[best.pickup_type], "cell": best.pickup_cell, "action": best.pickup_at},
                            "plannedAfterPickup": None if not best.secondary else {
                                "potion": POTION[best.secondary], "beforeAction": best.secondary_at},
                            "freedSlotForUpgrade": bool(best.trade),
                            "simulation":{"draws":best.observed_draws,"rejections":best.hidden_retries,
                                          "sampledEvents":best.sampled_events,"newActors":best.spawn_count,
                                          "waves":best.wave_count,"placementAttempts":best.spawn_trials,
                                          "unconfirmedCoins":best.projected_coins,
                                          "unconfirmedItems":best.projected_items},
                            "weightedEnemyMass": best.enemy_mass, "scenarioCount": best.samples, "stressOutcome": best.scenario_index,
                            "firstChanceAction": best.split or None, "dangerAtCutoff": bool(best.urgent),
                            "uncertainty": uncertainty(best.model_unknown),
                            "survived": bool(best.alive),
                            "clearTurns": best.turns if best.clear else None,
                            "firstProgressStep": best.first_progress if 0 < best.first_progress <= best.turns or (best.clear and not best.turns) else None,
                            "continuedPlan": bool(best.continued), "score": best.score}]
    if best.mass:
        entries[str(depth)][0]["chanceOutcomes"] = {
            "distribution": "enemyWeighted" if data.intent_pools else "satoWeighted" if data.last_sato_tile >= -1 else "kabukaiWeighted" if any(u.kind==KIND.index("Kabukai") and u.copied>=-1 for u in data.board.units) else "uniformCombo",
            "weight": best.mass, "unhurtWeight": best.clean_mass, "weightedHits": best.hit_mass,
            "weightedHpLost": best.lost_mass, "horizon": best.horizon, "allWon": bool(best.complete)}
    if data.board.statue_mode:
        entries[str(depth)][0]["summonerLostBeforeBoss"] = bool(best.statue_fell)
        entries[str(depth)][0]["statuePriority"] = best.statue_value
    counts = {"targetTotal": sum(stage["target"] for stage in result.stages), "stages": result.stages,
              "evaluated": result.count, "fullDepth": result.full, "earlyClear": result.clear,
              "earlyDeath": result.dead, "waveBoundary": result.count - result.full - result.clear - result.dead,
              "firstActions": {"covered": result.first_covered, "available": result.first_available},
              "twoActionOpenings": {"covered": result.pairs_covered, "available": result.pairs_available},
              "potionArms": [POTION[i] or "NoPotion" for i in range(POTION_ARMS) if result.potions_covered & (1 << i)]}
    if result.staged:
        counts.update(auto_metrics(result))
        if getattr(result, "mirror", None):
            counts["mirror"] = result.mirror
            if result.mirror.get("mode") == "shortFinish":
                counts["model"] = "command-depth AND-OR with verified terminal policy"
                counts["budgetUnit"] = "one verified policy, branch counts in mirror"
            selected = next((p for p in reversed(result.mirror.get("boundedLoss", ()))
                             if p.get("policyFirstApplied")), result.mirror)
            if selected.get("policyFirstApplied") and best.policy_commands:
                reason=selected.get("choiceReason")
                counts["pickedBy"] = {
                    1:"unhurtFinish", 2:"safeObservation", 3:"shield_breaks", 4:"uses",
                    5:"turns", 6:"completeReply", 7:"commands", 8:"survival", 9:"hits",
                    10:"lost", 11:"shield_breaks", 12:"complete", 13:"firstHarm",
                    14:"turns", 15:"equips", 16:"preventHit", 17:"deferItem"
                }.get(reason,counts["pickedBy"])
    elapsed = time.perf_counter() - start
    analysis = {"observedDrawPools": sum(bool(x.mask) for x in data.pools)-int(bool(data.duel.phase_pool)), "evaluatorVersion": VERSION, "basedOnStateSeq": row.get("seq"), "backend": "cuda",
                "device": cuda.name, "seconds": round(elapsed, 3), "depths": entries}
    if hasattr(data,"encounter_summary"):
        analysis["encounterForecast"]=data.encounter_summary
    if isinstance(row.get("runtime"), dict):
        analysis["runtime"] = row["runtime"]
    analysis["autoplayMode"] = "standard"
    analysis["searchDepth"] = depth
    analysis["repeatedCombatState"] = repeating
    analysis["forecasts"] = counts
    analysis["inventory"] = {"slots":data.board.bag_slots,"held":data.board.bag_count,
                             "visibleDrops":data.board.drop_count,
                             "observed":"groundItems" in row}
    analysis["kernel"] = cuda.kernel_id
    analysis["submission"] = ("CUDA Graph" if cuda.graph_exec and result.staged
                              and result.hardware["mode"] != "shortFinish" else "CUDA kernels")
    if best.potion == DICE:
        count = result._item_permit.outcomes
        analysis["dice"] = {"mode":"policyReroll", "used":True, "outcomes":count, "checked":count,
                            "baselineRisk":None, "worstRisk":None, "requiresObservation":True}
    report = f"F9 CUDA, {counts['evaluated']} plans, {elapsed:.3f} s."
    return "\n".join((*lines, "ANALYSIS " + json.dumps(analysis, separators=(",", ":")), "REPORT", report))


def write_plan(lines, depth, state, best, report=None, snapshot=None):
    if not item_allowed(report, best, snapshot):
        raise CudaUnavailable("unauthorized item command")
    labels = [move_label(state, best.actions[i]) for i in range(best.length)]
    special = SPECIAL_LABEL[SPECIAL.index(state.special)]
    for i, label in enumerate(labels):
        if best.used_special(i):
            labels[i] = f"{label} ({special})"
    if best.length:
        code = best.actions[0]
        action = MOVE[code.kind]
        if action == "Flip":
            action = "FlipLeft" if state.hero.facing > 0 else "FlipRight"
        lines.append(f"BEST {depth} {action} {code.a if action == 'PlayTile' else -1} {best.score} {' -> '.join(labels)}")
        if action == "Attack":
            lines.append(f"ORDER {depth} {','.join(str(i) for i in (code.a, code.b, code.c) if i >= 0)}")
        if action == "Unqueue":
            lines.append(f"REPLACE {depth} {code.a}")
        if action == "PlayTile" and code.b >= 0:
            lines.append(f"REPLACE {depth} {code.b}")
    if best.potion:
        reason = "unavoidable hit confirmed, recheck after use"
        lines.append(f"POTION {POTION[best.potion]} {reason}")
    return labels

MIRROR_FUNCTIONS = tuple("mirror_layout mirror_init mirror_reuse mirror_select mirror_reserve mirror_emit mirror_probe mirror_offsets mirror_expand mirror_link mirror_match mirror_number mirror_store mirror_reset mirror_backup mirror_escape mirror_read mirror_zero mirror_focus mirror_publish short_finish keep_route".split())

class MirrorLevel(C.Structure):
    _fields_ = integers("states expanded moves paid outcomes merged close injury limits opaque boundaries wins shields deaths lost revives openMoves chance unweighted")

class MirrorStats(C.Structure):
    _fields_ = integers("nodes edges arcs pending start end groupWidth offset size extra flags maxNodes maxEdges limit capabilities changed retry waves target rootMoves pn dn result worstTurns commands shields uses safe first adopted checked skips selected split sample maxDepth failedAt freeLoops focus nextWidth shortest noMore proofTurn changedPolicy proofRounds cost pc switchReason equips reused forcedHits forcedDeath allowedItem allowedOutcomes") + [("layer", MirrorLevel * (DEPTH+1))]


def mirror_alloc(device):
    old = getattr(device, "_mirror", None)
    if old is not None:
        return old
    shape = (D * 10)()
    probe=device.buffer(C.sizeof(shape))
    try:
        device.call("mirror_layout",1,1,probe)
        check(device.download(C.byref(shape),probe,C.sizeof(shape)), "read policy layout")
    finally:
        device.free(probe)
    if (shape[1]!=C.sizeof(MirrorStats) or shape[2]!=C.sizeof(Board) or
            shape[3]!=MIRROR_NODES or shape[4]!=MIRROR_EDGES or
            shape[7]!=C.sizeof(MirrorLevel) or shape[8]!=MIRROR_ARCS or shape[9]!=32):
        raise CudaUnavailable("CUDA policy layout mismatch")
    # A cached transition is read from the previous bank while the current
    # graph is built. Drop reuse before reducing the full node budget.
    stride=(shape[0]+(MIRROR_NODES+3)*shape[2]+255)&~255
    for cap, reuse in ((MIRROR_NODES,True),(MIRROR_NODES,False),
                       (12288,False),(4096,False),(1024,False)):
        try:
            storage = device.buffer(2*stride if reuse else shape[0]+cap*shape[2])
        except (CudaUnavailable, MemoryError) as e:
            if isinstance(e,CudaUnavailable) and "cuMemAlloc" not in str(e):
                raise
            continue
        device._mirror_spare=D(storage.value+stride) if reuse else None
        device._mirror=(storage,cap,shape[4],shape[5],shape[6])
        if hasattr(device,"_allocated"):
            device._allocated.append(storage)
        return device._mirror
    device._mirror=False
    return False

def mirror_report(r, reason, elapsed, steps, guide, mode):
    levels=[]
    complete=0
    for k,layer in enumerate(r.layer):
        if not layer.states:
            break
        row={name:int(getattr(layer, name)) for name,_ in MirrorLevel._fields_}
        row["paidBefore"]=k
        row["unexpanded"]=row["states"]-row["expanded"]
        row["complete"]=bool(k<r.limit and row["openMoves"]==0 and row["unexpanded"]==0 and
                             row["moves"]==row["close"])
        if row["complete"] and k==complete:
            complete+=1
        levels.append(row)
    solved=r.result==3 and r.checked==1
    obs=r.result==2 and r.checked==1
    fail=r.result<0 and not r.dn
    status="proven" if solved else ("disprovenInScope" if fail else "unknown")
    sums=lambda key:sum(z[key] for z in levels)
    return dict(status=status, objective=("zero-hit finite win" if not r.cost else "finish within hit bound"),
                hitBound=r.cost,worstHpLost=r.skips if solved or obs else None,
                worstHits=r.target if solved or obs else None,firstHarmBy=(min(DEPTH+1,r.shortest) if r.cost and (solved or obs) and r.target else None),
                model="encoded observable battle",
                throughObservation=obs,verifiedExemplar=r.checked==1,
                policyFirstApplied=bool(r.adopted),choiceReason=r.switchReason,
                forcedHitsWithoutItem=r.forcedHits or None, forcedDeathWithoutItem=bool(r.forcedDeath),
                authorizedItem=POTION[r.allowedItem],
                itemProofScope=(None if not r.allowedItem else "nextTurn" if r.switchReason==16
                                else "win" if solved else "observation"),
                authorizedOutcomes=r.allowedOutcomes,
                nextTurnProtection=bool(r.adopted and r.switchReason==16),
                proofNumber=r.pn,disproofNumber=r.dn,
                worstPaid=r.worstTurns if solved or obs else None,
                worstCommands=r.commands if solved or obs else None,
                worstEquips=r.equips if solved or obs else None,
                worstShields=r.shields if solved or obs else None,
                worstUses=r.uses if solved or obs else None,
                forcedByPaid=r.failedAt if fail and r.failedAt else None,
                untilPaid=r.limit,rootMoves=r.rootMoves,
                fullPaid=complete,states=r.nodes,moves=r.edges,closedOutcomes=sums("outcomes"),
                merged=sums("merged"),freeMerges=r.freeLoops,injuredLeaves=sums("injury"),
                unknownActions=sums("opaque"),openMoveOrOutcome=sums("openMoves"),
                unexpanded=sums("unexpanded"),capacityFlags=r.flags,
                nodeBudget=r.maxNodes,edgeBudget=r.maxEdges,arcBudget=MIRROR_ARCS,
                passes=steps,proofPasses=guide,
                backupSweeps=r.proofRounds,reusedProbes=r.reused,mode=mode,stop=reason,
                seconds=round(elapsed,5),layers=levels)

def mirror_check(device, report, snapshot, hit_limit=0, *, command_limit=0):
    start=time.perf_counter()
    runtime=(snapshot or {}).get("runtime") or {}
    if runtime.get("incomplete") or runtime.get("other"):
        return dict(status="unknown",stop="unverifiedModProfile",policyFirstApplied=False)
    mem=mirror_alloc(device)
    if not mem:
        return dict(status="unknown",stop="deviceMemory",policyFirstApplied=False)
    graph,maximum,maxedges,batch,front=mem
    q,_,_,output,history=device._auto
    call=device.call
    r=MirrorStats()
    def sync():
        check(device.download(C.byref(r),graph,C.sizeof(r)),"read policy progress")
        report_progress()
    row=snapshot or {}
    skills={v.get("name") for v in row.get("skills",()) if isinstance(v,dict)}
    caps=int(row.get("sidestepUnqueue")==1) | (2*("ComboDeal" in skills)) | (4*("ComboBoon" in skills))
    b=report.best
    depth=STANDARD_DEPTH
    full=4
    cap=min(maximum,MIRROR_NODES)
    edges=min(maxedges,MIRROR_EDGES)
    opts=getattr(device,"_mirror_test",None) or {}
    depth=max(1,min(DEPTH,opts.get("depth",depth)))
    cap=max(1,min(maximum,opts.get("nodes",cap)))
    edges=max(1,min(maxedges,opts.get("edges",edges)))
    full=min(depth+1,opts.get("breadth",full))
    if command_limit:
        caps |= 8
        depth = command_limit
        cap, edges = min(maximum, 4096), min(maxedges, 49152 if command_limit == 4 else 12288)
    spare=getattr(device,"_mirror_spare",None)
    can_keep=spare is not None and snapshot is not None and not opts and not hit_limit and cap<=MIRROR_NODES
    previous=getattr(device,"_mirror_previous",None)
    device._mirror_previous=None
    source=None
    if can_keep:
        caps|=64
        if previous is not None and previous[0] is device.history:
            source=previous[1]
            if source.value==graph.value:
                graph=spare
            # If the fast pass cannot prove a win, keep reading the last
            # full graph during this decision's ordinary pass.
            if command_limit:
                device._mirror_previous=previous
    call("mirror_init",65536,128,q,graph,I(cap),I(edges),I(depth),I(caps | (hit_limit<<8)))
    if source is not None:
        call("mirror_reuse",128,128,graph,source)
    sync()
    steps=guide=0
    def wave(d,focus=0):
        nonlocal steps
        call("mirror_select",r.nodes,64,q,graph,I(d),I(focus))
        call("mirror_reserve",128,128,graph)
        sync()
        if r.start==r.end:
            return False
        call("mirror_emit",r.pending,64,q,graph)
        steps+=1
        end = r.end
        k = r.start
        while k < end:
            n=min(batch,end-k)
            args=I(k),I(n)
            for retry in range(2):
                call("mirror_probe",n,64,q,graph,*args)
                call("mirror_offsets",128,128,graph,*args)
                call("mirror_expand",n,64,q,graph,*args)
                sync()
                if not r.retry:
                    break
            if r.retry or not 0 < r.size <= n:
                raise CudaUnavailable("invalid chance allocation")
            n=r.size
            # Only the batch crossing the arc cap needs ordered reservation.
            if r.arcs < MIRROR_ARCS < r.arcs + n + r.extra:
                call("mirror_link",128,128,graph,I(k),I(n))
            else:
                call("mirror_link",n,64,graph,I(k),I(n))
            call("mirror_match",n*32,128,graph,I(n))
            call("mirror_number",128,128,graph,I(n))
            call("mirror_store",n,64,graph,I(n))
            k+=n
        sync()
        return True

    def solve():
        call("mirror_reset",r.nodes,128,graph)
        parity=0
        done=False
        for j in range(0,64,4):
            for _ in range(4):
                call("mirror_zero",1,1,graph)
                call("mirror_backup",r.nodes,64,graph,I(parity))
                parity=1-parity
                call("mirror_escape",r.nodes,128,graph,I(parity))
            sync()
            if not (r.changed or r.changedPolicy):
                done=True
                break
        call("mirror_read",1,1,graph,I(parity),I(done))
        sync()

    def resource_stop():
        return (r.flags&1 or r.nodes>=cap or r.edges>=edges or r.arcs>=MIRROR_ARCS)

    def conclude():
        if r.result==3:
            return "allRevealsWon"
        if r.result<0:
            return "allActionsRefuted"
        if r.result==2 and (not (b.lost or b.hits or b.revived) or r.shields==0):
            return "observationReached"
        if resource_stop():
            return "resourceBudget"
        return None

    if command_limit:
        # Breadth by individual actions, not paid turns. Every legal
        # zero-item action in this layer is evaluated before selection.
        for d in range(depth):
            while r.layer[d].expanded < r.layer[d].states:
                if resource_stop() or not wave(d):
                    return None
            if r.flags or r.layer[d].limits or r.arcs >= MIRROR_ARCS:
                return None
            if r.layer[d].wins:
                solve()
                if r.result == 3 and r.proofTurn and not (r.uses or r.shields or r.target or r.skips):
                    call("short_finish",1,1,q,graph,output,history,device._auto[2])
                    sync()
                    if not r.adopted:
                        return None
                    check(device.download(C.byref(report),output,C.sizeof(report)),"read short finish")
                    result = mirror_report(r,"allRevealsWon",time.perf_counter()-start,steps,0,"shortFinish")
                    if can_keep:
                        device._mirror_previous=(device.history,graph)
                    result["objective"] = "zero hits, uses and shield breaks"
                    result["untilCommands"] = result.pop("untilPaid")
                    result.pop("fullPaid")
                    for layer in result["layers"]:
                        layer["commandsBefore"] = layer.pop("paidBefore")
                    return result
            if not r.layer[d+1].states:
                return None
        return None

    reason=None
    last_solved=-1
    for d in range(depth+1):
        if d>=full and not opts.get("complete") and (r.nodes>cap//3 or r.edges>edges//3):
            break
        while r.layer[d].expanded<r.layer[d].states and not resource_stop():
            if not wave(d):
                break
        leaf=d==depth or not r.layer[d+1].states
        if d+1>=full or leaf or resource_stop():
            if leaf or resource_stop() or d+1==full or d%3==2:
                solve()
                last_solved=steps
                reason=conclude()
            if reason and (not opts.get("complete") or resource_stop()):
                break
            if leaf:
                reason=reason or ("turnLimit" if d==depth else "openLeaves")
                break
    if last_solved!=steps:
        solve()
        reason=conclude()
    # Resume the full frontier when a preferred branch needs an observation.
    epoch=0
    while not reason and not resource_stop():
        guide+=1
        progressed=False
        for widen in (0,2,100000000):
            epoch+=1
            for z in range(min(52,r.maxDepth+9)):
                call("mirror_focus",r.nodes,64,graph,I(epoch),I(z),I(widen))
            if wave(-1,epoch):
                progressed=True
                break
        if not progressed:
            d=next((k for k,x in enumerate(r.layer) if x.expanded<x.states),None)
            if d is None or not wave(d):
                reason="openLeaves"
                break
        solve()
        reason=conclude()
    call("mirror_publish",1,1,q,graph,output,history)
    sync()
    if r.adopted:
        check(device.download(C.byref(report),output,C.sizeof(report)),"read verified policy")
        report._item_permit = None
        plan = report.best
        short_guard = r.switchReason == 16 and r.result == 0 and not r.cost and plan.horizon == 1
        saves_life = bool(r.forcedDeath and r.result == 3 and not r.pn and plan.complete)
        if (plan.potion and r.checked == 1 and r.proofTurn and (r.result in (2, 3) or short_guard)
                and r.allowedItem == plan.potion and (0 if short_guard else r.target) == plan.hits
                and r.allowedOutcomes > 0 and plan.policy_commands and plan.alive and not plan.revived):
            report._item_permit = ItemProof(snapshot, item_key(snapshot), bytes(plan),
                                            r.forcedHits, r.allowedOutcomes, saves_life)
    if r.checked<0:
        reason="witnessRejected"
    result=mirror_report(r,reason or "resourceBudget",time.perf_counter()-start,steps,guide,
                         "boundedLoss" if hit_limit else "standard")
    if can_keep:
        device._mirror_previous=(device.history,graph)
    if not hit_limit and result["status"]=="disprovenInScope" and (not opts or opts.get("bounded")):
        passes=[]
        ceiling=min(4,max(1,b.hits if b.alive and not b.revived else 4))
        for bound in range(1,ceiling+1):
            other=mirror_check(device, report, snapshot,bound)
            passes.append(other)
            if other.get("status")!="disprovenInScope":
                break
        result["boundedLoss"]=passes
        result["totalSeconds"]=round(time.perf_counter()-start,5)
    return result
