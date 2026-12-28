// A self-contained device search. Host code marshals the board and reads back the choice.
// SIDESTEP_SLOTS bounds storage. The request sets the search width.
#ifndef SIDESTEP_SLOTS
#define SIDESTEP_SLOTS 4096
#endif
enum { CELLS = 12, UNITS = 13, TILES = 10, RANGE = 24, ARENA_EFFECTS = 16, STACK = 3,
       DEPTH = 24, MAIN_LIMIT = 16, ACTIONS = 2 * DEPTH, ROUTES = SIDESTEP_SLOTS,
       LIMIT = ROUTES, HASH = 2*ROUTES, ROUND_HASH = 4*ROUTES };
static_assert((HASH & (HASH-1))==0 && HASH>=2*LIMIT, "invalid route table size");
static_assert(ROUTES>=4096 && (ROUTES & (ROUTES-1))==0, "invalid search storage");
enum Move { WAIT, LEFT, RIGHT, FLIP, LOAD, FIRE, FACE_LEFT, FACE_RIGHT, UNQUEUE };
enum AttackKind { UNKNOWN, DIRECT, CHARGE, BACK_CHARGE, DASH, SHADOW_DASH, BACK_SHADOW_DASH,
    HAMMER, SMOKE, BO, SHADOW_KAMA, TURN, SAI, CROSSBOW, PATIENCE, LIGHTNING, SCAR,
    SUISEI, MIRROR, ORIGIN, TOSS, HOOK, CURSE_TILE, SUMMON, SHIELD_TILE, BARRICADE_TILE, DRAGON,
    TANEGASHIMA, TESSEN, HOOKBLADE, KUNAI, SIGNATURE, TRAP_TILE, BOMB_TILE, ALLIED_SHIELD,
    BOSS_SWAP, MIRROR_COPY, MAKU_TILE, WAVE_LEFT, WAVE_RIGHT, BARRAGE, EXPLOSION, NONLETHAL,
    CHAKRAM, KI_PUSH, MON, THORNS_TILE, TRIAD, PULSE, TWIN_DRAW,
    // Keep the expansion entries in the same order as the host encoder.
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
    HEAVY_ELITE = 8192, WEAPONS_EXPANDED = 16384, UNKNOWN_COPY_PROFILE = 32768,
    FUMIKO_CLOCK = 1<<27, PROGENY_WAIT = 1<<28, ALLOW_UNQUEUE = 1<<29 };
enum Special { SWAP, SHOVE, THROW, PHASE, SWAP_TOSS, SHARP_TURN, ONI_LEAP, NO_SPECIAL };
enum Potion { NONE, HEAL, COOL, MASS_POISON, MASS_CURSE, SHIELD, REFLECT, FREEZE, DICE };
// Reserve space for each queue replacement and ordered attack.
enum { MAX_FIRST = 4 + STACK + TILES * (STACK + 1) + TILES * (TILES - 1) * (TILES - 1),
       POTION_ARMS = DICE + 1 };
// A bonus consumable is observed only after the current dose is submitted.
enum { PENDING_ITEM_DRAW = 1 << 10 };
// Pack first-turn risks in descending priority.
enum { DICE_OUTCOME_LIMIT = 1024, INJURY_RISK = 256, REVIVAL_RISK = INJURY_RISK * 1024,
       DEATH_RISK = REVIVAL_RISK * 2, UNKNOWN_RISK = REVIVAL_RISK * 4 };
enum Template { U_UNKNOWN, U_KATANA, U_SPEAR, U_SWIRL, U_ARROW, U_VOLLEY, U_CHARGE, U_HOOK,
    U_SHURIKEN, U_SMOKE, U_CURSE, U_SUMMON, U_EARTH, U_DASH, U_DRAGON, U_BACK_CHARGE, U_SHIELD, U_ALLIED_SHIELD,
    U_COPY_MIRROR, U_UNKNOWN_COPY, U_BOSS_SWAP, U_EXPLOSION, U_ORIGIN, U_TESSEN, U_TURN,
    U_HAMMER, U_TOSS, U_BARRICADE, U_PATIENCE, U_MIRROR, U_BOMB, U_WAVE_LEFT, U_WAVE_RIGHT,
    U_MAKU, U_BARRAGE, U_NAGIBOKU, U_TRIAD, U_PULSE, U_TETSUBO, U_TWIN_DRAW, U_SHADOW_DASH, U_KUNAI, U_SUISEI, U_KAMA, U_COUNT };

struct Attack { int kind, value, first, direction, effect, target, count, offsets[RANGE]; unsigned reach; };
struct Shot { int id, value, target, effect; };
enum { FREE_BLADE = 2, FRESH_FREE_COPY = -2 };
// Track the physical copy in flight.
enum { CHAKRAM_IN_FLIGHT = -3 };
struct Tile { Shot shot; int charge, cooldown, free_play, base; };
// The upper guard bits hold the tile index plus one.
enum { GUARD_TONFA = 1, GUARD_FROST = 2 };
struct Unit {
    int kind, cell, facing, hp, maximum, flags, action, shield, curse, poison, ice;
    int count, next, last, ai_wait, ai_full, moved, first_turn;
    int pattern, previous_pattern, ai_count, ai_act, ai_flag, phase, retaliation, retaliation_effect;
    int stun, burn, blind, guard, counter, counter_effect;
    // Keep actor metadata attached during swaps and compaction.
    unsigned char source, summons;
    signed char copied, summon_cursor;
    Shot queue[STACK];
};
struct Trap { int cell, damage, effect, caltrop; };
// Owner indices are -1 for no source, 0 for the hero and positive for enemies.
// A delayed effect may outlive its source.
enum { RETIRED_ENEMY = -2 };
// Values below -2 encode the retired source cell.
__device__ int retired_owner(const Unit& u) {
    if (u.flags & INANIMATE) return -1;
    return u.cell<0 || u.cell>=CELLS ? RETIRED_ENEMY : RETIRED_ENEMY-1-u.cell;
}
struct Hazard { int damage, heals_boss, count, effect, arrows, owner; unsigned long long groups[CELLS]; };
struct Living {
    int enabled,waves_entered,spawned,trials,streak,coins,items,simulated_loot;
    float elite[4]; int drop_counts[3]; float item_mass[3][9];
    int last_item,expected,consumed; unsigned loot_seed;
    int act,minions,sato_hp,sato_max,sato_flags,sato_ice,sato_poison,sato_curse,sato_shield;
    int phase_cell,phase_traits,curtain,transitions;
};
struct SpawnWave { int duration,size,flags; unsigned char members[12]; };
struct SummonSequence { int mode,size,harder,interval,fast; unsigned char members[12],alternate[12]; };
struct Species { unsigned char flags,traits,hp[6]; };
struct Theatre { int hero,boss,size,slots[5]; };
struct Duel {
    int count,remaining,cap,evasive,elite_mode,loot_mode,bonus,convert;
    float rates[3],target[3],factor[5],elite_base[4],item_base[3][9],coin_rate,variance;
    Species species[38]; SpawnWave waves[8]; SummonSequence summons[13];
    int phase_pool,phase_hp,finals,warden; Theatre acts[9];
};
struct Board {
    Unit units[UNITS];
    Tile tiles[TILES];
    Trap traps[ARENA_EFFECTS];
    Hazard hazards[ARENA_EFFECTS];
    int count, cells, tiles_count, queued, queue[STACK];
    int special, swap_charge, swap_cooldown, two_way, shadow;
    int wave, held, last, won, wave_landed;
    int boosted, potions, trap_count, hazard_count, lights, relit, previous_hp, invalid, free_flip_used;
    int feather, coins;
    int scenario, chance_count, chance_span, first_span, unknown;
    int stock[9], drops[48], drop_count, bag_slots, bag_count, collected, picked_mask, uncertain_loot;
    int first_item, first_cell, acquired_value, opened_slot, spent_value, trade, consumptions, smoke_mask, statue_mode, statue_space;
    int copy_slot, copy_weight;
    unsigned stream;
    int latent, draws, rejected, sampled;
    unsigned char ages[8][12];
    signed char previous[8];
    Living living;
};
struct DrawPool { int base[12], tiles[12], repeat, mask; };
struct Input {
    Board board;
    Attack defs[96];
    int standard[U_COUNT], kinds[96];
    int sniper, close, backstab, mono, dynamic, friendly, collision, swap_damage, swap_poison;
    int reactive, triple, recharge, kobushi, chilling_combo, curse_combo, curse_swap, free_flip, overflow_guard;
    int central, chilling_blood, iron_skin, karma, mindfulness, mechanical_fixes, last_sato_tile;
    int pool_count,intent_pools; DrawPool pools[8];
    Duel duel;
    int reserve_items;
};
struct MoveCode { int kind, a, b, c; };
struct Events {
    int lost, damage, kills, shields, exact, streak, heal, wasted, reload;
    int pending_ice, pending_curse, ice_picks, curse_picks, shield_breaks, revived, hero_tile, special_used, attack_id, blocked, hits;
};
// Radix exceeds all commands in a path, including up to six doses per move.
// Zero denotes no witnessed progress. Every actual command costs at least one.
enum { TURN_COST = 512, NO_PROGRESS = (DEPTH+2)*TURN_COST };
static_assert(ACTIONS*7+1<TURN_COST,"progress rank includes free commands");
// A chance group may end at different observations on different branches.
enum Observation { NEXT_WAVE=1, NEW_LIGHTS=2 };
struct Plan { MoveCode actions[ACTIONS]; int length, potion, lost, first_lost, clear, alive, score, shield_breaks,
                                        first_shield_breaks, revived, root, special_steps, special_high, progress, first_progress, continued, statue_value, statue_fell;
    int hits, first_hits, turns, uses, split, span, horizon, boundary, model_unknown, urgent, readiness, complete, samples, scenario_index;
    int collected, pickup_mask, pickup_at, pickup_cell, pickup_type, secondary, secondary_at, trade, stock_gain, first_pickups, potion_healing;
    int response, reply_partial, first_revived;
    // This slot also identifies the first observable split during generation.
    int mass;
    union { int clean_mass; unsigned reveal; };
    union { int hit_mass; int draw_mass; };
    int lost_mass, enemy_mass;
    int observed_draws,hidden_retries,sampled_events,spawn_count,wave_count,spawn_trials,projected_coins,projected_items;
    // Each five-bit entry includes a projected pickup flag. Commit one item per request.
    unsigned before[ACTIONS];
    // Include free submissions when taking command and load maxima across outcomes.
    int policy_commands,policy_equips;
    // Earliest useful prefix before a dose, shortest covered nonterminal branch.
    int delay,covered;
    int arrival,first_kill;
    // Rechecked deterministic prefix. Spending still requires independent
    // authorization against a full no-item control in this request.
    int checkpoint;
    // Consecutive paid turns without a hit or hidden effect. Boss progress
    // requires a separate, confirmed reply after the damaging command.
    int safe_paid, boss_damage, boss_at, boss_reply, boss_pending, pending_at, boss_threat;
    int intact, dose_at, first_paid;
    // Every outcome reached the next ordinary wave, before placement.
    // clear additionally requires no enemies left on the current board.
    int wave_ready;
    // Command positions, including free queue edits. A command can cause several hits.
    unsigned hurt_low, hurt_high;
};
struct Opening { MoveCode first; int seconds; };
struct Openings { Opening items[MAX_FIRST]; int count, pairs; };
// Count rescue edges separately from rollouts.
struct RiskReport {
    int cause, roots, attempts, completed, depth, kept, discarded, uncertain, improved;
    int initial_alive, initial_hits, initial_lost, initial_shields, initial_revived, initial_uses;
    int initial_first_lost, initial_first_shields, wait_lost, wait_shields, peak, paired, width, replayed;
};
struct ExtraReport {
    int flags, next_due, delayed, elite, cutoff, checked;
    int draws, draw_roots, draw_warnings, draw_trials, draw_partial;
    int first_budget, first_attempts, batches, bonus_unique, bonus_adopted;
};
struct HybridReport {
    int tier, requested, nominal, idle, remaining, warm, checked, warm_lanes;
    int edges, selected, retained, merged, dominated, bounded, skipped, overflow, stochastic, invalid, avoided, unknown;
    int prefix_actions, prefix_paid, truncated_at, lost_at, deepest_turns, max_nodes;
    int short_edges, mid_edges, long_edges, potion_pairs, stalled_guard;
    int recovered, gaps, full_frontiers, triple_moves, big_moves;
};
enum SelectionReason {
    SAVE_ITEM, PREVENT_DAMAGE, PREVENT_DEATH, PREVENT_REVIVAL, LOCAL_SURVIVAL, REROLL_SURVIVAL, PROTECT_WINDOW, BLOCK_IMPACT
};
enum SearchStop { SEARCH_MORE, FOLLOW_SEQUENCE, FOLLOW_ROUTE };
struct Selection {
    int zero_target, mixed_target, review_target, zero_routes, mixed_routes;
    int reason, immediate, emergency, omissions, delays, action_limit, dose_limit, partial_groups, dice_reserved;
    int bound, replay_status, advancing, stop, zero_intact;
    int opening_routes, one_change_routes, two_change_routes, item_changes, forced_hit, impact_steps;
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
    Plan certified, baseline, relief;
    Selection selection;
    Plan plans[LIMIT];
    int table[HASH], pair_table[HASH], roots_seen[MAX_FIRST * POTION_ARMS];
};


__device__ int lo(int a, int b) { return a < b ? a : b; }
__device__ int hi(int a, int b) { return a > b ? a : b; }
__device__ int mag(int a) { return a < 0 ? -a : a; }
// A zero stream disables sampling in observations, probes and proofs.
__device__ unsigned simulation_word(Board& b) {
    unsigned x=(b.stream+=0x9e3779b9u);
    if (!b.stream) ++b.stream;
    x=(x^(x>>16))*0x7feb352du;
    x=(x^(x>>15))*0x846ca68bu;
    return x^(x>>16);
}
__device__ double simulation_unit(Board& b) {
    return (simulation_word(b)+0.5)*(1.0/4294967296.0);
}
__device__ int simulation_index(Board& b,int count) {
    return (int)(((unsigned long long)simulation_word(b)*(unsigned)count)>>32);
}
__device__ bool inside(const Board& b, int c) { return c >= 0 && c < b.cells; }
__device__ bool named(const Input& p, int attack, int standard) {
    return attack >= 0 && p.kinds[attack] == p.kinds[p.standard[standard]];
}
__device__ bool on_board(const Unit& u) { return u.hp > 0 && !(u.flags & (HOVERING|PROGENY_WAIT)); }
__device__ int at(const Board& b, int c) {
    for (int i = 0; i < b.count; ++i) if (on_board(b.units[i]) && b.units[i].cell == c) return i;
    return -1;
}
__device__ bool movable(const Board& b, int i) { return i >= 0 && !(b.units[i].flags & HEAVY); }
__device__ bool friendly_object(const Unit& u) { return u.kind == THORNS || (u.flags & PLAYER_WALL); }
__device__ bool protected_wall(const Board& b, const Unit& u) {
    return (u.flags & PLAYER_WALL) || (u.kind == WALL && (b.units[0].flags & WEAPONS_EXPANDED));
}
// Moving behind a Baru barricade is legal. Use the hazard only as an ordering hint.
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
// A range miss excludes only this direct strike on the current board.
// Do not skip the rest of a volley, movement, hazards or status processing.
__device__ bool range_possible(const Unit& actor,const Attack& a,int cell) {
    if (!a.reach || (actor.facing!=1 && actor.facing!=-1)) return true;
    int bit=CELLS-1+(cell-actor.cell)*actor.facing;
    return (unsigned)bit<2*CELLS-1 && (a.reach&(1u<<bit));
}
__device__ int targets(const Board& b, int who, const Attack& a, int* out) {
    const Unit& actor=b.units[who];
    if ((a.reach&(1u<<(2*CELLS))) && a.count>=3 && (actor.facing==1 || actor.facing==-1)) {
        // Only for exactly [1,...,n] with first-target blocking. Stable
        // actor order also preserves at() when two entities share a cell.
        int nearest=a.count+1, found=-1;
        for (int i=0;i<b.count;++i) {
            const Unit& u=b.units[i];
            int delta=(u.cell-actor.cell)*actor.facing;
            if (delta>0 && delta<nearest && on_board(u)) { nearest=delta; found=i; }
        }
        if (found<0) return 0;
        out[0]=found;
        return 1;
    }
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
// Use the worst plausible hit for an unresolved attack.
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
// Close all eligible outcomes before comparing a group.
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
    if (protected_wall(b, enemy)) return; // An immune target still consumes a draw.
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
    unit.copied=unit.summon_cursor=-1;
    b.units[b.count++] = unit;
}
// Resolve pending spawns between strikes. Only visit newly appended actors.
__device__ void arrive_progeny(Board& b, int first, bool timing_uncertain=false) {
    for (int i=first; i<b.count; ++i) {
        Unit& u=b.units[i];
        if (!(u.flags & PROGENY_WAIT) || u.hp<=0) continue;
        if (timing_uncertain) b.unknown|=4;
        if (at(b,u.cell)>=0) {
            // Conflicting occupants require a fresh observation.
            u.hp=0;
            b.unknown|=4;
            b.wave_landed=1;
        }
        u.flags&=~PROGENY_WAIT;
    }
}
// Confirm the inventory after movement before committing an item.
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
// Reserve the unused item bit for uncertain contact along the path.
enum { POSSIBLE_CONTACT = 1 << NONE };
__device__ void ground_path(Board& b,int start,int end,int via=-1) {
    if (!b.drop_count || b.bag_count>=b.bag_slots || (b.uncertain_loot&POSSIBLE_CONTACT)) return;
    int left=lo(start,end),right=hi(start,end);
    if (via>=0) { left=lo(left,via); right=hi(right,via); }
    if (right-left<=1) return;
    for (int j=0;j<b.drop_count;++j) {
        int code=b.drops[j],cell=code&15;
        if (code>0 && ((left<cell && cell<right) || (cell==via && via!=start && via!=end))) {
            b.unknown|=64;
            b.uncertain_loot|=POSSIBLE_CONTACT;
            return;
        }
    }
}
__device__ void collect_here(Board& b) {
    if (!b.drop_count || b.units[0].hp<=0 || b.bag_count>=b.bag_slots || (b.uncertain_loot&POSSIBLE_CONTACT)) return;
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
        // A contested final slot leaves the collected type uncertain.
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
            b.opened_slot=-type; // The replacement is still held.
        }
    }
}
__device__ int pickup_goal(const Board& b,int lane) {
    if (!b.drop_count || b.bag_count>=b.bag_slots || (b.uncertain_loot&POSSIBLE_CONTACT)) return 0;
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
    if (after.uncertain_loot&POSSIBLE_CONTACT) return 0;
    if (after.bag_slots<=after.bag_count) return -60;
    int delta=target_distance(before,seek)-target_distance(after,seek);
    return 96*delta;
}

// Projected rewards cannot be spent.
__device__ int possible_item(const Input& p,Board& b,int group) {
    Living& l=b.living;
    float total=0.f;
    for(int j=1;j<=DICE;++j) total+=l.item_mass[group][j];
    if(!(total>0.f)) return 0;
    double ticket=simulation_unit(b)*total;
    int selected=0;
    for(int j=1;j<=DICE;++j) {
        if(l.item_mass[group][j]>0) selected=j;
        ticket-=l.item_mass[group][j]; if(ticket<0.) break;
    }
    if(!selected) return 0;
    for(int j=1;j<=DICE;++j)
        l.item_mass[group][j]=(j==selected?p.duel.item_base[group][j]:
                              l.item_mass[group][j]*p.duel.factor[group+2]);
    return selected;
}
__device__ void shadow_pickup(Board& b,int cell,int item) {
    if(!item) return;
    Living& l=b.living;
    ++l.items;
    l.last_item=item;
    l.simulated_loot|=1<<cell;
}
__device__ int trophy(int kind) {
    switch(kind) {
    case DAISUKE: case BARU: case HIDEYOSHI: case IEYASU: case IWAO: case NOBUNAGA: case REI: return 10;
    case KOWA: case STATUE: case SATO: case FUMIKO: return 5;
    case TWIN_MAIN: case TWIN_SIDE: return 3;
    default:return 0;
    }
}
__device__ __noinline__ void project_loot(const Input& p,Board& b,const Unit& u,bool combo) {
    const Duel& d=p.duel;
    Living& l=b.living;
    int cell=u.cell;
    if(!inside(b,cell)) return;
    l.coins+=trophy(u.kind);
    if(u.kind==SHOGUN_SUMMONER) shadow_pickup(b,cell,SHIELD);
    if(combo && (d.bonus&2) && (d.loot_mode&2) && simulation_index(b,5)==0)
        shadow_pickup(b,cell,possible_item(p,b,2));
    if(u.summons!=2) return;
    if(combo && (d.bonus&1)) ++l.coins;
    if(d.loot_mode&1) {
        l.coins+=simulation_unit(b)<d.coin_rate;
        l.expected+=(int)(256.f*d.coin_rate);
    }
    if(!(d.loot_mode&2) || (l.simulated_loot&(1<<cell))) return;
    for(int j=0;j<b.drop_count;++j)
        if(b.drops[j]>0 && (b.drops[j]&15)==cell) return;
    float left=1.f;
    int chosen=-1;
    for(int j=0;j<3;++j) {
        float delta=l.drop_counts[j]-d.target[j];
        if(d.target[j]>0.f) delta/=d.target[j];
        float chance=d.rates[j]/(1.f+__expf(delta/d.variance));
        if(!j && !b.stock[HEAL] && b.units[0].hp<b.units[0].maximum/2) chance*=1.5f;
        if(chance>1.f) chance=1.f;
        // Expected pickup value only breaks ties.
        int value=!j && b.stock[HEAL]>=2?d.convert:
            b.bag_count>=b.bag_slots?0:(j?4:6);
        l.expected+=(int)(256.f*left*chance*value);
        left*=1.f-chance;
        if(chosen<0 && simulation_unit(b)<chance) chosen=j;
    }
    if(chosen<0) return;
    ++l.drop_counts[chosen];
    if(!chosen && b.stock[HEAL]>=2) l.coins+=d.convert;
    else shadow_pickup(b,cell,possible_item(p,b,chosen));
}
__device__ void sample_loot(const Input& p,Board& b,const Unit& u,bool combo) {
    if(!b.stream || !b.living.enabled) return;
    unsigned parent=b.stream;
    if(!b.living.loot_seed) b.living.loot_seed=(parent^0xc6ef3720u)|1u;
    b.stream=b.living.loot_seed;
    project_loot(p,b,u,combo);
    b.living.loot_seed=b.stream;
    b.stream=parent;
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
__device__ void shockwave_at(const Input& p, Board& b, int to, int origin, Events& e);
__device__ void hit(const Input& p, Board& b, int who, int to, int power, int start,
                    bool directional, bool collision, bool mono, Events& e, bool nonlethal = false, bool axe_object = false, bool synergy = true);
// Release the cell before processing a chain reaction.
__device__ void explode_warden(const Input& p, Board& b, int who, Events& e) {
    const Unit& warden = b.units[who];
    if (warden.kind != WARDEN || warden.first_turn) return;
    for (int d = -1; d <= 1; d += 2) {
        int adjacent = at(b, warden.cell + d);
        if (adjacent >= 0) hit(p, b, who, adjacent, 2, warden.cell, false, false, false, e);
    }
}
// Exclude only the physical copy in flight.
__device__ void charge_chakrams(const Input& p, Board& b, const Events& e, int deaths) {
    for (int i = 0; i < b.tiles_count; ++i) {
        Shot& tile = b.tiles[i].shot;
        if (e.hero_tile != i + 1 && p.defs[tile.id].kind == CHAKRAM) tile.value = lo(9, tile.value + deaths);
    }
    for (int i = 1; i < b.count; ++i) {
        Unit& owner = b.units[i];
        if (owner.hp <= 0 || (owner.kind != SATO && owner.kind != KABUKAI)) continue;
        for (int k = 0; k < owner.count; ++k) {
            Shot& tile = owner.queue[k];
            if (p.defs[tile.id].kind == CHAKRAM && tile.target != CHAKRAM_IN_FLIGHT)
                tile.value = lo(9, tile.value + deaths);
        }
    }
}
// Shared HP updates use normal death handling without a second attack.
__device__ void enemy_died(const Input& p, Board& b, const Unit& target, Events& e, bool scores_as_enemy) {
    if (scores_as_enemy) ++e.kills;
    if (!(target.flags & INANIMATE)) {
        ++e.streak;
        // The active volley accounts for its current tile separately.
        if (p.kobushi && e.streak>=2 && !e.hero_tile) {
            int in_queue=0;
            for (int k=0;k<b.queued;++k) in_queue|=1<<b.queue[k];
            for (int j=0;j<b.tiles_count;++j) if (!(in_queue&(1<<j)))
                b.tiles[j].charge=b.tiles[j].cooldown;
        }
        if (p.triple && e.streak >= 3) e.heal += heal_hero(p, b, 1);
        if (e.streak >= 2) {
            if (p.curse_combo == 2) combo_status(b, false, e.pending_curse, e.curse_picks);
            if (p.chilling_combo) combo_status(b, true, e.pending_ice, e.ice_picks);
            if (p.curse_combo == 1) combo_status(b, false, e.pending_curse, e.curse_picks);
        }
    }
    // Apply combo changes before evaluating drops.
    if (b.living.enabled)
        sample_loot(p, b, target, e.streak >= 2 && !(target.flags & INANIMATE));
    int deaths = 1;
    bool other_enemy = false;
    for (int i = 1; i < b.count; ++i)
        other_enemy |= on_board(b.units[i]) && !friendly_object(b.units[i]);
    // Count each removal once and exclude forced cleanup from the streak.
    if (!other_enemy) for (int i = 1; i < b.count; ++i) {
        Unit& object = b.units[i];
        if (!on_board(object) || !friendly_object(object)) continue;
        object.hp = 0;
        ++deaths;
    }
    charge_chakrams(p, b, e, deaths);
    if (target.flags & CORRUPTED_ELITE) {
        spawn(b,PROGENY,target.cell,1,FREEZABLE|PROGENY_WAIT);
        if(!b.invalid) b.units[b.count-1].summons=2;
    }
}
__device__ void end_boss(const Input& p, Board& b, Events& e) {
    b.won = 1;
    for (int i = 1; i < b.count; ++i) {
        Unit& enemy = b.units[i];
        if (enemy.hp <= 0) continue; // Include earlier chain reactions.
        if (!(enemy.flags & (BOSS | INANIMATE)) &&
            enemy.kind != SWAPPER && enemy.kind != SHOGUN_SUMMONER &&
            !(b.statue_mode && enemy.kind == SUMMONER)) {
            ++e.kills;
            e.damage += enemy.hp;
        }
        enemy.hp = 0;
        charge_chakrams(p, b, e, 1);
        explode_warden(p, b, i, e);
    }
}
__device__ bool in_darkness(const Board& b,const Unit& u) {
    return u.kind==NOBUNAGA && b.lights>=0 && !(b.lights & (1<<u.cell));
}
// A lit target always takes the ordinary hit, even with immunity to ice.
// A dark target may still receive a status or pass a shockwave along.
__device__ bool ineffective_in_darkness(const Board& b,const Unit& u,int effect) {
    if (!in_darkness(b,u)) return false;
    switch (effect) {
    case CURSE: return u.curse!=0;
    case POISON: return u.poison==3;
    case ICE: return !(u.flags&FREEZABLE);
    case BURN: return u.burn==3 && !u.ice;
    case SHOCKWAVE: return at(b,u.cell-1)<=0 && at(b,u.cell+1)<=0;
    default: return true;
    }
}
__device__ void apply_hit(const Input& p, Board& b, int who, int to, int power, int start,
                          bool directional, bool collision, bool mono, Events& e, bool nonlethal, bool axe_object, bool synergy) {
    Unit& target = b.units[to];
    if (target.hp <= 0) return;
    if (target.kind==NOBUNAGA && b.lights<0) { b.unknown|=128; return; }
    if (in_darkness(b,target)) return;
    // A guarded hit may still apply effects.
    bool miss = who > 0 && b.units[who].blind && !collision && e.attack_id > 0 && b.units[who].hp > 0;
    // Only a physical collision supplies a contact direction.
    bool contact=collision && start<0;
    int incoming=contact ? -1-start : who;
    if (target.guard && incoming>=0 && (contact || (!collision && e.attack_id && b.units[incoming].hp>0))) {
        bool counter = !contact && e.attack_id < 0;
        int id = contact ? p.standard[U_TURN] : e.attack_id-1;
        int kind = contact ? TURN : counter ? TONFA : p.defs[id].kind;
        bool overhead = named(p, id, U_VOLLEY) || kind == TRIAD || kind == SCAR || kind == SKY_SHOT;
        bool adjacent = b.units[incoming].cell == target.cell + target.facing;
        bool swap = kind == SMOKE;
        int origin = swap || kind == SHADOW_DASH || kind == BACK_SHADOW_DASH ? start : b.units[incoming].cell;
        int recipient = swap ? b.units[incoming].cell : target.cell;
        if (overhead || (origin - recipient) * target.facing > 0) {
            if ((target.guard & GUARD_TONFA) && (!miss || (adjacent && power > 0))) {
                int source = target.guard >> 2;
                target.guard &= GUARD_FROST;
                if (!miss && power > 0 && !target.shield && !target.guard) target.curse = 0;
                if (adjacent && !counter) {
                    int original = e.attack_id, precise = e.exact;
                    e.attack_id = -1; // Prevent recursive counters.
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
    // Count contact before a later effect changes net HP loss.
    if (to == 0 && !target.shield) ++e.hits;
    if (to == 0 && !target.shield && incoming > 0 && p.karma && power > 0) {
        // Preserve the collision flag on reflected hits.
        hit(p, b, -1, incoming, power+(contact ? p.collision : 0), 0, false, collision, false, e, nonlethal);
        if (target.hp <= 0) return;
    }
    // Resolve the full hit while excluding scripted removals from progress.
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
    } else if (to > 0 && !collision && !(target.flags & INANIMATE) &&
               (who <= RETIRED_ENEMY || (who > 0 && !(b.units[who].flags & INANIMATE)))) power += p.friendly;
    if (to == 0 && p.iron_skin && power > 1) --power;
    if (target.curse && power > 0) {
        power *= 2;
        target.curse = 0;
    }
    if (nonlethal) power = lo(power, target.hp - 1);
    // Keep the active tile associated with indirect kills.
    if ((who == 0 || e.hero_tile) && power == target.hp) ++e.exact;
    if (axe_object) power = hi(power, target.hp);
    int damage = lo(target.hp, power);
    target.hp -= damage;
    if (to == 0) {
        e.lost += damage;
        // Record damage before revival.
        if (damage && (target.hp > 0 || b.feather)) {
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
    if (target.kind == TWIN_SIDE && damage > 0) {
        for (int i = 1; i < b.count; ++i) {
            Unit& main = b.units[i];
            if (main.kind != TWIN_MAIN || main.hp <= 0) continue;
            main.hp = hi(0, main.hp - damage);
            if (!main.hp) {
                enemy_died(p,b,main,e,true);
                // Linked deaths may have already removed this unit.
                if (!target.hp) charge_chakrams(p,b,e,1);
                end_boss(p,b,e);
                return;
            }
            break;
        }
    }
    if (target.hp > 0) {
        if (damage && (target.flags & REACTIVE)) { target.guard &= ~GUARD_FROST; target.shield = 1; }
        return;
    }
    enemy_died(p,b,target,e,scores_as_enemy);
    if (target.kind == TWIN_SIDE) return;
    if (target.kind == SHOGUN_ONE) {
        // Defer phase changes until pending effects have resolved.
        b.unknown|=16;
        bool follow=b.stream && p.duel.phase_pool && b.living.enabled;
        if(follow) {
            b.living.phase_cell=(target.cell+1)*target.facing;
            b.living.phase_traits=target.flags&CORRUPTED;
        } else b.wave_landed=1;
        int count=b.count;
        for(int i=1;i<count;++i) {
            Unit& retired=b.units[i];
            if(retired.hp<=0 || (retired.flags&BOSS)) continue;
            retired.hp=0;
            charge_chakrams(p,b,e,1);
            if(follow) sample_loot(p,b,retired,false);
            explode_warden(p,b,i,e);
            if(follow && (retired.flags&CORRUPTED_ELITE)) {
                spawn(b,PROGENY,retired.cell,1,FREEZABLE);
                if(!b.invalid) b.units[b.count-1].summons=2;
            }
        }
    } else if (target.flags & BOSS) end_boss(p, b, e);
    if (damage) explode_warden(p, b, to, e);
}
__device__ void hit(const Input& p, Board& b, int who, int to, int power, int start,
                    bool directional, bool collision, bool mono, Events& e, bool nonlethal, bool axe_object, bool synergy) {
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
    } else if (who < RETIRED_ENEMY && target.kind == THORNS && target.hp > 0) {
        retaliate = mag((RETIRED_ENEMY-1-who) - target.cell) == 1;
    }
    apply_hit(p, b, who, to, power, start, directional, collision, mono, e, nonlethal, axe_object, synergy);
    if (!retaliate) return;
    if (who > 0 && b.units[who].hp > 0) {
        hit(p, b, -1, who, target.retaliation, 0, false, false, false, e);
        hit_effect(p, b, -1, who, target.retaliation_effect, e);
    } else if (target.retaliation_effect == SHOCKWAVE) {
        // A replacement occupant cannot inherit the source's retaliation.
        int origin=who>0 ? b.units[who].cell : RETIRED_ENEMY-1-who;
        shockwave_at(p,b,-1,origin,e);
    }
}
// Keep both collision participants available for reactions.
__device__ void collision_pair(const Input& p, Board& b, int flying, int obstacle, Events& e,
                               bool mono, int hero_origin, bool recoil=false) {
    for (int k=0; k<2; ++k) {
        int from=k ? obstacle : flying, to=k ? flying : obstacle;
        if (b.units[to].hp<=0) continue;
        int power=1+(to ? p.collision : 0);
        if (!from && !recoil) {
            power+=(mono ? p.mono : 0)+(b.boosted ? p.dynamic : 0);
            int cell=b.units[0].cell;
            int stationary=p.close+(cell==(b.cells-1)/2 ? p.central : 0);
            if (hero_origin==cell) power+=stationary;
            else if (stationary && hero_origin<0) b.unknown|=4; // Previous origin unavailable.
        }
        hit(p,b,from,to,power,-1-from,false,true,false,e);
    }
}
__device__ void push(const Input& p, Board& b, int to, int dir, Events& e, bool mono=false, int hero_origin=-1) {
    int landing=run(b,b.units[to].cell,dir);
    if (b.units[to].hp>0) b.units[to].cell=landing; // Keep the original collision cell.
    int behind=at(b,landing+dir);
    if (behind>=0) collision_pair(p,b,to,behind,e,mono,hero_origin);
}
__device__ bool recoil(const Input& p, Board& b, int to, int dir, Events& e) {
    Unit& target = b.units[to];
    int cell = target.cell + dir;
    if (!inside(b, cell)) return false;
    int obstacle = at(b, cell);
    if (obstacle < 0) {
        if (target.hp > 0) {
            target.cell = cell;
            // Only successful displacement triggers movement effects.
            if (!to) b.boosted = 1;
        }
        return target.hp > 0;
    }
    collision_pair(p,b,to,obstacle,e,false,-1,true);
    return true;
}
__device__ void hit_effect(const Input& p, Board& b, int who, int to, int effect, Events& e) {
    if (e.blocked == to + 1) { e.blocked = 0; return; }
    Unit& other = b.units[to];
    if (other.hp > 0 && effect == BURN) { other.ice = 0; other.burn = 3; }
    if (effect != SHOCKWAVE && protected_wall(b, other)) return;
    if (other.hp > 0) {
        if (effect == CURSE) other.curse = 1;
        if (effect == POISON) other.poison = to ? 3 : 2;
        if (effect == ICE && (other.flags & FREEZABLE)) {
            freeze(other);
            if (!to) other.ice = 2;
        }
    }
    if (effect == SHOCKWAVE) shockwave_at(p,b,to,other.cell,e);
}
__device__ void shockwave_at(const Input& p, Board& b, int to, int origin, Events& e) {
    int chain[UNITS], count = 0;
    for (int direction = -1; direction <= 1; direction += 2)
        for (int cell = origin + direction; inside(b, cell); cell += direction) {
            int i = at(b, cell);
            if (i <= 0) break;
            chain[count++] = i;
        }
    if (!count) return;
    // Handle area damage without a contact source.
    if (to >= 0) hit(p, b, -1, to, 1, 0, false, false, false, e);
    for (int j = 0; j < count; ++j) hit(p, b, -1, chain[j], 1, 0, false, false, false, e);
}
__device__ bool can_step(const Board& b, int dir);
__device__ bool move_hero(const Input& p, Board& b, int dir, Events& e, bool mono=false);
__device__ void strike_cell(const Input& p, Board& b, int who, int cell, int damage, bool heals_boss, Events& e) {
    int target = inside(b, cell) ? at(b, cell) : -1;
    if (target < 0) return;
    Unit& agent = b.units[target];
    if (heals_boss && (agent.flags & BOSS)) {
        int before=agent.hp;
        agent.hp=lo(agent.maximum,agent.hp+damage);
        if(agent.kind==TWIN_SIDE && agent.hp>before)
            for(int j=1;j<b.count;++j) {
                Unit& main=b.units[j];
                if(main.kind==TWIN_MAIN && main.hp>0)
                    main.hp=lo(main.maximum,main.hp+(agent.hp-before));
            }
    }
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
        // Finish the current blast before stopping pending tasks.
        if (i < previous && !b.won) {
            if (hazard.arrows && hazard.count == 1) {
                // Credit only a uniquely determined target.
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
            // Convert grid order to impact order.
            unsigned long long blast = hazard.groups[0];
            if (!hazard.heals_boss && !hazard.arrows && (blast >> 4) &&
                ((blast >> 8) || (blast & 15) != 1)) {
                blast = (blast & ~255ULL) | ((blast & 15) << 4) | ((blast >> 4) & 15);
            }
            // Retain the source through the entire blast.
            int owner = hazard.owner;
            if (owner >= b.count) owner = -1;
            else if (owner > 0 && b.units[owner].hp <= 0)
                owner = retired_owner(b.units[owner]);
            for (unsigned long long cells = blast; cells; cells >>= 4) {
                int cell = (cells & 15) - 1;
                int target = at(b, cell);
                strike_cell(p, b, owner, cell, hazard.damage, hazard.heals_boss, e);
                if (target >= 0 && hazard.effect) hit_effect(p, b, owner, target, hazard.effect, e);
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
    int first=b.count;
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
    arrive_progeny(b,first);
}
// Stop at the intercepted cell. The caller resolves entry effects.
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
// Retain the room identity during the transition.
enum { SATO_ROOM = 4096 };
__device__ void sato_intermission(Board& b) {
    if (!(b.units[0].flags & SATO_ROOM) || b.won || b.units[0].hp <= 0) return;
    for (int i = 1; i < b.count; ++i)
        if (b.units[i].hp > 0 && !(b.units[i].flags & INANIMATE)) return;
    b.unknown |= 16;
    b.wave_landed = 1;  // Await the next layout.
}
__device__ void sato_unresolved(Board& b) {
    b.unknown |= 4 | 256;
    b.wave_landed = 1;
}
// Score visible cover only. A possible blocker cannot reduce confirmed damage.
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
// Include every vacant cell when checking possible interception.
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
__device__ __noinline__ bool simulate_summon(const Input& p,Board& b,int who,int count);
__device__ void fire_one(const Input& p, Board& b, int who, Shot shot, bool mono, Events& e, int hero_origin) {
    if (p.defs[shot.id].kind == TWIN_DRAW) {
        b.unknown |= 256;
        int attack = twin_draw(p, b, who, 0);
        shot.id = attack >= 0 ? attack : p.standard[U_SPEAR];
        shot.value = p.defs[shot.id].value;
    }
    const Attack& a = p.defs[shot.id];
    Unit& actor = b.units[who];
    if (who && a.kind==DIRECT && a.reach && !named(p,shot.id,U_VOLLEY)) {
        // A hit on a non-hero can still trigger an explosion or retaliation.
        // Recheck actual occupancy after every displacement and double hit.
        bool possible=false;
        for (int i=0;i<b.count && !possible;++i)
            possible=on_board(b.units[i]) && range_possible(actor,a,b.units[i].cell);
        if (!possible) return;
    }
    if ((actor.kind == SATO || actor.kind == KABUKAI) && a.kind == MIRROR_COPY) return;
    if (actor.kind == SATO && a.kind == MAKU_TILE) {
        b.unknown|=16;
        if(b.stream && b.living.act) b.living.curtain=1;
        else b.wave_landed=1;
        return;
    }
    if (actor.kind == SATO && a.kind == UNKNOWN) sato_unresolved(b);
    if (a.kind==PULSE && actor.kind==SOUL) return; // The registered hazard owns these strikes.
    if (a.kind==SUMMON && simulate_summon(p,b,who,1)) return;
    if (a.kind==SUMMON && actor.kind==SUMMONER && b.statue_mode && !(b.unknown&2)) {
        b.statue_space=statue_space_at_summon(p,b);
        if (b.statue_space>=0 && statue_spawn_boundary(p,b)) b.wave_landed=1;
    }
    if (a.kind == UNKNOWN || a.kind == SUMMON || a.kind == MIRROR_COPY || a.kind == MAKU_TILE || a.kind == PULSE) {
        // Unresolved spawns and copies cannot certify a win.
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
        bool throwing = a.kind == TILE_THROW;
        int target = at(b, start + (throwing ? -dir : dir));
        if (target <= 0 || !movable(b, target) ||
            (throwing && (who || !inside(b, start + dir) || at(b, start + dir) >= 0))) {
            if (!who) ++e.wasted;
            return;
        }
        if (throwing) {
            b.units[target].cell = start + dir;
            push(p,b,target,dir,e,mono,hero_origin);
        } else {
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
        int cuts = a.kind == CLAW ? 2 : 1;
        int steps = a.kind == CLAW ? 1 : 2;
        bool landed = false;
        for (int j = 0; j < cuts && actor.hp > 0 && actor.ice <= 0; ++j) {
            for (int k = 0; k < steps; ++k) {
                int cell = actor.cell + dir;
                if (!inside(b, cell) || at(b, cell) >= 0) break;
                actor.cell = cell;
                if (!who) b.boosted = 1; // Apply movement before contact.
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
        if (!shot.value) return; // The caller updates the reload state.
        int target = at(b, run(b, start, dir) + dir);
        if (target >= 0) {
            hit(p, b, who, target, shot.value, start, a.direction, false, mono, e);
            hit_effect(p, b, who, target, shot.effect, e);
        }
        if (actor.hp <= 0) return;
        if (movable(b, target) && (target || b.units[target].hp > 0))
            push(p,b,target,dir,e,mono,hero_origin);
        if (!who && target < 0 && !inside(b, start - dir)) ++e.wasted;
        push(p,b,who,-dir,e,mono,hero_origin);
        return;
    }
    if (a.kind == NUNCHAKU || a.kind == WAVE_PULSE) {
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
                other.burn = 3; // Estimated duration for an unobserved effect.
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
        if (who == 0 && actor.shield) ++e.shield_breaks;
        actor.shield = 0;
        actor.guard |= GUARD_FROST;
        return;
    }
    if (a.kind == METSUBUSHI) {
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
        hazard.owner = who;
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
                // The center index changes at the left boundary.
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
        hazard.owner = who;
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
    if (a.kind == HOOKBLADE || a.kind == KUNAI) {
        bool landed = false;
        int repetitions = a.kind == KUNAI ? shot.value : b.cells;
        for (int j = 0; j < repetitions; ++j) {
            if (!targets(b, who, a, hits)) break;
            landed = true;
            int target = hits[0], cell = b.units[target].cell;
            int power = a.kind == KUNAI ? 1 : hi(0, shot.value - j);
            int first=b.count;
            hit(p, b, who, target, power, start, a.direction, false, mono, e);
            hit_effect(p, b, who, target, shot.effect, e);
            // Resolve pending arrivals between strikes.
            arrive_progeny(b,first);
            if (a.kind == HOOKBLADE) {
                if (b.units[target].hp > 0 || (b.units[target].flags & BOSS) || actor.hp <= 0) break;
                if (at(b, cell) < 0) {
                    actor.cell = cell;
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
        // Capture targets before changing facing.
        if (a.kind == TURN) actor.facing *= -1;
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
            if (n) { actor.cell = b.units[hits[0]].cell; b.units[hits[0]].cell = start; }
        }
    }
    // Resolve a suffix against the new position after a push or a swap.
    if (!who && n==1 && a.kind==DIRECT && ineffective_in_darkness(b,b.units[hits[0]],shot.effect))
        ++e.wasted;
    if (!who && !n && start == actor.cell && actor.facing == initial_facing && a.kind != TANEGASHIMA &&
        !(a.kind == CROSSBOW && !shot.value))
        ++e.wasted;
    for (int k = 0; k < n; ++k) {
        int to = hits[k];
        Unit& other = b.units[to];
        if (other.hp <= 0) {
            // Keep captured actor identities distinct from live cell lookups.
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
        if ((a.kind == DRAGON || a.kind == KI_PUSH) && movable(b, to)) push(p,b,to,actor.facing,e,mono,hero_origin);
        if (a.kind == SUISEI && other.hp <= 0) {
            for (int side = -1; side <= 1; side += 2) {
                int neighbor = at(b, other.cell + side);
                if (neighbor >= 0) {
                    int saved = e.attack_id;
                    e.attack_id = 0;
                    // Resolve the blast without an active hero attack.
                    hit(p, b, who, neighbor, 2, start, false, false, false, e, false, false, false);
                    e.attack_id = saved;
                }
            }
        }
    }
    if (a.kind == TANEGASHIMA) {
        for (int j = 0; j < n; ++j) if (movable(b, hits[j])) recoil(p,b,hits[j],actor.facing,e);
        bool kicked = recoil(p,b,who,-actor.facing,e);
        // Avoid spending the loaded shot for an equivalent step.
        bool ordinary_step = mono && !b.shadow && shot.effect != DOUBLE && actor.cell == start - actor.facing;
        if (!who && !n && (!kicked || ordinary_step)) ++e.wasted;
    }
    if (a.kind == TESSEN) {
        for (int j = 0; j < n; ++j) if (movable(b, hits[j]))
            push(p,b,hits[j],b.units[hits[j]].cell > actor.cell ? 1 : -1,e,mono,hero_origin);
    }
}
__device__ bool moving_attack(int k) {
    return k == CHARGE || k == BACK_CHARGE || k == DASH || k == SHADOW_DASH || k == BACK_SHADOW_DASH ||
        k == SMOKE || k == TURN || k == MIRROR || k == ORIGIN || k == TANEGASHIMA || k == SIGNATURE || k == HOOKBLADE ||
        k == CLAW || k == GALE_SLASH || k == CRASH_LEAP || k == BACKFLIP || k == BACKSTEP ||
        k == TILE_SWAP || k == OZUTSU;
}
// Preserve a replaced intent until a new interruption.
__device__ bool ice_allows_fire(const Unit& unit) {
    return !unit.ice || (unit.ice == 1 && unit.action == FIRE);
}
__device__ int fire(const Input& p, Board& b, int who, Shot shot, bool mono, Events& e, int hero_origin=-1) {
    int start = b.units[who].cell, direction = b.units[who].facing;
    int hero_start = b.units[0].cell;
    int cells[UNITS];
    bool has_traps = b.trap_count != 0;
    if (has_traps) record_cells(b, cells);
    e.attack_id = shot.id + 1;
    e.blocked = 0;
    int wasted = e.wasted;
    int kind = p.defs[shot.id].kind;
    int first=b.count;
    fire_one(p,b,who,shot,mono,e,who ? hero_origin : hero_start);
    // Overlapping movement and delayed hits leave timing uncertain.
    bool staggered=kind==CHAKRAM || kind==HAMMER || kind==TESSEN || kind==DRAGON || kind==KI_PUSH ||
        kind==TANEGASHIMA || kind==OZUTSU || kind==NUNCHAKU || kind==WAVE_PULSE || kind==CLAW;
    arrive_progeny(b,first,staggered);
    int via = b.units[0].cell;
    // Reuse the physical weapon across successive strikes.
    if (!who && moving_attack(kind) &&
        (start != b.units[who].cell || direction != b.units[who].facing)) b.boosted = 1;
    bool ammo = kind == CROSSBOW || kind == OZUTSU;
    // Resolve entry hazards before choosing the next target.
    if (has_traps && shot.effect == DOUBLE) {
        e.attack_id = e.blocked = 0;
        spring_traps(p, b, cells, e);
        has_traps = b.trap_count != 0;
        if (has_traps) record_cells(b, cells);
        e.attack_id = shot.id + 1;
    }
    bool again = shot.effect == DOUBLE && b.units[who].hp > 0 && ice_allows_fire(b.units[who]);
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
        first=b.count;
        fire_one(p,b,who,shot,mono,e,who ? hero_origin : via);
        arrive_progeny(b,first,staggered);
        // Extra strikes against an already defeated target are unavoidable.
        if (after_first == wasted) e.wasted = wasted;
    }
    e.attack_id = e.blocked = 0;
    // Use the actual landing cells after interception.
    if (b.drop_count && (kind==TANEGASHIMA || (who
            ? (kind==HOOK || kind==DRAGON || kind==KI_PUSH || kind==TESSEN || kind==TOSS)
            : (kind==CHARGE || kind==BACK_CHARGE || kind==DASH || kind==SHADOW_DASH || kind==BACK_SHADOW_DASH || kind==HOOKBLADE))))
        ground_path(b,hero_start,b.units[0].cell,via);
    if (who == 0 && moving_attack(p.defs[shot.id].kind) &&
        (start != b.units[who].cell || direction != b.units[who].facing)) b.boosted = 1;
    if (has_traps) spring_traps(p, b, cells, e);
    if (b.drop_count && !who && b.units[0].cell!=start) collect_here(b);
    return again ? via : hero_start;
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
    if (b.two_way < 0 || b.special == NO_SPECIAL || b.swap_charge != b.swap_cooldown) return false;
    if (b.special==SWAP_TOSS && b.two_way==2 && dir!=h.facing) return false;
    if (b.special != SWAP_TOSS && !b.two_way && dir != (b.special == THROW ? -h.facing : h.facing)) return false;
    if (b.special == SHARP_TURN) return true;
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
// Keep the action origin fixed and process skill effects in acquisition order.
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
    // Handle the turn attack independently of special cooldowns.
    int to = at(b, h.cell + h.facing);
    if (to <= 0) return;
    e.attack_id = p.standard[U_TURN] + 1;
    int first=b.count;
    hit(p, b, 0, to, 1, h.cell, true, false, false, e);
    arrive_progeny(b,first);
    if (p.dynamic) b.boosted = 1; // Emit movement after contact.
    e.attack_id = e.blocked = 0;
}
__device__ void expanded_strike(const Input& p, Board& b, int dir, Events& e, bool mono) {
    Unit& h = b.units[0];
    int start = h.cell;
    bool leap = b.special == ONI_LEAP;
    bool backwards = dir != h.facing;
    if (leap) {
        h.cell = phase_cell(b, dir);
        h.facing = dir;
    } else h.facing *= -1;
    int targets[2] = {at(b, h.cell - h.facing), at(b, h.cell + h.facing)};
    int previous_id = e.attack_id, previous_block = e.blocked;
    e.attack_id = p.standard[U_TURN] + 1;
    e.blocked = 0;
    for (int i = 0; i < 2; ++i) {
        int to = targets[i];
        if (to <= 0 || b.units[to].hp <= 0) continue;
        // Fold the modifier into one hit.
        hit(p, b, 0, to, 1 + p.swap_damage, start, true, false, mono, e);
        if (leap) special_status(p, b, to);
    }
    e.attack_id = previous_id;
    e.blocked = previous_block;
    if (leap && backwards && h.hp > 0 && p.free_flip) b.free_flip_used = 1;
    if (!leap) {
        if (backwards && h.hp > 0) h.facing *= -1;
        for (int side = -1; side <= 1; side += 2) special_status(p, b, at(b, h.cell + side));
        b.boosted = 1;
    }
}
__device__ bool move_hero(const Input& p, Board& b, int dir, Events& e, bool mono) {
    Unit& h = b.units[0];
    int start = h.cell, near = at(b, start + dir);
    if (near < 0) {
        h.cell = b.shadow ? run(b, start, dir) : start + dir;
        if (b.shadow) ground_path(b,start,h.cell);
        return false;
    }
    b.swap_charge = 0;
    e.special_used = 1;
    int first=b.count;
    if (b.special == SHARP_TURN || b.special == ONI_LEAP) {
        expanded_strike(p, b, dir, e, mono);
    } else if (b.special == PHASE) {
        h.cell = phase_cell(b, dir);
        ground_path(b,start,h.cell);
        for (int cell = start + dir; cell != h.cell; cell += dir) special_effect(p,b,at(b,cell),e,start,mono);
    } else if (b.special == THROW) {
        // Save the collision target before movement callbacks can change the board.
        dir=-dir;
        b.units[near].cell=run(b,start+dir,dir);
        int obstacle=at(b,b.units[near].cell+dir);
        special_effect(p,b,near,e,start,mono);
        if (obstacle>=0) collision_pair(p,b,near,obstacle,e,mono,start);
    } else if (b.special==SHOVE) {
        special_effect(p,b,near,e,start,mono);
        push(p,b,near,dir,e,mono,start);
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
    arrive_progeny(b,first,b.special==SHOVE || b.special==THROW || b.special==PHASE);
    return true;
}
__device__ int ready(const Tile& t) { return t.charge >= t.cooldown; }
__device__ bool queued(const Board& b, int index) {
    for (int i = 0; i < b.queued; ++i) if (b.queue[i] == index) return true;
    return false;
}
// Count new submissions against the queue before it is cleared.
__device__ int move_equips(const Board& before, MoveCode move) {
    if (move.kind != FIRE) return move.kind == LOAD;
    return (move.a >= 0 && !queued(before,move.a)) +
           (move.b >= 0 && !queued(before,move.b)) +
           (move.c >= 0 && !queued(before,move.c));
}
__device__ int hero_move(const Input& p, Board& b, MoveCode a, Events& e, bool prune=false) {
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
    if (a.kind != FIRE) return -1;
    int origin=-1;
    int order[3] = {a.a, a.b, a.c};
    for (int i = 0; i < 3 && order[i] >= 0 && b.units[0].hp > 0; ++i) {
        Tile& t = b.tiles[order[i]];
        int exact = e.exact, before = e.streak;
        e.hero_tile = order[i] + 1;
        origin=fire(p, b, 0, t.shot, a.b < 0, e);
        e.hero_tile = 0;
        // A rejected prefix cannot be rescued by a later tile in the volley.
        if (prune && e.wasted) { b.invalid=1; return origin; }
        if (p.kobushi && e.streak >= 2 && e.streak > before) {
            // Use the edited queue for the entire volley.
            for (int j = 0; j < b.tiles_count; ++j)
                if (j != a.a && j != a.b && j != a.c) b.tiles[j].charge = b.tiles[j].cooldown;
        }
        t.charge = lo(t.cooldown, p.recharge * hi(0, e.streak - hi(1, before)));
        if (t.shot.effect == PERFECT && e.exact > exact) t.charge = t.cooldown;
        if (p.defs[t.shot.id].kind == CHAKRAM) t.shot.value = t.base;
    }
    b.queued = 0;
    return origin;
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
            const Attack& a=p.defs[s.id];
            if (to<0 || to>=b.count || !range_possible(actor,a,b.units[to].cell)) continue;
            int hits[RANGE];
            int n=targets(b,i,a,hits);
            for (int k=0;k<n;++k) if (hits[k]==to) return true;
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
// Return -1 for exclusion and -2 for an unknown template.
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
            return 3;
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
// Identify a repeated copy by slot, even for identical weapons.
__device__ int copy_base(const Input& p,const Board& b,int slot) {
    const Attack& a=p.defs[b.tiles[slot].shot.id];
    for (int i=0;i<a.count;++i) if (a.offsets[i]<=-3 || a.offsets[i]>=3) return 10;
    return 30;
}
__device__ int copy_mass(const Input& p,const Board& b,unsigned mask,int first,int second,int last) {
    if(last< -1 || last>=b.tiles_count) return 0;
    int base=copy_base(p,b,first);
    int mass=first==last?3:base;
    if (second<0) return mass;
    mass*=second==first?3:copy_base(p,b,second);
    // Scale the conditional weights to a common denominator.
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
    // Enumerate ordered outcomes once per reveal. Later draws need a fresh selector.
    const int variants = draws == 2 ? n*n : n;
    int last=kabukai?boss.copied:(b.copy_slot?b.copy_slot-1:p.last_sato_tile);
    const bool later=variants>1 && b.chance_count;
    if (later && (!b.stream || last< -1)) {
        sato_unresolved(b);
        for (int k=0;k<draws;++k)
            boss.queue[boss.count++] = {p.standard[U_UNKNOWN_COPY],0,-1,PLAIN};
        return;
    }
    int choice = 0;
    b.draws+=draws;
    if (later) {
        ++b.sampled; b.unknown|=256;
    } else if (variants > 1) {
        choice = b.scenario % variants;
        b.scenario /= variants;
        b.first_span = b.chance_span = variants;
        ++b.chance_count;
    }
    int first=-1,slot=-1;
    for (int k=0; k<draws; ++k) {
        unsigned options = mask;
        if(later) {
            int total=0,prev=k?first:last;
            for(unsigned q=mask;q;q&=q-1) {
                int j=__ffs((int)q)-1;
                total+=j==prev?3:copy_base(p,b,j);
            }
            int ticket=simulation_index(b,total);
            while(options) {
                int j=__ffs((int)options)-1;
                ticket-=j==prev?3:copy_base(p,b,j);
                if(ticket<0) break;
                options&=options-1;
            }
        } else for (int skip=choice%n; skip>0; --skip) options &= options-1u;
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
            // Reuse the vacant target field until the growth update.
            copy.target = FRESH_FREE_COPY;
        }
        if (copy.value < 0) {
            copy = {p.standard[U_UNKNOWN_COPY],0,-1,PLAIN};
            sato_unresolved(b);
        }
        boss.queue[boss.count++] = copy;
    }
    if (variants>1 && !later) b.copy_weight=copy_mass(p,b,mask,first,draws==2?slot:-1,last);
    if (kabukai) boss.copied=slot;
    else b.copy_slot=slot+1;
}
__device__ int target_index(const Board& b,int index) {
    int from=b.units[index].cell,to=b.units[0].cell;
    int step=to>from?1:-1;
    for(int cell=from+step;inside(b,cell) && cell!=to;cell+=step) {
        int actor=at(b,cell);
        if(actor>0 && friendly_object(b.units[actor])) return actor;
    }
    return 0;
}
__device__ int closest_strike(const Input& p, const Board& b, int index, int tiles, bool& ready_attack,int to) {
    const Unit& u = b.units[index];
    int target = b.units[to].cell;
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
        pulse.owner = int(&soul - b.units);
        pulse.damage = 3; pulse.heals_boss = 1; pulse.count = 4;
        for (int cell = 0; cell < b.cells; ++cell)
            pulse.groups[1+cell % 2] = add_cell(b, pulse.groups[1+cell % 2], cell);
        pulse.groups[3] = pulse.groups[1];
        add_hazard(b, pulse);
        return set_tile(soul, p.standard[U_PULSE]);
    }
    return WAIT;
}
// Track draw history per physical slot.
enum { POOL_SHIFT=17, POOL_MASK=15, EFFECT_SHIFT=23, EFFECT_MASK=15<<23 };
__device__ int raw_mask(const DrawPool& d,const Board& b,int id) {
    int prev=b.previous[id];
    return d.repeat || prev<0 ? d.mask : d.mask&~(1<<prev);
}
__device__ double raw_weight(const DrawPool& d,const Board& b,int id,int j) {
    // Keep powers of two exact across long rejection sequences.
    return (double)d.base[j]*__longlong_as_double((long long)(1023+b.ages[id][j])<<52);
}
__device__ double raw_sum(const DrawPool& d,const Board& b,int id,int mask) {
    double sum=0;
    for (;mask;mask&=mask-1) sum+=raw_weight(d,b,id,__ffs(mask)-1);
    return sum;
}
__device__ int raw_pick(const DrawPool& d,Board& b,int id,int mask,double sum) {
    if(!mask) return -1;
    double ticket=simulation_unit(b)*sum;
    int j=-1;
    for(;mask;mask&=mask-1) {
        j=__ffs(mask)-1;
        ticket-=raw_weight(d,b,id,j);
        if(ticket<0) break;
    }
    return j;
}
__device__ bool remember_pick(const DrawPool& d,Board& b,int id,int j) {
    if(j<0 || !(raw_mask(d,b,id)&(1<<j))) return false;
    for(int mask=d.mask;mask;mask&=mask-1) {
        int k=__ffs(mask)-1;
        if(k==j) b.ages[id][k]=0;
        else if(b.ages[id][k]>=254) { b.unknown|=256; return false; }
        else ++b.ages[id][k];
    }
    b.previous[id]=j;
    return true;
}
__device__ unsigned long long mass_gcd(unsigned long long a,unsigned long long b) {
    while (b) {unsigned long long t=a%b; a=b; b=t;}
    return a;
}
__device__ __noinline__ int draw_mass(const DrawPool& d,const Board& b,int id,int valid,int possible,int chosen) {
    // On overflow, keep every outcome for the worst-case comparison.
    int prev=d.repeat?-1:b.previous[id];
    bool restore=prev>=0 && (valid&(1<<prev));
    unsigned long long good=0,bad=0;
    for(int mask=d.mask;mask;mask&=mask-1) {
        int j=__ffs(mask)-1;
        if(b.ages[id][j]>(restore?21:49)) return 0;
        unsigned long long w=(unsigned long long)d.base[j]<<b.ages[id][j];
        if(valid&(1<<j)) good+=w;
        else if(j!=prev) bad+=w;
    }
    unsigned long long div=0,mass=0,total=0;
    for(int mask=possible;mask;mask&=mask-1) {
        int j=__ffs(mask)-1;
        unsigned long long w=(unsigned long long)d.base[j]<<b.ages[id][j];
        unsigned long long v=w*(restore ? (j==prev ? 0 : good)+bad : 1);
        div=mass_gcd(div,v); total+=v;
        if(j==chosen) mass=v;
    }
    return div && total/div<=100000000 ? (int)(mass/div) : 0;
}
// Sample hidden rejection histories conditional on the enumerated result.
__device__ __noinline__ int conditional_draw(const DrawPool& d,Board& b,int id,int valid,int chosen) {
    for(int trial=0;trial<100;++trial) {
        int raw=raw_mask(d,b,id);
        int invalid=raw&~valid;
        bool allowed=raw&(1<<chosen);
        if(!invalid && !allowed) break;
        int result=chosen;
        if(invalid) {
            double bad=raw_sum(d,b,id,invalid);
            double good=raw_sum(d,b,id,valid);
            if(!allowed || simulation_unit(b)*(good+bad)<bad)
                result=raw_pick(d,b,id,invalid,bad);
        }
        if(!remember_pick(d,b,id,result)) break;
        if(result==chosen) return result;
        ++b.rejected;
    }
    b.unknown|=256;
    return 0;
}
__device__ __noinline__ int sample_draw(const DrawPool& d,Board& b,int id,int valid) {
    for(int trial=0;trial<100;++trial) {
        int raw=raw_mask(d,b,id);
        int j=raw_pick(d,b,id,raw,raw_sum(d,b,id,raw));
        if(!remember_pick(d,b,id,j)) break;
        if(valid&(1<<j)) return j;
        ++b.rejected;
    }
    b.unknown|=256;
    return 0;
}
__device__ __noinline__ int draw_index(const Input& p,Board& b,Unit& u,int valid,int group=0) {
    int start=(u.flags>>POOL_SHIFT)&POOL_MASK;
    if(!start || start+group>p.pool_count) { b.unknown|=256; return -1; }
    int id=start+group-1;
    const DrawPool& d=p.pools[id];
    int raw=raw_mask(d,b,id);
    valid&=d.mask;
    int bad=raw&~valid;
    int possible=bad ? valid : valid&raw;
    int n=__popc((unsigned)possible);
    if(!n || !raw) { b.unknown|=256; return -1; }
    ++b.draws;
    if((b.latent&(1<<id)) && !b.stream) {
        // An unobserved history cannot certify the next draw.
        b.unknown|=256;
        return -1;
    }
    if(n>1 && (b.chance_count || (b.latent&(1<<id)))) {
        b.unknown|=256;
        if(!b.stream) return -1;
        ++b.sampled;
        return sample_draw(d,b,id,valid);
    }
    int mask=possible;
    if(n>1) {
        int k=b.scenario%n;
        b.scenario/=n;
        while(k-->0) mask&=mask-1;
        b.chance_count=1;
        b.first_span=b.chance_span=n;
        b.copy_weight=draw_mass(d,b,id,valid,possible,__ffs(mask)-1);
    }
    int j=__ffs(mask)-1;
    if(bad) {
        b.latent|=1<<id;
        if(b.stream) return conditional_draw(d,b,id,valid,j);
        // Retain the visible result and mark subsequent draws unresolved.
        return j;
    }
    if(!remember_pick(d,b,id,j)) { b.unknown|=256; return -1; }
    return j;
}
// Offline draw diagnostics use independent lanes.
extern "C" __global__ void inspect_draws(const Input* p,const int* rules,int* result,int lanes,int steps,int mode) {
    int row=blockIdx.x*blockDim.x+threadIdx.x;
    if(row>=lanes) return;
    Board b=p->board;
    b.stream=(unsigned)(row+1)*2654435761u;
    Unit u={}; u.flags=1<<POOL_SHIFT;
    for(int k=0;k<steps;++k) {
        const int* req=rules+k*3;
        int* out=result+(row*steps+k)*20;
        int id=req[0], valid=req[1], rank=req[2];
        const DrawPool& d=p->pools[id];
        int previous=b.rejected;
        b.copy_weight=0; b.chance_count=0;
        b.scenario=rank;
        if(mode==0) {
            int mask=raw_mask(d,b,id);
            while(mask && rank-->0) mask&=mask-1;
            int j=__ffs(mask)-1;
            if(!remember_pick(d,b,id,j)) b.unknown|=256;
            else if(!(valid&(1<<j))) ++b.rejected;
            out[0]=j;
        } else if(mode==1) out[0]=sample_draw(d,b,id,valid);
        else out[0]=draw_index(*p,b,u,valid,id);
        out[1]=b.previous[id];
        out[2]=b.rejected-previous;
        out[3]=b.unknown; out[4]=b.copy_weight; out[5]=b.chance_span;
        out[6]=b.latent; out[7]=b.sampled;
        for(int j=0;j<12;++j) out[8+j]=b.ages[id][j];
    }
}
// Reset the layout for each independent spawn.
__device__ int living_enemies(const Board& b,int kind=-1) {
    int count=0;
    for(int i=1;i<b.count;++i)
        count+=on_board(b.units[i]) && (kind<0 || b.units[i].kind==kind);
    return count;
}
__device__ bool crowded(int n,int h,unsigned mask) {
    return n>1 && (!h || (mask&(1u<<(h-1)))) && (h+1==n || (mask&(1u<<(h+1))));
}
__device__ bool request_space(const Input& p,const Board& b) {
    int h=b.units[0].cell;
    for(int i=1;i<b.count;++i) {
        const Unit& u=b.units[i];
        if(on_board(u) && u.count && mag(h-u.cell)==1) return true;
    }
    int charged=0;
    for(int j=0;j<b.tiles_count;++j) charged+=!queued(b,j) && ready(b.tiles[j]);
    return !(b.queued>=2 || (b.queued && charged) || charged>=3 ||
             (p.duel.evasive && b.two_way>=0 && b.swap_charge>=b.swap_cooldown));
}
__device__ int placement(Board& b,unsigned used) {
    int n=b.cells,h=b.units[0].cell;
    int left=used&((1u<<h)-1u),right=used>>(h+1);
    float total=0.f,cdf[CELLS];
    for(int i=0;i<n;++i) {
        if(!(used&(1u<<i))) {
            int cost=5-(i==0 || i==n-1)-(i<h?!left:!right);
            if(i>0 && (used&(1u<<(i-1)))) cost+=10;
            if(i+1<n && (used&(1u<<(i+1)))) cost+=10;
            if(mag(i-h)==1 && inside(b,2*h-i) && (used&(1u<<(2*h-i)))) cost+=25;
            total+=1.f/(float)cost;
        }
        cdf[i]=total;
    }
    double x=simulation_unit(b)*total;
    for(int i=0;i<n;++i) if(x<cdf[i]) return i;
    return -1;
}
__device__ int roll_elite(const Input& p,Board& b,int role) {
    if(!(p.duel.elite_mode&(1<<role))) return (p.duel.elite_mode&(4<<role))?-1:0;
    int off=2*role;
    float* mass=b.living.elite+off;
    int selected=simulation_unit(b)*((double)mass[0]+mass[1])<mass[1];
    mass[1-selected]*=p.duel.factor[role];
    mass[selected]=p.duel.elite_base[off+selected];
    return selected;
}
__device__ int promotion(const Input& p,Board& b,const Species& def,bool summoned) {
    if(!(def.flags&2)) return 0;
    int ordinary=roll_elite(p,b,0);
    if(ordinary<0) return -1;
    if(ordinary) {
        unsigned mask=def.traits;
        if(!mask) return -1;
        int rank=simulation_index(b,__popc(mask));
        while(rank-->0) mask&=mask-1;
        return __ffs((int)mask)-1;
    }
    int corrupt=summoned?0:roll_elite(p,b,1);
    return corrupt<0?-1:corrupt?5:0;
}
__device__ bool make_enemy(const Input& p,Board& b,int kind,int cell,bool summoned) {
    const Species& def=p.duel.species[kind];
    int trait=promotion(p,b,def,summoned);
    if(trait<0 || !def.hp[trait]) return false;
    int flags=FREEZABLE;
    if(trait==1) flags|=REACTIVE;
    if(trait==2) flags|=DOUBLE_ELITE;
    if(trait==3) flags|=HEAVY|HEAVY_ELITE;
    if(trait==4) flags|=QUICK;
    if(trait==5) flags|=CORRUPTED_ELITE;
    if(kind==SUMMONER || kind==SHOGUN_SUMMONER) flags|=HEAVY;
    if(kind==WALL || kind==THORNS) flags|=INANIMATE;
    if(kind==WALL && (b.units[0].flags&WEAPONS_EXPANDED)) flags&=~FREEZABLE;
    spawn(b,kind,cell,def.hp[trait],flags);
    if(b.invalid) return false;
    Unit& u=b.units[b.count-1];
    u.summons=summoned?1:2;
    if(!(def.flags&4)) u.facing=simulation_index(b,2)?1:-1;
    if(kind==SHINOBI) u.last=p.standard[U_SMOKE];
    if(kind==WARDEN) u.last=p.standard[U_CURSE];
    if(kind==SWAPPER || kind==SUMMONER || kind==SHOGUN_SUMMONER) u.ai_wait=0;
    if(kind==SUMMONER) u.ai_full=6;
    ++b.living.spawned;
    return true;
}
__device__ __noinline__ bool deliver_wave(const Input& p,Board& b,const SpawnWave& wave) {
    int n=wave.size,h=b.units[0].cell;
    if(!b.stream || n<=0 || n>CELLS || n+b.count>UNITS) return false;
    for(int i=0;i<n;++i) {
        const Species& d=p.duel.species[wave.members[i]];
        if(!d.hp[0] || ((d.flags&2) && (p.duel.elite_mode&((wave.flags&1)?4:12)))) return false;
    }
    unsigned used=0, ranged=0;
    for(int j=0;j<b.count;++j) {
        const Unit& u=b.units[j];
        if(!on_board(u)) continue;
        used|=1u<<u.cell;
        if(p.duel.species[u.kind].flags&1) ranged|=1u<<u.cell;
    }
    if(__popc(used)+n>b.cells) return false;
    bool protect=!crowded(b.cells,h,used) && request_space(p,b);
    int order[CELLS],places[CELLS];
    for(int trial=0;trial<5;++trial) {
        ++b.living.trials;
        unsigned mask=used,shooters=ranged;
        for(int j=0;j<n;++j) {
            int k=simulation_index(b,j+1);
            if(k!=j) order[j]=order[k];
            order[k]=wave.members[j];
        }
        for(int j=0;j<n;++j) {
            int cell=placement(b,mask);
            if(cell<0) return false;
            places[j]=cell;
            mask|=1u<<cell;
            if(p.duel.species[order[j]].flags&1) shooters|=1u<<cell;
        }
        unsigned left=mask&((1u<<h)-1u),right=mask&~((2u<<h)-1u);
        bool flanked=left && right && (shooters&(1u<<(31-__clz(left)))) && (shooters&(right&-right));
        if(!flanked && !(protect && crowded(b.cells,h,mask))) break;
    }
    int before=b.count;
    for(int j=0;j<n;++j) if(!make_enemy(p,b,order[j],places[j],wave.flags&1)) {
        b.count=before;
        b.living.spawned-=j;
        return false;
    }
    if(wave.flags&2) {
        unsigned fresh=0;
        for(int j=1;j<b.count;++j) if(on_board(b.units[j]) && b.units[j].first_turn) fresh|=1u<<j;
        if(fresh) {
            int rank=simulation_index(b,__popc(fresh));
            while(rank-->0) fresh&=fresh-1u;
            Unit& picked=b.units[__ffs((int)fresh)-1];
            if(!protected_wall(b,picked)) picked.curse=1;
        }
    }
    // A sampled placement can guide a rollout but cannot certify safety.
    ++b.sampled;
    return true;
}
__device__ __noinline__ bool simulate_summon(const Input& p,Board& b,int who,int count) {
    int occupied=living_enemies(b);
    // No vacancy gives a known result even without spawn data.
    if(occupied+1>=b.cells) return true;
    if(!b.living.enabled || !b.stream || count<=0 || count>CELLS || occupied+1+count>b.cells) return false;
    Unit& actor=b.units[who];
    const SummonSequence& s=p.duel.summons[actor.source];
    if(!s.mode) {
        if(actor.kind!=WARDEN || !p.duel.warden || count!=1) return false;
        SpawnWave one={}; one.size=one.flags=1; one.members[0]=p.duel.warden;
        if(!deliver_wave(p,b,one)) return false;
        b.unknown|=2;
        return true;
    }
    const bool hard=s.harder && ((actor.kind==NOBUNAGA && !(actor.flags&CORRUPTED) &&
                    actor.hp<=actor.maximum/2) ||
                    (actor.kind==SHOGUN_SUMMONER && living_enemies(b,SHOGUN_SUMMONER)!=2));
    const unsigned char* options=hard?s.alternate:s.members;
    int total=hard?s.harder:s.size;
    int next=actor.summon_cursor;
    SpawnWave wave={}; wave.size=count; wave.flags=1;
    for(int i=0;i<count;++i) {
        int kind=0;
        if(s.mode==4) {
            if(occupied+i>=5) kind=PROGENY;
            else {
                int id=((actor.flags>>POOL_SHIFT)&POOL_MASK)-1;
                if(id<0 || id>=p.pool_count) return false;
                const DrawPool& d=p.pools[id];
                if(!d.mask) return false;
                int pick=sample_draw(d,b,id,d.mask);
                kind=d.tiles[pick]; ++b.draws;
            }
        } else if(total>0) {
            if(s.mode==2) next=(next+1)%total;
            else next=s.mode==3?simulation_index(b,total):0;
            kind=options[next];
        }
        if(kind<=0 || kind>SOUL) return false;
        wave.members[i]=kind;
    }
    if(!deliver_wave(p,b,wave)) return false;
    actor.summon_cursor=next;
    b.unknown|=2;
    return true;
}
// Preserve identity and inventory across phase changes.
__device__ bool switch_act(const Input& p,Board& b,bool curtain) {
    Living& l=b.living;
    if(!b.stream || b.cells!=7 || b.won || b.units[0].hp<=0 || !l.act || l.act>=5) return false;
    if(curtain!=(l.act==1 || l.act==3)) return false;
    unsigned mask=curtain?(unsigned)l.minions:(l.act==2?1u:(unsigned)p.duel.finals);
    if(!mask) return false;
    int actor=-1;
    for(int i=1;i<b.count;++i) {
        const Unit& u=b.units[i];
        if(u.hp<=0 || (u.flags&INANIMATE)) continue;
        if(!curtain || u.kind!=SATO || actor>=0) return false;
        actor=i;
    }
    if(curtain && actor<0) return false;
    int rank=simulation_index(b,__popc(mask));
    while(rank-->0) mask&=mask-1;
    int chosen=__ffs((int)mask)-1;
    const Theatre& scene=p.duel.acts[chosen];
    for(int i=0;i<scene.size;++i) {
        const Species& d=p.duel.species[scene.slots[i]>>4];
        if(!d.hp[0] || ((d.flags&2) && (p.duel.elite_mode&4))) return false;
    }
    if(curtain) {
        const Unit& u=b.units[actor];
        l.sato_hp=u.hp;l.sato_max=u.maximum;l.sato_flags=u.flags&~EFFECT_MASK;
        l.sato_ice=u.ice;l.sato_poison=u.poison;l.sato_curse=u.curse;l.sato_shield=u.shield;
        l.minions&=~(1<<chosen);
    } else if(l.sato_hp<=0) return false;
    ++l.act;
    b.units[0].cell=scene.hero;b.units[0].facing=1;
    for (int i=0; i<b.hazard_count; ++i) if (b.hazards[i].owner>0) b.hazards[i].owner=-1;
    b.count=1;
    if(scene.boss>=0) {
        spawn(b,SATO,scene.boss,l.sato_hp,l.sato_flags);
        Unit& u=b.units[1];
        u.facing=-1;u.maximum=l.sato_max;u.summons=1;
        u.ice=l.sato_ice;u.poison=l.sato_poison;u.shield=l.sato_shield;u.curse=l.sato_curse;
        u.ai_act=l.act;u.ai_flag=0;u.action=WAIT;
        ++l.spawned;
    }
    for(int j=0;j<scene.size;++j) {
        int pos=scene.slots[j];
        if(!make_enemy(p,b,pos>>4,pos&7,true)) {b.invalid=1;return false;}
        b.units[b.count-1].facing=(pos&8)?1:-1;
    }
    ++l.transitions;
    b.unknown|=16;
    ++b.sampled;
    return true;
}
__device__ bool phase_two(const Input& p,Board& b) {
    Living& l=b.living;
    if(!b.stream || b.units[0].hp<=0 || !p.duel.phase_pool || !l.phase_cell || b.count==UNITS) return false;
    int center=mag(l.phase_cell)-1,cell=center;
    if(!inside(b,cell)) return false;
    if(at(b,cell)>=0) {
        if(inside(b,center-1) && at(b,center-1)<0) cell=center-1;
        else if(inside(b,center+1) && at(b,center+1)<0) cell=center+1;
        else return false; // Conflicting occupants.
    }
    int flags=BOSS|QUICK|l.phase_traits|(p.duel.phase_pool<<POOL_SHIFT);
    spawn(b,SHOGUN_TWO,cell,p.duel.phase_hp,flags);
    Unit& u=b.units[b.count-1];
    u.facing=l.phase_cell>0?1:-1;
    u.summons=1;u.pattern=3;u.previous_pattern=0;u.action=WAIT;
    ++l.transitions;++l.spawned;
    l.phase_cell=0;
    b.unknown|=16; // Approximate the transition origin using the last known cell.
    return true;
}
__device__ bool next_wave(const Input& p,Board& b) {
    int i=b.living.waves_entered;
    if(i>=p.duel.count || !deliver_wave(p,b,p.duel.waves[i])) return false;
    b.wave=p.duel.waves[i].duration;
    ++b.living.waves_entered;
    b.last=b.living.waves_entered==p.duel.remaining;
    b.held=i+1<p.duel.count?hi(1,(b.cells+1)/2-p.duel.waves[i+1].size+1):0;
    b.unknown|=1|8;
    return true;
}
__device__ __noinline__ int draw_attack(const Input& p,Board& b,Unit& e,int target,bool retreat,int fallback,int group=0) {
    int mask=4095;
    bool center=e.cell==(b.cells-1)/2;
    switch(e.kind) {
    case SHOGUN_ONE: if(center) mask&=~32; break;
    case DAISUKE: if((e.flags&CORRUPTED) && named(p,e.last,U_SUMMON)) mask&=~16; break;
    case REI: if(b.count>=4) mask&=~1; break;
    case IWAO:
        if(b.count>2) mask&=~4;
        if(corruption_active(b)) mask&=~16;
        break;
    case FUMIKO:
        if(b.units[target].curse) mask&=~4;
        if(corruption_active(b)) mask&=~16;
        break;
    case NOBUNAGA:
        if(b.count>=4) mask&=~8;
        if(corruption_active(b)) mask&=~32;
        break;
    case BARU:
        if(group && b.count>=5) mask&=~1;
        if(group && corruption_active(b)) mask&=~4;
        break;
    case STATUE:
        if(e.count) mask&=~(7|1024);
        if(holds(p,e,U_WAVE_LEFT)) mask&=~256;
        break;
    case TWIN_MAIN: case TWIN_SIDE:
        if(group && e.last<0) mask&=~8;
        if(!group) {
            int beyond=b.units[target].cell+e.facing;
            if(!inside(b,beyond) || at(b,beyond)>=0) mask&=~1;
        }
        break;
    }
    int j=draw_index(p,b,e,mask,group);
    if(j<0) {
        if(e.kind==SHOGUN_ONE || e.kind==IWAO) b.unknown|=256;
        return set_tile(e,p.standard[fallback]);
    }
    int base=((e.flags>>POOL_SHIFT)&POOL_MASK)-1+group;
    int t=p.pools[base].tiles[j];
    if(e.kind==REI && t==U_BACK_CHARGE && !retreat) t=U_SUMMON;
    if(t==U_SUMMON && e.kind==NOBUNAGA) e.flags|=((b.count==2?DOUBLE:PLAIN)+1)<<EFFECT_SHIFT;
    return set_tile(e,t==U_WAVE_LEFT && e.kind!=STATUE?wave_tile(p,b,e):p.standard[t]);
}
__device__ int draw_pattern(const Input& p,Board& b,Unit& e,int target) {
    int mask=255;
    bool center=e.cell==(b.cells-1)/2;
    if(e.kind==SHOGUN_TWO) {
        if(e.previous_pattern<0) { b.unknown|=256; return 0; }
        if(e.previous_pattern>=1 && e.previous_pattern<=3) mask&=~(1<<(e.previous_pattern-1));
    } else if(e.kind==IEYASU) {
        if(b.count==3) mask=2;
        if(b.count>=5) mask&=~2;
        if(center) mask&=~4;
    } else {
        if(b.count>3) mask&=~2;
        if(corruption_active(b)) mask&=~32;
        if(center) mask&=~(1|16|64);
        if(!e.cell || e.cell+1==b.cells) mask&=~64;
        if(b.count==2 || b.units[target].curse) mask&=~128;
    }
    int j=draw_index(p,b,e,mask);
    if(j<0) return 0;
    if(e.kind==IEYASU) return j==0?1:j==1?4:j==2?3:5;
    return j+1;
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
    // Continue processing known attacks in a partially visible queue.
    if (e.kind != KABUKAI && e.kind != SHOGUN_SUMMONER && e.kind != STATUE)
        for (int i = 0; i < e.count; ++i) if (p.defs[e.queue[i].id].kind == UNKNOWN) return WAIT;
    int target=target_index(b,index);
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
        int reposition = closest_strike(p, b, index, e.count, ready,target);
        if (ready && e.kind == SATO) e.ai_flag = 1;
        return ready ? FIRE : reposition;
    }
    if (e.kind == SWAPPER) {
        if (previous == LOAD) return WAIT;
        if (e.count) { e.ai_wait = 3; return FIRE; }
        if (e.ai_wait < 0) return WAIT;
        if (e.ai_wait > 0) { --e.ai_wait; return WAIT; }
        return set_tile(e, tile[U_BOSS_SWAP]);
    }
    if (e.kind == SHOGUN_SUMMONER) {
        if (previous == LOAD) return WAIT;
        if (holds(p,e,U_SUMMON) || holds(p,e,U_ALLIED_SHIELD) || holds(p,e,U_UNKNOWN)) {
            int others = 0;
            for (int j = 1; j < b.count; ++j) others += b.units[j].kind == SHOGUN_SUMMONER;
            const SummonSequence& s=p.duel.summons[e.source];
            e.ai_wait = others==2 ? (s.interval?s.interval:7) : (s.fast?s.fast:4);
            return FIRE;
        }
        if (e.ai_wait < 0) return WAIT;
        if (e.ai_wait) { --e.ai_wait; return WAIT; }
        if (e.count) return WAIT;
        return draw_attack(p,b,e,target,can_retreat,U_UNKNOWN);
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
        if(e.pattern==1) return draw_attack(p,b,e,target,can_retreat,U_UNKNOWN);
        const int center[3] = {U_ORIGIN, U_SWIRL, U_TESSEN}, away_from_center[3] = {U_ARROW, U_TURN, U_ARROW};
        return set_tile(e, tile[e.pattern == 2 ? center[e.count] : away_from_center[e.count]]);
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
        for (int i = 1; i < b.count; ++i) if (i!=index && on_board(b.units[i])) blocked|=!path_free(b,b.units[i].cell,b.units[target_index(b,i)].cell);
        if (ready_attack) return FIRE;
        if (!facing) return face;
        if (blocked) {
            if (!e.count) {
                int landing=b.units[target].cell+sign;
                if((!inside(b,landing) || at(b,landing)>=0) && !(e.flags&(POOL_MASK<<POOL_SHIFT))) return set_tile(e,tile[U_DASH]);
                return draw_attack(p,b,e,target,can_retreat,U_SHADOW_DASH);
            }
            if (e.count == 1 && holds(p, e, U_DASH)) return set_tile(e, tile[U_TOSS]);
            if (holds(p, e, U_DASH) && holds(p, e, U_TOSS)) return FIRE;
            return valued ? striking(p, b, index, target, toward, away) : WAIT;
        }
        if (!valued) { e.count = 0; return draw_attack(p,b,e,target,can_retreat,U_TWIN_DRAW,1); }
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
                if (e.ai_count == -1 && !(e.flags & FUMIKO_CLOCK)) return ready_attack ? FIRE : WAIT;
                if (e.ai_count <= 0) e.pattern = 2;
            }
            if (!e.pattern) {
                // Negative counters are valid observations. Encode missing values separately.
                if (e.ai_count >= 0 || (e.flags & FUMIKO_CLOCK))
                    e.ai_count = int(unsigned(e.ai_count) - 1u);
                e.pattern = 1;
            }
        }
        if (e.pattern == 2) {
            e.ai_count = 3;
            e.flags |= FUMIKO_CLOCK;
            if (!facing) return face;
            return e.count < (corrupt ? 3 : 2) ? set_tile(e, tile[U_SUMMON]) : FIRE;
        }
        if (threatening(p, b, index, target, true)) return FIRE;
        if (!facing) return face;
        if (previous == FIRE) return away;
        if (!e.count) return draw_attack(p,b,e,target,can_retreat,U_UNKNOWN);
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
        if (!e.count) {
            if (e.pattern==1 && !corrupt) {
                // Update history even for a single possible choice.
                int id=((e.flags>>POOL_SHIFT)&POOL_MASK)-1;
                if (id>=0 && id<p.pool_count && p.pools[id].mask==1)
                    remember_pick(p.pools[id],b,id,0);
                return set_tile(e,tile[U_SWIRL]);
            }
            return draw_attack(p,b,e,target,can_retreat,U_UNKNOWN,e.pattern==3);
        }
        if (e.pattern == 3) return e.count == 1 ? FIRE : WAIT;
        if (ready_attack) return FIRE;
        if (valued && clear) return striking(p, b, index, target, toward, away);
        return holds(p, e, U_SUMMON) ? FIRE : WAIT;
    }
    if (e.kind == IEYASU) {
        if (!facing) return face;
        if (e.pattern < 0) return ready_attack ? FIRE : WAIT;
        if (!e.pattern) {
            if(b.count==3 && !(e.flags&(POOL_MASK<<POOL_SHIFT))) e.pattern=4;
            else e.pattern=draw_pattern(p,b,e,target);
            if(!e.pattern) return ready_attack ? FIRE : WAIT;
        }
        if (e.pattern == 1) {
            if (!e.count) return set_tile(e, tile[U_DASH]);
            if (e.count == 1) return set_tile(e, tile[U_PATIENCE]);
            return previous != LOAD && clear ? FIRE : WAIT;
        }
        if (e.pattern == 2) { e.pattern = 0; return away; }
        if (e.pattern == 3 || e.pattern == 4) {
            if (!e.count) {
                if(e.pattern==4) e.flags|=((b.count<=(corrupt?4:3)?DOUBLE:PLAIN)+1)<<EFFECT_SHIFT;
                return set_tile(e, tile[e.pattern == 3 ? U_ORIGIN : U_SUMMON]);
            }
            return previous == LOAD && !corrupt ? WAIT : FIRE;
        }
        if (!e.count) return set_tile(e, tile[U_NAGIBOKU]);
        bool ready = false; int reposition = closest_strike(p, b, index, 1, ready,target);
        return ready ? FIRE : reposition;
    }
    if (e.kind == HIDEYOSHI) {
        if (!facing) return face;
        if(!e.pattern) e.pattern=draw_pattern(p,b,e,target);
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
            if(e.flags&(POOL_MASK<<POOL_SHIFT)) return draw_attack(p,b,e,target,can_retreat,U_UNKNOWN);
            // Keep a hypothetical reply separate from the observed intent.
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
        if (!e.count) return draw_attack(p,b,e,target,can_retreat,U_CHARGE);
        if (e.count == 1 && holds(p, e, U_CHARGE)) return set_tile(e, tile[U_SPEAR]);
        if (ready_attack || !valued) return FIRE;
        return clear ? striking(p, b, index, target, toward, away) : WAIT;
    }
    if (e.kind == SHOGUN_TWO) {
        if (e.first_turn) return WAIT;
        if (!facing) return face;
        if (!e.pattern && e.previous_pattern == 4) set_pattern(e, 5);
        if (!e.pattern) {
            int choice=draw_pattern(p,b,e,target);
            if(choice) set_pattern(e,choice);
        }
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
        if (!e.count) return draw_attack(p,b,e,target,can_retreat,U_SPEAR);
        if (e.count == 1 && holds(p, e, U_EARTH) && mag(e.cell - b.units[target].cell) == 1)
            return set_tile(e, tile[U_SWIRL]);
        if (valued && clear) return striking(p, b, index, target, toward, away);
        return holds(p, e, U_SUMMON) ? FIRE : WAIT;
    }
    if (e.kind == DAISUKE) {
        if (!facing) return face;
        if (previous == FIRE) return away;
        if (previous == LOAD && !(e.flags & CORRUPTED)) return WAIT;
        if (!e.count) return draw_attack(p,b,e,target,can_retreat,U_UNKNOWN);
        if (e.count == 1 && holds(p, e, U_CHARGE)) return previous == LOAD ? WAIT : set_tile(e, tile[U_KATANA]);
        if (ready_attack) return FIRE;
        if (valued && clear) return striking(p, b, index, target, toward, away);
        return holds(p, e, U_SUMMON) ? FIRE : WAIT;
    }
    if (e.kind == REI) {
        if (e.first_turn) {
            e.flags |= (DOUBLE+1)<<EFFECT_SHIFT;
            return set_tile(e, tile[U_SUMMON]);
        }
        if (!facing) return face;
        if (previous == FIRE) return away;
        if (previous == LOAD && !(e.flags & CORRUPTED)) return WAIT;
        if (target == 0 && !e.count) return draw_attack(p,b,e,target,can_retreat,U_UNKNOWN);
        if (target != 0 && (!e.count || (e.count == 1 && !holds(p, e, U_DRAGON)))) {
            e.count = 0;
            return set_tile(e, tile[U_DRAGON]);
        }
        if (e.count == 1 && holds(p, e, U_CHARGE)) return previous == LOAD ? WAIT : set_tile(e, tile[U_DRAGON]);
        if (e.count == 1 && holds(p, e, U_BACK_CHARGE)) return set_tile(e, tile[U_SUMMON]);
        if (holds(p, e, U_SUMMON) || ready_attack) return FIRE;
        return valued && clear ? striking(p, b, index, target, toward, away) : WAIT;
    }
    if (e.first_turn && e.kind >= ASHIGARU && e.kind <= WARDEN) return WAIT;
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
            if (e.last < 0) { b.unknown|=4; return WAIT; }
            e.last = tile[e.last == tile[U_SHURIKEN] ? U_SMOKE : U_SHURIKEN];
            return set_tile(e, e.last);
        }
    } else {
        if (previous == LOAD && !quick) return WAIT;
        if (e.kind == WARDEN) {
            if (!e.count) {
                // Keep the choice across a cancelled load.
                if (e.last < 0) { b.unknown|=4; return WAIT; }
                e.last = tile[named(p, e.last, U_CURSE) ? U_SUMMON : U_CURSE];
                return set_tile(e, e.last);
            }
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
    if (e.kind == STRIDER || e.kind == FUMIKO) {
        // Read occupancy at the time of this move.
        e.cell = run(b, e.cell, dir);
    } else if (inside(b, cell) && at(b, cell) < 0) {
        e.cell = cell;
    }
}
__device__ int enemy_load_effect(const Input& p, const Board& b, const Unit& a, int tile, bool solo_nobu);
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
        soul.queue[soul.count++] = {tile, def.value, def.target, enemy_load_effect(p,b,soul,tile,false)};
        soul.last = tile;
    }
    if (soul.hp > 0 && (soul.flags & HOVERING)) {
        soul.next = -1;
        soul.flags &= ~EFFECT_MASK;
        soul.action = soul_choice(p, b, soul, previous);
        soul.first_turn = 0;
    }
}
// Concurrent actions can leave the final facing unresolved.
__device__ int overlapping_flip(const Board& b, int cell) {
    int turning=-1;
    for (int i=1;i<b.count;++i) {
        const Unit& u=b.units[i];
        if (u.hp<=0 || u.action==WAIT) continue;
        if (u.cell!=cell || (u.action!=FACE_LEFT && u.action!=FACE_RIGHT)) return -1;
        if (u.facing!=(u.action==FACE_LEFT?-1:1)) turning=cell;
    }
    return turning;
}
// Enumerate timing alternatives without assuming equal probabilities.
__device__ bool late_flip(Board& b) {
    bool late=(b.scenario&1)!=0;
    b.scenario/=2;
    if (!b.chance_count) b.first_span=2;
    ++b.chance_count;
    b.chance_span=b.chance_span>1073741823 ? 2147483647 : hi(1,b.chance_span)*2;
    b.copy_weight=-1;
    return late;
}
// Remap hazard owners after both removals and arrivals.
__device__ void compact_enemies(Board& b) {
    for (int k=0; k<b.hazard_count; ++k) {
        int owner=b.hazards[k].owner;
        if (owner<=0) continue;
        if (owner>=b.count) { b.hazards[k].owner=-1; continue; }
        if (b.units[owner].hp<=0) {
            // Preserve references to inactive sources only while their effects persist.
            const Unit& u=b.units[owner];
            b.hazards[k].owner=u.kind==SHOGUN_ONE ? -1 : retired_owner(u);
            continue;
        }
        int removed=0;
        for (int j=1; j<owner; ++j) removed+=b.units[j].hp<=0;
        b.hazards[k].owner-=removed;
    }
    int next=1;
    for (int i=1; i<b.count; ++i) if (b.units[i].hp>0) {
        if (next!=i) b.units[next]=b.units[i];
        ++next;
    }
    b.count=next;
}
__device__ void sort_enemies(Board& b) {
    for (int i=2; i<b.count; ++i) {
        if (b.units[i].cell >= b.units[i-1].cell) continue;
        Unit u=b.units[i]; int j=i;
        while (j>1 && u.cell<b.units[j-1].cell) { b.units[j]=b.units[j-1]; --j; }
        b.units[j]=u;
        for (int k=0; k<b.hazard_count; ++k) {
            int& owner=b.hazards[k].owner;
            if (owner==i) owner=j;
            else if (owner>=j && owner<i) ++owner;
        }
    }
}
__device__ void finish(const Input& p, Board& b, MoveCode move, bool swapped, bool score_only, int flip_cell) {
    b.boosted = 0;
    int extra = p.mindfulness && move.kind == WAIT;
    for (int i = 0; i < b.tiles_count; ++i) {
        Tile& tile = b.tiles[i];
        // Track growth by physical slot across queue edits.
        if (p.defs[tile.shot.id].kind == PATIENCE) {
            if (!queued(b, i)) tile.shot.value = tile.base;
            else if (move.kind != LOAD || move.a != i || tile.free_play)
                tile.shot.value = lo(9, tile.shot.value + 1);
        }
        if (!(move.kind == FIRE && (i == move.a || i == move.b || i == move.c)) && !ready(tile))
            tile.charge = lo(tile.cooldown, tile.charge + 1 + (extra && !queued(b, i)));
    }
    if (!swapped) b.swap_charge = lo(b.swap_cooldown, b.swap_charge + 1 + extra);
    compact_enemies(b);
    sort_enemies(b);
    if (b.relit) return;
    if(b.living.phase_cell && !phase_two(p,b)) b.wave_landed=1;
    if((b.living.act==2 || b.living.act==4) && !b.won && b.units[0].hp>0) {
        bool empty=true;
        for(int j=1;j<b.count;++j) empty&=!!(b.units[j].flags&INANIMATE);
        if(empty && !switch_act(p,b,false)) { b.unknown|=16; b.wave_landed=1; }
    }
    if (b.wave != 999 && !b.won) {
        if (b.count == 2) b.wave = lo(b.wave, b.living.enabled?p.duel.cap:6);
        --b.wave;
        // Positive values encode the known threshold. Negative values encode observed crowding.
        if (!b.last) {
            bool known = b.held > 0;
            // Recheck occupancy after a casualty if the threshold is unknown.
            bool blocked = known ? b.count - 1 >= b.held : (b.held < 0 && b.count - 1 >= -b.held);
            if (b.count>1 && !known && !blocked && b.wave <= 0) b.unknown |= 1;
            if (b.count==1 || (b.wave<=0 && !blocked)) {
                if(!b.living.enabled || !next_wave(p,b)) b.wave_landed=1;
            }
        }
    }
    for (int i = 1; i < b.count; ++i) {
        Unit& e = b.units[i];
        // Only skip intent updates when a discarded probe cannot affect the board.
        score_only &= (e.kind >= ASHIGARU && e.kind <= WARDEN) ||
                      e.kind == PROGENY || e.kind == WALL || e.kind == THORNS;
        // An absent counter leaves a possible summon unresolved.
        if (e.kind == KOWA && b.units[0].hp > 0 && !b.won &&
            b.count - 1 < (e.ai_full > 0 ? e.ai_full : 3)) {
            if (e.ai_wait > 0) --e.ai_wait;
            if (e.ai_wait <= 0) {
                int need=(e.ai_full>0?e.ai_full:3)-(b.count-1);
                if(b.living.enabled && simulate_summon(p,b,i,need)) {
                    int interval=p.duel.summons[e.source].interval;
                    e.ai_wait=interval>0?interval:8;
                } else {
                    b.unknown|=1;
                    b.wave_landed=1;
                }
            }
        }
        e.moved = 0;
        if (e.stun > 0) --e.stun;
        if (e.blind > 0) --e.blind;
    }
    if(b.living.spawned) {
        sort_enemies(b);
    }
    for (int i = 1; !score_only && i < b.count; ++i) {
        Unit& e = b.units[i];
        if (e.flags & HOVERING) continue;
        int previous = e.action;
        e.next = -1;
        e.flags &= ~EFFECT_MASK;
        // Commit the new facing before the next playable snapshot.
        bool late=flip_cell>=0 && e.cell==flip_cell &&
                  (previous==FACE_LEFT || previous==FACE_RIGHT) && late_flip(b);
        if (late) e.facing=-e.facing;
        e.action = enemy_choice(p, b, i, previous);
        if (late) e.facing=-e.facing;
        e.first_turn = 0;
        if (e.action == LEFT || e.action == RIGHT) {
            int cell = e.cell + (e.action == LEFT ? -1 : 1);
            if (!inside(b, cell) || at(b, cell) >= 0) e.action = WAIT;
        }
        for (int k = 0; k < e.count; ++k) {
            if ((e.action == FIRE && named(p, e.queue[k].id, U_VOLLEY)) ||
                p.defs[e.queue[k].id].kind == SKY_SHOT)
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
    if (b.units[0].hp <= 0) b.won = 0;
    else if (b.count == 1 && (b.wave == 999 || b.last) && !(b.unknown & 16)) b.won = 1;
}
__device__ bool free_load(const Board& b, MoveCode move) {
    return move.kind == LOAD && move.a >= 0 && move.a < b.tiles_count && b.tiles[move.a].free_play;
}
__device__ bool unpaid(const Board& after, MoveCode move) {
    return move.kind==UNQUEUE || (move.kind==FLIP && after.free_flip_used) || free_load(after,move);
}
__device__ int enemy_load_effect(const Input& p, const Board& b, const Unit& a, int tile, bool solo_nobu) {
    const Attack& def=p.defs[tile];
    int effect = (a.flags & DOUBLE_ELITE) && !(a.kind == GRAPPLER && tile == p.standard[U_HOOK]) &&
        !(a.kind == SHADOW_DASHER && tile == p.standard[U_CHARGE]) &&
        !(a.kind == KABUKAI && def.kind == MIRROR_COPY) &&
        !(a.kind == WARDEN && tile == p.standard[U_CURSE]) ? DOUBLE : def.effect;
    if ((a.flags & CORRUPTED) && ((a.kind == KOWA && def.kind == SMOKE) ||
            (a.kind == REI && def.kind == SUMMON))) effect = DOUBLE;
    if (solo_nobu && a.kind==NOBUNAGA && def.kind==SUMMON) effect=DOUBLE;
    if (a.kind == SATO && def.kind == MIRROR_COPY)
        effect = (a.flags & CORRUPTED) ? DOUBLE : PLAIN;
    if (def.kind==SUMMON && (a.kind==HIDEYOSHI || a.kind==SOUL ||
        (a.kind==IEYASU && b.count<=((a.flags&CORRUPTED)?4:3)))) effect=DOUBLE;
    int specified=(a.flags&EFFECT_MASK)>>EFFECT_SHIFT;
    if(specified) effect=specified-1;
    return effect;
}
__device__ __noinline__ void step(const Input& p, Board& b, MoveCode move, Events& e,
                                 bool score_only=false, bool observe=false) {
    if (move.kind==UNQUEUE) {
        int k=0;
        while (k<b.queued && b.queue[k]!=move.a) ++k;
        if (!(b.units[0].flags&ALLOW_UNQUEUE) || k==b.queued || move.a<0 || move.a>=b.tiles_count ||
            b.units[0].ice || b.units[0].stun) { b.invalid=1; return; }
        Tile& t=b.tiles[move.a];
        if (p.defs[t.shot.id].kind==PATIENCE) t.shot.value=t.base;
        for (;k+1<b.queued;++k) b.queue[k]=b.queue[k+1];
        b.queue[--b.queued]=0;
        return;
    }
    if (free_load(b,move)) {
        // Free queue edits preserve the turn.
        hero_move(p,b,move,e);
        return;
    }
    bool solo_nobu=b.count==2 && b.units[1].kind==NOBUNAGA;
    if (p.free_flip && move.kind == FLIP) {
        if(b.living.enabled) e.streak=b.living.streak;
        // Value 1 tracks the skill listener. Value 2 records a free action alone.
        if (p.free_flip == 1 && b.free_flip_used) b.units[0].curse = 1;
        hero_flip(p, b, e);
        // A free action can end combat.
        if (b.special == SHARP_TURN && e.kills) {
            compact_enemies(b);
            sato_intermission(b);
            if (b.units[0].hp <= 0) b.won = 0;
            else if (b.count == 1 && !(b.unknown & 16)) {
                if (b.wave == 999 || b.last) b.won = 1; else b.wave_landed = 1;
            }
        }
        b.free_flip_used = 1;
        if(b.living.enabled) b.living.streak=e.streak;
        return;
    }
    if(b.living.enabled) b.living.streak=0;
    b.free_flip_used = 0;
    for(int i=0;i<b.count;++i) {
        Unit& u=b.units[i];
        u.guard=u.counter=u.counter_effect=0; u.flags&=~65536;
    }
    if (b.units[0].stun > 0) --b.units[0].stun;

    bool swapped = false;
    int flip_cell=-1;
    int hero_origin=b.units[0].cell;
    if (move.kind == LEFT || move.kind == RIGHT) {
        int cells[UNITS]; if (b.trap_count) record_cells(b, cells);
        int origin=b.units[0].cell;
        swapped = move_hero(p, b, move.kind == LEFT ? -1 : 1, e);
        if (b.trap_count) spring_traps(p, b, cells, e);
        if (swapped && b.special==SWAP) flip_cell=overlapping_flip(b,origin);
    } else {
        hero_origin=hero_move(p, b, move, e, !observe && b.lights>=0);
        if (b.invalid) return;
    }
    // Retain the submitted action through the enemy response.
    b.units[0].action = move.kind == FIRE ? FIRE : WAIT;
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
        for (int k = 0; k < a.count && a.hp > 0 && b.units[0].hp > 0 && ice_allows_fire(a) && !a.stun; ++k) {
            // Keep physical copies distinct across the volley.
            Shot shot = a.queue[k];
            bool throwing = p.defs[shot.id].kind == CHAKRAM;
            if (throwing) a.queue[k].target = CHAKRAM_IN_FLIGHT;
            fire(p,b,i,shot,move.kind==FIRE && move.b<0,e,hero_origin);
            if (throwing) a.queue[k].target = shot.target;
        }
        a.blind = 0;
        if ((a.kind == SATO || a.kind == KABUKAI) && a.hp > 0 && ice_allows_fire(a) && !a.stun && holds(p,a,U_COPY_MIRROR)) {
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
    if(b.living.curtain) {
        b.living.curtain=0;
        if(!switch_act(p,b,true)) b.wave_landed=1;
    }
    for (int i = 1; i < b.count; ++i) {
        Unit& a = b.units[i];
        if (a.hp <= 0 || a.kind == SOUL || a.action != LOAD || a.count == STACK) continue;
        int tile = a.next >= 0 ? a.next : p.standard[U_UNKNOWN];
        const Attack& def = p.defs[tile];
        int effect=enemy_load_effect(p,b,a,tile,solo_nobu);
        a.queue[a.count++] = {tile, def.value, def.target, effect};
        if (def.kind == UNKNOWN) b.unknown |= 4;
        if (a.next >= 0) a.last = a.next;
    }
    // Resolve effects in snapshot order. Later callbacks may reapply an earlier status.
    const int status_first=b.count;
    for (int i = 0; i < status_first; ++i) {
        Unit& actor=b.units[i];
        if (!on_board(actor)) continue;
        if (actor.poison>0) {
            hit(p, b, -1, i, 1, 0, false, false, false, e);
            --actor.poison;
        }
        if (actor.ice>0) --actor.ice;
    }
    // Process units omitted from the actor snapshot in the delayed phase.
    if (p.mechanical_fixes && soul>=0 && (b.units[soul].flags&HOVERING) &&
        b.units[soul].hp>0 && b.units[soul].poison>0) {
        hit(p,b,-1,soul,1,0,false,false,false,e);
        --b.units[soul].poison;
    }
    for (int i = 0; i < b.count; ++i) if (on_board(b.units[i]) && b.units[i].burn > 0) {
        --b.units[i].burn;
        hit(p, b, -1, i, b.units[i].flags & PLAYER_WALL ? 2 : 1, 0, false, false, false, e);
    }
    arrive_progeny(b,status_first);
    int hazard_first=b.count;
    strike_hazards(p, b, hazards_before, e);
    arrive_progeny(b,hazard_first,hazards_before>1);
    if (soul>=0) soul_turn(p,b,soul,e);
    b.units[0].action = WAIT;
    if (b.lights >= 0) for (int i = 1; i < b.count; ++i) {
        const Unit& u = b.units[i];
        if (u.kind != NOBUNAGA || u.hp <= 0) continue;
        // HP and the enemy reply are settled. The next lighting belongs
        // to a new decision, just like the next wave.
        if (b.previous_hp >= 0 && u.hp < b.previous_hp)
            b.relit = b.wave_landed = 1;
        b.previous_hp = u.hp;
    }
    if (b.drop_count) collect_here(b);
    if (b.living.enabled) b.living.streak=e.streak;
    // A paid turn resets Combo Deal even if encounter forecasts were unavailable.
    if ((p.duel.bonus&4) || (b.living.enabled && b.living.consumed>=0)) b.living.consumed=0;
    finish(p, b, move, swapped, score_only,flip_cell);
}

// Test legality after preceding attacks have resolved.
__device__ int dormant_smoke(const Board& b) {
    return b.count==2 && b.units[1].kind==STATUE && !movable(b,1) &&
           (b.wave==999 || b.last) && !(b.unknown&(1|2|16)) ? b.smoke_mask : 0;
}
// Mark unusable tiles once, before enumerating ordered volleys. A preceding
// displacement can change the target, so discard the mask after such a tile.
struct ShotMask { unsigned skip, changes; };
__device__ __noinline__ ShotMask dark_shots(const Input& p,const Board& b,const int* usable,int count) {
    ShotMask mask={};
    int boss=1;
    while (boss<b.count && !(on_board(b.units[boss]) && in_darkness(b,b.units[boss]))) ++boss;
    if (boss==b.count) return mask;
    for (int i=0;i<count;++i) {
        const Shot& s=b.tiles[usable[i]].shot;
        const Attack& a=p.defs[s.id];
        if (a.kind!=DIRECT) { mask.changes|=1u<<i; continue; }
        int hits[RANGE];
        if (named(p,s.id,U_VOLLEY) ? s.target!=b.units[boss].cell :
            targets(b,0,a,hits)!=1 || hits[0]!=boss) continue;
        if (ineffective_in_darkness(b,b.units[boss],s.effect)) mask.skip|=1u<<i;
    }
    return mask;
}
// Defer a free turn until facing matters. Movement into an empty
// cell, queue edits and waiting all leave that turn available later.
enum Rotation { FIXED_FACING, MAY_FLIP, USE_FACING };
template<class Visitor> __device__ void legal(const Input& p,const Board& b, Visitor& visit, int rotation, bool allow_free_load=true, bool exhaustive=false) {
    const Unit& h=b.units[0];
    bool directed=rotation==USE_FACING;
    if (!directed) visit({WAIT, -1, -1, -1});
    if (h.stun || h.ice) return;
    if (rotation==MAY_FLIP) visit({FLIP, -1, -1, -1});
    if (can_step(b,-1) && (!directed || at(b,h.cell-1)>=0)) visit({LEFT, -1, -1, -1});
    if (can_step(b, 1) && (!directed || at(b,h.cell+1)>=0)) visit({RIGHT, -1, -1, -1});
    int usable[TILES], count = 0;
    for (int i = 0; i < b.queued; ++i) usable[count++] = b.queue[i];
    if (!directed && allow_free_load && (h.flags&ALLOW_UNQUEUE))
        // A free Blade can go straight into FIRE. Unloading it and immediately
        // reloading it would reset its value and recreate a free queue cycle.
        for (int i=0;i<b.queued;++i)
            if (exhaustive || b.tiles[b.queue[i]].free_play!=FREE_BLADE)
                visit({UNQUEUE,b.queue[i],-1,-1});
    int dormant=exhaustive?0:dormant_smoke(b);
    for (int i = 0; i < b.tiles_count; ++i) {
        if (!ready(b.tiles[i]) || queued(b, i) || (dormant&(1<<i))) continue;
        if (b.tiles[i].free_play) {
            if (count>=TILES) return;
            usable[count++] = i;
            if (!exhaustive && (!allow_free_load || b.tiles[i].free_play != FREE_BLADE)) continue;
        }
        if (directed) continue;
        if (b.queued < STACK) visit({LOAD, i, -1, -1});
        if (exhaustive || b.queued==STACK) for (int n = 0; n < b.queued; ++n) {
            // Exclude cycles of equivalent free queue edits.
            if (!exhaustive && b.tiles[i].free_play && b.tiles[b.queue[n]].free_play == FREE_BLADE) continue;
            visit({LOAD, i, b.queue[n], -1});
        }
    }
    ShotMask mask={};
    if (count && b.lights>=0) mask=dark_shots(p,b,usable,count);
    for (int i=0;i<count;++i) {
        if (mask.skip&(1u<<i)) continue;
        visit({FIRE,usable[i],-1,-1});
        unsigned after_i=(mask.changes&(1u<<i)) ? 0:mask.skip;
        for (int j=0;j<count;++j) if (j!=i && !(after_i&(1u<<j))) {
            visit({FIRE,usable[i],usable[j],-1});
            unsigned after_j=(mask.changes&(1u<<j)) ? 0:after_i;
            for (int k=0;k<count;++k) if (k!=i && k!=j && !(after_j&(1u<<k)))
                visit({FIRE,usable[i],usable[j],usable[k]});
        }
    }
}
// Only observed occupants provide cover.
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
        // Use potential cover as a positional preference only.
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
    return severity + lo(255,event.hits)*1024 + lo(1023,event.lost);
}

__device__ void record_window(Plan& r,const Board& b,const Input*,int previous,bool paid) {
    if (r.uses && !r.dose_at) r.dose_at=previous+1;
    if (!paid || !r.alive || r.hits || r.lost || r.revived) return;
    r.intact = r.turns;
    if (r.safe_paid==previous && !r.model_unknown && !b.sampled && !b.uncertain_loot &&
        b.chance_count<=1 && !b.invalid && !b.collected) r.safe_paid=r.turns;
}
__device__ void record_move(Plan& route, const Board& board, MoveCode move, const Events& event,
                            int depth, bool track_progress, int equips, const Input* origin=nullptr) {
    int turn = route.length++;
    route.actions[turn] = move;
    route.policy_equips += equips;
    if (event.special_used) {
        int& bits=turn<32?route.special_steps:route.special_high;
        bits |= (int)(1u << (turn&31));
    }
    if (event.hits || event.lost || event.revived) {
        unsigned& bits=turn<32 ? route.hurt_low:route.hurt_high;
        bits |= 1u << (turn&31);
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
    // Include free prefixes through the first paid turn.
    if (!route.turns) {
        route.first_hits += event.hits;
        route.first_lost += event.lost;
        route.first_shield_breaks += event.shield_breaks;
        route.first_revived += event.revived;
    }
    int previous=route.turns;
    route.turns += !unpaid(board,move);
    if (!turn) route.first_paid=route.turns;
    if (board.chance_count && !route.split) {
        route.split = turn + 1;
        // A mask collision disables pooling to keep observations distinct.
        unsigned seen=0;
        for (int j=1;j<board.count;++j) {
            const Unit& u=board.units[j];
            if (!on_board(u) || !inside(board,u.cell)) continue;
            if (board.copy_weight<0)
                seen=seen*16777619u+(unsigned)((u.cell*16+u.action)*128+u.next+1);
            if (u.ice) seen|=1u<<u.cell;
            if (u.curse) seen|=1u<<(CELLS+u.cell);
            if ((u.flags&(POOL_MASK<<POOL_SHIFT)) && u.action==LOAD && u.next>=0)
                seen=seen*16777619u+(unsigned)((u.cell*128+u.next)*16+((u.flags&EFFECT_MASK)>>EFFECT_SHIFT));
            if (u.kind==SATO || u.kind==KABUKAI) for (int t=0;t<u.count;++t)
                seen=seen*16777619u+(unsigned)(u.queue[t].id*16+u.queue[t].effect);
        }
        route.reveal=seen;
        route.draw_mass=board.chance_count==1 || board.copy_weight<0 ? board.copy_weight : 0;
        // Group outcomes until the next observation. Leave oversized supports unresolved.
        route.span = board.chance_span <= (UNITS-1)*(UNITS-1) ? board.chance_span : board.first_span;
    }
    route.model_unknown |= board.unknown | (board.chance_count && board.chance_span!=route.span ? 8 : 0);
    route.boundary = board.relit ? NEW_LIGHTS : board.wave_landed ? NEXT_WAVE : 0;
    route.lost += event.lost;
    route.revived += event.revived;
    route.shield_breaks += event.shield_breaks;
    int impact = 24 * event.damage + 58 * event.kills + 8 * event.shields;
    if (!route.uses && move.kind!=WAIT && move.kind!=UNQUEUE) {
        // Idle flips and reloading a removed tile cannot earn timing credit.
        bool useful=move.kind!=FLIP || impact>0;
        if (move.kind==LOAD) for (int j=turn-1;j>=0;--j) {
            const MoveCode prior=route.actions[j];
            if (prior.kind==FIRE) break;
            if ((prior.kind==UNQUEUE && prior.a==move.a) ||
                (prior.kind==LOAD && (prior.a==move.a || prior.b==move.a))) { useful=false; break; }
        }
        route.delay+=useful;
    }
    if (!(route.model_unknown&~(1|64)) && !board.sampled) route.covered=route.turns;
    // The bonus only adds an optional item. Held doses can still witness
    // immediate survival without relying on that item or a future pickup.
    if (route.turns==1 && !route.secondary && !board.sampled &&
        route.model_unknown==PENDING_ITEM_DRAW) route.covered=1;
    route.score += impact + 8 * event.reload + 45 * event.heal;
    route.clear = board.units[0].hp > 0 && !(route.model_unknown & (2|4|8|16|128|256|PENDING_ITEM_DRAW)) && (board.won || (board.count == 1 && board.wave_landed));
    route.complete = board.won && board.units[0].hp > 0 && !(route.model_unknown & (2|4|8|16|128|256|PENDING_ITEM_DRAW));
    route.alive = board.units[0].hp > 0;
    if (board.statue_mode) {
        // Compare progress only after survival and resource costs.
        int hp=0, left=0, left_hp=0;
        for (int i=1; i<board.count; ++i) {
            const Unit& u=board.units[i];
            if (u.kind==STATUE) hp=u.hp;
            if (u.kind==SUMMONER) { left_hp=u.hp; left=hi(0,u.hp-u.poison-u.burn); }
        }
        if (board.statue_mode==2 && !board.won && hp && !left_hp) route.statue_fell=1;
        route.statue_value=board.won ? 100000-route.turns*100-route.statue_fell :
            50000-100*hp-1000*(board.statue_mode==2 && !left)+lo(12,left);
        if (!board.won || route.hits || route.lost || route.shield_breaks)
            route.statue_value+=board.statue_space*((route.hits || route.lost || route.shield_breaks) ? 320 : 18);
    }
    if (track_progress) {
        route.progress += hi(1, depth - route.turns + 1) * impact;
        int rank=route.turns*TURN_COST+route.length+route.uses;
        if (!route.arrival && (impact>0 || route.clear)) {
            route.arrival=rank;
            route.first_progress=hi(1,route.turns);
        }
        if (!route.first_kill && (event.kills || route.clear)) route.first_kill=rank;
    }
    record_window(route,board,origin,previous,route.turns>previous);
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
    if (a.health_risk != b.health_risk) return a.health_risk < b.health_risk;
    if (a.shield_breaks != b.shield_breaks) return a.shield_breaks < b.shield_breaks;
    return a.score > b.score;
}
__device__ __noinline__ int best_committed_risk(const Input& p,const Board& board,int& trials,bool verify=false);
__device__ bool exposed(const Board& b) {
    if (b.hazard_count || b.units[0].poison || b.units[0].burn) return true;
    for (int i=1;i<b.count;++i)
        if (b.units[i].action==FIRE && b.units[i].ice<=1 && on_board(b.units[i])) return true;
    return false;
}
// Probes read active slots only. Initialize each slot on append.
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
    __device__ __noinline__ bool rate(MoveCode move,Rated& choice,int& calls) const {
        // A free turn without a queued attack, a swap or a facing effect
        // would just duplicate the same paid choices in the rollout.
        if (move.kind==FLIP && p.free_flip && board.special!=SHARP_TURN &&
            !board.units[0].guard && !board.queued && board.swap_charge!=board.swap_cooldown) {
            int i=0;
            while (i<board.tiles_count && !(board.tiles[i].free_play && ready(board.tiles[i]))) ++i;
            if (i==board.tiles_count) return false;
        }
        Board next; copy_probe(next,board); Events e = {};
        // A rollout must choose from visible state alone.
        next.scenario = 0; next.stream=0;
        ++calls;
        step(p, next, move, e, !watch);
        if (!acceptable(next, move, e)) return false;
        int score = position(next) + 24 * e.damage + 58 * e.kills + e.shields * 8 + e.reload * 8 + e.heal * 45 +
            (next.won || (next.count == 1 && next.wave_landed && !(next.units[0].flags & SATO_ROOM)) ? 500 : 0);
        if (e.special_used && board.special==SWAP && (move.kind==LEFT || move.kind==RIGHT) &&
            into_baru_wall(board,at(board,board.units[0].cell+(move.kind==LEFT?-1:1)))) score-=12;
        if (seek) score+=approach_value(board,next,seek);
        // Check whether removing cover exposes the next attack.
        if (watch && !e.hits && !e.lost && !e.revived && !finished(next) && !next.chance_count &&
            exposed(next) && !(p.free_flip && move.kind==FLIP)) {
            int risk=best_committed_risk(p,next,calls);
            if (risk && risk!=UNKNOWN_RISK) score-=(risk>=DEATH_RISK ? 12000 : 3500);
        }
        choice = {move, score, immediate_health_risk(next, e), e.shield_breaks, e.hits};
        return true;
    }
    __device__ void admit_step(const Rated& choice) {
        MoveCode move=choice.move;
        if (seen++ == wanted) requested = choice;
        if (random_number(seed) % seen == 0) sampled = move;
        int n = lo(count, 5);
        if (count == 6 && !better_step(choice, best[n])) return;
        while (n && better_step(choice, best[n - 1])) { best[n] = best[n - 1]; --n; }
        best[n] = choice;
        count = lo(6, count + 1);
    }
    __device__ void operator()(MoveCode move) {
        Rated choice;
        if (rate(move,choice,trials)) admit_step(choice);
    }
    __device__ MoveCode pick(bool greedy,unsigned draw) const {
        int rank=greedy || draw<42 ? 0 : draw<64 ? 1 : draw<77 ? 2 : draw<86 ? 3 : draw<93 ? 4 : 5;
        if (wanted>=0 && wanted<seen) return requested.move;
        if (!greedy && draw>=95) return sampled;
        // Keep the sample across all moves. Bias the other lanes toward
        // the least immediately damaging group, including shielded choices.
        int tied=1;
        while (tied<count && best[tied].health_risk==best[0].health_risk) ++tied;
        return best[lo(rank,tied-1)].move;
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
        // Keep deterministic item effects independent of loot sampling.
        if (p.duel.bonus&4) {
            // A missing counter cannot be treated as zero. The sampled bonus
            // is diagnostic only, never a held item or a verified continuation.
            bool missing=b.living.consumed<0;
            if (missing || ++b.living.consumed%2==0) {
                b.unknown|=PENDING_ITEM_DRAW;
                if (!missing && b.stream) {
                    unsigned parent=b.stream;
                    b.stream=b.living.loot_seed?b.living.loot_seed:((parent^0xc6ef3720u)|1u);
                    shadow_pickup(b,b.units[0].cell,1+simulation_index(b,DICE));
                    b.living.loot_seed=b.stream;
                    b.stream=parent;
                }
            }
        }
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
    if (p.reserve_items) return false;
    if (option<1 || option>DICE || b.stock[option]<=0 || b.bag_count<=0 || !(b.potions & (1 << option))) return false;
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
__device__ bool dice_affects(const Unit& u) {
    return on_board(u) && u.kind!=SOUL && u.ice<=1;
}
__device__ bool dice_fixed(const Board& b) {
    for (int i=1;i<b.count;++i) if (dice_affects(b.units[i])) return false;
    return true;
}
__device__ bool dice_frees_slot(const Board& b) {
    return b.stock[DICE] && b.drop_count && b.bag_count==b.bag_slots && dice_fixed(b);
}
__device__ bool can_change_board(const Input& p, int option) {
    const Board& b=p.board;
    if (option && (p.reserve_items || b.units[0].ice || b.units[0].stun)) return false;
    if (option==DICE) return false; // Enumerate D6 only in its own observation phase.
    if (usable_potion(p,b,option)) return true;
    // Count the item use even when a pickup fills the slot again.
    return option>0 && option<DICE && b.stock[option] && b.bag_count>=b.bag_slots &&
           b.units[0].hp<b.units[0].maximum && b.drop_count && target_distance(b,HEAL)<=CELLS;
}
// Match the opening order exactly, including queue indices.
enum { SAVED_SECONDS=64 };
struct Seconds { unsigned short commands[SAVED_SECONDS]; };
__device__ unsigned short save_move(MoveCode m) {
    return (unsigned short)(m.kind+16*(m.a+1)+256*(m.b+1)+4096*(m.c+1));
}
__device__ MoveCode saved_move(unsigned short v) {
    return {v&15,((v>>4)&15)-1,((v>>8)&15)-1,((v>>12)&15)-1};
}
// Rank the moves already simulated by the opening pass. Unknowns and
// unfinished free edits cannot establish unavoidable damage.
enum OpeningRank { FATAL_OPEN, HURT_OPEN, POSSIBLE_ESCAPE, IMMEDIATE_WIN };
__device__ int opening_rank(const Board& b,const Events& e,MoveCode m) {
    if (b.invalid || b.chance_count || b.sampled || b.latent || b.uncertain_loot ||
        (b.unknown&~64) || (unpaid(b,m) && !finished(b))) return POSSIBLE_ESCAPE;
    if (b.units[0].hp<=0) return FATAL_OPEN;
    if (e.lost || e.revived) return HURT_OPEN;
    return b.won && !b.unknown && !e.wasted && !e.hits && !e.shield_breaks ? IMMEDIATE_WIN : POSSIBLE_ESCAPE;
}
struct CountMoves {
    const Input& p; const Board& board; int count, trials;
    Seconds* cache;
    bool free_prefix;
    int reply_rank;
    __device__ __noinline__ void operator()(MoveCode move) {
        Board next; copy_probe(next,board); Events e = {};
        ++trials;
        step(p, next, move, e, !free_prefix);
        if (!acceptable(next,move,e)) return;
        if (free_prefix) reply_rank=hi(reply_rank,lo(POSSIBLE_ESCAPE,opening_rank(next,e,move)));
        if (cache && count<SAVED_SECONDS) cache->commands[count]=save_move(move);
        ++count;
    }
};
__device__ bool makes_progress(const Plan& p) { return p.clear || p.progress > 0; }
// Progress is measured in paid turns. A missing hit at a short cutoff must
// never outrank a real hit on a longer line.
__device__ int progress_turn(const Plan& a) {
    return makes_progress(a) && a.first_progress>0 && a.first_progress<=hi(1,a.turns)
        ? a.first_progress : DEPTH+1;
}
__device__ int progress_rank(const Plan& a) {
    if (!makes_progress(a)) return NO_PROGRESS;
    return a.arrival ? a.arrival : progress_turn(a)*TURN_COST+hi(1,a.length);
}
__device__ int kill_rank(const Plan& a) { return a.first_kill ? a.first_kill : NO_PROGRESS; }
// A wave boundary leaves the rest of the fight unresolved.
// Take maxima across outcomes and add only successive events on the same branch.
// Saturate each cost independently to prevent carry into higher priorities.
// Lexicographic packed cost: death, revivals, gross HP loss, hits, shields.
// Use the same ordering in rollout, pruning, hidden replies and final selection.
enum { HIT_UNIT=256, HEALTH_UNIT=HIT_UNIT*256, RAISE_UNIT=HEALTH_UNIT*1024, FATAL_UNIT=RAISE_UNIT*4,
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
    int actual=plan_cost(a);
    if (!a.response) return actual;
    int opening=harm(false,a.first_revived,a.first_lost,a.first_shield_breaks,a.first_hits);
    return hi(actual,plus_harm(opening,a.response));
}
__device__ bool checked_reply(const Plan& a) { return !a.reply_partial && !protected_cost(a); }
__device__ int protected_shields(const Plan& a) { return protected_cost(a)&255; }
__device__ int compare_replies(const Plan& a,const Plan& b) {
    if (!(a.response|b.response|a.reply_partial|b.reply_partial)) return 0;
    int x=protected_cost(a),y=protected_cost(b);
    if (x!=y) return x<y?1:-1;
    if (!!a.reply_partial!=!!b.reply_partial) return a.reply_partial?-1:1;
    return 0;
}
__device__ bool unhurt(const Plan& p) { return p.alive && !p.revived && !p.hits && !p.lost; }
__device__ bool finished_leaf(const Plan& p,int limit=RAISE_UNIT) {
    return p.complete && p.alive && !p.revived && !p.sampled_events &&
           !(p.model_unknown&~64) && !p.reply_partial && protected_cost(p)<limit;
}
__device__ bool solved_unhurt(const Plan& p) {
    return !p.hits && !p.lost && finished_leaf(p,HIT_UNIT);
}
// Require all outcomes to certify a decision.
__device__ bool clean_win(const Plan& p) {
    return solved_unhurt(p) && (!p.split || (p.span>0 && p.samples==p.span));
}
// Unknown probabilities contribute the worst observed cost, never a fictitious
// uniform distribution. Use a fixed key for each plan, independent of its rival.
__device__ bool weighted(const Plan& p) {
    return p.mass>0 && !p.reply_partial && !p.sampled_events && !(p.model_unknown&~64) &&
           (!p.split || (p.span>0 && p.samples==p.span)) && !p.response;
}
__device__ int compare_chance(const Plan& a,const Plan& b) {
    bool wa=weighted(a), wb=weighted(b);
    if (!wa && !wb) return 0;
    long long m=wa?a.mass:1, n=wb?b.mass:1;
    long long d=(wa?a.clean_mass:int(protected_cost(a)<HIT_UNIT))*n-
                (wb?b.clean_mass:int(protected_cost(b)<HIT_UNIT))*m;
    if (!d) d=(wb?b.hit_mass:(protected_cost(b)/HIT_UNIT)&255)*m-
              (wa?a.hit_mass:(protected_cost(a)/HIT_UNIT)&255)*n;
    if (!d) d=(wb?b.lost_mass:(protected_cost(b)/HEALTH_UNIT)&1023)*m-
              (wa?a.lost_mass:(protected_cost(a)/HEALTH_UNIT)&1023)*n;
    return (d>0)-(d<0);
}
// Free actions and inventory uses still count as commands.
__device__ int command_count(const Plan& p) {
    return p.policy_commands ? p.policy_commands : p.length+p.uses;
}
__device__ int equip_count(const Plan& p) {
    if (p.policy_commands || p.policy_equips) return p.policy_equips;
    int equips=0;
    for(int i=0;i<p.length;++i) equips+=(p.actions[i].kind==LOAD);
    return equips;
}
__device__ int command_tie(const Plan& a,const Plan& b) {
    int d=command_count(b)-command_count(a);
    return d ? d : equip_count(b)-equip_count(a);
}
// Stable order includes physical slots, even for two identical attacks.
__device__ int stable_order(const Plan& a,const Plan& b) {
    if (a.potion!=b.potion) return b.potion-a.potion;
    for (int i=0;i<lo(a.length,b.length);++i) {
        if (a.before[i]!=b.before[i]) return a.before[i]<b.before[i]?1:-1;
        MoveCode x=a.actions[i], y=b.actions[i];
        if (x.kind!=y.kind) return y.kind-x.kind;
        if (x.a!=y.a) return y.a-x.a;
        if (x.b!=y.b) return y.b-x.b;
        if (x.c!=y.c) return y.c-x.c;
    }
    if (a.length!=b.length) return b.length-a.length;
    return b.root-a.root;
}
__device__ int compare_spend(const Plan& a,const Plan& b) { return b.uses-a.uses; }
__device__ int effort_order(const Plan& a,const Plan& b) {
    int effort=command_tie(a,b);
    if (effort) return effort;
    if (a.turns!=b.turns) return b.turns-a.turns;
    if (a.uses && a.delay!=b.delay) return a.delay-b.delay;
    return 0;
}
__device__ int compare_cost(const Plan& a,const Plan& b,bool keep_ties=false,bool wave=false) {
    int d=compare_spend(a,b);
    if (!d) d=protected_shields(b)-protected_shields(a);
    if (!d && wave) d=b.turns-a.turns;
    if (!d) d=effort_order(a,b);
    return d || keep_ties ? d : stable_order(a,b);
}
__device__ bool known_group(const Plan& p) {
    return !p.reply_partial && !p.sampled_events && !(p.model_unknown&~(p.boundary?65:64)) &&
           (!p.split || (p.span>0 && p.samples==p.span));
}
__device__ bool covers(const Plan& p,int depth) {
    return known_group(p) && (p.complete || !p.alive || p.boundary || p.covered>=depth);
}
// Shields remain a resource tie-breaker after the choice to spend an item.
__device__ int injury_rank(int cost) {
    // The wire encoding stores HP above hits. Compare hits first without
    // changing that encoding for the readers of old saved games.
    return (cost/RAISE_UNIT)*262144 + ((cost/HIT_UNIT)&255)*1024 + ((cost/HEALTH_UNIT)&1023);
}
__device__ int first_injury(const Plan& a) {
    return injury_rank(harm(false,a.first_revived,a.first_lost,0,a.first_hits));
}
__device__ bool armed_boundary(const Plan& a) { return a.boundary && a.urgent; }
__device__ bool clean_wave(const Plan& a) {
    return a.wave_ready && a.boundary && !a.complete && a.clear && !a.urgent &&
           unhurt(a) && known_group(a) && protected_cost(a)<HIT_UNIT &&
           (a.split || a.covered>=a.turns);
}
// Comparing individual outcomes omits group certificates. Retaining a
// matched continuation ignores only the last physical-slot tie breaker.
enum PlanOrder { POLICY_ORDER, LEAF_ORDER, PRESERVE_TIES };
// One ordering for completed rollouts and every reduction of those rollouts.
// Enemy draws change the outcome of a route, never the order of the objectives.
__device__ int compare_plan(const Plan& a,const Plan& b,PlanOrder order=POLICY_ORDER) {
    if (!a.length || !b.length) return !!a.length - !!b.length;
    if (a.alive!=b.alive) return a.alive-b.alive;
    if (!a.alive && a.turns!=b.turns) return a.turns-b.turns;
    int x=injury_rank(protected_cost(a)), y=injury_rank(protected_cost(b));
    if (x!=y) return x<y ? 1:-1;
    if (a.uses!=b.uses) return b.uses-a.uses;
    const bool leaf=order==LEAF_ORDER, ties=order==PRESERVE_TIES;
    bool wa=leaf ? solved_unhurt(a):clean_win(a);
    bool wb=leaf ? solved_unhurt(b):clean_win(b);
    if (wa!=wb) return wa?1:-1;
    if (wa) return compare_cost(a,b,ties);
    x=first_injury(a); y=first_injury(b);
    if (x!=y) return x<y?1:-1;
    if (a.complete!=b.complete) return a.complete-b.complete;
    if (!leaf) {
        if (known_group(a)!=known_group(b)) return known_group(a)?1:-1;
        int chance=compare_chance(a,b);
        if (chance) return chance;
    }
    if (protected_shields(a)!=protected_shields(b)) return protected_shields(b)-protected_shields(a);
    if (clean_wave(a)!=clean_wave(b)) return clean_wave(a)?1:-1;
    if (clean_wave(a)) return compare_cost(a,b,ties,true);
    if (a.clear!=b.clear) return a.clear-b.clear;
    if (a.intact!=b.intact && (a.hits || b.hits || a.lost || b.lost)) return a.intact-b.intact;
    if (makes_progress(a)!=makes_progress(b)) return makes_progress(a)?1:-1;
    if (progress_rank(a)!=progress_rank(b)) return progress_rank(b)-progress_rank(a);
    if (kill_rank(a)!=kill_rank(b)) return kill_rank(b)-kill_rank(a);
    if (a.statue_value!=b.statue_value) return a.statue_value-b.statue_value;
    if (a.progress!=b.progress) return a.progress-b.progress;
    if (a.urgent!=b.urgent) return b.urgent-a.urgent;
    if (a.covered!=b.covered) return a.covered-b.covered;
    int effort=effort_order(a,b);
    if (effort) return effort;
    if (a.readiness!=b.readiness) return a.readiness-b.readiness;
    if (a.trade!=b.trade) return a.trade-b.trade;
    if (a.stock_gain!=b.stock_gain) return a.stock_gain-b.stock_gain;
    if (a.continued!=b.continued) return a.continued-b.continued;
    return ties?0:stable_order(a,b);
}
__device__ bool hurt_at(const Plan& p,int k) {
    return k>=0 && k<p.length && ((k<32?p.hurt_low:p.hurt_high)&(1u<<(k&31)));
}
__device__ bool injury_branch(const Plan& z,const Plan& a) {
    if (!z.length || !(z.hits || z.lost || z.revived) || !a.length || !a.alive ||
        a.uses<1 || a.potion==DICE || !a.dose_at ||
        injury_rank(protected_cost(a))>=injury_rank(protected_cost(z))) return false;
    int k=0, item=a.potion;
    while (!item && ++k<a.length) item=a.before[k]&15;
    if (!item || item>=DICE || !hurt_at(z,k) || (z.split && k>=z.split) ||
        (a.split && k>=a.split)) return false;
    for (int j=0;j<k;++j) if (!same_move(a.actions[j],z.actions[j])) return false;
    return true;
}
__device__ int permission(const Output& o,const Plan& a) {
    if (!injury_branch(o.baseline,a)) return SAVE_ITEM;
    return !o.baseline.alive ? PREVENT_DEATH :
           a.revived<o.baseline.revived ? PREVENT_REVIVAL : PREVENT_DAMAGE;
}
__device__ void offer(Output& o,const Plan& p) {
    if (!p.length) return;
    if (p.uses) {
        if (injury_branch(o.baseline,p) && compare_plan(p,o.relief)>0) o.relief=p;
        return;
    }
    if (p.potion || p.before[0]) return;
    o.selection.zero_intact=hi(o.selection.zero_intact,p.intact);
    if (clean_win(p) && compare_plan(p,o.certified)>0) o.certified=p;
    if (compare_plan(p,o.baseline)>0) {
        if (o.baseline.length) o.runner=o.baseline;
        o.baseline=p;
    } else if (compare_plan(p,o.runner)>0) o.runner=p;
}
__device__ void select_policy(Output& o) {
    if (o.selection.stop || o.selection.reason==REROLL_SURVIVAL) return;
    int reason=permission(o,o.relief);
    if (reason && compare_plan(o.relief,o.baseline)>0) {
        o.runner=o.baseline;
        o.best=o.relief;
        o.selection.reason=reason;
    } else {
        o.best=o.baseline;
        o.selection.reason=SAVE_ITEM;
    }
}
__device__ bool reached_safely(const Plan& p) {
    return p.arrival>0 && unhurt(p) && !p.sampled_events && !p.reply_partial &&
        !(p.model_unknown&~(p.boundary?65:64)) && protected_cost(p)<HIT_UNIT &&
        p.covered>=p.arrival/TURN_COST &&
        (p.complete || p.covered>=(p.boundary ? p.turns:p.horizon));
}
__device__ bool same_prefix(const Plan& a, const Plan& b, int length) {
    if (a.potion != b.potion) return false;
    for (int k=0;k<length;++k) if (a.before[k]!=b.before[k]) return false;
    for (int i = 0; i < length; ++i) if (!same_move(a.actions[i], b.actions[i])) return false;
    return true;
}
// Board, Events and Plan contain only initialized 32-bit fields.
// Inactive storage may prevent a merge but cannot make unequal states equal.
template<class T> __device__ __noinline__ bool same_turn_data(const T& a,const T& b) {
    const unsigned* x=(const unsigned*)&a;
    const unsigned* y=(const unsigned*)&b;
    const int words=sizeof(T)/sizeof(unsigned);
    static_assert(sizeof(T)%sizeof(unsigned)==0,"unaligned record");
    int k=0;
    for (;k+32<=words;k+=32) {
        unsigned diff=0;
#pragma unroll
        for (int j=0;j<32;++j) diff|=x[k+j]^y[k+j];
        if (diff) return false;
    }
    for (;k<words;++k) if (x[k]!=y[k]) return false;
    return true;
}
__device__ bool ao_incomplete(const Input& p,const Board& b,bool paid);
__device__ bool ao_pending_draw(const Input& p,const Board& b,bool paid);
__device__ bool unobserved_turn(const Board& b) {
    return b.chance_count || b.sampled || b.latent || b.uncertain_loot ||
           (b.unknown&~1) || ((b.unknown&1) && !b.wave_landed);
}
struct CommittedTurn {
    const Input& p; const Board& board; int risk; int* trials; int prior_lost, prior_revived, prior_hits;
    bool verify, missing;
    __device__ __noinline__ void operator()(MoveCode move) {
        if (risk == 0) return;
        Board after; copy_probe(after,board);
        Events event = {};
        ++*trials;
        step(p, after, move, event, !verify);
        if (!acceptable(after, move, event)) return;
        if (verify && unobserved_turn(after)) { missing=true; return; }
        if (after.chance_count || (after.unknown & (2|4|8|16|128|256))) return;
        event.lost+=prior_lost;
        event.revived+=prior_revived;
        event.hits+=prior_hits;
        risk = lo(risk, immediate_health_risk(after, event));
    }
};
// One paid turn. A known survivor witnesses an option, while claiming that
// every response loses requires the full set of modelled alternatives.
__device__ __noinline__ int best_committed_risk(const Input& p,const Board& board,int& trials,bool verify) {
    CommittedTurn best={p,board,UNKNOWN_RISK,&trials,0,0,0,verify,false};
    legal(p,board,best,!p.free_flip,false);
    if (p.free_flip && best.risk && !board.units[0].ice && !board.units[0].stun) {
        ++trials;
        Board turned; copy_probe(turned,board);
        Events event={};
        step(p,turned,{FLIP,-1,-1,-1},event);
        if (turned.invalid || turned.chance_count || (turned.unknown & (2|4|8|16|128|256)) ||
            (verify && unobserved_turn(turned))) best.missing=true;
        else if (finished(turned)) best.risk=lo(best.risk,immediate_health_risk(turned,event));
        else {
            CommittedTurn next={p,turned,best.risk,&trials,event.lost,event.revived,event.hits,verify,false};
            legal(p,turned,next,false,false);
            best.risk=next.risk;
            best.missing|=next.missing;
        }
    }
    return verify && best.missing && best.risk>=DEATH_RISK ? UNKNOWN_RISK : best.risk;
}
// D6 changes enemy intentions. Missing sources and an additional item draw
// cannot be settled by enumerating intentions alone.
__device__ bool dice_context(const Input& p) {
    const Board& b=p.board;
    if (ao_incomplete(p,b,false) || ao_pending_draw(p,b,false) || b.invalid || finished(b)) return false;
    if ((p.duel.bonus&4) &&
        (b.living.consumed<0 || b.living.consumed%2)) return false;
    for (int i=1;i<b.count;++i) {
        const Unit& enemy=b.units[i];
        if (enemy.hp>0 && enemy.kind!=SOUL &&
            (!on_board(enemy) || !inside(b,enemy.cell) || at(b,enemy.cell)!=i)) return false;
    }
    return true;
}

extern "C" __global__ void dice_baseline(const Input* input, Output* result) {
    if (result->budget && !result->dice_trials) return;
    if (!dice_context(*input)) {
        if (!threadIdx.x) result->dice_baseline=UNKNOWN_RISK;
        return;
    }
    __shared__ int risk[POTION_ARMS];
    int option = threadIdx.x;
    if (option < POTION_ARMS && can_change_board(*input, option)) {
        Board board = input->board;
        potion(*input, board, option);
        int trials=0;
        risk[option] = unobserved_turn(board) ? UNKNOWN_RISK : best_committed_risk(*input,board,trials,true);
        atomicAdd(&result->transitions,trials);
    } else if (option < POTION_ARMS) risk[option] = -1;
    __syncthreads();
    if (!option) {
        int best = UNKNOWN_RISK;
        bool missing=false;
        for (int i=0;i<POTION_ARMS;++i) if (risk[i]>=0) {
            missing|=risk[i]==UNKNOWN_RISK;
            best=lo(best,risk[i]);
        }
        result->dice_baseline=missing && best>=DEATH_RISK ? UNKNOWN_RISK : best;
    }
}

struct Rerolled { int actions[4]; int count; };
__device__ Rerolled reroll_options(const Board& board, int i) {
    const Unit& enemy = board.units[i];
    if (!dice_affects(enemy)) return {{enemy.action}, 1};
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
    if (result->dice_baseline<DEATH_RISK || result->dice_baseline>=UNKNOWN_RISK ||
        (result->budget && !result->dice_trials)) return;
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
    if (total>DICE_OUTCOME_LIMIT || lane>=total ||
        (result->budget && total!=result->dice_trials)) return;
    potion(p,board,DICE);
    int outcome = lane;
    bool revealed = !board.invalid && !unobserved_turn(board);
    for (int i = 1; i < board.count; ++i) {
        Unit& enemy = board.units[i];
        if (!dice_affects(enemy)) continue;
        enemy.action = rolls[i].actions[outcome % rolls[i].count];
        outcome /= rolls[i].count;
        enemy.next = -1;
        enemy.flags &= ~EFFECT_MASK;
        if (enemy.action != FIRE) continue;
        for (int j = 0; j < enemy.count; ++j) {
            Shot& shot = enemy.queue[j];
            if (named(p, shot.id, U_VOLLEY) || p.defs[shot.id].kind == SKY_SHOT) shot.target = board.units[0].cell;
            if (p.defs[shot.id].kind == UNKNOWN) revealed = false;
        }
    }
    int trials=0;
    atomicMax(&result->dice_worst, revealed ? best_committed_risk(p,board,trials,true) : UNKNOWN_RISK);
    atomicAdd(&result->transitions,trials);
    atomicAdd(&result->dice_checked, 1);
}

extern "C" __global__ void choose_dice(Output* result) {
    if (result->best.alive || result->baseline.alive || !result->dice_checked ||
        result->dice_checked!=result->selection.dice_reserved || result->dice_checked!=result->dice_outcomes ||
        result->dice_baseline<DEATH_RISK || result->dice_baseline>=UNKNOWN_RISK ||
        result->dice_worst>=DEATH_RISK || !result->baseline.length) return;
    Plan use = {};
    use.potion = DICE;
    use.uses = 1;
    use.alive = 1;
    use.revived = result->dice_worst >= REVIVAL_RISK;
    use.lost = use.first_lost = result->dice_worst % 1024;
    use.hits = use.first_hits = result->dice_worst % REVIVAL_RISK / 1024;
    use.model_unknown = 32; // Replan after observing the reroll.
    result->runner = result->best;
    result->best = use;
    result->selection.reason=REROLL_SURVIVAL;
    result->selection.emergency=1;
}

// Inspect one explicit transition without running a search.
extern "C" __global__ void inspect_step(const Input* input, Board* out, Events* events, MoveCode move, int option) {
    if (blockIdx.x || threadIdx.x) return;
    Board board = input->board;
    Events outcome = {};
    potion(*input, board, option);
    // Negative codes stop the trace after an item use.
    if (move.kind>=0) step(*input, board, move, outcome,false,true);
    *out = board;
    *events = outcome;
}


// Replay the same commands in independent simulated worlds.
extern "C" __global__ void inspect_paths(const Input* p,const MoveCode* moves,int* trace,int lanes,int steps,int potion_id,int selector) {
    int id=blockDim.x*blockIdx.x+threadIdx.x;
    if(id>=lanes) return;
    Board b=p->board;
    b.stream=(unsigned)(id+1)*2654435761u;
    b.scenario=selector;
    potion(*p,b,potion_id);
    int hits=0,lost=0,revived=0;
    for(int j=0;j<steps;++j) {
        Events e={};
        if(!b.invalid && !finished(b)) step(*p,b,moves[j],e,false,true);
        hits+=e.hits; lost+=e.lost; revived+=e.revived;
        int* out=trace+64*(steps*id+j);
        out[0]=b.invalid;out[1]=b.unknown;out[2]=b.wave;
        out[3]=b.living.waves_entered;out[4]=b.living.spawned;out[5]=b.living.trials;
        out[6]=b.living.coins;out[7]=b.living.items;out[8]=b.living.last_item;
        out[9]=b.bag_count;out[10]=b.coins;out[11]=b.living.expected;
        out[12]=b.draws;out[13]=b.rejected;out[14]=b.sampled;out[15]=b.count;
        out[16]=hits;out[17]=lost;out[18]=revived;out[19]=b.won;out[20]=b.wave_landed;
        out[21]=b.living.streak;out[22]=b.living.simulated_loot;
        out[23]=b.living.drop_counts[0];out[24]=b.living.drop_counts[1];out[25]=b.living.drop_counts[2];
        out[26]=b.copy_weight;out[27]=b.copy_slot;
        for(int k=0;k<CELLS;++k) {
            int at_k=at(b,k);
            if(at_k<0) {out[28+3*k]=out[29+3*k]=out[30+3*k]=-1;continue;}
            const Unit& u=b.units[at_k];
            out[28+3*k]=u.kind | (u.hp<<8) | (int(u.facing>0)<<20) | (u.curse<<24);
            out[29+3*k]=u.flags;
            out[30+3*k]=u.action | ((u.next+1)<<8) | ((u.copied+2)<<16);
        }
    }
}

// Each route ends at a terminal state, an observation boundary or the common horizon.
// Count legal move probes separately as transitions.
enum { ROOTS = MAX_FIRST * POTION_ARMS, FINALISTS = 4, HISTORY = 32 };
enum { PRIMARY = 0, EXTEND = 2 };
struct Request {
    Input data;
    Plan hint;
    int depth, budget, follow, force_progress, seq, turn, room, prev_action, reset, held_count, adaptive;
};
struct Journal {
    Input boards[HISTORY];
    int turns[HISTORY];
    int size, head, last_seq, turn, room, hp, shield, repeating, potion_count, facing, stalled;
    int deadline;
    Plan previous, control, future[ACTIONS];
    int future_count;
};
struct Lane {
    Board board;
    Plan plan;
    unsigned rng, initial_stream;
    int wanted, search_id, protected_path, greedy, forced, trials, stage, seek, item_mode, seed_index;
};
struct Partner { int parent, outcome; };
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
struct AoExpansion { int count, groups, flags, weight, needed, trials; };
__device__ bool ao_closed(const AoExpansion& x) {
    return x.count>0 && x.groups>0 && !(x.flags & ~AO_UNWEIGHTED);
}

__device__ __noinline__ AoExpansion ao_expand(const Input&,const Board&,MoveCode,AoOutcome*,int);
__device__ __noinline__ AoExpansion ao_expand_item(const Input&,const Board&,int,AoOutcome*,int);
// All search modes share the route buffers and the same budget. A fork
// stores a position before a command and the other moves legal there.
enum SearchPass { OPEN, CHANGE_ONE, CHANGE_TWO, USE_ITEM };
struct Prefix { Board board; Plan plan; };
struct Fork {
    int at, item, count, original;
    unsigned short moves[MAX_FIRST];
};
// Each distinct item state owns the best suffix found without a further
// item. The time horizon is always relative to the original board.
enum { ITEM_CAP=ROUTES/4 };
struct ItemNode {
    Prefix start;
    Fork actions;
    Plan best;
    int parent, cursor, rotation, expanded, child, repaired;
};
struct Work {
    Lane lanes[2][ROUTES];
    Plan rows[ROUTES];
    int jobs[MAX_FIRST], rank[MAX_FIRST], probes[MAX_FIRST], roots[MAX_FIRST];
    MoveCode openings[MAX_FIRST];
    int base[ROUTES], coin[ROUTES], seek[ROUTES], item_mode[ROUTES];
    unsigned policy[ROUTES], initial_stream[ROUTES];
    Partner siblings[ROUTES];
    int n, base_cap, root_cursor, seed_pairs, pairs, firsts, combos, phase;
    int extra, goal, repeat, dice_budget, prior_root;
    int reduced[ROUTES], source[ROUTES], position[ROUTES];
    int full_slot[ROUTES], pair_slot[ROUTES];
    int batch, previous_count, grouped, scratch[ROUND_HASH];
    int potential, allow_items, copy_span, pass, safe_opening, root_start;
    Plan prior, control, anchor;
    int matched, following, stalled, window;
    Seconds seconds[MAX_FIRST];
    Prefix prefix[ACTIONS];
    Fork forks[ACTIONS];
    int forks_count, distinct, next_job, cutoff, first_hurt, changes, mode;
    ItemNode nodes[ITEM_CAP];
    int node_count, generation_begin, generation_end, group_end, branch[ROUTES], action[ROUTES];
    int node_keys[2*ITEM_CAP], winner;
};
extern "C" __global__ void layout(unsigned long long* result) {
    if (blockIdx.x || threadIdx.x) return;
    result[0]=sizeof(Board); result[1]=sizeof(Input); result[2]=sizeof(Events);
    result[3]=sizeof(Plan); result[4]=sizeof(Output); result[5]=sizeof(Request);
    result[6]=sizeof(Work); result[7]=sizeof(Journal);
    result[8]=sizeof(Openings); result[9]=sizeof(Lane);
    Output* o=(Output*)0;
    result[10]=(unsigned long long)&o->plans;
    result[11]=(unsigned long long)&o->baseline;
    result[12]=(unsigned long long)&o->relief;
    result[13]=(unsigned long long)&o->selection;
    result[14]=(unsigned long long)&o->best.before;
    result[15]=(unsigned long long)&o->best.delay;
}
__device__ bool exact_input(const Input& lhs, const Input& rhs) {
    // Compare fully initialized input bytes only.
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
    // Invalidate cached continuations after an uncertain transition.
    if (finished(b) || b.invalid || b.unknown || b.chance_count || b.uncertain_loot ||
        b.sampled || b.relit) return false;
    // Normalize only inactive storage and private bookkeeping.
    for (int i=b.count;i<UNITS;++i) b.units[i]={};
    for (int i=0;i<b.count;++i) {
        for (int j=b.units[i].count;j<STACK;++j) b.units[i].queue[j]={};
        b.units[i].moved=0;
        // Check the observed effect before normalizing its encoding.
        Unit& u=b.units[i];
        if (i && i<fresh.board.count && u.action==LOAD && u.next>=0 &&
            !(u.flags&EFFECT_MASK) && (fresh.board.units[i].flags&EFFECT_MASK)) {
            int effect=enemy_load_effect(previous,b,u,u.next,b.count==2 && u.kind==NOBUNAGA);
            if (((fresh.board.units[i].flags&EFFECT_MASK)>>EFFECT_SHIFT)!=effect+1) return false;
            u.flags|=(effect+1)<<EFFECT_SHIFT;
        }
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
    // Drop transient free-action markers when matching the next snapshot.
    if (previous.free_flip==2 && fresh.free_flip==2) b.free_flip_used=0;
    return exact_input(after,fresh);
}
struct RawMoves {
    Openings& list;
    __device__ void operator()(MoveCode m) {
        if (list.count<MAX_FIRST) list.items[list.count++]={m,-1};
    }
};
// Only extend a free rotation sequence if it leads to a verified hit.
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
__device__ int next_rotation(const Input& p,const Board& b,int previous) {
    if (previous!=FLIP || !p.free_flip || kick_in_reach(p,b)) return MAY_FLIP;
    // A turn can itself attack or change which side a guard protects.
    if (b.special==SHARP_TURN || b.units[0].guard) return FIXED_FACING;
    return USE_FACING;
}

__device__ bool can_open_flip(const Input&,const Board& b) {
    return !b.units[0].ice && !b.units[0].stun;
}
__device__ int dice_size(const Input& p) {
    if (p.board.units[0].ice || p.board.units[0].stun || p.board.stock[DICE]<=0 ||
        !(p.board.potions & (1<<DICE)) || (dice_fixed(p.board) && !dice_frees_slot(p.board))) return 0;
    int count=1;
    for (int i=1;i<p.board.count;++i) count*=reroll_options(p.board,i).count;
    return count;
}
// Advance a chosen line only after the observed command matched. A paid
// step consumes one turn of coverage. Never carry a planned injury, a
// future dose or an unaccounted shield break across a turn boundary.
__device__ bool pop_command(const Input& p,Plan& v,bool paid=false) {
    if (v.length<2 || v.first_paid!=paid || v.split==1 || hurt_at(v,0) || v.potion) return false;
    if (paid) {
        if (!unhurt(v) || v.uses || v.safe_paid<2 || v.covered<2 || v.turns<2 ||
            v.first_pickups || v.first_hits || v.first_lost || v.first_revived ||
            v.shield_breaks!=v.first_shield_breaks || v.response || v.reply_partial) return false;
        --v.turns; --v.safe_paid; --v.covered; --v.intact; --v.horizon;
        v.shield_breaks=v.first_shield_breaks=0;
        if (v.first_progress) --v.first_progress;
    }
    if (v.actions[0].kind==LOAD && v.policy_equips) --v.policy_equips;
    if (v.policy_commands) --v.policy_commands;
    --v.length;
    if (v.split) --v.split;
    for (int i=0;i<v.length;++i) {
        v.actions[i]=v.actions[i+1];
        v.before[i]=v.before[i+1];
    }
    v.before[v.length]=0;
    v.potion=v.before[0]&15;
    if (v.before[0]&16) return false;
    v.before[0]>>=5;
    v.special_steps=(int)(((unsigned)v.special_steps>>1)|((unsigned)v.special_high<<31));
    v.special_high=(int)((unsigned)v.special_high>>1);
    v.hurt_low=(v.hurt_low>>1)|(v.hurt_high<<31);
    v.hurt_high>>=1;
    int elapsed=1+int(paid)*TURN_COST;
    if (v.arrival) v.arrival=v.arrival%TURN_COST>1 ? hi(0,v.arrival-elapsed):0;
    if (v.first_kill) v.first_kill=v.first_kill%TURN_COST>1 ? hi(0,v.first_kill-elapsed):0;
    if (v.pickup_at) --v.pickup_at;
    if (v.secondary_at) --v.secondary_at;
    MoveCode m=v.actions[0];
    v.first_paid=!(m.kind==UNQUEUE || (m.kind==FLIP && p.free_flip) || free_load(p.board,m));
    return true;
}
__device__ bool playable(const Input& p,const Output& o) {
    const Plan& a=o.best;
    if (a.potion==DICE) return o.selection.reason==REROLL_SURVIVAL && a.uses==1 &&
        !a.length && p.board.stock[DICE]>0 && !p.reserve_items;
    if (a.length<1 || a.length>ACTIONS || a.potion<0 || a.potion>=DICE || (!a.potion && a.before[0])) return false;
    if (a.uses && (!o.selection.reason || permission(o,a)!=o.selection.reason)) return false;
    if (!a.uses && (o.selection.reason || a.potion)) return false;
    if (a.potion) return can_change_board(p,a.potion);
    FindMove v={a.actions[0],false};
    legal(p,p.board,v,can_open_flip(p,p.board));
    return v.found;
}
__device__ bool paid_item(Plan& v,int item) {
    if (!v.length || !item || v.potion!=item || v.uses<1 || v.before[0]&16) return false;
    v.potion=v.before[0]&15;
    v.before[0]>>=5;
    --v.uses;
    if (!v.uses) v.dose_at=0;
    if (item==HEAL) v.potion_healing=0;
    v.root=v.potion*MAX_FIRST+v.root%MAX_FIRST;
    if (v.policy_commands) --v.policy_commands;
    return true;
}
__device__ bool reuse_route(const Request& q,Journal& h,Output& o,bool repeat) {
    const Plan& old=h.previous;
    bool paid=!old.potion && old.first_paid;
    if (!q.follow || !q.adaptive || q.turn!=h.turn+int(paid) || !old.length || q.force_progress ||
        q.hint.length || old.potion==DICE || !h.control.length) return false;
    Plan a=old,b=h.control;
    if (paid) {
        int k=old.actions[0].kind;
        bool turn=k==FLIP && (q.prev_action==FACE_LEFT || q.prev_action==FACE_RIGHT);
        if (repeat || (q.prev_action!=k && !turn) || !pop_command(q.data,a,true)) return false;
        b=a;
    } else if (old.potion) {
        int left=(q.held_count>>((old.potion-1)*4))&15;
        if (left+1!=h.potion_count || !paid_item(a,old.potion)) return false;
        if (a.uses) {
            // Compare the next dose with the best suffix from the exact
            // post-item state, never with the original pre-item reference.
            if (!h.future_count) return false;
            b=h.future[0];
            if (!paid_item(b,old.potion) || b.uses) return false;
        } else b=a;
    } else {
        if (!pop_command(q.data,a) || !pop_command(q.data,b)) return false;
    }
    a.continued=b.continued=1;
    o.best=a; o.baseline=b;
    o.selection.reason=a.uses?permission(o,a):SAVE_ITEM;
    if (!playable(q.data,o)) {
        o.best={}; o.baseline={}; o.selection.reason=SAVE_ITEM;
        return false;
    }
    if (a.uses) o.relief=a;
    int n=0;
    for (int j=old.potion?1:0;!paid && j<h.future_count;++j) {
        Plan& v=h.future[j];
        if (old.potion?!paid_item(v,old.potion):!pop_command(q.data,v)) break;
        if (n!=j) h.future[n]=v;
        ++n;
    }
    h.future_count=n;
    o.selection.stop=paid?FOLLOW_ROUTE:FOLLOW_SEQUENCE;
    o.selection.zero_intact=b.intact;
    o.hybrid.warm=1;
    o.peak_depth=a.turns;
    o.staged=1;
    return true;
}
__device__ void journal_begin(const Request& q,Journal& h,Work& w,Output& o) {
    w.prior=q.hint; w.matched=w.following=w.stalled=w.window=0;
    w.repeat=q.force_progress;
    if (q.seq<0 || q.turn<0) return;
    if (q.reset || !h.size || q.seq<h.last_seq || q.turn<h.turn || h.room!=q.room) {
        h.size=h.head=h.stalled=h.repeating=h.previous.length=0;
    } else if (q.seq>h.last_seq && h.previous.length && h.previous.potion!=DICE) {
        w.matched=agrees_with_prediction(h.boards[(h.head+HISTORY-1)%HISTORY],q.data,h.previous);
        o.hybrid.checked=w.matched;
        for (int i=0;i<h.size;++i)
            if (h.turns[i]!=q.turn && exact_input(h.boards[i],q.data)) w.repeat=1;
        if (w.matched) w.following=reuse_route(q,h,o,w.repeat);
        if (w.matched && !w.following && !w.prior.length && !h.previous.potion &&
            h.previous.length>1 && h.previous.split!=1) {
            const Plan& old=h.previous;
            int n=old.split?old.split:old.length;
            for (int k=1;k<n && !old.before[k];++k) w.prior.actions[w.prior.length++]=old.actions[k];
        }
    }
    if (!h.size || q.seq!=h.last_seq) {
        h.boards[h.head]=q.data;
        h.turns[h.head]=q.turn;
        h.head=(h.head+1)%HISTORY; h.size=lo(HISTORY,h.size+1);
    }
    h.last_seq=q.seq; h.turn=q.turn; h.room=q.room;
}
extern "C" __global__ void v8_begin(const Request* q,Openings* pools,Work* w,Output* o,Journal* h) {
    if (blockIdx.x || threadIdx.x) return;
    w->safe_opening=0;
    journal_begin(*q,*h,*w,*o);
    Openings& pool=pools[0]; pool.count=pool.pairs=0;
    if (w->following) return;
    RawMoves visitor={pool};
    legal(q->data,q->data.board,visitor,can_open_flip(q->data,q->data.board));
}
extern "C" __global__ void v8_openings(const Request* req, Openings* pools, Work* work) {
    int id=blockIdx.x*blockDim.x+threadIdx.x;
    if (id>=ROOTS || work->following) return;
    int arm=id/MAX_FIRST, index=id%MAX_FIRST;
    if (arm) return;
    Openings& list=pools[arm];
    if (index>=list.count) return;
    const Input& p=req->data;
    Board b=p.board; potion(p,b,arm);
    Opening& entry=list.items[index];
    Events event={};
    step(p,b,entry.first,event);
    work->probes[id]=1;
    // Surviving an unqueue or a free rotation has not paid the turn.
    // The existing second-command pass checks every reply before making
    // an immediate-death claim. Unresolved prefixes stay conservative.
    bool pending=!arm && unpaid(b,entry.first) && !finished(b) && !b.invalid &&
        !b.chance_count && !b.sampled && !b.latent && !b.relit &&
        !b.uncertain_loot && !b.unknown;
    if (!acceptable(b,entry.first,event)) return;
    // A shield belongs to the first incoming hit. Free commands may
    // still precede it within this turn.
    if (arm==SHIELD && !event.shield_breaks && !unpaid(b,entry.first)) return;
    if (!arm && !pending) atomicMax(&work->safe_opening,opening_rank(b,event,entry.first));
    entry.seconds=0;
    // Delay the second choice until random effects are visible.
    if (finished(b) || b.chance_count) return;
    CountMoves moves={p,b,0,0,&work->seconds[id],pending,FATAL_OPEN};
    int turn=next_rotation(p,b,entry.first.kind);
    legal(p,b,moves,turn);
    work->probes[id]+=moves.trials;
    if (!moves.count && turn==USE_FACING) { entry.seconds=-1; return; }
    if (pending) atomicMax(&work->safe_opening,moves.count ? moves.reply_rank:int(POSSIBLE_ESCAPE));
    entry.seconds=moves.count;
}
// Reserve enough space for every reroll outcome or skip the group.
__device__ int reserve_dice(int faces,int unit) {
    return faces>0 && faces<=DICE_OUTCOME_LIMIT && faces<=unit/2 ? faces : 0;
}
// Use the observed number of slots per opening on this board. The pool
// size is only a prior: most lines may end or be pruned before any draw.
// v8_reserve still charges every outcome and admits only complete groups.
__device__ int batch_width(const Work& w,const Output& o,int cap) {
    if (!w.combos || cap<=1) return cap;
    int span=lo(16,hi(1,w.copy_span));
    int initial=span>1 ? hi(1,cap/span) : cap-cap/4;
    if (!o.primary || !o.attempts) return initial;
    int predicted=cap*o.primary/o.attempts;
    int slack=cap>=64 ? predicted/12:0;
    int room=lo(cap-1,span-1);
    return hi(initial,lo(cap-room,predicted-slack));
}
__device__ void prepare_primary(Work& w,Output& o,int cap) {
    w.base_cap=lo(ROUTES,hi(0,cap));
    w.n=w.extra=0;
    if (!w.base_cap || !w.firsts) return;
    int span=hi(1,w.copy_span);
    int reserve=w.combos ? lo(w.base_cap-1,span-1) : 0;
    int n=batch_width(w,o,w.base_cap);
    w.n=lo(w.base_cap-reserve,hi(w.firsts,n));
    w.root_start=w.root_cursor%w.firsts;
    if (!w.pairs && !w.combos && !w.allow_items) w.n=lo(w.n,w.firsts-w.root_start);
    if (w.safe_opening==IMMEDIATE_WIN) w.n=lo(w.n,w.firsts);
    w.seed_pairs=lo(w.pairs,hi(0,w.n-w.firsts-(w.prior_root>=0)));
    w.root_cursor=lo(w.firsts,w.root_cursor+w.n);
    o.roots_truncated=w.firsts-w.root_cursor;
    o.primary+=w.n;
}
extern "C" __global__ void v8_pack(Request* req, Openings* pools,Work* w,Output* o) {
    if (blockIdx.x || threadIdx.x) return;
    const Input& p=req->data;
    w->batch=w->pass=w->allow_items=w->root_cursor=0;
    w->n=w->extra=w->forks_count=w->next_job=w->changes=w->distinct=0;
    w->node_count=w->generation_begin=w->generation_end=w->group_end=0;
    w->winner=-1; w->combos=w->grouped=0;
    w->phase=PRIMARY; w->goal=req->depth; w->mode=OPEN;
    w->firsts=w->pairs=w->dice_budget=0; w->prior_root=-1;
    w->anchor={};
    w->potential=!p.reserve_items && (p.board.bag_count || p.board.drop_count);
    o->compared_depth=w->following ? o->best.horizon:req->depth; o->hybrid.nominal=req->depth;
    o->hybrid.requested=req->budget; o->hybrid.tier=1;
    o->budget=w->following ? 0:lo(req->budget,ROUTES);
    o->repeated=w->repeat;
    if (w->following) { w->cutoff=0; return; }
    w->combos=p.chilling_combo || p.curse_combo;
    int span=1;
    for (int i=1;i<p.board.count;++i) if (p.board.units[i].kind==SATO || p.board.units[i].kind==KABUKAI) {
        const Unit& u=p.board.units[i];
        int cards=__popc(sato_hand(p,p.board,u.kind==KABUKAI));
        span=hi(span,u.kind==SATO && (u.flags&CORRUPTED)?cards*cards:cards);
        int last=u.kind==KABUKAI?u.copied:p.last_sato_tile;
        w->combos=w->combos<=1 && last>=-1 && last<p.board.tiles_count ? 3:2;
    }
    if (p.intent_pools) {
        w->combos=w->combos?2:4;
        for (int i=0;i<p.pool_count;++i) if (p.intent_pools&(1<<i))
            span=hi(span,__popc((unsigned)p.pools[i].mask));
    }
    w->copy_span=span; w->grouped=span>1;
    Openings& list=pools[0];
    for (int k=0;k<list.count;++k) {
        Opening entry=list.items[k];
        o->transitions+=w->probes[k];
        ++o->first_candidates;
        o->second_candidates+=w->probes[k]-1;
        if (entry.seconds<0) { ++o->discarded; continue; }
        int id=w->firsts++;
        list.items[id]=entry; w->jobs[id]=id; w->roots[id]=k;
        w->openings[id]=entry.first;
        w->rank[id]=w->pairs+=entry.seconds;
        if (w->prior.length && !w->prior.potion && same_move(w->prior.actions[0],entry.first))
            w->prior_root=id;
    }
    o->first_available=list.count=w->firsts;
    o->pairs_available=list.pairs=w->pairs;
    o->hybrid.warm=w->prior_root>=0;
    o->selection.immediate=w->firsts && w->safe_opening==FATAL_OPEN;
    o->selection.forced_hit=w->firsts && w->safe_opening==HURT_OPEN;
    // First spread across legal openings. The remaining lanes can repair a
    // damaged line, try inventory on the repaired line or continue breadth.
    o->selection.zero_target=o->budget;
    w->cutoff=hi(1,o->budget/2);
    prepare_primary(*w,*o,w->cutoff);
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
        // Current effects and armed full-board explosions persist across
        // waves. Ordinary attacks can be planned against the new layout.
        if (b.wave_landed) {
            if (u.kind==PROGENY && u.action==FIRE && u.count && !u.stun && ice_allows_fire(u)) return true;
            continue;
        }
        if (u.action==FIRE || (u.count && (u.flags & (QUICK|DOUBLE_ELITE))) || u.kind==WARDEN) return true;
    }
    return false;
}
// Use uncertain exits only to break ties at a spawn boundary.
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
    return 16 + 6*lo(2, armed) + 4*(3-near) + (b.queued ? 0 : 6);
}
__device__ int readiness(const Board& b) {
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
__device__ bool ordinary_wave(const Board& b) {
    return b.wave_landed && !b.won && !b.last && b.wave!=999 && !b.statue_mode &&
        !(b.units[0].flags&SATO_ROOM) && !b.living.waves_entered && !b.relit &&
        !(b.unknown&~64) && !b.sampled &&
        (b.count==1 || (b.wave<=0 && b.held>0 && b.count-1<b.held));
}
__device__ void close_plan(Plan& r, const Board& b, int depth) {
    r.wave_ready=r.boundary && ordinary_wave(b);
    r.urgent=!b.won && b.units[0].hp>0 && danger(b);
    r.horizon=depth; r.samples=1;
    r.readiness=readiness(b);
    r.score+=position(b) + r.readiness - r.turns*3 + 16*b.units[0].hp - 22*r.urgent;
    if (r.boundary && !b.won && !(b.units[0].flags & SATO_ROOM) && !b.relit) r.model_unknown|=1;
    // Skip a redundant reroll when there is no projected contact.
    if (b.invalid || (!finished(b) && r.turns<depth) || (r.potion==DICE && !r.collected)) r.length=0;
}
__device__ void close_line(const Input& p,Lane& f,int depth) {
    close_plan(f.plan,f.board,depth);
    f.plan.observed_draws=f.board.draws;
    f.plan.hidden_retries=f.board.rejected;
    f.plan.sampled_events=f.board.sampled;
    f.plan.spawn_count=f.board.living.spawned;
    f.plan.wave_count=f.board.living.waves_entered;
    f.plan.spawn_trials=f.board.living.trials;
    f.plan.projected_coins=f.board.living.coins;
    f.plan.projected_items=f.board.living.items;
    if(f.board.living.enabled) f.plan.score+=lo(4,f.board.living.expected/256);
}
__device__ void start_line(const Input& p,Lane& f,int root,int second,unsigned seed,int stage,int greedy,int target,
                           unsigned initial_stream=0) {
    f.plan={}; f.board=p.board; f.rng=seed ? seed:1u;
    f.board.stream=f.initial_stream=initial_stream?initial_stream:((seed^0xa54ff53au)|1u);
    f.protected_path=f.forced=f.trials=0; f.stage=stage;
    f.greedy=greedy; f.wanted=second; f.search_id=(int)seed;
    f.plan.root=root; f.plan.potion=root/MAX_FIRST;
    f.plan.alive=1; f.plan.first_progress=target+1;
    potion(p,f.board,f.plan.potion);
    f.plan.potion_healing=f.board.units[0].hp-p.board.units[0].hp;
    f.seek=0;
    f.item_mode=0;
    if (p.board.drop_count) {
        if (greedy || (seed%5)<2) {
            f.seek=pickup_goal(f.board,(int)(seed&0xffff));
        }
    }
}
// Spend observed inventory first. Contested pickups remain unavailable.
__device__ bool from_drop(const Input& p,const Plan& r,int item) {
    int held=p.board.stock[item]-(r.potion==item);
    for (int j=0;j<=r.length && j<ACTIONS && held>0;++j)
        for (unsigned doses=r.before[j];doses;doses>>=5) held-=(doses&31u)==(unsigned)item;
    return held<=0;
}
__device__ bool may_use(const Input& p,const Board& b,const Plan& r,int item) {
    if (p.reserve_items || b.units[0].ice || b.units[0].stun || item<=0 || item>=DICE || b.stock[item]<=0 || b.bag_count<=0) return false;
    if (((b.uncertain_loot&(1<<item)) || (b.unknown&PENDING_ITEM_DRAW)) && from_drop(p,r,item)) return false;
    // Recheck the inventory between uses.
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
// Prefixes are shared across all the alternatives at an injury. Only
// materialize the chosen commands up to the next observation, once per anchor.
struct Alternatives {
    Fork& list; MoveCode current;
    __device__ void operator()(MoveCode m) {
        if (list.count>=MAX_FIRST) return;
        if (same_move(m,current)) {
            if (!list.item) return;
            list.original=list.count;
        }
        list.moves[list.count++]=save_move(m);
    }
};
// An exact hit in this table shares a suffix search. Hashes never decide
// equality. Board includes all held items, drops, cooldowns and enemy intents.
__device__ unsigned position_hash(const Prefix& s,int rotation) {
    const Board& b=s.board;
    unsigned h=(unsigned)(s.plan.turns*7+rotation+1);
    for (int j=0;j<b.count;++j) {
        const Unit& u=b.units[j];
        h=(h^(unsigned)(u.kind*128+u.cell*8+u.facing))*16777619u;
        h=(h^(unsigned)(u.hp*32+u.action))*16777619u;
    }
    for (int j=1;j<=DICE;++j) h=(h^b.stock[j])*16777619u;
    return (h^b.swap_charge) & (2*ITEM_CAP-1);
}
__device__ bool register_state(Work& w,const Prefix& s,int rotation,Output& o) {
    unsigned slot=position_hash(s,rotation);
    while (w.node_keys[slot]) {
        const ItemNode& node=w.nodes[w.node_keys[slot]-1];
        const Plan& a=node.start.plan;
        const Plan& b=s.plan;
        if (a.turns==b.turns && a.length==b.length && node.rotation==rotation &&
            a.hits==b.hits && a.lost==b.lost && a.revived==b.revived &&
            a.shield_breaks==b.shield_breaks && a.uses==b.uses &&
            a.first_hits==b.first_hits && a.first_lost==b.first_lost &&
            a.first_revived==b.first_revived && a.arrival==b.arrival &&
            a.progress==b.progress && a.first_kill==b.first_kill &&
            a.policy_equips==b.policy_equips && a.delay>=b.delay &&
            same_turn_data(node.start.board,s.board)) {
            // The earlier node already owns these continuations and enters
            // the same global minimum, including any subsequent doses.
            ++o.hybrid.merged;
            return false;
        }
        slot=(slot+1)&(2*ITEM_CAP-1);
    }
    w.node_keys[slot]=w.node_count+1;
    return true;
}
__device__ bool use_at(const Input& p,Prefix& s,int item) {
    Board& b=s.board; Plan& r=s.plan;
    if (!usable_potion(p,b,item) || b.units[0].stun || b.units[0].ice) return false;
    if (!r.length && !r.potion) {
        r.potion=item;
        int hp=b.units[0].hp;
        potion(p,b,item);
        r.potion_healing=b.units[0].hp-hp;
    } else if (!take_item(p,b,r,item)) return false;
    r.uses=b.consumptions;
    if (!r.dose_at) r.dose_at=r.turns+1;
    return !b.invalid;
}
__device__ __noinline__ void add_children(const Input& p,Work& w,Output& o,
                                         const Prefix& state,MoveCode original,int parent) {
    const Plan& r=state.plan;
    if (!state.board.bag_count || r.length>=ACTIONS || r.turns>=w.goal ||
        state.board.sampled || state.board.chance_count || state.board.uncertain_loot ||
        state.board.unknown&~64 || finished(state.board)) return;
    for (int item=1;item<DICE;++item) {
        if (w.node_count>=ITEM_CAP) { ++o.selection.dose_limit; return; }
        if (w.node_count-w.generation_end>=w.cutoff-o.attempts) return;
        if (!state.board.stock[item]) continue;
        ItemNode& node=w.nodes[w.node_count];
        Prefix& s=node.start;
        s=state;
        if (!use_at(p,s,item)) continue;
        int rotation=r.length ? next_rotation(p,s.board,r.actions[r.length-1].kind)
                              : int(can_open_flip(p,s.board));
        Fork& f=node.actions;
        f.at=r.length; f.item=item; f.original=-1; f.count=0;
        Alternatives legal_moves={f,original};
        legal(p,s.board,legal_moves,rotation);
        if (!f.count || !register_state(w,s,rotation,o)) continue;
        if (f.original>0) {
            unsigned short m=f.moves[0]; f.moves[0]=f.moves[f.original]; f.moves[f.original]=m;
            f.original=0;
        }
        node.rotation=rotation; node.parent=parent; node.best={}; node.cursor=node.expanded=0;
        node.child=-1; node.repaired=0;
        ++w.node_count;
    }
}
// A node is expanded only after sampling its best remaining no-more-item
// continuation. Every edge consumes actual stock, even on the same turn.
__device__ __noinline__ void expand_children(const Input& p,Work& w,Output& o,int id) {
    ItemNode& node=w.nodes[id];
    if (node.expanded) return;
    node.expanded=1;
    const Plan& best=node.best;
    if (!best.length || !(best.hits || best.lost || best.revived)) return;
    Prefix s=node.start;
    const Plan& incumbent=o.relief.length?o.relief:o.baseline;
    int last=-1;
    for (int k=s.plan.length;k<best.length && (!best.split || k<best.split);++k)
        if (hurt_at(best,k)) last=k;
    for (int k=s.plan.length;k<=last;++k) {
        if (incumbent.alive && injury_rank(plan_cost(s.plan))>=injury_rank(protected_cost(incumbent))
            && s.plan.uses+1>=incumbent.uses) break;
        MoveCode m=best.actions[k];
        if (hurt_at(best,k)) add_children(p,w,o,s,m,id);
        if (k==last || w.node_count>=ITEM_CAP) break;
        int equips=move_equips(s.board,m);
        Events ev={};
        step(p,s.board,m,ev);
        ++o.transitions; ++o.selection.impact_steps;
        if (!acceptable(s.board,m,ev) || finished(s.board) || s.board.chance_count ||
            s.board.sampled || (s.board.unknown&~64)) break;
        record_move(s.plan,s.board,m,ev,w.goal,true,equips,&p);
    }
}
__device__ void plan_items(Work& w,Output& o,int available) {
    w.n=w.extra=0;
    if (available<=0 || w.generation_begin>=w.generation_end) return;
    int active=w.generation_end-w.generation_begin;
    int left=batch_width(w,o,available);
    // Enumerate a different follow-up for each item before widening it.
    // Keep capacity for a later injury while further inventory exists.
    bool more=false;
    int total=0;
    for (int j=w.generation_begin;j<w.generation_end;++j) {
        const ItemNode& node=w.nodes[j];
        more|=node.start.board.bag_count>0;
        total+=hi(0,node.actions.count-node.cursor);
    }
    bool expand=more && total && !(o.relief.length && unhurt(o.relief) && o.relief.uses==1);
    int cap=expand ? lo(left,hi(active,left/2)):left;
    if (expand) cap=lo(cap,hi(total,hi(active,cap/2)));
    w.base_cap=available;
    for (int round=0;w.n<cap;++round) {
        for (int j=w.generation_begin;j<w.generation_end && w.n<cap;++j) {
            ItemNode& node=w.nodes[j];
            if (total>0 && node.cursor>=node.actions.count) continue;
            if (node.cursor<node.actions.count) --total;
            w.branch[w.n]=j; w.action[w.n]=node.cursor++;
            ++w.n;
        }
    }
    ++w.batch;
    o.primary+=w.n;
}
__device__ void next_items(const Input& p,Work& w,Output& o) {
    int left=w.cutoff-o.attempts;
    w.n=w.extra=0;
    if (left<=0 || !w.node_count) return;
    bool optimal=o.relief.length && unhurt(o.relief) && o.relief.uses==1;
    int begin=w.generation_end;
    if (!optimal) {
        // First try changing a move in each damaged suffix. The item's
        // original immediate alternatives were covered by plan_items.
        int span=lo(16,hi(1,w.copy_span));
        int cap=left/(2*span);
        for (int offset=0;w.n<cap && offset<ACTIONS;++offset) {
            bool pending=false;
            for (int j=w.generation_begin;j<begin && w.n<cap;++j) {
                ItemNode& node=w.nodes[j];
                const Plan& b=node.best;
                int first=node.start.plan.length;
                if (node.repaired || !b.length || !(b.hits || b.revived || b.lost)) continue;
                int k=first;
                while (k<b.length && (!b.split || k<b.split) && !hurt_at(b,k)) ++k;
                if (k>=b.length || (b.split && k>=b.split) || k-offset<=first) {
                    node.repaired=1; continue;
                }
                pending=true;
                w.branch[w.n]=j; w.action[w.n++]=-1-(k-offset);
            }
            if (!pending) break;
        }
        if (w.n) {
            for (int j=w.generation_begin;j<begin;++j) w.nodes[j].repaired=1;
            w.base_cap=lo(left,hi(w.n,left/2)); ++w.batch;
            o.selection.item_changes+=w.n;
            o.primary+=w.n;
            return;
        }
        for (int j=w.generation_begin;j<begin && w.node_count<ITEM_CAP;++j)
            expand_children(p,w,o,j);
    }
    if (w.node_count>begin) {
        w.generation_begin=begin;
        w.generation_end=w.node_count;
    } else {
        // No deeper injury can improve this branch. Spend any remaining
        // attempts on alternative continuations of the cheaper states.
        w.generation_begin=0;
        w.generation_end=optimal?w.group_end:w.node_count;
    }
    plan_items(w,o,left);
}
__device__ void save_fork(const Input& p,Work& w,int k) {
    const Prefix& before=w.prefix[k];
    const Board& b=before.board;
    Fork& f=w.forks[w.forks_count];
    f.at=k; f.item=NONE; f.original=-1; f.count=0;
    Alternatives visit={f,w.anchor.actions[k]};
    int rotation=k ? next_rotation(p,b,w.anchor.actions[k-1].kind) : int(can_open_flip(p,b));
    legal(p,b,visit,rotation);
    if (!f.count) return;
    ++w.forks_count;
    w.distinct+=f.count;
}
__device__ __noinline__ void prepare_forks(const Request& q,Work& w,Output& o,int pass) {
    const Input& p=q.data;
    const Plan& z=o.baseline;
    w.forks_count=w.distinct=w.next_job=0;
    if (!z.length || z.uses || !(z.hits || z.lost || z.revived)) return;
    int last=-1,first=-1;
    for (int k=0;k<z.length && (!z.split || k<z.split);++k) if (hurt_at(z,k)) {
        last=k;
        if (first<0) first=k;
    }
    bool inventory=pass==USE_ITEM;
    if (inventory && first<0) return;
    // If a draw intervenes, change the decisions up to the reveal. Do
    // not use an item in advance for an outcome that has not been seen.
    if (first<0) first=z.split ? z.split-1:z.length-1;
    int end=inventory?last:first;
    w.first_hurt=first;
    int keep=0;
    if (w.anchor.length) {
        int n=lo(w.changes,end+1);
        while (keep<n && (keep==0 || same_move(w.anchor.actions[keep-1],z.actions[keep-1]))) ++keep;
    }
    w.anchor=z;
    if (!keep) {
        Prefix& entry=w.prefix[0];
        entry.board=p.board; entry.plan={};
        entry.plan.root=z.root; entry.plan.alive=1; entry.plan.first_progress=q.depth+1;
        keep=1;
    }
    w.prefix[0].plan.root=z.root;
    for (int i=keep;i<=end;++i) {
        Prefix& next=w.prefix[i];
        next=w.prefix[i-1];
        MoveCode m=z.actions[i-1];
        Board& b=next.board;
        const int equips=move_equips(b,m);
        Events ev={};
        step(p,b,m,ev);
        ++o.transitions; ++o.selection.impact_steps;
        if (!acceptable(b,m,ev) || finished(b) || b.chance_count || b.sampled || b.uncertain_loot ||
            (b.unknown&~64)) break;
        record_move(next.plan,b,m,ev,q.depth,true,equips,&p);
        ++keep;
    }
    w.changes=keep;
    // Prefix costs can only increase. Healing never erases a previous hit.
    if (inventory) {
        for (int k=0;k<keep;++k) if (hurt_at(z,k)) {
            add_children(p,w,o,w.prefix[k],z.actions[k],-1);
        }
    } else {
        for (int k=keep-1;k>=0;--k) save_fork(p,w,k);
    }
}
__device__ bool minimum(const Output& o) {
    return o.baseline.length && clean_win(o.baseline) && command_count(o.baseline)==1 &&
        !protected_shields(o.baseline);
}
__device__ void next_batch(Work& w,Output& o,int left) {
    w.n=w.extra=0;
    if (w.following || left<=0 || minimum(o) || !w.firsts) return;
    ++w.batch;
    if (w.mode==OPEN) {
        if (!w.pairs && !w.combos && w.root_cursor>=w.firsts) return;
        prepare_primary(w,o,left);
        return;
    }
    w.base_cap=lo(left,ROUTES);
    int n=batch_width(w,o,w.base_cap);
    if (w.mode==CHANGE_ONE) n=lo(n,w.distinct-w.next_job);
    if (w.mode==CHANGE_TWO) {
        // The fixed pairs are a neighborhood, not a reason to repeat the
        // same two moves for the rest of the search.
        int available=w.distinct*hi(1,w.first_hurt+1)-w.next_job;
        if (available<=0 || unhurt(o.baseline)) {
            w.mode=OPEN;
            if (w.pairs || w.combos || w.root_cursor<w.firsts) prepare_primary(w,o,left);
            return;
        }
        n=lo(n,available);
    }
    if (n<=0) return;
    w.n=n; w.seed_pairs=0;
    o.primary+=n;
}
extern "C" __global__ void v8_branch(const Request* q,Work* w,Output* o,int pass) {
    if (blockIdx.x || threadIdx.x) return;
    w->n=w->extra=0;
    if (w->following || minimum(*o)) return;
    const Plan& z=o->baseline;
    bool hurt=z.length && (z.hits || z.lost || z.revived);
    const int limit=o->budget;
    int available=limit-o->attempts;
    if (available<=0) return;
    w->pass=pass; w->mode=OPEN; w->next_job=0;
    if (pass==USE_ITEM) {
        w->cutoff=limit;
        if (hurt && w->potential) {
            for (int j=0;j<2*ITEM_CAP;++j) w->node_keys[j]=0;
            prepare_forks(*q,*w,*o,pass);
            int faces=!z.alive && hurt_at(z,0) ? dice_size(q->data):0;
            o->dice_outcomes=faces;
            o->selection.dice_reserved=w->dice_budget=reserve_dice(faces,available);
            if (w->node_count || w->dice_budget) {
                o->selection.zero_target=o->attempts;
                o->selection.mixed_target=available;
                w->allow_items=1; w->mode=USE_ITEM;
                w->cutoff-=w->dice_budget;
                w->generation_end=w->group_end=w->node_count;
                plan_items(*w,*o,w->cutoff-o->attempts);
                return;
            }
        }
    } else {
        // One-edit branches get first access. The second pass uses the
        // rest of the no-item budget on two edits and fresh continuations.
        w->cutoff=limit-(w->potential && hurt ? limit/5:0);
        if (hurt && (w->pairs || w->combos || w->root_cursor<w->firsts)) {
            prepare_forks(*q,*w,*o,pass);
            if (w->distinct) w->mode=pass;
        }
        if (pass==CHANGE_ONE && w->mode==OPEN && hurt) return;
    }
    next_batch(*w,*o,w->cutoff-o->attempts);
}
extern "C" __global__ void breadth_begin(const Request* q,Work* w,Output* o) {
    if (blockIdx.x || threadIdx.x) return;
    if (w->mode!=OPEN) w->next_job+=w->n;
    w->previous_count=o->count;
    if (w->allow_items) next_items(q->data,*w,*o);
    else {
        if (w->mode==CHANGE_ONE && w->next_job>=w->distinct) { w->n=w->extra=0; return; }
        next_batch(*w,*o,w->cutoff-o->attempts);
    }
    if (w->n) ++o->extra.batches;
}
extern "C" __global__ void breadth_finish(Work* w,Output* o) {
    if (blockIdx.x || threadIdx.x || !w->n) return;
    o->extra.bonus_unique+=o->count-w->previous_count;
}
// Return an alternative to the original command without changing the
// legality test. Sampling the alternatives admits every legal move.
struct OtherMove {
    MoveCode old, move;
    unsigned seed;
    int count;
    __device__ void operator()(MoveCode m) {
        if (!same_move(m,old) && random_number(seed)%(++count)==0) move=m;
    }
};
__device__ bool cannot_improve(const Plan& a,const Plan& incumbent) {
    if (!incumbent.length || !incumbent.alive) return false;
    int x=injury_rank(plan_cost(a)),y=injury_rank(protected_cost(incumbent));
    return x>y || (x==y && a.uses>incumbent.uses);
}
// Share move scoring within a route. Let
// neighbouring threads score their alternatives, then fold in legal order.
// Each group keeps one logical trajectory, including its own random stream.
#if defined(__CUDA_ARCH__)
enum { MOVE_WIDTH=8 };
static_assert(MOVE_WIDTH>0 && 32%MOVE_WIDTH==0, "invalid review group");
__device__ bool aligned_block() {
    return blockDim.x<=64 && !(blockDim.x%32);
}
// Use surplus resident threads on small batches. Logical IDs, decision
// order and random streams stay unchanged across both execution modes.
__device__ bool cooperative(int jobs) {
    return aligned_block() && jobs>0 && jobs<=(int)(gridDim.x*blockDim.x);
}
struct MoveAt {
    int wanted, count;
    MoveCode move;
    __device__ void operator()(MoveCode m) {
        if (count++==wanted) move=m;
    }
};
struct MoveScore { Rated value; int valid,calls; };
__device__ __noinline__ int pick_move(Choices& v,int flip,bool greedy,unsigned draw) {
    __shared__ MoveScore scored[64];
    int lane=threadIdx.x%MOVE_WIDTH, start=threadIdx.x-lane;
    unsigned mask=(0xffffffffu>>(32-MOVE_WIDTH))<<(start&31);
    MoveScore& slot=scored[threadIdx.x];
    int offset=0,n;
    do {
        MoveAt item={offset+lane,0,{}};
        legal(v.p,v.board,item,flip);
        n=lo(MOVE_WIDTH,item.count-offset);
        if (lane<n) {
            int calls=0;
            Rated choice;
            slot.valid=v.rate(item.move,choice,calls);
            if (slot.valid) slot.value=choice;
            slot.calls=calls;
        }
        __syncwarp(mask);
        if (!lane) {
            for (int i=0;i<n;++i) {
                const MoveScore& a=scored[start+i];
                v.trials+=a.calls;
                if (a.valid) v.admit_step(a.value);
            }
        }
        __syncwarp(mask);
        offset+=MOVE_WIDTH;
    } while (n==MOVE_WIDTH);
    int result=!lane && v.count ? (int)save_move(v.pick(greedy,draw)) : -1;
    return __shfl_sync(mask,result,0,MOVE_WIDTH);
}
#endif

__device__ __noinline__ void advance_line(const Input& p,const Openings* pools,Lane& f,int until,int target,
                                         const Plan* hint,int force_count,bool strict,const Work* cache=0,bool grouped=false,const Plan* bound=nullptr) {
    Board& b=f.board; Plan& r=f.plan;
    while (!finished(b) && !b.invalid && r.turns<until && r.length<ACTIONS) {
        if (bound && !r.split && !r.uses && cannot_improve(r,*bound)) { b.invalid=1; break; }
        int k=r.length;
        bool admitted=hint && k<force_count;

        if (admitted && hint->before[k] && !take_sequence(p,b,r,hint->before[k])) {
            b.invalid=1;
            break;
        }
        MoveCode move=k ? MoveCode{} : admitted ? hint->actions[0]:pools[0].items[r.root].first;
        if (k) {
            int rotation=next_rotation(p,b,r.actions[k-1].kind);
            // USE_FACING removes equivalent opening pairs. It is not a
            // legality restriction on a later turn: an empty shot after a
            // flip must not erase a legal load, move or wait for the group.
            if (rotation==USE_FACING && (k!=1 || f.wanted<0)) rotation=FIXED_FACING;
            bool forced=hint && k<force_count;
            if (!strict && f.item_mode==k && hint && k<hint->length) {
                OtherMove other={hint->actions[k],{},f.rng,0};
                legal(p,b,other,rotation);
                if (other.count) {
                    move=other.move;
                    forced=true;
                    f.item_mode=0;
                } else forced=false;
            } else if (forced) {
                move=hint->actions[k];
                FindMove check={move,false};
                legal(p,b,check,rotation);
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
                if (cache && !r.uses && wanted>=0 && wanted<SAVED_SECONDS && !r.before[0] && !r.before[1] &&
                    !b.scenario && !b.chance_count && !r.split &&
                    wanted<pools[r.potion].items[r.root%MAX_FIRST].seconds) {
                    move=saved_move(cache->seconds[cache->roots[r.root]].commands[wanted]);
                } else {
                    Choices v={p,b,wanted,0,0,{},{},selector,{},0,f.seek,watch};
#if defined(__CUDA_ARCH__)
                    if (grouped) {
                        int packed=pick_move(v,rotation,f.greedy,draw);
                        if (packed<0) { f.trials+=v.trials; b.invalid=1; break; }
                        move=saved_move((unsigned short)packed);
                    } else
#endif
                    {
                        legal(p,b,v,rotation);
                        if (!v.count) { f.trials+=v.trials; b.invalid=1; break; }
                        move=v.pick(f.greedy,draw);
                    }
                    f.trials+=v.trials;
                }
            }
        }
        Events e={};
        const int equips=move_equips(b,move);
        step(p,b,move,e); ++f.trials;
        if (!acceptable(b,move,e)) { b.invalid=1; break; }
        if (b.chance_count && !r.split) f.search_id=(int)f.rng;
        record_move(r,b,move,e,target,true,equips,&p);
    }
}
__device__ unsigned policy_seed(int lane,int phase) {
    // Derive seeds from logical route indices so scheduling cannot change the sample.
    return 2654435761u*(unsigned)(1+lane+phase*8191);
}
__device__ unsigned route_seed(int id,int phase,int batch) {
    if (!batch) return policy_seed(id,phase);
    unsigned x=policy_seed(id,phase+8*batch);
    x=(x^(x>>16))*0x7feb352du;
    x=(x^(x>>15))*0x846ca68bu;
    x^=x>>16;
    return x?x:1u;
}
// Sample evenly across the available pairs without overflowing the product.
__device__ int pair_slot(int i,int n,int pairs) {
    return (int)((long long)i*pairs/n);
}
// Decode a fresh continuation at a different command, or an item at the
// exact place where the no-more-item trajectory took damage.
__device__ void fork_line(const Request& q,const Work& w,Lane& f,int id,unsigned seed) {
    const Input& p=q.data;
    int ticket=w.next_job+id, k=0, variant=0, rank=0, change=-1;
    const Prefix* start;
    const Fork* fork;
    const Plan* original=&w.anchor;
    if (w.allow_items) {
        int node=w.branch[id];
        const ItemNode& child=w.nodes[node];
        start=&child.start;
        fork=&child.actions;
        int index=w.action[id];
        if (index<0) {
            change=-1-index;
            original=&child.best;
            f.seed_index=-2-node;
        } else {
            variant=index/fork->count; rank=index%fork->count;
            if (child.parent>=0) original=&w.nodes[child.parent].best;
            f.seed_index=node+1;
        }
    } else {
        variant=ticket/w.distinct;
        int pos=ticket%w.distinct;
        while (k+1<w.forks_count && pos>=w.forks[k].count) pos-=w.forks[k++].count;
        fork=&w.forks[k];
        rank=pos;
        start=&w.prefix[fork->at];
        f.seed_index=-1;
    }
    f.plan=start->plan; f.board=start->board;
    f.rng=seed; f.search_id=(int)seed;
    f.trials=f.seek=f.item_mode=f.forced=0; f.wanted=-1;
    f.stage=PRIMARY; f.protected_path=1;
    f.greedy=variant==0;
    f.board.stream=f.initial_stream=(seed^0xa54ff53au)|1u;
    int at=fork->at;
    MoveCode m=change>=0 ? original->actions[at]:saved_move(fork->moves[rank]);
    if (!at) {
        if (w.allow_items) f.plan.root=change>=0?original->root:f.plan.potion*MAX_FIRST+rank;
        else {
            int new_root=0;
            while (new_root<w.firsts && !same_move(m,w.openings[new_root])) ++new_root;
            if (new_root>=w.firsts) { f.board.invalid=1; return; }
            f.plan.root=new_root;
        }
    }
    int equips=move_equips(f.board,m);
    Events ev={};
    step(p,f.board,m,ev); ++f.trials;
    if (!acceptable(f.board,m,ev) || (fork->item==SHIELD && !ev.shield_breaks)) {
        f.board.invalid=1;
        return;
    }
    record_move(f.plan,f.board,m,ev,w.goal,true,equips,&p);
    // Spend the first visit on the old suffix if still legal. A changed
    // action can invalidate it, in which case ordinary generation resumes.
    if (change>=0) {
        f.item_mode=change;
        f.forced=original->split?original->split:original->length;
    } else if (w.mode==CHANGE_ONE || (w.allow_items && !variant && rank==fork->original)) {
        f.forced=original->split ? original->split:original->length;
    } else if (w.mode==CHANGE_TWO && at+1<original->length && !f.plan.split) {
        int limit=lo(original->length-1,hi(at+1,w.first_hurt));
        f.item_mode=at+1+variant%(limit-at);
        f.forced=variant>=limit-at ? f.item_mode+1 :
            (original->split?original->split:original->length);
    }
}
__device__ const Plan* forced_plan(const Work& w,const Lane& f) {
    if (!f.seed_index) return &w.prior;
    if (f.seed_index<-1) return &w.nodes[-2-f.seed_index].best;
    if (f.seed_index>0) {
        int parent=w.nodes[f.seed_index-1].parent;
        if (parent>=0) return &w.nodes[parent].best;
    }
    return &w.anchor;
}
__device__ void seed_line(const Request* req,const Openings* pools,Work* w,Output* o,int id,bool grouped) {
    unsigned generation=route_seed(id,w->pass*11,w->batch);
    Lane f;
    if (w->mode!=OPEN) {
        fork_line(*req,*w,f,id,generation);
    } else {
        int second=-1,root;
        int begin=w->firsts;
        bool keep=id<begin+w->seed_pairs;
        if (id<begin) root=w->jobs[(id+w->root_start)%w->firsts];
        else if (id<begin+w->seed_pairs) {
            int n=pair_slot(id-begin,w->seed_pairs,w->pairs);
            if (w->batch) n=(n+(int)(route_seed(0,1,w->batch)%(unsigned)w->pairs))%w->pairs;
            root=nth_pair(*w,n,second);
        } else if (w->pairs && id%4) root=nth_pair(*w,(int)(generation%(unsigned)w->pairs),second);
        else root=w->jobs[id%w->firsts];
        bool hint=!w->batch && id==w->n-1 && !keep && w->prior_root>=0;
        if (hint) {
            for (int j=0;j<w->prior.length;++j) if (w->prior.before[j]) hint=false;
            if (hint) { root=w->prior_root; second=-1; }
        }
        start_line(req->data,f,root,second,generation,PRIMARY,!w->batch && id<begin,w->goal);
        f.seed_index=0;
        f.protected_path=keep || hint;
        f.forced=hint?w->prior.length:0;
        f.plan.continued=hint;
    }
    advance_line(req->data,pools,f,3,w->goal,forced_plan(*w,f),f.forced,false,
                 w->mode==OPEN?w:nullptr,grouped,o->baseline.length?&o->baseline:nullptr);
#if defined(__CUDA_ARCH__)
    if (grouped && threadIdx.x%MOVE_WIDTH) return;
#endif
    atomicAdd(&o->transitions,f.trials);
    f.trials=0;
    w->lanes[0][id]=f;
}
extern "C" __global__ void v8_seed(const Request* req,const Openings* pools,Work* w,Output* o) {
    int id=blockIdx.x*blockDim.x+threadIdx.x;
#if defined(__CUDA_ARCH__)
    if (w->combos && cooperative(w->n)) {
        for (int lane=id;lane<w->n*MOVE_WIDTH;lane+=gridDim.x*blockDim.x)
            seed_line(req,pools,w,o,lane/MOVE_WIDTH,true);
        return;
    }
#endif
    if (id<w->n) seed_line(req,pools,w,o,id,false);
}
// Protect opening representatives while pruning partial routes in small groups.
__device__ bool better_partial(const Lane& a,const Lane& b) {
    if (a.plan.alive!=b.plan.alive) return a.plan.alive>b.plan.alive;
    if (a.plan.revived!=b.plan.revived) return a.plan.revived<b.plan.revived;
    if (a.plan.hits!=b.plan.hits) return a.plan.hits<b.plan.hits;
    if (a.plan.lost!=b.plan.lost) return a.plan.lost<b.plan.lost;
    int spend=compare_spend(a.plan,b.plan);
    if (spend) return spend>0;
    if (a.plan.shield_breaks!=b.plan.shield_breaks) return a.plan.shield_breaks<b.plan.shield_breaks;
    if (a.plan.collected!=b.plan.collected) return a.plan.collected>b.plan.collected;
    int x=a.plan.score+position(a.board), y=b.plan.score+position(b.board);
    return x>y;
}
__device__ void store_rollout(const Input& p,Work& w,Output& o,Lane& f,int id) {
    if (f.plan.length>=ACTIONS && !finished(f.board) && f.plan.turns<w.goal)
        atomicAdd(&o.selection.action_limit,1);
    close_line(p,f,w.goal);
    w.rows[id]=f.plan;
    w.policy[id]=f.search_id;
    w.initial_stream[id]=f.initial_stream;
    w.coin[id]=f.greedy;
    w.seek[id]=f.seek;
    w.item_mode[id]=f.item_mode;
}
__device__ void layer_line(const Request* req,const Openings* pools,Work* w,Output* o,int stage,int id,bool grouped) {
    const Lane* source=w->lanes[stage];
    const Lane& own=source[id];
    int pick=id;
    // Reserve regular batches for breadth.
    if (!w->allow_items && (!w->batch || w->batch%3) && !own.protected_path && !own.plan.split &&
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
#if defined(__CUDA_ARCH__)
        if (!grouped || !(threadIdx.x%MOVE_WIDTH))
#endif
            atomicAdd(&o->beam_promotions,1);
    }
    int until=stage==0 ? 6 : w->goal;
    const Plan* seed=forced_plan(*w,f);
    advance_line(req->data,pools,f,until,w->goal,seed,f.forced,false,nullptr,grouped,o->baseline.length?&o->baseline:nullptr);
#if defined(__CUDA_ARCH__)
    if (grouped && threadIdx.x%MOVE_WIDTH) return;
#endif
    atomicAdd(&o->transitions,f.trials); f.trials=0;
    if (!stage) w->lanes[1][id]=f;
    else store_rollout(req->data,*w,*o,f,id);
}
extern "C" __global__ void v8_layer(const Request* req,const Openings* pools,Work* w,Output* o,int stage) {
    int id=blockIdx.x*blockDim.x+threadIdx.x;
#if defined(__CUDA_ARCH__)
    if (cooperative(w->n)) {
        for (int lane=id;lane<w->n*MOVE_WIDTH;lane+=gridDim.x*blockDim.x)
            layer_line(req,pools,w,o,stage,lane/MOVE_WIDTH,true);
        return;
    }
#endif
    if (id<w->n) layer_line(req,pools,w,o,stage,id,false);
}
// Reserve complete groups in stable order. Check equality after each hash match.
__device__ unsigned path_hash(const Plan& p,int n) {
    unsigned h=2166136261u^(unsigned)p.potion;
    for (int k=0;k<n;++k) if (p.before[k]) h=(h^(unsigned)((k+1)*257+p.before[k]))*0x85ebca6bu;
    for (int j=0;j<n;++j) {
        MoveCode a=p.actions[j];
        h=(h^(unsigned)(a.kind+16*(a.a+1)+256*(a.b+1)+4096*(a.c+1)))*16777619u;
    }
    return h;
}
__device__ int find_slot(const Plan& p,const int* table,const Plan* rows,bool pair,int size=HASH,
                         int origin=-1,const Work* batch=nullptr,int first=0) {
    int len=pair ? 2 : p.length;
    int at=origin<0 ? (int)(path_hash(p,len)&(size-1)):origin;
    while (table[at]) {
        int j=table[at]-1;
        const Plan& old=batch && j>=first ? batch->rows[batch->source[j]]:rows[j];
        if (pair) {
            if (same_prefix(p,old,len)) break;
            at=(at+1)&(size-1);
            continue;
        }
        // The displayed action list is a single representative of all
        // outcomes. It cannot identify arrival, coverage or cost across
        // sibling branches. Keep every distinct policy in the reduction.
        if (old.length==p.length && old.horizon==p.horizon && old.split==p.split &&
            old.scenario_index==p.scenario_index && old.arrival==p.arrival &&
            same_turn_data(old,p)) break;
        at=(at+1)&(size-1);
    }
    return at;
}
// CPU replay tests call the same reduction with a single logical lane.
enum { REDUCE_THREADS=128 };
__device__ int reduction_width() {
#if defined(__CUDA_ARCH__)
    return blockDim.x;
#else
    return 1;
#endif
}
extern "C" __global__ void v8_reserve(Work* w,Output* o) {
    const int lane=threadIdx.x,width=reduction_width();
    if (blockIdx.x || lane>=width) return;
    if (!w->n) { if (!lane) w->extra=0; return; }
    for (int i=lane;i<ROUND_HASH;i+=width) w->scratch[i]=0;
    for (int i=lane;i<w->n;i+=width) {
        const Plan& p=w->rows[i];
        if (p.length) w->full_slot[i]=path_hash(p,p.length)&(ROUND_HASH-1);
    }
    __syncthreads();
    if (lane) return;
    w->extra=0;
    o->attempts+=w->n;

    for (int i=0;i<w->n;++i) {
        const Plan& p=w->rows[i];
        w->base[i]=-1;
        if (!p.length) { ++o->incomplete; continue; }
        int slot=find_slot(p,w->scratch,w->rows,false,ROUND_HASH,w->full_slot[i]);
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
    {
        if (w->allow_items) o->selection.mixed_routes+=w->n+w->extra;
        else {
            int routes=w->n+w->extra;
            o->selection.zero_routes+=routes;
            if (w->mode==CHANGE_ONE) o->selection.one_change_routes+=routes;
            else if (w->mode==CHANGE_TWO) o->selection.two_change_routes+=routes;
            else o->selection.opening_routes+=routes;
        }
    }
    if (w->grouped && !w->allow_items) {
        w->root_cursor=lo(w->firsts,w->root_cursor);
        o->roots_truncated=hi(0,w->firsts-w->root_cursor);
    }
}
__device__ void outcome_line(const Request* req,const Openings* pools,Work* w,Output* o,int id,bool grouped) {
    Partner job=w->siblings[id];
    const Plan& canonical=w->rows[job.parent];
    Lane branch;
    // Only the enumerated outcome changes. In particular a summon before
    // the split must occupy the same cell for the whole common prefix.
    start_line(req->data,branch,canonical.root,-1,w->policy[job.parent],w->phase,w->coin[job.parent],w->goal,
               w->initial_stream[job.parent]);

    branch.board.scenario=job.outcome;
    branch.seek=w->seek[job.parent]; branch.item_mode=w->item_mode[job.parent];
    advance_line(req->data,pools,branch,w->goal,w->goal,&canonical,canonical.split,true,nullptr,grouped);
#if defined(__CUDA_ARCH__)
    if (grouped && threadIdx.x%MOVE_WIDTH) return;
#endif
    if (branch.plan.length>=ACTIONS && !finished(branch.board) && branch.plan.turns<w->goal)
        atomicAdd(&o->selection.action_limit,1);
    close_line(req->data,branch,w->goal);
    atomicAdd(&o->transitions,branch.trials);
    branch.plan.scenario_index=job.outcome;
    if (branch.plan.split!=canonical.split) branch.plan.length=0;
    // Conditional branches can have different numbers of outcomes.
    else if (branch.plan.span!=canonical.span) branch.plan.model_unknown|=8;
    w->rows[w->n+id]=branch.plan;
}
extern "C" __global__ void v8_outcomes(const Request* req,const Openings* pools,Work* w,Output* o) {
    int id=blockIdx.x*blockDim.x+threadIdx.x;
#if defined(__CUDA_ARCH__)
    if (cooperative(w->extra)) {
        for (int lane=id;lane<w->extra*MOVE_WIDTH;lane+=gridDim.x*blockDim.x)
            outcome_line(req,pools,w,o,lane/MOVE_WIDTH,true);
        return;
    }
#endif
    if (id<w->extra) outcome_line(req,pools,w,o,id,false);
}
__device__ int admit(Work& w,Output& o,const Plan& p,int i=-1,int first=0) {
    const Work* batch=i<0 ? nullptr:&w;
    int at=find_slot(p,o.table,o.plans,false,HASH,batch?w.full_slot[i]:-1,batch,first);
    if (o.table[at]) {
        ++o.duplicates;
        return o.table[at]-1;
    }
    if (o.count>=LIMIT) { ++o.incomplete; return -1; }
    int index=o.count++;
    o.table[at]=index+1;
    if (batch) w.source[index]=w.reduced[i];
    else {
        o.plans[index]=p;
        offer(o,p);
    }
    if (unhurt(p) && !p.shield_breaks && !(p.model_unknown&~64)) ++o.safe_groups;
    if (!p.uses && !o.roots_seen[p.root]++) ++o.first_covered;
    o.potions_covered|=1<<p.potion;
    if (!p.uses && p.length>=2 && p.split!=1 && !p.before[0] && !p.before[1]) {
        int pair=find_slot(p,o.pair_table,o.plans,true,HASH,batch?w.pair_slot[i]:-1,batch,first);
        if (!o.pair_table[pair]) { o.pair_table[pair]=index+1; ++o.pairs_covered; }
    }
    o.peak_depth=hi(o.peak_depth,p.turns);
    if (!p.alive) ++o.dead;
    else if (p.clear) ++o.clear;
    else if (p.turns>=p.horizon) ++o.full;
    return index;
}
// Item uses and commands must agree through the reveal.
// Only a distinct observation permits different suffixes.
__device__ int outcome_row(const Work& w,int i,int k) { return k?w.base[i]+k-1:i; }
// Recheck the full group before replacing a leaf that may worsen another cost.
__device__ int reduce_outcomes(Work* w,Output* o,int i,Plan* copy) {
    const Plan& first=w->rows[i];
    int worst=i, span=first.split?first.span:1, uncertain=first.model_unknown;
    long long mass=first.split && first.draw_mass<0 ? 0 : (w->combos>=3 && first.split ? first.draw_mass : (w->combos==1));
    long long clean=unhurt(first)*mass;
    long long mean_score=(long long)first.score*mass;
    long long hits=(long long)first.hits*mass, lost=(long long)first.lost*mass;
    int complete=first.complete, clear=first.clear, progress=makes_progress(first);
    int latest=progress_turn(first);
    bool supported=span>1 && first.scenario_index==0 && reached_safely(first);
    int eta=first.arrival ? first.arrival : NO_PROGRESS,kill=kill_rank(first);
    int max_uses=first.uses, max_shields=first.shield_breaks, max_turns=first.turns;
    int max_commands=command_count(first), max_equips=equip_count(first);
    int delay=first.uses?first.delay:ACTIONS, covered=first.complete?first.horizon:first.covered;
    int sampled=first.sampled_events, boundary=first.boundary;
    int wave=first.wave_ready, armed=armed_boundary(first);
    int safe=first.safe_paid, gain=first.boss_damage, exposed=first.boss_threat;
    int intact=first.intact, dose_at=first.dose_at;
    bool consistent=true;
    int first_hits=first.first_hits,first_lost=first.first_lost,first_revived=first.first_revived;
    int first_shields=first.first_shield_breaks;
    for (int k=1;k<span;++k) {
        int j=outcome_row(*w,i,k);
        const Plan& sibling=w->rows[j];
        if (sibling.length<first.split || sibling.scenario_index!=k || sibling.split!=first.split ||
            sibling.span!=span || sibling.horizon!=first.horizon ||
            !same_prefix(first,sibling,first.split)) { worst=-1; break; }
        uncertain|=sibling.model_unknown;
        supported=supported && reached_safely(sibling);
        // Maxima apply even to a wounded policy. Its worst health branch
        // need not be the one spending the most items or commands.
        max_uses=hi(max_uses,sibling.uses);
        max_shields=hi(max_shields,sibling.shield_breaks);
        max_turns=hi(max_turns,sibling.turns);
        max_commands=hi(max_commands,command_count(sibling));
        max_equips=hi(max_equips,equip_count(sibling));
        if (sibling.uses) delay=lo(delay,sibling.delay);
        if (!sibling.complete) covered=lo(covered,sibling.covered);
        safe=lo(safe,sibling.safe_paid);
        intact=lo(intact,sibling.intact);
        if (dose_at!=sibling.dose_at) dose_at=0;
        exposed|=sibling.boss_threat;
        gain=sibling.boss_at==first.boss_at ? lo(gain,sibling.boss_damage):0;
        sampled=hi(sampled,sibling.sampled_events);
        boundary|=sibling.boundary;
        wave&=sibling.wave_ready;
        armed|=armed_boundary(sibling);
        first_hits=hi(first_hits,sibling.first_hits);
        first_lost=hi(first_lost,sibling.first_lost);
        first_revived=hi(first_revived,sibling.first_revived);
        first_shields=hi(first_shields,sibling.first_shield_breaks);
        for (int t=0;t<k;++t) {
            const Plan& seen=w->rows[outcome_row(*w,i,t)];
            if (seen.reveal==sibling.reveal && (seen.length!=sibling.length ||
                !same_prefix(sibling,seen,seen.length))) { uncertain|=8; consistent=false; break; }
        }
        complete&=sibling.complete; clear&=sibling.clear; progress&=makes_progress(sibling);
        latest=hi(latest,progress_turn(sibling));
        eta=hi(eta,sibling.arrival ? sibling.arrival : NO_PROGRESS); kill=hi(kill,kill_rank(sibling));
        int weight=sibling.draw_mass<0 ? 0 : (w->combos>=3 ? sibling.draw_mass : (w->combos==1));
        mass=mass && weight ? mass+weight : 0;
        clean+=unhurt(sibling)*weight;
        mean_score+=(long long)sibling.score*weight;
        hits+=(long long)sibling.hits*weight; lost+=(long long)sibling.lost*weight;
        // Keep damage on every branch visible to the cycle check.
        if (compare_plan(sibling,w->rows[worst],LEAF_ORDER)<0) worst=j;
    }
    if (worst<0) { if (!copy) atomicAdd(&o->incomplete,1); return -1; }
    if (copy) *copy=w->rows[worst];
    Plan& p=copy ? *copy : w->rows[worst];

    p.samples=span;
    p.model_unknown|=uncertain;
    p.sampled_events=sampled;
    if (span>1) {
        p.intact=intact;
        p.dose_at=consistent?dose_at:0;
        p.safe_paid=consistent?safe:0;
        p.boss_damage=consistent?gain:0;
        p.boss_threat=p.boss_damage && exposed;
        if (!p.boss_damage) p.boss_at=p.boss_reply=0;
        p.uses=max_uses; p.shield_breaks=max_shields;
        // Retain the time to the worst death when every candidate loses.
        if (p.alive) p.turns=max_turns;
        p.policy_commands=max_commands; p.policy_equips=max_equips;
        p.delay=max_uses?delay:0;
        p.covered=covered; p.boundary=boundary;
        p.wave_ready=wave && consistent;
        if (armed) p.urgent=1;
        p.first_hits=first_hits; p.first_lost=first_lost;
        p.first_revived=first_revived; p.first_shield_breaks=first_shields;
    }
    if (!copy && (sampled || (uncertain&(8|PENDING_ITEM_DRAW)))) atomicAdd(&o->selection.partial_groups,1);
    if (mass>2147483647LL) mass=0;
    p.complete=complete; p.clear=clear;
    if (span>1) {
        if (!progress) p.progress=0;
        p.first_progress=progress ? latest : p.horizon+1;
        // OR over legal continuations for each distinct reveal, AND over
        // every successor. No finite safe bound from an incomplete policy.
        supported=supported && !(uncertain&8) && !p.reply_partial;
        p.arrival=supported && progress && eta<NO_PROGRESS ? eta : 0;
        p.first_kill=supported && kill<NO_PROGRESS ? kill : 0;
    }
    if (uncertain&(2|4|8|16|128|256|PENDING_ITEM_DRAW)) p.complete=p.clear=0;
    p.clean_mass=p.hit_mass=0;
    // Uniform enumeration requires equal products across all leaves.
    if (span>1 && mass && !sampled && !uncertain && !p.reply_partial && !p.response &&
        hits<=2147483647 && lost<=2147483647) {
        p.mass=mass; p.clean_mass=clean; p.hit_mass=(int)hits; p.lost_mass=(int)lost;
    }
    // Partial weights may break a positional tie but cannot establish a win probability.
    if(w->combos>=3 && span>1 && mass && !(uncertain&8)) {
        p.score=(int)((3LL*p.score+mean_score/mass)/4);
        p.enemy_mass=mass;
    }
    if (copy) offer(*o,p);
    return worst;
}
__device__ __noinline__ void keep_prior_group(Work& w,Output& o,int i) {
    Plan original;
    reduce_outcomes(&w,&o,i,&original);
}
__device__ __noinline__ void visible_responses(Work& w,Output& o) {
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
            if (a.split==b.split && a.span==b.span && a.root==b.root && a.horizon==b.horizon && same_prefix(a,b,a.split)) break;
            slot=(slot+1)&(ROUND_HASH-1);
        }
        if (!w.scratch[slot]) { w.scratch[slot]=i+1; continue; }
        int first=w.scratch[slot]-1;
        for (int k=0;k<a.span;++k) {
            const Plan& p=w.rows[outcome_row(w,i,k)];
            Plan& kept=w.rows[outcome_row(w,first,k)];
            if (p.reveal!=kept.reveal) continue;
            // Choose a continuation after the reveal. Prefer a known finish
            // here only. The worst-branch reduction must still expose damage.
            if (compare_plan(p,kept,LEAF_ORDER)<=0) continue;
            // A branch spending an item must not erase its free control.
            if (p.uses>kept.uses || (solved_unhurt(kept) && (p.shield_breaks>kept.shield_breaks ||
                p.turns>kept.turns || command_count(p)>command_count(kept) ||
                equip_count(p)>equip_count(kept))))
                keep_prior_group(w,o,first);
            kept=p;
        }
    }
}
// Reduce completed groups exactly once. A node retains its cheapest
// remaining no-more-item route, including a damaged or lethal one.
extern "C" __global__ void v8_reduce(Work* w,Output* o) {
    const int lane=threadIdx.x,width=reduction_width();
    if (blockIdx.x || lane>=width || !w->n) return;
    __shared__ int first_id[REDUCE_THREADS], safest[REDUCE_THREADS];
    const int start=o->count;
    if (w->extra) {
        for (int i=lane;i<ROUND_HASH;i+=width) w->scratch[i]=0;
        __syncthreads();
        if (!lane) visible_responses(*w,*o);
        __syncthreads();
    }
    int leader=-1,intact=0;
    for (int i=lane;i<w->n;i+=width) {
        int row=w->reduced[i]=w->base[i]<0?-1:reduce_outcomes(w,o,i,nullptr);
        if (row<0) continue;
        const Plan& p=w->rows[row];
        w->full_slot[i]=path_hash(p,p.length)&(HASH-1);
        if (p.length>=2) w->pair_slot[i]=path_hash(p,2)&(HASH-1);
        if (!p.uses) intact=hi(intact,p.intact);
        else if (!injury_branch(o->baseline,p)) continue;
        if (leader<0 || compare_plan(p,w->rows[leader])>0) leader=row;
    }
    first_id[lane]=leader; safest[lane]=intact;
    __syncthreads();
    if (!lane) {
        for (int i=0;i<w->n;++i) {
            int row=w->reduced[i];
            if (row<0) continue;
            const Plan& a=w->rows[row];
            if (w->allow_items) {
                ItemNode& node=w->nodes[w->branch[i]];
                if (compare_plan(a,node.best)>0) { node.best=a; node.expanded=0; }
            }
            admit(*w,*o,a,i,start);
        }
        for (int j=0;j<width;++j) {
            o->selection.zero_intact=hi(o->selection.zero_intact,safest[j]);
            if (first_id[j]>=0) offer(*o,w->rows[first_id[j]]);
        }
        select_policy(*o);
    }
    __syncthreads();
    for (int i=start+lane;i<o->count;i+=width) o->plans[i]=w->rows[w->source[i]];
}
extern "C" __global__ void v8_choose(const Request* q,Work* w,Output* o) {
    if (blockIdx.x || threadIdx.x || w->following) return;
    // A parent may be improved after its first children were generated.
    // Back up actual suffixes in reverse depth order, without simulations.
    for (int i=w->node_count-1;i>=0;--i) {
        const ItemNode& node=w->nodes[i];
        int winner=i;
        if (node.child>=0 && compare_plan(w->nodes[node.child].best,node.best)>0) winner=node.child;
        const Plan& value=w->nodes[winner].best;
        if (!value.length) continue;
        if (node.parent>=0) {
            int& candidate=w->nodes[node.parent].child;
            if (candidate<0 || compare_plan(value,w->nodes[candidate].best)>0) candidate=winner;
        } else if (injury_branch(o->baseline,value) &&
                   (w->winner<0 || compare_plan(value,w->nodes[w->winner].best)>0)) w->winner=winner;
    }
    if (w->node_count) {
        o->relief={};
        if (w->winner>=0) o->relief=w->nodes[w->winner].best;
    }
    select_policy(*o);
    o->dice_trials=!o->best.alive ? w->dice_budget:0;
}
extern "C" __global__ void v8_end(const Request* q,Work* w,Output* o,Journal* h) {
    if (blockIdx.x || threadIdx.x) return;
    o->attempts+=o->dice_checked;
    o->dice_trials=o->dice_checked;
    select_policy(*o);
    o->staged=playable(q->data,*o);
    if (q->seq<0) return;
    const Plan& a=o->best;
    h->previous.length=h->control.length=0;
    if (!o->staged || !a.length || a.potion==DICE) return;
    h->previous=a; h->control=o->baseline;
    if (!w->following) {
        h->future_count=0;
        if (w->winner>=0 && a.uses>1 && a.uses<=ACTIONS) {
            int j=w->nodes[w->winner].parent;
            for (int k=a.uses-2;k>=0 && j>=0;--k) {
                h->future[k]=w->nodes[j].best;
                ++h->future_count;
                j=w->nodes[j].parent;
            }
            if (h->future_count!=a.uses-1) h->future_count=0;
        }
    }
    h->potion_count=a.potion ? (q->held_count>>((a.potion-1)*4))&15:0;
}
extern "C" __global__ void extra_probe(const Request* q,Work* w,Output* o,Journal* h) {
    if (threadIdx.x || blockIdx.x) return;
    o->extra.first_attempts=o->attempts;
    o->extra.first_budget=w->cutoff;
}
// Compare the entire initialized board. Stale inactive slots can only prevent merging.
__device__ __noinline__ bool identical_position(const Board& a,const Board& b) {
    // Reject common collisions before reading inactive storage. Compare
    // every word on a match, issuing independent loads in fixed chunks.
    if (a.count!=b.count || a.queued!=b.queued || a.potions!=b.potions ||
        a.consumptions!=b.consumptions || a.free_flip_used!=b.free_flip_used ||
        a.swap_charge!=b.swap_charge || a.lights!=b.lights || a.wave!=b.wave)
        return false;
    return same_turn_data(a,b);
}
// Diagnostic enumeration for a single command and its observable outcomes.
// Each inventory use requires a fresh observation.
// Group by visible facts alone. Internal ordering and selectors are hidden.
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
        if(x.action==LOAD && (x.next!=y.next || ((x.flags^y.flags)&EFFECT_MASK))) return false;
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
// Fallback intents are forecasts and cannot certify a policy.
__device__ bool ao_guessed_intent(const Input& p,const Board& b,const Unit& u) {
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
            return u.pattern<0 || (!u.pattern && u.ai_count<0 && !(u.flags&FUMIKO_CLOCK));
        case BARU:
            return u.pattern<0 || (!u.pattern && u.previous_pattern<0);
        case IEYASU: case HIDEYOSHI: case SHOGUN_TWO: {
            if (u.pattern>0 || (u.action!=WAIT && u.action!=FIRE)) return false;
            // Preserve uncertainty after a failed draw or an incomplete snapshot.
            if (u.pattern<0 || b.unknown) return true;
            if (u.kind==IEYASU && u.action==WAIT && !u.count && mag(u.facing)==1) {
                int away=u.cell-u.facing;
                return inside(b,away) && at(b,away)<0;
            }
            if (u.kind!=SHOGUN_TWO || u.action!=FIRE || !u.count) return true;
            int first=u.queue[0].id;
            switch (u.previous_pattern) {
                case 1: return u.count!=2 || !named(p,first,U_CHARGE) || !named(p,u.queue[1].id,U_SWIRL);
                case 3: return !((u.count==1 || (u.count==2 && named(p,first,U_ORIGIN))) &&
                                named(p,u.queue[u.count-1].id,U_BARRAGE));
                case 4: return u.count!=1 || !named(p,first,U_SHURIKEN);
                case 5: return u.count!=1 || !named(p,first,U_ORIGIN);
                default: return true;
            }
        }
        case SOUL:
            return u.pattern<0 || u.ai_wait<0 || u.phase<=0;
        default: return false;
    }
}
__device__ bool ao_pending_draw(const Input& p,const Board& b,bool paid) {
    for (int j=1;j<b.count;++j) {
        const Unit& u=b.units[j];
        if (u.hp<=0) continue;
        if (paid && ao_guessed_intent(p,b,u)) return true;
        // A missing compatibility profile can change the set of legal actions.
        if (paid && (b.units[0].flags&UNKNOWN_COPY_PROFILE) &&
            (u.kind==SATO || u.kind==KABUKAI) && holds(p,u,U_COPY_MIRROR)) return true;
        if (u.action==LOAD && ao_unresolved_weapon(p,u.next)) return true;
        for (int k=0;k<u.count;++k)
            if (ao_unresolved_weapon(p,u.queue[k].id)) return true;
    }
    return false;
}
__device__ void ao_reset_roll(Board& b) {
    b.stream=0;
    b.scenario=b.chance_count=b.first_span=b.copy_weight=0;
    b.chance_span=1; // Keep the previous physical slot.
}
__device__ int ao_gcd(int a,int b) {
    while (b) { int t=a%b; a=b; b=t; }
    return a;
}
// A current cooldown cannot rule out unobserved persistent effects.
__device__ bool ao_external_status(const Input& p,const Shot& shot) {
    if (shot.id<0 || shot.id>=96) return true;
    const int kind=p.defs[shot.id].kind;
    return shot.effect==BURN || kind==TORCH || kind==OTSUCHI || kind==METSUBUSHI;
}
// Require complete inputs for certification.
__device__ bool ao_incomplete(const Input& p,const Board& b,bool paid) {
    if (b.stream || b.sampled || b.unknown || b.uncertain_loot || b.relit) return true;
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
    }
    return false;
}
// Retry if conditional branches increase the joint outcome count.
// Truncated expansions remain unresolved.
__device__ __noinline__ AoExpansion ao_expand(const Input& p,const Board& in,
                                               MoveCode move,AoOutcome* out,int cap) {
    AoExpansion x={0,0,0,0,1,1};
    if (!out || cap<1) { x.flags=AO_LIMIT; return x; }
    if (in.invalid || finished(in) || move.kind<WAIT || (move.kind>FIRE && move.kind!=UNQUEUE)) {
        x.flags=AO_INVALID; return x;
    }
    if (ao_incomplete(p,in,move.kind!=UNQUEUE && !(p.free_flip && move.kind==FLIP) && !free_load(in,move))) {
        x.flags=AO_UNKNOWN; return x;
    }
    cap=lo(cap,AO_MAX);
    int denominator=1, copies=0, distribution=0;
    for (int selector=0;selector<x.needed;++selector) {
        x.trials=selector+1;
        AoOutcome& o=out[x.count];
        Board& b=o.board;
        b=in; ao_reset_roll(b);
        o.events={}; o.scenario=selector; o.observation=-1;
        o.weight=o.flags=0;
        b.scenario=selector;
        step(p,b,move,o.events,false,true);
        const int span=b.chance_span, remainder=b.scenario;
        const int draws=b.chance_count, mass=b.copy_weight;
        ao_reset_roll(b);
        // Clear inactive slots before matching observations. Spawns overwrite them in full.
        if (span>1) for (int j=b.count;j<in.count;++j) b.units[j]={};
        if (b.invalid || span<1) o.flags|=AO_INVALID;
        if (b.sampled || b.uncertain_loot || b.relit || (b.unknown & ~1) ||
            ((b.unknown&1) && !b.wave_landed)) o.flags|=AO_UNKNOWN;
        // Free actions retain state that may be absent from the snapshot.
        if (move.kind==FLIP && p.free_flip && in.special==SHARP_TURN &&
            (b.won || b.wave_landed || b.count==1 ||
             (o.events.streak && (p.chilling_combo || p.curse_combo || p.kobushi || p.recharge || p.triple))))
            o.flags|=AO_UNKNOWN;
        if (!o.flags) {
            if (b.wave_landed) o.flags|=AO_BOUNDARY;
            if (o.events.hits || o.events.lost || o.events.revived) o.flags|=AO_HIT;
            if (b.units[0].hp<=0) o.flags|=AO_DEAD;
            // A later draw cannot undo recorded damage.
            if (!finished(b) && ao_pending_draw(p,b,!unpaid(b,move))) o.flags|=AO_UNKNOWN;
        }
        x.flags|=o.flags & (AO_INVALID|AO_UNKNOWN);
        x.needed=hi(x.needed,span);
        if (x.needed>cap) x.flags|=AO_LIMIT;
        // Keep the canonical selector with no unused digits.
        if (remainder && !(x.flags & (AO_INVALID|AO_UNKNOWN|AO_LIMIT))) continue;
        ++x.count;
        if (x.flags & (AO_LIMIT|AO_UNKNOWN|AO_INVALID)) break;
        if (!selector && span==1) {
            o.observation=0; o.weight=1; x.weight=x.groups=1;
            return x;
        }
        if (!selector) for (int j=1;j<in.count;++j) {
            const Unit& u=in.units[j];
            if ((u.kind==SATO || u.kind==KABUKAI) && u.action==FIRE && holds(p,u,U_COPY_MIRROR))
                ++copies;
        }
        int type=mass>0 && draws==1 && (copies==1 || (!copies && p.intent_pools)) ? 2 :
                 (!copies && !p.intent_pools && (p.chilling_combo || p.curse_combo) ? 1 : 0);
        if (mass<0) type=0;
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
            // Hidden successors sharing one observation require a common continuation.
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

// Inventory commands preserve the turn.
// Compute each reroll from the original board and branch only on visible choices.
__device__ __noinline__ AoExpansion ao_expand_item(const Input& p,const Board& in,
                                                   int item,AoOutcome* out,int cap) {
    AoExpansion x={0,0,0,0,1,1};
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
        x.needed*=reroll_options(in,j).count;
    }
    if (x.needed>lo(cap,AO_MAX)) x.flags|=AO_LIMIT;
    const int count=x.flags?1:x.needed;
    x.trials=count;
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
                if (!dice_affects(u)) continue;
                Rerolled r=reroll_options(in,j);
                u.action=r.actions[digits%r.count]; digits/=r.count;
                // Preserve queued actions and history while replacing an intent.
                u.next=-1;
                u.flags&=~EFFECT_MASK;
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
    if (item==DICE && x.count>1) x.flags|=AO_UNWEIGHTED;
    if (x.flags) for (int i=0;i<x.count;++i) out[i].weight=0;
    else x.weight=x.count;
    return x;
}
__device__ AoExpansion ao_probe_item(const Input& p,const Board& in,int item,AoOutcome& one) {
    return ao_expand_item(p,in,item,&one,1);
}
