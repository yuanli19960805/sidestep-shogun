"""CUDA search inputs, execution, and result validation."""
from collections import deque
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
REDUCE_THREADS = 128
DEFAULT_SLOTS = 4096   # Also used by the rescue frontier.
MAX_SLOTS = 67108864
ACTION_CAP = 2 * DEPTH
VERSION = "CUDA 10.1.2"
try:
    from sidestep_worker import report_progress
except ImportError:
    def report_progress():
        pass
MAX_FIRST = 4 + STACK + TILES * (STACK + 1) + TILES * (TILES - 1) ** 2
POTION_ARMS = 9
DICE_OUTCOME_LIMIT = 1024
DICE_DEATH, DICE_UNKNOWN = 2 << 18, 4 << 18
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
        "mass clean_mass hit_mass lost_mass enemy_mass observed_draws hidden_retries sampled_events spawn_count wave_count spawn_trials projected_coins projected_items") + [("before", C.c_uint * ACTION_CAP)] + integers("policy_commands policy_equips delay covered arrival first_kill checkpoint safe_paid boss_damage boss_at boss_reply boss_pending pending_at boss_threat intact dose_at first_paid wave_ready")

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
        "depth budget follow force_progress seq turn room prev_action reset held_count adaptive")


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
    _fields_ = integers("flags next_due delayed elite cutoff checked layouts reply_shield "
                        "draws draw_roots draw_warnings draw_trials draw_partial light_partial "
                        "first_budget first_attempts batches bonus_unique bonus_adopted")


class HybridReport(C.Structure):
    _fields_ = integers(
        "tier requested nominal idle remaining warm checked warm_lanes "
        "edges selected retained merged dominated bounded skipped overflow stochastic invalid avoided unknown "
        "prefix_actions prefix_paid truncated_at lost_at deepest_turns max_nodes "
        "short_edges mid_edges long_edges potion_pairs stalled_guard recovered gaps full_frontiers triple_moves big_moves")


class Selection(C.Structure):
    _fields_ = integers("zero_target mixed_target review_target zero_routes mixed_routes "
                        "reason immediate emergency omissions delays action_limit dose_limit partial_groups dice_reserved bound replay_status advancing stop zero_intact "
                        "escape_checks escape_branches escape_turns rescue_checks rescue_outcomes pressure_checks lethal_checks forced_hit")


class SearchReport(C.Structure):
    _fields_ = [("best", Plan)] + integers(
        "count full clear dead first_available first_covered pairs_available pairs_covered potions_covered "
        "dice_baseline dice_outcomes dice_checked dice_worst "
        "budget attempts duplicates transitions primary siblings review extension bundles deferred finalists rechecked compared_depth peak_depth roots_truncated beam_promotions incomplete repeated dice_trials first_candidates second_candidates discarded staged safe_groups min_reviews max_reviews") + [("runner", Plan), ("risk", RiskReport), ("extra", ExtraReport), ("hybrid", HybridReport), ("certified", Plan),
        ("baseline", Plan), ("relief", Plan), ("selection", Selection)]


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
                    ("pair_table", I * table_size), ("roots_seen", I * (MAX_FIRST * POTION_ARMS)),
                    ("by_window", Plan * (MAIN_LIMIT + 1)), ("local", Plan), ("advance", Plan), ("evade", Plan),
                    ("pressure", Plan), ("protection", Plan * 2), ("escape_prefix", Plan), ("covered_escape", Plan)]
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
SHIELD, DICE = POTION.index("Shield"), POTION.index("D6")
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


SUPPORTED_FEATURES = {"elite", "heroes", "weapons", "mechanics", "undo", "naruto"}


def validate_snapshot(row):
    """Check raw fields before the compatibility reader can supply fallback values."""
    if any(type(v) is not int or not 0 <= v <= 0x7fffffff
           for v in (row.get("seq"), row.get("turn"), row.get("combatEpoch", 0))):
        raise UnsupportedBoard("invalid combat identity")
    runtime = row.get("runtime")
    if not isinstance(runtime, dict) or runtime.get("profile") not in ("vanilla", "modded"):
        raise UnsupportedBoard("unverified runtime profile")
    features = runtime.get("features")
    if (runtime.get("incomplete", False) is not False or runtime.get("other", 0) != 0
            or not isinstance(features, list) or set(features) - SUPPORTED_FEATURES
            or type(runtime.get("active")) is not int or len(features) != len(set(features))
            or runtime.get("active") != len(features)
            or (runtime["profile"] == "modded") != bool(features)):
        raise UnsupportedBoard("incomplete or unsupported mod profile")
    held = row.get("potions")
    if (not isinstance(held, list) or any(name not in POTION[1:] for name in held)
            or type(row.get("potionCount")) is not int or row["potionCount"] != len(held)
            or type(row.get("potionSlots")) is not int or not len(held) <= row["potionSlots"] <= 15):
        raise UnsupportedBoard("inconsistent potion inventory")
    for actor in (row["hero"], *row["enemies"]):
        for tile in actor.get("queue") or ():
            if tile.get("tileEffect") not in (None, "None", "FreePlay") or tile.get("effect") not in (None, *EFFECT):
                raise UnsupportedBoard("unrecognized queued effect")
        if actor is row["hero"]:
            continue
        if actor.get("action") == "PlayTile":
            memory = actor.get("memory") or {}
            if memory.get("tileEffectUnavailable"):
                raise UnsupportedBoard("unavailable declared effect")
            fx = memory.get("tileEffectToPlay")
            if fx is not None and fx not in EFFECT:
                raise UnsupportedBoard(f"unknown declared effect {fx}")
        if actor.get("kind") == "NobunagaBoss" and (not isinstance(row.get("litCells"), list)
                or type(row.get("nobunagaHpLastTurn")) is not int):
            raise UnsupportedBoard("Nobunaga lights or previous health unavailable")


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
    else:
        # Older logs without slot IDs are usable only for a unique mapping.
        available = [i for i, t in enumerate(state.tiles[:len(row["tiles"])]) if t.in_queue]
        matched = []
        for q in raw_queue:
            choices = [i for i in available if row["tiles"][i]["attack"] == q]
            if len(choices) != 1:
                raise UnsupportedBoard("ambiguous or missing queued tile")
            matched.append(state.tiles[choices[0]])
            available.remove(choices[0])
        if available:
            raise UnsupportedBoard("queue and deck disagree")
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
    # Preserve the game's actor order. Restore explicit attack badges after a
    # replay reorders its rows. Inert barricades do not have an attack turn.
    before = list(state.enemies)
    firing = [i for i, u in enumerate(before) if u.action == "Attack"]
    badges = [state.enemy_guards.get((before[i].cell, before[i].kind), {}).get("attackOrder")
              for i in firing]
    if any(n is not None for n in badges):
        if not all(type(n) is int for n in badges) or sorted(badges) != list(range(len(firing))):
            raise UnsupportedBoard("inconsistent enemy attack order")
        for position, badge in zip(firing, badges):
            state.enemies[firing[badge]] = before[position]

    def actor_order(unit):
        if unit.kind == "Barricade" and unit.inanimate and unit.action == "Wait" and not unit.queue:
            return (1, unit.cell)
        return (0, 0)

    state.enemies.sort(key=actor_order)
    new_index = {id(u): i + 1 for i, u in enumerate(state.enemies)}
    for hazard in state.hazards:
        owner = hazard.get("owner")
        if type(owner) is int and 0 < owner <= len(before):
            hazard["owner"] = new_index[id(before[owner - 1])]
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
            if u.action == 4 and a.intent_effect is not None:
                u.flags |= (index_of(EFFECT, a.intent_effect, "declared effect") + 1) << 23
            if (a.kind == "Shinobi" and a.last_tile not in ("SmokeBomb", "Shuriken")
                    and not (u.action == 4 and a.tile_to_play in ("SmokeBomb", "Shuriken"))):
                raise UnsupportedBoard("unknown Shinobi attack history")
            if a.kind == "NobunagaBoss" and state.lit_cells is None:
                raise UnsupportedBoard("Nobunaga lights unavailable")
            if a.kind == "FumikoBoss" and type(memory.get("summonPatternCooldown")) is int:
                u.flags |= 1<<27
            u.source, u.summon_cursor = i, -1
            slot = guard.get("lastKabukaiTile")
            u.copied = slot if a.kind=="Kabukai" and type(slot) is int and -1<=slot<len(state.tiles) else -2
            if memory.get("drawPools") and a.kind != "GenericBoss":
                pools = pools_for(guard, max_exponent=254)
                if any(pools) and data.pool_count+len(pools)<=len(data.pools):
                    u.flags |= (data.pool_count+1)<<17
                    for d in pools:
                        dest = data.pools[data.pool_count]
                        data.pool_count += 1
                        if d is None:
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
            if a.kind == "Shinobi" and u.action == 4 and a.tile_to_play in ("SmokeBomb", "Shuriken"):
                u.last = u.next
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
    row = getattr(state, "encounter_row", None)
    if row and row.get("sidestepUnqueue") == 1 and getattr(state, "physical_queue_known", False):
        board.units[0].flags |= 1 << 29
    encode_encounter(row, state, data, KIND, POTION)
    # Missing optional wave data must not implicitly disable a visible skill.
    if "ComboDeal" in skills:
        data.duel.bonus |= 4
        observed = (row.get("encounter") or {}).get("consumablesThisTurn") if row else None
        board.living.consumed = observed if type(observed) is int and 0 <= observed <= 100 else -1
    if row is not None:
        data.snapshot_identity = snapshot_key(row)
        data.encoded_identity = bytes(data)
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
                # Let NVRTC schedule compiler threads for the selected device.
                options.extend((b"--split-compile=0", b"--Ofast-compile=min"))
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
    """Device session identity and a bounded check for repeated commands."""
    __slots__ = ("recent", "session", "seq", "turn")

    def __init__(self):
        self.recent = deque(maxlen=2 * DEPTH)
        self.session = None
        self.seq = self.turn = -1

    def note_command(self, row, data, plan):
        # At most 48 exact input images. Equality includes remaining cooldowns,
        # pending waves and inventory. A new solve of one snapshot is not a move.
        session = (row.get("combatEpoch", 0), row.get("room"), row.get("progression"),
                   (row.get("wave") or {}).get("number"), row.get("runtime"))
        seq, turn = row["seq"], row["turn"]
        if session != self.session or seq < self.seq or turn < self.turn:
            self.recent.clear()
        elif seq == self.seq:
            return
        self.session, self.seq, self.turn = session, seq, turn
        if not plan.length or plan.potion:
            self.recent.clear()
            return
        # Match exact_input on the device. An overdue wave stays due while
        # blocked. Never normalize the input used to authorize a command.
        if data.board.wave < 0:
            data = Input.from_buffer_copy(data)
            data.board.wave = 0
        key = (bytes(data), bytes(plan.actions[0]), tuple(row.get("potions") or ()))
        bound = plan.arrival if scope_of(plan) != "unresolved" and plan.arrival else (DEPTH + 2) * 512
        if sum(1 for old, rank in self.recent if old == key and rank <= bound) >= 2:
            self.recent.clear()
            raise CudaUnavailable("repeated identical board and command without earlier progress; F9 to retry")
        self.recent.append((key, bound))


class CudaSearch:
    def __init__(self):
        self.history = CombatHistory()
        self.generation = 0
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
                  "choose_dice", "inspect_step", "inspect_draws", "inspect_paths", "layout", "v8_begin", "v8_follow", "v8_openings", "v8_pack",
                  "v8_branch", "v8_mixed", "v8_seed", "v8_layer", "v8_reserve", "v8_outcomes", "v8_reduce", "v8_schedule",
                  "v8_focus", "v8_choose", "v8_end", "risk_begin", "risk_expand",
                     "risk_refill", "risk_keep", "risk_merge", "risk_advance", "risk_finish", "extra_probe",
                     "breadth_begin", "breadth_finish", "breadth_publish", "keep_route"):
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
        self._route_context = None
        self._auto = None
        self.graph_note = None
        self._allocated = []
        sizes = (D * 16)()
        probe = self.buffer(C.sizeof(sizes))
        try:
            self.call("layout", 1, 1, probe)
            check(self.download(C.byref(sizes), probe, C.sizeof(sizes)), "read layout")
        finally:
            self.free(probe)
        expected = tuple(C.sizeof(t) for t in (Board, Input, Events, Plan, self.output_type, DeviceRequest))
        if expected != tuple(sizes[:6]) or (sizes[8], sizes[10]) != (C.sizeof(Openings), C.sizeof(SearchReport)):
            raise CudaUnavailable(f"CUDA structure mismatch: {list(sizes)} host={expected}")
        offsets = (SearchReport.baseline.offset, SearchReport.relief.offset, SearchReport.selection.offset,
                   Plan.before.offset, Plan.delay.offset)
        if tuple(sizes[11:]) != offsets:
            raise CudaUnavailable(f"CUDA selection layout mismatch: {list(sizes[11:])} host={offsets}")
        self.work_bytes = int(sizes[6])
        self.history_bytes = int(sizes[7])
        self.layout = list(sizes)

    def _init_timers(self):
        # Reuse two events on the submission stream. The normal result read
        # already waits for the end marker, so timing adds no per-route sync.
        self.events = None
        start, end = P(), P()
        try:
            create = bind(self.driver, "cuEventCreate", C.POINTER(P), C.c_uint)
            destroy = bind(self.driver, "cuEventDestroy_v2", P)
            self.record_event = bind(self.driver, "cuEventRecord", P, P)
            self.elapsed_event = bind(self.driver, "cuEventElapsedTime", C.POINTER(C.c_float), P, P)
            if create(C.byref(start), 0):
                return
            if create(C.byref(end), 0):
                destroy(start)
                return
            self.events = (start, end)
        except AttributeError:
            pass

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
        self._init_timers()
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
        self.call("v8_follow", 1, 1, q, pool, work, result)
        self.call("v8_openings", MAX_FIRST * POTION_ARMS, BLOCK_THREADS, q, pool, work)
        self.call("v8_pack", 1, 1, q, pool, work, result)
        # All phase decisions stay on the device. Both launch modes use the same
        # kernels and read a single result after the primary/paired work.
        for batch in range(3):
            if batch:
                self.call("v8_branch", 1, 1, q, pool, work, result, I(batch))
            if batch == 2:
                self.call("v8_begin", POTION_ARMS, POTION_ARMS, q, pool, work, result, history)
                self.call("v8_openings", MAX_FIRST * POTION_ARMS, BLOCK_THREADS, q, pool, work)
                self.call("v8_mixed", 1, 1, q, pool, work, result)
            self._primary_batch()
        for phase in (1, 2):
            self.call("v8_schedule", 16, 16, q, pool, work, result, I(phase))
            self.call("v8_focus", lanes, BLOCK_THREADS, q, pool, work, result)
            self._reduce_batch()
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

    def _reduce_batch(self):
        q, pool, work, result, _ = self._auto
        self.call("v8_reserve", REDUCE_THREADS, REDUCE_THREADS, work, result)
        self.call("v8_outcomes", self.route_unit, BLOCK_THREADS, q, pool, work, result)
        self.call("v8_reduce", REDUCE_THREADS, REDUCE_THREADS, work, result)

    def _primary_batch(self):
        q, pool, work, result, _ = self._auto
        self.call("v8_seed", self.route_unit, BLOCK_THREADS, q, pool, work, result)
        for level in range(2):
            self.call("v8_layer", self.route_unit, BLOCK_THREADS, q, pool, work, result, I(level))
        self._reduce_batch()

    def _fill_unit(self, report):
        # Tail batches complete the same unit, including any chance groups.
        base = self.route_unit
        if not (0 <= report.attempts <= report.extra.first_budget == report.budget == base):
            raise CudaUnavailable("invalid initial search allocation")
        q, pool, work, result, history = self._auto
        start = time.perf_counter()
        reason = None
        reads = 0
        for _ in range(19):
            if report.selection.stop:
                reason = SEARCH_STOPS[report.selection.stop]
                break
            if report.attempts >= base:
                break
            if zero_item_finish(report, shields_ok=False) and finish_cost(report.certified)[2] == 1:
                reason = "minimumCost"
                break
            if (zero_item_finish(report, shields_ok=False) and finish_cost(report.certified)[2] <= 2
                    and report.first_covered == report.first_available):
                reason = "shortZeroFinish"
                break
            if report.selection.emergency:
                reason = "observeAgain"
                break
            before = report.attempts
            self.call("breadth_begin", 1, 1, q, work, result)
            self._primary_batch()
            self.call("breadth_finish", 1, 1, work, result)
            check(self.download(C.byref(report), result, C.sizeof(report)), "read breadth counters")
            reads += 1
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
            reads += 1
        end = time.perf_counter()
        report.readbacks = reads + 1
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
        self.generation += 1
        generation = self.generation
        stamp = snapshot_key(snapshot)
        if snapshot is not None and (stamp != getattr(inp, "snapshot_identity", None) or
                                     bytes(req.data) != getattr(inp, "encoded_identity", None)):
            raise CudaUnavailable("input does not belong to this snapshot")
        # The device grants item access per batch. An explicit opt-out remains valid.
        req.data.reserve_items = int(bool(inp.reserve_items))
        # Keep the current wave timer and occupancy trigger. Stop at its
        # resolution and read the actual placements on the next snapshot.
        # The original input remains available to the simulation inspector.
        req.data.duel.count = 0
        req.depth = STANDARD_DEPTH
        req.budget = self.route_unit
        req.adaptive = int(snapshot is not None)
        req.force_progress = require_progress
        req.seq = req.turn = -1
        req.reset = self.history is not self._last_history
        self._last_history = self.history
        context = continuation_context(snapshot) if snapshot is not None else None
        prior_context, self._route_context = self._route_context, None
        req.follow = int(not (req.reset or require_progress or prior is not None or keep_plans)
                         and prior_context is not None and context is not None
                         and prior_context[0] == context[0] and context[1] <= prior_context[1])
        if (prior is not None and 0 < prior.length <= ACTION_CAP and 0 <= prior.potion < POTION_ARMS
                and all(0 <= a.kind < len(MOVE) for a in prior.actions[:prior.length])):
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
        stream = self.graph_stream if self.graph_exec else None
        timing_ok = self.events and not self.record_event(self.events[0], stream)
        if self.graph_exec:
            C.memmove(self.inbox, C.byref(req), C.sizeof(req))
            check(self.launch_graph(self.graph_exec, self.graph_stream), "submit CUDA graph")
        else:
            check(self.upload(q, C.byref(req), C.sizeof(req)), "upload request")
            self._enqueue(capture=False)
        timing_ok = timing_ok and not self.record_event(self.events[1], stream)
        if self.graph_exec:
            check(self.stream_wait(self.graph_stream), "complete CUDA graph")
            report = SearchReport.from_buffer_copy(C.string_at(self.outbox, C.sizeof(SearchReport)))
        else:
            report = SearchReport()
            check(self.download(C.byref(report), result, C.sizeof(report)), "read decision")
        main_ms = (time.perf_counter() - submitted) * 1000
        elapsed = C.c_float()
        gpu_ms = None
        if timing_ok and not self.elapsed_event(C.byref(elapsed), *self.events):
            gpu_ms = round(elapsed.value, 3)
        report_progress()
        extra_elapsed = self._fill_unit(report)
        timing = report.extra_timing
        readbacks = report.readbacks
        if not report.selection.stop and report.hybrid.checked and report.hybrid.warm and not prior and not report.best.uses:
            start = time.perf_counter()
            self.call("keep_route", 128, 128, q, self._auto[2], result, self._auto[4])
            check(self.download(C.byref(report), result, C.sizeof(report)), "read continuation")
            readbacks += 1
            main_ms += (time.perf_counter() - start) * 1000
        if not report.staged or not (report.best.length or report.best.potion):
            raise CudaUnavailable("GPU found no complete playable candidate on this board")
        if (not 0 < report.attempts <= report.budget == req.budget == self.route_unit or
                not 0 <= report.count <= report.attempts or
                min(report.primary, report.siblings, report.review, report.extension, report.dice_trials) < 0 or
                report.attempts != report.primary + report.siblings + report.review + report.extension + report.dice_trials):
            raise CudaUnavailable("inconsistent device route budget")
        if keep_plans:
            report = self.output_type()
            check(self.download(C.byref(report), result, C.sizeof(report)), "read diagnostic plans")
        if self.generation != generation or stamp != snapshot_key(snapshot):
            raise CudaUnavailable("snapshot changed during search")
        if snapshot is not None:
            report._selection = bind_selection(self, report, snapshot, stamp, req.data)
            guard_decision(report, snapshot)
        report.readbacks = readbacks + int(keep_plans)
        report.extra_seconds = extra_elapsed
        report.gpu_ms = gpu_ms
        report.main_ms = main_ms
        report.extra_timing = timing
        report.hardware = {
            "smCount": self.sm_count, "blockThreads": BLOCK_THREADS,
            "blocksPerSM": min(self.active_blocks.values(), default=None),
            "routeUnit": self.route_unit, "scratchSlots": self.slots,
            "maxUnits": report.budget // self.route_unit,
            "mode": "normal",
        }
        schedule = report.selection
        review = report.attempts - schedule.zero_routes - schedule.mixed_routes - report.dice_trials
        if (schedule.zero_target + schedule.mixed_target + schedule.review_target != report.budget or
                min(schedule.zero_routes, schedule.mixed_routes, review, report.dice_trials) < 0 or
                schedule.zero_routes + schedule.mixed_routes < report.primary or
                review < report.review + report.extension or
                (schedule.zero_routes < 1 and schedule.stop not in FOLLOW_STOPS)):
            raise CudaUnavailable("inconsistent adaptive allocation")
        if schedule.stop:
            plan = report.best
            paired = schedule.stop == FOLLOW_DOSE
            pressure = schedule.stop == READY_BOSS
            boss_replay = schedule.stop == FOLLOW_BOSS
            rescue = schedule.stop == FOLLOW_RESCUE
            if rescue and (not plan.checkpoint or not plan.alive or plan.length != 1
                           or plan.covered != 1 or plan.turns != 1 or plan.revived or plan.first_revived
                           or plan.complete or plan.boundary or plan.sampled_events or plan.model_unknown
                           or plan.response or plan.light_cost or plan.reply_partial
                           or plan.split and not (plan.split == 1 and 0 < plan.span == plan.samples <= 12)
                           or bytes(plan) != bytes(report.baseline)):
                raise CudaUnavailable("unverified post-item command")
            if pressure:
                hp = max((u.hp for u in req.data.board.units[1:req.data.board.count]
                          if u.flags & 64 and KIND[u.kind] != "TwinSideBoss"), default=0)
                if (schedule.advancing != 3 or not boss_window(plan)
                        or plan.boss_threat and plan.safe_paid <= plan.boss_at // 512 + 1
                        or plan.boss_at // 512 > 3 or not 0 < hp <= 10 * plan.boss_damage
                        or not report.first_available or report.first_covered != report.first_available):
                    raise CudaUnavailable("unconfirmed boss attack")
            if boss_replay and (schedule.advancing != 3 or not boss_window(plan)
                                or not plan.checkpoint or plan.boss_reply != plan.length
                                or plan.safe_paid != plan.turns or plan.model_unknown
                                or schedule.bound != plan.boss_at or plan.arrival > plan.boss_at):
                raise CudaUnavailable("unverified boss sequence")
            if (schedule.stop not in (*FOLLOW_STOPS, SHORT_FINISH, READY_IMPACT, READY_BOSS)
                    or not (pressure or rescue) and (plan.split and not boss_replay or plan.sampled_events or plan.reply_partial
                        or any(protected_risk(plan)) or plan.model_unknown & ~(1 if plan.boundary else 0))
                    or schedule.mixed_routes or report.dice_trials
                    or not paired and (plan.uses or plan.potion or any(plan.before) or schedule.reason)):
                raise CudaUnavailable("unverified shortcut")
            checks = 3 if paired else plan.span if (boss_replay or rescue) and plan.split else 1
            if schedule.stop in FOLLOW_STOPS and (
                    not req.follow or not plan.continued or schedule.replay_status != 1 or
                    not report.hybrid.checked or not report.hybrid.warm or (not rescue and not plan.arrival) or
                    report.attempts != checks or report.review != checks or report.primary or report.siblings or
                    plan.first_pickups or plan.collected or report.hybrid.edges):
                raise CudaUnavailable("sequence does not match the current board")
            if paired and (schedule.reason not in (1, 2, 3) or schedule.omissions != 1
                           or not scheduled_finish(plan) or not report.baseline.length
                           or report.baseline.alive and not report.baseline.complete
                           or report.baseline.model_unknown or report.baseline.split or report.baseline.collected
                           or not covered(report.baseline, report.compared_depth)):
                raise CudaUnavailable("scheduled dose lacks a verified item-free comparison")
            if schedule.stop == SHORT_FINISH and (not confirmed_unhurt(plan) or plan.length > 3):
                raise CudaUnavailable("unconfirmed short finish")
            if schedule.stop == READY_IMPACT and not (
                    plan.boundary and plan.arrival in (1, 513) and plan.first_kill == plan.arrival and
                    plan.actions[0].kind == MOVE.index("Attack") and not plan.urgent and plan.covered == plan.turns):
                raise CudaUnavailable("unconfirmed immediate strike")
        report.stages = [
            dict(name="zero", target=schedule.zero_target, evaluated=schedule.zero_routes, allowPotions=False),
            dict(name="rescue", target=schedule.mixed_target,
                 evaluated=schedule.mixed_routes + report.dice_trials, allowPotions=bool(schedule.mixed_target)),
            dict(name="review", target=schedule.review_target, evaluated=review,
                 allowPotions=bool(schedule.mixed_target)),
        ]
        if context is not None and not require_progress and prior is None and not keep_plans:
            if (prepared_route(report.best) or
                    (schedule.advancing == 3 and prepared_pressure(report.best))):
                self._route_context = context
            elif ((schedule.reason in (1, 2, 3) and scheduled_finish(report.best))
                  or (schedule.reason == 4 and report.best.checkpoint)
                  or (schedule.reason in (1, 2, 3, 4, 6) and prepared_after_dose(report.best))):
                # The only allowed inventory change is the exact item that
                # this very result committed. The device verifies its effect.
                self._route_context = continuation_context(snapshot, report.best.potion)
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
                                   (16,"bossTransition"), (32,"reroll"), (64,"groundContact"), (128,"lightDraw"), (256,"unrevealedDraw"), (512,"freeKickLimit"),
                                   (1024,"comboDealDraw")) if flag & bits]


def decision_reason(a, b, repeating):
    if not b.length:
        return "onlyComparableRoot"
    if confirmed_unhurt(a) != confirmed_unhurt(b):
        return "unhurtFinish"
    if not (a.alive or b.alive) and a.turns != b.turns:
        return "delayLethal"
    for label, x, y in zip(("survival", "revived", "lost", "hits"),
                           protected_risk(a)[:4], protected_risk(b)[:4]):
        if x != y:
            return label
    if a.complete != b.complete:
        return "complete"
    for label, x, y in zip(("uses", "shield_breaks", "commands", "equips", "turns",
                            "deferItem", "itemId", "actionSlots", "root"), finish_order(a), finish_order(b)):
        if x != y:
            if label == "commands" and not a.complete and a.progress != b.progress:
                return "progress"
            return label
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
                                  -2:"unresolvedDraw", -3:"shortHorizon", -4:"incomparable", -5:"budget"}[r.paired],
            "initialSurvived": bool(r.initial_alive), "initialHits": r.initial_hits,
            "initialHpLost": r.initial_lost, "initialShieldBreaks": r.initial_shields,
            "initialRevivals": r.initial_revived, "initialUses": r.initial_uses,
            "initialFirstHpLost": r.initial_first_lost, "initialFirstShieldBreaks": r.initial_first_shields,
            "waitHpLost": r.wait_lost, "waitShieldBreaks": r.wait_shields}


def reply_cost(v):
    return {"dead": bool(v & (1 << 28)), "revivals": (v >> 26) & 3, "hits": (v >> 8) & 255,
            "hpLost": (v >> 16) & 1023, "shieldBreaks": v & 255}


def dice_risk(v):
    """Separate hit counts from the existing health field."""
    if v is None:
        return None, None
    severity, rest = divmod(v, 1 << 18)
    hp, hits = divmod(rest, 256)
    return severity * 1024 + hp, hits if severity < 4 else None


def confirmed_unhurt(p):
    return bool(p.complete and p.alive and not (p.hits or p.lost or p.revived or p.reply_partial or
                p.sampled_events or p.model_unknown & ~64 or p.response >= 256 or p.light_cost >= 256) and
                (not p.split or 0 < p.span == p.samples))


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
    commands = tuple((plan.before[i], m.kind, m.a, m.b, m.c) for i, m in enumerate(plan.actions[:plan.length]))
    return (*finish_cost(plan), -plan.delay if plan.uses else 0, plan.potion, commands, plan.root)


REASONS = ("save", "preventDamage", "preventDeath", "preventRevival", "localSurvival", "rerollSurvival", "protectWindow")


def snapshot_key(row):
    if row is None:
        return None
    content = json.dumps(row, sort_keys=True, separators=(",", ":"), allow_nan=False).encode()
    return (row.get("seq"), row.get("turn"), row.get("combatEpoch", 0), tuple(row.get("potions") or ()),
            hashlib.blake2s(content).digest())


FOLLOW_SEQUENCE, SHORT_FINISH, READY_IMPACT, FOLLOW_DOSE, READY_BOSS, FOLLOW_BOSS, FOLLOW_RESCUE = range(1, 8)
FOLLOW_STOPS = (FOLLOW_SEQUENCE, FOLLOW_DOSE, FOLLOW_BOSS, FOLLOW_RESCUE)
SEARCH_STOPS = ("search", "verifiedSequence", "shortCleanWin", "immediateSafeKill", "scheduledDose", "bossPressure", "verifiedBossSequence", "verifiedRescueStep")


def continuation_context(row, spent=0):
    """Identity not encoded by the simulator, including physical inventory order."""
    wave = row.get("wave") or {}
    inventory = list(row.get("potions") or ())
    if spent:
        inventory.remove(POTION[spent])
    equal = (row.get("combatEpoch", 0), row.get("room"), row.get("progression"),
             row.get("runtime"), row.get("inCamp"), wave.get("number"), wave.get("total"),
             row.get("potionSlots"), inventory, row.get("coins"),
             row.get("groundItems"), row.get("skills"), row.get("sidestepUnqueue"),
             [(t["attack"].get("name"), t["attack"].get("level")) for t in row.get("tiles", ())])
    actors = frozenset((x.get("memory") or {}).get("actorId") for x in row.get("enemies", ()))
    return json.dumps(equal, sort_keys=True, separators=(",", ":"), allow_nan=False), actors


def scheduled_finish(plan):
    if (not plan.length or plan.uses != 1 or plan.potion == DICE or not confirmed_unhurt(plan)
            or any(protected_risk(plan)) or plan.split or plan.boundary or plan.model_unknown
            or plan.collected or plan.first_pickups or plan.secondary):
        return False
    doses = plan.consumables()
    return len(doses) == 1 and doses[0]["source"] == "held"


def dose_schedule(plan, data, turn):
    """Count actual paid turns. A potion or free queue change never advances the clock."""
    doses = plan.consumables()
    if not doses:
        return doses
    elapsed = [0]
    for move in plan.actions[:plan.length]:
        free = (move.kind == 8 or move.kind == 3 and data.free_flip
                or move.kind == 4 and 0 <= move.a < data.board.tiles_count and data.board.tiles[move.a].free_play)
        elapsed.append(elapsed[-1] + int(not free))
    for dose in doses:
        before = (dose["beforeAction"] or 1) - 1
        dose["afterPaidTurns"] = elapsed[before]
        dose["plannedTurn"] = turn + elapsed[before] if type(turn) is int else None
        dose["conditionalOnReveal"] = bool(plan.split and before >= plan.split)
    return doses


def boss_window(p):
    """Conservative damage and one subsequent safe paid turn across every first draw."""
    turn, index = divmod(p.boss_at, 512)
    return bool(p.alive and p.boss_damage > 0 and turn >= 1 and 0 < index < p.boss_reply <= p.length
                and turn + 1 <= p.safe_paid <= p.turns and not p.boundary
                and not (p.first_hits or p.first_lost or p.first_revived or p.first_shield_breaks or p.first_pickups
                         or p.potion or p.uses or p.reply_partial or p.response or p.light_cost)
                and (not p.split or (0 < p.span == p.samples and index <= p.split)))


def prepared_pressure(p):
    return bool(boss_window(p) and p.boss_at % 512 > 1)


def prepared_after_dose(p):
    """An exact inventory change may trigger revalidation, never another item submission."""
    return bool(p.length and p.alive and 0 < p.potion < DICE and p.uses == 1
                and not (p.first_pickups or p.collected or p.secondary or any(p.before[:p.length])
                         or p.reply_partial or p.response or p.light_cost)
                and p.safe_paid and (not p.split or (p.split > 1 and 0 < p.span == p.samples)))


def prepared_route(plan):
    # Only a deterministic target before the first reveal can be followed.
    # Reaching that target ends the sequence unless the whole finish is known.
    goal = plan.arrival % 512
    return bool(plan.length > 1 and plan.alive and not any(protected_risk(plan))
                and not (plan.potion or plan.uses or plan.first_pickups or plan.reply_partial
                         or plan.sampled_events or plan.model_unknown & ~(1 if plan.boundary else 0))
                and (goal > 1 or plan.complete)
                and (not plan.split or (goal > 1 and goal < plan.split and 0 < plan.span == plan.samples)))


class CurrentSelection(NamedTuple):
    device: object
    source: int
    history: object
    generation: int
    snapshot: object
    key: tuple
    plan: bytes
    baseline: bytes
    decision: bytes
    depth: int
    dice: tuple


def dice_identity(report):
    return (report.dice_baseline, report.dice_trials, report.dice_outcomes, report.dice_checked, report.dice_worst)


def protected_risk(p):
    def cost(packed):
        return (int(bool(packed & (1 << 28))), packed >> 26 & 3, packed >> 16 & 1023,
                packed >> 8 & 255, packed & 255)

    def add(a, packed):
        if packed >= 1 << 29:
            return (2, 0, 0, 0, 0)
        return tuple(min(limit, x + y) for x, y, limit in zip(a, cost(packed), (1, 3, 1023, 255, 255)))

    actual = add((int(not p.alive), p.revived, p.lost, p.hits, p.shield_breaks), p.light_cost)
    if p.response:
        opening = (0, p.first_revived, p.first_lost, p.first_hits, p.first_shield_breaks)
        actual = max(actual, add(opening, p.response))
    return actual


def covered(p, depth):
    return bool(p.length and not p.reply_partial and not p.sampled_events
                and not p.model_unknown & ~(65 if p.boundary else 64)
                and (not p.split or p.span > 0 and p.samples == p.span)
                and (p.complete or not p.alive or p.boundary or p.covered >= depth))


def paid_before_draw(p):
    if not p.split:
        return True
    return bool(p.uses == 1 and 2 <= p.split <= p.length and 0 < p.span == p.samples and
                any(m.kind in (0, 1, 2, 5) for m in p.actions[:p.split - 1]))


def protects_window(report, p):
    """Check the known window or a matched immediate shield block."""
    z = report.baseline
    due = z.intact + 1
    if (not z.length or z.complete or z.uses or not z.lost or z.reply_partial
            or z.response or z.light_cost
            or not 1 <= due <= min(2, z.covered) or report.selection.zero_intact >= due
            or not p.length or not p.alive or p.uses != 1 or p.potion == DICE or p.before[0]
            or p.collected or p.first_pickups or p.reply_partial or p.response or p.light_cost
            or p.revived or p.first_hits or p.first_lost or p.first_revived
            or not 1 <= p.dose_at <= due
            or p.split and not 0 < p.span == p.samples):
        return False
    if p.first_shield_breaks and not (p.potion and p.first_shield_breaks == p.dose_at == 1
            and p.first_paid and p.split != 1 and not p.model_unknown & 8):
        return False
    if report.selection.forced_hit and z.first_lost and due == 1:
        until = min(p.intact, p.covered) if p.first_shield_breaks else p.safe_paid
        return bool(p.potion and min(2, z.covered) <= until <= p.turns)
    if not z.alive or covered(z, report.compared_depth):
        return False
    if p.first_shield_breaks:
        return (p.potion == SHIELD and p.intact >= p.covered >= z.covered
                and z.first_lost > 0 and not z.first_shield_breaks and z.split != 1
                and z.first_paid and not z.model_unknown & 8
                and (not z.split or 0 < z.span == z.samples)
                and bytes(p.actions[0]) == bytes(z.actions[0]))
    if not max(due + 1, z.covered) <= p.safe_paid <= p.turns:
        return False
    if p.potion:
        return p.dose_at == 1
    return 0 < next((n for n in p.before[1:p.split or p.length] if n), 0) < DICE


def comparable_relief(report, p):
    z, depth = report.baseline, report.compared_depth
    if not covered(z, depth):
        return False
    if p.complete:
        return True
    if z.complete and z.alive and not z.revived and protected_risk(z)[:2] == (0, 0):
        return False
    if p.covered >= min(z.turns, depth):
        return True
    return bool(p.wave_ready and not p.urgent and not p.collected and not any(protected_risk(p)[:4])
                and (p.clear or (p.first_kill and z.wave_ready and report.selection.forced_hit
                     and not report.selection.zero_intact)))


def authorization_reason(report, plan):
    """Recompute the eligibility gate from this search's frozen control."""
    if not plan.uses:
        return None if plan.potion or any(plan.before) else 0
    control = report.baseline
    depth = report.compared_depth
    if (control.uses or control.potion or any(control.before) or confirmed_unhurt(control)
            or not plan.alive or plan.uses < 1 or not report.selection.mixed_target):
        return None
    if plan.potion == DICE:
        if (not plan.length and plan.uses == 1 and control.length and not control.alive
                and 0 < report.dice_checked == report.dice_trials == report.dice_outcomes <= DICE_OUTCOME_LIMIT
                and report.dice_checked == report.selection.dice_reserved
                and DICE_DEATH <= report.dice_baseline < DICE_UNKNOWN and 0 <= report.dice_worst < DICE_DEATH):
            return 5
        return None
    if plan.checkpoint:
        s = report.selection
        first = plan.span if plan.split else 1
        if not (s.immediate and s.emergency and 0 < first <= 12
                and first <= s.rescue_outcomes <= 12 * first
                and s.rescue_outcomes + first + 2 <= s.rescue_checks
                and s.rescue_checks + s.lethal_checks <= report.review
                and control.length and not control.alive and control.turns == control.covered == 1
                and (not control.split or s.lethal_checks > 0 and 0 < control.span == control.samples)
                and not (control.model_unknown or control.sampled_events or control.revived
                         or control.reply_partial or control.response or control.light_cost)
                and 0 < plan.potion < DICE and plan.uses == plan.length == plan.turns == plan.covered == 1
                and (not plan.split or plan.split == 1 and plan.samples == first)
                and not (plan.revived or plan.first_revived or plan.collected or plan.model_unknown
                         or plan.sampled_events or plan.complete or plan.boundary or any(plan.before)
                         or plan.reply_partial or plan.response or plan.light_cost)):
            return None
        return 4
    risk = protected_risk(plan)
    full = covered(plan, depth) and not risk[0]
    if full and comparable_relief(report, plan):
        death, revives, loss, hits, _ = protected_risk(control)
        if death:
            return 2
        if revives and not risk[1]:
            return 3
        if (hits or loss) and not any(risk[1:4]):
            return 1
        if (plan.complete and control.complete and report.selection.forced_hit
                and not report.selection.zero_intact and control.first_lost
                and not (plan.first_lost or plan.first_hits or plan.first_revived)
                and plan.uses == 1 and plan.potion and not plan.collected
                and not risk[1] and risk[2] < loss):
            return 1
    if protects_window(report, plan):
        return 6
    if not report.selection.immediate:
        return None
    if not full:
        if (plan.length and 0 < plan.potion < DICE and plan.covered >= 1 and not plan.first_revived
                and paid_before_draw(plan) and not plan.reply_partial and plan.response < 1 << 26
                and plan.light_cost < 1 << 26 and (not control.alive or not covered(control, depth))):
            return 4
    elif (not covered(control, depth) and not plan.first_revived and not plan.revived
          and (plan.turns or plan.complete)):
        return 4
    return None


def bind_selection(device, report, row, key, data):
    held = key[3]
    if (data.board.bag_count != len(held) or data.board.bag_slots != row["potionSlots"]
            or any(data.board.stock[i] != held.count(name) for i, name in enumerate(POTION[1:], 1))):
        raise CudaUnavailable("inventory changed during search")
    best = report.best
    reason = authorization_reason(report, best)
    if reason is None or reason != report.selection.reason:
        raise CudaUnavailable("inconsistent item selection")
    if best.uses and reason != 5 and bytes(best) != bytes(report.relief):
        raise CudaUnavailable("selected route is not the current rescue")
    return CurrentSelection(device, id(report), device.history, device.generation, row, key, bytes(best), bytes(report.baseline),
                            bytes(report.selection), report.compared_depth,
                            dice_identity(report))


def valid_doses(plan, held):
    if (not 0 <= plan.length <= ACTION_CAP or not 0 <= plan.potion <= DICE or plan.uses < 0
            or not plan.potion and plan.before[0] or any(plan.before[plan.length:])):
        return False
    if plan.potion and (plan.uses < 1 or POTION[plan.potion] not in held):
        return False
    count = int(bool(plan.potion))
    pickups = 0
    remaining = list(held)
    if plan.potion:
        remaining.remove(POTION[plan.potion])
    for k, packed in enumerate(plan.before[:plan.length]):
        if packed >> 30:
            return False
        while packed:
            item = packed & 15
            if not 0 < item < DICE:
                return False
            if packed & 16:
                pickups += 1
                if ((k == 0 and not plan.potion) or not (plan.pickup_mask & (1 << item))
                        or not 1 <= plan.pickup_at <= k + 1 or pickups > plan.collected):
                    return False
            elif POTION[item] in remaining:
                remaining.remove(POTION[item])
            else:
                return False
            count += 1
            packed >>= 5
    # An observable policy can cost more than the representative branch.
    return (count <= plan.uses <= 1 + 6 * plan.length and
            (count == plan.uses or plan.split and plan.policy_commands >= plan.uses))


def item_allowed(report, plan, snapshot):
    chosen = getattr(report, "_selection", None)
    if chosen is None:
        return snapshot is None and not (plan.uses or plan.potion or any(plan.before))
    return bool(isinstance(chosen, CurrentSelection) and chosen.source == id(report) and chosen.snapshot is snapshot
                and chosen.device.generation == chosen.generation and chosen.device.history is chosen.history
                and chosen.key == snapshot_key(snapshot) and chosen.plan == bytes(plan) == bytes(report.best)
                and chosen.baseline == bytes(report.baseline) and chosen.decision == bytes(report.selection)
                and (not plan.uses or plan.potion == DICE or chosen.plan == bytes(report.relief))
                and chosen.depth == report.compared_depth
                and chosen.dice == dice_identity(report)
                and authorization_reason(report, plan) == report.selection.reason
                and valid_doses(plan, chosen.key[3]))


def guard_decision(report, snapshot=None):
    """A device result is valid only for this specific request and inventory."""
    saved, candidate = report.certified, report.best
    # Match retain_route on the device. Stable slot order only breaks
    # cold ties. For a freshly matched continuation every real cost, the
    # entire win and the current selection must still check out.
    continued = (candidate.continued and report.hybrid.checked and report.hybrid.warm
                 and not candidate.uses and not candidate.potion)
    order = finish_cost if continued else finish_order
    if saved.length and not saved.uses and confirmed_unhurt(saved) and (
            not confirmed_unhurt(candidate) or order(saved) < order(candidate)):
        if getattr(report, "_selection", None) is not None:
            raise CudaUnavailable("selected route conflicts with a saved zero-use finish")
        report.runner = candidate
        report.best = saved
    best = report.best
    if report.selection.advancing == 3 and not boss_window(best):
        raise CudaUnavailable("invalid local boss objective")
    s, control = report.selection, report.baseline
    checks = (s.escape_checks, s.rescue_checks, s.pressure_checks, s.lethal_checks)
    if min(checks) < 0 or sum(checks) > report.review:
        raise CudaUnavailable("local reviews missing from the shared budget")
    if s.advancing == 3 and best.checkpoint and s.stop != FOLLOW_BOSS and (
            not s.pressure_checks or s.pressure_checks < best.length or best.length != best.boss_reply
            or best.safe_paid != best.turns or best.turns != best.covered or best.model_unknown
            or best.split or best.collected or best.sampled_events or any(best.before[:best.length])
            or any(protected_risk(best)) or control.alive or control.turns <= control.covered
            or not control.model_unknown & (2 | 256)):
        raise CudaUnavailable("unverified boss prefix")
    if s.advancing == 4:
        direct = s.escape_turns == 2
        n = s.escape_branches
        if (not 1 <= n <= min(12, s.escape_checks) or s.stop or s.reason or report.repeated or s.immediate
                or not control.first_lost or not control.alive or control.complete or not control.covered
                or control.reply_partial or control.response or control.light_cost or covered(control, report.compared_depth)
                or not best.length or not best.checkpoint or not best.alive or best.complete or best.boundary
                or not 0 < best.safe_paid == best.turns == best.covered < s.escape_turns <= STANDARD_DEPTH
                or best.uses or best.potion or best.model_unknown or best.reply_partial or best.collected
                or best.sampled_events or any(best.before[:best.length]) or any(protected_risk(best))
                or (direct and (best.length != 1 or s.escape_checks < 2*n or best.samples != n
                                or best.split != int(n > 1) or (n > 1 and best.span != n)))
                or (not direct and (best.split or n < 2 or control.covered >= s.escape_turns))):
            raise CudaUnavailable("unverified contingent escape")
    if s.advancing == 2 and (not 1 <= best.safe_paid <= best.turns or best.uses
            or not best.length or best.checkpoint or best.actions[0].kind == 8
            or best.first_hits or best.first_lost or best.first_revived or best.first_shield_breaks
            or best.first_pickups or best.reply_partial or best.response or best.light_cost
            or best.split and not 0 < best.span == best.samples):
        raise CudaUnavailable("unverified escape")
    if not item_allowed(report, best, snapshot):
        raise CudaUnavailable("missing, inconsistent or stale combat selection")
    if not 0 < best.length <= ACTION_CAP and not (best.potion == DICE and best.length == 0):
        raise CudaUnavailable("unusable first command")
    if best.length and not 0 <= best.actions[0].kind < len(MOVE):
        raise CudaUnavailable("unsupported first action")
    return best


def irreversible_uncertain(result):
    p = result.best
    commits = p.potion or p.uses or p.first_hits or p.first_lost or p.first_shield_breaks or p.first_revived
    incomplete = (not p.complete or p.model_unknown or p.reply_partial or result.incomplete)
    return bool(commits and incomplete)


def scope_of(p):
    if not p.length:
        return "observeAgain" if p.potion == DICE else "missing"
    if (p.model_unknown & ~(65 if p.boundary else 64) or p.sampled_events or p.reply_partial
            or (p.split and not 0 < p.span == p.samples)):
        return "unresolved"
    if not p.alive:
        return "death"
    if p.complete:
        return "resolved"
    if p.boundary:
        return "observationBoundary"
    if p.checkpoint:
        return "verifiedPrefix"
    return "horizon"


def reroll_metrics(result):
    used = result.best.potion == DICE
    reservation = result.selection.dice_reserved
    if used:
        why = "allOutcomesSurvive"
    elif result.selection.stop in FOLLOW_STOPS or result.selection.stop == READY_BOSS:
        why = SEARCH_STOPS[result.selection.stop]
    elif result.selection.stop == READY_IMPACT:
        why = "immediateSafeKill"
    elif not result.selection.mixed_target:
        why = "zeroFinish"
    elif not result.dice_outcomes:
        why = "notApplicable"
    elif result.dice_outcomes > DICE_OUTCOME_LIMIT:
        why = "outcomeCapacity"
    elif not reservation:
        why = "insufficientBudget"
    elif result.dice_baseline >= DICE_UNKNOWN:
        why = "incompleteControl"
    elif result.best.alive:
        why = "survivingAlternative"
    elif result.dice_baseline < DICE_DEATH:
        why = "noImmediateDeath"
    elif result.dice_checked != result.dice_outcomes or result.dice_worst >= DICE_UNKNOWN:
        why = "incompleteOutcomes"
    elif result.dice_worst >= DICE_DEATH:
        why = "lethalOutcome"
    else:
        why = "missingControl"
    return {"mode": "policyReroll", "used": used, "reason": why, "paidHorizon": 1,
            "outcomes": result.dice_outcomes, "reserved": reservation, "checked": result.dice_checked,
            "baselineRisk": result.dice_baseline if reservation and (used or not result.best.alive
                                                                     or result.dice_baseline) else None,
            "worstRisk": result.dice_worst if result.dice_checked else None,
            "probabilities": "unknown", "requiresObservation": used}


def progress_distance(rank):
    """Worst supported arrival. Commands include free actions and doses."""
    if rank <= 0:
        return None
    paid, commands = divmod(rank, 512)
    return {"paid": paid, "commands": commands}


def progress_metrics(result):
    s, p = result.selection, result.best
    state = {0: "none", 1: "verified", -1: "unavailable", -2: "budget", -3: "notVerified"}
    return {"arrival": progress_distance(p.arrival), "firstKill": progress_distance(p.first_kill),
            "zeroControl": progress_distance(result.baseline.arrival),
            "forcedHit": bool(s.forced_hit), "nextWave": bool(p.wave_ready),
            "selectedEarlier": s.advancing == 1, "prefixOnly": bool(p.checkpoint),
            "commonSafeTurns": min(result.baseline.covered, p.safe_paid) if s.advancing == 2 else None,
            "localEscape": s.advancing in (2, 4), "safePaidTurns": p.safe_paid,
            "escapeReview": {"checks": s.escape_checks, "observations": s.escape_branches,
                             "safeThrough": s.escape_turns, "selected": s.advancing == 4},
            "survivalReview": {"checks": s.rescue_checks, "outcomes": s.rescue_outcomes,
                               "noItemChecks": s.lethal_checks,
                               "selected": bool(s.reason == 4 and p.checkpoint)},
            "bossPrefixChecks": s.pressure_checks,
            "targetsBoss": s.advancing == 3,
            "boss": ({"hpReduction": p.boss_damage, "hit": progress_distance(p.boss_at),
                      "replyByCommand": p.boss_reply, "safeThroughPaidTurn": 1 + p.boss_at // 512,
                      "threatAfterReply": bool(p.boss_threat)}
                     if boss_window(p) else None),
            "priorBound": progress_distance(s.bound), "replay": state.get(s.replay_status, "unknown"),
            "keptBound": bool(0 < p.arrival <= s.bound) if s.replay_status == 1 and s.bound else None}


def policy_metrics(result):
    s, z, best = result.selection, result.baseline, result.best
    return {
        "reason": REASONS[s.reason], "emergency": bool(s.emergency),
        "progress": progress_metrics(result),
        "execution": SEARCH_STOPS[s.stop],
        "scope": scope_of(best), "immediateLethal": bool(s.immediate),
        "zero": {"scope": scope_of(z), "survived": bool(z.alive) if z.length else None,
                 "turns": z.turns, "revivals": z.revived, "hits": z.hits, "hpLost": z.lost,
                 "shieldBreaks": z.shield_breaks, "coveredTurns": z.covered},
        "coveredTurns": best.covered,
        "longestZeroInjuryFree": s.zero_intact,
        "protectedDeadline": z.intact + 1 if s.reason == 6 else None,
        "outcomesRequired": result.dice_outcomes if best.potion == DICE else (best.span if best.split else 1),
        "outcomesChecked": result.dice_checked if best.potion == DICE else best.samples,
        "partialGroups": s.partial_groups,
        "omissionTrials": s.omissions, "deferralTrials": s.delays,
        "firstUseAfterProgress": best.delay if best.uses else None,
        "truncated": {"actionCapacity": s.action_limit, "doseCapacity": s.dose_limit,
                      "outcomeBudget": result.deferred, "uncoveredOpenings": max(0, result.first_available - result.first_covered),
                      "frontier": result.hybrid.truncated_at or None},
        "requiresNewSnapshot": True,
    }


def auto_metrics(result):
    x = result.extra
    h = result.hybrid
    # Only reply risk uses the packed encoding.
    cutoff_hp, cutoff_hits = dice_risk(x.cutoff) if x.flags & 128 else (x.cutoff, None)
    reasons = [name for bit, name in ((1,"damage"), (2,"shield"), (4,"exposedAtCutoff"),
               (8,"repetition"), (16,"eliteThreat"), (32,"kowaSmoke"), (64,"delayedCommitment"),
               (128,"replyBeyondCutoff"), (256,"nobunagaReply")) if x.flags & bit]
    return {
        "selection": policy_metrics(result),
        "routes": {key: getattr(result, key) for key in ("primary", "siblings", "review", "extension", "dice_trials")},
        "readbacks": result.readbacks,
        "stepCounts": {"primaryAndReview": result.transitions, "frontier": h.short_edges+h.mid_edges+h.long_edges,
                       "replay": result.risk.replayed, "drawAudit": x.draw_trials, "cutoff": x.checked},
        "hybrid": {
            "tier": h.tier, "routeLimit": result.budget, "mainTurns": h.nominal,
            "hardware": getattr(result, "hardware", None),
            "extensionTurns": MAIN_LIMIT, "dangerTurnLimit": 0,
            "mainMs": round(getattr(result, "main_ms", 0.0), 2),
            "initialStreamMs": getattr(result, "gpu_ms", None),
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
            "dangerEdges": 0, "scope": "frontier visits within the standard search"},
        "extraSearch": {"reasons": reasons, "seconds": round(getattr(result,"extra_seconds",0.0),4),
            **getattr(result, "extra_timing", {}),
            "irreversibleUncertain": irreversible_uncertain(result),
            # Keep zero counters read by older replay clients.
            "passes": 0, "transitions": 0,
            "cutoffReplyRisk": cutoff_hp, "cutoffReplyHits": cutoff_hits,
            "lightLayouts": x.layouts, "cutoffShieldCost": x.reply_shield,
            "drawKinds": x.draws, "drawOpenings": x.draw_roots, "drawRiskOpenings": x.draw_warnings,
            "drawChecks": x.draw_trials, "incompleteDrawOpenings": x.draw_partial,
            "incompleteLightTests": x.light_partial,
            "selectedDrawCost": reply_cost(result.best.response),
            "selectedLightCost": reply_cost(result.best.light_cost),
            "incompleteSelectedResponse": bool(result.best.reply_partial),
            "rechecked": x.checked, "productiveByTurn": x.next_due,
            "elites": x.elite, "lateProgress": bool(x.delayed),
            "baselineAttempts": x.first_attempts, "baselineBudget": x.first_budget,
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
        "pickedBy": (SEARCH_STOPS[result.selection.stop] if result.selection.stop else
                     REASONS[result.selection.reason] if result.selection.reason else
                     {1: "earlierProgress", 2: "localEscape", 3: "bossPressure",
                      4: "verifiedEscape"}[result.selection.advancing] if result.selection.advancing else "delayLimit" if h.stalled_guard in (2, 3)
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
        validate_snapshot(row)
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
        cuda.history.note_command(row, data, best)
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
                            "resolvedFight": scope_of(best) == "resolved", "waveBoundary": bool(best.boundary and not best.model_unknown & 512),
                            "modeledUnhurtWin": confirmed_unhurt(best),
                            "zeroUseUnhurtWin": "found" if confirmed_unhurt(best) and not best.uses else "notFound",
                            "commands": finish_cost(best)[2], "loads": finish_cost(best)[3],
                            "outcomeScope": scope_of(best),
                            "potion": POTION[best.potion], "projectedPotionHealing": best.potion_healing,
                            "consumablePlan": dose_schedule(best, data, row.get("turn")),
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
    analysis["submission"] = "CUDA Graph" if cuda.graph_exec else "CUDA kernels"
    if data.board.stock[DICE]:
        analysis["dice"] = reroll_metrics(result)
    report = f"F9 CUDA, {counts['evaluated']} plans, {elapsed:.3f} s."
    return "\n".join((*lines, "ANALYSIS " + json.dumps(analysis, separators=(",", ":")), "REPORT", report))


def write_plan(lines, depth, state, best, report=None, snapshot=None):
    if report is None or snapshot is None or not item_allowed(report, best, snapshot):
        raise CudaUnavailable("missing current authorization for combat command")
    labels = [move_label(state, best.actions[i]) for i in range(best.length)]
    special = SPECIAL_LABEL[SPECIAL.index(state.special)]
    for i, label in enumerate(labels):
        if best.used_special(i):
            labels[i] = f"{label} ({special})"
    # A forecast is metadata. The wire protocol carries exactly one commitment.
    if best.length and not best.potion:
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
        reason = REASONS[report.selection.reason] + ", recheck after use"
        lines.append(f"POTION {POTION[best.potion]} {reason}")
    return labels
