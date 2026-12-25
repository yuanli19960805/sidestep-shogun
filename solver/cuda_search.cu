// A self-contained device search. Host code marshals the board and reads back the choice.
enum { CELLS = 12, UNITS = 13, TILES = 10, RANGE = 24, ARENA_EFFECTS = 16, STACK = 3,
       DEPTH = 24, MAIN_LIMIT = 16, ACTIONS = 2 * DEPTH, LIMIT = 50000, HASH = 131072, ROUND_HASH = 16384 };
enum Move { WAIT, LEFT, RIGHT, FLIP, LOAD, FIRE, FACE_LEFT, FACE_RIGHT };
enum AttackKind { UNKNOWN, DIRECT, CHARGE, BACK_CHARGE, DASH, SHADOW_DASH, BACK_SHADOW_DASH,
    HAMMER, SMOKE, BO, SHADOW_KAMA, TURN, SAI, CROSSBOW, PATIENCE, LIGHTNING, SCAR,
    SUISEI, MIRROR, ORIGIN, TOSS, HOOK, CURSE_TILE, SUMMON, SHIELD_TILE, BARRICADE_TILE, DRAGON,
    TANEGASHIMA, TESSEN, HOOKBLADE, KUNAI, SIGNATURE, TRAP_TILE, BOMB_TILE, ALLIED_SHIELD,
    BOSS_SWAP, MIRROR_COPY, MAKU_TILE, WAVE_LEFT, WAVE_RIGHT, BARRAGE, EXPLOSION, NONLETHAL,
    CHAKRAM, KI_PUSH, MON, THORNS_TILE, TRIAD, PULSE, TWIN_DRAW,
    // Weapons Expanded 1701001..1701023, in AttackEnum order.
    JITTE, KUSARIGAMA, TONFA, NUNCHAKU, OTSUCHI, FUKIYA, OZUTSU, CRASH_LEAP, BACKSTEP,
    PLAYER_BOMB, SHINOBI_AXE, TILE_THROW, TILE_SWAP, GALE_SLASH, PLAYER_BARRICADE, TORCH,
    FROST_SHIELD, SKY_SHOT, CALTROPS, METSUBUSHI, CLAW, WAVE_PULSE, BACKFLIP };
enum Effect { PLAIN, CURSE, POISON, ICE, DOUBLE, PERFECT, SHOCKWAVE, BURN };
enum Kind { HERO, ASHIGARU, YARI, GUARDIAN, TWIN, ARCHER, SNIPER, CHARGER, STRIDER, GRAPPLER,
    SHADOW_DASHER, BLIGHT, SHINOBI, WARDEN, SUMMONER, WALL, DAISUKE, IWAO, REI, THORNS,
    PROGENY, SHIELDER, KABUKAI, SWAPPER, SHOGUN_SUMMONER, KOWA, STATUE, TWIN_MAIN, TWIN_SIDE,
    FUMIKO, BARU, IEYASU, HIDEYOSHI, NOBUNAGA, SATO, SHOGUN_ONE, SHOGUN_TWO, SOUL };
enum { HEAVY = 1, FREEZABLE = 2, QUICK = 4, REACTIVE = 8, INANIMATE = 16, DOUBLE_ELITE = 32,
    BOSS = 64, CORRUPTED = 128, CORRUPTED_ELITE = 256, HOVERING = 512, JITTE_PENDING = 1024, PLAYER_WALL = 2048,
    HEAVY_ELITE = 8192, WEAPONS_EXPANDED = 16384, UNKNOWN_COPY_PROFILE = 32768 };
enum Special { SWAP, SHOVE, THROW, PHASE, SWAP_TOSS, SHARP_TURN, ONI_LEAP, NO_SPECIAL };
enum Potion { NONE, HEAL, COOL, MASS_POISON, MASS_CURSE, SHIELD, REFLECT, FREEZE, DICE };
// Four basic moves, tile loads with queue replacements, and ordered volleys of up to three tiles.
enum { MAX_FIRST = 4 + TILES * (STACK + 1) + TILES * (TILES - 1) * (TILES - 1),
       POTION_ARMS = DICE + 1 };
enum { DICE_OUTCOME_LIMIT = 1024, REVIVAL_RISK = 1024, DEATH_RISK = 2048, UNKNOWN_RISK = 4096 };
enum Template { U_UNKNOWN, U_KATANA, U_SPEAR, U_SWIRL, U_ARROW, U_VOLLEY, U_CHARGE, U_HOOK,
    U_SHURIKEN, U_SMOKE, U_CURSE, U_SUMMON, U_EARTH, U_DASH, U_DRAGON, U_BACK_CHARGE, U_SHIELD, U_ALLIED_SHIELD,
    U_COPY_MIRROR, U_UNKNOWN_COPY, U_BOSS_SWAP, U_EXPLOSION, U_ORIGIN, U_TESSEN, U_TURN,
    U_HAMMER, U_TOSS, U_BARRICADE, U_PATIENCE, U_MIRROR, U_BOMB, U_WAVE_LEFT, U_WAVE_RIGHT,
    U_MAKU, U_BARRAGE, U_NAGIBOKU, U_TRIAD, U_PULSE, U_TETSUBO, U_TWIN_DRAW, U_SHADOW_DASH, U_COUNT };

struct Attack { int kind, value, first, direction, effect, target, count, offsets[RANGE]; };
struct Shot { int id, value, target, effect; };
enum { FREE_BLADE = 2, FRESH_FREE_COPY = -2 }; // Also worth placing in the queue before a paid action.
struct Tile { Shot shot; int charge, cooldown, free_play, base; };
// Tonfa and Frost Shield can coexist. Upper guard bits store the Tonfa tile index + 1.
enum { GUARD_TONFA = 1, GUARD_FROST = 2 };
struct Unit {
    int kind, cell, facing, hp, maximum, flags, action, shield, curse, poison, ice;
    int count, next, last, ai_wait, ai_full, moved, first_turn;
    int pattern, previous_pattern, ai_count, ai_act, ai_flag, phase, retaliation, retaliation_effect;
    int stun, burn, blind, guard, counter, counter_effect;
    Shot queue[STACK];
};
struct Trap { int cell, damage, effect, caltrop; };
struct Hazard { int damage, heals_boss, count, effect, arrows; unsigned long long groups[CELLS]; };
struct Board {
    Unit units[UNITS];
    Tile tiles[TILES];
    Trap traps[ARENA_EFFECTS];
    Hazard hazards[ARENA_EFFECTS];
    int count, cells, tiles_count, queued, queue[STACK];
    int special, swap_charge, swap_cooldown, two_way, shadow;
    int wave, held, last, won, wave_landed;
    int boosted, potions, trap_count, hazard_count, lights, lights_guessed, previous_hp, invalid, free_flip_used;
    int feather, coins;
    int scenario, chance_count, chance_span, first_span, unknown;
    int stock[9], drops[48], drop_count, bag_slots, bag_count, collected, picked_mask, uncertain_loot;
    int first_item, first_cell, acquired_value, opened_slot, spent_value, trade, consumptions, smoke_mask, statue_mode, statue_space;
    int copy_slot, copy_weight; // one-based physical tile in this rollout, mass of the first random copy
};
struct Input {
    Board board;
    Attack defs[96];
    int standard[U_COUNT], kinds[96];
    int sniper, close, backstab, mono, dynamic, friendly, collision, swap_damage, swap_poison;
    int reactive, triple, recharge, kobushi, chilling_combo, curse_combo, curse_swap, free_flip, overflow_guard;
    int central, chilling_blood, iron_skin, karma, mindfulness, mechanical_fixes, last_sato_tile;
};
struct MoveCode { int kind, a, b, c; };
struct Events {
    int lost, damage, kills, shields, exact, streak, heal, wasted, reload;
    int pending_ice, pending_curse, ice_picks, curse_picks, shield_breaks, revived, hero_tile, special_used, attack_id, blocked, hits;
};
struct Plan { MoveCode actions[ACTIONS]; int length, potion, lost, first_lost, clear, alive, score, shield_breaks,
                                        first_shield_breaks, revived, root, special_steps, special_high, progress, first_progress, continued, statue_value, statue_fell;
    int hits, first_hits, turns, uses, split, span, horizon, boundary, model_unknown, urgent, readiness, complete, samples, scenario_index;
    int collected, pickup_mask, pickup_at, pickup_cell, pickup_type, secondary, secondary_at, trade, stock_gain, first_pickups, potion_healing;
    int response, light_cost, reply_partial, first_revived;
    // During generation the same slot describes the public reveal at split.
    int mass;
    union { int clean_mass; unsigned reveal; };
    union { int hit_mass; int draw_mass; };
    int lost_mass;
    // Up to six ordered doses before an action. Five bits each, including
    // the projected-pickup flag. The live request commits one item only.
    unsigned before[ACTIONS];
};
struct Opening { MoveCode first; int seconds; };
struct Openings { Opening items[MAX_FIRST]; int count, pairs; };
// Rescue is a separate breadth search. Count edges, not another batch of rollouts.
struct RiskReport {
    int cause, roots, attempts, completed, depth, kept, discarded, uncertain, improved;
    int initial_alive, initial_hits, initial_lost, initial_shields, initial_revived, initial_uses;
    int initial_first_lost, initial_first_shields, wait_lost, wait_shields, peak, paired, width, replayed;
};
struct ExtraReport {
    int flags, target, rounds, active, attempts, completed, deepest, next_due;
    int improved, exposed, delayed, elite, cutoff, checked, partial, certified;
    int stable, settled;
    int layouts, reply_shield, width, pruned_lights;
    int draws, draw_roots, draw_warnings, draw_trials;
    int draw_partial, light_partial, light_audited;
    int first_budget, first_attempts, batches, bonus_unique, bonus_adopted, safety_rounds, safety_edges, safety_cuts;
};
struct HybridReport {
    int tier, requested, nominal, time_scale, idle, remaining, warm, checked, warm_lanes;
    int edges, selected, retained, merged, dominated, bounded, skipped, overflow, stochastic, invalid, avoided, unknown;
    int prefix_actions, prefix_paid, truncated_at, lost_at, deepest_turns, max_nodes, tier_ms;
    int short_edges, mid_edges, long_edges, scout_edges, potion_pairs, stalled_guard;
    int recovered, gaps, full_frontiers, triple_moves, big_moves;
};
struct Output {
    Plan best;
    int count, full, clear, dead, first_available, first_covered, pairs_available, pairs_covered, potions_covered;
    int dice_baseline, dice_outcomes, dice_checked, dice_worst;
    int budget, attempts, duplicates, transitions, primary, siblings, review, extension, bundles, deferred, finalists, rechecked, compared_depth, peak_depth, roots_truncated, beam_promotions, incomplete, repeated, dice_trials, first_candidates, second_candidates, discarded, staged, safe_groups, min_reviews, max_reviews;
    Plan runner;
    RiskReport risk;
    ExtraReport extra;
    HybridReport hybrid;
    Plan plans[LIMIT];
    int table[HASH], pair_table[HASH], roots_seen[MAX_FIRST * POTION_ARMS];
};

__device__ int lo(int a, int b) { return a < b ? a : b; }
__device__ int hi(int a, int b) { return a > b ? a : b; }
__device__ int mag(int a) { return a < 0 ? -a : a; }
__device__ bool inside(const Board& b, int c) { return c >= 0 && c < b.cells; }
__device__ bool named(const Input& p, int attack, int standard) {
    return attack >= 0 && p.kinds[attack] == p.kinds[p.standard[standard]];
}
__device__ bool on_board(const Unit& u) { return u.hp > 0 && !(u.flags & HOVERING); }
__device__ int at(const Board& b, int c) {
    for (int i = 0; i < b.count; ++i) if (on_board(b.units[i]) && b.units[i].cell == c) return i;
    return -1;
}
__device__ bool movable(const Board& b, int i) { return i >= 0 && !(b.units[i].flags & HEAVY); }
__device__ bool friendly_object(const Unit& u) { return u.kind == THORNS || (u.flags & PLAYER_WALL); }
// Armas.BarricadeStatusPatch also protects the enemy barricade, never Thorns.
__device__ bool protected_wall(const Board& b, const Unit& u) {
    return (u.flags & PLAYER_WALL) || (u.kind == WALL && (b.units[0].flags & WEAPONS_EXPANDED));
}
// Local play preference: never trade places with Baru's barricade toward
// the boss. Retreating through the same barricade is still allowed.
__device__ bool into_baru_wall(const Board& b, int i) {
    if (i<=0 || b.units[i].kind!=WALL || (b.units[i].flags & PLAYER_WALL)) return false;
    int wall=b.units[i].cell;
    for (int j=1;j<b.count;++j)
        if (b.units[j].kind==BARU && on_board(b.units[j]) &&
            (wall-b.units[0].cell)*(b.units[j].cell-wall)>0) return true;
    return false;
}
__device__ bool tank(const Board& b, int i) {
    if (b.units[i].kind != SWAPPER && b.units[i].kind != SHOGUN_SUMMONER) return false;
    for (int j = 1; j < b.count; ++j) if (b.units[j].hp > 0 && (b.units[j].flags & BOSS)) return true;
    return false;
}
__device__ int run(const Board& b, int cell, int dir) {
    while (inside(b, cell + dir) && at(b, cell + dir) < 0) cell += dir;
    return cell;
}
__device__ int targets(const Board& b, int who, const Attack& a, int* out) {
    int n = 0;
    for (int j = 0; j < a.count; ++j) {
        int i = at(b, b.units[who].cell + b.units[who].facing * a.offsets[j]);
        if (i < 0) continue;
        out[n++] = i;
        if (a.first) break;
    }
    return n;
}
__device__ bool reaches(const Board& b, int who, const Attack& attack, int target) {
    const Unit& actor = b.units[who];
    for (int j = 0; j < attack.count; ++j) {
        int occupant = at(b, actor.cell + actor.facing * attack.offsets[j]);
        if (occupant == target) return true;
        if (occupant >= 0 && attack.first)
            return attack.kind == HAMMER && b.units[target].cell == actor.cell - actor.facing;
    }
    return false;
}
// The Twins' unrevealed frontal draw is one attack, with its most damaging viable hit for the forecast.
__device__ int twin_draw(const Input& p, const Board& b, int who, int target) {
    int chosen = -1;
    int damage = -1;
    const int draw[] = {U_TETSUBO, U_SPEAR, U_SWIRL, U_HAMMER};
    int count = b.units[who].flags & CORRUPTED ? 4 : 3;
    for (int i = 0; i < count; ++i) {
        int id = p.standard[draw[i]];
        const Attack& attack = p.defs[id];
        if (attack.value > damage && reaches(b, who, attack, target)) {
            chosen = id;
            damage = attack.value;
        }
    }
    return chosen;
}
// ChillingComboSkill.ComboKill and ComboCurseSkill.ComboKill select one living
// eligible enemy. A non-freezable target can consume the roll. Give each successor
// its own selector; the planner must close the group before admitting the line.
__device__ void combo_status(Board& b, bool ice, int& pending, int& picks) {
    unsigned eligible = 0;
    for (int i = 1; i < b.count; ++i) {
        const Unit& enemy = b.units[i];
        if (on_board(enemy) && (ice ? enemy.ice <= 1 : !enemy.curse)) eligible |= 1u << i;
    }
    pending = (int)eligible;
    int size = __popc(eligible);
    if (!size) return;
    int chosen = 0;
    if (size > 1) {
        chosen = b.scenario % size;
        b.scenario /= size;
        if (!b.chance_count) b.first_span = size;
        ++b.chance_count;
        b.chance_span = b.chance_span > 2147483647 / size ? 2147483647 : hi(1, b.chance_span) * size;
    }
    while (chosen-- > 0) eligible &= eligible - 1u;
    int index = __ffs((int)eligible) - 1;
    Unit& enemy = b.units[index];
    ++picks;
    if (protected_wall(b, enemy)) return; // The immune target still consumes the roll.
    if (!ice) enemy.curse = 1;
    else if (enemy.flags & FREEZABLE) {
        enemy.stun = enemy.burn = 0;
        enemy.ice = 4;
        enemy.action = WAIT;
    }
}

__device__ void spawn(Board& b, int kind, int cell, int hp, int flags) {
    if (b.count == UNITS) { b.invalid = 1; return; }
    Unit unit = {};
    unit.kind = kind;
    unit.cell = cell;
    unit.facing = b.units[0].cell > cell ? 1 : -1;
    unit.hp = unit.maximum = hp;
    unit.flags = flags;
    unit.next = unit.last = unit.ai_wait = unit.ai_full = -1;
    unit.pattern = unit.previous_pattern = unit.ai_count = unit.ai_act = unit.ai_flag = -1;
    unit.first_turn = 1;
    b.units[b.count++] = unit;
}
__device__ void end_boss(Board& b, Events& e) {
    b.won = 1;
    for (int i = 1; i < b.count; ++i) {
        Unit& enemy = b.units[i];
        if (enemy.hp > 0 && !(enemy.flags & (BOSS | INANIMATE)) &&
            enemy.kind != SWAPPER && enemy.kind != SHOGUN_SUMMONER &&
            !(b.statue_mode && enemy.kind == SUMMONER)) {
            ++e.kills;
            e.damage += enemy.hp;
        }
        enemy.hp = 0;
    }
}

// PotionPickup is collected on a player overlap. A stationary free slot may
// accept a pickup too. A cell crossed by an arc or teleport is never promised.
// The next real commitment is always gated on a fresh observed inventory.
__device__ int stock_value(const Board& b,int type) {
    const Unit& h=b.units[0];
    int utility= type==HEAL ? (h.hp<=2 && h.maximum>h.hp ? 19 : h.maximum-h.hp>=3 ? 13 : 7) :
                 type==FREEZE ? 15 : type==SHIELD ? 12 : type==COOL ? 9 :
                 type==MASS_POISON ? 8 : type==MASS_CURSE ? 7 : type==DICE ? 5 : 4;
    return hi(2,utility-2*hi(0,b.stock[type]-1));
}
__device__ int target_distance(const Board& b,int type) {
    int nearest=CELLS+1;
    for (int i=0;i<b.drop_count;++i) {
        int code=b.drops[i];
        if (code>0 && (code>>4)==type) nearest=lo(nearest,mag((code&15)-b.units[0].cell));
    }
    return nearest;
}
__device__ void collect_here(Board& b) {
    if (!b.drop_count || b.units[0].hp<=0 || b.bag_count>=b.bag_slots) return;
    int cell=b.units[0].cell;
    while (b.bag_count<b.bag_slots) {
        int index=-1, matches=0, type=0;
        for (int i=0;i<b.drop_count;++i) {
            int code=b.drops[i];
            if (code<=0 || (code&15)!=cell) continue;
            ++matches;
            int candidate=code>>4;
            if (index<0 || candidate>DICE || (type<=DICE && stock_value(b,candidate)<stock_value(b,type))) {
                index=i; type=candidate;
            }
        }
        if (index<0) break;
        if (type>DICE) { b.drops[index]=0; b.unknown|=64; ++b.bag_count; continue; }
        // Contact timing is physical. A stack contested by the last free slot is not
        // guaranteed to yield any particular type; retain an explicit unknown flag.
        if (matches>b.bag_slots-b.bag_count) {
            for (int i=0;i<b.drop_count;++i) if (b.drops[i]>0 && (b.drops[i]&15)==cell &&
                                                     (b.drops[i]>>4)!=type) b.uncertain_loot|=1<<type;
        }
        b.drops[index]=0;
        b.unknown|=64;
        ++b.stock[type]; ++b.bag_count; ++b.collected;
        b.potions|=1<<type; b.picked_mask|=1<<type;
        if (b.first_item==0) { b.first_item=type; b.first_cell=cell; }
        b.acquired_value+=stock_value(b,type);
        if (b.opened_slot>0 && !b.trade && !(b.uncertain_loot&(1<<type)) &&
            stock_value(b,type)>=b.opened_slot+2) {
            b.trade=1;
            b.opened_slot=-type; // credited replacement is still held
        }
    }
}
__device__ int pickup_goal(const Board& b,int lane) {
    if (!b.drop_count || b.bag_count>=b.bag_slots) return 0;
    int selected=0, seen=0;
    for (int j=0;j<b.drop_count;++j) if (b.drops[j]>0) {
        int type=b.drops[j]>>4;
        if (type>DICE) continue;
        if (type==HEAL && (b.units[0].hp<=3 || (lane%3)!=0)) return type;
        if ((lane%(++seen))==0) selected=type;
    }
    return selected;
}
__device__ int approach_value(const Board& before,const Board& after,int seek) {
    if (!seek || !before.drop_count || (before.picked_mask&(1<<seek))) return 0;
    if (after.picked_mask&(1<<seek)) return 500;
    if (after.bag_slots<=after.bag_count) return -60;
    int delta=target_distance(before,seek)-target_distance(after,seek);
    return 96*delta;
}

__device__ int heal_hero(const Input& p, Board& b, int amount) {
    Unit& hero = b.units[0];
    if (hero.hp <= 0) return 0;
    int healed = lo(amount, hero.maximum - hero.hp);
    hero.hp += healed;
    if (p.overflow_guard && healed < amount) { hero.guard &= ~GUARD_FROST; hero.shield = 1; }
    return healed;
}
__device__ void freeze(Unit& target) {
    if (target.flags & FREEZABLE) {
        target.stun = target.burn = 0;
        target.ice = 4;
        target.action = WAIT;
    }
}
__device__ void hit_effect(const Input& p, Board& b, int who, int to, int effect, Events& e);
__device__ void hit(const Input& p, Board& b, int who, int to, int power, int start,
                    bool directional, bool collision, bool mono, Events& e, bool nonlethal = false, bool axe_object = false, bool synergy = true);
__device__ void apply_hit(const Input& p, Board& b, int who, int to, int power, int start,
                          bool directional, bool collision, bool mono, Events& e, bool nonlethal, bool axe_object, bool synergy) {
    Unit& target = b.units[to];
    if (target.hp <= 0) return;
    if (target.kind == NOBUNAGA && b.lights >= 0 && !(b.lights & (1 << target.cell))) return;
    // TonfaRuntime.BeforeDamage runs before the native shield test. Frost Shield
    // temporarily replaces a native shield. Both allow post-hit enchants to resolve.
    bool miss = who > 0 && b.units[who].blind && !collision && e.attack_id > 0 && b.units[who].hp > 0;
    // The other body supplies direction only on real collision hits.
    // Traps and shockwaves have no contact origin and bypass this guard.
    bool contact=collision && start<0;
    int incoming=contact ? -1-start : who;
    if (target.guard && incoming>=0 && (contact || (!collision && e.attack_id && b.units[incoming].hp>0))) {
        bool counter = !contact && e.attack_id < 0;
        int id = contact ? p.standard[U_TURN] : e.attack_id-1;
        int kind = contact ? TURN : counter ? TONFA : p.defs[id].kind;
        bool overhead = named(p, id, U_VOLLEY) || kind == TRIAD || kind == SCAR || kind == SKY_SHOT;
        bool adjacent = b.units[incoming].cell == target.cell + target.facing;
        bool swap = kind == SMOKE;
        // Smoke swaps caster/target. Shadow dash keeps the caster's initial side.
        int origin = swap || kind == SHADOW_DASH || kind == BACK_SHADOW_DASH ? start : b.units[incoming].cell;
        int recipient = swap ? b.units[incoming].cell : target.cell;
        if (overhead || (origin - recipient) * target.facing > 0) {
            if ((target.guard & GUARD_TONFA) && (!miss || (adjacent && power > 0))) {
                int source = target.guard >> 2;
                target.guard &= GUARD_FROST;
                // Agent.ReceiveAttack checks Curse before Tonfa's patch point.
                if (!miss && power > 0 && !target.shield && !target.guard) target.curse = 0;
                if (adjacent && !counter) {
                    int original = e.attack_id, precise = e.exact;
                    e.attack_id = -1; // TonfaCounter: blockable, never countered back.
                    int strikes = target.counter_effect == DOUBLE ? 2 : 1;
                    for (int j = 0; j < strikes && b.units[incoming].hp > 0 && target.hp > 0; ++j) {
                        hit(p, b, to, incoming, target.counter, target.cell, true, false, false, e);
                        hit_effect(p, b, to, incoming, target.counter_effect, e);
                    }
                    e.attack_id = original;
                    if (!to && source > 0 && target.counter_effect == PERFECT && e.exact > precise)
                        b.tiles[source - 1].charge = b.tiles[source - 1].cooldown;
                }
                if (miss) e.blocked = to + 1;
                return;
            }
            if (!miss && (target.guard & GUARD_FROST) && kind != SHINOBI_AXE) {
                target.guard &= ~GUARD_FROST;
                // DIRECT covers Katana, BackStrike, Spear, Swirl, Tetsubo, Arrow, Shuriken, Volley, Earth.
                bool arrow = named(p, id, U_ARROW) || named(p, id, U_SHURIKEN);
                bool melee = (kind == DIRECT && !arrow && !overhead && !named(p, id, U_EARTH)) ||
                    kind == CHARGE || kind == BACK_CHARGE || kind == HAMMER || kind == BO || kind == SAI ||
                    kind == SHADOW_DASH || kind == BACK_SHADOW_DASH || kind == SHADOW_KAMA || kind == DRAGON ||
                    kind == TESSEN || kind == PATIENCE || kind == NONLETHAL || kind == CLAW || kind == NUNCHAKU ||
                    kind == JITTE || kind == OTSUCHI || kind == KUSARIGAMA || kind == GALE_SLASH ||
                    kind == TORCH || kind == TONFA || kind == HOOKBLADE || kind == TWIN_DRAW;
                bool projectile = arrow || kind == KUNAI || kind == CROSSBOW || kind == SUISEI ||
                    kind == HOOK || kind == FUKIYA || kind == OZUTSU || kind == CHAKRAM || kind == TANEGASHIMA;
                if (melee || (adjacent && projectile)) freeze(b.units[incoming]);
                return;
            }
        }
    }
    if (miss) { e.blocked = to + 1; return; }
    if (to == 0 && !target.shield && incoming > 0 && p.karma && power > 0) {
        hit(p, b, -1, incoming, power, 0, false, collision, false, e, nonlethal);
        if (target.hp <= 0) return;
    }
    // A statue's summoner dies with its master. Retain real HP, poison,
    // collision and combo effects but don't farm its HP for search progress.
    bool scores_as_enemy = !tank(b, to) && !friendly_object(target) &&
                           !(b.statue_mode && target.kind == SUMMONER);
    if (target.shield) {
        target.shield = 0;
        if (to == 0) ++e.shield_breaks;
        if (who == 0 && scores_as_enemy) ++e.shields;
        return;
    }
    if (who == 0 && !collision && synergy) {
        int distance = mag(b.units[0].cell - target.cell);
        power += distance >= 4 ? p.sniper : 0;
        power += distance == 1 && b.units[0].cell == start ? p.close : 0;
        power += to > 0 && b.units[0].cell == start && start == (b.cells - 1) / 2 ? p.central : 0;
        power += mono ? p.mono : 0;
        power += to > 0 && directional && (start - target.cell) * target.facing < 0 ? p.backstab : 0;
        power += b.boosted ? p.dynamic : 0;
    } else if (who > 0 && to > 0 && !collision &&
               !((b.units[who].flags | target.flags) & INANIMATE)) power += p.friendly;
    if (to == 0 && p.iron_skin && power > 1) --power;
    if (target.curse && power > 0) {
        power *= 2;
        target.curse = 0;
    }
    if (nonlethal) power = lo(power, target.hp - 1);
    if (who == 0 && power == target.hp) ++e.exact;
    if (axe_object) power = hi(power, target.hp);
    int damage = lo(target.hp, power);
    target.hp -= damage;
    if (to == 0) {
        if (damage > 0) ++e.hits;
        e.lost += damage;
        if (damage && target.hp > 0) {
            if (p.reactive) { target.guard &= ~GUARD_FROST; target.shield = 1; }
            if (p.chilling_blood) for (int i = 1; i < b.count; ++i)
                if (on_board(b.units[i])) freeze(b.units[i]);
        }
        if (!target.hp && b.feather) {
            b.feather = 0;
            target.maximum = (target.maximum + 1) / 2;
            target.hp = target.maximum;
            ++e.revived;
        }
        return;
    }
    if (scores_as_enemy) e.damage += damage;
    if (target.hp <= 0) {
        for (int i = 0; i < b.tiles_count; ++i) {
            Shot& tile = b.tiles[i].shot;
            if (e.hero_tile != i + 1 && p.defs[tile.id].kind == CHAKRAM) tile.value = lo(9, tile.value + 1);
        }
        // Copied Chakrams listen to the same EnemyDied event as the player's.
        for (int i = 1; i < b.count; ++i) {
            Unit& owner = b.units[i];
            if (owner.hp <= 0 || (owner.kind != SATO && owner.kind != KABUKAI)) continue;
            for (int k = 0; k < owner.count; ++k) {
                Shot& tile = owner.queue[k];
                if (p.defs[tile.id].kind == CHAKRAM && !(i == who && e.attack_id == tile.id + 1))
                    tile.value = lo(9, tile.value + 1);
            }
        }
        if (!friendly_object(target)) {
            bool other_enemy = false;
            for (int i = 1; i < b.count; ++i)
                other_enemy |= on_board(b.units[i]) && !friendly_object(b.units[i]);
            if (!other_enemy) for (int i = 1; i < b.count; ++i)
                if (friendly_object(b.units[i])) b.units[i].hp = 0;
        }
    }
    if (target.hp > 0 && target.kind != TWIN_SIDE) {
        if (damage && (target.flags & REACTIVE)) { target.guard &= ~GUARD_FROST; target.shield = 1; }
        return;
    }
    if (target.hp <= 0 && scores_as_enemy) ++e.kills;
    if (target.hp <= 0 && !(target.flags & INANIMATE)) {
        ++e.streak;
        // A kill from enemy crossfire, a counter or a special move also
        // triggers KobushiCombo. After a volley the spent tiles are in hand.
        // During the volley hero_move handles the current tile separately.
        if (p.kobushi && e.streak>=2 && !e.hero_tile) {
            int in_queue=0;
            for (int k=0;k<b.queued;++k) in_queue|=1<<b.queue[k];
            for (int j=0;j<b.tiles_count;++j) if (!(in_queue&(1<<j)))
                b.tiles[j].charge=b.tiles[j].cooldown;
        }
        if (p.triple && e.streak >= 3) e.heal += heal_hero(p, b, 1);
        if (e.streak >= 2 && p.chilling_combo) combo_status(b, true, e.pending_ice, e.ice_picks);
        if (e.streak >= 2 && p.curse_combo) combo_status(b, false, e.pending_curse, e.curse_picks);
    }
    if (target.hp <= 0 && (target.flags & CORRUPTED_ELITE)) spawn(b, PROGENY, target.cell, 1, FREEZABLE);
    if (target.kind == TWIN_SIDE) {
        for (int i = 1; i < b.count; ++i) {
            Unit& main = b.units[i];
            if (main.kind == TWIN_MAIN && main.hp > 0) {
                main.hp = hi(0, main.hp - damage);
                if (main.hp == 0) { ++e.kills; end_boss(b, e); }
                break;
            }
        }
        if (target.hp > 0 && damage && (target.flags & REACTIVE)) { target.guard &= ~GUARD_FROST; target.shield = 1; }
    } else if (target.hp <= 0 && target.kind == SHOGUN_ONE) {
        // ShogunPhase1Boss.ProcessTurn replaces the boss before EndOfCombat.
        // Re-read phase two at the boundary. Retiring summons are not combo kills.
        b.unknown |= 16;
        b.wave_landed = 1;
        for (int i = 1; i < b.count; ++i) if (!(b.units[i].flags & BOSS)) b.units[i].hp = 0;
    } else if (target.hp <= 0 && (target.flags & BOSS)) end_boss(b, e);
    if (damage && target.hp <= 0 && target.kind == WARDEN) {
        for (int d = -1; d <= 1; ++d) {
            int adjacent = at(b, target.cell + d);
            if (adjacent >= 0) hit(p, b, to, adjacent, 2, target.cell, false, false, false, e);
        }
    }
}
__device__ void hit(const Input& p, Board& b, int who, int to, int power, int start,
                    bool directional, bool collision, bool mono, Events& e, bool nonlethal, bool axe_object, bool synergy) {
    // A blind adjacent miss can still trigger TonfaRuntime.CounterBlindMiss.
    if (who > 0 && b.units[who].blind && !collision && e.attack_id > 0 && b.units[who].hp > 0) {
        apply_hit(p, b, who, to, power, start, directional, collision, mono, e, nonlethal, axe_object, synergy);
        return;
    }
    const Unit& target = b.units[to];
    bool retaliate = false;
    if (who > 0 && target.kind == THORNS && target.hp > 0) {
        const Unit& attacker = b.units[who];
        retaliate = attacker.kind != SOUL && mag(attacker.cell - target.cell) == 1;
        if (attacker.kind == SOUL) for (int i = 0; i < attacker.count; ++i)
            retaliate |= p.defs[attacker.queue[i].id].kind == TRIAD;
    }
    apply_hit(p, b, who, to, power, start, directional, collision, mono, e, nonlethal, axe_object, synergy);
    if (retaliate && b.units[who].hp > 0) {
        hit(p, b, -1, who, target.retaliation, 0, false, false, false, e);
        hit_effect(p, b, -1, who, target.retaliation_effect, e);
    }
}
__device__ void push(const Input& p, Board& b, int who, int to, int dir, Events& e) {
    b.units[to].cell = run(b, b.units[to].cell, dir);
    int behind = at(b, b.units[to].cell + dir);
    if (behind < 0) return;
    hit(p, b, who, behind, 1 + (behind ? p.collision : 0), -1-to, false, true, false, e);
    if (b.units[to].hp > 0) hit(p, b, who, to, 1 + (to ? p.collision : 0), -1-behind, false, true, false, e);
}
__device__ bool recoil(const Input& p, Board& b, int who, int to, int dir, Events& e) {
    Unit& target = b.units[to];
    int cell = target.cell + dir;
    if (!inside(b, cell)) return false;
    int obstacle = at(b, cell);
    if (obstacle < 0) {
        if (target.hp > 0) target.cell = cell;
        return target.hp > 0;
    }
    hit(p, b, who, obstacle, 1 + (obstacle ? p.collision : 0), -1-to, false, true, false, e);
    if (target.hp > 0) hit(p, b, who, to, 1 + (to ? p.collision : 0), -1-obstacle, false, true, false, e);
    return true;
}
__device__ void hit_effect(const Input& p, Board& b, int who, int to, int effect, Events& e) {
    if (e.blocked == to + 1) { e.blocked = 0; return; }
    Unit& other = b.units[to];
    if (other.hp > 0 && effect == BURN) { other.ice = 0; other.burn = 3; }
    if (effect != SHOCKWAVE && protected_wall(b, other)) return;
    if (other.hp > 0) {
        if (effect == CURSE) other.curse = 1;
        if (effect == POISON) other.poison = to ? 3 : 2; // HeroPoisonDurationPatch
        if (effect == ICE && (other.flags & FREEZABLE)) {
            freeze(other);
            if (!to) other.ice = 2; // EnemyDebuffs.ApplyIce (Frost Shield uses exact duration instead)
        }
    }
    if (effect != SHOCKWAVE) return;
    int chain[UNITS], count = 0;
    for (int direction = -1; direction <= 1; direction += 2)
        for (int cell = other.cell + direction; inside(b, cell); cell += direction) {
            int i = at(b, cell);
            if (i <= 0) break;
            chain[count++] = i;
        }
    if (!count) return;
    hit(p, b, who, to, 1, 0, false, true, false, e);
    for (int j = 0; j < count; ++j) hit(p, b, who, chain[j], 1, 0, false, true, false, e);
}
__device__ bool can_step(const Board& b, int dir);
__device__ bool move_hero(const Input& p, Board& b, int dir, Events& e, bool mono=false);
__device__ void strike_cell(const Input& p, Board& b, int who, int cell, int damage, bool heals_boss, Events& e) {
    int target = inside(b, cell) ? at(b, cell) : -1;
    if (target < 0) return;
    Unit& agent = b.units[target];
    if (heals_boss && (agent.flags & BOSS)) agent.hp = lo(agent.maximum, agent.hp + damage);
    // CorruptionAttackCombatTask.AttackInCell and Bomb.Explode use a non-collision Hit.
    else hit(p, b, who, target, damage, 0, false, false, false, e);
}
__device__ unsigned long long add_cell(const Board& b, unsigned long long group, int cell) {
    if (!inside(b, cell)) return group;
    int shift = 0;
    while ((group >> shift) & 15) shift += 4;
    return group | ((unsigned long long)(cell + 1) << shift);
}
__device__ void add_hazard(Board& b, const Hazard& hazard) {
    if (!hazard.count) return;
    if (b.hazard_count == ARENA_EFFECTS) { b.invalid = 1; return; }
    b.hazards[b.hazard_count++] = hazard;
}
__device__ void strike_hazards(const Input& p, Board& b, int previous, Events& e) {
    int to = 0;
    for (int i = 0; i < b.hazard_count; ++i) {
        Hazard& hazard = b.hazards[i];
        if (hazard.count<=0) continue;
        if (i < previous) {
            if (hazard.arrows && hazard.count == 1) {
                // Random targeting is hidden. Only credit damage with a unique legal target.
                int only = -1;
                for (int j = 1; j < b.count; ++j) if (on_board(b.units[j]) && !(b.units[j].flags & PLAYER_WALL)) {
                    if (only >= 0) { b.unknown|=256; only = -1; break; }
                    only = j;
                }
                if (only > 0) for (int j = 0; j < hazard.arrows && b.units[only].hp > 0; ++j) {
                    hit(p, b, 0, only, 1, b.units[0].cell, false, false, false, e);
                    hit_effect(p, b, 0, only, hazard.effect, e);
                }
            }
            // Snapshot and fuse storage use grid order. Bomb.Explode and
            // PlayerBomb hit the center first, then the left and right cells.
            unsigned long long blast = hazard.groups[0];
            if (!hazard.heals_boss && !hazard.arrows && (blast >> 4) &&
                ((blast >> 8) || (blast & 15) != 1)) {
                blast = (blast & ~255ULL) | ((blast & 15) << 4) | ((blast >> 4) & 15);
            }
            for (unsigned long long cells = blast; cells; cells >>= 4) {
                int cell = (cells & 15) - 1;
                int target = at(b, cell);
                strike_cell(p, b, -1, cell, hazard.damage, hazard.heals_boss, e);
                if (target >= 0 && hazard.effect) hit_effect(p, b, -1, target, hazard.effect, e);
            }
            --hazard.count;
            for (int j = 0; j < hazard.count; ++j) hazard.groups[j] = hazard.groups[j + 1];
        }
        if (hazard.count) b.hazards[to++] = hazard;
    }
    b.hazard_count = to;
}
__device__ void record_cells(const Board& b, int* cells) {
    for (int i = 0; i < UNITS; ++i) cells[i] = i < b.count && on_board(b.units[i]) ? b.units[i].cell : -1;
}
__device__ void spring_traps(const Input& p, Board& b, const int* before, Events& e) {
    for (int i = 0; i < b.trap_count; ) {
        Trap trap = b.traps[i];
        int target = at(b, trap.cell);
        if (target < 0 || (target == 0) != (trap.caltrop == 2) || before[target] == trap.cell) {
            ++i;
            continue;
        }
        --b.trap_count;
        for (int j = i; j < b.trap_count; ++j) b.traps[j] = b.traps[j + 1];
        int source = trap.caltrop == 2 ? -1 : 0;
        hit(p, b, source, target, trap.damage, 0, false, true, false, e);
        hit_effect(p, b, source, target, trap.effect, e);
    }
}
// MakibishiRuntime.BeginRush cancels Charge, Dash and Shadow Dash at the
// nearest unoccupied hostile caltrop. The caller then triggers the cell's traps.
__device__ bool intercept_caltrops(Board& b, int who, int start, int dir) {
    Unit& actor = b.units[who];
    bool intercepted = false;
    for (int j = 0; j < b.trap_count; ++j) {
        int cell = b.traps[j].cell;
        if (b.traps[j].caltrop != (who ? 1 : 2) || (cell - start) * dir <= 0 ||
            (cell - actor.cell) * dir > 0 || (cell != actor.cell && at(b, cell) >= 0)) continue;
        actor.cell = cell;
        intercepted = true;
    }
    return intercepted;
}
// The hero keeps the room identity while Sato is offstage (acts 2 and 4).
// No live actor except inanimate objects also triggers SatoBoss.ProcessTurn.
enum { SATO_ROOM = 4096 };
__device__ void sato_intermission(Board& b) {
    if (!(b.units[0].flags & SATO_ROOM) || b.won || b.units[0].hp <= 0) return;
    for (int i = 1; i < b.count; ++i)
        if (b.units[i].hp > 0 && !(b.units[i].flags & INANIMATE)) return;
    b.unknown |= 16;
    b.wave_landed = 1;  // stop before a new layout is sampled
}
__device__ void sato_unresolved(Board& b) {
    b.unknown |= 4 | 256;
    b.wave_landed = 1;  // refresh before making another decision
}
// At a summon, the first-target shot is already public but the spawn cell is not.
// Among equal-risk lines prefer open cells between the hero and the statue.
// A body blocking the only exit before a wave can make a dodge impossible.
// Do not add an imaginary blocker to the simulation or reduce predicted damage.
__device__ int statue_space_at_summon(const Input& p,const Board& b) {
    const Unit& h=b.units[0];
    int space=0;
    for (int j=1;j<b.count;++j) {
        const Unit& a=b.units[j];
        if (a.kind!=STATUE || !on_board(a)) continue;
        bool shot=false;
        for (int k=0;k<=a.count;++k) {
            int id=k<a.count ? a.queue[k].id : (a.action==LOAD ? a.next : -1);
            if (id>=0 && (named(p,id,U_ARROW) || p.defs[id].kind==KUNAI) && reaches(b,j,p.defs[id],0)) shot=true;
        }
        if (shot) space=lo(5,mag(a.cell-h.cell)-1);
    }
    for (int j=0;j<b.hazard_count;++j) {
        const Hazard& z=b.hazards[j];
        if (z.count<2 || !z.damage) continue;
        for (unsigned long long c=z.groups[1];c;c>>=4) if ((int)(c&15)==h.cell+1) {
            int exits=0;
            for (int d=-1;d<=1;d+=2) if (inside(b,h.cell+d) && at(b,h.cell+d)<0) ++exits;
            if (exits<=1) return -8;
        }
    }
    return space;
}
// A summon occurs before the next player decision. A fresh unit may
// intercept a queued projectile, but its type and future movement are hidden.
// Use all empty cells as a superset of the legal Wave spawn positions.
// Only stop when every such cell currently lies in the projectile's path.
__device__ bool statue_spawn_boundary(const Input& p,const Board& b) {
    unsigned open=0;
    for (int c=0;c<b.cells;++c) if (at(b,c)<0) open|=1u<<c;
    if (!open) return false;
    for (int i=1;i<b.count;++i) {
        const Unit& boss=b.units[i];
        if (boss.kind!=STATUE || !on_board(boss) || boss.action==FIRE) continue;
        for (int j=0;j<=boss.count;++j) {
            int id=j<boss.count ? boss.queue[j].id : (boss.action==LOAD ? boss.next : -1);
            if (id<0) continue;
            const Attack& shot=p.defs[id];
            if (!shot.first || !(named(p,id,U_ARROW) || named(p,id,U_SHURIKEN) ||
                                 named(p,id,U_HOOK) || shot.kind==KUNAI)) continue;
            unsigned path=0;
            for (int k=0;k<shot.count;++k) {
                int c=boss.cell+boss.facing*shot.offsets[k];
                if (!inside(b,c)) continue;
                int target=at(b,c);
                if (!target && (path&open)==open) return true;
                if (target>=0) break;
                path|=1u<<c;
            }
        }
    }
    return false;
}
__device__ void fire_one(const Input& p, Board& b, int who, Shot shot, bool mono, Events& e) {
    if (p.defs[shot.id].kind == TWIN_DRAW) {
        b.unknown |= 256;
        int attack = twin_draw(p, b, who, 0);
        shot.id = attack >= 0 ? attack : p.standard[U_SPEAR];
        shot.value = p.defs[shot.id].value;
    }
    const Attack& a = p.defs[shot.id];
    Unit& actor = b.units[who];
    if ((actor.kind == SATO || actor.kind == KABUKAI) && a.kind == MIRROR_COPY) return; // chosen once after the volley
    if (actor.kind == SATO && a.kind == MAKU_TILE) {
        b.unknown |= 16;
        b.wave_landed = 1;
        return;
    }
    if (actor.kind == SATO && a.kind == UNKNOWN) sato_unresolved(b);
    if (a.kind==SUMMON && actor.kind==SUMMONER && b.statue_mode && !(b.unknown&2)) {
        b.statue_space=statue_space_at_summon(p,b);
        if (b.statue_space>=0 && statue_spawn_boundary(p,b)) b.wave_landed=1;
    }
    if (a.kind == UNKNOWN || a.kind == SUMMON || a.kind == MIRROR_COPY || a.kind == MAKU_TILE || a.kind == PULSE) {
        // Contents of unrevealed summons and copied weapons cannot certify a win.
        b.unknown |= a.kind == SUMMON ? 2 : 4;
        return;
    }
    if (a.kind == SHIELD_TILE) { actor.guard &= ~GUARD_FROST; actor.shield = 1; return; }
    int start = actor.cell;
    int hits[RANGE + 2], n = 0;
    int dir = actor.facing, initial_facing = dir;
    if (a.kind == BACKFLIP || a.kind == BACKSTEP) {
        int cell = start - dir * (a.kind == BACKFLIP ? 2 : 1);
        if (!inside(b, cell) || at(b, cell) >= 0) { if (!who) ++e.wasted; return; }
        actor.cell = cell;
        if (a.kind == BACKFLIP) {
            actor.facing = -dir;
            if (!who && p.free_flip) b.free_flip_used = 1;
        }
        return;
    }
    if (a.kind == TILE_SWAP || a.kind == TILE_THROW) {
        // These tiles do not use the hero's special move or its cooldown.
        bool throwing = a.kind == TILE_THROW;
        int target = at(b, start + (throwing ? -dir : dir));
        if (target <= 0 || !movable(b, target) ||
            (throwing && (who || !inside(b, start + dir) || at(b, start + dir) >= 0))) {
            if (!who) ++e.wasted;
            return;
        }
        if (throwing) {
            b.units[target].cell = start + dir;
            push(p, b, who, target, dir, e);
        } else {
            if (!who && into_baru_wall(b,target)) { b.invalid=1; return; }
            actor.cell = start + dir;
            b.units[target].cell = start;
        }
        return;
    }
    if (a.kind == CRASH_LEAP) {
        int cell = start + 2 * dir;
        if (inside(b, cell) && at(b, cell) >= 0) cell += dir;
        if (!inside(b, cell) || at(b, cell) >= 0) { if (!who) ++e.wasted; return; }
        actor.cell = cell;
        for (int side = -1; side <= 1; side += 2) {
            int target = at(b, cell + side * dir);
            if (target >= 0) hits[n++] = target;
        }
        for (int j = 0; j < n; ++j) {
            if (b.units[hits[j]].hp <= 0) continue;
            hit(p, b, who, hits[j], shot.value, start, a.direction, false, mono, e);
            hit_effect(p, b, who, hits[j], shot.effect, e);
        }
        return;
    }
    if (a.kind == CLAW || a.kind == GALE_SLASH) {
        // Claw takes up to one step before EACH cut. Gale Slash rushes once.
        int cuts = a.kind == CLAW ? 2 : 1;
        int steps = a.kind == CLAW ? 1 : 2;
        bool landed = false;
        for (int j = 0; j < cuts && actor.hp > 0 && actor.ice <= 0; ++j) {
            for (int k = 0; k < steps; ++k) {
                int cell = actor.cell + dir;
                if (!inside(b, cell) || at(b, cell) >= 0) break;
                actor.cell = cell;
                if (!who) b.boosted = 1; // Both raise the move event before contact.
            }
            int target = at(b, actor.cell + dir);
            if (target < 0) continue;
            landed = true;
            hit(p, b, who, target, shot.value, start, a.direction, false, mono, e);
            hit_effect(p, b, who, target, shot.effect, e);
        }
        if (!who && !landed && actor.cell == start) ++e.wasted;
        return;
    }
    if (a.kind == OZUTSU) {
        if (!shot.value) return; // The caller updates the tile's reload state.
        int target = at(b, run(b, start, dir) + dir);
        if (target >= 0) {
            hit(p, b, who, target, shot.value, start, a.direction, false, mono, e);
            hit_effect(p, b, who, target, shot.effect, e);
        }
        if (actor.hp <= 0) return;
        // Even a slain enemy's body can collide. A slain hero cannot be pushed.
        if (movable(b, target) && (target || b.units[target].hp > 0))
            push(p, b, who, target, dir, e);
        if (!who && target < 0 && !inside(b, start - dir)) ++e.wasted;
        push(p, b, who, who, -dir, e);
        return;
    }
    if (a.kind == NUNCHAKU || a.kind == WAVE_PULSE) {
        // Nunchaku repeats at one cell. Wave Pulse visits successive cells, even across gaps.
        bool wave = a.kind == WAVE_PULSE;
        int count = wave && !who && e.hero_tile ? b.tiles[e.hero_tile - 1].base : shot.value;
        bool connected = false;
        for (int j = 0; j < count && actor.hp > 0 && !actor.ice; ++j) {
            int cell = start + dir * (wave ? j + 1 : 1);
            if (!inside(b, cell)) break;
            int to = at(b, cell);
            if (to < 0) {
                if (wave) continue;
                break;
            }
            connected = true;
            hit(p, b, who, to, wave ? 2 : 1, start, !wave, false, mono, e);
            hit_effect(p, b, who, to, shot.effect, e);
        }
        if (!who && !connected) ++e.wasted;
        return;
    }
    if (a.kind == JITTE || a.kind == KUSARIGAMA || a.kind == OTSUCHI ||
        a.kind == FUKIYA || a.kind == SHINOBI_AXE || a.kind == TORCH) {
        int reach = a.kind == FUKIYA ? b.cells : (a.kind == KUSARIGAMA ? 3 : 1);
        int to = -1;
        for (int j = 1; j <= reach && inside(b, start + dir * j); ++j) {
            to = at(b, start + dir * j);
            if (to >= 0) break;
        }
        if (to < 0) { if (!who) ++e.wasted; return; }
        Unit& other = b.units[to];
        int before_hp = other.hp;
        bool axe_object = false;
        if (a.kind == SHINOBI_AXE) {
            other.guard &= ~GUARD_FROST;
            if (other.shield) {
                other.shield = 0;
                if (!to) ++e.shield_breaks;
                if (!who && !tank(b, to) && other.kind != THORNS) ++e.shields;
            }
            axe_object = to && (other.flags & INANIMATE) && !(other.flags & BOSS);
        }
        hit(p, b, who, to, shot.value, start, true, false, mono, e, false, axe_object);
        if (a.kind == FUKIYA) {
            hit_effect(p, b, who, to, POISON, e);
            return;
        }
        if (a.kind == TORCH) {
            if (other.hp > 0) {
                other.ice = 0;
                other.burn = 3; // Estimate until the optional Fire runtime's timing is available.
            }
            return;
        }
        if (a.kind == JITTE && to && other.hp > 0 && other.hp < before_hp &&
            !(other.flags & QUICK) && other.count > 0) {
            for (int j = 1; j < other.count; ++j) other.queue[j - 1] = other.queue[j];
            --other.count;
            if (other.action != FIRE && (other.count || other.action == LOAD))
                other.flags |= JITTE_PENDING;
        }
        if (a.kind == OTSUCHI && other.hp > 0 && !(other.flags & INANIMATE)) {
            other.ice = 0;
            other.stun = to ? 2 : 1;
            other.action = WAIT;
        }
        hit_effect(p, b, who, to, shot.effect, e);
        if (a.kind == KUSARIGAMA && actor.hp > 0 && other.hp > 0 && movable(b, to) &&
            mag(other.cell - start) > 1 && at(b, other.cell - dir) < 0)
            other.cell -= dir;
        return;
    }
    if (a.kind == TONFA) {
        actor.guard = (actor.guard & GUARD_FROST) | GUARD_TONFA | (who ? 0 : e.hero_tile << 2);
        actor.counter = shot.value;
        actor.counter_effect = shot.effect;
        return;
    }
    if (a.kind == FROST_SHIELD) {
        // ShieldAttack.ApplyEffect -> Agent.AddShield removes any prior shield.
        if (who == 0 && actor.shield) ++e.shield_breaks;
        actor.shield = 0;
        actor.guard |= GUARD_FROST;
        return;
    }
    if (a.kind == METSUBUSHI) {
        // Both clouds share one wave. When both connect the targets are adjacent.
        int wave_source = -1;
        for (int step = 1; step <= 2; ++step) {
            int to = at(b, start + dir * step);
            if (to < 0 || (b.units[to].flags & INANIMATE)) continue;
            b.units[to].blind = 3;
            if (shot.effect != SHOCKWAVE) hit_effect(p, b, who, to, shot.effect, e);
            else if (wave_source < 0) wave_source = to;
            ++n;
        }
        if (wave_source >= 0) hit_effect(p, b, who, wave_source, SHOCKWAVE, e);
        if (!who && !n) ++e.wasted;
        return;
    }
    if (a.kind == PLAYER_BARRICADE) {
        int cell = start + dir;
        if (inside(b, cell) && at(b, cell) < 0) {
            int hp = e.hero_tile ? b.tiles[e.hero_tile - 1].base : shot.value;
            spawn(b, WALL, cell, hi(hp, 1), INANIMATE | PLAYER_WALL);
        } else if (!who) ++e.wasted;
        return;
    }
    if (a.kind == SKY_SHOT && who) {
        int to = at(b, shot.target);
        if (to >= 0) {
            hit(p, b, who, to, shot.value, start, false, false, mono, e);
            hit_effect(p, b, who, to, shot.effect, e);
        }
        return;
    }
    if (a.kind == PLAYER_BOMB || a.kind == SKY_SHOT || a.kind == CALTROPS) {
        Hazard hazard = {};
        hazard.effect = shot.effect;
        if (a.kind == SKY_SHOT) {
            hazard.count = 4;
            hazard.arrows = shot.value;
            add_hazard(b, hazard);
            return;
        }
        int cells = a.kind == CALTROPS ? 3 : 1;
        for (int j = 0; j < cells; ++j) {
            int cell = start + dir * (j + 1);
            if (!inside(b, cell)) break;
            int items = 0;
            for (int k = 0; k < b.trap_count; ++k) items += b.traps[k].cell == cell;
            for (int k = 0; k < b.hazard_count; ++k) {
                const Hazard& placed = b.hazards[k];
                if (placed.heals_boss || placed.arrows || placed.count<=0 || placed.count>CELLS) continue;
                unsigned long long group = placed.groups[placed.count - 1];
                if (!group) continue;
                // Blast cells are ordered left to right. At the left wall
                // the center is the first cell, everywhere else the second.
                bool left_edge = !(group >> 8) && (group & 15) == 1;
                int center = left_edge ? 0 : int((group >> 4) & 15) - 1;
                items += center == cell;
            }
            if (items >= 3) continue;
            if (a.kind == CALTROPS) {
                if (b.trap_count == ARENA_EFFECTS) { b.invalid = 1; return; }
                int damage = shot.value / 3 + (j < shot.value % 3);
                b.traps[b.trap_count++] = {cell, damage, shot.effect, who ? 2 : 1};
            } else {
                int fuse = e.hero_tile ? b.tiles[e.hero_tile - 1].base : shot.value;
                hazard.count = lo(CELLS, 1 + hi(1, fuse));
                hazard.damage = shot.value;
                for (int pos = cell - 1; pos <= cell + 1; ++pos)
                    hazard.groups[hazard.count - 1] = add_cell(b, hazard.groups[hazard.count - 1], pos);
                add_hazard(b, hazard);
            }
            ++n;
        }
        if (!who && !n) ++e.wasted;
        return;
    }
    if (a.kind == MON && who == 0) {
        if (b.coins <= 0) { ++e.wasted; return; }
        --b.coins;
    }
    if (a.kind == THORNS_TILE) {
        int cell = start + dir;
        // The combat manager already removed victims of earlier attacks.
        bool empty = true;
        for (int i = 1; i < b.count; ++i) if (b.units[i].hp > 0) { empty = false; break; }
        if (!inside(b, cell) || at(b, cell) >= 0 || (empty && (b.last || b.won))) {
            if (!who) ++e.wasted;
            return;
        }
        int index = b.count;
        spawn(b, THORNS, cell, 1, INANIMATE | FREEZABLE);
        if (b.count > index) {
            b.units[index].retaliation = shot.value;
            b.units[index].retaliation_effect = shot.effect;
            if (empty && b.wave != 999) b.wave = 0;
        }
        return;
    }
    if (a.kind == TRAP_TILE) {
        if (!inside(b, start + dir)) { if (!who) ++e.wasted; return; }
        if (b.trap_count == ARENA_EFFECTS) { b.invalid = 1; return; }
        b.traps[b.trap_count++] = {start + dir, shot.value, shot.effect};
        return;
    }
    if (a.kind == BARRICADE_TILE) {
        if (inside(b, start + dir) && at(b, start + dir) < 0) spawn(b, WALL, start + dir, 5, INANIMATE | ((b.units[0].flags & WEAPONS_EXPANDED) ? 0 : FREEZABLE));
        return;
    }
    if (a.kind == ALLIED_SHIELD) {
        for (int j = 0; j < a.count; ++j) {
            int ally = at(b, start + dir * a.offsets[j]);
            if (ally > 0 && !b.units[ally].shield && !(b.units[ally].guard&GUARD_FROST) && b.units[ally].kind != THORNS) { b.units[ally].shield = 1; break; }
        }
        return;
    }
    if (a.kind == BOSS_SWAP) {
        for (int i = 1; i < b.count; ++i) {
            Unit& boss = b.units[i];
            if (i != who && on_board(boss) && (boss.flags & BOSS)) { actor.cell = boss.cell; boss.cell = start; break; }
        }
        return;
    }
    if (a.kind == TRIAD) {
        int cells[3] = {start, start - 1, start + 1};
        for (int cell : cells) {
            int target = at(b, cell);
            if (target >= 0) hit(p, b, who, target, shot.value, start, false, false, false, e);
        }
        if (actor.hp > 0 && at(b, start) < 0) {
            int before[UNITS];
            if (b.trap_count) record_cells(b, before);
            actor.flags &= ~HOVERING;
            actor.ai_wait = 3;
            if (b.trap_count) spring_traps(p, b, before, e);
        }
        return;
    }
    if (a.kind == BOMB_TILE || a.kind == WAVE_LEFT || a.kind == WAVE_RIGHT || a.kind == BARRAGE || a.kind == EXPLOSION) {
        Hazard hazard = {};
        hazard.damage = shot.value;
        hazard.heals_boss = a.kind != BOMB_TILE;
        if (a.kind == BOMB_TILE) {
            int center = start + dir;
            if (!inside(b, center)) return;
            hazard.count = 2;
            for (int i = center - 1; i <= center + 1; ++i) hazard.groups[1] = add_cell(b, hazard.groups[1], i);
        } else if (a.kind == BARRAGE) {
            strike_cell(p, b, who, start - 1, shot.value, true, e);
            strike_cell(p, b, who, start + 1, shot.value, true, e);
            for (int i = 2; i < b.cells; ++i) {
                unsigned long long group = add_cell(b, add_cell(b, 0, start - i), start + i);
                if (group) hazard.groups[hazard.count++] = group;
            }
        } else if (a.kind == EXPLOSION) {
            strike_cell(p, b, who, start, shot.value, true, e);
            for (int i = 1; i < b.cells; ++i) {
                strike_cell(p, b, who, start - i, shot.value, true, e);
                strike_cell(p, b, who, start + i, shot.value, true, e);
            }
        } else {
            int first = a.kind == WAVE_LEFT ? 0 : b.cells - 1, direction = a.kind == WAVE_LEFT ? 1 : -1;
            strike_cell(p, b, who, first, shot.value, true, e);
            for (int i = first + direction; inside(b, i); i += direction) hazard.groups[hazard.count++] = i + 1;
        }
        add_hazard(b, hazard);
        return;
    }
    if (a.kind == SIGNATURE) {
        if (who) return;
        int charge = b.swap_charge;
        b.swap_charge = b.swap_cooldown;
        int usual = b.special == THROW ? -dir : dir;
        bool done = false;
        for (int trial = 0; trial < 2; ++trial) {
            int way = trial ? -usual : usual;
            if (at(b, actor.cell + way) >= 0 && can_step(b, way)) { done = move_hero(p, b, way, e, mono); break; }
        }
        b.swap_charge = charge;
        if (!done) ++e.wasted;
        return;
    }
    if (a.kind == TOSS) {
        int left = at(b, start - 1), right = at(b, start + 1);
        if (!inside(b, start - 1) || !inside(b, start + 1) || (left >= 0 && !movable(b, left)) ||
            (right >= 0 && !movable(b, right)) || (left < 0 && right < 0)) { if (!who) ++e.wasted; return; }
        if (left >= 0) b.units[left].cell = start + 1;
        if (right >= 0) b.units[right].cell = start - 1;
        return;
    }
    if (a.kind == MIRROR || a.kind == ORIGIN) {
        int middle = (b.cells - 1) / 2;
        int destination = a.kind == MIRROR ? 2 * middle - start : middle;
        int other = destination != start ? at(b, destination) : -1;
        if (!inside(b, destination) || (other >= 0 && !movable(b, other))) { if (!who) ++e.wasted; return; }
        actor.cell = destination;
        if (other >= 0) b.units[other].cell = start;
        if (a.kind == MIRROR) {
            actor.facing = -dir;
            if (other >= 0) b.units[other].facing *= -1;
        } else if (!who && destination == start) ++e.wasted;
        return;
    }
    if (a.kind == TURN) actor.facing *= -1;
    if (a.kind == HOOKBLADE || a.kind == KUNAI) {
        bool landed = false;
        int repetitions = a.kind == KUNAI ? shot.value : b.cells;
        for (int j = 0; j < repetitions; ++j) {
            if (!targets(b, who, a, hits)) break;
            landed = true;
            int target = hits[0], cell = b.units[target].cell;
            int power = a.kind == KUNAI ? 1 : hi(0, shot.value - j);
            hit(p, b, who, target, power, start, a.direction, false, mono, e);
            hit_effect(p, b, who, target, shot.effect, e);
            if (a.kind == HOOKBLADE) {
                if (b.units[target].hp > 0 || (b.units[target].flags & BOSS) || actor.hp <= 0) break;
                if (at(b, cell) < 0) {
                    actor.cell = cell;
                    // The move event precedes the next, weaker Hookblade cut.
                    if (!who) b.boosted = 1;
                }
            }
        }
        if (!who && !landed) ++e.wasted;
        return;
    }
    if (a.kind == CHARGE || a.kind == BACK_CHARGE || a.kind == DASH) {
        dir *= a.kind == BACK_CHARGE ? -1 : 1;
        actor.cell = run(b, start, dir);
        if (intercept_caltrops(b, who, start, dir)) return;
        int other = at(b, actor.cell + dir);
        if (a.kind != DASH && other >= 0) hits[n++] = other;
    } else if (a.kind == SHADOW_DASH || a.kind == BACK_SHADOW_DASH) {
        if (targets(b, who, a, hits)) {
            dir *= a.kind == BACK_SHADOW_DASH ? -1 : 1;
            for (int cell = start + dir; inside(b, cell); cell += dir) {
                int other = at(b, cell);
                if (other < 0) continue;
                hits[n++] = other;
                if (inside(b, cell + dir) && at(b, cell + dir) < 0) { actor.cell = cell + dir; break; }
            }
            if (actor.cell == start) n = 0;
            else if (intercept_caltrops(b, who, start, dir)) return;
        }
    } else if (named(p, shot.id, U_VOLLEY)) {
        int other = shot.target >= 0 ? at(b, shot.target) : -1;
        if (other >= 0) hits[n++] = other;
    } else if (a.kind == SCAR) {
        for (int i = 1; i < b.count; ++i)
            if (on_board(b.units[i]) && b.units[i].hp < b.units[i].maximum) hits[n++] = i;
    } else if (a.kind == CHAKRAM) {
        for (int side = 1; side >= -1; side -= 2) {
            for (int cell = start + dir * side; inside(b, cell); cell += dir * side) {
                int target = at(b, cell);
                if (target >= 0) { hits[n++] = target; break; }
            }
        }
        if (n == 2 && mag(b.units[hits[1]].cell - start) < mag(b.units[hits[0]].cell - start)) {
            int first = hits[0]; hits[0] = hits[1]; hits[1] = first;
        }
    } else {
        n = targets(b, who, a, hits);
        if (a.kind == HAMMER && n) {
            n = 1;
            int behind = at(b, start - actor.facing);
            if (behind >= 0 && behind != hits[0]) hits[n++] = behind;
        }
        if (a.kind == SHADOW_KAMA) n = lo(n, 1);
        if (a.kind == CROSSBOW) n = shot.value ? lo(n, 2) : 0;
        if (a.kind == LIGHTNING) {
            while (n && b.units[hits[n - 1]].kind == THORNS) --n;
            if (n) { hits[0] = hits[n - 1]; n = 1; }
        }
        if (a.kind == SMOKE && n) {
            n = movable(b, hits[0]) ? 1 : 0;
            if (!who && n && into_baru_wall(b,hits[0])) { b.invalid=1; return; }
            if (n) { actor.cell = b.units[hits[0]].cell; b.units[hits[0]].cell = start; }
        }
    }
    if (!who && !n && start == actor.cell && actor.facing == initial_facing && a.kind != TANEGASHIMA &&
        !(a.kind == CROSSBOW && !shot.value))
        ++e.wasted;
    for (int k = 0; k < n; ++k) {
        int to = hits[k];
        Unit& other = b.units[to];
        if (other.hp <= 0) {
            // These attacks captured an array of agents at launch. A victim
            // killed by the preceding wave still supplies its original cell.
            // Shadow dashes instead read the current occupant of each cell.
            if (shot.effect == SHOCKWAVE &&
                (a.kind == CROSSBOW || a.kind == NONLETHAL || a.kind == SCAR ||
                 a.kind == TESSEN || a.kind == TURN || named(p,shot.id,U_SWIRL) ||
                 named(p,shot.id,U_SPEAR) || named(p,shot.id,U_EARTH)))
                hit_effect(p,b,who,to,SHOCKWAVE,e);
            continue;
        }
        if (a.kind == CURSE_TILE) { if (!protected_wall(b, other)) other.curse = 1; break; }
        int power = shot.value * (a.kind == SAI && other.action == FIRE ? 2 : 1);
        hit(p, b, who, to, power, start, a.direction, false, mono, e, a.kind == NONLETHAL);
        hit_effect(p, b, who, to, shot.effect, e);
        if (other.hp > 0) {
            if (a.kind == BO && movable(b, to)) other.facing *= -1;
            if (a.kind == HOOK && movable(b, to)) other.cell = actor.cell + actor.facing;
        }
        if ((a.kind == DRAGON || a.kind == KI_PUSH) && movable(b, to)) push(p, b, who, to, actor.facing, e);
        if (a.kind == SUISEI && other.hp <= 0) {
            for (int side = -1; side <= 1; side += 2) {
                int neighbor = at(b, other.cell + side);
                if (neighbor >= 0) {
                    int saved = e.attack_id;
                    e.attack_id = 0; // BlazingSuiseiExplosion is explicitly excluded.
                    // BlazingSuiseiExplosion.Hit(2, false, false, false, false, "").
                    // Shield, Iron Skin and curse still apply. Hero damage skills do not.
                    hit(p, b, who, neighbor, 2, start, false, false, false, e, false, false, false);
                    e.attack_id = saved;
                }
            }
        }
    }
    if (a.kind == TANEGASHIMA) {
        for (int j = 0; j < n; ++j) if (movable(b, hits[j])) recoil(p, b, who, hits[j], actor.facing, e);
        bool kicked = recoil(p, b, who, who, -actor.facing, e);
        // An ordinary step reaches the same cell and keeps the gun loaded.
        bool ordinary_step = mono && !b.shadow && shot.effect != DOUBLE && actor.cell == start - actor.facing;
        if (!who && !n && (!kicked || ordinary_step)) ++e.wasted;
    }
    if (a.kind == TESSEN) {
        for (int j = 0; j < n; ++j) if (movable(b, hits[j]))
            push(p, b, who, hits[j], b.units[hits[j]].cell > actor.cell ? 1 : -1, e);
    }
}
__device__ bool moving_attack(int k) {
    return k == CHARGE || k == BACK_CHARGE || k == DASH || k == SHADOW_DASH || k == BACK_SHADOW_DASH ||
        k == SMOKE || k == TURN || k == MIRROR || k == ORIGIN || k == TANEGASHIMA || k == SIGNATURE || k == HOOKBLADE ||
        k == CLAW || k == GALE_SLASH || k == CRASH_LEAP || k == BACKFLIP || k == BACKSTEP ||
        k == TILE_SWAP || k == OZUTSU;
}
__device__ void fire(const Input& p, Board& b, int who, Shot shot, bool mono, Events& e) {
    int start = b.units[who].cell, direction = b.units[who].facing;
    int cells[UNITS];
    bool has_traps = b.trap_count != 0;
    if (has_traps) record_cells(b, cells);
    e.attack_id = shot.id + 1;
    e.blocked = 0;
    int wasted = e.wasted;
    fire_one(p, b, who, shot, mono, e);
    // ExecuteTile reuses the same weapon for Double Strike. Reloads and
    // shots alternate even when starting empty or the second hit is lost.
    int kind = p.defs[shot.id].kind;
    if (!who && moving_attack(kind) &&
        (start != b.units[who].cell || direction != b.units[who].facing)) b.boosted = 1;
    bool ammo = kind == CROSSBOW || kind == OZUTSU;
    bool again = shot.effect == DOUBLE && b.units[who].hp > 0 && !b.units[who].ice;
    if (ammo) {
        int base = !who && e.hero_tile ? b.tiles[e.hero_tile - 1].base : (kind == CROSSBOW ? 3 : 5);
        shot.value = shot.value ? 0 : base;
        if (!who && e.hero_tile && !again) {
            b.tiles[e.hero_tile - 1].shot.value = shot.value;
            if (shot.value) ++e.reload;
        }
    }
    if (again) {
        e.blocked = 0;
        int after_first = e.wasted;
        fire_one(p, b, who, shot, mono, e);
        // A forced second swing at an already defeated target isn't a wasted action.
        if (after_first == wasted) e.wasted = wasted;
    }
    e.attack_id = e.blocked = 0;
    if (who == 0 && moving_attack(p.defs[shot.id].kind) &&
        (start != b.units[who].cell || direction != b.units[who].facing)) b.boosted = 1;
    if (has_traps) spring_traps(p, b, cells, e);
    if (b.drop_count && !who && b.units[0].cell!=start) collect_here(b);
}
__device__ int phase_cell(const Board& b, int dir) {
    for (int pos = b.units[0].cell + dir; inside(b, pos); pos += dir) if (at(b, pos) < 0) return pos;
    return -1;
}
__device__ bool can_step(const Board& b, int dir) {
    const Unit& h = b.units[0];
    int cell = h.cell + dir;
    if (!inside(b, cell)) return false;
    int near = at(b, cell);
    if (near < 0) return true;
    if (b.special==SWAP && into_baru_wall(b,near)) return false;
    if (b.two_way < 0 || b.special == NO_SPECIAL || b.swap_charge != b.swap_cooldown) return false;
    // Chain Master's Swap Toss has its own geometry check and works in either direction.
    if (b.special==SWAP_TOSS && b.two_way==2 && dir!=h.facing) return false;
    if (b.special != SWAP_TOSS && !b.two_way && dir != (b.special == THROW ? -h.facing : h.facing)) return false;
    if (b.special == SHARP_TURN) return true;  // Neither new move displaces the target.
    if (b.special == ONI_LEAP && dir != h.facing)
        return inside(b, cell + dir) && at(b, cell + dir) < 0;
    if (b.special == PHASE || b.special == ONI_LEAP) return phase_cell(b, dir) >= 0;
    if (!movable(b, near)) return false;
    int far = at(b, h.cell - dir);
    if (b.special == SHOVE) return inside(b, cell + dir);
    if (b.special == THROW) return inside(b, h.cell - dir) && far < 0;
    if (b.special == SWAP_TOSS) return inside(b, h.cell - dir) && (far < 0 || movable(b, far));
    return true;
}
__device__ void special_status(const Input& p, Board& b, int to) {
    if (to > 0 && b.units[to].hp > 0 && !protected_wall(b,b.units[to])) {
        if (p.swap_poison) b.units[to].poison = 3;
        if (p.curse_swap) b.units[to].curse = 1;
    }
}
// The special's hit is relative to the action origin. The attacker's
// current cell may already differ for swap and phase. Skill listeners run
// in acquisition order. Curse before damage is consumed by that same hit.
__device__ void special_effect(const Input& p, Board& b, int to, Events& e, int origin, bool mono) {
    if (to<=0 || b.units[to].hp<=0) return;
    bool status=!protected_wall(b,b.units[to]);
    if (status && p.curse_swap==2) b.units[to].curse=1;
    if (status && p.swap_poison==2) b.units[to].poison=3;
    if (p.swap_damage) hit(p,b,0,to,p.swap_damage,origin,true,false,mono,e);
    if (status && b.units[to].hp>0) {
        if (p.curse_swap==1) b.units[to].curse=1;
        if (p.swap_poison==1) b.units[to].poison=3;
    }
}
__device__ void hero_flip(const Input& p, Board& b, Events& e) {
    Unit& h = b.units[0];
    h.facing *= -1;
    if (b.special != SHARP_TURN) return;
    // MonkHero.TurnAroundAction kicks only the newly faced enemy. This is
    // an ordinary attack, independent of special cooldown and target skills.
    int to = at(b, h.cell + h.facing);
    if (to <= 0) return;
    e.attack_id = p.standard[U_TURN] + 1;
    hit(p, b, 0, to, 1, h.cell, true, false, false, e);
    if (p.dynamic) b.boosted = 1; // MonkTurnKickAttack emits the move event after contact.
    e.attack_id = e.blocked = 0;
}
__device__ void expanded_strike(const Input& p, Board& b, int dir, Events& e, bool mono) {
    Unit& h = b.units[0];
    int start = h.cell;
    bool leap = b.special == ONI_LEAP;
    bool backwards = dir != h.facing;
    if (leap) {
        h.cell = phase_cell(b, dir);  // can_step restricts rear leaps to exactly two cells.
        h.facing = dir;
    } else h.facing *= -1;
    // Attack.AgentsInRange snapshots [-1,+1] relative to facing after turning.
    int targets[2] = {at(b, h.cell - h.facing), at(b, h.cell + h.facing)};
    int previous_id = e.attack_id, previous_block = e.blocked;
    e.attack_id = p.standard[U_TURN] + 1;
    e.blocked = 0;
    for (int i = 0; i < 2; ++i) {
        int to = targets[i];
        if (to <= 0 || b.units[to].hp <= 0) continue;
        // Damaging Move is folded into the hit, never a second shield-breaking hit.
        hit(p, b, 0, to, 1 + p.swap_damage, start, true, false, mono, e);
        if (leap) special_status(p, b, to);
    }
    e.attack_id = previous_id;
    e.blocked = previous_block;
    if (leap && backwards && h.hp > 0 && p.free_flip) b.free_flip_used = 1;
    if (!leap) {
        if (backwards && h.hp > 0) h.facing *= -1;  // rear Sharp Turn completes a full spin
        for (int side = -1; side <= 1; side += 2) special_status(p, b, at(b, h.cell + side));
        b.boosted = 1;
    }
}
__device__ bool move_hero(const Input& p, Board& b, int dir, Events& e, bool mono) {
    Unit& h = b.units[0];
    int start = h.cell, near = at(b, start + dir);
    if (near < 0) { h.cell = b.shadow ? run(b, start, dir) : start + dir; return false; }
    if (b.special==SWAP && into_baru_wall(b,near)) { b.invalid=1; return false; }
    b.swap_charge = 0;
    e.special_used = 1;
    if (b.special == SHARP_TURN || b.special == ONI_LEAP) {
        expanded_strike(p, b, dir, e, mono);
    } else if (b.special == PHASE) {
        h.cell = phase_cell(b, dir);
        for (int cell = start + dir; cell != h.cell; cell += dir) special_effect(p,b,at(b,cell),e,start,mono);
    } else if (b.special == THROW) {
        // Pushed sets the destination and saves the collision target before
        // the position-crossing callback runs. Distance skills see the
        // landing cell. The obstacle can still be hit if the flier dies.
        dir=-dir;
        b.units[near].cell=run(b,start+dir,dir);
        int obstacle=at(b,b.units[near].cell+dir);
        special_effect(p,b,near,e,start,mono);
        if (obstacle>=0) {
            hit(p,b,0,obstacle,1+(obstacle?p.collision:0),-1-near,false,true,false,e);
            if (b.units[near].hp>0) hit(p,b,0,near,1+p.collision,-1-obstacle,false,true,false,e);
        }
    } else if (b.special==SHOVE) {
        // Push applies the effect immediately before Pushed.
        special_effect(p,b,near,e,start,mono);
        push(p,b,0,near,dir,e);
    } else if (b.special == SWAP_TOSS) {
        int far = at(b, start - dir);
        b.units[near].cell = start - dir;
        if (far >= 0) b.units[far].cell = start + dir;
        special_effect(p,b,near,e,start,mono);
        special_effect(p,b,far,e,start,mono);
    } else {
        b.units[near].cell = start;
        h.cell = start + dir;
        special_effect(p,b,near,e,start,mono);
    }
    return true;
}
__device__ int ready(const Tile& t) { return t.charge >= t.cooldown; }
__device__ bool queued(const Board& b, int index) {
    for (int i = 0; i < b.queued; ++i) if (b.queue[i] == index) return true;
    return false;
}
__device__ void hero_move(const Input& p, Board& b, MoveCode a, Events& e) {
    if (a.kind == FLIP) hero_flip(p, b, e);
    if (a.kind == LOAD) {
        if (a.b >= 0) {
            Tile& removed = b.tiles[a.b];
            if (p.defs[removed.shot.id].kind == PATIENCE) removed.shot.value = removed.base;
            int j = 0;
            while (j < b.queued && b.queue[j] != a.b) ++j;
            for (; j + 1 < b.queued; ++j) b.queue[j] = b.queue[j + 1];
            --b.queued;
        }
        b.queue[b.queued++] = a.a;
    }
    if (a.kind != FIRE) return;
    int order[3] = {a.a, a.b, a.c};
    // A free turn kick can have armed Dynamic Boost before this volley.
    for (int i = 0; i < 3 && order[i] >= 0 && b.units[0].hp > 0; ++i) {
        Tile& t = b.tiles[order[i]];
        int exact = e.exact, before = e.streak;
        e.hero_tile = order[i] + 1;
        fire(p, b, 0, t.shot, a.b < 0, e);
        e.hero_tile = 0;
        if (p.kobushi && e.streak >= 2 && e.streak > before) {
            // The live queue has already been edited to the actual volley.
            // A free Throw is therefore not in hand during a later combo.
            for (int j = 0; j < b.tiles_count; ++j)
                if (j != a.a && j != a.b && j != a.c) b.tiles[j].charge = b.tiles[j].cooldown;
        }
        t.charge = lo(t.cooldown, p.recharge * hi(0, e.streak - hi(1, before)));
        if (t.shot.effect == PERFECT && e.exact > exact) t.charge = t.cooldown;
        if (p.defs[t.shot.id].kind == CHAKRAM) t.shot.value = t.base;
    }
    b.queued = 0;
}
__device__ bool threatening(const Input& p, const Board& b, int i, int to, bool allow_zero = false) {
    const Unit& actor = b.units[i];
    for (int j = 0; j < actor.count; ++j) {
        Shot s = actor.queue[j];
        if (!allow_zero && s.value <= 0) continue;
        if (p.defs[s.id].kind == CLAW || p.defs[s.id].kind == GALE_SLASH) {
            int cell = actor.cell;
            for (int k = 0; k < 3; ++k) {
                cell += actor.facing;
                int other = at(b, cell);
                if (other == to) return true;
                if (other >= 0) break;
            }
        } else if (p.defs[s.id].kind == TWIN_DRAW) {
            if (twin_draw(p, b, i, to) >= 0) return true;
        } else {
            int hits[RANGE];
            int n = targets(b, i, p.defs[s.id], hits);
            for (int k = 0; k < n; ++k) if (hits[k] == to) return true;
        }
    }
    return false;
}
__device__ bool holds(const Input& p, const Unit& u, int id) {
    for (int i = 0; i < u.count; ++i) if (named(p, u.queue[i].id, id)) return true;
    return false;
}
__device__ bool path_free(const Board& b, int from, int to) {
    for (int cell = lo(from, to) + 1; cell < hi(from, to); ++cell) if (at(b, cell) >= 0) return false;
    return true;
}
__device__ int set_tile(Unit& u, int id) { u.next = id; return LOAD; }
__device__ int striking(const Input& p, const Board& b, int index, int to, int toward, int away) {
    const Unit& e = b.units[index];
    int low = 1000, high = 0, backward = 1;
    for (int j = 0; j < e.count; ++j) {
        Shot s = e.queue[j];
        const Attack& a = p.defs[s.id];
        for (int k = 0; k < a.count; ++k) {
            int offset = a.offsets[k];
            if (s.value) { low = lo(low, offset); high = hi(high, offset); }
            if (offset >= 0) backward = 0;
        }
    }
    if (low == 1000 || threatening(p, b, index, to)) return WAIT;
    int distance = mag(b.units[to].cell - e.cell);
    if (distance < low) return away;
    if (distance > high) return toward;
    if (backward) return e.facing > 0 ? FACE_LEFT : FACE_RIGHT;
    return WAIT;
}
__device__ void set_pattern(Unit& u, int pattern) {
    u.previous_pattern = u.pattern;
    u.pattern = pattern;
}
__device__ int wave_tile(const Input& p, const Board& b, const Unit& u) {
    return p.standard[u.cell < b.cells / 2 ? U_WAVE_RIGHT : U_WAVE_LEFT];
}
__device__ bool corruption_active(const Board& b) {
    for (int i = 0; i < b.hazard_count; ++i) if (b.hazards[i].heals_boss) return true;
    return false;
}
// SatoBoss.attacksToAvoid plus Armas.EnemyCopyPolicy.Blocked.
// A shot gets the weapon's initial value, not the hero's level or current
// charge. Only Weapons Expanded copies the source attack effect.
// -1 = excluded, -2 = eligible but no trustworthy attack template.
__device__ int sato_value(const Input& p, int id, bool kabukai=false) {
    bool expanded = (p.board.units[0].flags & WEAPONS_EXPANDED) != 0;
    switch (p.defs[id].kind) {
        case SHADOW_DASH: return expanded ? -1 : 1;
        case MIRROR: return expanded ? -1 : 0;
        case TOSS: case ORIGIN: return kabukai && !expanded ? 0 : -1;
        case TRAP_TILE: case TURN: case DASH:
        case SIGNATURE: case SCAR: case LIGHTNING: case THORNS_TILE:
        case JITTE: case TONFA:
        case BACKSTEP: case PLAYER_BOMB: case TILE_THROW: case TILE_SWAP:
        case PLAYER_BARRICADE: case FROST_SHIELD: case METSUBUSHI:
        case BACKFLIP: return -1;
        case DIRECT:
            if (named(p,id,U_SHURIKEN)) return 1;
            if (named(p,id,U_TETSUBO)) return 4;
            if (named(p,id,U_KATANA) || named(p,id,U_ARROW) || named(p,id,U_SWIRL) ||
                named(p,id,U_VOLLEY) || named(p,id,U_EARTH) || named(p,id,U_SPEAR)) return 2;
            return 3;  // BackStrike is the only other DIRECT attack
        case CURSE_TILE: case SHIELD_TILE: case PATIENCE: case CHAKRAM:
        case KI_PUSH: case FUKIYA: case BARRICADE_TILE: return 0;
        case CHARGE: case BACK_CHARGE: case BACK_SHADOW_DASH: case SMOKE:
        case BO: case HOOK: case DRAGON: case TESSEN: case CRASH_LEAP:
        case TORCH: case CLAW: return 1;
        case HAMMER: case SAI: case SUISEI: case HOOKBLADE: case KUNAI:
        case NONLETHAL: case KUSARIGAMA: case NUNCHAKU: case SHINOBI_AXE:
        case GALE_SLASH: case WAVE_PULSE: return 2;
        case SHADOW_KAMA: case CROSSBOW: case BOMB_TILE: case OTSUCHI:
        case SKY_SHOT: case CALTROPS: return 3;
        case TANEGASHIMA: return 4;
        case MON: case OZUTSU: return 5;
        default: return -2;
    }
}
__device__ unsigned sato_hand(const Input& p, const Board& b, bool kabukai=false) {
    unsigned mask = 0;
    for (int j=0; j<b.tiles_count; ++j)
        if (!queued(b,j) && sato_value(p,b.tiles[j].shot.id,kabukai) != -1) mask |= 1u << j;
    return mask;
}
// KabukaiEnemy.GetPseudorandomTileToCopy: the nominal weights 1, 1/3
// and 0.1 are represented by 30, 10 and 3. An exact physical repeat
// overrides the range test. Never substitute a matching weapon name.
__device__ int copy_base(const Input& p,const Board& b,int slot) {
    const Attack& a=p.defs[b.tiles[slot].shot.id];
    for (int i=0;i<a.count;++i) if (a.offsets[i]<=-3 || a.offsets[i]>=3) return 10;
    return 30;
}
__device__ int copy_mass(const Input& p,const Board& b,unsigned mask,int first,int second) {
    if (p.last_sato_tile< -1 || p.last_sato_tile>=b.tiles_count) return 0;
    int last=b.copy_slot?b.copy_slot-1:p.last_sato_tile;
    int base=copy_base(p,b,first);
    int mass=first==last?3:base;
    if (second<0) return mass;
    mass*=second==first?3:copy_base(p,b,second);
    // Conditional second-draw denominator = sum(base) - base(first) + 3.
    // At most two such denominators exist. Multiply by the *other* one
    // for a common denominator, omitted when all ranges share a weight.
    int sum=0,other=0;
    for (;mask;mask&=mask-1u) {
        int w=copy_base(p,b,__ffs((int)mask)-1);
        sum+=w;
        if (w!=base) other=w;
    }
    return other ? mass*(sum-other+3) : mass;
}
__device__ void sato_copy(const Input& p, Board& b, Unit& boss) {
    const bool kabukai = boss.kind == KABUKAI;
    const unsigned mask = sato_hand(p,b,kabukai);
    const int n = __popc(mask);
    const int draws = !kabukai && (boss.flags & CORRUPTED) ? 2 : 1;
    boss.count = 0;
    if (b.units[0].flags & UNKNOWN_COPY_PROFILE) {
        sato_unresolved(b);
        return;
    }
    if (!n) return;
    // The second draw can repeat the first (weight 0.1, not a ban).
    // Enumerate ordered outcomes under the same opening. Later independent
    // rolls cannot reuse the scenario selector from a previous decision.
    const int variants = draws == 2 ? n*n : n;
    if (variants > 1 && b.chance_count) {
        sato_unresolved(b);
        for (int k=0;k<draws;++k)
            boss.queue[boss.count++] = {p.standard[U_UNKNOWN_COPY],0,-1,PLAIN};
        return;
    }
    int choice = 0;
    if (variants > 1) {
        choice = b.scenario % variants;
        b.scenario /= variants;
        b.first_span = b.chance_span = variants;
        ++b.chance_count;
    }
    int first=-1,slot=-1;
    for (int k=0; k<draws; ++k) {
        unsigned options = mask;
        for (int skip=choice%n; skip>0; --skip) options &= options-1u;
        choice /= n;
        slot=__ffs((int)options)-1;
        if (!k) first=slot;
        Shot copy = b.tiles[slot].shot;
        copy.value = sato_value(p,copy.id,kabukai);
        copy.target = -1;
        if (!(b.units[0].flags & WEAPONS_EXPANDED)) {
            int kind = p.defs[copy.id].kind;
            bool double_ok = kind != MIRROR && kind != TOSS && kind != ORIGIN &&
                             kind != CURSE_TILE && kind != CHAKRAM;
            copy.effect = kabukai && (boss.flags & DOUBLE_ELITE) && double_ok ? DOUBLE : PLAIN;
        } else if (p.defs[copy.id].kind == PATIENCE && b.tiles[slot].free_play) {
            // Only the expansion copies TileEffect. A blade has no target
            // lock, so use its target field until this turn's growth hook.
            copy.target = FRESH_FREE_COPY;
        }
        if (copy.value < 0) {
            copy = {p.standard[U_UNKNOWN_COPY],0,-1,PLAIN};
            sato_unresolved(b);
        }
        boss.queue[boss.count++] = copy;
    }
    // Kabukai's previous physical tile is not logged. Enumerate its
    // outcomes without borrowing Sato's probability weights.
    if (!kabukai) {
        if (variants>1) b.copy_weight=copy_mass(p,b,mask,first,draws==2?slot:-1);
        b.copy_slot=slot+1;
    }
}
__device__ int closest_strike(const Input& p, const Board& b, int index, int tiles, bool& ready_attack) {
    const Unit& u = b.units[index];
    int target = b.units[0].cell;
    int closest = -1, first_here = 0;
    ready_attack = false;
    for (int i = 0; i < tiles; ++i) {
        const Attack& a = p.defs[u.queue[i].id];
        bool rush = a.kind == CLAW || a.kind == GALE_SLASH;
        int reach = rush ? 3 : a.kind == WAVE_PULSE ? u.queue[i].value : a.count;
        for (int side = -1; side <= 1; side += 2) for (int j = 0; j < reach; ++j) {
            int offset = (rush || a.kind == WAVE_PULSE) ? j + 1 : a.offsets[j], cell = target + side * offset;
            if (!inside(b, cell) || ((rush || a.first) && !path_free(b, cell, target))) continue;
            int facing = (target > cell ? 1 : -1) * (offset > 0 ? 1 : -1);
            if (cell == u.cell) {
                if (!first_here) first_here = facing;
                ready_attack |= facing == u.facing;
            }
            if (closest < 0 || mag(cell - u.cell) < mag(closest - u.cell)) closest = cell;
        }
    }
    if (first_here) return first_here == u.facing ? WAIT : (u.facing > 0 ? FACE_LEFT : FACE_RIGHT);
    if (closest < 0) return WAIT;
    if (u.facing != (target > u.cell ? 1 : -1)) return u.facing > 0 ? FACE_LEFT : FACE_RIGHT;
    if (at(b, closest) >= 0 || !path_free(b, u.cell, closest)) return WAIT;
    return closest > u.cell ? RIGHT : LEFT;
}
__device__ int shield_self(const Input& p, Unit& e, int otherwise) {
    if (holds(p, e, U_SHIELD)) return FIRE;
    if (e.shield) return otherwise;
    if (holds(p, e, U_ALLIED_SHIELD)) e.count = 0;
    return set_tile(e, p.standard[U_SHIELD]);
}
__device__ void soul_pattern(Unit& soul, int pattern) {
    if (soul.pattern > 0) soul.previous_pattern = soul.pattern;
    soul.pattern = pattern;
}
__device__ int soul_choice(const Input& p, Board& b, Unit& soul, int previous) {
    enum { TRIAD_PATTERN = 1, SUMMON_PATTERN, PULSE_PATTERN };
    if (!soul.pattern) {
        soul_pattern(soul, soul.previous_pattern == SUMMON_PATTERN ? TRIAD_PATTERN : SUMMON_PATTERN);
        if (soul.pattern == SUMMON_PATTERN) soul.ai_count = 2;
        else soul.ai_act = 2;
    }
    if (soul.pattern == TRIAD_PATTERN) {
        if (soul.phase == 1 && previous == LOAD) return WAIT;
        if (!(soul.flags & HOVERING)) {
            soul.ai_flag = soul.ai_wait == 1;
            if (soul.ai_wait > 0) --soul.ai_wait;
            if (soul.ai_flag && (soul.ai_act <= 0 || b.count <= 2)) soul_pattern(soul, 0);
            return WAIT;
        }
        if (!soul.count) return set_tile(soul, p.standard[U_TRIAD]);
        int distance = b.units[0].cell - soul.cell;
        if (mag(distance) <= 1 && holds(p, soul, U_TRIAD)) { --soul.ai_act; return FIRE; }
        return distance > 0 ? RIGHT : distance < 0 ? LEFT : WAIT;
    }
    if (soul.pattern == SUMMON_PATTERN) {
        if (soul.phase == 1 && previous == LOAD) return WAIT;
        if (soul.count) { --soul.ai_count; return FIRE; }
        return set_tile(soul, p.standard[U_SUMMON]);
    }
    if (soul.pattern == PULSE_PATTERN) {
        if (soul.count) return FIRE;
        Hazard pulse = {};
        pulse.damage = 3; pulse.heals_boss = 1; pulse.count = 3;
        for (int cell = 0; cell < b.cells; ++cell)
            pulse.groups[cell % 2] = add_cell(b, pulse.groups[cell % 2], cell);
        pulse.groups[2] = pulse.groups[0];
        add_hazard(b, pulse);
        return set_tile(soul, p.standard[U_PULSE]);
    }
    return WAIT;
}
__device__ __noinline__ int enemy_choice(const Input& p, Board& b, int index, int previous) {
    Unit& e = b.units[index];
    if (e.kind == SOUL) return soul_choice(p, b, e, previous);
    if (e.ice || e.stun || e.kind == WALL || e.kind == THORNS) return WAIT;
    if (e.flags & JITTE_PENDING) {
        e.flags &= ~JITTE_PENDING;
        if (e.count) return FIRE;
    }
    if (e.kind == SATO) {
        if (e.ai_act < 1 || e.ai_act > 5 || e.ai_flag < 0) sato_unresolved(b);
        for (int k=0; k<e.count; ++k)
            if (p.defs[e.queue[k].id].kind == UNKNOWN) sato_unresolved(b);
    }
    // A random third tile must not freeze the statue's entire queue. Its
    // countdown and already shown attacks still run. UNKNOWN stays flagged.
    if (e.kind != KABUKAI && e.kind != SHOGUN_SUMMONER && e.kind != STATUE)
        for (int i = 0; i < e.count; ++i) if (p.defs[e.queue[i].id].kind == UNKNOWN) return WAIT;
    int target = 0;
    int toward_hero = b.units[0].cell > e.cell ? 1 : -1;
    for (int cell = e.cell + toward_hero; inside(b, cell) && cell != b.units[0].cell; cell += toward_hero) {
        int obstacle = at(b, cell);
        if (obstacle > 0 && friendly_object(b.units[obstacle])) { target = obstacle; break; }
    }
    if (e.kind == REI) {
        int step = b.units[0].cell > e.cell ? 1 : -1;
        for (int pos = e.cell + step; inside(b, pos) && pos != b.units[0].cell; pos += step) {
            int ally = at(b, pos);
            if (ally >= 0) { target = ally; break; }
        }
    }
    int sign = b.units[target].cell > e.cell ? 1 : -1;
    int toward = sign > 0 ? RIGHT : LEFT, away = sign > 0 ? LEFT : RIGHT;
    int face = sign > 0 ? FACE_RIGHT : FACE_LEFT;
    bool facing = e.facing == sign, quick = e.flags & QUICK;
    bool ready_attack = threatening(p, b, index, target);
    bool clear = path_free(b, e.cell, b.units[target].cell);
    bool can_retreat = inside(b, e.cell - sign) && at(b, e.cell - sign) < 0;
    bool corrupt = e.flags & CORRUPTED;
    bool valued = false;
    for (int i = 0; i < e.count; ++i) valued |= e.queue[i].value > 0;
    const int* tile = p.standard;
    if (e.kind == PROGENY) {
        if (e.first_turn) return WAIT;
        return e.count ? FIRE : set_tile(e, tile[U_EXPLOSION]);
    }
    if (e.kind == SHIELDER) {
        if (e.first_turn || previous == FIRE || (previous == LOAD && !quick)) return WAIT;
        bool others = false, unshielded = false, ahead = false;
        for (int i = 1; i < b.count; ++i) if (i != index && on_board(b.units[i])) {
            const Unit& ally = b.units[i];
            others |= ally.kind != THORNS;
            unshielded |= !ally.shield;
            ahead |= !ally.shield && (ally.cell - e.cell) * e.facing > 0;
        }
        if (!others) {
            if (can_retreat) return facing ? away : face;
            return shield_self(p, e, e.facing > 0 ? FACE_LEFT : FACE_RIGHT);
        }
        if (!unshielded) {
            if (!facing) return face;
            if (can_retreat) return away;
            return shield_self(p, e, WAIT);
        }
        if (!ahead) return e.facing > 0 ? FACE_LEFT : FACE_RIGHT;
        return e.count ? FIRE : set_tile(e, tile[U_ALLIED_SHIELD]);
    }
    if (e.kind == KABUKAI || e.kind == SATO) {
        if (e.kind == SATO) {
            if (e.first_turn) return WAIT;
            if (e.ai_act < 0 || e.ai_flag < 0) return ready_attack ? FIRE : WAIT;
            if (e.ai_act < 5 && e.ai_flag) {
                if (!facing) return face;
                if (previous == FIRE) return away;
                if (holds(p, e, U_MAKU)) return FIRE;
                e.count = 0;
                return set_tile(e, tile[U_MAKU]);
            }
        }
        if (!e.count || (e.kind == KABUKAI && e.count != 1)) {
            if (e.first_turn) return WAIT;
            if (!facing) return face;
            return previous == FIRE ? away : set_tile(e, tile[U_COPY_MIRROR]);
        }
        if (holds(p, e, U_COPY_MIRROR)) {
            bool can_copy = sato_hand(p,b,e.kind==KABUKAI) != 0;
            return can_copy ? FIRE : (facing ? away : face);
        }
        if (previous == FIRE && (e.kind == SATO || !quick)) return WAIT;
        if (p.defs[e.queue[0].id].kind == UNKNOWN) return WAIT;
        if (!p.defs[e.queue[0].id].count) {
            if (e.kind == SATO) e.ai_flag = 1;
            return FIRE;
        }
        bool ready = false;
        int reposition = closest_strike(p, b, index, e.count, ready);
        if (ready && e.kind == SATO) e.ai_flag = 1;
        return ready ? FIRE : reposition;
    }
    if (e.kind == SWAPPER) {
        if (e.ai_wait < 0 || previous == LOAD) return WAIT;
        if (e.count) { e.ai_wait = 3; return FIRE; }
        if (e.ai_wait > 0) { --e.ai_wait; return WAIT; }
        return set_tile(e, tile[U_BOSS_SWAP]);
    }
    if (e.kind == SHOGUN_SUMMONER) {
        if (previous == LOAD) return WAIT;
        if (e.count) {
            int others = 0;
            for (int j = 1; j < b.count; ++j) others += b.units[j].kind == SHOGUN_SUMMONER;
            e.ai_wait = others == 2 ? 7 : 4;
            return FIRE;
        }
        if (e.ai_wait < 0) return WAIT;
        if (e.ai_wait) { --e.ai_wait; return WAIT; }
        return set_tile(e, tile[U_UNKNOWN]);
    }
    if (e.kind == KOWA) {
        if (previous == LOAD || previous == FIRE) return WAIT;
        if (can_retreat) return away;
        if (!facing) return face;
        if (!e.count) {
            if (!e.shield && !named(p, e.last, U_SHIELD)) return set_tile(e, tile[U_SHIELD]);
            if (corrupt && !clear && !corruption_active(b)) return set_tile(e, wave_tile(p, b, e));
            return set_tile(e, tile[U_SMOKE]);
        }
        return valued && !ready_attack ? WAIT : FIRE;
    }
    if (e.kind == STATUE) {
        if (e.pattern < 0) return ready_attack ? FIRE : WAIT;
        if (!e.pattern) e.pattern = corrupt && e.hp < e.maximum / 3 ? (e.cell == (b.cells - 1) / 2 ? 3 : 2) : 1;
        if ((previous == LOAD && e.pattern == 1) || previous == FIRE) return WAIT;
        if (e.count == 3) {
            int wait = e.ai_count >= 0 ? e.ai_count : (corrupt ? 0 : (previous == LOAD ? 1 : -1));
            if (wait < 0) return ready_attack ? FIRE : WAIT;
            if (!wait) { e.pattern = 0; return FIRE; }
            e.ai_count = wait - 1;
            return WAIT;
        }
        e.ai_count = corrupt ? 0 : 1;
        const int center[3] = {U_ORIGIN, U_SWIRL, U_TESSEN}, away_from_center[3] = {U_ARROW, U_TURN, U_ARROW};
        return set_tile(e, tile[e.pattern == 1 ? U_UNKNOWN : (e.pattern == 2 ? center[e.count] : away_from_center[e.count])]);
    }
    if (e.kind == TWIN_MAIN || e.kind == TWIN_SIDE) {
        if (e.first_turn && !corrupt) return WAIT;
        if (previous == FIRE) return clear ? toward : WAIT;
        if (previous == LOAD && !corrupt && !(e.count == 1 && holds(p, e, U_DASH))) return WAIT;
        if (!clear) {
            if (can_retreat) return away;
            if (!holds(p, e, U_SPEAR) && !holds(p, e, U_HAMMER) && !holds(p, e, U_TWIN_DRAW)) {
                e.count = 0;
                return set_tile(e, tile[U_SPEAR]);
            }
            return ready_attack ? FIRE : WAIT;
        }
        bool blocked = false;
        for (int i = 1; i < b.count; ++i) if (i != index) blocked |= !path_free(b, b.units[i].cell, b.units[0].cell);
        if (ready_attack) return FIRE;
        if (!facing) return face;
        if (blocked) {
            if (!e.count) {
                for (int landing = b.units[target].cell + sign; inside(b, landing); landing += sign)
                    if (at(b, landing) < 0) return set_tile(e, tile[U_SHADOW_DASH]);
                return set_tile(e, tile[U_DASH]);
            }
            if (e.count == 1 && holds(p, e, U_DASH)) return set_tile(e, tile[U_TOSS]);
            if (holds(p, e, U_DASH) && holds(p, e, U_TOSS)) return FIRE;
            return valued ? striking(p, b, index, target, toward, away) : WAIT;
        }
        if (!valued) { e.count = 0; return set_tile(e, tile[U_TWIN_DRAW]); }
        return striking(p, b, index, target, toward, away);
    }
    if (e.kind == FUMIKO) {
        if (previous == FIRE) {
            bool was_attacking = e.pattern == 1;
            e.pattern = 0;
            if (was_attacking) return away;
        }
        if (e.pattern < 0) return ready_attack ? FIRE : WAIT;
        if (!e.pattern) {
            if (b.count <= 3) {
                if (e.ai_count < 0) return ready_attack ? FIRE : WAIT;
                if (e.ai_count == 0) e.pattern = 2;
            }
            if (!e.pattern) { if (e.ai_count >= 0) --e.ai_count; e.pattern = 1; }
        }
        if (e.pattern == 2) {
            e.ai_count = 3;
            if (!facing) return face;
            return e.count < (corrupt ? 3 : 2) ? set_tile(e, tile[U_SUMMON]) : FIRE;
        }
        if (threatening(p, b, index, target, true)) return FIRE;
        if (!facing) return face;
        if (previous == FIRE) return away;
        if (!e.count) return set_tile(e, tile[U_UNKNOWN]);
        return valued && clear ? striking(p, b, index, target, toward, away) : WAIT;
    }
    if (e.kind == BARU) {
        if (!facing) return face;
        if (e.pattern < 0) return ready_attack ? FIRE : WAIT;
        if (!e.pattern) {
            if (e.previous_pattern < 0) return ready_attack ? FIRE : WAIT;
            set_pattern(e, e.previous_pattern == 1 ? 2 : (clear ? 1 : 3));
        } else if (e.pattern == 1 && !clear) {
            e.count = 0;
            set_pattern(e, 3);
        }
        if (e.pattern == 2) {
            if (!e.count) return set_tile(e, tile[inside(b, e.cell - e.facing) ? U_BACK_CHARGE : U_DRAGON]);
            if (e.count == 1) return set_tile(e, tile[U_BARRICADE]);
            return e.count == 2 ? FIRE : WAIT;
        }
        if ((previous == LOAD && !corrupt) || (previous == FIRE && e.pattern == 3)) return WAIT;
        if (!e.count) return set_tile(e, tile[U_UNKNOWN]);
        if (e.pattern == 3) return e.count == 1 ? FIRE : WAIT;
        if (ready_attack) return FIRE;
        if (valued && clear) return striking(p, b, index, target, toward, away);
        return holds(p, e, U_SUMMON) ? FIRE : WAIT;
    }
    if (e.kind == IEYASU) {
        if (!facing) return face;
        if (e.pattern < 0) return ready_attack ? FIRE : WAIT;
        if (!e.pattern) {
            if (b.count != 3) return ready_attack ? FIRE : WAIT;
            e.pattern = 4;
        }
        if (e.pattern == 1) {
            if (!e.count) return set_tile(e, tile[U_DASH]);
            if (e.count == 1) return set_tile(e, tile[U_PATIENCE]);
            return previous != LOAD && clear ? FIRE : WAIT;
        }
        if (e.pattern == 2) { e.pattern = 0; return away; }
        if (e.pattern == 3 || e.pattern == 4) {
            if (!e.count) return set_tile(e, tile[e.pattern == 3 ? U_ORIGIN : U_SUMMON]);
            return previous == LOAD && !corrupt ? WAIT : FIRE;
        }
        if (!e.count) return set_tile(e, tile[U_NAGIBOKU]);
        bool ready = false; int reposition = closest_strike(p, b, index, 1, ready);
        return ready ? FIRE : reposition;
    }
    if (e.kind == HIDEYOSHI) {
        if (!facing) return face;
        if (e.pattern <= 0 || e.pattern > 8) return ready_attack ? FIRE : WAIT;
        const int order[8][3] = {{U_ORIGIN,U_SWIRL,U_EARTH},{U_SUMMON,-1,-1},{U_BACK_CHARGE,U_MIRROR,U_SPEAR},
            {U_DASH,U_BOMB,U_BACK_CHARGE},{U_SWIRL,U_MIRROR,U_SWIRL},{U_WAVE_LEFT,-1,-1},
            {U_HAMMER,U_TURN,U_HAMMER},{U_CURSE,U_TURN,U_CURSE}};
        if (e.count < 3 && order[e.pattern - 1][e.count] >= 0)
            return set_tile(e, e.pattern == 6 ? wave_tile(p, b, e) : tile[order[e.pattern - 1][e.count]]);
        return e.pattern == 4 && !clear ? WAIT : FIRE;
    }
    if (e.kind == NOBUNAGA) {
        if (threatening(p, b, index, target, true)) return FIRE;
        if (!facing) return face;
        if (previous == FIRE) return corrupt ? (clear ? toward : WAIT) : away;
        if (!e.count) {
            // The actual card is unobserved. Only the reply audit supplies
            // concrete alternatives. Do not promote a stress case to an intent.
            if (corrupt && !b.wave_landed && !(b.unknown&256)) {
                for (int j=1;j<p.board.count;++j) {
                    const Unit& shown=p.board.units[j];
                    if (shown.kind!=NOBUNAGA || shown.count || shown.action==LOAD || shown.action==FIRE) continue;
                    b.unknown|=256;
                    return set_tile(e,tile[U_UNKNOWN]);
                }
            }
            return set_tile(e, tile[U_UNKNOWN]);
        }
        if (valued && clear) return striking(p, b, index, target, toward, away);
        return holds(p, e, U_SUMMON) ? FIRE : WAIT;
    }
    if (e.kind == SHOGUN_ONE) {
        if (!facing) return face;
        if (previous == FIRE) return away;
        // The unrevealed draw can be Charge. Forecast its Charge/Spear threat until a real tile is shown.
        if (!e.count) { b.unknown |= 256; return set_tile(e, tile[U_CHARGE]); }
        if (e.count == 1 && holds(p, e, U_CHARGE)) return set_tile(e, tile[U_SPEAR]);
        if (ready_attack || !valued) return FIRE;
        return clear ? striking(p, b, index, target, toward, away) : WAIT;
    }
    if (e.kind == SHOGUN_TWO) {
        if (e.first_turn) return WAIT;
        if (!facing) return face;
        if (!e.pattern && e.previous_pattern == 4) set_pattern(e, 5);
        if (e.pattern <= 0) return ready_attack ? FIRE : WAIT;
        if (e.pattern == 1 && e.count < 2) return set_tile(e, tile[e.count == 0 ? U_CHARGE : U_SWIRL]);
        if (e.pattern == 2 && e.count < 2) return set_tile(e, tile[e.count == 0 ? U_BACK_CHARGE : U_MIRROR]);
        if (e.pattern == 3) {
            if (!e.count) return set_tile(e, tile[e.cell == (b.cells - 1) / 2 ? U_BARRAGE : U_ORIGIN]);
            if (e.count == 1 && holds(p, e, U_ORIGIN)) return set_tile(e, tile[U_BARRAGE]);
        }
        if (!e.count && (e.pattern == 4 || e.pattern == 5)) return set_tile(e, tile[e.pattern == 4 ? U_SHURIKEN : U_ORIGIN]);
        set_pattern(e, e.pattern == 2 ? 4 : 0);
        return FIRE;
    }
    if (e.kind == SUMMONER) {
        if (e.ai_wait < 0) return WAIT;
        if (e.ai_wait > 0) { --e.ai_wait; return WAIT; }
        if (previous == WAIT && e.count == 0) return set_tile(e, tile[U_SUMMON]);
        if (previous != FIRE && previous != LOAD && holds(p, e, U_SUMMON) && e.ai_full >= 0) {
            e.ai_wait = e.ai_full; return FIRE;
        }
        return e.count == 0 && previous != FIRE && previous != LOAD ? set_tile(e, tile[U_SUMMON]) : WAIT;
    }
    if (e.kind == IWAO) {
        if (previous == LOAD && !(e.flags & CORRUPTED)) return WAIT;
        if (holds(p, e, U_DASH)) {
            if (!facing) return face;
            if (e.count == 1) return previous == LOAD ? WAIT : set_tile(e, tile[U_SPEAR]);
            return e.count == 2 && clear ? FIRE : WAIT;
        }
        if (ready_attack) return FIRE;
        if (!facing) return face;
        if (previous == FIRE) return away;
        // Spear remains a possible draw. Keep its threat in the forecast when the actual draw is still hidden.
        if (!e.count) { b.unknown |= 256; return set_tile(e, tile[U_SPEAR]); }
        if (e.count == 1 && holds(p, e, U_EARTH) && mag(e.cell - b.units[target].cell) == 1)
            return set_tile(e, tile[U_SWIRL]);
        if (valued && clear) return striking(p, b, index, target, toward, away);
        return holds(p, e, U_SUMMON) ? FIRE : WAIT;
    }
    if (e.kind == DAISUKE) {
        if (!facing) return face;
        if (previous == FIRE) return away;
        if (previous == LOAD && !(e.flags & CORRUPTED)) return WAIT;
        if (!e.count) return set_tile(e, tile[U_UNKNOWN]);
        if (e.count == 1 && holds(p, e, U_CHARGE)) return previous == LOAD ? WAIT : set_tile(e, tile[U_KATANA]);
        if (ready_attack) return FIRE;
        if (valued && clear) return striking(p, b, index, target, toward, away);
        return holds(p, e, U_SUMMON) ? FIRE : WAIT;
    }
    if (e.kind == REI) {
        if (e.first_turn) return set_tile(e, tile[U_SUMMON]);
        if (!facing) return face;
        if (previous == FIRE) return away;
        if (previous == LOAD && !(e.flags & CORRUPTED)) return WAIT;
        if (target == 0 && !e.count) return set_tile(e, tile[U_UNKNOWN]);
        if (target != 0 && (!e.count || (e.count == 1 && !holds(p, e, U_DRAGON)))) {
            e.count = 0;
            return set_tile(e, tile[U_DRAGON]);
        }
        if (e.count == 1 && holds(p, e, U_CHARGE)) return previous == LOAD ? WAIT : set_tile(e, tile[U_DRAGON]);
        if (e.count == 1 && holds(p, e, U_BACK_CHARGE)) return set_tile(e, tile[U_SUMMON]);
        if (holds(p, e, U_SUMMON) || ready_attack) return FIRE;
        return valued && clear ? striking(p, b, index, target, toward, away) : WAIT;
    }
    if (e.kind == TWIN) {
        if (previous == LOAD && !quick) return WAIT;
        if (ready_attack) return FIRE;
        if (previous == FIRE) return away;
        if (!facing) return face;
        if (!e.count) return set_tile(e, tile[U_SWIRL]);
        return valued && clear ? striking(p, b, index, target, toward, away) : WAIT;
    }
    if (!facing) return face;
    if (e.kind == GUARDIAN) {
        if (previous == FIRE && clear) return toward;
        if (previous == LOAD) return quick && ready_attack ? FIRE : (clear ? toward : WAIT);
        if (ready_attack) return FIRE;
        if (!e.count) return set_tile(e, tile[U_KATANA]);
        return valued && clear ? striking(p, b, index, target, toward, away) : WAIT;
    }
    if (previous == FIRE) return e.kind == ARCHER ? WAIT : away;
    if (e.kind == GRAPPLER || e.kind == SHADOW_DASHER) {
        if (e.kind == GRAPPLER && previous == LOAD && e.count == 2 && !quick) return WAIT;
        if (!e.count) return set_tile(e, tile[e.kind == GRAPPLER ? U_HOOK : U_CHARGE]);
        if (e.count == 1) return set_tile(e, tile[U_KATANA]);
    } else if (e.kind == BLIGHT) {
        if (!e.count) return set_tile(e, tile[U_CHARGE]);
        return ready_attack ? FIRE : WAIT;
    } else if (e.kind == SHINOBI) {
        if (!e.count) {
            if (e.last < 0) return WAIT;
            // ShinobiEnemy.AIPickAction writes prevAttack when choosing the tile.
            e.last = tile[e.last == tile[U_SHURIKEN] ? U_SMOKE : U_SHURIKEN];
            return set_tile(e, e.last);
        }
    } else {
        if (previous == LOAD && !quick) return WAIT;
        if (e.kind == WARDEN) {
            if (!e.count) return e.last < 0 ? WAIT : set_tile(e, tile[e.last == tile[U_CURSE] ? U_SUMMON : U_CURSE]);
            if (holds(p, e, U_SUMMON) || threatening(p, b, index, target, true)) return FIRE;
        }
        if (!e.count) {
            int t = e.kind == YARI ? U_SPEAR : e.kind == ARCHER ? U_ARROW :
                e.kind == SNIPER ? U_VOLLEY : e.kind == CHARGER ? U_CHARGE : U_KATANA;
            return set_tile(e, tile[t]);
        }
        if (e.kind == SNIPER) return valued ? FIRE : WAIT;
        if (e.kind == ARCHER || e.kind == CHARGER) return ready_attack ? FIRE : WAIT;
    }
    if (ready_attack) return FIRE;
    return (valued || e.kind == WARDEN) && clear ? striking(p, b, index, target, toward, away) : WAIT;
}
__device__ void move_enemy(Board& b, int i) {
    Unit& e = b.units[i];
    if (e.moved) return;
    int dir = e.action == LEFT ? -1 : 1;
    int cell = e.cell + dir;
    e.moved = 1;
    int other = at(b, cell);
    if (e.kind == STRIDER || e.kind == FUMIKO) {
        while (inside(b, cell) && other < 0) { cell += dir; other = at(b, cell); }
        if (other > 0 && !b.units[other].moved && b.units[other].action == e.action) move_enemy(b, other);
        e.cell = run(b, e.cell, dir);
    } else if (inside(b, cell)) {
        if (other > 0 && !b.units[other].moved && b.units[other].action == e.action &&
            inside(b, cell + dir) && at(b, cell + dir) < 0) move_enemy(b, other);
        if (at(b, cell) < 0) e.cell = cell;
    }
}
__device__ void soul_turn(const Input& p, Board& b, int index, Events& events) {
    Unit& soul = b.units[index];
    if (soul.hp <= 0 || b.units[0].hp <= 0) return;
    int previous = soul.action;
    if (!(soul.flags & HOVERING)) {
        if (soul.ai_flag != 1) return;
        soul.flags |= HOVERING;
        soul.ai_flag=0;
        if (!p.mechanical_fixes) soul.ice=soul.poison=soul.curse=0;
        if (soul.phase == 1 && soul.hp < soul.maximum / 2) {
            soul.phase = 2;
            soul_pattern(soul, 3);
        }
    } else if (previous == FIRE) {
        for (int j = 0; j < soul.count && soul.hp > 0; ++j) fire(p, b, index, soul.queue[j], false, events);
        soul.count = 0;
        bool more = (soul.pattern == 2 && soul.ai_count > 0) ||
                    (soul.pattern == 1 && (soul.ai_wait > 0 || soul.ai_act > 0));
        if (!more) soul_pattern(soul, 0);
    } else if (previous == LOAD && soul.count < STACK) {
        int tile = soul.next >= 0 ? soul.next : p.standard[U_UNKNOWN];
        const Attack& def = p.defs[tile];
        soul.queue[soul.count++] = {tile, def.value, def.target, named(p, tile, U_SUMMON) ? DOUBLE : def.effect};
        soul.last = tile;
    }
    if (soul.hp > 0 && (soul.flags & HOVERING)) {
        soul.next = -1;
        soul.action = soul_choice(p, b, soul, previous);
        soul.first_turn = 0;
    }
}
__device__ void finish(const Input& p, Board& b, MoveCode move, bool swapped, bool score_only) {
    b.boosted = 0;
    int extra = p.mindfulness && move.kind == WAIT;
    for (int i = 0; i < b.tiles_count; ++i) {
        Tile& tile = b.tiles[i];
        // BladeOfPatienceAttack.UponEndOfTurn runs once per paid turn.
        // Reordering retains a physical blade. Returning it to hand, including
        // an omitted or replaced tile, clears the bonus after the whole volley.
        if (p.defs[tile.shot.id].kind == PATIENCE) {
            if (!queued(b, i)) tile.shot.value = tile.base;
            else if (move.kind != LOAD || move.a != i || tile.free_play)
                tile.shot.value = lo(9, tile.shot.value + 1);
        }
        if (!(move.kind == FIRE && (i == move.a || i == move.b || i == move.c)) && !ready(tile))
            tile.charge = lo(tile.cooldown, tile.charge + 1 + (extra && !queued(b, i)));
    }
    if (!swapped) b.swap_charge = lo(b.swap_cooldown, b.swap_charge + 1 + extra);
    int next = 1;
    for (int i = 1; i < b.count; ++i) if (b.units[i].hp > 0) {
        if (next != i) b.units[next] = b.units[i];
        ++next;
    }
    b.count = next;
    for (int i = 2; i < b.count; ++i) {
        if (b.units[i].cell >= b.units[i-1].cell) continue;
        Unit u = b.units[i]; int j = i;
        while (j > 1 && u.cell < b.units[j - 1].cell) { b.units[j] = b.units[j - 1]; --j; }
        b.units[j] = u;
    }
    if (b.wave != 999 && !b.won) {
        if (b.count == 2) b.wave = lo(b.wave, 6);
        --b.wave;
        // Positive = known crowd threshold from the public encounter rules.
        // Negative = observed crowding only. Do not infer the next hidden enemy pool.
        if (!b.last) {
            bool known = b.held > 0;
            // Negative held stores minus the count at the blocked observation.
            // At or above that count it is still blocked. After a casualty we
            // cannot predict the hidden threshold, so stop at the first due
            // turn for a new observation. An observed open room (held == 0)
            // also stops at that boundary, including after a new spawn.
            bool blocked = known ? b.count - 1 >= b.held : (b.held < 0 && b.count - 1 >= -b.held);
            if (!known && !blocked && b.wave <= 0) b.unknown |= 1;
            if (b.count == 1 || (b.wave <= 0 && !blocked)) b.wave_landed = 1;
        }
    }
    for (int i = 1; i < b.count; ++i) {
        Unit& e = b.units[i];
        // A discarded scoring probe does not consume intent-only changes.
        // Keep the full pass for mixed boards, whose AI can change the board.
        score_only &= (e.kind >= ASHIGARU && e.kind <= WARDEN) ||
                      e.kind == PROGENY || e.kind == WALL || e.kind == THORNS;
        // BossRoom.ProcessTurn runs after status effects and before DecideNextAction.
        // Kowa counts himself. Missing clock in an older log means a possible summon.
        if (e.kind == KOWA && b.units[0].hp > 0 && !b.won &&
            b.count - 1 < (e.ai_full > 0 ? e.ai_full : 3)) {
            if (e.ai_wait > 0) --e.ai_wait;
            if (e.ai_wait <= 0) {
                b.unknown |= 1;  // A reinforcement boundary, never a completed boss phase.
                b.wave_landed = 1; // Re-read the new layout before the next input.
            }
        }
        e.moved = 0;
        if (e.ice > 0) --e.ice;
        if (e.stun > 0) --e.stun;
        if (e.blind > 0) --e.blind;
    }
    for (int i = 1; !score_only && i < b.count; ++i) {
        Unit& e = b.units[i];
        if (e.flags & HOVERING) continue;
        int previous = e.action;
        e.next = -1;
        e.action = enemy_choice(p, b, i, previous);
        e.first_turn = 0;
        if (e.action == LEFT || e.action == RIGHT) {
            int cell = e.cell + (e.action == LEFT ? -1 : 1);
            if (!inside(b, cell) || at(b, cell) >= 0) e.action = WAIT;
        }
        // Enemy intents are decided before the end-of-turn growth hook.
        // A normal load appends one new tile. A Sato copy replaces the volley.
        for (int k = 0; k < e.count; ++k) {
            if (named(p, e.queue[k].id, U_VOLLEY) || p.defs[e.queue[k].id].kind == SKY_SHOT)
                e.queue[k].target = b.units[0].cell;
            if (p.defs[e.queue[k].id].kind == PATIENCE) {
                bool fresh_free = e.queue[k].target == FRESH_FREE_COPY;
                if (fresh_free) e.queue[k].target = -1;
                if (fresh_free || (previous != FIRE && (previous != LOAD || k + 1 != e.count)))
                    e.queue[k].value = lo(9, e.queue[k].value + 1);
            }
        }
    }
    sato_intermission(b);
    if (b.count == 1 && (b.wave == 999 || b.last) && !(b.unknown & 16)) b.won = 1;
}
__device__ bool free_load(const Board& b, MoveCode move) {
    return move.kind == LOAD && move.a >= 0 && move.a < b.tiles_count && b.tiles[move.a].free_play;
}
__device__ bool unpaid(const Board& after, MoveCode move) {
    return (move.kind == FLIP && after.free_flip_used) || free_load(after, move);
}
__device__ __noinline__ void step(const Input& p, Board& b, MoveCode move, Events& e, bool score_only=false) {
    if (free_load(b,move)) {
        // Submitting a Free Play tile only edits the queue. No time passes.
        hero_move(p,b,move,e);
        return;
    }
    bool solo_nobu=b.count==2 && b.units[1].kind==NOBUNAGA;
    if (p.free_flip && move.kind == FLIP) {
        if (b.free_flip_used) b.units[0].curse = 1;
        hero_flip(p, b, e);
        // A free kick may finish combat without advancing cooldowns or enemy intents.
        if (b.special == SHARP_TURN && e.kills) {
            int next = 1;
            for (int i = 1; i < b.count; ++i) if (b.units[i].hp > 0) b.units[next++] = b.units[i];
            b.count = next;
            sato_intermission(b);
            if (next == 1 && !(b.unknown & 16)) {
                if (b.wave == 999 || b.last) b.won = 1; else b.wave_landed = 1;
            }
        }
        b.free_flip_used = 1;
        return;
    }
    b.free_flip_used = 0;
    // BeginningOfCombatTurn is after the free command early returns.
    for(int i=0;i<b.count;++i) {
        Unit& u=b.units[i];
        u.guard=u.counter=u.counter_effect=0; u.flags&=~65536;
    }
    if (b.units[0].stun > 0) --b.units[0].stun;

    bool swapped = false;
    if (move.kind == LEFT || move.kind == RIGHT) {
        int cells[UNITS]; if (b.trap_count) record_cells(b, cells);
        swapped = move_hero(p, b, move.kind == LEFT ? -1 : 1, e);
        if (b.trap_count) spring_traps(p, b, cells, e); // Includes normal steps onto hostile caltrops.
    } else hero_move(p, b, move, e);
    if (b.drop_count) collect_here(b);
    int hazards_before = b.hazard_count;
    int soul = -1;
    for (int i = 1; i < b.count; ++i) if (b.units[i].hp > 0) {
        Unit& a = b.units[i];
        if (a.kind == SOUL) {
            soul = i;
            if ((a.flags & HOVERING) && (a.action == LEFT || a.action == RIGHT))
                a.cell = hi(0, lo(b.cells - 1, a.cell + (a.action == LEFT ? -1 : 1)));
            continue;
        }
        if (a.action == FACE_LEFT || a.action == FACE_RIGHT) a.facing = a.action == FACE_LEFT ? -1 : 1;
        if (a.action == LEFT || a.action == RIGHT) {
            int cells[UNITS]; if (b.trap_count) record_cells(b, cells);
            move_enemy(b, i);
            if (b.trap_count) spring_traps(p, b, cells, e);
        }
    }
    for (int i = 1; i < b.count; ++i) {
        Unit& a = b.units[i];
        if (a.hp <= 0 || a.kind == SOUL || a.action != FIRE || b.units[0].hp <= 0) continue;
        for (int k = 0; k < a.count && a.hp > 0 && b.units[0].hp > 0 && !a.ice && !a.stun; ++k)
            fire(p, b, i, a.queue[k], false, e);
        a.blind = 0;
        if ((a.kind == SATO || a.kind == KABUKAI) && a.hp > 0 && !a.ice && !a.stun && holds(p,a,U_COPY_MIRROR)) {
            sato_copy(p,b,a);
            continue;
        }
        int copies = 0;
        for (int k = 0; k < a.count; ++k) if (named(p, a.queue[k].id, U_COPY_MIRROR))
            a.queue[copies++] = {p.standard[U_UNKNOWN_COPY], 0, -1, PLAIN};
        a.count = copies;
        if (a.kind == BARU && a.pattern >= 0) set_pattern(a, 0);
        if (a.kind == HIDEYOSHI && a.pattern >= 0) a.pattern = 0;
        if (a.kind == IEYASU && a.pattern >= 0) a.pattern = a.pattern == 1 ? 2 : 0;
    }
    for (int i = 1; i < b.count; ++i) {
        Unit& a = b.units[i];
        if (a.hp <= 0 || a.kind == SOUL || a.action != LOAD || a.count == STACK) continue;
        int tile = a.next >= 0 ? a.next : p.standard[U_UNKNOWN];
        const Attack& def = p.defs[tile];
        int effect = (a.flags & DOUBLE_ELITE) && !(a.kind == GRAPPLER && tile == p.standard[U_HOOK]) &&
            !(a.kind == SHADOW_DASHER && tile == p.standard[U_CHARGE]) &&
            !(a.kind == KABUKAI && def.kind == MIRROR_COPY) &&
            !(a.kind == WARDEN && tile == p.standard[U_CURSE]) ? DOUBLE : def.effect;
        if ((a.flags & CORRUPTED) && ((a.kind == KOWA && def.kind == SMOKE) ||
                (a.kind == REI && def.kind == SUMMON))) effect = DOUBLE;
        if (solo_nobu && a.kind==NOBUNAGA && def.kind==SUMMON) effect=DOUBLE;
        if (a.kind == SATO && def.kind == MIRROR_COPY)
            effect = (a.flags & CORRUPTED) ? DOUBLE : PLAIN;
        a.queue[a.count++] = {tile, def.value, def.target, effect};
        if (def.kind == UNKNOWN) b.unknown |= 4;
        if (a.next >= 0) a.last = a.next;
    }
    if (soul >= 0 && !p.mechanical_fixes) soul_turn(p, b, soul, e);
    for (int i = 0; i < b.count; ++i) if (b.units[i].poison>0 && (on_board(b.units[i]) ||
           (p.mechanical_fixes && i==soul && b.units[i].hp>0))) {
        hit(p, b, -1, i, 1, 0, false, false, false, e);
        --b.units[i].poison;
    }
    for (int i = 0; i < b.count; ++i) if (on_board(b.units[i]) && b.units[i].burn > 0) {
        --b.units[i].burn;
        hit(p, b, -1, i, b.units[i].flags & PLAYER_WALL ? 2 : 1, 0, false, false, false, e);
    }
    // Agent.ProcessEndOfTurnStatusEffects ticks poison then ice.
    if (b.units[0].ice > 0) --b.units[0].ice;
    strike_hazards(p, b, hazards_before, e);
    // MechanicalFixes preserves statuses during ascent and ticks airborne
    // poison in ProcessEndOfTurnTasks before the boss processes its turn.
    if (soul >= 0 && p.mechanical_fixes) soul_turn(p,b,soul,e);
    if (b.lights >= 0) for (int i = 1; i < b.count; ++i) {
        const Unit& u = b.units[i];
        if (u.kind != NOBUNAGA || u.hp <= 0) continue;
        if (b.previous_hp >= 0 && u.hp < b.previous_hp && !b.lights_guessed) {
            unsigned all = (1u << b.cells) - 1u;
            unsigned free = all & ~(b.lights | (1u << u.cell));
            int count = u.hp * 1000 > 333 * u.maximum ? 2 : 1;
            if (!(u.flags & CORRUPTED) && u.hp * 1000 > 666 * u.maximum) count = 3;
            b.lights_guessed = __popc(free) > count;
            if (b.lights_guessed) {
                // A new light layout is visible before the next hero commitment.
                // Do not grant a hit on every cell by treating all as lit.
                b.unknown |= 128;
                b.wave_landed = 1;
            }
            b.lights = free;
        }
        b.previous_hp = u.hp;
    }
    if (b.drop_count) collect_here(b); // including forced displacements
    finish(p, b, move, swapped, score_only);
}

// A lone statue cannot be swapped. Do not infer uselessness merely from the
// first target: a spear can remove a Heavy unit earlier in the same volley.
__device__ int dormant_smoke(const Board& b) {
    return b.count==2 && b.units[1].kind==STATUE && !movable(b,1) &&
           (b.wave==999 || b.last) && !(b.unknown&(1|2|16)) ? b.smoke_mask : 0;
}
// Generate all legal openings and use the same generator for every simulated board.
template<class Visitor> __device__ void legal(const Board& b, Visitor& visit, bool allow_flip, bool allow_free_load=true, bool exhaustive=false) {
    visit({WAIT, -1, -1, -1});
    if (b.units[0].stun || b.units[0].ice) return;
    if (allow_flip) visit({FLIP, -1, -1, -1});
    if (can_step(b, -1)) visit({LEFT, -1, -1, -1});
    if (can_step(b, 1)) visit({RIGHT, -1, -1, -1});
    int usable[TILES], count = 0;
    for (int i = 0; i < b.queued; ++i) usable[count++] = b.queue[i];
    int dormant=exhaustive?0:dormant_smoke(b);
    for (int i = 0; i < b.tiles_count; ++i) {
        if (!ready(b.tiles[i]) || queued(b, i) || (dormant&(1<<i))) continue;
        if (b.tiles[i].free_play) {
            if (count>=TILES) return;
            usable[count++] = i;
            if (!exhaustive && (!allow_free_load || b.tiles[i].free_play != FREE_BLADE)) continue;
        }
        if (b.queued < STACK) visit({LOAD, i, -1, -1});
        if (exhaustive || b.queued==STACK) for (int n = 0; n < b.queued; ++n) {
            // A second free blade can already fire directly. Do not create
            // zero-turn cycles by repeatedly exchanging two free blades.
            if (!exhaustive && b.tiles[i].free_play && b.tiles[b.queue[n]].free_play == FREE_BLADE) continue;
            visit({LOAD, i, b.queue[n], -1});
        }
    }
    for (int i = 0; i < count; ++i) {
        visit({FIRE, usable[i], -1, -1});
        for (int j = 0; j < count; ++j) if (j != i) {
            visit({FIRE, usable[i], usable[j], -1});
            for (int k = 0; k < count; ++k) if (k != i && k != j) visit({FIRE, usable[i], usable[j], usable[k]});
        }
    }
}
// Only the Statue matters for the room win. Do not count a future summon
// as cover until an actual body is present in the line of fire.
__device__ int statue_position(const Board& b) {
    const Unit& hero=b.units[0];
    int left=0, value=0;
    for (int i=1;i<b.count;++i) {
        const Unit& u=b.units[i];
        if (u.kind==SUMMONER) left=hi(0,u.hp-u.poison-u.burn);
        if (u.kind!=STATUE) continue;
        int d=u.cell-hero.cell, dist=mag(d);
        int dir=(d>0?1:-1);
        value+=18*(u.maximum-u.hp)+8*u.poison+10*(hero.facing==dir);
        int cover=0;
        for(int k=1;k<b.count;++k) {
            const Unit& v=b.units[k];
            if (on_board(v) && (v.cell-hero.cell)*dir>0 && (u.cell-v.cell)*dir>0)
                cover+=hi(0,v.hp-v.poison)+!!v.shield;
        }
        // A still-hidden ranged draw can only be in the first slot.
        // Cover counts as a positional preference, never a hit cancellation.
        if (u.pattern==1 && (!u.count || u.count==1) && dist>=3)
            value+=5*lo(2,cover);
    }
    if (b.statue_mode==2 && !b.won) value+=left ? 3*lo(10,left) : -175;
    value+=35*b.statue_space;
    return value;
}
__device__ int position(const Board& b) {
    int score = b.units[0].shield * 22 - b.units[0].curse * 35 + (b.swap_charge >= b.swap_cooldown ? 4 : 0);
    if (b.count > 1 && !can_step(b, -1) && !can_step(b, 1)) score -= 40;
    int dormant=dormant_smoke(b);
    for (int i = 0; i < b.tiles_count; ++i) {
        if (dormant&(1<<i)) continue;
        const Tile& t = b.tiles[i];
        if (ready(t)) score += 3 + (queued(b, i) || t.free_play ? t.shot.value * 4 : 0);
        else score -= t.cooldown - t.charge;
    }
    const Unit& h = b.units[0];
    int nearest = b.cells, facing = 0, sides = 0;
    for (int i = 1; i < b.count; ++i) {
        const Unit& a = b.units[i];
        if (a.flags & PLAYER_WALL) continue;
        if (b.statue_mode && a.kind==SUMMONER) continue;
        int d = a.cell - h.cell;
        if (mag(d) < nearest) { nearest = mag(d); facing = d * h.facing > 0 ? 1 : -1; }
        sides |= d > 0 ? 1 : 2;
        score -= 10 * a.hp + 36;
        score += a.ice * 5 + a.curse * 6 + a.poison * 4 - a.shield * 9;
    }
    if (b.statue_mode) score+=statue_position(b);
    return score + b.coins + facing * 6 - nearest * 2 - (sides == 3 ? 18 : 0);
}
struct Rated { MoveCode move; int score, health_risk, shield_breaks, hits; };
__device__ unsigned random_number(unsigned& x) { x ^= x << 13; x ^= x >> 17; x ^= x << 5; return x; }
__device__ bool acceptable(const Board& b, MoveCode move, const Events& e) {
    return !b.invalid && (move.kind != FIRE || !e.wasted);
}
__device__ bool finished(const Board& b) {
    return b.won || b.wave_landed || b.units[0].hp <= 0;
}
__device__ int immediate_health_risk(const Board& b, const Events& event) {
    int severity = b.units[0].hp <= 0 ? DEATH_RISK : event.revived ? REVIVAL_RISK : 0;
    return severity + lo(REVIVAL_RISK - 1, event.lost);
}
__device__ void record_move(Plan& route, const Board& board, MoveCode move, const Events& event,
                            int depth, bool track_progress) {
    int turn = route.length++;
    route.actions[turn] = move;
    if (event.special_used) {
        int& bits=turn<32?route.special_steps:route.special_high;
        bits |= (int)(1u << (turn&31));
    }
    route.hits += event.hits;
    route.uses = board.consumptions;
    route.collected = board.collected;
    route.pickup_mask = board.picked_mask;
    if (!turn) route.first_pickups = board.collected;
    if (board.collected && !route.pickup_at) {
        route.pickup_at=turn+1; route.pickup_cell=board.first_cell; route.pickup_type=board.first_item;
    }
    route.trade=board.trade;
    route.stock_gain=board.acquired_value-board.spent_value;
    route.turns += !unpaid(board,move);
    if (!turn) route.first_hits = event.hits;
    if (board.chance_count && !route.split) {
        route.split = turn + 1;
        // Distinct masks certify distinguishable observations. A collision
        // only disables pooling, never grants a hidden choice to the policy.
        unsigned seen=0;
        for (int j=1;j<board.count;++j) {
            const Unit& u=board.units[j];
            if (!on_board(u) || !inside(board,u.cell)) continue;
            if (u.ice) seen|=1u<<u.cell;
            if (u.curse) seen|=1u<<(CELLS+u.cell);
            if (u.kind==SATO || u.kind==KABUKAI) for (int t=0;t<u.count;++t)
                seen=seen*16777619u+(unsigned)(u.queue[t].id*16+u.queue[t].effect);
        }
        route.reveal=seen;
        route.draw_mass=board.chance_count==1?board.copy_weight:0;
        // No observation is available between callbacks from the same volley.
        // Branch all combined draws up to a bounded joint support. A larger
        // support or a later command with new randomness stays explicitly open.
        route.span = board.chance_span <= (UNITS-1)*(UNITS-1) ? board.chance_span : board.first_span;
    }
    route.model_unknown = board.unknown | (board.chance_count && board.chance_span!=route.span ? 8 : 0);
    route.boundary = board.wave_landed;
    route.lost += event.lost;
    route.revived += event.revived;
    if (!route.turns || (route.turns==1 && !unpaid(board,move)))
        route.first_revived+=event.revived;
    route.shield_breaks += event.shield_breaks;
    if (route.turns == 1 && !unpaid(board,move)) {
        route.first_hits += turn ? event.hits : 0;
        route.first_lost += event.lost;
        route.first_shield_breaks += event.shield_breaks;
    } else if (!route.turns) {
        route.first_lost += event.lost;
        route.first_shield_breaks += event.shield_breaks;
    }
    int impact = 24 * event.damage + 58 * event.kills + 8 * event.shields;
    route.score += impact + 8 * event.reload + 45 * event.heal;
    route.clear = board.units[0].hp > 0 && !(route.model_unknown & (2|4|8|16|128|256)) && (board.won || (board.count == 1 && board.wave_landed));
    route.complete = board.won && board.units[0].hp > 0 && !(route.model_unknown & (2|4|8|16|128|256));
    route.alive = board.units[0].hp > 0;
    if (board.statue_mode) {
        // Compare only after survival and resource costs. A kill immediately
        // ends the fight, including the supporting Summoner. Never penalize
        // its scripted disappearance or require an extra turn to finish it.
        int hp=0, left=0, left_hp=0;
        for (int i=1; i<board.count; ++i) {
            const Unit& u=board.units[i];
            if (u.kind==STATUE) hp=u.hp;
            if (u.kind==SUMMONER) { left_hp=u.hp; left=hi(0,u.hp-u.poison-u.burn); }
        }
        if (board.statue_mode==2 && !board.won && hp && !left_hp) route.statue_fell=1;
        route.statue_value=board.won ? 100000-route.turns*100-route.statue_fell :
            50000-100*hp-1000*(board.statue_mode==2 && !left)+lo(12,left);
        if (!board.won || route.lost || route.shield_breaks)
            route.statue_value+=board.statue_space*((route.lost || route.shield_breaks) ? 320 : 18);
    }
    if (track_progress) {
        route.progress += hi(1, depth - route.turns + 1) * impact;
        if (route.first_progress > depth && (impact > 0 || route.clear)) route.first_progress = route.turns ? route.turns : 1;
    }
}
__device__ bool same_move(MoveCode a, MoveCode b) {
    return a.kind == b.kind && a.a == b.a && a.b == b.b && a.c == b.c;
}
struct FindMove {
    MoveCode wanted;
    bool found;
    __device__ void operator()(MoveCode move) { found |= same_move(move, wanted); }
};
__device__ bool better_step(const Rated& a, const Rated& b) {
    if (a.health_risk / REVIVAL_RISK != b.health_risk / REVIVAL_RISK) return a.health_risk < b.health_risk;
    if (a.hits != b.hits) return a.hits < b.hits;
    if (a.health_risk != b.health_risk) return a.health_risk < b.health_risk;
    if (a.shield_breaks != b.shield_breaks) return a.shield_breaks < b.shield_breaks;
    return a.score > b.score;
}
__device__ __noinline__ int best_committed_risk(const Input& p,const Board& board,int& trials);
__device__ bool exposed(const Board& b) {
    if (b.hazard_count || b.units[0].poison || b.units[0].burn) return true;
    for (int i=1;i<b.count;++i)
        if (b.units[i].action==FIRE && b.units[i].ice<=1 && on_board(b.units[i])) return true;
    return false;
}
// Discarded probes never escape or participate in whole-object comparisons.
// Only active array elements can be read. Every new slot is assigned on append.
__device__ void copy_probe(Board& dst,const Board& src) {
    for (int i=0;i<src.count;++i) dst.units[i]=src.units[i];
    for (int i=0;i<src.tiles_count;++i) dst.tiles[i]=src.tiles[i];
    for (int i=0;i<src.trap_count;++i) dst.traps[i]=src.traps[i];
    for (int i=0;i<src.hazard_count;++i) dst.hazards[i]=src.hazards[i];
    const int off=(int)((const char*)&src.count-(const char*)&src);
#if defined(__clang__) && !defined(__CUDACC__)
    __builtin_memcpy((char*)&dst+off,(const char*)&src+off,sizeof(Board)-off);
#else
    memcpy((char*)&dst+off,(const char*)&src+off,sizeof(Board)-off);
#endif
}
struct Choices {
    const Input& p; const Board& board; int wanted, seen, count;
    Rated best[6]; Rated requested; unsigned seed; MoveCode sampled; int trials, seek, watch;
    __device__ __noinline__ void operator()(MoveCode move) {
        Board next; copy_probe(next,board); Events e = {};
        // A rollout policy sees the board only. It cannot see the future outcome selector.
        next.scenario = 0;
        ++trials;
        step(p, next, move, e, !watch);
        if (!acceptable(next, move, e)) return;
        int score = position(next) + 24 * e.damage + 58 * e.kills + e.shields * 8 + e.reload * 8 + e.heal * 45 +
            (next.won || (next.count == 1 && next.wave_landed && !(next.units[0].flags & SATO_ROOM)) ? 500 : 0);
        if (seek) score+=approach_value(board,next,seek);
        // A kill can open a previously blocked shot or a dash. Avoid removing
        // cover when no reply prevents the newly revealed attack next turn.
        if (watch && !e.lost && !e.revived && !finished(next) && !next.chance_count &&
            exposed(next) && !(p.free_flip && move.kind==FLIP)) {
            int risk=best_committed_risk(p,next,trials);
            if (risk && risk!=UNKNOWN_RISK) score-=(risk>=DEATH_RISK ? 12000 : 3500);
        }
        Rated choice = {move, score, immediate_health_risk(next, e), e.shield_breaks, e.hits};
        if (seen++ == wanted) requested = choice;
        if (random_number(seed) % seen == 0) sampled = move;
        int n = lo(count, 5);
        if (count == 6 && !better_step(choice, best[n])) return;
        while (n && better_step(choice, best[n - 1])) { best[n] = best[n - 1]; --n; }
        best[n] = choice;
        count = lo(6, count + 1);
    }
};
__device__ void potion(const Input& p, Board& b, int option) {
    if (!option) return;
    if (option<1 || option>DICE || b.stock[option]<=0 || b.bag_count<=0) {
        b.invalid=1; return;
    }
    {
        if (b.bag_count==b.bag_slots && b.drop_count && !b.opened_slot) {
            b.opened_slot=stock_value(b,option);
        }
        b.spent_value+=stock_value(b,option);
        if (--b.stock[option]==0) b.potions&=~(1<<option);
        --b.bag_count;
        ++b.consumptions;
    }
    if (option == HEAL) heal_hero(p, b, 3);
    if (option == SHIELD) { b.units[0].guard &= ~GUARD_FROST; b.units[0].shield = 1; }
    if (option == COOL) {
        for (int j = 0; j < b.tiles_count; ++j) b.tiles[j].charge = b.tiles[j].cooldown;
        b.swap_charge = b.swap_cooldown;
    }
    for (int i = 1; i < b.count; ++i) {
        Unit& e = b.units[i];
        if (!on_board(e)) continue;
        if (option == MASS_POISON && !protected_wall(b,e)) e.poison = 3;
        if (option == MASS_CURSE && !protected_wall(b,e)) e.curse = 1;
        if (option == REFLECT && !(e.flags & HEAVY)) {
            e.facing *= -1;
            if (e.action == LEFT || e.action == RIGHT) e.action = e.action == LEFT ? RIGHT : LEFT;
            if (e.action == FACE_LEFT || e.action == FACE_RIGHT) e.action = e.action == FACE_LEFT ? FACE_RIGHT : FACE_LEFT;
        }
        if (option == FREEZE) freeze(e);
    }
    if (b.drop_count) collect_here(b);
}
__device__ bool usable_potion(const Input& p, const Board& b, int option) {
    const Unit& h = b.units[0];
    if (!option) return true;
    if (option<1 || option>DICE || !b.stock[option] || !(b.potions & (1 << option))) return false;
    if (option == HEAL) return h.hp < h.maximum || (p.overflow_guard && !h.shield);
    if (option == SHIELD) return !h.shield;
    if (option == COOL) {
        if (b.swap_charge < b.swap_cooldown) return true;
        for (int i = 0; i < b.tiles_count; ++i) if (!ready(b.tiles[i])) return true;
        return false;
    }
    for (int i = 1; i < b.count; ++i) if (on_board(b.units[i])) {
        const Unit& e = b.units[i];
        if ((!protected_wall(b,e) && ((option == MASS_POISON && e.poison != 3) || (option == MASS_CURSE && !e.curse))) ||
            (option == REFLECT && movable(b, i)) || (option == FREEZE && (e.flags & FREEZABLE) && e.ice != 4)) return true;
    }
    return false;
}
// Enemy.Confuse returns immediately for ice > 1. Do not infer this
// from the number of reroll outcomes or ignore immovable enemies.
__device__ bool dice_frees_slot(const Board& b) {
    if (!b.stock[DICE] || !b.drop_count || b.bag_count!=b.bag_slots) return false;
    for (int i=1;i<b.count;++i) if (b.units[i].ice<=1) return false;
    return true;
}
__device__ bool can_change_board(const Input& p, int option) {
    const Board& b=p.board;
    if (option==DICE) return dice_frees_slot(b);
    if (usable_potion(p,b,option)) return true;
    // A redundant charge can still be the only legal way to free a slot before
    // reaching a visible life-saving potion. Its use is charged, even if replaced.
    return option>0 && option<DICE && b.stock[option] && b.bag_count>=b.bag_slots &&
           b.units[0].hp<b.units[0].maximum && b.drop_count && target_distance(b,HEAL)<=CELLS;
}
// Valid second moves are already enumerated in v8_openings. Keep their
// exact order, including queue indices, for fixed two-action prefixes.
enum { SAVED_SECONDS=64 };
struct Seconds { unsigned short commands[SAVED_SECONDS]; };
__device__ unsigned short save_move(MoveCode m) {
    return (unsigned short)(m.kind+16*(m.a+1)+256*(m.b+1)+4096*(m.c+1));
}
__device__ MoveCode saved_move(unsigned short v) {
    return {v&15,((v>>4)&15)-1,((v>>8)&15)-1,((v>>12)&15)-1};
}
struct CountMoves {
    const Input& p; const Board& board; int count, trials;
    Seconds* cache;
    __device__ __noinline__ void operator()(MoveCode move) {
        Board next; copy_probe(next,board); Events e = {};
        ++trials;
        step(p, next, move, e, true);
        if (acceptable(next, move, e)) {
            if (cache && count<SAVED_SECONDS) cache->commands[count]=save_move(move);
            ++count;
        }
    }
};
struct FindOpenings {
    const Input& p; const Board& board; Openings& list; int depth;
    __device__ __noinline__ void operator()(MoveCode first) {
        Board after = board; Events e = {};
        step(p, after, first, e);
        if (!acceptable(after, first, e)) return;
        CountMoves seconds = {p, after, 0};
        if (!finished(after) && depth > 1) legal(after, seconds, !p.free_flip || first.kind != FLIP);
        if (list.count>=MAX_FIRST) return;
        list.items[list.count++] = {first, seconds.count};
        list.pairs += seconds.count;
    }
};
extern "C" __global__ void prepare_openings(const Input* input, Openings* pool, int depth, int allow_potions) {
    int option = threadIdx.x;
    if (option >= POTION_ARMS) return;
    Openings& list = pool[option];
    list.count = list.pairs = 0;
    if ((!allow_potions && option) || !can_change_board(*input, option)) return;
    Board start = input->board;
    potion(*input, start, option);
    FindOpenings visitor = {*input, start, list, depth};
    legal(start, visitor, true);
}
extern "C" __global__ void forecast(const Input* input, const Openings* pool, Plan* routes,
                                      int n, int offset, int depth, int opening_budget, int stream, int track_progress) {
    int lane = blockIdx.x * blockDim.x + threadIdx.x;
    if (lane >= n) return;
    const Input& p = *input;
    Board board = p.board;
    Plan result = {};
    int variant = lane + offset;
    unsigned seed = ((unsigned)(variant + 1) + (unsigned)stream * 0x200000u) * 2654435761u;
    int firsts = 0, pairs = 0;
    for (int i = 0; i < POTION_ARMS; ++i) { firsts += pool[i].count; pairs += pool[i].pairs; }
    if (!firsts) { routes[lane] = result; return; }
    int pair_seeds = lo(pairs, hi(0, opening_budget - firsts));
    bool seeded_pair = variant >= firsts && variant < firsts + pair_seeds;
    int slot = seeded_pair ? (int)(((long long)(variant - firsts) * pairs) / pair_seeds) : variant % firsts;
    int option = 0;
    for (; option < POTION_ARMS - 1; ++option) {
        int size = seeded_pair ? pool[option].pairs : pool[option].count;
        if (slot < size) break;
        slot -= size;
    }
    int root = 0, second = -1;
    if (seeded_pair) {
        while (slot >= pool[option].items[root].seconds) slot -= pool[option].items[root++].seconds;
        second = slot;
    } else root = slot;
    result.root = option * MAX_FIRST + root;
    result.potion = option;
    result.alive = 1;
    result.first_progress = track_progress ? depth + 1 : 0;
    potion(p, board, result.potion);
    for (int turn = 0; turn < depth; ++turn) {
        MoveCode a = pool[option].items[root].first;
        if (turn) {
            int wanted = turn == 1 ? second : -1;
            Choices choices = {p, board, wanted, 0, 0, {}, {}, random_number(seed), {}};
            bool flipped = p.free_flip && result.actions[turn - 1].kind == FLIP;
            legal(board, choices, !flipped);
            if (!choices.count) break;
            unsigned dice = random_number(seed) % 100;
            int rank = dice < 31 ? 0 : dice < 53 ? 1 : dice < 69 ? 2 : dice < 80 ? 3 : dice < 87 ? 4 : 5;
            if (wanted >= 0 && wanted < choices.seen) a = choices.requested.move;
            else if (dice >= 92 && variant >= firsts) a = choices.sampled;
            else a = choices.best[lo(rank, choices.count - 1)].move;
        }
        Events e = {};
        step(p, board, a, e);
        record_move(result, board, a, e, depth, track_progress);
        if (finished(board)) break;
    }
    result.score += position(board);
    routes[lane] = result;
}
__device__ bool makes_progress(const Plan& p) { return p.clear || p.progress > 0; }
extern "C" __global__ void recheck_plan(const Input* input, const Openings* pool, Plan* route, int depth) {
    if (blockIdx.x || threadIdx.x) return;
    const Plan prior = *route;
    *route = {};
    if (!prior.length || prior.length > depth) return;
    int root = 0;
    while (root < pool[0].count && !same_move(pool[0].items[root].first, prior.actions[0])) ++root;
    if (root == pool[0].count) return;
    Board board = input->board;
    Plan checked = {};
    checked.root = root;
    checked.first_progress = depth + 1;
    for (int turn = 0; turn < prior.length; ++turn) {
        MoveCode move = prior.actions[turn];
        FindMove found = {move, false};
        if (turn) legal(board, found, !input->free_flip || prior.actions[turn - 1].kind != FLIP);
        if (turn && !found.found) return;
        Events event = {};
        step(*input, board, move, event);
        if (!acceptable(board, move, event)) return;
        record_move(checked, board, move, event, depth, true);
        if (finished(board)) break;
    }
    if (!checked.alive || !makes_progress(checked)) return;
    checked.continued = 1;
    checked.score += position(board);
    *route = checked;
}
// Compare whole rows. A short wave clear is neither a completed run nor evidence
// that an unobserved reinforcement will be harmless. No score can buy survival.
// Mixed-radix lexicographic order for one observable history, from most
// important to least: death, revivals, hits, gross HP lost, shields broken. Different
// histories take a maximum; only successive events on the same branch add.
// Saturate each digit independently so that two blocked attacks can never
// become damage, and a revival cannot change into a fatality by summation.
enum { HEALTH_UNIT=256, HIT_UNIT=HEALTH_UNIT*1024, RAISE_UNIT=HIT_UNIT*256, FATAL_UNIT=RAISE_UNIT*4,
       NO_REPLY=FATAL_UNIT*2 };
__device__ int harm(bool death,int raises,int hp,int shields,int hits=0) {
    return (death?FATAL_UNIT:0)+lo(3,raises)*RAISE_UNIT+lo(255,hits)*HIT_UNIT+lo(1023,hp)*HEALTH_UNIT+lo(255,shields);
}
__device__ int charge(const Board& board,const Events& event) {
    return harm(board.units[0].hp<=0,event.revived,event.lost,event.shield_breaks,event.hits);
}
__device__ int plus_harm(int a,int b) {
    if (!b) return a;
    if (!a) return b;
    if (a>=NO_REPLY || b>=NO_REPLY) return NO_REPLY;
    return harm((a|b)&FATAL_UNIT,((a/RAISE_UNIT)&3)+((b/RAISE_UNIT)&3),
                ((a/HEALTH_UNIT)&1023)+((b/HEALTH_UNIT)&1023),(a&255)+(b&255),
                ((a/HIT_UNIT)&255)+((b/HIT_UNIT)&255));
}
__device__ int plan_cost(const Plan& a) { return harm(!a.alive,a.revived,a.lost,a.shield_breaks,a.hits); }
__device__ int protected_cost(const Plan& a) {
    int actual=plus_harm(plan_cost(a),a.light_cost);
    if (!a.response) return actual;
    int opening=harm(false,a.first_revived,a.first_lost,a.first_shield_breaks,a.first_hits);
    return hi(actual,plus_harm(opening,a.response));
}
__device__ bool checked_reply(const Plan& a) { return !a.reply_partial && !protected_cost(a); }
__device__ int protected_shields(const Plan& a) { return protected_cost(a)&255; }
__device__ int compare_replies(const Plan& a,const Plan& b) {
    if (!(a.response|b.response|a.light_cost|b.light_cost|a.reply_partial|b.reply_partial)) return 0;
    int x=protected_cost(a),y=protected_cost(b);
    if (x!=y) return x<y?1:-1;
    if (!!a.reply_partial!=!!b.reply_partial) return a.reply_partial?-1:1;
    return 0;
}
__device__ bool unhurt(const Plan& p) { return p.alive && !p.revived && !p.hits && !p.lost; }
__device__ bool solved_unhurt(const Plan& p) {
    return p.complete && unhurt(p) && !(p.model_unknown&~64) &&
           !p.reply_partial && protected_cost(p)<HEALTH_UNIT;
}
// A resolved uniform group competes with other groups or a single line.
// Unknown weights use their worst representative, never a sampled average.
// Survival, revivals, robust replies and any cycle guards are checked first.
__device__ int compare_chance(const Plan& a,const Plan& b) {
    // A second unresolved roll is not evidence for a safe continuation.
    if ((a.samples>1 || b.samples>1) && ((a.model_unknown^b.model_unknown)&8)) return a.model_unknown&8 ? -1:1;
    if (!(a.mass|b.mass)) return 0;
    const long long m=hi(1,a.mass), n=hi(1,b.mass);
    long long d=(a.mass?a.clean_mass:unhurt(a))*n-(b.mass?b.clean_mass:unhurt(b))*m;
    if (!d) d=(b.mass?b.hit_mass:b.hits)*m-(a.mass?a.hit_mass:a.hits)*n;
    if (!d) d=(b.mass?b.lost_mass:b.lost)*m-(a.mass?a.lost_mass:a.lost)*n;
    return (d>0)-(d<0);
}
// A potion occupies a command of its own even when packed ahead of a move.
// Free loads and flips use a command, not a paid turn. Count each LOAD once.
__device__ int command_count(const Plan& p) { return p.length+p.uses; }
__device__ int equip_count(const Plan& p) {
    int equips=0;
    for(int i=0;i<p.length;++i) equips+=(p.actions[i].kind==LOAD);
    return equips;
}
__device__ int command_tie(const Plan& a,const Plan& b) {
    int d=command_count(b)-command_count(a);
    return d ? d : equip_count(b)-equip_count(a);
}
__device__ int compare_plan(const Plan& a, const Plan& b, bool progress) {
    if (solved_unhurt(a)!=solved_unhurt(b)) return solved_unhurt(a)?1:-1;
    int robust=compare_replies(a,b);
    if (robust) return robust;
    if (a.alive != b.alive) return a.alive - b.alive;
    if (!a.alive && a.turns != b.turns) return a.turns - b.turns;
    if (a.revived != b.revived) return b.revived - a.revived;
    int chance=compare_chance(a,b);
    if (chance) return chance;
    if (a.hits != b.hits) return b.hits - a.hits;
    if (a.lost != b.lost) return b.lost - a.lost;
    if (a.shield_breaks != b.shield_breaks) return b.shield_breaks - a.shield_breaks;
    // A repeated board is a reason to accelerate equally safe progress.
    // The hard delay limit is checked separately against the whole pool.
    if (progress && !a.boundary && !b.boundary && !a.split && !b.split &&
        makes_progress(a)!=makes_progress(b)) return makes_progress(a)?1:-1;
    // Charge every use. Credit one useful replacement when a full inventory
    // would otherwise lose the more valuable visible drop at room exit.
    int spent_a=a.uses-a.trade, spent_b=b.uses-b.trade;
    if (spent_a!=spent_b) return spent_b-spent_a;
    if (a.first_hits != b.first_hits) return b.first_hits - a.first_hits;
    if (a.first_lost != b.first_lost) return b.first_lost - a.first_lost;
    if (a.first_shield_breaks != b.first_shield_breaks) return b.first_shield_breaks - a.first_shield_breaks;
    if (progress && a.alive) {
        int quick_a=makes_progress(a) && a.first_progress==1;
        int quick_b=makes_progress(b) && b.first_progress==1;
        if (quick_a!=quick_b) return quick_a-quick_b;
    }
    if (a.statue_value && b.statue_value && a.statue_value != b.statue_value)
        return a.statue_value - b.statue_value;
    if (a.complete != b.complete) return a.complete - b.complete;
    if (a.clear != b.clear) return a.clear - b.clear;
    if (a.clear && a.turns != b.turns) return b.turns - a.turns;
    if (a.trade!=b.trade) return a.trade-b.trade;
    if (!a.complete && a.collected!=b.collected) return a.collected-b.collected;
    if (a.stock_gain!=b.stock_gain) return a.stock_gain-b.stock_gain;
    // If the winning line already needs both an inventory slot and the
    // ground heal, secure the slot now on an otherwise equal comparison.
    // Never accelerate the heal itself, or spend an additional item.
    if (a.secondary==HEAL && b.secondary==HEAL && a.uses>1 && a.uses==b.uses &&
        a.pickup_type==HEAL && b.pickup_type==HEAL && a.pickup_at==b.pickup_at &&
        a.turns==b.turns && a.potion_healing==b.potion_healing && !!a.potion!=!!b.potion)
        return !!a.potion-!!b.potion;
    if (!a.complete && a.pickup_at!=b.pickup_at) return b.pickup_at-a.pickup_at;
    // Only compare effort early for equal completed outcomes, never reward
    // a truncated route for ending before a dangerous turn.
    if (a.clear && a.alive && !a.urgent && !b.urgent &&
        a.boundary==b.boundary && a.model_unknown==b.model_unknown) {
        int d=command_tie(a,b);
        if (d) return d;
    }
    if (a.clear && a.readiness != b.readiness) return a.readiness - b.readiness;
    if (a.first_progress != b.first_progress) return b.first_progress - a.first_progress;
    int crossed_a=a.boundary && (a.model_unknown&(1|16|128));
    int crossed_b=b.boundary && (b.model_unknown&(1|16|128));
    if (crossed_a!=crossed_b) return crossed_a-crossed_b;
    if (!!a.model_unknown != !!b.model_unknown) return a.model_unknown ? -1 : 1;
    if (a.urgent != b.urgent) return b.urgent - a.urgent;
    if (a.continued != b.continued && !progress) return a.continued - b.continued;
    if (a.progress != b.progress) return a.progress - b.progress;
    if (a.score != b.score) return a.score - b.score;
    int effort=command_tie(a,b);
    if (effort) return effort;
    return b.root - a.root;
}
__device__ bool better(const Plan& a, const Plan& b, bool, bool require_progress) {
    return compare_plan(a, b, require_progress) > 0;
}

__device__ bool same_prefix(const Plan& a, const Plan& b, int length) {
    if (a.potion != b.potion) return false;
    for (int k=0;k<length;++k) if (a.before[k]!=b.before[k]) return false;
    for (int i = 0; i < length; ++i) if (!same_move(a.actions[i], b.actions[i])) return false;
    return true;
}
// Keep the winning continuation even when the sampled Flip branch missed it.
// Both copies start with the same zero-initialized storage, including unused slots.
template<class T> __device__ bool same_turn_data(const T& a, const T& b) {
    const unsigned char* left = (const unsigned char*)&a;
    const unsigned char* right = (const unsigned char*)&b;
    for (int i = 0; i < (int)sizeof(T); ++i) if (left[i] != right[i]) return false;
    return true;
}
__device__ __noinline__ void prefer_plain_turn(const Input& p, const Openings* pools, Plan& plan) {
    if (!plan.length || plan.secondary_at == 1 || plan.before[0]) return;
    MoveCode shot = plan.actions[0];
    if (shot.kind != FIRE || shot.a < 0 || shot.b >= 0 || shot.c >= 0) return;
    const Board& initial = p.board;
    if (p.free_flip && (initial.free_flip_used || plan.length == ACTIONS)) return;
    const Shot& tile = initial.tiles[shot.a].shot;
    int kind = p.defs[tile.id].kind;
    if (kind != MIRROR && kind != TURN) return;
    if (tile.effect == DOUBLE || (kind == MIRROR && 2 * initial.units[0].cell != initial.cells - 1)) return;
    const Openings& options = pools[plan.potion];
    int root = 0;
    while (root < options.count && options.items[root].first.kind != FLIP) ++root;
    if (root == options.count) return;
    MoveCode flip = options.items[root].first;
    Board fired = initial;
    potion(p, fired, plan.potion);
    int prefix_pickups = fired.collected;
    Board turned = fired;
    Events attack = {}, turn = {};
    step(p, fired, shot, attack);
    step(p, turned, flip, turn);
    // Compare through one elapsed turn. Waiting is just a fallback for the
    // continuation: after a free turn the game submits a fresh decision.
    MoveCode wait = {WAIT, -1, -1, -1};
    if (p.free_flip) {
        if (finished(turned) || turn.damage || turn.shields || turn.kills || turn.hits) return;
        step(p, turned, wait, turn);
    }
    // Preserve kicks, attack effects, queue changes and unusual skill interactions.
    // Only the saved cooldown may differ. Never infer equivalence from one random draw.
    if (fired.invalid || turned.invalid || fired.chance_count || turned.chance_count ||
        !same_turn_data(attack, turn) || fired.tiles[shot.a].charge > turned.tiles[shot.a].charge) return;
    fired.tiles[shot.a].charge = turned.tiles[shot.a].charge;
    if (!same_turn_data(fired, turned)) return;
    if (p.free_flip) {
        for (int k = plan.length; k > 1; --k) plan.actions[k] = plan.actions[k - 1];
        ++plan.length;
        plan.actions[1] = wait;
        plan.special_high = (int)(((unsigned)plan.special_high << 1) | ((unsigned)plan.special_steps >> 31));
        plan.special_steps = (int)((unsigned)plan.special_steps << 1);
        if (plan.split) ++plan.split;
        for (int k=plan.length-1;k>1;--k) plan.before[k]=plan.before[k-1];
        plan.before[1]=0;
        if (plan.secondary_at) ++plan.secondary_at;
        if (plan.pickup_at && !prefix_pickups) ++plan.pickup_at;
        plan.first_pickups = prefix_pickups;
    }
    plan.actions[0] = flip;
    plan.root = plan.potion * MAX_FIRST + root;
}

extern "C" __global__ void select_plan(const Input* input, const Openings* pool, const Plan* routes, Output* result,
                                       int n, int depth, int target, int require_progress) {
    if (blockIdx.x || threadIdx.x) return;
    int firsts = 0, pairs = 0;
    for (int i = 0; i < POTION_ARMS; ++i) { firsts += pool[i].count; pairs += pool[i].pairs; }
    result->first_available = firsts;
    result->pairs_available = pairs;
    const Unit& hero = input->board.units[0];
    bool prefer_heal = hero.maximum - hero.hp >= (input->triple ? 6 : 3);
    for (int i = 0; i < n && result->count < target; ++i) {
        const Plan& p = routes[i];
        if (!p.length) continue;
        unsigned hash = 2166136261u ^ (unsigned)p.potion;
        unsigned pair_hash = 0;
        for (int j = 0; j < p.length; ++j) {
            MoveCode a = p.actions[j];
            hash = (hash ^ (unsigned)(a.kind + 8 * (a.a + 1) + 128 * (a.b + 1) + 2048 * (a.c + 1))) * 16777619u;
            if (j == 1) pair_hash = hash;
        }
        int slot = (int)(hash & (HASH - 1));
        while (result->table[slot]) {
            const Plan& prior = result->plans[result->table[slot] - 1];
            if (p.length == prior.length && same_prefix(p, prior, p.length)) break;
            slot = (slot + 1) & (HASH - 1);
        }
        if (result->table[slot]) continue;
        if (result->count == 0 || better(p, result->best, prefer_heal, require_progress)) result->best = p;
        result->plans[result->count] = p;
        result->table[slot] = ++result->count;
        result->potions_covered |= 1 << p.potion;
        if (!result->roots_seen[p.root]++) ++result->first_covered;
        if (p.length >= 2) {
            int pair_slot = pair_hash & (HASH - 1);
            while (result->pair_table[pair_slot] &&
                   !same_prefix(p, result->plans[result->pair_table[pair_slot] - 1], 2))
                pair_slot = (pair_slot + 1) & (HASH - 1);
            if (!result->pair_table[pair_slot]) {
                result->pair_table[pair_slot] = result->count;
                ++result->pairs_covered;
            }
        }
        if (p.length == depth) ++result->full;
        else if (!p.alive) ++result->dead;
        else if (p.clear) ++result->clear;
    }
    prefer_plain_turn(*input, pool, result->best);
}

struct CommittedTurn {
    const Input& p; const Board& board; int risk; int* trials; int prior_lost, prior_revived;
    __device__ __noinline__ void operator()(MoveCode move) {
        if (risk == 0) return;
        Board after; copy_probe(after,board);
        Events event = {};
        ++*trials;
        step(p, after, move, event, true);
        if (!acceptable(after, move, event)) return;
        if (after.chance_count || (after.unknown & (2|4|8|16|128|256))) return; // no speculative D6 certificate
        event.lost+=prior_lost;
        event.revived+=prior_revived;
        risk = lo(risk, immediate_health_risk(after, event));
    }
};
__device__ __noinline__ int best_committed_risk(const Input& p, const Board& board, int& trials) {
    CommittedTurn best = {p, board, UNKNOWN_RISK, &trials, 0, 0};
    legal(board, best, !p.free_flip,false);
    if (p.free_flip && best.risk && !board.units[0].ice && !board.units[0].stun) {
        ++trials;
        Board turned; copy_probe(turned,board);
        Events event = {};
        step(p, turned, {FLIP, -1, -1, -1}, event);
        if (turned.invalid || turned.chance_count || (turned.unknown & (2|4|8|16|128|256))) return best.risk;
        if (finished(turned)) return lo(best.risk,immediate_health_risk(turned,event));
        CommittedTurn after_flip = {p, turned, best.risk, &trials,event.lost,event.revived};
        legal(turned, after_flip, false,false);
        return after_flip.risk;
    }
    return best.risk;
}

extern "C" __global__ void dice_baseline(const Input* input, Output* result) {
    if (result->budget && !result->dice_trials) return;
    __shared__ int risk[POTION_ARMS];
    int option = threadIdx.x;
    if (option < POTION_ARMS && can_change_board(*input, option)) {
        Board board = input->board;
        potion(*input, board, option);
        int trials=0;
        risk[option] = best_committed_risk(*input, board,trials);
        atomicAdd(&result->transitions,trials);
    } else if (option < POTION_ARMS) risk[option] = UNKNOWN_RISK;
    __syncthreads();
    if (!option) {
        int best = UNKNOWN_RISK;
        for (int i = 0; i < POTION_ARMS; ++i) best = lo(best, risk[i]);
        result->dice_baseline = best;
    }
}

struct Rerolled { int actions[4]; int count; };
__device__ Rerolled reroll_options(const Board& board, int i) {
    const Unit& enemy = board.units[i];
    if (!on_board(enemy) || enemy.kind == SOUL || enemy.ice > 1) return {{enemy.action}, 1};
    Rerolled choices = {};
    if (enemy.count && enemy.action != FIRE) choices.actions[choices.count++] = FIRE;
    if (movable(board, i)) {
        int flip = enemy.facing < 0 ? FACE_RIGHT : FACE_LEFT;
        if (enemy.action != flip) choices.actions[choices.count++] = flip;
        if (enemy.action != LEFT && inside(board, enemy.cell - 1) && at(board, enemy.cell - 1) < 0)
            choices.actions[choices.count++] = LEFT;
        if (enemy.action != RIGHT && inside(board, enemy.cell + 1) && at(board, enemy.cell + 1) < 0)
            choices.actions[choices.count++] = RIGHT;
    }
    if (!choices.count) choices.actions[choices.count++] = WAIT;
    return choices;
}

extern "C" __global__ void assess_dice(const Input* input, Output* result) {
    if (!result->dice_baseline || result->dice_baseline == UNKNOWN_RISK) return;
    int lane = blockIdx.x * blockDim.x + threadIdx.x;
    const Input& p = *input;
    Board board = p.board;
    Rerolled rolls[UNITS];
    int total = 1;
    for (int i = 1; i < board.count; ++i) {
        rolls[i] = reroll_options(board, i);
        total *= rolls[i].count;
    }
    if (!lane && !result->budget) result->dice_outcomes = total;
    if (total > DICE_OUTCOME_LIMIT || lane >= total) return;
    int outcome = lane;
    bool revealed = true;
    for (int i = 1; i < board.count; ++i) {
        Unit& enemy = board.units[i];
        enemy.action = rolls[i].actions[outcome % rolls[i].count];
        outcome /= rolls[i].count;
        if (enemy.action != FIRE) continue;
        for (int j = 0; j < enemy.count; ++j) {
            Shot& shot = enemy.queue[j];
            if (named(p, shot.id, U_VOLLEY) || p.defs[shot.id].kind == SKY_SHOT) shot.target = board.units[0].cell;
            if (p.defs[shot.id].kind == UNKNOWN) revealed = false;
        }
    }
    int trials=0;
    atomicMax(&result->dice_worst, revealed ? best_committed_risk(p, board,trials) : UNKNOWN_RISK);
    atomicAdd(&result->transitions,trials);
    atomicAdd(&result->dice_checked, 1);
}

extern "C" __global__ void choose_dice(Output* result) {
    if (!result->dice_checked || result->dice_checked != result->dice_outcomes ||
        result->dice_worst >= DEATH_RISK || result->dice_worst >= result->dice_baseline) return;
    Plan use = {};
    use.potion = DICE;
    use.uses = 1;
    use.alive = 1;
    use.revived = result->dice_worst >= REVIVAL_RISK;
    use.lost = use.first_lost = result->dice_worst % REVIVAL_RISK;
    use.hits = use.first_hits = use.lost ? -1 : 0;
    use.model_unknown = 32; // Only first-turn HP risk is bounded. No future claim after reroll.
    result->runner = result->best;
    result->best = use;
}

// Used only by the parity tests: run one explicit action without running the search.
extern "C" __global__ void inspect_step(const Input* input, Board* out, Events* events, MoveCode move, int option) {
    if (blockIdx.x || threadIdx.x) return;
    Board board = input->board;
    Events outcome = {};
    potion(*input, board, option);
    // A negative move is a diagnostics-only request to stop between a
    // consumable and the next observed decision (no elapsed game turn).
    if (move.kind>=0) step(*input, board, move, outcome);
    *out = board;
    *events = outcome;
}


// F9 decision pipeline. All counts, pruning and comparisons are device-side.
// Each slot buys one path to a terminal state, a visible wave boundary or the
// common horizon. Legal move probes are additionally reported as transitions.
enum { ROUTES = 5000, ROOTS = MAX_FIRST * POTION_ARMS, FINALISTS = 4, HISTORY = 32 };
enum { PRIMARY = 0, REVIEW = 1, EXTEND = 2 };
struct Request {
    Input data;
    Plan hint;
    int depth, budget, fast, force_progress, seq, turn, room, prev_action, reset, held_count, speed;
};
struct Journal {
    Input boards[HISTORY];
    int turns[HISTORY];
    int size, head, last_seq, turn, room, hp, shield, repeating, potion_count, facing, stalled;
    int deadline;
    Plan previous, alternatives[3];
    int n_alternatives;
};
struct Lane {
    Board board;
    Plan plan;
    unsigned rng;
    int root_slot, wanted, search_id, protected_path, greedy, forced, trials, stage, seek, item_mode, seed_index;
};
struct Partner { int parent, outcome; };
enum { BASE_WIDTH=2048, RESCUE_WIDTH=4096, RESCUE_EDGES=49152,
       TRIPLES=DICE*DICE*DICE, BIG_SETS=64, OPEN_SETS=TRIPLES+BIG_SETS*6 };
struct RiskEdge { int parent, extra; MoveCode move; };
struct RiskWork {
    Plan base;
    unsigned long long picks[RESCUE_WIDTH];
    int ends[RESCUE_WIDTH], counts[RESCUE_WIDTH];
    RiskEdge edge[RESCUE_EDGES];
    int total, n, width, target;
    int heads[RESCUE_WIDTH*2], link[RESCUE_WIDTH];
    int eligible, rejected, cut, undecided, chance, policy, high_time, low_time, materialized;
    int roots, paired, opening_ends[OPEN_SETS], opening_masks[OPEN_SETS];
    int slot_ref[RESCUE_EDGES], holes[RESCUE_WIDTH], gaps;
};
struct DrawAudit { int draws, worst, trials, partial; };
// Rei's shown Charge sequence is LOAD, WAIT, LOAD DragonPunch, FIRE.
// Restrict to three live enemies: BackCharge (and its Summon replacement)
// is then illegal. A first-turn flip by Rei is not yet a reveal.
enum { REI_CAP=128 };
__device__ int rei_index(const Board& b) {
    if (b.count!=4) return 0;
    for (int k=1;k<b.count;++k) if (!on_board(b.units[k]) || friendly_object(b.units[k]) ||
        (b.units[k].flags&INANIMATE)) return 0;
    for (int j=1;j<b.count;++j) {
        const Unit& u=b.units[j];
        if (u.kind==REI && (u.flags&CORRUPTED) && !u.count && on_board(u)) return j;
    }
    return 0;
}
__device__ bool rei_escape(const Input& p) {
    const Board& b=p.board;
    if (!b.smoke_mask || !b.queued || p.free_flip || b.count!=4) return false;
    int i=rei_index(b);
    if (!i || b.units[i].action==LOAD || b.units[i].action==FIRE || b.units[i].first_turn) return false;
    for (int j=0;j<b.queued;++j) if (b.smoke_mask&(1<<b.queue[j])) return true;
    return false;
}
__device__ __noinline__ DrawAudit hidden_draw(const Input& p,const Board& b);
struct Work {
    DrawAudit audits[ROOTS];
    // One legal Flip per item arm. Its audit is keyed by the first paid
    // command, not the zero-turn prefix. Share these results across routes.
    DrawAudit after_flip[POTION_ARMS][SAVED_SECONDS];
    int paid_count[POTION_ARMS];
    Lane lanes[2][ROUTES];
    Plan rows[ROUTES]; // primary or current round, followed by its reserved siblings
    int jobs[ROOTS], rank[ROOTS], root_winner[ROOTS], probes[ROOTS];
    int base[ROUTES], coin[ROUTES], seek[ROUTES], item_mode[ROUTES];
    unsigned policy[ROUTES];
    Partner siblings[ROUTES];
    int focus[FINALISTS], ext_winner[FINALISTS], extension_pool[FINALISTS][128], n_prefix[FINALISTS];
    int n, active, base_cap, reserved, seed_pairs, pairs, firsts, combos, phase, limit, sato_draw;
    int extra, focus_n, depth, goal, more, repeat, dice_budget, prior_root, guard_count;
    int best, runner, comparison_depth, extend_previous, roots[ROOTS];
    int batch, previous_count, scratch[ROUND_HASH];
    Plan supplemental;
    Plan prior, seeds[3];
    int seed_count, matched;
    RiskWork rescue;
    int scout, stalled, due;
    Plan confirmed, trial;
    Seconds seconds[ROOTS];
};
extern "C" __global__ void layout(unsigned long long* result) {
    if (blockIdx.x || threadIdx.x) return;
    result[0]=sizeof(Board); result[1]=sizeof(Input); result[2]=sizeof(Events);
    result[3]=sizeof(Plan); result[4]=sizeof(Output); result[5]=sizeof(Request);
    result[6]=sizeof(Work); result[7]=sizeof(Journal);
    result[8]=sizeof(Openings); result[9]=sizeof(Lane);
    Output* o=(Output*)0;
    result[10]=(unsigned long long)&o->plans;
}
__device__ bool exact_input(const Input& lhs, const Input& rhs) {
    // Both operands originate in zero-initialized ctypes inputs (incl. unused slots);
    // no random choices, move history or generated world is stored in these bytes.
    const unsigned char* a=(const unsigned char*)&lhs;
    const unsigned char* b=(const unsigned char*)&rhs;
    int wave=(int)((const unsigned char*)&lhs.board.wave-a);
    for (int i=0;i<(int)sizeof(Input);++i) if (a[i]!=b[i]) {
        if (i>=wave && i<wave+4 && lhs.board.wave<=0 && rhs.board.wave<=0) continue;
        return false;
    }
    return true;
}
__device__ __noinline__ bool agrees_with_prediction(const Input& previous,const Input& fresh,const Plan& old) {
    Input after=previous;
    Board& b=after.board;
    if (old.potion) potion(previous,b,old.potion);
    else {
        Events e={};
        step(previous,b,old.actions[0],e);
        if (!acceptable(b,old.actions[0],e)) return false;
    }
    // Generated chance outcomes, unobserved reinforcements and contested
    // loot must never carry an old plan across an information boundary.
    if (finished(b) || b.invalid || b.unknown || b.chance_count || b.uncertain_loot) return false;
    // Clear only inactive storage and private route bookkeeping. Keep the
    // whole observed turn state including charges, stock and intents.
    for (int i=b.count;i<UNITS;++i) b.units[i]={};
    for (int i=0;i<b.count;++i) {
        for (int j=b.units[i].count;j<STACK;++j) b.units[i].queue[j]={};
        b.units[i].moved=0;
    }
    for (int j=b.queued;j<STACK;++j) b.queue[j]=0;
    for (int j=b.trap_count;j<ARENA_EFFECTS;++j) b.traps[j]={};
    for (int j=b.hazard_count;j<ARENA_EFFECTS;++j) b.hazards[j]={};
    int drops=0;
    for (int j=0;j<b.drop_count;++j) if (b.drops[j]) b.drops[drops++]=b.drops[j];
    for (int j=drops;j<b.drop_count;++j) b.drops[j]=0;
    b.drop_count=drops;
    b.collected=b.picked_mask=b.first_item=b.first_cell=b.acquired_value=b.opened_slot=0;
    b.spent_value=b.trade=b.consumptions=b.statue_space=0;
    return exact_input(after,fresh);
}
__device__ void suffix_seed(const Plan& old,int played,Plan& seed) {
    seed.length=(old.split?old.split:old.length)-played;
    for (int k=0;k<seed.length;++k) {
        seed.actions[k]=old.actions[played+k];
        seed.before[k]=k ? old.before[played+k] : 0;
    }
    seed.potion=old.before[played]&15;
    seed.before[0]=old.before[played]>>5;
}
__device__ void journal_begin(const Request& q, Journal& h, Work& w) {
    w.prior = q.hint;
    w.seed_count=w.matched=0;
    w.repeat = q.force_progress;
    w.scout=w.stalled=0; w.due=q.depth;
    if (q.seq < 0 || q.turn < 0) return;
    int hp=0, shield=0;
    const Board& b=q.data.board;
    for (int i=1;i<b.count;++i) if (!(b.units[i].flags & INANIMATE)) {
        hp+=b.units[i].hp;
        shield+=!!b.units[i].shield;
    }
    bool rewind = q.reset || !h.size || q.seq<h.last_seq || q.turn<h.turn || h.room!=q.room;
    if (!rewind && h.previous.length && h.previous.potion!=DICE && q.seq>h.last_seq)
        w.matched=agrees_with_prediction(h.boards[(h.head+HISTORY-1)%HISTORY],q.data,h.previous);
    if (rewind || hp<h.hp || (hp==h.hp && shield<h.shield)) {
        h.size=h.head=h.repeating=h.stalled=0;
        h.deadline=0;
        if (rewind) h.previous.length=0;
    }
    if (!h.size || h.last_seq!=q.seq) {
        if (h.size && q.turn>h.turn) h.stalled+=q.turn-h.turn;
        // A blocked timer continuing to decrease below zero does not change
        // the choices. A repeated free-action position is a cycle as well.
        for (int i=0;i<h.size;++i)
            if ((h.turns[i]!=q.turn || h.size>1) && exact_input(q.data,h.boards[i])) h.repeating=1;
        if (h.stalled>=DEPTH) h.repeating=1;
        h.boards[h.head]=q.data;
        h.turns[h.head]=q.turn;
        h.head=(h.head+1)%HISTORY;
        h.size=lo(HISTORY,h.size+1);
    }
    w.repeat |= h.repeating;
    w.stalled=h.stalled;
    w.due=lo(q.depth,hi(1,DEPTH-h.stalled));
    if (h.deadline>0) w.due=lo(w.due,hi(1,h.deadline-q.turn));
    const Plan& old=h.previous;
    if (!w.prior.length && w.matched) {
        int played=-1;
        if (old.potion) {
            int remaining = (q.held_count >> ((old.potion-1)*4)) & 15;
            if (q.turn==h.turn && remaining<h.potion_count) played=0;
        } else {
            int action=old.actions[0].kind;
            bool turned=action==FLIP && (q.prev_action==FACE_LEFT || q.prev_action==FACE_RIGHT || q.prev_action==FLIP);
            // A free turn leaves hero.action at the previous PAID action.
            bool free_flip=action==FLIP && q.data.free_flip && q.turn==h.turn &&
                           b.free_flip_used && b.units[0].facing!=h.facing;
            bool loaded=q.turn==h.turn && free_load(b,old.actions[0]) && queued(b,old.actions[0].a);
            if (((q.prev_action==action || turned) && q.turn==h.turn+1) || free_flip || loaded) played=1;
        }
        // An observed draw invalidates all continuation hints after its reveal.
        if (played>=0 && old.length>played && (!old.split || played<old.split)) {
            suffix_seed(old,played,w.prior);
            for (int j=0;j<h.n_alternatives;++j) {
                const Plan& v=h.alternatives[j];
                if (v.length>played && (!v.split || played<v.split))
                    suffix_seed(v,played,w.seeds[w.seed_count++]);
            }
        }
    }
    h.last_seq=q.seq; h.turn=q.turn; h.room=q.room; h.hp=hp; h.shield=shield;
    h.facing=b.units[0].facing;
}
struct RawMoves {
    Openings& list;
    __device__ void operator()(MoveCode m) {
        if (list.count<MAX_FIRST) list.items[list.count++]={m,-1};
    }
};
// A free Monk kick can require an empty turn away from the target first.
// Only extend the chain if one of the next two flips really connects.
// The actual edge is still simulated separately, including curse and counters.
__device__ __noinline__ bool kick_in_reach(const Input& p,const Board& b) {
    if (!p.free_flip || b.special!=SHARP_TURN || b.units[0].ice || b.units[0].stun) return false;
    Board t=b;
    for (int k=0;k<2;++k) {
        Events ev={};
        step(p,t,{FLIP,-1,-1,-1},ev);
        if (t.invalid || t.units[0].hp<=0) return false;
        if (ev.damage || ev.kills || ev.shields) return true;
        if (t.chance_count || finished(t) || (t.unknown&~64)) return false;
    }
    return false;
}
// A full routing buffer may still leave a few kicks. Only displace a
// surviving plan when the remaining deterministic sequence was checked
// all the way to victory. Never store or publish an overlong route.
__device__ __noinline__ bool kicks_finish(const Input& p,const Board& b) {
    Board t=b;
    for (int k=0;k<ACTIONS;++k) {
        if (t.units[0].ice || t.units[0].stun) return false;
        Events ev={};
        step(p,t,{FLIP,-1,-1,-1},ev);
        if (t.invalid || t.chance_count || t.unknown || t.units[0].hp<=0 ||
            ev.hits || ev.lost || ev.revived || ev.shield_breaks) return false;
        if (finished(t)) return t.won;
    }
    return false;
}
// A new observation is not a new turn. A second free flip incurs a curse
// and normally just undoes the first flip. Keep real Monk kicks and a
// strictly safer committed response if a fresh board requires one.
__device__ __noinline__ bool can_open_flip(const Input& p,const Board& b) {
    if (!p.free_flip || !b.free_flip_used) return true;
    if (b.units[0].ice || b.units[0].stun) return false;
    Board after=b;
    Events ev={};
    step(p,after,{FLIP,-1,-1,-1},ev);
    if (after.invalid) return false;
    if (b.special==SHARP_TURN && (ev.damage || ev.kills || ev.shields || kick_in_reach(p,b))) return true;
    if (after.chance_count || after.unknown&(2|4|8|16|128|256)) return false;
    int trials=0;
    CommittedTurn current={p,b,UNKNOWN_RISK,&trials,0,0};
    legal(b,current,false,false);
    if (!current.risk || current.risk==UNKNOWN_RISK) return false;
    CommittedTurn flipped={p,after,current.risk,&trials,ev.lost,ev.revived};
    legal(after,flipped,false,false);
    return flipped.risk<current.risk;
}
extern "C" __global__ void v8_begin(const Request* req, Openings* pools, Work* w, Output* out, Journal* history) {
    int arm=threadIdx.x;
    if (!arm) journal_begin(*req,*history,*w);
    if (arm>=POTION_ARMS) return;
    Openings& pool=pools[arm]; pool.count=pool.pairs=0;
    const Input& p=req->data;
    if (!can_change_board(p,arm)) return;
    Board board=p.board;
    potion(p,board,arm);
    RawMoves visitor={pool};
    legal(board,visitor,can_open_flip(p,board));
}
extern "C" __global__ void v8_openings(const Request* req, Openings* pools, Work* work) {
    int id=blockIdx.x*blockDim.x+threadIdx.x;
    if (id>=ROOTS) return;
    int arm=id/MAX_FIRST, index=id%MAX_FIRST;
    Openings& list=pools[arm];
    if (index>=list.count) return;
    const Input& p=req->data;
    Board b=p.board; potion(p,b,arm);
    Opening& entry=list.items[index];
    Events event={};
    step(p,b,entry.first,event);
    work->probes[id]=1;
    if (!acceptable(b,entry.first,event)) return;
    entry.seconds=0;
    if (p.board.lights>=0 || (!req->fast && rei_escape(p))) work->audits[id]=hidden_draw(p,b);
    // The second action is not chosen before a random effect is visible.
    if (finished(b) || b.chance_count) return;
    CountMoves moves={p,b,0,0,&work->seconds[id]};
    legal(b,moves,!p.free_flip || entry.first.kind!=FLIP);
    entry.seconds=moves.count;
    work->probes[id]+=moves.trials;
    if (p.board.lights>=0 && p.free_flip && entry.first.kind==FLIP && b.free_flip_used) {
        // Lanes are populated by v8_seed only after this kernel finishes.
        // Reuse a distinct board per legal root to avoid another 5 KiB frame.
        static_assert(ROOTS<=2*ROUTES,"temporary root board capacity");
        Board& next=work->lanes[id/ROUTES][id%ROUTES].board;
        for (int k=0;k<lo(moves.count,SAVED_SECONDS);++k) {
            copy_probe(next,b);
            Events e={};
            step(p,next,saved_move(work->seconds[id].commands[k]),e);
            work->after_flip[arm][k]=hidden_draw(p,next);
        }
    }
}
__device__ void count_audit(ExtraReport& x,const DrawAudit& audit) {
    x.draws=hi(x.draws,audit.draws);
    x.draw_roots+=(audit.draws>0 || audit.partial);
    x.draw_warnings+=audit.worst>0;
    x.draw_trials+=audit.trials;
    x.draw_partial+=audit.partial;
}
__device__ void attach_draw(const Work& w,Plan& v) {
    if (!v.length) return;
    if (!(v.model_unknown&256) && !w.audits[w.roots[v.root]].trials) return;
    // The root already includes its opening potion. Any further pre-turn
    // potion, stochastic prefix or missing cache entry is a different state.
    if (v.before[0] || v.split==1) { v.reply_partial|=1; return; }
    int id=w.roots[v.root],arm=id/MAX_FIRST;
    const DrawAudit* audit=w.audits+id;
    if (v.actions[0].kind==FLIP && w.paid_count[arm]>=0) {
        if (v.length<2 || v.before[1] || v.split==2) { v.reply_partial|=1; return; }
        int count=w.paid_count[arm];
        int k=0;
        for (;k<count;++k) if (same_move(saved_move(w.seconds[id].commands[k]),v.actions[1])) break;
        if (k>=count) { v.reply_partial|=1; return; }
        audit=&w.after_flip[arm][k];
    }
    v.response=audit->worst;
    if (audit->partial || !audit->draws) v.reply_partial|=1;
}
__device__ int dice_size(const Input& p) {
    if (!(p.board.potions & (1<<DICE)) || dice_frees_slot(p.board)) return 0;
    int count=1;
    for (int i=1;i<p.board.count;++i) count*=reroll_options(p.board,i).count;
    return count;
}
// Budget a position after observing its actual branching factor. The host
// supplies timing feedback only. A tight clock never suppresses an item arm,
// an enemy reveal, or a danger escalation.
__device__ void allocate_search(Request& q,const Work& w,Output& o) {
    HybridReport& x=o.hybrid;
    const Board& b=q.data.board;
    x.requested=q.budget;
    x.time_scale=q.speed ? q.speed : 100;
    x.idle=w.stalled;
    x.remaining=hi(0,DEPTH-w.stalled);
    x.stalled_guard=w.repeat;
    x.nominal=q.depth;
    if (q.fast || !w.firsts) return;
    int threats=0, elite=0, boss=0, foes=0, hp=0;
    for (int j=1;j<b.count;++j) {
        const Unit& u=b.units[j];
        if (!on_board(u) || friendly_object(u)) continue;
        ++foes; hp+=u.hp+!!u.shield;
        boss|=u.flags&BOSS;
        elite+=!!(u.flags&(QUICK|REACTIVE|HEAVY_ELITE|DOUBLE_ELITE|CORRUPTED_ELITE));
        if (u.action==FIRE || (u.count && u.ice<=1) || u.kind==PROGENY) ++threats;
    }
    bool danger=w.repeat || w.stalled>=8 || w.combos || boss || b.lights>=0 || b.statue_mode ||
                b.units[0].hp<=2 || threats>=2 || elite>=2 || hp>=12;
    bool dense=threats || elite || b.drop_count || b.hazard_count || b.trap_count ||
               foes>=3 || hp>6 || w.firsts>=32 || w.pairs>=260;
    int tier=danger ? 3 : dense ? 2 : (foes>1 || hp>3 || w.firsts>12 || w.pairs>88) ? 1 : 0;
    int target=tier==3?5000:tier==2?3456:tier==1?2112:960;
    int floor=hi(640,hi(w.firsts*3,lo(ROUTES,(w.firsts+w.pairs+8)*2)));
    if (tier<3) target=hi(floor,target*x.time_scale/100);
    if (!w.pairs && !w.combos && !b.bag_count) target=hi(256,w.firsts*3);
    q.budget=lo(q.budget,ROUTES);
    q.depth=12;
    x.tier=tier;
    x.tier_ms=tier==3?1050:tier==2?550:tier==1?260:100;
    x.nominal=q.depth;
}
extern "C" __global__ void v8_pack(Request* req, Openings* pools, Work* w, Output* o) {
    if (threadIdx.x || blockIdx.x) return;
    const Input& p=req->data;
    w->batch=0; w->supplemental.length=0;
    w->phase=PRIMARY; w->depth=w->goal=req->depth; w->limit=req->budget;
    w->firsts=w->pairs=w->focus_n=w->more=w->reserved=w->guard_count=0;
    w->best=w->runner=w->prior_root=-1; w->comparison_depth=req->depth;
    w->combos=p.chilling_combo || p.curse_combo;
    // Sato can copy a random pair even without a combo skill. Reserve space
    // for every outcome instead of discarding all such candidate openings.
    int copy_span=0;
    w->sato_draw=0;
    for(int i=1;i<p.board.count;++i) if(p.board.units[i].kind==SATO || p.board.units[i].kind==KABUKAI) {
        const Unit& u=p.board.units[i];
        int cards=__popc(sato_hand(p,p.board,u.kind==KABUKAI));
        copy_span=hi(copy_span,u.kind==SATO && (u.flags&CORRUPTED) ? cards*cards : cards);
        w->sato_draw|=(u.action==FIRE && holds(p,u,U_COPY_MIRROR));
        // Sato calls GetPseudorandomTileToCopy with lastTileCopied.
        // Unknown identity or multiple bosses require worst-case comparison.
        w->combos=(u.kind==SATO && w->combos<=1 && p.last_sato_tile>=-1 &&
                   p.last_sato_tile<p.board.tiles_count) ? 3:2;
    }
    o->budget=req->budget; o->repeated=w->repeat; o->compared_depth=req->depth;
    int faces=dice_size(p);
    w->dice_budget=faces<=req->budget/5 ? faces : 0;
    if (faces) o->dice_outcomes=faces;
    for (int arm=0;arm<POTION_ARMS;++arm) {
        Openings& list=pools[arm];
        w->paid_count[arm]=-1;
        int seen=0;
        for (int k=0;k<list.count;++k) {
            int id=arm*MAX_FIRST+k;
            o->transitions+=w->probes[id];
            ++o->first_candidates;
            Opening entry=list.items[k];
            if (entry.seconds<0) { ++o->discarded; continue; }
            list.items[seen]=entry;
            int root=arm*MAX_FIRST+seen++;
            w->roots[root]=id;
            if (p.board.lights>=0 || (!req->fast && rei_escape(p))) {
                count_audit(o->extra,w->audits[id]);
                if (p.free_flip && entry.first.kind==FLIP) {
                    w->paid_count[arm]=lo(entry.seconds,SAVED_SECONDS);
                    for (int k=0;k<lo(entry.seconds,SAVED_SECONDS);++k)
                        count_audit(o->extra,w->after_flip[arm][k]);
                }
            }
            w->root_winner[root]=-1;
            if (arm==w->prior.potion && w->prior.length && same_move(w->prior.actions[0],entry.first)) w->prior_root=root;
            w->jobs[w->firsts]=root;
            w->pairs+=entry.seconds;
            w->rank[w->firsts++]=w->pairs;
            list.pairs+=entry.seconds;
        }
        list.count=seen;
    }
    o->first_available=w->firsts;
    o->pairs_available=w->pairs;
    o->second_candidates=o->transitions-o->first_candidates;
    allocate_search(*req,*w,*o);
    w->depth=w->goal=w->comparison_depth=o->compared_depth=req->depth;
    w->limit=o->budget=req->budget;
    w->dice_budget=faces<=req->budget/5 ? faces : 0;
    o->hybrid.warm=w->prior_root>=0;
    o->hybrid.checked=w->matched;
    int confirmed=0;
    for (int j=0;j<w->seed_count;++j) {
        Plan& a=w->seeds[j];
        Openings& group=pools[a.potion];
        for (int k=0;k<group.count;++k) if (same_move(group.items[k].first,a.actions[0])) {
            a.root=a.potion*MAX_FIRST+k;
            if (confirmed!=j) w->seeds[confirmed]=a;
            ++confirmed; break;
        }
    }
    w->seed_count=confirmed;
    int basic=req->budget*60/100;
    int plus=req->budget/5-w->dice_budget;
    w->base_cap=basic+plus;
    w->n=basic+(w->combos ? 0 : plus);
    if (w->sato_draw && copy_span>1 && !req->fast) {
        // Leave room to retry the dangerous roots after *each* ordered draw.
        w->base_cap=lo(w->base_cap,req->budget/2);
        w->n=hi(w->firsts,w->base_cap/lo(copy_span,16));
    } else if (copy_span>1) w->n=hi(basic/3,w->base_cap/lo(copy_span,9));
    // Give the whole first layer priority over optional second moves.
    w->n=lo(w->base_cap-(w->combos ? UNITS-1 : 0),hi(w->n,w->firsts));
    if (w->firsts>w->n) {
        // When even the root set exceeds the cap, interleave potion arms rather
        // than allocating every slot to whichever inventory type is listed first.
        int dst=0;
        for (int j=0;j<MAX_FIRST && dst<w->firsts;++j)
            for (int arm=0;arm<POTION_ARMS;++arm)
                if (j<pools[arm].count) w->jobs[dst++]=arm*MAX_FIRST+j;
    }
    if (!w->pairs && !w->combos) w->n=lo(w->n,w->firsts);
    if (!w->firsts) w->n=0;
    w->seed_pairs=lo(w->pairs,hi(0,w->n-w->firsts-(w->prior_root>=0)));
    o->roots_truncated=hi(0,w->firsts-w->n);
    o->primary=w->n;
}
__device__ int nth_pair(const Work& w,int id,int& second) {
    int begin=0,end=w.firsts;
    while (begin<end) {
        int mid=(begin+end)>>1;
        if (w.rank[mid]<=id) begin=mid+1;
        else end=mid;
    }
    second=id-(begin?w.rank[begin-1]:0);
    return w.jobs[begin];
}
__device__ bool danger(const Board& b) {
    if (b.units[0].poison || b.units[0].burn || b.hazard_count) return true;
    for (int i=1;i<b.count;++i) {
        const Unit& u=b.units[i];
        if (!on_board(u) || friendly_object(u) || u.ice>1) continue;
        if (u.action==FIRE || (u.count && (u.flags & (QUICK|DOUBLE_ELITE))) || u.kind==WARDEN) return true;
    }
    return false;
}
// At an unresolved spawn the empty square behind us can cease to be an
// escape route. Only adjust the tie-break score. Never invent a hit, a
// spawn identity, a victory or a turn after the boundary.
__device__ int exposed_flank(const Board& b) {
    if (!b.wave_landed || b.won || b.last || b.count < 2 || b.statue_mode ||
        b.wave == 999 || (b.units[0].flags & SATO_ROOM)) return 0;
    const int cell = b.units[0].cell;
    int side = 0, near = b.cells, armed = 0;
    for (int i=1; i<b.count; ++i) {
        const Unit& u = b.units[i];
        if (!on_board(u) || friendly_object(u) || (u.flags & INANIMATE)) continue;
        int dist = u.cell - cell;
        int dir = dist > 0 ? 1 : -1;
        if (side && dir != side) return 0;
        side = dir;
        near = lo(near, mag(dist));
        if (u.ice < 2 && (u.count || u.action == FIRE)) ++armed;
    }
    int rear = cell - side;
    if (!side || !armed || near > 3 || !inside(b, rear) || at(b, rear) >= 0) return 0;
    // A clear, ready weapon and some space still help on a crowded board.
    return 16 + 6*lo(2, armed) + 4*(3-near) + (b.queued ? 0 : 6);
}
__device__ int readiness(const Board& b) {
    // Only public geometry and recharges: no synthetic enemy identities at a wave change.
    int mobility=(int)can_step(b,-1)+(int)can_step(b,1);
    int s=mobility*18+6*(b.two_way>=0 && b.swap_charge>=b.swap_cooldown);
    int near=0, far=0, spread=0;
    int dormant=dormant_smoke(b);
    for (int i=0;i<b.tiles_count;++i) {
        if (dormant&(1<<i)) continue;
        const Tile& t=b.tiles[i];
        int delay=hi(0,t.cooldown-t.charge)+(!t.free_play && !queued(b,i));
        int v=(16+lo(9,t.shot.value)*2)/(1+delay);
        if (v>near) { spread=far; far=near; near=v; }
        else if (v>far) { spread=far; far=v; }
        else spread=hi(spread,v);
    }
    const Unit& h=b.units[0];
    int front=h.facing>0?b.cells-h.cell-1:h.cell;
    return s+near+far+spread+front*2+15*h.shield-12*h.curse-8*h.poison-exposed_flank(b);
}
__device__ void close_plan(Plan& r, const Board& b, int depth) {
    r.urgent=!finished(b) && danger(b);
    r.horizon=depth; r.samples=1;
    r.readiness=readiness(b);
    r.score+=position(b) + r.readiness - r.turns*3 + 16*b.units[0].hp - 22*r.urgent;
    if (r.boundary && !b.won && !(b.units[0].flags & SATO_ROOM) && !b.lights_guessed) r.model_unknown|=1;
    // Without projected contact there is no reason to spend a no-op D6.
    if (b.invalid || (!finished(b) && r.turns<depth) || (r.potion==DICE && !r.collected)) r.length=0;
}
__device__ void close_line(const Input& p,Lane& f,int depth) {
    close_plan(f.plan,f.board,depth);
}
__device__ void start_line(const Input& p,Lane& f,int root,int second,unsigned seed,int stage,int greedy,int target) {
    f.plan={}; f.board=p.board; f.rng=seed ? seed:1u;
    f.protected_path=f.forced=f.trials=0; f.stage=stage;
    f.greedy=greedy; f.wanted=second; f.search_id=(int)seed;
    f.root_slot=root;
    f.plan.root=root; f.plan.potion=root/MAX_FIRST;
    f.plan.alive=1; f.plan.first_progress=target+1;
    potion(p,f.board,f.plan.potion);
    f.plan.potion_healing=f.board.units[0].hp-p.board.units[0].hp;
    f.seek=0;
    // Preserve dedicated no-use lines, greedy emergency responses and
    // staggered trials that can select a dose late in the horizon.
    f.item_mode=greedy ? 1 : (int)((seed>>6)%4);
    if (p.board.drop_count) {
        if (greedy || (seed%5)<2) {
            f.seek=pickup_goal(f.board,(int)(seed&0xffff));
            if (f.seek) f.item_mode=1;
        }
    }
}
// Consume original copies first. A contested pickup never authorizes a use,
// even when the player originally held an item of the same type.
__device__ bool from_drop(const Input& p,const Plan& r,int item) {
    int held=p.board.stock[item]-(r.potion==item);
    for (int j=0;j<=r.length && j<ACTIONS && held>0;++j)
        for (unsigned doses=r.before[j];doses;doses>>=5) held-=(doses&31u)==(unsigned)item;
    return held<=0;
}
__device__ bool may_use(const Input& p,const Board& b,const Plan& r,int item) {
    if (item<=0 || item>=DICE || !b.stock[item] || !b.bag_count) return false;
    if ((b.uncertain_loot&(1<<item)) && from_drop(p,r,item)) return false;
    // The second dose is conditional on the observed inventory after the
    // first. A fresh request is still required between the two uses.
    if (!r.length && (!r.potion || r.potion==DICE)) return false;
    return usable_potion(p,b,item) ||
           (b.bag_count==b.bag_slots && b.drop_count && b.units[0].hp<b.units[0].maximum &&
            target_distance(b,HEAL)<=CELLS);
}
__device__ bool take_item(const Input& p,Board& b,Plan& r,int item) {
    if (r.length>=ACTIONS || (r.before[r.length]>>25) || !may_use(p,b,r,item)) return false;
    bool picked=(b.picked_mask&(1<<item)) && from_drop(p,r,item);
    int hp=b.units[0].hp;
    if (picked && b.trade && b.opened_slot==-item && b.stock[item]==1) {
        b.trade=0; b.opened_slot=0;
    }
    potion(p,b,item);
    if (b.invalid) return false;
    unsigned doses=r.before[r.length];
    int off=0;
    for (unsigned d=doses;d;d>>=5) off+=5;
    r.before[r.length]=doses | ((unsigned)(item+(picked?16:0))<<off);
    if (picked && !r.secondary) { r.secondary=item; r.secondary_at=r.length+1; }
    r.potion_healing+=b.units[0].hp-hp;
    return true;
}
__device__ bool take_sequence(const Input& p,Board& b,Plan& r,unsigned doses) {
    for (;doses;doses>>=5)
        if (!take_item(p,b,r,doses&15)) return false;
    return true;
}
__device__ int planned_response(const Input& p,const Board& b,const Plan& r,int mode,int seek,unsigned rng) {
    int mask=b.potions & ((1<<DICE)-1);
    if (!mode || !mask || (!r.length && !(mask&b.picked_mask))) return 0;
    // Use an independent draw so conserving a dose leaves the action RNG alone.
    unsigned draw=rng^(0x9e3779b9u*(r.length+1));
    random_number(draw);
    if (mode>=2 && draw%100u>=(mode==2?16u:36u)) return 0;
    const Unit& h=b.units[0];
    bool threatened=mode!=1 || danger(b);
    int best=0,value=-1;
    for (int i=1;i<DICE;++i) if ((mask&(1<<i)) && may_use(p,b,r,i)) {
        if (!threatened && !(i==HEAL && (h.hp<=2 || h.maximum-h.hp>=3))) continue;
        int points=mode==1 ? stock_value(b,i)+(i==seek?12:0) : (int)(random_number(draw)&65535u);
        if (points>value) { best=i; value=points; }
    }
    return best;
}

__device__ __noinline__ void advance_line(const Input& p,const Openings* pools,Lane& f,int until,int target,
                                         const Plan* hint,int force_count,bool strict,const Work* cache=0) {
    Board& b=f.board; Plan& r=f.plan;
    while (!finished(b) && !b.invalid && r.turns<until && r.length<ACTIONS) {
        int k=r.length;
        bool admitted=hint && k<force_count;
        // A forced prefix replays the exact timing, including deliberate
        // omissions. Revalidate against the inventory before each action.
        int extra=admitted ? hint->before[k] :
                  (k<2 && f.protected_path && f.wanted>=0 ? 0 : planned_response(p,b,r,f.item_mode,f.seek,f.rng));
        if (extra && !take_sequence(p,b,r,extra)) {
            if (r.before[k]) { b.invalid=1; break; }
            if (strict) { b.invalid=1; break; }
            force_count=f.forced=k; r.continued=0;
        }
        MoveCode move=pools[r.potion].items[r.root%MAX_FIRST].first;
        if (k) {
            bool free_turn=p.free_flip && r.actions[k-1].kind==FLIP;
            bool forced=hint && k<force_count;
            if (forced) {
                move=hint->actions[k];
                FindMove check={move,false};
                legal(b,check,!free_turn);
                if (!check.found) {
                    if (strict) { b.invalid=1; break; }
                    force_count=f.forced=k; forced=false; r.continued=0;
                }
            }
            if (!forced) {
                int wanted=k==1 ? f.wanted : -1;
                int watch=r.turns+1<target && f.stage==EXTEND;
                unsigned selector=random_number(f.rng);
                unsigned draw=random_number(f.rng)%100;
                if (cache && wanted>=0 && wanted<SAVED_SECONDS && !r.before[0] && !r.before[1] &&
                    !b.scenario && !b.chance_count && !r.split &&
                    wanted<pools[r.potion].items[r.root%MAX_FIRST].seconds) {
                    move=saved_move(cache->seconds[cache->roots[r.root]].commands[wanted]);
                } else {
                    Choices v={p,b,wanted,0,0,{},{},selector,{},0,f.seek,watch};
                    legal(b,v,!free_turn);
                    f.trials+=v.trials;
                    if (!v.count) { b.invalid=1; break; }
                    int rank=f.greedy || draw<42 ? 0 : draw<64 ? 1 : draw<77 ? 2 : draw<86 ? 3 : draw<93 ? 4 : 5;
                    if (wanted>=0 && wanted<v.seen) move=v.requested.move;
                    else if (!f.greedy && draw>=95) move=v.sampled;
                    else move=v.best[lo(rank,v.count-1)].move;
                }
            }
        }
        Events e={};
        step(p,b,move,e); ++f.trials;
        if (!acceptable(b,move,e)) { b.invalid=1; break; }
        if (b.chance_count && !r.split) f.search_id=(int)f.rng;
        record_move(r,b,move,e,target,true);
    }
}
__device__ unsigned policy_seed(int lane,int phase) {
    // Indexed by logical work, not launch timing or the game's random stream.
    return 2654435761u*(unsigned)(1+lane+phase*8191);
}
// Batch zero preserves the baseline. Later batches vary only the search policy.
__device__ unsigned route_seed(int id,int phase,int batch) {
    if (!batch) return policy_seed(id,phase);
    unsigned x=policy_seed(id,phase+8*batch);
    x=(x^(x>>16))*0x7feb352du;
    x=(x^(x>>15))*0x846ca68bu;
    x^=x>>16;
    return x?x:1u;
}
extern "C" __global__ void v8_seed(const Request* req,const Openings* pools,Work* w,Output* o) {
    int id=blockIdx.x*blockDim.x+threadIdx.x;
    if (id>=w->n) return;
    int second=-1,root;
    bool protect=id<w->firsts+w->seed_pairs;
    int batch=w->batch;
    unsigned generation=route_seed(id,0,batch);
    if (id<w->firsts) root=w->jobs[(id+batch*w->n)%w->firsts];
    else if (id<w->firsts+w->seed_pairs) {
        int slot=(int)((long long)(id-w->firsts)*w->pairs/w->seed_pairs);
        if (batch) slot=(slot+(int)(route_seed(0,1,batch)%(unsigned)w->pairs))%w->pairs;
        root=nth_pair(*w,slot,second);
    } else if (w->pairs && (id%4)!=0) {
        int slot=(int)(generation%(unsigned)w->pairs);
        root=nth_pair(*w,slot,second);
    } else root=w->jobs[id%w->firsts];
    int idx=w->n-id-1;
    bool use_hint=!batch && !protect && idx<=w->seed_count && w->prior_root>=0;
    const Plan* seed=use_hint && idx?&w->seeds[idx-1]:&w->prior;
    if (use_hint) {
        root=idx?seed->root:w->prior_root;
        second=-1;
        atomicAdd(&o->hybrid.warm_lanes,1);
    }
    Lane f;
    start_line(req->data,f,root,second,generation,PRIMARY,!batch && id<w->firsts,w->goal);
    f.protected_path=protect || use_hint || f.seek;
    f.seed_index=use_hint ? idx:0;
    f.forced=use_hint ? seed->length : 0;
    f.plan.continued=use_hint;
    advance_line(req->data,pools,f,3,w->goal,seed,f.forced,false,w);
    atomicAdd(&o->transitions,f.trials);
    f.trials=0;
    w->lanes[0][id]=f;
}
// Stratified beam. Root and two-action representatives always survive. At
// depths 3 and 6 compare partial routes in small independent groups. Keep
// the best prefix plus diverse unmodified trajectories, then branch again.
__device__ bool better_partial(const Lane& a,const Lane& b) {
    if (a.plan.hits!=b.plan.hits) return a.plan.hits<b.plan.hits;
    if (a.plan.lost!=b.plan.lost) return a.plan.lost<b.plan.lost;
    if (a.plan.shield_breaks!=b.plan.shield_breaks) return a.plan.shield_breaks<b.plan.shield_breaks;
    if (a.plan.uses!=b.plan.uses) return a.plan.uses<b.plan.uses;
    if (a.plan.collected!=b.plan.collected) return a.plan.collected>b.plan.collected;
    int x=a.plan.score+position(a.board), y=b.plan.score+position(b.board);
    return x>y;
}
extern "C" __global__ void v8_layer(const Request* req,const Openings* pools,Work* w,Output* o,int stage) {
    int id=blockIdx.x*blockDim.x+threadIdx.x;
    if (id>=w->n) return;
    const Lane* source=w->lanes[stage];
    const Lane& own=source[id];
    int pick=id;
    // Reserve every third new batch for breadth, independent of early damage dealt.
    if ((!w->batch || w->batch%3) && !own.protected_path && !own.plan.split &&
        !finished(own.board) && (id%4)<2) {
        for (int k=1;k<5;++k) {
            int j=(id+k*(stage ? 53 : 17))%w->n;
            const Lane& contender=source[j];
            if (finished(contender.board) || contender.plan.split || contender.board.invalid) continue;
            if (better_partial(contender,source[pick])) pick=j;
        }
    }
    Lane f=source[pick];
    if (pick!=id) {
        f.protected_path=f.greedy=f.forced=f.plan.continued=0;
        f.rng=route_seed(id,stage+4,w->batch);
        atomicAdd(&o->beam_promotions,1);
    }
    int until=stage==0 ? 6 : w->goal;
    const Plan* seed=f.seed_index ? &w->seeds[f.seed_index-1]:&w->prior;
    advance_line(req->data,pools,f,until,w->goal,seed,f.forced,false);
    atomicAdd(&o->transitions,f.trials); f.trials=0;
    if (!stage) w->lanes[1][id]=f;
    else {
        close_line(req->data,f,w->goal);
        w->rows[id]=f.plan;
        w->policy[id]=f.search_id;
        w->coin[id]=f.greedy;
        w->seek[id]=f.seek; w->item_mode[id]=f.item_mode;
    }
}


// Schedule complete sets on one GPU thread in a stable order. A rejected set
// cannot win on a favorable first sample. Do not count hash hits as equality.
__device__ unsigned path_hash(const Plan& p,int n) {
    unsigned h=2166136261u^(unsigned)p.potion;
    for (int k=0;k<n;++k) if (p.before[k]) h=(h^(unsigned)((k+1)*257+p.before[k]))*0x85ebca6bu;
    for (int j=0;j<n;++j) {
        MoveCode a=p.actions[j];
        h=(h^(unsigned)(a.kind+8*(a.a+1)+128*(a.b+1)+2048*(a.c+1)))*16777619u;
    }
    return h;
}
__device__ int find_slot(const Plan& p,const int* table,const Plan* rows,bool pair,int size=HASH) {
    int len=pair ? 2 : p.length;
    int at=(int)(path_hash(p,len)&(size-1));
    while (table[at]) {
        const Plan& old=rows[table[at]-1];
        // Distinct stressed outcomes can use identical commands. Keep the
        // outcome as part of full-line equality, never of opening coverage.
        bool same_row = old.length==p.length && old.scenario_index==p.scenario_index &&
                        old.split==p.split && old.span==p.span && old.model_unknown==p.model_unknown &&
                        old.mass==p.mass && (!p.split || (old.complete==p.complete && old.clear==p.clear &&
                        !!old.progress==!!p.progress)) && (!p.mass || (old.clean_mass==p.clean_mass &&
                        old.hit_mass==p.hit_mass && old.lost_mass==p.lost_mass));
        if ((pair || same_row) && same_prefix(p,old,len)) break;
        at=(at+1)&(size-1);
    }
    return at;
}
extern "C" __global__ void v8_reserve(Work* w,Output* o) {
    if (threadIdx.x || blockIdx.x) return;
    w->extra=0;
    if (!w->n) return;
    for (int i=0;i<ROUND_HASH;++i) w->scratch[i]=0;
    o->attempts+=w->n;
    for (int i=0;i<w->n;++i) {
        const Plan& p=w->rows[i];
        w->base[i]=-1;
        if (!p.length) { ++o->incomplete; continue; }
        int slot=find_slot(p,w->scratch,w->rows,false,ROUND_HASH);
        if (w->scratch[slot]) { ++o->duplicates; continue; }
        w->scratch[slot]=i+1;
        int need=p.split ? p.span-1 : 0;
        if (need<0 || need>=(UNITS-1)*(UNITS-1) || w->n+w->extra+need>w->base_cap) {
            ++o->deferred;
            continue;
        }
        w->base[i]=w->n+w->extra;
        if (need) ++o->bundles;
        for (int s=1;s<=need;++s) w->siblings[w->extra++]={i,s};
    }
    o->attempts+=w->extra; o->siblings+=w->extra;
}
extern "C" __global__ void v8_outcomes(const Request* req,const Openings* pools,Work* w,Output* o) {
    int id=blockIdx.x*blockDim.x+threadIdx.x;
    if (id>=w->extra) return;
    Partner job=w->siblings[id];
    const Plan& canonical=w->rows[job.parent];
    Lane branch;
    start_line(req->data,branch,canonical.root,-1,w->policy[job.parent],w->phase,w->coin[job.parent],w->goal);
    if (w->phase==EXTEND && job.parent>=128) branch.stage=PRIMARY;
    branch.board.scenario=job.outcome;
    branch.seek=w->seek[job.parent]; branch.item_mode=w->item_mode[job.parent];
    // Replay precisely through the action producing the first uncertain event.
    // Branch-dependent responses become available only at the next decision.
    advance_line(req->data,pools,branch,w->goal,w->goal,&canonical,canonical.split,true);
    close_line(req->data,branch,w->goal);
    atomicAdd(&o->transitions,branch.trials);
    branch.plan.scenario_index=job.outcome;
    if (branch.plan.split!=canonical.split) branch.plan.length=0;
    // Nonuniform conditional populations can have different products. Do not
    // call a rectangular sample of such a tree a fully resolved distribution.
    else if (branch.plan.span!=canonical.span) branch.plan.model_unknown|=8;
    w->rows[w->n+id]=branch.plan;
}
__device__ int admit(Work& w,Output& o,const Plan& p) {
    int at=find_slot(p,o.table,o.plans,false);
    if (o.table[at]) {
        ++o.duplicates;
        int old=o.table[at]-1;
        if (w.phase==EXTEND && p.horizon>o.plans[old].horizon) {
            // A terminal prefix proved again at the longer horizon is the same plan.
            // Use its freshly recomputed values so all comparisons use one horizon.
            o.plans[old]=p;
        }
        return old;
    }
    if (o.count>=LIMIT) { ++o.incomplete; return -1; }
    int index=o.count++;
    o.table[at]=index+1;
    o.plans[index]=p;
    if (p.alive && !p.lost && !p.revived && !p.shield_breaks && !(p.model_unknown&~64)) ++o.safe_groups;
    if (!o.roots_seen[p.root]++) ++o.first_covered;
    o.potions_covered|=1<<p.potion;
    if (p.length>=2 && p.split!=1 && !p.before[0] && !p.before[1]) {
        int pair=find_slot(p,o.pair_table,o.plans,true);
        if (!o.pair_table[pair]) { o.pair_table[pair]=index+1; ++o.pairs_covered; }
    }
    o.peak_depth=hi(o.peak_depth,p.turns);
    if (!p.alive) ++o.dead;
    else if (p.clear) ++o.clear;
    else if (p.turns>=p.horizon) ++o.full;
    return index;
}
__device__ bool ahead(const Output& o,int a,int b,bool repeated) {
    return a>=0 && (b<0 || compare_plan(o.plans[a],o.plans[b],repeated)>0);
}
__device__ void rank_final(Work& w,Output& o) {
    int chosen[FINALISTS]={-1,-1,-1,-1};
    for (int i=0;i<w.firsts;++i) {
        int c=w.root_winner[w.jobs[i]];
        if (c<0 || !ahead(o,c,chosen[FINALISTS-1],w.repeat)) continue;
        int slot=FINALISTS-1;
        while (slot>0 && ahead(o,c,chosen[slot-1],w.repeat)) {
            chosen[slot]=chosen[slot-1]; --slot;
        }
        chosen[slot]=c;
    }
    w.focus_n=0;
    for (int k=0;k<FINALISTS && chosen[k]>=0;++k) w.focus[w.focus_n++]=chosen[k];
    w.best=chosen[0]; w.runner=chosen[1];
}
// Prefix equality includes all purchases and moves up to and including
// the reveal. Distinct public outcomes may then use different suffixes.
// A sampled hidden selector by itself never authorizes a separate decision.
__device__ int outcome_row(const Work& w,int i,int k) { return k?w.base[i]+k-1:i; }
__device__ __noinline__ void visible_responses(Work& w) {
    for (int i=0;i<ROUND_HASH;++i) w.scratch[i]=0;
    for (int i=0;i<w.n;++i) {
        const Plan& a=w.rows[i];
        if (w.base[i]<0 || !a.split || a.span<2) continue;
        bool visible=true;
        for (int k=0;k<a.span && visible;++k) {
            const Plan& p=w.rows[outcome_row(w,i,k)];
            if (p.length<a.split || p.split!=a.split || p.span!=a.span || p.scenario_index!=k ||
                p.root!=a.root || p.horizon!=a.horizon || !same_prefix(p,a,a.split) ||
                (p.model_unknown&8)) { visible=false; break; }
            for (int j=0;j<k;++j)
                if (p.reveal==w.rows[outcome_row(w,i,j)].reveal) { visible=false; break; }
        }
        if (!visible) continue;
        int slot=(int)(path_hash(a,a.split)&(ROUND_HASH-1));
        while (w.scratch[slot]) {
            const Plan& b=w.rows[w.scratch[slot]-1];
            if (a.split==b.split && a.span==b.span && a.root==b.root && same_prefix(a,b,a.split)) break;
            slot=(slot+1)&(ROUND_HASH-1);
        }
        if (!w.scratch[slot]) { w.scratch[slot]=i+1; continue; }
        int first=w.scratch[slot]-1;
        for (int k=0;k<a.span;++k) {
            const Plan& p=w.rows[outcome_row(w,i,k)];
            Plan& kept=w.rows[outcome_row(w,first,k)];
            if (p.reveal==kept.reveal && compare_plan(p,kept,w.repeat)>0) kept=p;
        }
    }
}
extern "C" __global__ void v8_reduce(Work* w,Output* o) {
    if (blockIdx.x || threadIdx.x || !w->n) return;
    if (w->extra) visible_responses(*w);
    for (int i=0;i<w->n;++i) {
        if (w->base[i]<0) continue;
        const Plan& first=w->rows[i];
        int worst=i, span=first.split?first.span:1, uncertain=first.model_unknown;
        int mass=w->combos==3 ? first.draw_mass : (w->combos==1);
        int clean=unhurt(first)*mass;
        long long hits=(long long)first.hits*mass, lost=(long long)first.lost*mass;
        int complete=first.complete, clear=first.clear, progress=makes_progress(first);
        for (int k=1;k<span;++k) {
            int j=outcome_row(*w,i,k);
            const Plan& sibling=w->rows[j];
            if (sibling.length<first.split || sibling.scenario_index!=k || sibling.split!=first.split ||
                sibling.span!=span || sibling.horizon!=first.horizon ||
                !same_prefix(first,sibling,first.split)) { worst=-1; break; }
            uncertain|=sibling.model_unknown;
            complete&=sibling.complete; clear&=sibling.clear; progress&=makes_progress(sibling);
            int weight=w->combos==3 ? sibling.draw_mass : (w->combos==1);
            mass=mass && weight ? mass+weight : 0;
            clean+=unhurt(sibling)*weight;
            hits+=(long long)sibling.hits*weight; lost+=(long long)sibling.lost*weight;
            // Do not let the cycle guard hide damage on a different outcome.
            if (compare_plan(sibling,w->rows[worst],false)<0) worst=j;
        }
        if (worst<0) { ++o->incomplete; continue; }
        Plan& p=w->rows[worst];
        if (o->extra.draw_roots) attach_draw(*w,p);
        p.samples=span;
        p.model_unknown|=uncertain;
        p.complete=complete; p.clear=clear;
        if (w->repeat && !progress) p.progress=0;
        if (uncertain&(2|4|8|16|128|256)) p.complete=p.clear=0;
        p.clean_mass=p.hit_mass=0;
        // The two ComboKill skills use NextRandomUniform. Mixed-radix
        // enumeration is exact only when all leaves have the same product.
        if (span>1 && mass && !uncertain && !p.reply_partial && !p.response && !p.light_cost &&
            hits<=2147483647 && lost<=2147483647) {
            p.mass=mass; p.clean_mass=clean; p.hit_mass=(int)hits; p.lost_mass=(int)lost;
        }
        int pos=admit(*w,*o,p);
        if (pos<0) continue;
        if (w->phase==EXTEND) {
            int group=i%w->focus_n;
            if (ahead(*o,pos,w->ext_winner[group],w->repeat)) w->ext_winner[group]=pos;
        } else {
            int& leader=w->root_winner[p.root];
            if (ahead(*o,pos,leader,w->repeat)) leader=pos;
        }
    }
    if (w->phase!=EXTEND) {
        rank_final(*w,*o);
        return;
    }
    // A deeper comparison can replace the last checkpoint only as a whole.
    int first=-1,second=-1;
    for (int k=0;k<w->focus_n;++k) {
        int candidate=w->ext_winner[k];
        if (candidate<0) { ++o->incomplete; return; }
        if (ahead(*o,candidate,first,w->repeat)) { second=first; first=candidate; }
        else if (ahead(*o,candidate,second,w->repeat)) second=candidate;
    }
    w->best=first; w->runner=second;
    o->compared_depth=w->goal;
}
extern "C" __global__ void v8_schedule(const Request* req,Work* w,Output* o,int phase) {
    if (blockIdx.x || threadIdx.x) return;
    w->phase=phase;
    w->n=w->extra=0;
    if (!w->focus_n || w->best<0) return;
    const Plan& leader=o->plans[w->best];
    if (phase==REVIEW) {
        o->finalists=w->focus_n;
        if (!w->pairs && !w->combos) return;
        bool urgent=!leader.alive || leader.lost || leader.shield_breaks ||
                    (req->data.board.units[0].hp<=2 && !leader.clear) || w->repeat;
        if (w->sato_draw && leader.split==1 && !leader.boundary && !leader.complete) urgent=true;
        for (int k=0;k<w->focus_n;++k) {
            const Plan& f=o->plans[w->focus[k]];
            if (!f.boundary && f.alive && !f.complete && f.urgent) urgent=true;
        }
        w->more= !req->fast && urgent && req->depth<MAIN_LIMIT;
        // Preserve paired reviews, but move more capacity into full continuations
        // when an exposed finalist may have spent its cover on the last turn.
        int guard=w->more ? req->budget*(w->combos ? 7 : 12)/100 : 0;
        if (w->more && w->sato_draw) guard=lo(req->budget*3/10,hi(0,req->budget-o->attempts-w->dice_budget)*2/3);
        w->base_cap=req->budget-o->attempts-guard-w->dice_budget;
    } else {
        if (!w->more) return;
        w->goal=MAIN_LIMIT;
        w->base_cap=req->budget-o->attempts-w->dice_budget;
        for (int k=0;k<w->focus_n;++k) {
            const Plan& anchor=o->plans[w->focus[k]];
            int n=0;
            for (int i=0;i<o->count;++i) {
                const Plan& p=o->plans[i];
                if (p.root!=anchor.root || !p.alive || p.turns<w->depth || p.split ||
                    p.hits>anchor.hits || p.lost>anchor.lost || p.shield_breaks>anchor.shield_breaks) continue;
                int slot=n<128 ? n : (int)(policy_seed(i,7)%(unsigned)(n+1));
                if (slot<128) w->extension_pool[k][slot]=i;
                ++n;
            }
            w->n_prefix[k]=lo(n,128);
        }
    }
    for (int k=0;k<w->focus_n;++k) w->ext_winner[k]=-1;
    int cap=hi(0,w->base_cap), reserve=0;
    if (w->combos) {
        for (int k=0;k<w->focus_n;++k) reserve+=hi(0,o->plans[w->focus[k]].span-1);
        reserve=hi(reserve,cap/4);
    }
    // Aligned seeds and equal allocations. No extra vote for the cheaper root.
    int trials=hi(0,cap-reserve)/w->focus_n;
    if (w->sato_draw) {
        int cost=0;
        for (int k=0;k<w->focus_n;++k) cost+=hi(1,o->plans[w->focus[k]].span);
        // For an immediate reveal every retry of a root has the same group size.
        if (cost>w->focus_n) trials=cap/cost;
    }
    w->n=trials*w->focus_n;
    if (phase==REVIEW) {
        o->review=w->n;
        o->min_reviews=o->max_reviews=trials;
        o->rechecked=trials ? w->focus_n : 0;
    } else o->extension=w->n;
}
extern "C" __global__ void v8_focus(const Request* req,const Openings* pools,Work* w,Output* o) {
    int id=blockIdx.x*blockDim.x+threadIdx.x;
    if (id>=w->n) return;
    int k=id%w->focus_n, trial=id/w->focus_n;
    bool deep=w->phase==EXTEND;
    bool inherit=deep && trial>0 && trial%5!=4 && w->n_prefix[k]>0;
    int ordinal=trial-1-(trial+1)/5;
    int parent=inherit ? w->extension_pool[k][ordinal%w->n_prefix[k]] : w->focus[k];
    const Plan& anchor=o->plans[parent];
    unsigned seed=policy_seed(trial,w->phase);
    int available=anchor.split?anchor.split:anchor.length;
    // Some safe prefixes postpone a lethal counterattack exactly until the
    // short cutoff. Branch a few moves earlier as well as replaying them in full.
    int forced=(trial==0 || inherit) ? available : 1;
    if (inherit && trial>w->n_prefix[k] && (trial%3)==1)
        forced=hi(1,available-1-(int)(seed%4));
    if (trial && !inherit && available>1 && trial%3!=1)
        forced=1+(int)((unsigned)(trial*37)%(unsigned)available);
    int second=-1;
    if (forced==1 && trial>0) {
        int n=pools[anchor.potion].items[anchor.root%MAX_FIRST].seconds;
        if (n>0 && trial<=n) second=trial-1;
    }
    bool greedy=trial==0 || trial%9==1 || (inherit && (trial<=w->n_prefix[k] || trial%3==1));
    // Only the last deterministic review. Trial zero keeps the full anchor.
    // Once second-move coverage is complete, greedy trials nine apart are
    // identical without a pickup target. Keep the first and vary the rest.
    if (trial && !deep && !w->more && !w->combos && !anchor.split && available>1 &&
        !req->fast) {
        bool repeated=greedy && !req->data.board.drop_count;
        // Keep the greedy treatment aligned across finalists.
        for (int j=0;repeated && j<w->focus_n;++j) {
            const Plan& z=o->plans[w->focus[j]];
            repeated=trial>pools[z.potion].items[z.root%MAX_FIRST].seconds+9;
        }
        if (forced==available || repeated) {
            forced=1+(int)((seed^(seed>>16))%(unsigned)(available-1));
            greedy=false;
        }
    }
    Lane f;
    start_line(req->data,f,anchor.root,second,seed,w->phase,greedy,w->goal);
    if (deep && id>=128) f.stage=PRIMARY;
    advance_line(req->data,pools,f,w->goal,w->goal,&anchor,forced,true,w);
    close_line(req->data,f,w->goal);
    atomicAdd(&o->transitions,f.trials);
    w->rows[id]=f.plan;
    w->policy[id]=f.search_id;
    w->coin[id]=f.greedy;
    w->seek[id]=f.seek; w->item_mode[id]=f.item_mode;
}
extern "C" __global__ void v8_choose(const Request* req,Work* w,Output* o) {
    if (blockIdx.x || threadIdx.x || w->best<0) return;
    o->best=o->plans[w->best];
    if (w->runner>=0) o->runner=o->plans[w->runner];
    if (w->dice_budget && (!o->best.alive || o->best.lost || o->best.revived)) o->dice_trials=w->dice_budget;
}
__device__ __noinline__ void rescue_sans_item(const Input& p,const Openings* pools,Output& o);
// An enemy dies from the opening hit, or a guard moves, and the shot behind
// him becomes live only on the following enemy decision. A distant hit at the
// very last step is therefore not a way out of a stalemate.
enum ExtraCause { X_LOSS=1, X_SHIELD=2, X_EDGE=4, X_REPEAT=8, X_ELITES=16, X_KOWA=32, X_DRIFT=64, X_REPLY=128, X_LIGHT=256 };
enum { ELITE_MASK=QUICK|DOUBLE_ELITE|HEAVY_ELITE|REACTIVE|CORRUPTED_ELITE };
__device__ bool kowa_cover(const Input& p,const Board& b) {
    for (int i=1;i<b.count;++i) {
        const Unit& k=b.units[i];
        if (k.kind!=KOWA || !on_board(k)) continue;
        bool smoke=holds(p,k,U_SMOKE) || (k.action==LOAD && named(p,k.next,U_SMOKE));
        if (!smoke) continue;
        int side=k.cell>b.units[0].cell ? 1 : -1;
        int behind=k.cell+side;
        if (inside(b,behind) && at(b,behind)<0) continue;
        return !path_free(b,k.cell,b.units[0].cell);
    }
    return false;
}
// A last-layer kill can unblock a queued shot. Replay the actual plan out
// to its cutoff and enumerate immediate replies there. Treat uncertain
// draws, fresh spawns and combinations of doses as unverified, never forced.
__device__ __noinline__ int cutoff_reply(const Input& p,const Plan& a,ExtraReport& x) {
    if (!a.alive || a.complete || a.boundary || a.split || a.model_unknown || a.lost ||
        a.shield_breaks || !a.length || a.potion==DICE) return 0;
    Board b=p.board;
    potion(p,b,a.potion);
    for (int k=0;k<a.length;++k) {
        for (unsigned doses=a.before[k];doses;doses>>=5) potion(p,b,doses&15);
        if (b.invalid || b.chance_count || b.unknown) return 0;
        Events ev={};
        step(p,b,a.actions[k],ev); ++x.checked;
        if (b.invalid || b.chance_count || b.unknown || finished(b) || ev.lost || ev.revived) return 0;
    }
    if (b.bag_count>1 || b.stock[DICE] || b.drop_count) return 0;
    int best=best_committed_risk(p,b,x.checked);
    if (best==UNKNOWN_RISK) return 0;
    for (int item=1;item<DICE && best;++item) if (usable_potion(p,b,item)) {
        Board after=b; potion(p,after,item);
        if (after.invalid || after.unknown || after.chance_count) return 0;
        int risk=best_committed_risk(p,after,x.checked);
        if (risk==UNKNOWN_RISK) return 0;
        best=lo(best,risk);
    }
    return best;
}
// Unseen lights change which boss hits will connect, not the already
// telegraphed arrow or swirl. Evaluate the best legal response separately
// for every light layout. No command before the reveal depends on its result.
struct LightChoice {
    const Input& p; const Board& b; int& trials; int& best; int prior;
    __device__ __noinline__ void operator()(MoveCode m) {
        if (!best) return;
        Board after; copy_probe(after,b); Events e={};
        step(p,after,m,e); ++trials;
        if (!acceptable(after,m,e) || after.chance_count) return;
        best=lo(best,plus_harm(prior,charge(after,e)));
    }
};
__device__ __noinline__ int light_response(const Input& p,const Board& b,int& trials) {
    int best=NO_REPLY;
    for (int item=0;item<DICE && best;++item) {
        if (item && !usable_potion(p,b,item)) continue;
        Board after; copy_probe(after,b);
        if (item) potion(p,after,item);
        if (after.invalid) continue;
        LightChoice here={p,after,trials,best,0};
        legal(after,here,!p.free_flip,false);
        if (!best || !p.free_flip || after.units[0].ice || after.units[0].stun) continue;
        Events e={}; step(p,after,{FLIP,-1,-1,-1},e); ++trials;
        if (after.invalid || after.chance_count) continue;
        int prefix=charge(after,e);
        if (finished(after)) best=lo(best,prefix);
        else {
            LightChoice turned={p,after,trials,best,prefix};
            legal(after,turned,false,false);
        }
    }
    return best;
}
__device__ __noinline__ int light_test(const Input& p,const Board& b,int& trials,int& layouts,bool stop_on_loss) {
    if (!b.lights_guessed || !b.wave_landed || (b.unknown&~(64|128)) ||
        b.chance_count || b.invalid || b.won) return -1;
    int limit=0;
    for (int i=1;i<b.count;++i) if (b.units[i].kind==NOBUNAGA && b.units[i].hp>0) {
        const Unit& u=b.units[i];
        limit=u.hp*1000>333*u.maximum ? 2 : 1;
        if (!(u.flags&CORRUPTED) && u.hp*1000>666*u.maximum) limit=3;
    }
    if (!limit || b.lights<=0 || b.cells>12) return -1;
    int worst=0, sides=1|(1<<(b.cells-1)),initial=layouts;
    for (int mask=b.lights;mask;mask=(mask-1)&b.lights) {
        if (__popc(mask)!=limit || (limit<3 && !(mask&~sides))) continue;
        ++layouts;
        Board next; copy_probe(next,b); next.lights=mask;
        next.lights_guessed=next.wave_landed=0; next.unknown&=~128;
        int best=light_response(p,next,trials);
        if (best>=NO_REPLY) return -1;
        worst=hi(worst,best);
        if (stop_on_loss && worst) return worst;
    }
    return layouts>initial?worst:-1;
}
// At a hidden draw the first action is irrevocable. Later inputs may
// depend on the card that actually appeared. For each allowed draw, find
// the least costly response through loading and the next enemy action.
// This is a bounded min/max/min check, with no assumptions on draw weights.
struct DrawChoice {
    const Input& p; const Board& b; int& trials; int& best; int prefix;
    __device__ __noinline__ void operator()(MoveCode m) {
        if (!best) return;
        Board next; copy_probe(next,b); Events e={};
        step(p,next,m,e); ++trials;
        if (!acceptable(next,m,e) || next.chance_count || next.invalid) return;
        int cost=plus_harm(prefix,charge(next,e));
        if (cost>=best) return;
        if (!next.won && next.units[0].hp>0 && exposed(next)) {
            int more;
            if (next.lights_guessed) {
                int layouts=0;
                more=light_test(p,next,trials,layouts,false);
            } else {
                if (next.wave_landed || (next.unknown & (2|8|16|32|128|256))) return;
                more=light_response(p,next,trials);
            }
            if (more<0 || more>=NO_REPLY) return;
            cost=plus_harm(cost,more);
        }
        best=lo(best,cost);
    }
};
__device__ __noinline__ int after_draw(const Input& p,const Board& b,int& trials) {
    int best=NO_REPLY;
    for (int item=0;item<DICE && best;++item) {
        if (item && !usable_potion(p,b,item)) continue;
        Board next; copy_probe(next,b);
        if (item) potion(p,next,item);
        if (next.invalid) continue;
        DrawChoice reply={p,next,trials,best,0};
        legal(next,reply,!p.free_flip,false);
        if (!best || !p.free_flip || next.units[0].ice || next.units[0].stun) continue;
        Events e={}; step(p,next,{FLIP,-1,-1,-1},e); ++trials;
        if (next.invalid || next.chance_count) continue;
        int cost=charge(next,e);
        if (next.won) best=lo(best,cost);
        else {
            DrawChoice turned={p,next,trials,best,cost};
            legal(next,turned,false,false);
        }
    }
    return best;
}
template<int N> struct ReiMoves {
    const Input& p; const Board& b; int& trials; int& best; int& partial; int cost;
    __device__ __noinline__ void operator()(MoveCode m) {
        if (cost>=best) return;
        if (trials>=REI_CAP) { partial=1; return; }
        Board child; copy_probe(child,b); Events e={};
        step(p,child,m,e); ++trials;
        if (!acceptable(child,m,e)) return;
        int next=plus_harm(cost,charge(child,e));
        if (next>=best) return;
        if (child.chance_count || child.wave_landed || child.unknown) { partial=1; return; }
        if (N==1 || finished(child)) { best=next; return; }
        ReiMoves<N-1> follow={p,child,trials,best,partial,next};
        legal(child,follow,true,false);
    }
};
template<> __device__ void ReiMoves<0>::operator()(MoveCode) {}
__device__ __noinline__ int rei_pair(const Input& p,const Board& b,DrawAudit& out) {
    int i=rei_index(b);
    if (!i || b.units[i].action!=LOAD || !named(p,b.units[i].next,U_UNKNOWN) ||
        b.unknown || b.chance_count || finished(b)) return NO_REPLY;
    int worst=0;
    for (int k=0;k<2;++k) {
        Board next; copy_probe(next,b);
        next.units[i].next=p.standard[k?U_DRAGON:U_CHARGE];
        int best=NO_REPLY,partial=0;
        ReiMoves<4> response={p,next,out.trials,best,partial,0};
        legal(next,response,true,false);
        if (best && (partial || next.potions)) return NO_REPLY;
        worst=hi(worst,best);
    }
    return worst;
}
struct ReiBeforeDraw {
    const Input& p; const Board& b; DrawAudit& out; int best, skipped;
    __device__ __noinline__ void operator()(MoveCode m) {
        if (!best) return;
        if (out.trials>=REI_CAP) { skipped=1; return; }
        Board next; copy_probe(next,b); Events e={};
        step(p,next,m,e); ++out.trials;
        if (!acceptable(next,m,e)) return;
        int first=charge(next,e);
        if (first>=best) return;
        int risk=next.won?0:rei_pair(p,next,out);
        if (risk==NO_REPLY) { skipped=1; return; }
        best=lo(best,plus_harm(first,risk));
    }
};
__device__ __noinline__ DrawAudit rei_check(const Input& p,const Board& b) {
    DrawAudit out={};
    if (finished(b) || b.unknown || b.chance_count || b.invalid) return out;
    int i=rei_index(b);
    if (!i) return out;
    const Unit& u=b.units[i];
    if (u.action==FACE_LEFT || u.action==FACE_RIGHT) {
        ReiBeforeDraw prefix={p,b,out,NO_REPLY,0};
        legal(b,prefix,true,false);
        out.worst=prefix.best && (prefix.skipped || b.potions)?NO_REPLY:prefix.best;
    } else if (u.action==LOAD) out.worst=rei_pair(p,b,out);
    else return out;
    if (out.worst==NO_REPLY) { out.partial=1; out.worst=0; }
    else out.draws=2;
    return out;
}

__device__ __noinline__ DrawAudit hidden_draw(const Input& p,const Board& b) {
    if (b.lights<0) return rei_check(p,b);
    DrawAudit out={};
    if (!(b.unknown&256) || (b.unknown&~(64|256)) ||
        b.chance_count || finished(b) || b.invalid || b.free_flip_used) return out;
    int boss=0;
    for (int i=1;i<b.count;++i) if (b.units[i].kind==NOBUNAGA && b.units[i].action==LOAD &&
        (b.units[i].flags&CORRUPTED) && !b.units[i].count) boss=i;
    if (!boss) return out;
    const int types[8]={U_SHADOW_DASH,U_SWIRL,U_SPEAR,U_TETSUBO,U_TESSEN,U_CURSE,U_SUMMON,U_WAVE_LEFT};
    bool partial=false;
    for (int k=0;k<8;++k) {
        int type=types[k];
        if ((type==U_SUMMON && b.count-1>=3) || (type==U_WAVE_LEFT && corruption_active(b))) continue;
        Board fresh; copy_probe(fresh,b);
        fresh.unknown&=~256;
        fresh.units[boss].next=type==U_WAVE_LEFT ? wave_tile(p,b,b.units[boss]) : p.standard[type];
        int cost=after_draw(p,fresh,out.trials);
        if (cost>=NO_REPLY) { partial=true; continue; }
        ++out.draws;
        out.worst=hi(out.worst,cost);
    }
    out.partial=partial;
    return out;
}
__device__ __noinline__ int light_cutoff(const Input& p,const Plan& a,ExtraReport& x) {
    if (!(a.model_unknown&128) || !a.alive || !a.boundary || a.split || a.potion==DICE) return -1;
    Board b=p.board;
    potion(p,b,a.potion);
    for (int k=0;k<a.length;++k) {
        for (unsigned doses=a.before[k];doses;doses>>=5) potion(p,b,doses&15);
        if (b.invalid || b.chance_count || b.wave_landed) return -1;
        Events e={}; step(p,b,a.actions[k],e); ++x.checked;
    }
    if (!exposed(b)) return 0;
    return light_test(p,b,x.checked,x.layouts,false);
}
__device__ void flag_extra(const Request& req,Work& w,Output& o,Journal& h) {
    Plan& a=o.best; ExtraReport& x=o.extra;
    if (req.fast || !a.length || !w.firsts || a.potion==DICE) return;
    const Input& p=req.data; const Board& b=p.board;
    bool kowa=false; int ready=0, elites=0, incoming=0;
    for (int i=1;i<b.count;++i) {
        const Unit& u=b.units[i];
        if (!on_board(u) || friendly_object(u)) continue;
        if (u.kind==KOWA && (holds(p,u,U_SMOKE) ||
           (u.action==LOAD && named(p,u.next,U_SMOKE)))) kowa=true;
        if ((u.flags&ELITE_MASK) || u.kind==PROGENY) {
            ++elites;
            ready+=!!(u.action==FIRE || u.count || u.kind==PROGENY ||
                       (u.action==LOAD && (u.flags&(QUICK|DOUBLE_ELITE))));
        }
        incoming+=u.action==FIRE;
    }
    x.elite=elites;
    bool damaged=a.hits || protected_cost(a)>=HEALTH_UNIT;
    bool exposed=a.urgent && !a.complete && !a.boundary;
    bool late=!a.complete && !a.boundary && (!makes_progress(a) || a.first_progress+1>=a.turns);
    x.exposed=exposed;
    x.delayed=late;
    if (!damaged && !protected_shields(a) && (a.clear || a.complete)) return;
    if (damaged) x.flags|=X_LOSS;
    if (protected_shields(a)) x.flags|=X_SHIELD;
    if (exposed && (late || a.first_progress>req.depth/2 || w.repeat)) x.flags|=X_EDGE;
    if (w.repeat && !a.boundary && !a.complete) x.flags|=X_REPEAT;
    if (elites && (damaged || a.shield_breaks || (ready && (exposed || late)) ||
                    (ready>=2 && incoming>0 && !a.boundary))) x.flags|=X_ELITES;
    if (kowa && !a.complete) x.flags|=X_KOWA;
    if (b.lights>=0 && (a.model_unknown&128)) {
        int risk=light_cutoff(p,a,x);
        if (risk<0) {
            x.flags|=X_LIGHT;
            a.reply_partial|=2;
            ++x.light_partial;
        } else if (risk>0) {
            x.flags|=X_LIGHT;
            a.light_cost=risk;
            x.cutoff=(risk/HEALTH_UNIT)&1023;
            x.reply_shield=risk&255;
        }
    }
    if (req.seq>=0 && h.deadline>0 && !a.complete && !a.boundary &&
        (!makes_progress(a) || a.first_progress>w.due)) x.flags|=X_DRIFT;
    if (exposed && (late || kowa || ready)) {
        x.cutoff=cutoff_reply(p,a,x);
        if (x.cutoff) x.flags|=X_REPLY;
    }
    if (!x.flags) return;
    if (req.seq>=0 && h.deadline==0 && ((w.repeat && !a.boundary) ||
                   (late && exposed) || kowa_cover(p,b)))
        h.deadline=req.turn+req.depth;
    x.next_due=w.due;
    // Each free turn may need a second action slot.
    x.target=DEPTH;
    w.confirmed.length=w.trial.length=0;
}
// Retain only continuations that would issue the same first command. Do
// not carry their scores. Each suffix competes afresh on the next board.
__device__ void remember_siblings(const Output& o,Journal& h) {
    const Plan& a=o.best;
    h.n_alternatives=0;
    if (!h.previous.length || !a.length || a.potion==DICE || (!a.potion && a.split==1)) return;
    for (int i=0;i<o.count && h.n_alternatives<3;++i) {
        const Plan& v=o.plans[i];
        if (!v.alive || v.potion!=a.potion || v.length<=(!a.potion) || v.split ||
            v.model_unknown || v.before[0] || v.hits>a.hits || v.revived>a.revived) continue;
        if (!a.potion && !same_move(v.actions[0],a.actions[0])) continue;
        int k=!a.potion;
        if (a.length>k && same_move(v.actions[k],a.actions[k]) && a.before[k]==v.before[k]) continue;
        bool distinct=true;
        for (int j=0;j<h.n_alternatives;++j) {
            const Plan& other=h.alternatives[j];
            if (same_move(v.actions[k],other.actions[k]) && v.before[k]==other.before[k]) distinct=false;
        }
        if (distinct) h.alternatives[h.n_alternatives++]=v;
    }
}
extern "C" __global__ void extra_probe(const Request* q,Work* w,Output* o,Journal* h) {
    if (!threadIdx.x && !blockIdx.x) {
        flag_extra(*q,*w,*o,*h);
        o->extra.first_budget=o->budget;
        o->extra.first_attempts=o->attempts;
        if (!q->fast && w->firsts) o->budget=o->extra.flags?LIMIT:ROUTES;
        if (q->seq>=0) remember_siblings(*o,*h);
    }
}
// A rolling horizon must not buy another 24 turns by solving again. When
// the remaining allowance runs short, look for timely progress in the full
// candidate pool. End deliberate stalling at the limit. If nothing can hit
// now, use the earliest feasible setup. Never force a fatal or unverified
// move just to meet the clock. Real observation boundaries still replan.
__device__ void respect_window(Output& o) {
    HybridReport& h=o.hybrid;
    const Plan& old=o.best;
    if (h.idle<DEPTH-MAIN_LIMIT || !old.alive || !old.length || old.potion==DICE) return;
    int due=hi(1,h.remaining);
    if (makes_progress(old) && old.first_progress<=due) return;
    bool hard=h.idle>=DEPTH-1;
    int index=-1,soon=makes_progress(old)?old.first_progress:DEPTH+2;
    for (int i=0;i<o.count;++i) {
        const Plan& a=o.plans[i];
        if (!a.length || !a.alive || a.revived>old.revived || !makes_progress(a) ||
            a.reply_partial || a.split || a.response || a.light_cost || a.first_progress<=0 ||
            a.first_progress>a.turns || (a.model_unknown&~(old.model_unknown|64)) ||
            (!a.complete && !a.boundary && a.horizon<old.horizon)) continue;
        if (solved_unhurt(old) && !solved_unhurt(a)) continue;
        if (a.revived>old.revived || a.hits>old.hits || a.lost>old.lost ||
            protected_cost(a)>protected_cost(old) || a.shield_breaks>old.shield_breaks ||
            (old.boundary && !a.boundary && !a.complete) ||
            (old.split && !a.complete && !a.boundary)) continue;
        if (!hard && a.first_progress>due) continue;
        if (hard && (a.first_progress>soon || (index<0 && a.first_progress>=soon))) continue;
        if (index<0 || (hard && a.first_progress<soon) || compare_plan(a,o.plans[index],true)>0) {
            index=i; soon=a.first_progress;
        }
    }
    if (index>=0) {
        o.runner=o.best; o.best=o.plans[index];
        h.stalled_guard=hard?3:2;
    } else if (hard) h.stalled_guard=4;
}
extern "C" __global__ void v8_end(const Request* req,const Openings* pools,Output* o,Journal* history) {
    if (blockIdx.x || threadIdx.x) return;
    respect_window(*o);
    prefer_plain_turn(req->data,pools,o->best);
    if (o->best.uses && o->best.potion!=DICE) rescue_sans_item(req->data,pools,*o);
    o->attempts+=o->dice_checked;
    o->dice_trials=o->dice_checked;
    o->staged=1;
    if (req->seq>=0) {
        const Plan& p=o->best;
        if (p.length && p.alive && makes_progress(p)) history->previous=p;
        else history->previous.length=0;
        history->potion_count=p.potion && p.potion<DICE ? (req->held_count>>((p.potion-1)*4))&15 : 0;
    }
}

// F9 rescue. This is a second search of the current snapshot, not a vote for
// a particular rollout. The graph and both frontier buffers are reused every turn.
// A thread expanding an edge can never publish an untested command prefix.
enum RiskCause {
    R_LOSS=1, R_SHIELD=2, R_LETHAL=4, R_CUTOFF=8, R_NOW=16,
    R_USE=32, R_LOW=64, R_KNOWN=128, R_IWAO=256
};
// The main 5000-route evaluator keeps the Spear forecast. While a corrupted
// wave is crossing, check a second continuation after the first hidden draw.
// An announced next tile (including Dash) is never substituted.
__device__ bool iwao_crossing(const Input& p,const Plan& a) {
    const Board& b=p.board;
    if (b.count!=2 || b.units[1].kind!=IWAO || !(b.units[1].flags&CORRUPTED)) return false;
    const Unit& u=b.units[1];
    if (a.model_unknown!=256 || !a.alive || a.complete || a.boundary || a.uses ||
        a.revived || a.lost || a.hits || a.shield_breaks || p.free_flip || b.special!=SWAP) return false;
    if (u.action==LOAD || a.split || a.potion || b.unknown || b.chance_count) return false;
    return (u.action==FIRE && (holds(p,u,U_WAVE_LEFT) || holds(p,u,U_WAVE_RIGHT))) ||
           (!u.count && b.hazard_count && b.hazards[0].heals_boss && (u.action==LEFT || u.action==RIGHT ||
                                         u.action==FACE_LEFT || u.action==FACE_RIGHT));
}
// Witness only: failure to find a clean movement response is not proof of a hit.
// The visible prefix is shared. Only the suffix, after the draw, is replanned.
__device__ __noinline__ bool iwao_response(const Input& p,const Board& at_draw,int& tried) {
    const Unit& u=at_draw.units[1];
    if (at_draw.count!=2 || u.kind!=IWAO || u.count || u.action!=LOAD ||
        !named(p,u.next,U_SPEAR) || at_draw.unknown!=256) return false;
    // Skip every suffix of a prefix rejected at depth t.
    for (int code=0,next=0;code<256;code=next) {
        Board b=at_draw; b.units[1].next=p.standard[U_DASH];
        for (int t=0;t<4;++t) {
            next=code+(1<<(6-2*t));
            int cmd=(code>>(6-2*t))&3;
            const Unit& h=b.units[0];
            if ((cmd && (h.ice || h.stun)) || (cmd==LEFT && !can_step(b,-1)) ||
                (cmd==RIGHT && !can_step(b,1))) break;
            bool volley=b.units[1].action==FIRE && holds(p,b.units[1],U_DASH) &&
                        holds(p,b.units[1],U_SPEAR);
            Events e={}; step(p,b,{cmd,-1,-1,-1},e); ++tried;
            if (e.lost || e.hits || e.shield_breaks || e.revived || b.invalid || b.chance_count ||
                (b.unknown&~256) || b.units[0].hp<=0) break;
            if (b.won || (volley && b.count==2 && !b.units[1].count)) return true;
            if (finished(b) || b.count!=2) break;
        }
    }
    return false;
}
__device__ int rescue_reason(const Input& p,const Plan& base,RiskReport& rr) {
    int mask=0;
    if (base.hits || base.lost || base.first_hits || base.first_lost) mask|=R_LOSS;
    if (base.shield_breaks || base.first_shield_breaks) mask|=R_SHIELD;
    if (!base.alive || base.revived) mask|=R_LETHAL;
    if (base.urgent) mask|=R_CUTOFF;
    if (base.potion && base.potion<DICE && !base.trade) mask|=R_USE;
    if (!base.clear && p.board.units[0].hp<=2) mask|=R_LOW;
    // A shown queued shot can still threaten the hero when a later random
    // draw is unknown. Do not suppress the earlier, visible part of the volley.
    if (base.model_unknown&4) for (int i=1;i<p.board.count;++i) {
        const Unit& u=p.board.units[i];
        if (u.kind==STATUE && !u.ice &&
            (u.count || (u.action==LOAD && u.next>=0 && p.defs[u.next].kind!=UNKNOWN))) mask|=R_KNOWN;
    }
    if (exposed(p.board)) {
        Board stay=p.board; Events ev={};
        step(p,stay,{WAIT,-1,-1,-1},ev);
        rr.wait_lost=ev.lost; rr.wait_shields=ev.shield_breaks;
        if (ev.hits || ev.lost || ev.shield_breaks || ev.revived || stay.units[0].hp<=0) mask|=R_NOW;
    }
    return mask;
}
// Only promote comparable results. The main pipeline alone handles groups of
// different stochastic outcomes. Rescue never calls a lucky sampled draw safe.
__device__ bool rescue_better(const Plan& a,const Plan& b,int repeat) {
    if (!a.length) return false;
    if (!b.length) return true;
    if (solved_unhurt(a)!=solved_unhurt(b)) return solved_unhurt(a);
    int robust=compare_replies(a,b);
    if (robust) return robust>0;
    if (a.alive!=b.alive) return a.alive>b.alive;
    if (!a.alive && a.turns!=b.turns) return a.turns>b.turns;
    if (a.revived!=b.revived) return a.revived<b.revived;
    int chance=compare_chance(a,b);
    if (chance) return chance>0;
    if (a.hits!=b.hits) return a.hits<b.hits;
    if (a.lost!=b.lost) return a.lost<b.lost;
    if (a.shield_breaks!=b.shield_breaks) return a.shield_breaks<b.shield_breaks;
    return compare_plan(a,b,repeat)>0;
}
__device__ bool rescue_comparable(const Plan& v,const Plan& base) {
    if (!v.length || v.span>1) return false;
    if ((v.model_unknown & (2|4|8|16|128|256)) & ~base.model_unknown) return false;
    if (v.alive && !v.complete && !v.boundary) {
        if (v.turns<base.horizon || (!makes_progress(v) && makes_progress(base))) return false;
        if (base.complete && (v.urgent || !makes_progress(v))) return false;
    }
    if (base.complete && !v.complete && v.boundary && !v.clear && v.model_unknown!=512) return false;
    return true;
}
__device__ void rescue_adopt(Output& out,const Plan& candidate) {
    if (!rescue_comparable(candidate,out.best) || !rescue_better(candidate,out.best,out.repeated)) return;
    out.runner=out.best;
    out.best=candidate;
    out.risk.improved=1;
}
// Omit all doses (-2), the held opener (-1), or one scheduled dose. Never
// reuse an unavailable item, a pickup that vanished, or a lucky random draw.
__device__ __noinline__ int replay_with_omission(const Input& p,const Openings* pools,Output& o,int omit) {
    const Plan& old=o.best;
    if (o.extra.draw_roots || (o.extra.flags&X_LIGHT)) return -2;
    int opening=omit>=0 ? old.potion : 0;
    unsigned promoted=0;
    if (omit==-1 && old.before[0]) {
        opening=old.before[0]&15;
        if (!can_change_board(p,opening)) return -1;
        promoted=1;
    }
    int root=-1;
    for (int i=0;i<pools[opening].count;++i)
        if (same_move(pools[opening].items[i].first,old.actions[0])) { root=opening*MAX_FIRST+i; break; }
    if (root<0) {
        if (!opening || omit==-2 || !(old.before[0]>>(5*promoted))) return -1;
        // A consecutive CoolUp can unlock the requested action. Its
        // legality is checked below after applying the remaining doses.
        root=opening*MAX_FIRST;
    }
    Board b=p.board; Plan r={};
    r.root=root; r.potion=opening; r.alive=1; r.first_progress=old.horizon+1;
    potion(p,b,opening);
    r.potion_healing=b.units[0].hp-p.board.units[0].hp;
    for (int k=0;k<old.length;++k) {
        unsigned doses=old.before[k];
        for (int j=0;omit!=-2 && doses;++j,doses>>=5) {
            if ((!k && !j && promoted) || omit==k+j*ACTIONS) continue;
            if (!take_item(p,b,r,doses&15)) return -1;
        }
        MoveCode m=old.actions[k];
        FindMove v={m,false};
        legal(b,v,k ? !p.free_flip || old.actions[k-1].kind!=FLIP || kick_in_reach(p,b) : can_open_flip(p,b));
        if (!v.found) return -1;
        Events e={}; step(p,b,m,e); ++o.risk.replayed;
        if (!acceptable(b,m,e)) return -1;
        if (b.chance_count) return -2;
        record_move(r,b,m,e,old.horizon,true);
        if (finished(b)) break;
    }
    close_plan(r,b,old.horizon);
    if (!r.length) return -3;
    if (!rescue_comparable(r,old)) return -4;
    rescue_adopt(o,r);
    return 1;
}
__device__ __noinline__ void rescue_sans_item(const Input& p,const Openings* pools,Output& o) {
    if (!o.best.uses || o.best.potion==DICE || !o.best.length) return;
    // When the whole route needs one item it can still waste a second one.
    // Verify the committed opening first. Revalidate later uses on the new line.
    if (!o.best.split && o.best.uses>1) {
        if (o.best.potion) replay_with_omission(p,pools,o,-1);
        for (int i=0;i<o.best.length && o.best.uses>1;++i)
            for (int j=5;j>=0 && o.best.uses>1;--j)
                if (o.best.before[i]>>(5*j)) replay_with_omission(p,pools,o,i+j*ACTIONS);
    }
    o.risk.paired=replay_with_omission(p,pools,o,-2);
}
__device__ void reset_frontier(RiskWork& s) {
    s.eligible=s.rejected=s.cut=s.undecided=s.chance=s.policy=s.high_time=0;
    s.low_time=DEPTH+1; s.materialized=s.gaps=0;
}
// Count the legal moves AFTER both doses. In particular CoolUp can make
// a tile legal that did not have an entry in the original arm.
struct PairMove {
    int at, n;
    MoveCode& move;
    __device__ void operator()(MoveCode m) { if (n++==at) move=m; }
};
__device__ __noinline__ int pair_moves(const Input& p,int arm,int extra,int at,MoveCode& move) {
    if (arm<=0 || arm>=DICE || !(extra&15) || (extra&15)>=DICE || !p.board.stock[arm] ||
        (!p.board.drop_count && (!p.board.stock[extra&15] ||
         (extra>=32 && !p.board.stock[(extra>>5)&15]))) ||
        !can_change_board(p,arm)) return 0;
    Board b=p.board;
    potion(p,b,arm);
    Plan plan={}; plan.potion=arm;
    if (!take_sequence(p,b,plan,extra)) return 0;
    PairMove v={at,0,move};
    legal(b,v,can_open_flip(p,b));
    return v.n;
}
// All ordered pairs and triples. Big Pockets adds up to three slots.
// For larger holdings, cover each subset and each of its possible first
// commitments. The rest is a canonical schedule, rechecked after each use.
// D6 has an observation boundary and cannot participate in a fixed schedule.
__device__ unsigned inventory_prefix(const Board& b,int k) {
    if (k<TRIPLES) {
        int arm=(k/DICE)%DICE,second=k%DICE,third=k/(DICE*DICE);
        if (!arm || !second || (b.bag_count<2+!!third && !b.drop_count)) return 0;
        return arm+(second<<5)+(third<<10);
    }
    if (b.bag_count<4) return 0;
    int first=(k-TRIPLES)/BIG_SETS,mask=k%BIG_SETS;
    if (!(mask&(1<<first)) || __popc(mask)<4) return 0;
    int n=0,slots[6];
    for (int type=1;type<DICE && n<6;++type)
        for (int c=0;c<b.stock[type] && n<6;++c) slots[n++]=type;
    if (mask>=(1<<n)) return 0;
    unsigned result=slots[first]; int shift=5;
    for (int j=0;j<n;++j) if (mask&(1<<j)) {
        if (j && slots[j]==slots[j-1] && (!(mask&(1<<(j-1))) || j==first)) return 0;
        if (j!=first) { result|=(unsigned)slots[j]<<shift; shift+=5; }
    }
    return result;
}
extern "C" __global__ void risk_begin(const Request* q,const Openings* pools,Work* w,Output* o) {
    int i=threadIdx.x;
    RiskWork& s=w->rescue;
    if (!i) {
        s.n=0; s.width=0; s.total=0;
        const Plan& a=o->best;
        RiskReport& r=o->risk;
        r.initial_alive=a.alive; r.initial_hits=a.hits; r.initial_lost=a.lost;
        r.initial_shields=a.shield_breaks; r.initial_revived=a.revived;
        r.initial_first_lost=a.first_lost; r.initial_first_shields=a.first_shield_breaks;
        r.initial_uses=a.uses;
        if (!q->fast && a.length && w->firsts>0) {
            r.cause=rescue_reason(q->data,a,r);
            if (!r.cause && !w->repeat && iwao_crossing(q->data,a)) r.cause=R_IWAO;
            {
                s.base=a;
                bool severe=r.cause&(R_LOSS|R_SHIELD|R_LETHAL|R_CUTOFF|R_LOW|R_KNOWN|R_IWAO);
                r.width=s.width=severe?BASE_WIDTH:(o->hybrid.tier>=2?1024:512);
                s.target=severe?MAIN_LIMIT:r.cause?hi(q->depth,o->compared_depth):8;
                s.n=s.total=r.roots=w->firsts;
            }
        }
        reset_frontier(s);
    }
    __syncthreads();
    for (int k=i;k<OPEN_SETS;k+=blockDim.x) {
        MoveCode move;
        unsigned doses=inventory_prefix(q->data.board,k);
        s.opening_masks[k]=doses;
        s.opening_ends[k]=s.n && doses && !o->extra.draw_roots && q->data.board.lights<0 ?
            pair_moves(q->data,doses&15,doses>>5,-1,move) : 0;
    }
    __syncthreads();
    if (!i) {
        s.paired=0;
        for (int k=0;k<OPEN_SETS;++k) s.opening_ends[k]=s.paired+=s.opening_ends[k];
        s.roots=s.total+=s.paired;
        s.n=lo(RESCUE_EDGES,s.total);
    }
    for (int j=i;j<s.width;j+=blockDim.x) s.picks[j]=0;
    for (int j=i;j<2*s.width;j+=blockDim.x) s.heads[j]=0;
}
// Enumerate every eligible held or collected type at each later action.
// Count and selection use the same order and the same availability test.
struct RiskMoves {
    int wanted, count, extra, selected;
    MoveCode move;
    __device__ void operator()(MoveCode m) {
        if (count++==wanted) { move=m; selected=extra; }
    }
};
// Away from the root retain a canonical order per subset. Full permutations
// are reconsidered on the next observed request. Do not count a projected
// drop twice, and never roll D6 without seeing its result.
__device__ __noinline__ void joint_responses(const Input& p,const Board& b,const Plan& plan,RiskMoves& v,bool flip) {
    int n=0,slot[6];
    for (int i=1;i<DICE && n<6;++i)
        for (int j=0;j<b.stock[i] && n<6;++j) slot[n++]=i;
    for (int mask=3;mask<(1<<n);++mask) {
        if (__popc(mask)<2) continue;
        int doses=0,shift=0;
        for (int i=0;i<n;++i) if (mask&(1<<i)) {
            if (i && slot[i]==slot[i-1] && !(mask&(1<<(i-1)))) { doses=0; break; }
            doses|=slot[i]<<shift; shift+=5;
        }
        if (!doses) continue;
        Board after=b; Plan route=plan;
        if (!take_sequence(p,after,route,doses)) continue;
        v.extra=doses; legal(after,v,flip);
        if (v.wanted>=0 && v.count>v.wanted) return;
    }
}
__device__ void rescue_options(const Input& p,const Board& b,const Plan& plan,RiskMoves& v) {
    bool flip=!p.free_flip || !plan.length || plan.actions[plan.length-1].kind!=FLIP || kick_in_reach(p,b);
    legal(b,v,flip);
    if (!b.bag_count || (v.wanted>=0 && v.count>v.wanted)) return;
    int mask=b.potions & ((1<<DICE)-1);
    for (int j=1;j<DICE;++j) if ((mask&(1<<j)) && may_use(p,b,plan,j)) {
        Board after=b; potion(p,after,j); v.extra=j;
        legal(after,v,flip);
        if (v.wanted>=0 && v.count>v.wanted) return;
    }
    if (b.bag_count>1 && (exposed(b) || b.units[0].hp<=2) && plan.length)
        joint_responses(p,b,plan,v,flip);
}
__device__ void rescue_load(const Input& p,const Work& w,int level,const RiskEdge& job,Board& b,Plan& r) {
    if (!level) {
        b=p.board; r={};
        r.root=job.parent; r.potion=r.root/MAX_FIRST; r.first_progress=w.rescue.target+1; r.alive=1;
        potion(p,b,r.potion);
        r.potion_healing=b.units[0].hp-p.board.units[0].hp;
        if (job.extra && !take_sequence(p,b,r,job.extra)) b.invalid=1;
    } else {
        const Lane& source=w.lanes[(level-1)&1][job.parent];
        b=source.board; r=source.plan;
        if (job.extra && !take_sequence(p,b,r,job.extra)) b.invalid=1;
    }
}
__device__ unsigned risk_mix(unsigned h,unsigned v) {
    return (h^v)*16777619u;
}
// Position bucketing only bounds the beam. We never use a hash as evidence
// that a line is safe. The selected edge is replayed before it can advance.
__device__ unsigned risk_bucket(const Board& b,const Plan& r) {
    unsigned h=2166136261u;
    for (int i=0;i<b.count;++i) {
        const Unit& u=b.units[i];
        h=risk_mix(h,(unsigned)(u.kind*32+u.cell));
        h=risk_mix(h,(unsigned)(u.action*64+u.hp*2+u.facing));
        h=risk_mix(h,(unsigned)(u.shield+2*u.curse+4*u.ice+64*u.poison+512*u.burn+4096*u.stun));
        h=risk_mix(h,(unsigned)(u.next*128+u.last)); h=risk_mix(h,(unsigned)u.flags);
        h=risk_mix(h,(unsigned)(u.pattern+32*u.ai_count+256*u.ai_wait+2048*u.blind));
        for (int k=0;k<u.count;++k) h=risk_mix(h,u.queue[k].id+128u*u.queue[k].value);
    }
    unsigned mask=0;
    for (int k=0;k<b.queued;++k) mask|=1u<<b.queue[k];
    h=risk_mix(h,mask+1024u*b.swap_charge+16384u*b.free_flip_used);
    for (int j=0;j<b.tiles_count;++j) h=risk_mix(h,b.tiles[j].charge+64u*b.tiles[j].shot.value);
    h=risk_mix(h,(unsigned)(b.potions+1024*b.picked_mask+1048576*b.uncertain_loot));
    unsigned counts=0;
    for (int j=1;j<=DICE;++j) counts|=((unsigned)b.stock[j]&15u)<<(4*(j-1));
    h=risk_mix(h,counts);
    h=risk_mix(h,(unsigned)(b.wave+8192*r.turns));
    h=risk_mix(h,(unsigned)(b.trap_count+32*b.hazard_count+1024*b.lights));
    h^=h>>16; h*=0x7feb352du; h^=h>>15;
    return h;
}
// This only ranks partial states inside one frontier bucket. Full choices are
// compared after playing through both enemy responses and status effects.
__device__ int exposure_cost(const Input& input,const Board& b) {
    int cost=0;
    for (int i=1;i<b.count;++i) {
        const Unit& u=b.units[i];
        if (!on_board(u) || u.ice>1 || u.stun || friendly_object(u)) continue;
        if (u.kind==PROGENY) {
            cost+=u.action==FIRE ? 92 : u.count ? 51 : 24;
            continue;
        }
        if (!(u.flags&ELITE_MASK) && u.kind!=KOWA) continue;
        bool armed=u.count && threatening(input,b,i,0);
        if (armed && u.action==FIRE) cost+=55;
        if (armed && (u.flags&DOUBLE_ELITE)) cost+=34;
        if (armed && (u.flags&QUICK)) cost+=21;
        if ((u.flags&HEAVY_ELITE) && mag(u.cell-b.units[0].cell)==1) cost+=14;
        if ((u.flags&REACTIVE) && u.shield) cost+=9;
    }
    return cost;
}
__device__ unsigned long long risk_priority(const Input& input,const Board& b,const Plan& p,int id,int scout) {
    // Lexicographic, monotone prefix costs before the heuristic. The low bits
    // give a deterministic winner across GPU scheduling orders.
    int merit=position(b)+p.score+24*b.units[0].hp-45*(!!(p.model_unknown&~65));
    if (scout) {
        int emphasis=1+(scout%3);
        merit-=exposure_cost(input,b)*emphasis;
        // Keep a route to a firing square or a swap behind cover. Do not
        // count a miss, a queued attack or a newly ready tile as a real hit.
        merit+=((b.swap_charge>=b.swap_cooldown)*13+8*(can_step(b,-1)+can_step(b,1)))*emphasis;
        if (makes_progress(p)) merit+=100+lo(130,p.progress/8);
        if (kowa_cover(input,b)) merit-=174;
    }
    unsigned long long v=1;
    v=(v<<3)+(7-lo(7,p.revived));
    v=(v<<6)+(63-lo(63,p.hits));
    v=(v<<8)+(255-lo(255,p.lost));
    v=(v<<4)+(15-lo(15,p.shield_breaks));
    v=(v<<6)+(63-lo(63,p.uses-p.trade));
    v=(v<<18)+lo(262143,hi(0,131072+merit));
    return (v<<16)+(65535-id);
}
__device__ int rescue_parent(const RiskWork& s,int idx) {
    int left=0,right=s.width;
    while (left<right) {
        int m=(left+right)>>1;
        if (s.ends[m]<=idx) left=m+1; else right=m;
    }
    return left;
}
__device__ bool scout_better(const Plan& a,const Plan& b,int due) {
    if (!a.length) return false;
    if (!b.length) return true;
    if (solved_unhurt(a)!=solved_unhurt(b)) return solved_unhurt(a);
    int robust=compare_replies(a,b);
    if (robust) return robust>0;
    if (a.alive!=b.alive) return a.alive>b.alive;
    if (!a.alive && a.turns!=b.turns) return a.turns>b.turns;
    if (a.revived!=b.revived) return a.revived<b.revived;
    int chance=compare_chance(a,b);
    if (chance) return chance>0;
    if (a.hits!=b.hits) return a.hits<b.hits;
    if (a.lost!=b.lost) return a.lost<b.lost;
    if (a.shield_breaks!=b.shield_breaks) return a.shield_breaks<b.shield_breaks;
    if (a.uses-a.trade!=b.uses-b.trade) return a.uses-a.trade<b.uses-b.trade;
    if (a.complete!=b.complete) return a.complete>b.complete;
    if (a.complete && a.turns!=b.turns) return a.turns<b.turns;
    if (a.first_lost!=b.first_lost) return a.first_lost<b.first_lost;
    if (a.first_shield_breaks!=b.first_shield_breaks) return a.first_shield_breaks<b.first_shield_breaks;
    if ((a.first_progress<=due)!=(b.first_progress<=due)) return a.first_progress<=due;
    if (a.urgent!=b.urgent) return a.urgent<b.urgent;
    if (a.first_progress!=b.first_progress) return a.first_progress<b.first_progress;
    return compare_plan(a,b,false)>0;
}
__device__ bool scout_valid(const Input& p,const Board& b,const Plan& a,const Plan& base,int flags) {
    if (!a.alive || !a.length || a.split || (a.model_unknown&(2|4|8|16|256))) return false;
    if (a.model_unknown&128) {
        if (!a.boundary || !b.lights_guessed || !makes_progress(a)) return false;
    }
    if ((a.model_unknown&1) && !a.boundary) return false;
    if (a.clear || a.complete) return true;
    if (!makes_progress(a) && !a.boundary) return false;
    if (!a.boundary && (a.turns<base.horizon || a.first_progress+3>a.turns)) return false;
    if ((flags & X_KOWA) && kowa_cover(p,b)) return false;
    return true;
}
__device__ bool should_replace(const Work& w,const ExtraReport& x,const Plan& a,const Plan& b);
extern "C" __global__ void risk_expand(const Request* q,const Openings* pools,Work* w,Output* o,int level) {
    RiskWork& s=w->rescue;
    int lane=blockIdx.x*blockDim.x+threadIdx.x;
    int lanes=w->scout?RESCUE_WIDTH:BASE_WIDTH;
    if (lane>=s.n || lane>=lanes) return;
    const Input& p=q->data;
    Plan& winner=w->rows[lane]; winner.length=0;
    int completed=0,unknown=0,eligible=0,cuts=0,skips=0,random=0,policy=0;
    int low=DEPTH+1,high=0,short_n=0,mid_n=0,long_n=0;
    for (int id=lane;id<s.n;id+=lanes) {
        RiskEdge job={};
        s.slot_ref[id]=-1;
        if (!level) {
            if (id<w->firsts) {
                job.parent=w->jobs[id];
                job.move=pools[job.parent/MAX_FIRST].items[job.parent%MAX_FIRST].first;
            } else {
                int off=id-w->firsts,k=DICE,end=OPEN_SETS;
                while (k<end) {
                    int mid=(k+end)>>1;
                    if (s.opening_ends[mid]<=off) k=mid+1; else end=mid;
                }
                if (k==OPEN_SETS) { ++skips; continue; }
                int arm=s.opening_masks[k]&15;
                job.parent=arm*MAX_FIRST;
                job.extra=s.opening_masks[k]>>5;
                int pick=off-s.opening_ends[k-1];
                if (pair_moves(p,arm,job.extra,pick,job.move)<=pick) { ++skips; continue; }
            }
        } else {
            // Stratified thinning over all surviving parents if a layer is too large.
            int idx=(int)(((long long)id*s.total+(s.total-s.n)/2)/s.n);
            if (w->scout>1 && s.total>s.n)
                idx=(idx+(int)(policy_seed(w->scout,level)%(unsigned)s.total))%s.total;
            int j=rescue_parent(s,idx);
            if (j>=s.width) { ++skips; continue; }
            job.parent=j;
            const Lane& parent=w->lanes[(level-1)&1][j];
            RiskMoves v={idx-(j?s.ends[j-1]:0),0,0,-1,{}};
            rescue_options(p,parent.board,parent.plan,v);
            if (v.selected<0) { ++skips; continue; }
            job.move=v.move; job.extra=v.selected;
        }
        Board b; Plan r;
        rescue_load(p,*w,level,job,b,r);
        if (b.invalid) { ++skips; continue; }
        Events ev={}; step(p,b,job.move,ev);
        int paid=r.turns+!unpaid(b,job.move);
        if (!w->scout) {
            if (paid<=4) ++short_n; else if (paid<=8) ++mid_n; else ++long_n;
        }
        if (!acceptable(b,job.move,ev)) { ++skips; continue; }
        high=hi(high,paid); low=lo(low,paid);
        if (b.chance_count && b.chance_span>1) { ++random; continue; }
        if (!w->scout && (o->risk.cause&R_IWAO)) {
            if (r.uses || b.consumptions || ev.lost || ev.hits || ev.shield_breaks || ev.revived) { ++policy; continue; }
            if (!(r.model_unknown&256) && (b.unknown&256)) {
                int tried=0;
                bool escape=iwao_response(p,b,tried);
                atomicAdd(&o->risk.replayed,tried);
                if (!escape) { ++unknown; continue; }
            }
        }
        record_move(r,b,job.move,ev,s.target,true);
        if (r.model_unknown&(2|4|8|16|128|256)) atomicAdd(&s.gaps,1);
        // The published prefix ends at the main pass action limit. A
        // surviving incumbent may only lose to a proven safe tail.
        if (!w->scout && r.length==2*MAIN_LIMIT && !r.turns && !r.uses &&
            (!o->best.alive || o->best.revived || o->best.hits || o->best.lost) &&
            !finished(b) && unhurt(r) && !r.shield_breaks && !r.model_unknown &&
            !r.split && makes_progress(r) && kick_in_reach(p,b) && kicks_finish(p,b)) {
            close_plan(r,b,0);
            r.model_unknown=512; r.boundary=1;
            ++policy;
            if (!winner.length || rescue_better(r,winner,w->repeat)) winner=r;
            continue;
        }
        if (finished(b) || r.turns>=s.target) {
            close_plan(r,b,s.target);
            if (o->extra.draw_roots) attach_draw(*w,r);
            if (w->scout ? !scout_valid(p,b,r,s.base,o->extra.flags) : !rescue_comparable(r,s.base)) continue;
            if (w->scout && b.lights_guessed && exposed(b)) {
                int checked=0, layouts=0;
                // A one-HP reply may be the only improvement over a two-HP
                // reply. Reject early on the first loss only with a zero bound.
                int cost=light_test(p,b,checked,layouts,!protected_cost(s.base));
                atomicAdd(&o->extra.checked,checked);
                atomicAdd(&o->extra.light_audited,layouts);
                if (cost<0) { atomicAdd(&o->extra.light_partial,1); continue; }
                r.light_cost=cost;
                if (cost && protected_cost(r)>protected_cost(s.base) && !(o->extra.flags&X_REPLY)) {
                    atomicAdd(&o->extra.pruned_lights,1); continue;
                }
            }
            ++completed;
            if (w->scout && !should_replace(*w,o->extra,r,s.base)) continue;
            if (!winner.length || (w->scout ? scout_better(r,winner,w->due) : rescue_better(r,winner,w->repeat))) winner=r;
            continue;
        }
        if (r.length>=ACTIONS) { ++policy; continue; }
        // One additional pass has a zero-injury constraint. Its discarded
        // prefixes stay eligible in the ordinary fallback and all other passes.
        if (w->scout==33 && !unhurt(r)) {
            ++policy; atomicAdd(&o->extra.safety_cuts,1); continue;
        }
        // HP lost to date cannot be healed out of the objective.
        if (!w->scout) {
            // A cost bound is a proof only against a finished clean line.
            // A tentative cut-off cannot preclude spending a shield to live.
            if (s.base.alive && s.base.complete && !s.base.reply_partial &&
                !s.base.model_unknown && !s.base.split && plan_cost(r)>protected_cost(s.base)) { ++cuts; continue; }
            if (s.base.alive && !s.base.complete && !s.base.urgent && !s.base.split &&
                !s.base.reply_partial && !s.base.model_unknown && r.turns>4 && !unhurt(r) &&
                plan_cost(r)>protected_cost(s.base)) { ++policy; continue; }
        } else {
            if (s.base.alive && harm(false,r.revived,0,0)>protected_cost(s.base) && !(o->extra.flags&X_REPLY)) { ++policy; continue; }
            if (w->confirmed.length && !w->confirmed.split && (!unhurt(r) || solved_unhurt(w->confirmed)) &&
                plan_cost(r)>protected_cost(w->confirmed)) { ++policy; continue; }
            // Work through the response even if the old line was still
            // "safe" because its only attack landed right at the cutoff.
            if (w->scout!=33 && w->scout%2==1 && !makes_progress(r) && r.turns>=hi(4,w->due)) { ++policy; continue; }
            if (w->scout%2==0 && !makes_progress(r) && r.turns>=s.target-1) { ++policy; continue; }
        }
        if ((r.model_unknown & (2|4|8|16|128|256)) & ~s.base.model_unknown) { ++unknown; continue; }
        unsigned bucket=risk_bucket(b,r);
        if (w->scout>1) {
            bucket^=policy_seed(level,w->scout);
            bucket=(bucket^(bucket>>16))*0x7feb352du;
            bucket^=bucket>>15;
        }
        ++eligible;
        // Preserve every prefix while it fits. On overflow, keep lanes for
        // waiting, retreats, special moves and item use alongside exploitation.
        int slot=id;
        if (s.n>s.width) {
            int family=r.potion?7:(r.special_steps&1)?6:lo(5,r.actions[0].kind);
            if (w->scout>0 && (w->scout%3)==2) family=lo(7,job.move.kind);
            bool reserve=(bucket&3u)==0;
            slot=reserve ? family*(s.width/32)+(int)((bucket>>2)%(s.width/32)) :
                           s.width/4+(int)((bucket>>2)%(3*s.width/4));
        }
        s.edge[id]=job;
        s.slot_ref[id]=slot;
        atomicMax(s.picks+slot,risk_priority(p,b,r,id,w->scout));
    }
    if (completed) atomicAdd(w->scout?&o->extra.completed:&o->risk.completed,completed);
    if (unknown+random && !w->scout) atomicAdd(&o->risk.uncertain,unknown+random);
    if (eligible) atomicAdd(&s.eligible,eligible);
    if (unknown) atomicAdd(&s.undecided,unknown);
    if (random) atomicAdd(&s.chance,random);
    if (skips) atomicAdd(&s.rejected,skips);
    if (policy) atomicAdd(&s.policy,policy);
    if (cuts) atomicAdd(&s.cut,cuts);
    if (high) atomicMax(&s.high_time,high);
    if (low<=DEPTH) atomicMin(&s.low_time,low);
    if (short_n) atomicAdd(&o->hybrid.short_edges,short_n);
    if (mid_n) atomicAdd(&o->hybrid.mid_edges,mid_n);
    if (long_n) atomicAdd(&o->hybrid.long_edges,long_n);
}
// Collisions in a tactical bucket are not position equality. Fill empty
// slots deterministically, admitting every valid child when the layer fits.
// When it does not, stratify over the losing edges without replacement.
extern "C" __global__ void risk_refill(Work* w,Output* o,int level) {
    RiskWork& s=w->rescue;
    if (!s.n || !s.eligible || s.n<=s.width) return;
    if (s.eligible>s.width && level>=8 && w->scout%3!=0) return;
    const int N=128;
    __shared__ int vacancy[N+1],out[N+1];
    int t=threadIdx.x, begin=t*s.n/N,end=(t+1)*s.n/N;
    int left=t*s.width/N,right=(t+1)*s.width/N;
    int n=0,excess=0;
    for (int i=left;i<right;++i) n+=!s.picks[i];
    for (int i=begin;i<end;++i) {
        int slot=s.slot_ref[i];
        if (slot>=0 && (s.picks[slot]&65535ull)!=(unsigned)(65535-i)) ++excess;
    }
    vacancy[t]=n; out[t]=excess;
    __syncthreads();
    if (!t) {
        int holes=0,m=0;
        for (int i=0;i<N;++i) {
            int v=vacancy[i],x=out[i]; vacancy[i]=holes; out[i]=m;
            holes+=v; m+=x;
        }
        vacancy[N]=lo(holes,m); out[N]=m;
        o->hybrid.recovered+=vacancy[N];
    }
    __syncthreads();
    int needed=vacancy[N], total=out[N];
    if (!needed) return;
    int j=vacancy[t];
    for (int i=left;i<right;++i) if (!s.picks[i]) s.holes[j++]=i;
    __syncthreads();
    int rank=out[t];
    int shift=w->scout>1 ? (int)(policy_seed(level+19,w->scout)%(unsigned)total):0;
    for (int i=begin;i<end;++i) {
        int slot=s.slot_ref[i];
        if (slot<0 || (s.picks[slot]&65535ull)==(unsigned)(65535-i)) continue;
        int r=(rank++ + shift)%total;
        int k=(r*needed)/total;
        if ((k*total+needed-1)/needed==r) s.picks[s.holes[k]]=65535u-i;
    }
}
extern "C" __global__ void risk_keep(const Request* q,Work* w,int level) {
    RiskWork& s=w->rescue;
    int j=blockIdx.x*blockDim.x+threadIdx.x;
    if (!s.n || j>=s.width) return;
    unsigned long long pick=s.picks[j];
    s.picks[j]=0;
    s.counts[j]=0;
    if (!pick) return;
    int id=65535-(int)(pick&65535ull);
    RiskEdge job=s.edge[id];
    const Input& p=q->data;
    Board b; Plan r;
    rescue_load(p,*w,level,job,b,r);
    Events ev={}; step(p,b,job.move,ev);
    if (!acceptable(b,job.move,ev) || finished(b) || (b.chance_count && b.chance_span>1)) return;
    record_move(r,b,job.move,ev,s.target,true);
    if (r.turns>=s.target || r.length>=ACTIONS) return;
    Lane& next=w->lanes[level&1][j];
    next.plan=r; next.board=b;
    // All writes precede the comparison kernel. Links only locate potential
    // matches and are never used to decide a winner without equality.
    unsigned hash=risk_bucket(b,r);
    int slot=(int)(hash&(2*s.width-1));
    next.search_id=(int)hash;
    next.trials=1;
    s.link[j]=atomicExch(s.heads+slot,j+1);
    s.counts[j]=-1;
    atomicAdd(&s.materialized,1);
}
// All boards originate from one zero-initialised Input. Include inactive
// storage as well. This conservatively misses some merges when a stale
// slot differs, but never equates a different cooldown, queue or AI phase.
__device__ __noinline__ bool identical_position(const Board& a,const Board& b) {
    const unsigned* x=(const unsigned*)&a;
    const unsigned* y=(const unsigned*)&b;
    for (int k=0;k<(int)(sizeof(Board)/sizeof(unsigned));++k)
        if (x[k]!=y[k]) return false;
    return true;
}
__device__ int equivalent_frontier(const Lane& a,const Lane& b,int left,int right) {
    const Plan& u=a.plan;
    const Plan& v=b.plan;
    if (a.search_id!=b.search_id || u.turns!=v.turns || u.split || v.split ||
        u.model_unknown || v.model_unknown || u.collected || v.collected ||
        (u.actions[u.length-1].kind==FLIP)!=(v.actions[v.length-1].kind==FLIP)) return 0;
    // The observable opening can carry its own hidden response and cost.
    // Frontier pooling is disabled altogether in those encounters.
    if (u.revived>v.revived || u.hits>v.hits || u.lost>v.lost ||
        u.shield_breaks>v.shield_breaks || u.uses>v.uses || u.first_hits>v.first_hits ||
        u.first_lost>v.first_lost || u.first_shield_breaks>v.first_shield_breaks ||
        u.first_revived>v.first_revived || u.first_progress>v.first_progress ||
        u.statue_fell>v.statue_fell || u.progress<v.progress || u.score<v.score) return 0;
    bool dominates=u.revived<v.revived || u.hits<v.hits || u.lost<v.lost ||
        u.shield_breaks<v.shield_breaks || u.uses<v.uses || u.first_hits<v.first_hits ||
        u.first_lost<v.first_lost || u.first_shield_breaks<v.first_shield_breaks ||
        u.first_revived<v.first_revived || u.first_progress<v.first_progress ||
        u.statue_fell<v.statue_fell || u.progress>v.progress || u.score>v.score;
    if (!dominates && left>=right) return 0;
    if (!identical_position(a.board,b.board)) return 0;
    return dominates?2:1;
}
extern "C" __global__ void risk_merge(const Request* q,Work* w,Output* o,int level) {
    RiskWork& s=w->rescue;
    int j=blockIdx.x*blockDim.x+threadIdx.x;
    if (!s.n || j>=s.width || !s.counts[j]) return;
    const Lane* lanes=w->lanes[level&1];
    const Lane& node=lanes[j];
    int loser=0;
    if (!o->extra.draw_roots && q->data.board.lights<0) {
        int slot=node.search_id&(2*s.width-1);
        // Strict Pareto order plus a stable index for ties is transitive.
        // Traverse even eliminated entries. No reads of other threads' counts.
        for (int i=s.heads[slot]-1;i>=0;i=s.link[i]-1) if (i!=j)
            loser=hi(loser,equivalent_frontier(lanes[i],node,i,j));
    }
    if (loser) {
        s.counts[j]=0;
        atomicAdd(loser==2 ? &o->hybrid.dominated : &o->hybrid.merged,1);
        return;
    }
    RiskMoves opts={-1,0,0,-1,{}};
    rescue_options(q->data,node.board,node.plan,opts);
    s.counts[j]=opts.count;
}
extern "C" __global__ void risk_advance(const Request* q,Work* w,Output* o,int level) {
    RiskWork& s=w->rescue;
    // Uniform early exit. Never read n again after thread zero writes the next layer.
    if (!s.n) return;
    const int nthreads=128;
    __shared__ int sums[nthreads],live[nthreads],best[nthreads];
    int t=threadIdx.x,step_size=s.width/nthreads,first=t*step_size;
    for (int i=t;i<2*s.width;i+=nthreads) s.heads[i]=0;
    int sum=0, count=0, select=-1;
    for (int i=first;i<first+step_size;++i) {
        sum+=s.counts[i]; count+=s.counts[i]>0; s.ends[i]=sum;
    }
    for (int i=t;i<lo(w->scout?RESCUE_WIDTH:BASE_WIDTH,s.n);i+=nthreads)
        if (w->rows[i].length && (select<0 || (w->scout ? scout_better(w->rows[i],w->rows[select],w->due) :
                                                 rescue_better(w->rows[i],w->rows[select],w->repeat)))) select=i;
    sums[t]=sum; live[t]=count; best[t]=select;
    __syncthreads();
    if (!t) {
        int total=0,kept=0,win=-1;
        for (int j=0;j<nthreads;++j) {
            int k=best[j];
            if (k>=0 && (win<0 || (w->scout ? scout_better(w->rows[k],w->rows[win],w->due) :
                                    rescue_better(w->rows[k],w->rows[win],w->repeat)))) win=k;
            int part=sums[j]; sums[j]=total; total+=part; kept+=live[j];
        }
        if (win>=0 && w->scout) {
            if (scout_better(w->rows[win],w->trial,w->due)) w->trial=w->rows[win];
        } else if (win>=0) {
            const Plan& v=w->rows[win];
            if (!(o->risk.cause&R_IWAO)) rescue_adopt(*o,v);
            else if (v.alive && !v.urgent &&
                !v.uses && !v.revived && !v.lost && !v.hits && !v.shield_breaks &&
                (v.complete || (makes_progress(v) && v.turns>=s.base.horizon))) {
                o->runner=o->best; o->best=v; o->risk.improved=1;
            }
        }
        RiskReport& r=o->risk;
        HybridReport& y=o->hybrid;
        y.edges+=s.n; y.selected+=s.eligible; y.retained+=kept;
        y.max_nodes=hi(y.max_nodes,kept);
        y.overflow+=hi(0,s.eligible-s.materialized);
        y.gaps+=s.gaps;
        y.full_frontiers+=s.eligible==s.materialized && s.n==s.total;
        y.bounded+=s.cut; y.skipped+=hi(0,s.total-s.n);
        y.unknown+=s.undecided; y.stochastic+=s.chance;
        y.invalid+=s.rejected; y.avoided+=s.policy;
        y.deepest_turns=hi(y.deepest_turns,s.high_time);
        if (!level) {
            int joint=hi(0,s.n-w->firsts);
            y.potion_pairs+=lo(joint,s.opening_ends[DICE*DICE-1]);
            y.triple_moves+=hi(0,lo(joint,s.opening_ends[TRIPLES-1])-s.opening_ends[DICE*DICE-1]);
            y.big_moves+=hi(0,joint-s.opening_ends[TRIPLES-1]);
        }
        bool kicks=q->data.free_flip && q->data.board.special==SHARP_TURN;
        int min_paid=lo(s.high_time,s.low_time);
        if (w->scout==33) o->extra.safety_edges+=s.n;
        if (w->scout) y.scout_edges+=s.n;
        else {
            if (kicks && total && level+1==2*MAIN_LIMIT && !y.truncated_at)
                y.truncated_at=level+1;
            if (!y.truncated_at && (s.total>s.n || s.eligible>s.materialized)) y.truncated_at=level+1;
            if (!y.lost_at && (s.gaps || s.undecided || s.chance || s.policy)) y.lost_at=level+1;
            if (!y.truncated_at && !y.lost_at) {
                y.prefix_actions=level+1;
                y.prefix_paid=kicks ? min_paid : lo(s.high_time,q->data.free_flip?(level+1)/2:level+1);
            }
        }
        reset_frontier(s);
        if (w->scout) {
            ExtraReport& x=o->extra;
            x.attempts+=s.n; x.checked+=kept;
            x.deepest=hi(x.deepest,level+1);
        } else {
            r.depth=level+1; r.attempts+=s.n; r.kept+=kept; r.replayed+=kept;
            r.peak=hi(r.peak,kept);
        }
        const Plan& a=w->scout?w->trial:o->best;
        // Never stop on a speculative zero-cost partial prefix. A clean clear
        // at the earliest reachable turn can stop the remaining empty graph nodes.
        bool clean=a.length && a.complete && a.alive && !a.lost && !a.hits && !a.revived &&
                   !a.shield_breaks && !a.uses && (!w->repeat || makes_progress(a));
        bool done=clean && (kicks ? min_paid>=a.turns : q->data.free_flip ? (level+2)/2>=a.turns : level+1>=a.turns);
        if (level+1>=(w->scout?ACTIONS:2*MAIN_LIMIT) || (!q->data.free_flip && level+1>=s.target)) done=true;
        s.total=done?0:total;
        s.n=lo(s.total,lo(RESCUE_EDGES,s.width*12));
        if (w->scout) o->extra.active=s.n;
        else r.discarded+=s.total-s.n;
    }
    __syncthreads();
    for (int i=first;i<first+step_size;++i) s.ends[i]+=sums[t];
}
extern "C" __global__ void risk_finish(const Request* q,Work* w,Output* o) {
    if (blockIdx.x || threadIdx.x || !o->risk.cause) return;
    o->dice_trials=w->dice_budget && (!o->best.alive || o->best.lost || o->best.revived) ? w->dice_budget : 0;
}

// Extra time is scheduled in short, interruptible groups of GPU layers. A pass
// owns a different bucket layout and a fixed end turn. Only lines that survived
// to that turn, won, or reached a real observation boundary can be published.
extern "C" __global__ void extra_start(const Request* q,Work* w,Output* o,int pass) {
    int i=threadIdx.x;
    RiskWork& s=w->rescue;
    if (!i) {
        w->scout=pass; w->trial.length=0;
        if (pass==33) ++o->extra.safety_rounds;
        s.base=o->best;
        // First keep the previous 2048-slot pass. Then widen when there is
        // a concrete threat, with a different grouping for each pass.
        s.width=pass>1 && (o->extra.flags&~X_KOWA) ? RESCUE_WIDTH : BASE_WIDTH;
        o->extra.width=hi(o->extra.width,s.width);
        s.target=o->extra.target;
        s.n=lo(RESCUE_EDGES,s.total=s.roots);
        o->extra.active=s.n;
        reset_frontier(s);
    }
    for (int j=i;j<RESCUE_WIDTH;j+=blockDim.x) s.picks[j]=0;
    for (int j=i;j<RESCUE_WIDTH*2;j+=blockDim.x) s.heads[j]=0;
}
__device__ bool should_replace(const Work& w,const ExtraReport& x,const Plan& a,const Plan& b) {
    if (!a.length || !a.alive || !x.flags) return false;
    // Compare complete response histories, not the raw HP before a reveal.
    // Incomplete alternatives are never a reason to discard a supported plan.
    if (solved_unhurt(a)!=solved_unhurt(b)) return solved_unhurt(a);
    if (a.reply_partial && !b.reply_partial) return false;
    if (a.response || b.response || a.light_cost || b.light_cost || (x.flags&X_LIGHT)) {
        int candidate=protected_cost(a),current=protected_cost(b);
        if (candidate!=current) return candidate<current;
        if (b.reply_partial && !a.reply_partial) return true;
        if ((x.flags&X_LIGHT) && !a.complete) return false;
    }
    if (!b.alive) return true;
    if (a.revived!=b.revived) return a.revived<b.revived;
    bool late=x.delayed && x.exposed;
    // A promised hit that is merely late is never sufficient reason to get
    // hurt. Only charge the cost of an actual reply past the old horizon.
    int baseline=b.lost+((x.flags&X_REPLY)?x.cutoff:0);
    if (w.stalled>=DEPTH-1 && makes_progress(b) && a.hits>=b.hits && a.lost>=b.lost &&
        a.shield_breaks>=b.shield_breaks && (!makes_progress(a) || a.first_progress>b.first_progress))
        return false;
    bool deadlock=(x.flags&X_REPEAT) && w.stalled>=DEPTH && !makes_progress(b) &&
                  !b.boundary && !b.complete && makes_progress(a) && a.first_progress<=w.due;
    if (!deadlock && !(x.flags&X_REPLY)) {
        int chance=compare_chance(a,b);
        if (chance) return chance>0;
        if (a.hits!=b.hits) return a.hits<b.hits;
    }
    if (a.lost>baseline && !deadlock) return false;
    if (a.lost==baseline && a.shield_breaks>b.shield_breaks && !deadlock) return false;
    if (b.complete && !a.complete && (a.lost>=b.lost || a.urgent)) return false;
    if (a.lost<baseline || (a.lost==baseline && a.shield_breaks<b.shield_breaks)) return true;
    if (a.first_lost>b.first_lost || (a.lost==b.lost && a.first_shield_breaks>b.first_shield_breaks)) return false;
    if (deadlock) return true;
    if (x.cutoff && a.lost==baseline && makes_progress(a) &&
        a.first_progress<b.first_progress && (!a.urgent || a.complete || a.boundary)) return true;
    if (a.lost>b.lost || a.shield_breaks>b.shield_breaks) return false;
    if (a.uses-a.trade>b.uses-b.trade) return false;
    if ((x.flags&X_KOWA) && (a.complete || (a.boundary && !b.boundary))) return true;
    if (a.complete && !b.complete) return true;
    if (a.urgent && !b.urgent && !a.clear) return false;
    if (late && makes_progress(a) && a.first_progress<b.first_progress) return true;
    return scout_better(a,b,w.due);
}
extern "C" __global__ void extra_publish(const Request* q,const Openings* pools,Work* w,Output* o,Journal* h,int final) {
    if (blockIdx.x || threadIdx.x) return;
    ExtraReport& x=o->extra;
    if (!final) {
        if (x.active) ++x.partial;
        else ++x.rounds;
        bool changes=w->trial.length && scout_better(w->trial,w->confirmed,w->due);
        const Plan& old=w->confirmed.length?w->confirmed:o->best;
        bool switched=changes && (!old.length || old.potion!=w->trial.potion ||
                       !same_move(old.actions[0],w->trial.actions[0]));
        if (changes)
            w->confirmed=w->trial;
        const Plan& a=w->confirmed;
        // Once the move has stabilized up to a known reinforcement, more
        // passes cannot reveal the new enemies. Replan when the wave arrives.
        // Never treat this as a certified clear, or apply it to a damage,
        // shield, repetition, blocked smoke, or exposed-horizon rescue.
        const Plan& leader=a.length?a:o->best;
        bool stable=x.flags==X_KOWA && !x.active && !switched && leader.length &&
            leader.alive && !leader.lost && !leader.revived && !leader.hits &&
            !leader.shield_breaks && !leader.uses && leader.boundary &&
            (leader.model_unknown&~64)==1 && makes_progress(leader) &&
            leader.first_progress<=w->due && !kowa_cover(q->data,q->data.board);
        x.stable=stable?x.stable+1:0;
        x.settled=x.stable>=3 && x.rounds>=4;
        x.certified=a.length && checked_reply(a) && !a.hits &&
            !(a.model_unknown&~64) && !a.uses &&
            (a.clear || a.complete || (!a.urgent && makes_progress(a) && a.first_progress<=w->due));
        return;
    }
    if (should_replace(*w,x,w->confirmed,o->best)) {
        o->runner=o->best; o->best=w->confirmed;
        prefer_plain_turn(q->data,pools,o->best);
        if (o->best.uses && o->best.potion!=DICE) rescue_sans_item(q->data,pools,*o);
        x.improved=1;
    }
    if (q->seq>=0) {
        const Plan& a=o->best;
        if (a.length && a.alive && makes_progress(a)) {
            h->previous=a;
            if (h->deadline>0 && a.first_progress>0 && a.first_progress<=a.turns)
                h->deadline=lo(h->deadline,q->turn+a.first_progress);
        } else h->previous.length=0;
        h->potion_count=a.potion && a.potion<DICE ? (q->held_count>>((a.potion-1)*4))&15 : 0;
        remember_siblings(*o,*h);
    }
    w->scout=0;
}

// Fixed-budget supplements. The 5000-lane scratch buffers are reused; the
// published candidates and exact comparison tables are global to this decision.
extern "C" __global__ void breadth_begin(const Request* q,Work* w,Output* o) {
    if (blockIdx.x || threadIdx.x) return;
    ExtraReport& x=o->extra;
    int cap=lo(ROUTES,o->budget-o->attempts);
    w->n=w->extra=0;
    if (q->fast || cap<=0 || !w->firsts || (!w->pairs && !w->combos)) return;
    w->batch=++x.batches;
    w->previous_count=o->count;
    w->phase=PRIMARY;
    w->base_cap=cap;
    // New candidates cannot hide the old terminal hit behind a short horizon.
    w->goal=x.flags?MAIN_LIMIT:hi(q->depth,12);
    int cases=w->combos?hi(1,cap/2):cap;
    w->n=cases;
    w->seed_pairs=lo(w->pairs,hi(0,cases-w->firsts));
    o->primary+=cases;
}
__device__ bool supplemental_better(const Plan& a,const Plan& b,const Output& o) {
    if (!a.length || a.potion==DICE || a.reply_partial || !a.alive) return false;
    if (b.potion==DICE || !b.length) return false;
    if (a.model_unknown & (2|4|8|16|32|128|256|512)) return false;
    if ((a.model_unknown&1) && !a.boundary) return false;
    if (!a.clear && !a.complete && !a.boundary &&
        (a.turns<b.horizon || a.urgent || !makes_progress(a))) return false;
    // A group must include a real response to every distinct draw.
    if (a.split && a.samples<a.span) return false;
    if ((o.extra.flags&(X_REPLY|X_LIGHT)) && !a.clear && !a.complete) return false;
    if (o.hybrid.idle>=DEPTH-MAIN_LIMIT && b.alive && a.revived>=b.revived &&
        a.hits>=b.hits && a.lost>=b.lost && a.shield_breaks>=b.shield_breaks &&
        (!solved_unhurt(a) || solved_unhurt(b)) &&
        (!makes_progress(a) || a.first_progress>hi(1,o.hybrid.remaining))) return false;
    if (!b.alive) return true;
    if (a.revived!=b.revived) return a.revived<b.revived;
    if (solved_unhurt(b) && !solved_unhurt(a)) return false;
    if (b.complete && !a.complete && (a.lost>=b.lost || a.urgent)) return false;
    if (a.lost>b.lost || a.hits>b.hits || protected_cost(a)>protected_cost(b)) return false;
    if (unhurt(b) && (!unhurt(a) || a.shield_breaks>b.shield_breaks)) return false;
    if (compare_chance(a,b)<0 || compare_replies(a,b)<0) return false;
    if (a.hits<b.hits || a.lost<b.lost || a.shield_breaks<b.shield_breaks) return true;
    if (solved_unhurt(a)!=solved_unhurt(b)) return solved_unhurt(a);
    if (a.complete && b.complete && a.turns<b.turns) return true;
    if (a.complete && b.complete && a.turns==b.turns && command_tie(a,b)>0 &&
        compare_plan(a,b,o.repeated)>0) return true;
    if (a.clear && b.clear && a.boundary && b.boundary && a.turns<b.turns &&
        a.uses-a.trade<=b.uses-b.trade) return true;
    return false;
}
extern "C" __global__ void breadth_finish(Work* w,Output* o) {
    if (blockIdx.x || threadIdx.x || !w->n) return;
    o->extra.bonus_unique+=o->count-w->previous_count;
    for (int i=w->previous_count;i<o->count;++i) {
        const Plan& a=o->plans[i];
        if (!supplemental_better(a,o->best,*o)) continue;
        if (!w->supplemental.length || compare_plan(a,w->supplemental,w->repeat)>0)
            w->supplemental=a;
    }
}
extern "C" __global__ void breadth_publish(const Request* q,const Openings* pools,Work* w,Output* o,Journal* h) {
    if (blockIdx.x || threadIdx.x) return;
    Plan& a=w->supplemental;
    if (!a.length || !supplemental_better(a,o->best,*o)) return;
    o->runner=o->best; o->best=a;
    prefer_plain_turn(q->data,pools,o->best);
    if (o->best.uses && o->best.potion!=DICE) rescue_sans_item(q->data,pools,*o);
    o->extra.bonus_adopted=1;
    if (q->seq>=0) {
        const Plan& v=o->best;
        if (v.length && v.alive && makes_progress(v)) h->previous=v;
        else h->previous.length=0;
        h->potion_count=v.potion && v.potion<DICE ? (q->held_count>>((v.potion-1)*4))&15 : 0;
        remember_siblings(*o,*h);
    }
}

// One AND node covers a complete player command, including every callback
// until the next legal decision. The caller supplies a legal non-potion move.
// A new inventory use needs its own observation. Do not feed a guessed D6
// result into this function as if it were an observed board.
enum {
    AO_MAX=(UNITS-1)*(UNITS-1),
    AO_UNWEIGHTED=1, AO_INVALID=2, AO_LIMIT=4, AO_UNKNOWN=8, AO_HIDDEN=16,
    AO_BOUNDARY=32, AO_HIT=64, AO_DEAD=128
};
struct AoOutcome {
    Board board;
    Events events;
    int scenario, observation, weight, flags;
};
struct AoExpansion { int count, groups, flags, weight, needed; };
__device__ bool ao_closed(const AoExpansion& x) {
    return x.count>0 && x.groups>0 && !(x.flags & ~AO_UNWEIGHTED);
}

// Compare only publicly visible facts. In particular, no random selector,
// private AI state, physical copy index, event masks, hash or simulated score
// can distinguish two observations. Enemy order is not an observable ID.
__device__ bool ao_same_observation(const Input& p,const Board& a,const Board& b) {
    if (a.cells!=b.cells || a.queued!=b.queued || a.tiles_count!=b.tiles_count) return false;
    for (int j=0;j<a.queued;++j) if (a.queue[j]!=b.queue[j]) return false;
    for (int j=0;j<a.tiles_count;++j)
        if (a.tiles[j].charge!=b.tiles[j].charge || a.tiles[j].shot.value!=b.tiles[j].shot.value) return false;
    for (int cell=0;cell<a.cells;++cell) {
        int i=at(a,cell),j=at(b,cell);
        if (i<0 || j<0) {
            if (i!=j) return false;
            continue;
        }
        const Unit& x=a.units[i]; const Unit& y=b.units[j];
        if (x.kind!=y.kind || x.action!=y.action || x.facing!=y.facing || x.hp!=y.hp || x.shield!=y.shield ||
            x.curse!=y.curse || x.ice!=y.ice || x.poison!=y.poison || x.count!=y.count) return false;
        for (int k=0;k<x.count;++k) {
            const Shot& u=x.queue[k]; const Shot& v=y.queue[k];
            if (p.kinds[u.id]!=p.kinds[v.id] || u.effect!=v.effect || u.value!=v.value) return false;
        }
    }
    return true;
}
__device__ bool ao_unresolved_weapon(const Input& p,int id) {
    return id<0 || p.defs[id].kind==UNKNOWN || p.defs[id].kind==TWIN_DRAW;
}
// enemy_choice() falls back to WAIT or a plausible attack for some
// unresolved patterns and old snapshots. Those forecasts do not establish
// a policy. A free command keeps the already observed enemy intents.
__device__ bool ao_guessed_intent(const Unit& u) {
    if (u.ice || u.stun) return false;
    switch (u.kind) {
        case WARDEN: case SHINOBI:
            return !u.count && u.last<0 && u.action==WAIT;
        case SUMMONER:
            return u.ai_wait<0 || u.ai_full<0;
        case SHOGUN_SUMMONER: case SWAPPER:
            return u.ai_wait<0;
        case STATUE:
            return u.pattern<0 || (u.count==STACK && u.ai_count<0 && !(u.flags&CORRUPTED));
        case FUMIKO:
            return u.pattern<0 || (!u.pattern && u.ai_count<0);
        case BARU:
            return u.pattern<0 || (!u.pattern && u.previous_pattern<0);
        case IEYASU: case HIDEYOSHI: case SHOGUN_TWO:
            return u.pattern<=0 && (u.action==WAIT || u.action==FIRE);
        case SOUL:
            return u.pattern<0 || u.ai_wait<0 || u.phase<=0;
        default: return false;
    }
}
__device__ bool ao_pending_draw(const Input& p,const Board& b,bool paid) {
    for (int j=1;j<b.count;++j) {
        const Unit& u=b.units[j];
        if (u.hp<=0) continue;
        if (paid && ao_guessed_intent(u)) return true;
        // enemy_choice() consults the copyable hand before the copy fires.
        // A missing expansion profile can change FIRE into a retreat here.
        if (paid && (b.units[0].flags&UNKNOWN_COPY_PROFILE) &&
            (u.kind==SATO || u.kind==KABUKAI) && holds(p,u,U_COPY_MIRROR)) return true;
        if (u.action==LOAD && ao_unresolved_weapon(p,u.next)) return true;
        for (int k=0;k<u.count;++k)
            if (ao_unresolved_weapon(p,u.queue[k].id)) return true;
    }
    return false;
}
__device__ void ao_reset_roll(Board& b) {
    b.scenario=b.chance_count=b.first_span=b.copy_weight=0;
    b.chance_span=1; // copy_slot remains the previous physical Sato tile.
}
__device__ int ao_gcd(int a,int b) {
    while (b) { int t=a%b; a=b; b=t; }
    return a;
}
// The base logger has no record of persistent StatusExpanded or Fire
// effects. Their past application cannot be excluded by a ready weapon,
// because a potion or a combo may have recharged it.
__device__ bool ao_external_status(const Input& p,const Shot& shot) {
    if (shot.id<0 || shot.id>=96) return true;
    const int kind=p.defs[shot.id].kind;
    return shot.effect==BURN || kind==TORCH || kind==OTSUCHI || kind==METSUBUSHI;
}
// Missing inputs or transient fields that the core approximates cannot
// certify a continuation even if a particular rollout looks favorable.
__device__ bool ao_incomplete(const Input& p,const Board& b,bool paid) {
    if (b.unknown || b.uncertain_loot || b.lights_guessed) return true;
    for (int k=0;k<b.tiles_count;++k)
        if (ao_external_status(p,b.tiles[k].shot)) return true;
    for (int k=0;k<b.hazard_count;++k) if (b.hazards[k].effect==BURN) return true;
    for (int k=0;k<b.trap_count;++k) if (b.traps[k].effect==BURN) return true;
    const Unit& hero=b.units[0];
    if (hero.burn || hero.blind || hero.stun || (!paid && (hero.flags&65536))) return true;
    for (int j=1;j<b.count;++j) {
        const Unit& u=b.units[j];
        if (u.burn || u.blind || u.stun || u.retaliation_effect==BURN || (!paid && (u.flags&65536))) return true;
        for (int k=0;k<u.count;++k) if (ao_external_status(p,u.queue[k])) return true;
        if (u.kind==NOBUNAGA && (b.lights<0 || b.previous_hp<0)) return true;
        if (u.kind==SOUL && (u.pattern<0 || u.ai_wait<0 || u.phase<=0)) return true;
        // A D6 reroll is allowed at one ice. The generic firing loop skips
        // frozen attackers, so do not certify a turn that relies on that.
        if (paid && u.action==FIRE && u.ice==1) return true;
    }
    return false;
}
// cap=1 always runs just one step on a valid input. needed is the maximum
// joint radix product seen so far. Conditional trees can grow on retry.
// A truncated expansion never carries a probability or a proof.
__device__ __noinline__ AoExpansion ao_expand(const Input& p,const Board& in,
                                               MoveCode move,AoOutcome* out,int cap) {
    AoExpansion x={0,0,0,0,1};
    if (!out || cap<1) { x.flags=AO_LIMIT; return x; }
    if (in.invalid || finished(in) || move.kind<WAIT || move.kind>FIRE) {
        x.flags=AO_INVALID; return x;
    }
    if (ao_incomplete(p,in,!(p.free_flip && move.kind==FLIP) && !free_load(in,move))) {
        x.flags=AO_UNKNOWN; return x;
    }
    cap=lo(cap,AO_MAX);
    int denominator=1, copies=0, sato=0, distribution=0;
    for (int selector=0;selector<x.needed;++selector) {
        AoOutcome& o=out[x.count];
        Board& b=o.board;
        b=in; ao_reset_roll(b);
        o.events={}; o.scenario=selector; o.observation=-1;
        o.weight=o.flags=0;
        b.scenario=selector;
        step(p,b,move,o.events);
        const int span=b.chance_span, remainder=b.scenario;
        const int draws=b.chance_count, mass=b.copy_weight;
        ao_reset_roll(b);
        // finish() compacts actors without clearing stale dead slots. Their
        // former statuses cannot affect any future move: spawn() overwrites
        // the entire slot. Erase them before comparing equal observations.
        if (span>1) for (int j=b.count;j<in.count;++j) b.units[j]={};
        if (b.invalid || span<1) o.flags|=AO_INVALID;
        if (b.uncertain_loot || b.lights_guessed || (b.unknown & ~1) ||
            ((b.unknown&1) && !b.wave_landed)) o.flags|=AO_UNKNOWN;
        // Artificial turns do not run the room end check or reset the
        // kill streak. The previous streak is absent from this snapshot.
        if (move.kind==FLIP && p.free_flip && in.special==SHARP_TURN &&
            (b.won || b.wave_landed || b.count==1 ||
             (o.events.streak && (p.chilling_combo || p.curse_combo || p.kobushi || p.recharge || p.triple))))
            o.flags|=AO_UNKNOWN;
        if (!o.flags) {
            if (b.wave_landed) o.flags|=AO_BOUNDARY;
            if (o.events.hits || o.events.lost || o.events.revived) o.flags|=AO_HIT;
            if (b.units[0].hp<=0) o.flags|=AO_DEAD;
            // A future hidden draw cannot undo a hit that already happened.
            if (!finished(b) && ao_pending_draw(p,b,!unpaid(b,move))) o.flags|=AO_UNKNOWN;
        }
        x.flags|=o.flags & (AO_INVALID|AO_UNKNOWN);
        x.needed=hi(x.needed,span);
        if (x.needed>cap) x.flags|=AO_LIMIT;
        // Multiple selectors can encode the same leaf. The single canonical
        // one has no unused digit after the last random callback.
        if (remainder && !(x.flags & (AO_INVALID|AO_UNKNOWN|AO_LIMIT))) continue;
        ++x.count;
        if (x.flags & (AO_LIMIT|AO_UNKNOWN|AO_INVALID)) break;
        if (!selector && span==1) {
            o.observation=0; o.weight=1; x.weight=x.groups=1;
            return x;
        }
        if (!selector) for (int j=1;j<in.count;++j) {
            const Unit& u=in.units[j];
            if (u.kind==SATO) ++sato;
            if ((u.kind==SATO || u.kind==KABUKAI) && u.action==FIRE && holds(p,u,U_COPY_MIRROR))
                ++copies;
        }
        int type=mass>0 && draws==1 && copies==1 && sato==1 ? 2 :
                 (!copies && (p.chilling_combo || p.curse_combo) ? 1 : 0);
        if (!selector) distribution=type;
        if (!type || type!=distribution) x.flags|=AO_UNWEIGHTED;
        if (type==2) o.weight=mass;
        else {
            o.weight=span;
            int factor=span/ao_gcd(span,denominator);
            if (denominator>2147483647/factor) x.flags|=AO_UNWEIGHTED;
            else denominator*=factor;
        }
        for (int k=0;k<x.count-1;++k) {
            const AoOutcome& prior=out[k];
            if (!ao_same_observation(p,b,prior.board)) continue;
            o.observation=prior.observation;
            // Same public state with unequal private successors needs a
            // belief-state continuation. Never solve them independently.
            if (!identical_position(prior.board,b)) x.flags|=AO_HIDDEN;
            break;
        }
        if (o.observation<0) o.observation=x.groups++;
    }
    if (!x.flags) {
        long long total=0;
        for (int i=0;i<x.count;++i) {
            if (distribution==1) out[i].weight=denominator/out[i].weight;
            total+=out[i].weight;
        }
        if (total<=0 || total>2147483647 || (distribution==1 && total!=denominator)) x.flags|=AO_UNKNOWN;
        else x.weight=(int)total;
    }
    if (x.flags) for (int i=0;i<x.count;++i) out[i].weight=0;
    return x;
}
__device__ AoExpansion ao_probe(const Input& p,const Board& in,MoveCode move,AoOutcome& one) {
    return ao_expand(p,in,move,&one,1);
}

// Inventory use is its own decision, including an otherwise redundant
// dose that frees a slot. Never advance cooldowns, blades or room clocks.
// Rerolls use the original board for every option set: an intent does not
// move the actor yet. Distinct choices have distinct public actions at a
// visible cell. Hidden or overlapping actors cannot supply a branch key.
__device__ __noinline__ AoExpansion ao_expand_item(const Input& p,const Board& in,
                                                   int item,AoOutcome* out,int cap) {
    AoExpansion x={0,0,0,0,1};
    if (!out || cap<1) { x.flags=AO_LIMIT; return x; }
    if (in.invalid || finished(in) || item<=NONE || item>DICE ||
        in.stock[item]<=0 || !(in.potions&(1<<item)) || in.bag_count<=0) {
        x.flags=AO_INVALID; return x;
    }
    if (in.units[0].ice || in.units[0].stun || ao_incomplete(p,in,false)) {
        x.flags=AO_UNKNOWN; return x;
    }
    if (item==DICE) for (int j=1;j<in.count;++j) {
        const Unit& u=in.units[j];
        if (u.kind==SOUL || u.hp<=0) continue;
        if (!on_board(u) || !inside(in,u.cell) || at(in,u.cell)!=j) {
            x.flags=AO_HIDDEN; return x;
        }
        x.needed*=reroll_options(in,j).count; // at most 4^12
    }
    if (x.needed>lo(cap,AO_MAX)) x.flags|=AO_LIMIT;
    const int count=x.flags?1:x.needed;
    for (int selector=0;selector<count;++selector) {
        AoOutcome& o=out[x.count++];
        Board& b=o.board;
        b=in; ao_reset_roll(b); o.events={};
        o.scenario=selector; o.observation=-1; o.weight=o.flags=0;
        potion(p,b,item);
        if (item==DICE) {
            int digits=selector;
            for (int j=1;j<b.count;++j) {
                Unit& u=b.units[j];
                if (u.kind==SOUL || u.hp<=0 || u.ice>1) continue;
                Rerolled r=reroll_options(in,j);
                u.action=r.actions[digits%r.count]; digits/=r.count;
                // Confuse never selects LOAD. Preserve the queue and
                // previous played tile, discard only the cancelled intent.
                u.next=-1;
                if (u.action==FIRE) for (int k=0;k<u.count;++k) {
                    Shot& q=u.queue[k];
                    if (named(p,q.id,U_VOLLEY) || p.defs[q.id].kind==SKY_SHOT)
                        q.target=b.units[0].cell;
                }
            }
        }
        if (b.invalid) o.flags|=AO_INVALID;
        if (b.unknown || b.uncertain_loot || ao_pending_draw(p,b,false)) o.flags|=AO_UNKNOWN;
        x.flags|=o.flags;
        if (x.flags) break;
        o.observation=x.groups++;
        o.weight=1;
    }
    if (x.flags) for (int i=0;i<x.count;++i) out[i].weight=0;
    else x.weight=x.count;
    return x;
}
__device__ AoExpansion ao_probe_item(const Input& p,const Board& in,int item,AoOutcome& one) {
    return ao_expand_item(p,in,item,&one,1);
}


// Mirror. Proof tree edges are commands, not rollouts. Only a closed AND
// node may prove anything. A move beyond the remaining turns stays open.
// Unexpanded states and resource stops never become a negative result.
enum { M_N=49152, M_E=327680, M_A=393216, M_H=65536, M_WORK=2048,
       M_TMP=4096, M_FR=1024, M_REMOVE=8, M_DRINK=9,
       M_OPEN=-1, M_LOST=-2, M_BOUND=-3, M_WON=-4, M_INF=100000000,
       M_TRUNC=1, M_NOSPACE=2, M_ENOUGH=4, M_REROLL=8, M_COMBO=16,
       M_NOEDIT=32, M_UNCERTAIN=64, M_HIDDEN=128, M_EMPTY=256 };
struct MLevel {
    int states, expanded, moves, paid, outcomes, merged, close, injury, limits, opaque,
        boundaries, wins, shields, deaths, lost, revives, openMoves, chance, unweighted;
};
struct MStats {
    int nodes, edges, arcs, pending, start, end, pick, offset, size, extra,
        flags, maxNodes, maxEdges, limit, capabilities, changed, frozen, waves,
        target, rootMoves, pn, dn, result, worstTurns, commands, shields, uses, safe,
        first, adopted, checked, skips, selected, split, sample, maxDepth, failedAt, freeLoops,
        focus, pickDepth, shortest, noMore, proofTurn, changedPolicy, proofRounds, cost, pc,
        switchReason;
    MLevel layer[DEPTH+1];
};
struct MValue {
    int pn, dn, type, safe, turns, shields, uses, length, action, arc, first, fail;
    int hits, lost, firstHarm, equips;
};
struct MNode {
    int depth, head, count, tag, next, generation, priority, hits, lost;
    MValue value[2];
};
struct MEdge { MoveCode move; int parent, first, count, flags, paid; };
struct MArc { int dst, breaks, scenario, reveal, weight, impact, hits, lost; };
struct MTask { int count, slot, flags, need; };
struct MSlot { int edge, bucket, next, leader, id, index; };
struct MGraph {
    MStats r;
    MNode node[M_N];
    MEdge edge[M_E];
    MArc arc[M_A];
    int hash[M_H], linked[M_H], batch[M_FR], counts[M_FR], ready[M_N];
    MTask job[M_WORK];
    MSlot slot[M_TMP];
    AoOutcome out[M_TMP];
    // Board storage is allocated for maxNodes, without unused tail pages.
};
__device__ Board& m_board(MGraph& g,int k) { return ((Board*)(&g+1))[k]; }
__device__ MValue m_base(int state) {
    MValue v={};
    v.pn=v.dn=1; v.action=v.arc=-1; v.first=v.firstHarm=DEPTH+1;
    if (state==M_WON) { v.pn=0; v.dn=M_INF; v.type=3; }
    if (state==M_LOST) { v.pn=M_INF; v.dn=0; v.type=-1; }
    if (state==M_BOUND) v.type=2;
    return v;
}
__device__ unsigned m_bucket(const Board& b,int depth) {
    // Fast bucket selection only. Never decide equality from a fingerprint.
    unsigned h=(unsigned)(depth+1)*0x9e3779b9u;
    for(int i=0;i<b.count;++i) {
        const Unit& u=b.units[i];
        h=16777619u*(h^(unsigned)(u.cell+32*u.facing+u.hp*64+u.count*8192));
        h=16777619u*(h^(unsigned)(u.shield+2*u.curse+4*u.poison+64*u.ice+512*u.action));
        for (int j=0;j<u.count;++j) h=16777619u*(h^(unsigned)u.queue[j].id);
    }
    for(int j=0;j<b.queued;++j) h=16777619u*(h^(unsigned)(b.queue[j]+1));
    for(int j=0;j<b.tiles_count;++j)
        h=(h^(unsigned)(b.tiles[j].charge+37*b.tiles[j].shot.value))*16777619u;
    h=(h^(unsigned)(b.free_flip_used+2*b.potions+b.swap_charge*1024))*16777619u;
    return (h^(h>>16))&(M_H-1);
}
__device__ void m_clean(Board& b) {
    ao_reset_roll(b);
    for (int i=b.count;i<UNITS;++i) b.units[i]={};
    for (int i=0;i<b.count;++i)
        for (int j=b.units[i].count;j<STACK;++j) b.units[i].queue[j]={};
    for (int j=b.queued;j<STACK;++j) b.queue[j]=0;
    for (int j=b.trap_count;j<ARENA_EFFECTS;++j) b.traps[j]={};
    for (int j=b.hazard_count;j<ARENA_EFFECTS;++j) b.hazards[j]={};
}
__device__ void m_init_node(MNode& n,int d) {
    n.depth=d; n.head=-1; n.count=0; n.tag=0; n.next=0;
    n.generation=0; n.priority=0; n.hits=n.lost=0;
    n.value[0]=n.value[1]=m_base(M_OPEN);
}
extern "C" __global__ void mirror_layout(unsigned long long* z) {
    z[0]=sizeof(MGraph); z[1]=sizeof(MStats); z[2]=sizeof(Board);
    z[3]=M_N; z[4]=M_E; z[5]=M_WORK; z[6]=M_FR; z[7]=sizeof(MLevel);
}
extern "C" __global__ void mirror_init(const Request* q,MGraph* g,int nodes,int edges,int depth,int flags) {
    int t=blockIdx.x*blockDim.x+threadIdx.x;
    if (t<M_H) g->hash[t]=g->linked[t]=0;
    if (t) return;
    MStats& r=g->r; r={};
    r.nodes=r.layer[0].states=1; r.maxNodes=lo(M_N,nodes); r.maxEdges=lo(M_E,edges);
    r.limit=lo(DEPTH,depth); r.capabilities=flags&255; r.cost=flags>>8;
    r.target=-1; r.shortest=DEPTH+1;
    m_init_node(g->node[0],0);
    Board& b=m_board(*g,0);
    b=q->data.board; m_clean(b);
}
struct MLegal {
    MGraph* g;
    int parent, start, n, depth;
    __device__ void operator()(MoveCode m) {
        if (start>=0) {
            MEdge& e=g->edge[start+n];
            e.move=m; e.parent=parent; e.first=e.count=e.flags=e.paid=0;
        }
        ++n;
    }
};
__device__ void m_legal(const Input& p,MGraph& g,int id,int start,int& count) {
    const Board& b=m_board(g,id);
    MLegal v={&g,id,start,0,g.node[id].depth};
    legal(b,v,true,true,true);
    if ((g.r.capabilities&1) && !b.units[0].stun && !b.units[0].ice)
        for(int j=0;j<b.queued;++j) v({M_REMOVE,b.queue[j],-1,-1});
    for (int k=1;k<=DICE;++k) if (b.stock[k]>0 && (b.potions&(1<<k)))
        v({M_DRINK,k,-1,-1});
    count=v.n;
}

// Counts and reservation precede expansion. A parent is never silently
// truncated. Capacity failures leave an OR node with an explicit open arm.
extern "C" __global__ void mirror_select(const Request* q,MGraph* g,int depth,int focus) {
    int i=blockDim.x*blockIdx.x+threadIdx.x;
    MStats& r=g->r;
    if (!r.waves && !i) g->hash[m_bucket(m_board(*g,0),0)]=1;
    if (i>=r.nodes) return;
    MNode& n=g->node[i];
    g->ready[i]=0;
    if (n.head!=-1 || n.depth>r.limit) return;
    if (focus ? n.priority!=focus : n.depth!=depth) return;
    m_legal(q->data,*g,i,-1,g->ready[i]);
}
extern "C" __global__ void mirror_reserve(MGraph* g) {
    MStats& r=g->r;
    r.start=r.end=r.edges; r.pending=0;
    // Stable node IDs also decide admission under memory pressure.
    for(int i=0;i<r.nodes && r.pending<M_FR;++i) if(g->ready[i]) {
        g->batch[r.pending]=i; g->counts[r.pending++]=g->ready[i];
    }
    r.waves++;
    for (int k=0;k<r.pending;++k) {
        int id=g->batch[k]; MNode& n=g->node[id];
        MLevel& l=r.layer[n.depth];
        int count=g->counts[k];
        if (!count || r.edges+count>r.maxEdges) {
            r.flags|=M_TRUNC; n.head=-2;
            l.openMoves+=count; ++l.limits; continue;
        }
        n.head=r.edges; n.count=count;
        r.edges+=count; ++l.expanded; l.moves+=count;
        if (!id) r.rootMoves=count;
        r.maxDepth=hi(r.maxDepth,n.depth);
    }
    r.end=r.edges;
}
extern "C" __global__ void mirror_emit(const Request* q,MGraph* g) {
    int t=blockDim.x*blockIdx.x+threadIdx.x;
    if (t>=g->r.pending) return;
    int id=g->batch[t];
    MNode& n=g->node[id];
    if (n.head<0) return;
    int count; m_legal(q->data,*g,id,n.head,count);
}
__device__ bool m_paid(const Input& p,const Board& b,MoveCode m) {
    return m.kind!=M_DRINK && m.kind!=M_REMOVE &&
           !(p.free_flip && m.kind==FLIP) && !free_load(b,m);
}
__device__ void m_drop(const Input& p,Board& b,int a) {
    int k=0;
    while (k<b.queued && b.queue[k]!=a) ++k;
    if(k==b.queued){ b.invalid=1;return; }
    Tile& t=b.tiles[a];
    if (p.defs[t.shot.id].kind==PATIENCE) t.shot.value=t.base;
    for(;k+1<b.queued;++k) b.queue[k]=b.queue[k+1];
    b.queue[--b.queued]=0;
}
__device__ bool m_dice_fixed(const Board& b) {
    for (int i=1;i<b.count;++i)
        if (b.units[i].ice<=1 && b.units[i].kind!=SOUL) return false;
    return true;
}
__device__ int m_aux(const Input& p,const Board& b,MoveCode m,AoOutcome& o,int caps) {
    if (b.invalid || b.unknown || b.uncertain_loot || b.lights_guessed || finished(b))
        return AO_UNKNOWN;
    if (m.kind==M_DRINK && ((m.a==DICE && !m_dice_fixed(b)) || (caps&2))) return AO_UNKNOWN;
    o.board=b; o.events={}; o.scenario=o.observation=0; o.weight=1; o.flags=0;
    if (m.kind==M_DRINK) potion(p,o.board,m.a);
    else m_drop(p,o.board,m.a);
    return (o.board.invalid || o.board.uncertain_loot || o.board.unknown)?AO_UNKNOWN:0;
}
extern "C" __global__ void mirror_probe(const Request* q,MGraph* g,int start,int length) {
    int t=blockDim.x*blockIdx.x+threadIdx.x;
    if (t>=length) return;
    MEdge& e=g->edge[start+t]; const MNode& n=g->node[e.parent];
    const Board& b=m_board(*g,e.parent);
    const Input& p=q->data;
    MTask& j=g->job[t];
    j.slot=t; j.count=j.flags=j.need=0;
    e.paid=m_paid(p,b,e.move);
    if (n.depth>=g->r.limit && e.paid) { j.flags=AO_LIMIT; return; }
    if (e.move.kind==M_REMOVE) {
        j.flags=m_aux(p,b,e.move,g->out[t],g->r.capabilities);
        j.count=!j.flags;
        return;
    }
    if (e.move.kind==M_DRINK && (g->r.capabilities&2)) { j.flags=AO_UNKNOWN;return; }
    AoExpansion x=e.move.kind==M_DRINK ? ao_probe_item(p,b,e.move.a,g->out[t]):ao_probe(p,b,e.move,g->out[t]);
    j.flags=x.flags; j.count=ao_closed(x)?x.count:0;
    if (x.flags==AO_LIMIT && x.needed<=AO_MAX)
        j.need=(e.move.kind!=M_DRINK && (p.chilling_combo || p.curse_combo)) ? AO_MAX : x.needed;
}
// A second kernel allocates contiguous outcome storage. Extra draws can
// depend on earlier results. If the joint width grows, retry or stay open.
extern "C" __global__ void mirror_offsets(MGraph* g,int start,int length) {
    MStats& r=g->r;
    int used=length;
    for(int t=0;t<length;++t) {
        MTask& j=g->job[t];
        if (j.need<=1) continue;
        if (used+j.need<=M_TMP) { j.slot=used; used+=j.need; }
        else { r.size=-1; r.extra=-1; return; }
    }
    r.size=used; r.extra=used-length; r.offset=start;
}
extern "C" __global__ void mirror_expand(const Request* q,MGraph* g,int start,int length) {
    int t=blockDim.x*blockIdx.x+threadIdx.x;
    if(t>=length) return;
    MTask& j=g->job[t]; if(j.need<=1) return;
    MEdge& e=g->edge[start+t];
    AoExpansion x=e.move.kind==M_DRINK ? ao_expand_item(q->data,m_board(*g,e.parent),e.move.a,g->out+j.slot,j.need):
          ao_expand(q->data,m_board(*g,e.parent),e.move,g->out+j.slot,j.need);
    j.flags=x.flags; j.count=ao_closed(x)?x.count:0;
    if (x.flags==AO_LIMIT) atomicExch(&g->r.frozen,1);
}

// Publish complete AND groups in generator order. The temporary collision
// lists are built only for live states, then frozen for exact comparisons.
extern "C" __global__ void mirror_link(MGraph* g,int start,int length) {
    int t=blockDim.x*blockIdx.x+threadIdx.x;
    if(t>=length) return;
    MStats& r=g->r; MTask& j=g->job[t]; MEdge& e=g->edge[start+t];
    int paid=g->node[e.parent].depth;
    MLevel& l=r.layer[paid];
    if (e.paid) atomicAdd(&l.paid,1);
    int flags=j.flags;
    for(int k=0;k<j.count;++k) {
        AoOutcome& o=g->out[j.slot+k];
        if ((r.capabilities&4) && (o.events.streak>=2 || (!e.paid && o.events.streak))) flags|=AO_UNKNOWN;
    }
    if(!j.count || (flags&~AO_UNWEIGHTED)) {
        e.flags=flags;
        if (flags & AO_LIMIT) atomicAdd(&l.limits,1);
        else atomicAdd(&l.opaque,1);
        atomicAdd(&l.openMoves,1);
        return;
    }
    int first=atomicAdd(&r.arcs,j.count);
    if(first+j.count>M_A) {
        e.flags=AO_LIMIT; atomicAdd(&l.limits,1); atomicAdd(&l.openMoves,1); return;
    }
    e.flags=flags; e.count=j.count; e.first=first;
    atomicAdd(&l.outcomes,j.count); atomicAdd(&l.close,1);
    if(j.count>1) atomicAdd(&l.chance,1);
    if(flags&AO_UNWEIGHTED) atomicAdd(&l.unweighted,1);
    for(int k=0;k<j.count;++k) {
        int ix=j.slot+k;
        AoOutcome& o=g->out[ix]; const Events& v=o.events;
        MArc& a=g->arc[first+k];
        a.dst=M_OPEN; a.breaks=v.shield_breaks; a.scenario=o.scenario;
        a.hits=hi(v.hits,!!v.lost); a.lost=v.lost;
        a.reveal=o.observation; a.weight=o.weight;
        a.impact=!!(v.kills || v.damage || v.shields);
        if (v.shield_breaks) atomicAdd(&l.shields,v.shield_breaks);
        // The primary pass has a zero-hit bound. Only after a closed
        // disproof may a separate pass admit damage. A revival or death
        // never satisfies a finite non-lethal bound.
        if (o.flags&(AO_HIT|AO_DEAD)) {
            atomicAdd(&l.injury,1);
            if(o.flags&AO_DEAD) atomicAdd(&l.deaths,1);
            if(v.revived) atomicAdd(&l.revives,v.revived);
            if(v.lost) atomicAdd(&l.lost,v.lost);
        }
        if ((o.flags&AO_DEAD) || v.revived || g->node[e.parent].hits+a.hits>r.cost ||
            (!r.cost && (o.flags&AO_HIT))) {
            a.dst=M_LOST;
        } else if (o.flags&AO_BOUNDARY) {
            a.dst=M_BOUND; atomicAdd(&l.boundaries,1);
        } else if (o.board.won) {
            a.dst=M_WON; atomicAdd(&l.wins,1);
        } else {
            MSlot& s=g->slot[ix]; s.edge=start+t; s.index=first+k; s.id=-1;
            m_clean(o.board);
            s.bucket=m_bucket(o.board,paid+e.paid);
            s.next=atomicExch(&g->linked[s.bucket],ix+1);
        }
    }
}
__device__ int m_hits(const MGraph& g,const MSlot& s) {
    return g.node[g.edge[s.edge].parent].hits+g.arc[s.index].hits;
}
__device__ int m_lost(const MGraph& g,const MSlot& s) {
    return g.node[g.edge[s.edge].parent].lost+g.arc[s.index].lost;
}
__device__ int m_depth(const MGraph& g,const MSlot& s) {
    const MEdge& e=g.edge[s.edge];return g.node[e.parent].depth+e.paid;
}
extern "C" __global__ void mirror_match(MGraph* g,int length) {
    int t=blockDim.x*blockIdx.x+threadIdx.x;
    if(t>=length) return;
    MTask& j=g->job[t];
    const MEdge& e=g->edge[g->r.offset+t];
    for(int k=0;k<e.count;++k) {
        if(g->arc[e.first+k].dst!=M_OPEN) continue;
        int ix=j.slot+k; MSlot& s=g->slot[ix];
        int depth=m_depth(*g,s); const Board& b=g->out[ix].board;
        s.leader=ix;
        for(int h=g->hash[s.bucket];h;h=g->node[h-1].next) {
            if (g->node[h-1].depth==depth && g->node[h-1].hits==m_hits(*g,s) &&
                g->node[h-1].lost==m_lost(*g,s) && identical_position(b,m_board(*g,h-1))) {
                s.id=h-1;break;
            }
        }
        if(s.id>=0) continue;
        for(int h=g->linked[s.bucket];h;h=g->slot[h-1].next)
            if(h-1<s.leader && m_depth(*g,g->slot[h-1])==depth &&
               m_hits(*g,s)==m_hits(*g,g->slot[h-1]) && m_lost(*g,s)==m_lost(*g,g->slot[h-1]) &&
               identical_position(b,g->out[h-1].board)) s.leader=h-1;
    }
}
// Assign IDs in rank order so the same input and resource budget replays
// consistently. Copying states is parallel. No global locks on a SIMT warp.
extern "C" __global__ void mirror_number(MGraph* g,int length) {
    MStats& r=g->r;
    for(int t=0;t<length;++t) {
        const MTask& j=g->job[t];const MEdge& e=g->edge[r.offset+t];
        for(int k=0;k<e.count;++k) {
            if(g->arc[e.first+k].dst!=M_OPEN) continue;
            int ix=j.slot+k; MSlot& s=g->slot[ix];
            if(s.leader!=ix || s.id>=0) continue;
            if(r.nodes>=r.maxNodes) { r.flags|=M_TRUNC; continue; }
            s.id=r.nodes++; s.leader=-1;
        }
    }
}
extern "C" __global__ void mirror_store(MGraph* g,int length) {
    int t=blockDim.x*blockIdx.x+threadIdx.x;
    if(t>=length) return;
    const MTask& j=g->job[t]; const MEdge& e=g->edge[g->r.offset+t];
    int d=g->node[e.parent].depth;
    MLevel& l=g->r.layer[d];
    for(int k=0;k<e.count;++k) {
        MArc& a=g->arc[e.first+k];
        if(a.dst!=M_OPEN) continue;
        int ix=j.slot+k;const MSlot& s=g->slot[ix];
        atomicExch(&g->linked[s.bucket],0);
        if(s.leader<0) {
            MNode& n=g->node[s.id];
            m_init_node(n,d+e.paid);
            n.hits=m_hits(*g,s); n.lost=m_lost(*g,s);
            m_board(*g,s.id)=g->out[ix].board;
            n.next=atomicExch(&g->hash[s.bucket],s.id+1);
            atomicAdd(&g->r.layer[d+e.paid].states,1);
            a.dst=s.id;
        } else {
            a.dst=g->slot[s.leader].id;
            if(a.dst>=0) {
                atomicAdd(&l.merged,1);
                if (!e.paid) atomicAdd(&g->r.freeLoops,1);
            } else { atomicAdd(&l.limits,1);atomicAdd(&l.openMoves,1); }
        }
    }
}

__device__ int m_add(int a,int b) { return lo(M_INF,a+b); }
__device__ bool m_prefer(const MValue& a,const MValue& b) {
    if(a.type!=b.type) return a.type>b.type;
    if(a.type<=0 && a.safe!=b.safe) return a.safe>b.safe;
    if(a.hits!=b.hits) return a.hits<b.hits;
    if(a.lost!=b.lost) return a.lost<b.lost;
    if(a.shields!=b.shields) return a.shields<b.shields;
    if(a.turns!=b.turns) return a.turns<b.turns;
    if(a.firstHarm!=b.firstHarm) return a.firstHarm>b.firstHarm;
    if(a.uses!=b.uses) return a.uses<b.uses;
    if(a.length!=b.length) return a.length<b.length;
    if(a.equips!=b.equips) return a.equips<b.equips;
    if(a.first!=b.first) return a.first<b.first;
    return a.action<b.action;
}
// Worst-case AND backup. Equal observations were checked for exact state
// identity by ao_expand, so their continuation is the same OR node. No
// chance weights are needed for a guarantee. The exemplar is one actual
// successor, never a synthetic trajectory assembled from unrelated draws.
__device__ MValue m_and(const MGraph& g,int idx,int parity) {
    const MEdge& e=g.edge[idx];
    MValue u=m_base(M_OPEN);
    if (!e.count) return u;
    u.type=3;u.pn=0;u.dn=M_INF;u.safe=M_INF;u.first=0;u.fail=M_INF;
    MValue worst={};
    for(int j=0;j<e.count;++j) {
        int k=e.first+j;const MArc& a=g.arc[k];
        MValue v=a.dst<0?m_base(a.dst):g.node[a.dst].value[parity];
        u.pn=m_add(u.pn,v.pn); u.dn=lo(u.dn,v.dn);
        v.shields+=a.breaks;
        v.hits+=a.hits;v.lost+=a.lost;
        v.firstHarm=a.hits?e.paid:lo(DEPTH+1,v.firstHarm+e.paid);
        v.turns+=e.paid;
        v.uses+=(e.move.kind==M_DRINK);
        v.length=lo(10000,1+v.length);
        v.equips=lo(10000,v.equips+(e.move.kind==LOAD));
        v.first=a.impact || a.dst==M_WON ? e.paid : lo(DEPTH+1,e.paid+v.first);
        v.safe+=a.dst==M_LOST ? 0:e.paid;
        if(!j || m_prefer(worst,v)) { worst=v; u.arc=k; }
        u.type=lo(u.type,v.type);
        u.turns=hi(u.turns,v.turns); u.safe=lo(u.safe,v.safe);
        u.length=hi(u.length,v.length); u.uses=hi(u.uses,v.uses);
        u.equips=hi(u.equips,v.equips);
        u.hits=hi(u.hits,v.hits);u.lost=hi(u.lost,v.lost);u.firstHarm=lo(u.firstHarm,v.firstHarm);
        u.first=hi(u.first,v.first);
        u.shields=hi(u.shields,v.shields);
        if(!v.dn) u.fail=lo(u.fail,v.fail+e.paid);
    }
    if(u.dn) u.fail=0;
    u.action=idx;
    return u;
}
__device__ bool m_change(const MValue& a,const MValue& b) {
    // Open cycles have no finite optimal prefix length. Wait for every
    // positive strategy, disproof and escape bit to stabilize. Changes to
    // ordering among unknown leaves cannot invalidate any certificate.
    if (!a.type && !b.type) return false;
    if (a.type<0 && b.type<0) return a.fail!=b.fail;
    return a.type!=b.type || a.turns!=b.turns || a.safe!=b.safe ||
           a.hits!=b.hits || a.lost!=b.lost || a.firstHarm!=b.firstHarm ||
           a.shields!=b.shields || a.length!=b.length || a.uses!=b.uses || a.equips!=b.equips ||
           a.first!=b.first || a.action!=b.action || a.arc!=b.arc ||
           (!a.pn)!=(!b.pn) || (!a.dn)!=(!b.dn) || a.fail!=b.fail;
}
extern "C" __global__ void mirror_reset(MGraph* g) {
    int i=blockIdx.x*blockDim.x+threadIdx.x;
    if(i>=g->r.nodes) return;
    MNode& n=g->node[i];
    n.value[0]=n.value[1]=m_base(M_OPEN);
    // Least fixed point for an optimistic escape. Start expanded OR nodes
    // empty. A closed zero-turn cycle alone cannot be a finite strategy.
    n.tag=n.head<0?3:0;
}
extern "C" __global__ void mirror_backup(MGraph* g,int in) {
    int i=blockIdx.x*blockDim.x+threadIdx.x;
    if (i>=g->r.nodes) return;
    MNode& n=g->node[i];if(n.head<0) return;
    MValue best=m_base(M_OPEN); int pn=M_INF,dn=0,fail=0;
    int exit=0;
    for(int k=n.head;k<n.head+n.count;++k) {
        const MEdge& e=g->edge[k];
        MValue v=m_and(*g,k,in);
        pn=lo(pn,v.pn);dn=m_add(dn,v.dn);fail=hi(fail,v.fail);
        if(k==n.head || m_prefer(v,best)) best=v;
        if(!exit) {
            int ok=1;
            for(int j=0;j<e.count;++j) {
                int to=g->arc[e.first+j].dst;
                if(to==M_LOST || (to>=0 && !(g->node[to].generation& (2<<in)))) {
                    ok=0;break;
                }
            }
            exit|=ok;
        }
    }
    best.pn=pn;best.dn=dn;
    if(!dn) best.fail=fail;
    n.value[1-in]=best;
    n.tag=exit;
    if (m_change(best,n.value[in])) atomicExch(&g->r.changed,1);
    if ((!!(n.generation & (2<<in)))!=exit) atomicExch(&g->r.changedPolicy,1);
}
extern "C" __global__ void mirror_escape(MGraph* g,int in) {
    int i=blockIdx.x*blockDim.x+threadIdx.x;
    if (i>=g->r.nodes) return;
    MNode& n=g->node[i];
    if(in<0) { n.generation=n.head<0?6:0; return; }
    if(n.tag) n.generation|=(2<<in);
}
// A negative certificate uses the optimistic fixed point. Even if every
// unspecified action and observation were a win there is no finite route.
// A safety cutoff is never allowed to stand in for this convergence.
extern "C" __global__ void mirror_read(MGraph* g,int parity,int fixed) {
    MStats& r=g->r;
    const MValue& v=g->node[0].value[parity];
    r.pc=parity;r.pn=v.pn;r.dn=v.dn;
    r.result=v.type;r.worstTurns=v.turns;r.commands=v.length;
    r.shields=v.shields;r.uses=v.uses;r.first=v.first;r.safe=v.safe;r.failedAt=v.fail;
    r.proofTurn=fixed; r.target=v.hits; r.skips=v.lost; r.shortest=v.firstHarm;
    if((fixed || !r.changedPolicy) && !(g->node[0].generation&(2<<parity))) {
        r.dn=0;r.pn=M_INF;r.result=-1;
    }
    if(!fixed && v.type>0) r.result=0;
}

extern "C" __global__ void mirror_zero(MGraph* g) {
    g->r.changed=g->r.changedPolicy=0;
    ++g->r.proofRounds;
}
// Expand a batch of most-proving frontiers. All equally cheap moves are
// retained and disjoint alternatives are added when the minimum is open
// only because a real observation is still missing. Prioritize short AND
// refutations, but leave every sibling on the queue.
extern "C" __global__ void mirror_focus(MGraph* g,int epoch,int level,int widen) {
    int i=blockIdx.x*blockDim.x+threadIdx.x;
    if(i>=g->r.nodes) return;
    MNode& n=g->node[i];
    if (!level) { n.priority=!i?epoch:0; n.generation=!i?0:M_INF; return; }
    if(atomicAdd(&n.generation,0)!=level-1 || n.head<0) return;
    int parity=g->r.pc;
    const MValue& self=n.value[parity];
    if (!self.dn || !self.pn) return;
    int best=M_INF;
    for(int j=n.head;j<n.head+n.count;++j) {
        if(!g->edge[j].count) continue;
        MValue v=m_and(*g,j,parity);
        if(v.dn && v.pn) best=lo(best,v.pn);
    }
    for(int j=n.head;j<n.head+n.count;++j) {
        const MEdge& e=g->edge[j]; if(!e.count) continue;
        MValue v=m_and(*g,j,parity);
        if(!v.pn || !v.dn || v.pn>m_add(best,widen)) continue;
        int least=M_INF;
        for(int k=e.first;k<e.first+e.count;++k) {
            int to=g->arc[k].dst;
            if(to>=0) least=lo(least,g->node[to].value[parity].dn);
        }
        for(int k=e.first;k<e.first+e.count;++k) {
            int to=g->arc[k].dst;
            if(to>=0 && g->node[to].value[parity].dn<=m_add(least,widen)) {
                atomicMin(&g->node[to].generation,level);
                atomicExch(&g->node[to].priority,epoch);
            }
        }
    }
}

// Recheck one concrete public trace before publishing its first command.
// It is an illustration of the closed policy, not a script for the player.
// The next request must observe the actual draw and inventory again.
__device__ __noinline__ bool m_witness(const Input& p,MGraph& g,Plan& z) {
    z={};z.alive=1;z.first_progress=DEPTH+1;
    const MValue& root=g.node[0].value[g.r.pc];
    int index=0;int prev=10001;
    int reveal=0;
    while(index>=0) {
        if (index>=g.r.nodes || z.length>=ACTIONS) return false;
        const MNode& n=g.node[index];
        const MValue& v=n.value[g.r.pc];
        if (v.type<2 || v.action<n.head || v.action>=n.head+n.count || v.length>=prev) return false;
        prev=v.length;
        const MEdge& e=g.edge[v.action];
        if (!e.count || v.arc<e.first || v.arc>=e.first+e.count) return false;
        const MArc& a=g.arc[v.arc];
        MoveCode m=e.move;
        const Board& b=m_board(g,index);
        AoOutcome* out=g.out;
        AoExpansion x={};
        if (m.kind==M_REMOVE) {
            if (!(g.r.capabilities&1) || m_aux(p,b,m,*out,g.r.capabilities)) return false;
            x.count=x.groups=1;
        } else if(m.kind==M_DRINK) x=ao_expand_item(p,b,m.a,out,AO_MAX);
        else x=ao_expand(p,b,m,out,AO_MAX);
        if (!ao_closed(x) || x.count!=e.count) return false;
        AoOutcome& leaf=out[v.arc-e.first];
        if (leaf.scenario!=a.scenario || leaf.observation!=a.reveal || leaf.flags&AO_DEAD ||
            (!g.r.cost && (leaf.flags&AO_HIT)) || leaf.events.revived) return false;
        Board& after=leaf.board;
        if (e.count>1 && !reveal) {
            reveal=z.length+1;
            z.split=reveal; z.span=z.samples=e.count;
            z.scenario_index=leaf.scenario;
        }
        if(m.kind==M_DRINK) {
            if(!z.length && !z.potion) z.potion=m.a;
            else {
                unsigned& bits=z.before[z.length];
                int s=0;for(unsigned t=bits;t;t>>=5) s+=5;
                if (s>=30) return false;
                bool drop=(b.picked_mask&(1<<m.a)) && from_drop(p,z,m.a);
                bits|=(unsigned)(m.a+(drop?16:0))<<s;
                if (drop && !z.secondary) { z.secondary=m.a;z.secondary_at=z.length+1; }
            }
            z.potion_healing+=after.units[0].hp-b.units[0].hp;
        } else if (m.kind==M_REMOVE) {
            z.actions[z.length++]=m;
        } else {
            record_move(z,after,m,leaf.events,DEPTH,true);
        }
        m_clean(after);
        if(a.dst>=0 && !identical_position(after,m_board(g,a.dst))) return false;
        if (a.dst<0) {
            if (a.dst==M_WON && !after.won) return false;
            if (a.dst==M_BOUND && !after.wave_landed) return false;
            if(a.dst!=M_WON && a.dst!=M_BOUND) return false;
            z.score+=position(after)-3*z.turns+16*after.units[0].hp;
            z.readiness=readiness(after);
        }
        index=a.dst;
    }
    if (!z.length || !z.alive || z.hits>root.hits || z.lost>root.lost ||
        root.hits>g.r.cost || z.revived || (!g.r.cost && root.lost)) return false;
    z.hits=root.hits; z.lost=root.lost;
    z.horizon=g.r.limit; z.samples=hi(1,z.samples);
    z.shield_breaks=root.shields;
    z.complete=root.type==3;
    if(!z.complete) {z.boundary=1;z.model_unknown|=1;}
    return true;
}
__device__ int m_promote(const Output& o,const MValue& v,const Plan& a) {
    const Plan& b=o.best;
    if(v.hits || v.lost) {
        if(!b.alive || b.revived) return 8;
        if(b.hits<0 || !b.hits || !b.lost || solved_unhurt(b)) return 0;
        if(v.hits!=b.hits) return v.hits<b.hits ? 9:0;
        if(v.lost!=b.lost) return v.lost<b.lost ? 10:0;
        if(v.shields!=b.shield_breaks) return v.shields<b.shield_breaks ? 11:0;
        if(b.complete && v.type!=3) return 0;
        if(o.hybrid.idle>=DEPTH-1 && makes_progress(b) && b.first_progress<v.first) return 0;
        if(v.type==3 && !b.complete) return 12;
        if(b.first_hits>0 && v.firstHarm>1 && v.turns<=b.turns) return 13;
        return v.turns<b.turns && (b.complete || b.boundary)?14:0;
    }
    if(v.type==3 && !solved_unhurt(b)) return 1;
    if(v.type==2 && solved_unhurt(b)) return 0;
    if(!b.alive || b.lost || b.revived || b.hits>0) return 2;
    if (o.hybrid.idle>=DEPTH-1 && v.first>hi(1,o.hybrid.remaining) &&
        v.shields>=b.shield_breaks && makes_progress(b) && b.first_progress<v.first) return 0;
    if(v.type==2 && !b.boundary && !b.urgent && !b.reply_partial && !b.model_unknown) return 0;
    if(b.shield_breaks!=v.shields) return b.shield_breaks>v.shields?3:0;
    if(b.uses!=v.uses && b.turns==v.turns) return b.uses>v.uses?4:0;
    if(b.turns!=v.turns) return b.turns>v.turns?5:0;
    if(b.split && b.reply_partial) return 6;
    if(v.type==3 && command_count(b)>v.length) return 7;
    if(v.type==3 && command_count(b)==v.length && equip_count(b)>v.equips) return 15;
    return 0;
}
extern "C" __global__ void mirror_publish(const Request* q,MGraph* g,Output* o,Journal* h) {
    MStats& r=g->r;
    if (r.result<2 || !r.proofTurn) return;
    const MValue& v=g->node[0].value[r.pc];
    Plan z={};
    if (!m_witness(q->data,*g,z)) {r.checked=-1;return;}
    r.checked=1;r.selected=v.action;r.split=z.split;r.sample=z.samples;
    int why=m_promote(*o,v,z);
    if(!why) return;
    r.switchReason=why;
    r.adopted=1;
    o->runner=o->best;o->best=z;
    if (q->seq>=0) {
        h->n_alternatives=0;h->previous.length=0;
        bool old_format=!z.split;
        for(int j=0;j<z.length;++j) if(z.actions[j].kind==M_REMOVE) old_format=false;
        if(old_format && makes_progress(z)) h->previous=z;
        h->potion_count=z.potion && z.potion<DICE?(q->held_count>>((z.potion-1)*4))&15:0;
    }
}
