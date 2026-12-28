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
    int boosted, potions, trap_count, hazard_count, lights, lights_guessed, previous_hp, invalid, free_flip_used;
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
struct Plan { MoveCode actions[ACTIONS]; int length, potion, lost, first_lost, clear, alive, score, shield_breaks,
                                        first_shield_breaks, revived, root, special_steps, special_high, progress, first_progress, continued, statue_value, statue_fell;
    int hits, first_hits, turns, uses, split, span, horizon, boundary, model_unknown, urgent, readiness, complete, samples, scenario_index;
    int collected, pickup_mask, pickup_at, pickup_cell, pickup_type, secondary, secondary_at, trade, stock_gain, first_pickups, potion_healing;
    int response, light_cost, reply_partial, first_revived;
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
    int flags, next_due, delayed, elite, cutoff, checked, layouts, reply_shield;
    int draws, draw_roots, draw_warnings, draw_trials, draw_partial, light_partial;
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
    SAVE_ITEM, PREVENT_DAMAGE, PREVENT_DEATH, PREVENT_REVIVAL, LOCAL_SURVIVAL, REROLL_SURVIVAL, PROTECT_WINDOW
};
enum SearchStop { SEARCH_MORE, FOLLOW_SEQUENCE, SHORT_FINISH, READY_IMPACT, FOLLOW_DOSE, READY_BOSS, FOLLOW_BOSS, FOLLOW_RESCUE };
struct Selection {
    int zero_target, mixed_target, review_target, zero_routes, mixed_routes;
    int reason, immediate, emergency, omissions, delays, action_limit, dose_limit, partial_groups, dice_reserved;
    int bound, replay_status, advancing, stop, zero_intact;
    int escape_checks, escape_branches, escape_turns;
    int rescue_checks, rescue_outcomes, pressure_checks, lethal_checks, forced_hit;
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
    // Indexed by the shortest observed window. A short boundary may be
    // useful against an immediate threat but must not displace a full rescue.
    Plan by_window[MAIN_LIMIT+1], local;
    // A long zero-dose reference is for item authorization. Do not maximize
    // time until reinforcements when selecting a zero-dose action.
    Plan advance;
    // A local escape can be preferable to known damage on an unresolved
    // line. It is never a control, a solved win or a reason to use an item.
    Plan evade, pressure;
    // Keep independent one-dose witnesses for use before paid turn 1 or 2.
    Plan protection[2];
    // Only the deterministic common prefix of a contingent escape.
    Plan escape_prefix;
    // Longest escape safe through its own observation cutoff.
    Plan covered_escape;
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
    // Count an ineffective direct tile just like an empty shot. A status can
    // still land in darkness and a shockwave can still reach a neighbour.
    if (!who && n==1 && a.kind==DIRECT && in_darkness(b,b.units[hits[0]])) {
        int cell=b.units[hits[0]].cell;
        if (shot.effect==PLAIN || shot.effect==PERFECT || shot.effect==DOUBLE ||
            (shot.effect==SHOCKWAVE && at(b,cell-1)<=0 && at(b,cell+1)<=0)) n=0;
    }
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
__device__ int hero_move(const Input& p, Board& b, MoveCode a, Events& e) {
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
__device__ __noinline__ void step(const Input& p, Board& b, MoveCode move, Events& e, bool score_only=false) {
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
    } else hero_origin=hero_move(p, b, move, e);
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
        if (b.previous_hp >= 0 && u.hp < b.previous_hp && !b.lights_guessed) {
            unsigned all = (1u << b.cells) - 1u;
            unsigned free = all & ~(b.lights | (1u << u.cell));
            int count = u.hp * 1000 > 333 * u.maximum ? 2 : 1;
            if (!(u.flags & CORRUPTED) && u.hp * 1000 > 666 * u.maximum) count = 3;
            b.lights_guessed = __popc(free) > count;
            if (b.lights_guessed) {
                // Replan when the new layout is visible.
                b.unknown |= 128;
                b.wave_landed = 1;
            }
            b.lights = free;
        }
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
template<class Visitor> __device__ void legal(const Board& b, Visitor& visit, bool allow_flip, bool allow_free_load=true, bool exhaustive=false) {
    visit({WAIT, -1, -1, -1});
    if (b.units[0].stun || b.units[0].ice) return;
    if (allow_flip) visit({FLIP, -1, -1, -1});
    if (can_step(b, -1)) visit({LEFT, -1, -1, -1});
    if (can_step(b, 1)) visit({RIGHT, -1, -1, -1});
    int usable[TILES], count = 0;
    for (int i = 0; i < b.queued; ++i) usable[count++] = b.queue[i];
    if (allow_free_load && (b.units[0].flags&ALLOW_UNQUEUE))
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
        if (b.queued < STACK) visit({LOAD, i, -1, -1});
        if (exhaustive || b.queued==STACK) for (int n = 0; n < b.queued; ++n) {
            // Exclude cycles of equivalent free queue edits.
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
    return severity + lo(1023,event.lost)*INJURY_RISK + lo(255,event.hits);
}
// Match the actual boss by its stable source, not by a cell or a moving
// array index. Twin-side damage is already reflected on the main twin.
// Ignore a new phase, a despawn or a summon with no original identity.
__device__ int boss_drop(const Input& origin,const Board& b) {
    int drop=0;
    for (int i=1;i<b.count;++i) {
        const Unit& u=b.units[i];
        if (!(u.flags&BOSS) || u.kind==TWIN_SIDE || u.hp<=0 ||
            u.source<=0 || u.source>=origin.board.count) continue;
        const Unit& start=origin.board.units[u.source];
        if (start.kind==u.kind && start.phase==u.phase && start.maximum==u.maximum &&
            (start.flags&BOSS)) drop=hi(drop,start.hp-u.hp);
    }
    return drop;
}
__device__ bool danger(const Board& b);
__device__ void record_window(Plan& r,const Board& b,const Input* origin,int previous,bool paid) {
    // A hypothetical no-damage continuation can veto a speculative dose.
    // Only a known segment below may positively justify spending one.
    if (r.uses && !r.dose_at) r.dose_at=previous+1;
    if (paid && r.alive && !r.hits && !r.lost && !r.revived) r.intact=r.turns;
    // A hidden draw history affects the NEXT draw from its pool. The
    // current visible outcomes are already reduced by their shortest prefix.
    if (!paid || r.safe_paid!=previous || r.uses>1 || r.hits || r.lost || r.revived ||
        r.shield_breaks || r.model_unknown || b.units[0].hp<=0 || b.invalid ||
        b.lights_guessed || b.chance_count>1 || b.sampled || b.uncertain_loot ||
        b.wave_landed || b.collected) return;
    r.safe_paid=r.turns;
    if (!origin || r.uses || b.won || (!r.progress && !r.boss_pending)) return;
    int loss=boss_drop(*origin,b);
    // Take credit only once a further paid reply has been simulated.
    // Regeneration before that reply reduces or erases the gain.
    int confirmed=lo(loss,r.boss_pending);
    if (confirmed && (!r.boss_damage ||
        (long long)confirmed*(r.boss_at/TURN_COST+1) > (long long)r.boss_damage*r.turns)) {
        r.boss_damage=confirmed;
        r.boss_at=(r.turns-1)*TURN_COST+r.pending_at;
        r.boss_reply=r.length;
        r.boss_threat=danger(b);
    }
    r.boss_pending=(!r.split || r.length<=r.split) ? loss:0;
    r.pending_at=r.length;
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
    route.boundary = board.wave_landed;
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
        return best[lo(rank,count-1)].move;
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
        b.lights_guessed || (b.unknown&~64) || (unpaid(b,m) && !finished(b))) return POSSIBLE_ESCAPE;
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
        if (free_prefix) reply_rank=hi(reply_rank,lo(POSSIBLE_ESCAPE,opening_rank(next,e,move)));
        if (acceptable(next, move, e)) {
            if (cache && count<SAVED_SECONDS) cache->commands[count]=save_move(move);
            ++count;
        }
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
           (!p.split || (p.span>0 && p.samples==p.span)) && !p.response && !p.light_cost;
}
__device__ int compare_chance(const Plan& a,const Plan& b) {
    bool wa=weighted(a), wb=weighted(b);
    if (!wa && !wb) return 0;
    long long m=wa?a.mass:1, n=wb?b.mass:1;
    long long d=(wa?a.clean_mass:int(protected_cost(a)<HIT_UNIT))*n-
                (wb?b.clean_mass:int(protected_cost(b)<HIT_UNIT))*m;
    if (!d) d=(wb?b.lost_mass:(protected_cost(b)/HEALTH_UNIT)&1023)*m-
              (wa?a.lost_mass:(protected_cost(a)/HEALTH_UNIT)&1023)*n;
    if (!d) d=(wb?b.hit_mass:(protected_cost(b)/HIT_UNIT)&255)*m-
              (wa?a.hit_mass:(protected_cost(a)/HIT_UNIT)&255)*n;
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
// Optimistic cost of an unfinished line: later actions cannot undo a
// contact, dose, shield break, command, tile submission or elapsed turn.
// Never charge for a future paid turn: a free move can finish the fight.
__device__ bool beyond_finish(const Plan& p,const Plan& win) {
    if (!win.length || !clean_win(win) || p.complete || p.split) return false;
    // Keep the control even when a paid route has already finished.
    if (win.uses && !p.uses) return false;
    if (p.hits || p.lost || p.revived) return true;
    const int spend=compare_spend(p,win);
    if (spend) return spend<0;
    int shields=protected_shields(win);
    if (p.shield_breaks!=shields) return p.shield_breaks>shields;
    int least=p.length+p.uses+1, limit=command_count(win);
    if (least!=limit) return least>limit;
    int equips=equip_count(win);
    if (p.policy_equips!=equips) return p.policy_equips>equips;
    return p.turns>win.turns;
}
__device__ bool known_group(const Plan& p) {
    return !p.reply_partial && !p.sampled_events && !(p.model_unknown&~(p.boundary?65:64)) &&
           (!p.split || (p.span>0 && p.samples==p.span));
}
__device__ bool covers(const Plan& p,int depth) {
    return known_group(p) && (p.complete || !p.alive || p.boundary || p.covered>=depth);
}
__device__ bool secured_win(const Plan& a) {
    return a.complete && a.alive && !a.revived && known_group(a) && protected_cost(a)<RAISE_UNIT;
}
// The Monk's deterministic tail was checked by kicks_finish at the storage
// boundary. Give that prefix survival credit without publishing a full win.
__device__ bool finish_backed(const Plan& a) {
    return secured_win(a) || (a.model_unknown==512 && a.boundary && a.length==2*MAIN_LIMIT &&
        !a.turns && !a.uses && !a.split && !a.sampled_events && unhurt(a) && checked_reply(a));
}
// Shields remain a resource tie-breaker after the choice to spend an item.
__device__ int injury_rank(int cost) { return cost/HIT_UNIT; }
__device__ int first_injury(const Plan& a) {
    return harm(false,a.first_revived,a.first_lost,0,a.first_hits);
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
__device__ int compare_plan(const Plan& a,const Plan& b,PlanOrder order=POLICY_ORDER) {
    bool leaf=order==LEAF_ORDER, keep_ties=order==PRESERVE_TIES;
    bool win_a=leaf ? solved_unhurt(a):clean_win(a), win_b=leaf ? solved_unhurt(b):clean_win(b);
    if (win_a!=win_b) return win_a?1:-1;
    if (win_a) return compare_cost(a,b,keep_ties);
    // Compare the worst branch first. Shields are a resource cost.
    if (!leaf && finish_backed(a)!=finish_backed(b)) return finish_backed(a)?1:-1;
    if (!leaf && clean_wave(a)!=clean_wave(b)) return clean_wave(a)?1:-1;
    if (!leaf && clean_wave(a)) return compare_cost(a,b,keep_ties,true);
    int x=injury_rank(protected_cost(a)), y=injury_rank(protected_cost(b));
    if (x>=FATAL_UNIT/HIT_UNIT && y>=FATAL_UNIT/HIT_UNIT && a.turns!=b.turns)
        return a.turns-b.turns;
    if (x!=y) return x<y?1:-1;
    // With equal overall harm, do not take a hit now for a faster attack.
    // Include every free command up to and including the first paid turn.
    x=first_injury(a); y=first_injury(b);
    if (x!=y) return x<y?1:-1;
    if (!leaf) {
        if (known_group(a)!=known_group(b)) return known_group(a)?1:-1;
        int chance=compare_chance(a,b);
        if (chance) return chance;
    }
    if (a.complete!=b.complete) return a.complete-b.complete;
    int spend=compare_spend(a,b);
    if (spend) return spend;
    int shields=protected_shields(b)-protected_shields(a);
    if (shields) return shields;
    if (!a.complete) {
        if (armed_boundary(a)!=armed_boundary(b)) return armed_boundary(b)?1:-1;
        if (a.clear!=b.clear) return a.clear-b.clear;
        if (makes_progress(a)!=makes_progress(b)) return makes_progress(a)?1:-1;
        if (progress_rank(a)!=progress_rank(b)) return progress_rank(b)-progress_rank(a);
        if (kill_rank(a)!=kill_rank(b)) return kill_rank(b)-kill_rank(a);
        if (a.statue_value!=b.statue_value) return a.statue_value-b.statue_value;
        if (a.urgent!=b.urgent) return b.urgent-a.urgent;
        if (a.progress!=b.progress) return a.progress-b.progress;
        if (a.readiness!=b.readiness) return a.readiness-b.readiness;
        if (a.trade!=b.trade) return a.trade-b.trade;
        if (a.stock_gain!=b.stock_gain) return a.stock_gain-b.stock_gain;
    }
    int effort=effort_order(a,b);
    if (effort) return effort;
    return keep_ties ? 0 : stable_order(a,b);
}
__device__ bool control_candidate(const Plan& a,int depth) {
    return a.length && !a.uses && !a.potion && !a.before[0] &&
        (!a.alive || a.complete || a.boundary || a.horizon>=depth);
}
__device__ bool control_better(const Plan& a,const Plan& b,int depth) {
    if (!control_candidate(a,depth)) return false;
    if (!b.length) return true;
    if (finish_backed(a) || finish_backed(b) || clean_wave(a) || clean_wave(b))
        return compare_plan(a,b)>0;
    if (a.alive!=b.alive) return a.alive>b.alive;
    // Death censors later summons and draws. Preferring "known" first
    // would reward dying before the unknown event can be observed.
    if (!a.alive && a.turns!=b.turns) return a.turns>b.turns;
    bool verified_a=covers(a,depth), verified_b=covers(b,depth);
    if (verified_a!=verified_b) return verified_a;
    // Both observations have reached a real decision point. A longer
    // wait for reinforcements cannot buy priority over lower actual harm.
    if (verified_a && a.alive) {
        int x=injury_rank(protected_cost(a)), y=injury_rank(protected_cost(b));
        if (x!=y) return x<y;
        if (first_injury(a)!=first_injury(b)) return first_injury(a)<first_injury(b);
        if (armed_boundary(a)!=armed_boundary(b)) return !armed_boundary(a);
    }
    // A shorter observation can hide the very injury we are comparing.
    int time_a=lo(depth,a.covered), time_b=lo(depth,b.covered);
    if (a.alive && time_a!=time_b) return time_a>time_b;
    return compare_plan(a,b)>0;
}
// A shorter NEW observation is admissible only after the action has
// actually achieved progress and the entire response has been resolved.
// Ordinary cutoffs, guesses and incomplete branches cannot serve as exits.
// Evaluate coverage on each successor separately. A wave landing in one
// branch must not hide a shorter, unfinished cutoff in a different branch.
__device__ bool reached_safely(const Plan& p) {
    return p.arrival>0 && unhurt(p) && !p.sampled_events && !p.reply_partial &&
        !(p.model_unknown&~(p.boundary?65:64)) && protected_cost(p)<HIT_UNIT &&
        p.covered>=p.arrival/TURN_COST &&
        (p.complete || p.covered>=(p.boundary ? p.turns:p.horizon));
}
__device__ bool safe_advance(const Plan& a,int depth) {
    return a.length && !a.uses && !a.potion && !a.before[0] && unhurt(a) &&
        a.arrival && makes_progress(a) && (a.split || a.covered>=a.arrival/TURN_COST) &&
        (covers(a,depth) || (a.checkpoint && !a.split && a.covered==a.turns &&
            known_group(a))) && protected_cost(a)<HIT_UNIT &&
        (!a.boundary || a.complete || a.covered>=a.turns || a.split);
}
__device__ bool advance_better(const Plan& a,const Plan& b,int depth) {
    if (!safe_advance(a,depth)) return false;
    if (!b.length) return true;
    if (clean_win(a) || clean_win(b) || clean_wave(a) || clean_wave(b))
        return compare_plan(a,b)>0;
    if (protected_shields(a)!=protected_shields(b)) return protected_shields(a)<protected_shields(b);
    if (a.first_shield_breaks!=b.first_shield_breaks) return a.first_shield_breaks<b.first_shield_breaks;
    // A fast kill may trigger a spawn while a full-board blast is armed.
    if (armed_boundary(a)!=armed_boundary(b)) return !armed_boundary(a);
    if (progress_rank(a)!=progress_rank(b)) return progress_rank(a)<progress_rank(b);
    if (kill_rank(a)!=kill_rank(b)) return kill_rank(a)<kill_rank(b);
    if (a.checkpoint!=b.checkpoint) return !a.checkpoint;
    return compare_plan(a,b)>0;
}
__device__ bool can_advance(const Plan& a,const Plan& ref,int depth) {
    if (!safe_advance(a,depth) || clean_win(ref) || (finish_backed(ref) && !clean_win(a))) return false;
    if (!ref.length) return true;
    if (clean_wave(a)) return compare_plan(a,ref)>0;
    if (!unhurt(ref) || protected_cost(ref)>=HIT_UNIT) {
        // Do not erase established damage by stopping at an arbitrary
        // earlier observation. An actual kill opening a fresh wave is a
        // new decision only after the current turn has been resolved.
        return a.complete || a.covered>=lo(depth,ref.turns) ||
               (a.boundary && a.first_kill && !a.split && a.covered==a.turns);
    }
    if (protected_shields(a)>protected_shields(ref) ||
        a.first_shield_breaks>ref.first_shield_breaks || compare_chance(a,ref)<0) return false;
    return !safe_advance(ref,depth) || advance_better(a,ref,depth);
}
__device__ bool relief_candidate(const Plan& a,int depth) {
    return a.length && a.uses>0 && a.alive && a.potion!=DICE &&
           covers(a,depth) && protected_cost(a)<FATAL_UNIT;
}
// A later reveal cannot erase an already resolved paid turn. A free
// command alone never qualifies. Only certify a single held dose and
// a shared prefix before the split. All other cases retain the old gate.
__device__ bool always_paid(int kind) {
    return kind==WAIT || kind==LEFT || kind==RIGHT || kind==FIRE;
}
__device__ bool paid_before_draw(const Plan& a) {
    if (!a.split) return true;
    if (a.uses!=1 || a.split<2 || a.split>a.length || a.span<1 || a.span!=a.samples) return false;
    for (int k=0;k<a.split-1;++k) if (always_paid(a.actions[k].kind)) return true;
    return false;
}
__device__ bool safe_prefix(const Plan& a) {
    return a.length && a.potion>0 && a.potion<DICE && a.uses>0 && a.alive &&
           a.covered>=1 && !a.first_revived && paid_before_draw(a) && !a.reply_partial &&
           a.response<RAISE_UNIT && a.light_cost<RAISE_UNIT;
}
// Never erase an observed paid turn because a later draw was sampled.
// A group inherits only the shortest safe prefix of all its children.
__device__ bool local_escape(const Plan& a) {
    if (!a.length || a.uses || a.potion || a.first_pickups || a.checkpoint ||
        a.first_hits || a.first_lost || a.first_revived || a.first_shield_breaks ||
        a.reply_partial || a.response || a.light_cost || !a.safe_paid ||
        (a.split && (a.span<1 || a.span!=a.samples))) return false;
    // The escape must actually advance time. A free command by itself
    // cannot outrank facing a threat on the current turn.
    return a.actions[0].kind!=UNQUEUE;
}
__device__ bool better_escape(const Plan& a,const Plan& b) {
    if (!local_escape(a)) return false;
    if (!b.length) return true;
    // Preserve the witness needed by prefer_escape. A fast hit on a
    // shorter safe prefix already competes in the attack roles.
    if (a.alive!=b.alive) return a.alive;
    if (a.safe_paid!=b.safe_paid) return a.safe_paid>b.safe_paid;
    return compare_plan(a,b)>0;
}
__device__ bool immediate_counter(const Plan& a) {
    return a.intact>1 && progress_turn(a)==1 && (!a.split || a.split>1) &&
        (a.actions[0].kind==LEFT || a.actions[0].kind==RIGHT || a.actions[0].kind==FIRE);
}
// With s=safe_paid and c=covered, s>=min(c,ref.covered) iff
// s>=ref.covered OR s>=c. Keep one winner for each disjunct.
// For the one-turn exception only a progressing response can qualify.
__device__ bool safe_to_cutoff(const Plan& a) {
    return a.alive && (a.safe_paid>=2 ? a.safe_paid==a.covered : immediate_counter(a));
}
__device__ bool prefer_escape(const Output& o,const Plan& a) {
    const Plan& b=o.baseline;
    if (o.selection.stop || !a.length || !b.length || b.complete || b.uses || b.potion ||
        b.checkpoint || (o.repeated && (b.alive || b.turns>1))) return false;
    // The first omitted event is not an injury. Compare a fixed control
    // with the selected response over their shared observable interval.
    // Doing this inside a pairwise sort would break transitivity.
    if (!b.alive) return b.turns>0 && a.safe_paid>=b.turns;
    if (!a.alive || covers(b,o.compared_depth)) return false;
    int common=lo(a.covered,b.covered);
    if (b.lost && b.intact<common && a.safe_paid>=common && common>=2) return true;
    // A short confirmed first response can still take priority when the
    // observed threat is immediate and even the reference is unresolved.
    if (!b.first_hits && !b.first_lost && !b.first_revived) return false;
    if (a.safe_paid>=2) return true;
    return b.first_lost && b.covered==1 && immediate_counter(a);
}
__device__ bool escape_needed(const Output& o) {
    const Plan& b=o.baseline;
    return !o.repeated && !o.selection.stop && !o.selection.immediate &&
        b.length && b.alive && !b.uses && !b.potion && !b.checkpoint && !b.complete &&
        b.first_lost && !b.reply_partial && !b.response && !b.light_cost &&
        b.covered>0 && !covers(b,o.compared_depth);
}
__device__ const Plan* direct_escape(const Output& o) {
    if (prefer_escape(o,o.evade)) return &o.evade;
    return prefer_escape(o,o.covered_escape) ? &o.covered_escape : nullptr;
}
__device__ bool escape_verified(const Output& o) {
    const Selection& s=o.selection;
    if (!o.escape_prefix.length || !escape_needed(o)) return false;
    if (s.escape_turns==2) return s.escape_branches>0 && o.escape_prefix.length==1;
    return s.escape_branches>1 && s.escape_turns>o.baseline.covered;
}
__device__ bool boss_segment(const Plan& p) {
    return p.length && p.boss_damage>0 && p.boss_at>TURN_COST &&
        p.boss_at%TURN_COST && p.boss_reply>p.boss_at%TURN_COST && p.boss_reply<=p.length &&
        p.safe_paid>=p.boss_at/TURN_COST+1 && p.safe_paid<=p.turns && !p.uses && !p.potion &&
        !p.first_pickups && !p.first_hits && !p.first_lost && !p.first_revived && !p.first_shield_breaks &&
        !p.reply_partial && !p.response && !p.light_cost && !p.boundary &&
        (!p.split || (p.span>0 && p.samples==p.span && p.boss_at%TURN_COST<=p.split));
}
__device__ bool boss_window(const Plan& p) { return p.alive && boss_segment(p); }
__device__ bool uncertain_tail(const Plan& p) {
    return p.length && !p.alive && p.turns>p.covered && (p.model_unknown&(2|256));
}
__device__ bool pressure_candidate(const Plan& p) {
    return uncertain_tail(p) && boss_segment(p) && p.turns>p.safe_paid &&
        (!p.split || p.boss_reply<p.split) && p.actions[0].kind!=UNQUEUE;
}
__device__ bool rank_pressure(const Plan& a,const Plan& b) {
    if (!b.length) return true;
    // Damage per paid turn including one safe reply. Use integer arithmetic
    // so a GPU scheduling tie cannot change the order.
    long long x=(long long)a.boss_damage*(b.boss_at/TURN_COST+1);
    long long y=(long long)b.boss_damage*(a.boss_at/TURN_COST+1);
    if (x!=y) return x>y;
    if (a.boss_at!=b.boss_at) return a.boss_at<b.boss_at;
    if (a.safe_paid!=b.safe_paid) return a.safe_paid>b.safe_paid;
    return compare_plan(a,b)>0;
}
__device__ bool pressure_better(const Plan& a,const Plan& b) {
    // A losing rollout can nominate an attack for replay. A live result
    // always beats a nomination, and only a live result can be published.
    if (!b.length) return true;
    if (a.alive!=b.alive) return a.alive;
    if (a.checkpoint!=b.checkpoint) return !a.checkpoint;
    return rank_pressure(a,b);
}
__device__ bool prefer_pressure(const Output& o) {
    const Plan& a=o.pressure;
    const Plan& b=o.baseline;
    if ((o.selection.stop && o.selection.stop!=READY_BOSS) ||
        !boss_window(a) || !b.length || o.repeated || clean_win(b) ||
        o.selection.bound || o.selection.immediate) return false;
    if (a.checkpoint && (!uncertain_tail(b) || can_advance(o.advance,b,o.compared_depth)))
        return false;
    // A proven finish survives the same comparison at every depth.
    // Chip damage alone cannot replace it, even after turn three.
    if (finish_backed(b) || clean_wave(b) || clean_wave(o.advance)) return false;
    if (can_advance(o.advance,b,o.compared_depth) && checked_reply(o.advance) && !checked_reply(a) &&
        a.safe_paid<lo(o.advance.covered,o.compared_depth)) return false;
    if (covers(b,o.compared_depth) && checked_reply(b) &&
        (!checked_reply(a) || a.safe_paid<lo(b.covered,o.compared_depth))) return false;
    // Choose this goal only when it improves actual pressure or avoids
    // a bad reply. Do not chase an unverified improvement after a reveal.
    return !boss_window(b) || pressure_better(a,b) || a.root==b.root;
}
// A dose must beat the no-item alternatives at the same impending hit.
// Keep this comparison local. No later summon or sampled tail is evidence
// for a win, nor can it erase earlier fully evaluated transitions.
__device__ int protection_until(const Plan& p) {
    // A broken shield costs a resource, not HP. Its safe health prefix
    // ends with the first injury or first unobserved turn, whichever is earlier.
    return p.first_shield_breaks ? lo(p.intact,p.covered) : p.safe_paid;
}
__device__ bool protected_segment(const Plan& p) {
    if (!p.length || !p.alive || p.uses!=1 || p.potion==DICE || p.collected || p.before[0] ||
        p.first_pickups || p.dose_at<1 || p.dose_at>2 ||
        p.reply_partial || p.response || p.light_cost || p.revived || p.first_hits ||
        p.first_lost || p.first_revived ||
        (p.split && (p.span<1 || p.span!=p.samples))) return false;
    if (p.dose_at>protection_until(p)) return false;
    if (p.first_shield_breaks)
        return p.potion && p.first_shield_breaks==1 && p.dose_at==1 &&
               p.first_paid && p.split!=1 && !(p.model_unknown&8);
    if (p.potion) return p.dose_at==1;
    // A delayed dose must be held and common to all branches.
    int end=p.split ? p.split:p.length;
    for (int k=1;k<end;++k) if (p.before[k]) return p.before[k]<DICE;
    return false;
}
__device__ bool window_relief(const Output& o,const Plan& a) {
    const Plan& b=o.baseline;
    int due=b.intact+1;
    if (!b.length || b.complete || b.uses || !b.lost || b.reply_partial ||
        b.response || b.light_cost ||
        due>2 || due>b.covered || o.selection.zero_intact>=due ||
        !protected_segment(a) || a.dose_at>due) return false;
    // Every no-item opening loses HP. Compare through the hit and
    // one reply, limited to what was actually observed on the control.
    if (o.selection.forced_hit && b.first_lost && due==1)
        return protection_until(a)>=lo(2,b.covered);
    if (!b.alive || covers(b,o.compared_depth)) return false;
    if (a.first_shield_breaks)
        return a.potion==SHIELD && a.intact>=a.covered && a.covered>=b.covered &&
               b.first_paid && b.first_lost>0 && !b.first_shield_breaks &&
               b.split!=1 && !(b.model_unknown&8) && (!b.split || (b.span>0 && b.samples==b.span)) &&
               same_move(a.actions[0],b.actions[0]);
    // The protection must last through the entire known common comparison,
    // including a reply after the hit. Never mask a known later injury.
    return a.safe_paid>=hi(due+1,b.covered) && a.safe_paid<=a.turns;
}
// The scalar path and the parallel batch select from the same sets.
// Each role has its own total preorder. On a tie the earlier row survives.
enum PlanRole {
    WIN_ROLE, CONTROL_ROLE, ADVANCE_ROLE, ESCAPE_ROLE, PRESSURE_ROLE, LOCAL_ROLE,
    COVERED_ESCAPE_ROLE, DOSE_ROLE, SECOND_DOSE_ROLE, WINDOW_ROLE, ROLE_COUNT=WINDOW_ROLE+MAIN_LIMIT+1
};
static_assert(ROLE_COUNT<32,"one bit per plan role");
__device__ int prefix_intact(const Plan& p) {
    return !p.uses ? p.intact : p.dose_at ? lo(p.dose_at-1,p.intact):0;
}
__device__ unsigned window_role(const Plan& p) {
    return protected_segment(p) ? 1u<<(DOSE_ROLE+p.dose_at-1):0u;
}
__device__ unsigned plan_roles(const Output& o,const Plan& p) {
    if (!p.length || p.checkpoint) return 0;
    unsigned roles=window_role(p);
    if (clean_win(p)) roles|=1u<<WIN_ROLE;
    if (p.horizon>o.compared_depth && p.turns>o.compared_depth && !p.complete) return roles;
    if (!p.uses) {
        if (control_candidate(p,o.compared_depth)) roles|=1u<<CONTROL_ROLE;
        if (safe_advance(p,o.compared_depth)) roles|=1u<<ADVANCE_ROLE;
        if (local_escape(p)) {
            roles|=1u<<ESCAPE_ROLE;
            if (safe_to_cutoff(p)) roles|=1u<<COVERED_ESCAPE_ROLE;
        }
        if (boss_window(p) || pressure_candidate(p)) roles|=1u<<PRESSURE_ROLE;
    } else if (relief_candidate(p,o.compared_depth)) {
        int end=p.complete ? MAIN_LIMIT : lo(MAIN_LIMIT,p.covered);
        roles|=1u<<(WINDOW_ROLE+end);
    } else if (o.selection.immediate && safe_prefix(p)) roles|=1u<<LOCAL_ROLE;
    return roles;
}
__device__ bool wins_role(const Output& o,int role,const Plan& p,const Plan& old) {
    if (!old.length) return true;
    if (role==WIN_ROLE) return compare_cost(p,old)>0;
    if (role==CONTROL_ROLE) return control_better(p,old,o.compared_depth);
    if (role==ADVANCE_ROLE) return advance_better(p,old,o.compared_depth);
    if (role==ESCAPE_ROLE || role==COVERED_ESCAPE_ROLE) return better_escape(p,old);
    if (role==PRESSURE_ROLE) return pressure_better(p,old);
    if ((role==DOSE_ROLE || role==SECOND_DOSE_ROLE) && protection_until(p)!=protection_until(old))
        return protection_until(p)>protection_until(old);
    return compare_plan(p,old)>0;
}
__device__ Plan& role_plan(Output& o,int role) {
    if (role==WIN_ROLE) return o.certified;
    if (role==CONTROL_ROLE) return o.baseline;
    if (role==ADVANCE_ROLE) return o.advance;
    if (role==ESCAPE_ROLE) return o.evade;
    if (role==COVERED_ESCAPE_ROLE) return o.covered_escape;
    if (role==PRESSURE_ROLE) return o.pressure;
    if (role==LOCAL_ROLE) return o.local;
    if (role<WINDOW_ROLE) return o.protection[role-DOSE_ROLE];
    return o.by_window[role-WINDOW_ROLE];
}
__device__ void put_role(Output& o,int role,const Plan& p) {
    Plan& old=role_plan(o,role);
    if (wins_role(o,role,p,old)) old=p;
}
__device__ void offer_window(Output& o,const Plan& p) {
    o.selection.zero_intact=hi(o.selection.zero_intact,prefix_intact(p));
    if (protected_segment(p)) put_role(o,DOSE_ROLE+p.dose_at-1,p);
}
__device__ void offer(Output& o,const Plan& p) {
    if (!p.length || p.checkpoint) return;
    o.selection.zero_intact=hi(o.selection.zero_intact,prefix_intact(p));
    for (unsigned roles=plan_roles(o,p);roles;roles&=roles-1)
        put_role(o,__ffs(roles)-1,p);
}
enum { ESCAPE_WIDTH=12, ESCAPE_TAIL=3 };
__device__ bool lost_opening(const Plan& z) {
    return z.length && !z.alive && !z.uses && !z.potion && z.turns==1 && z.covered==1 &&
        (!z.split || (z.span>0 && z.samples==z.span)) && !z.model_unknown && !z.sampled_events &&
        !z.reply_partial && !z.response && !z.light_cost && !z.revived;
}
__device__ bool certain_lethal(const Output& o) {
    return o.selection.immediate && lost_opening(o.baseline) &&
        (!o.baseline.split || o.selection.lethal_checks>0);
}
__device__ bool emergency_verified(const Output& o,const Plan& r) {
    if (!o.local.length || !o.local.checkpoint || o.local.root!=r.root || o.local.potion!=r.potion ||
        !same_move(o.local.actions[0],r.actions[0])) return false;
    int n=r.split ? r.span:1;
    return r.length==1 && r.checkpoint && r.turns==1 && r.covered==1 && r.alive &&
        r.potion>NONE && r.potion<DICE && r.uses==1 && !r.revived && !r.first_revived && !r.collected &&
        !r.before[0] && !r.complete && !r.boundary && !r.model_unknown && !r.sampled_events &&
        !r.reply_partial && !r.response && !r.light_cost && n>0 && n<=ESCAPE_WIDTH &&
        (!r.split || (r.split==1 && r.samples==n)) &&
        o.selection.rescue_outcomes>=n && o.selection.rescue_outcomes<=n*ESCAPE_WIDTH &&
        o.selection.rescue_checks+o.selection.lethal_checks<=o.review &&
        o.selection.rescue_checks>=o.selection.rescue_outcomes+n+2 && certain_lethal(o);
}
// Compare actual outcomes, not the number of turns spent waiting for them.
// A kill with survivors is comparable only at the same natural wave.
__device__ bool comparable_relief(const Output& o,const Plan& a) {
    const Plan& b=o.baseline;
    if (!b.length || !covers(b,o.compared_depth)) return false;
    if (a.complete) return true;
    if (finish_backed(b)) return false;
    if (a.covered>=lo(b.turns,o.compared_depth)) return true;
    return a.wave_ready && !a.urgent && !a.collected && protected_cost(a)<HIT_UNIT &&
        (a.clear || (a.first_kill && b.wave_ready && o.selection.forced_hit && !o.selection.zero_intact));
}
__device__ int permission(const Output& o,const Plan& a) {
    const Plan& b=o.baseline;
    if (clean_win(b)) return SAVE_ITEM;
    if (a.checkpoint) return emergency_verified(o,a) ? LOCAL_SURVIVAL:SAVE_ITEM;
    bool full=relief_candidate(a,o.compared_depth);
    if (full && comparable_relief(o,a)) {
        int x=protected_cost(a), y=protected_cost(b);
        if (y>=FATAL_UNIT) return PREVENT_DEATH;
        if (y>=RAISE_UNIT && x<RAISE_UNIT) return PREVENT_REVIVAL;
        if (y>=HIT_UNIT && x<HIT_UNIT) return PREVENT_DAMAGE;
        // A later hit in a finished fight does not undo saving HP now.
        if (a.complete && b.complete && o.selection.forced_hit && !o.selection.zero_intact &&
            b.first_lost && !first_injury(a) && a.uses==1 && a.potion && !a.collected &&
            x<RAISE_UNIT && x/HEALTH_UNIT<y/HEALTH_UNIT) return PREVENT_DAMAGE;
    }
    if (window_relief(o,a)) return PROTECT_WINDOW;
    if (!o.selection.immediate) return SAVE_ITEM;
    if (!full) return safe_prefix(a) && (!b.length || !b.alive || !covers(b,o.compared_depth))
        ? LOCAL_SURVIVAL : SAVE_ITEM;
    return (!b.length || !covers(b,o.compared_depth)) && !a.first_revived && !a.revived &&
           (a.turns || a.complete) ? LOCAL_SURVIVAL : SAVE_ITEM;
}
__device__ bool prefer_relief(const Plan& a,int reason,const Plan& b,int prior) {
    if (!prior) return true;
    // A fully comparable save outranks a local block. Among local blocks
    // meeting the same deadline defer the dose when possible.
    if ((reason==PROTECT_WINDOW)!=(prior==PROTECT_WINDOW)) return prior==PROTECT_WINDOW;
    if (reason==PROTECT_WINDOW && a.dose_at!=b.dose_at) return a.dose_at>b.dose_at;
    return compare_plan(a,b)>0;
}
__device__ void select_policy(Output& o) {
    if (o.selection.stop==FOLLOW_BOSS) {
        o.selection.advancing=3;
        o.best=o.pressure;
        return;
    }
    if (o.certified.length && !o.certified.uses) o.baseline=o.certified;
    int reason=SAVE_ITEM;
    o.relief.length=0;
    // Pick the executable no-item alternative before authorizing a local
    // rescue. The long control only supplies evidence about the risk.
    const Plan* escape=direct_escape(o);
    int free_choice=prefer_pressure(o) ? 3 :
        can_advance(o.advance,o.baseline,o.compared_depth) ? 1 :
        escape ? 2 : escape_verified(o) ? 4 : 0;
    if (!free_choice && !clean_win(o.baseline)) {
        for (int i=0;i<=MAIN_LIMIT+2;++i) {
            const Plan& a=i<=MAIN_LIMIT ? o.by_window[i] : o.protection[i-MAIN_LIMIT-1];
            if (!a.length) continue;
            int accepted=permission(o,a);
            if (accepted && prefer_relief(a,accepted,o.relief,reason)) {
                reason=accepted; o.relief=a;
            }
        }
        if (!reason && o.local.length && permission(o,o.local)==LOCAL_SURVIVAL) {
            o.relief=o.local; reason=LOCAL_SURVIVAL;
        }
    }
    o.selection.reason=reason;
    o.selection.emergency=reason==LOCAL_SURVIVAL;
    o.selection.advancing=free_choice;
    if (reason || free_choice) {
        o.runner=o.baseline;
        o.best=reason ? o.relief : free_choice==3 ? o.pressure :
               free_choice==1 ? o.advance : free_choice==2 ? *escape : o.escape_prefix;
    } else if (o.baseline.length) {
        if (o.best.length && (o.best.uses || o.best.root!=o.baseline.root)) o.runner=o.best;
        o.best=o.baseline;
    } else {
        o.best={};
    }
}
// Reject a postponement only for an unresolved plan of comparable safety.
// A proven finish, a real saving or a safer reply can always supersede it.
__device__ bool defers_progress(const Plan& a,const Plan& b,int due,int first=-1) {
    if (!due || !b.alive || !b.length || a.complete || a.clear || a.potion==DICE ||
        b.potion==DICE || b.reply_partial) return false;
    int when=first>=0 ? hi(1,first) : progress_turn(a);
    if (when<=due || when<=progress_turn(b)) return false;
    if (a.revived<b.revived || a.hits<b.hits || a.lost<b.lost ||
        a.shield_breaks<b.shield_breaks || a.uses<b.uses ||
        a.first_revived<b.first_revived || a.first_hits<b.first_hits ||
        a.first_lost<b.first_lost || a.first_shield_breaks<b.first_shield_breaks ||
        protected_cost(a)<protected_cost(b) || compare_chance(a,b)>0) return false;
    return true;
}
__device__ int progress_window(const HybridReport& h) {
    return (h.idle>=2 || h.stalled_guard || (h.remaining>0 && h.remaining<DEPTH-h.idle))
        ? hi(1,h.remaining) : 0;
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
__device__ __noinline__ void prefer_plain_turn(const Input& p, const Openings* pools, Plan& plan) {
    if (!plan.length || plan.secondary_at==1 || plan.before[0] || plan.uses) return;
    if (plan.arrival && plan.arrival%TURN_COST==1) return;
    MoveCode shot = plan.actions[0];
    if (shot.kind != FIRE || shot.a < 0 || shot.b >= 0 || shot.c >= 0) return;
    const Board& initial = p.board;
    // Never insert a wait to replace a single submission.
    if (p.free_flip || plan.split || plan.policy_commands) return;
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
    Board turned = fired;
    Events attack = {}, turn = {};
    step(p, fired, shot, attack);
    step(p, turned, flip, turn);
    // Require matching effects across all outcomes before preserving a cooldown.
    if (fired.invalid || turned.invalid || fired.chance_count || turned.chance_count ||
        !same_turn_data(attack, turn) || fired.tiles[shot.a].charge > turned.tiles[shot.a].charge) return;
    fired.tiles[shot.a].charge = turned.tiles[shot.a].charge;
    if (!same_turn_data(fired, turned)) return;
    plan.policy_equips -= move_equips(initial,shot);
    plan.actions[0] = flip;
    plan.root = plan.potion * MAX_FIRST + root;
}

__device__ bool ao_incomplete(const Input& p,const Board& b,bool paid);
__device__ bool ao_pending_draw(const Input& p,const Board& b,bool paid);
__device__ bool unobserved_turn(const Board& b) {
    return b.chance_count || b.sampled || b.latent || b.uncertain_loot || b.lights_guessed ||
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
    legal(board,best,!p.free_flip,false);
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
            legal(turned,next,false,false);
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
    use.lost = use.first_lost = result->dice_worst % REVIVAL_RISK / INJURY_RISK;
    use.hits = use.first_hits = result->dice_worst % INJURY_RISK;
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
    if (move.kind>=0) step(*input, board, move, outcome);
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
        if(!b.invalid && !finished(b)) step(*p,b,moves[j],e);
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
enum { PRIMARY = 0, REVIEW = 1, EXTEND = 2 };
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
    Plan previous, alternatives[3], control;
    int n_alternatives, control_reason, pressure;
};
struct Lane {
    Board board;
    Plan plan;
    unsigned rng;
    int wanted, search_id, protected_path, greedy, forced, trials, stage, seek, item_mode, seed_index;
};
struct Partner { int parent, outcome; };
enum { BASE_WIDTH=2048, RESCUE_EDGES=49152,
       TRIPLES=DICE*DICE*DICE, BIG_SETS=64, OPEN_SETS=TRIPLES+BIG_SETS*6 };
static_assert(ROOTS<=2*ROUTES, "shared work storage");
static_assert(ROUTES>=2*BASE_WIDTH, "separate local survivors from ordinary rescues");
struct RiskEdge { int parent, extra; MoveCode move; };
// risk_merge enumerates legal replies once to compute the offsets. Keep
// a bounded prefix of that exact list for the next layer. A later ordinal
// is regenerated in the same order, never dropped or approximated.
enum { CACHED_REPLIES=64 };
struct ReplyCache {
    unsigned short moves[CACHED_REPLIES];
    int doses[CACHED_REPLIES];
};
struct RiskWork {
    ReplyCache replies[BASE_WIDTH];
    Plan base;
    unsigned long long picks[BASE_WIDTH];
    int ends[BASE_WIDTH], counts[BASE_WIDTH];
    RiskEdge edge[RESCUE_EDGES];
    int total, n, width, target;
    int heads[BASE_WIDTH*2], link[BASE_WIDTH];
    int eligible, rejected, cut, undecided, chance, policy, high_time, low_time, materialized;
    int roots, paired, opening_ends[OPEN_SETS], opening_masks[OPEN_SETS];
    int slot_ref[RESCUE_EDGES], holes[BASE_WIDTH], gaps;
};
struct DrawAudit { int draws, worst, trials, partial; };
// Restrict the check to observations that disambiguate the opening.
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
// A discarded selector still cost a simulation. Debit all trials, including
// a failed probe, before trying the next action in the shared budget.
__device__ AoExpansion reviewed_move(const Input& p,const Board& b,MoveCode m,
                                     AoOutcome* out,int& used,int cap) {
    AoExpansion x=ao_expand(p,b,m,out,lo(ESCAPE_WIDTH,cap-used));
    used+=x.trials;
    return x;
}
// Independent scratch per observed intent. The ordinary search retains its
// own plans and budget if even one reply is missing or truncated.
struct EscapeAudit {
    AoOutcome split[ESCAPE_WIDTH], next[ESCAPE_WIDTH][ESCAPE_WIDTH];
    int branches, steps, allowance, prefix_cost, used[ESCAPE_WIDTH], safe[ESCAPE_WIDTH];
    Plan prefix;
};
struct Work {
    DrawAudit audits[ROOTS];
    EscapeAudit escape;
    // Share the first paid command's audit across equivalent free prefixes.
    DrawAudit after_flip[POTION_ARMS][SAVED_SECONDS];
    int paid_count[POTION_ARMS];
    Lane lanes[2][ROUTES];
    Plan rows[ROUTES]; // Store parents before reserved siblings.
    int jobs[ROOTS], rank[ROOTS], root_winner[ROOTS], probes[ROOTS];
    int base[ROUTES], coin[ROUTES], seek[ROUTES], item_mode[ROUTES];
    unsigned policy[ROUTES];
    Partner siblings[ROUTES];
    int focus[FINALISTS], ext_winner[FINALISTS], extension_pool[FINALISTS][128], n_prefix[FINALISTS];
    int n, base_cap, root_cursor, seed_pairs, pairs, firsts, combos, phase, limit, sato_draw;
    int extra, focus_n, depth, goal, more, repeat, dice_budget, prior_root;
    int best, runner, roots[ROOTS];
    // A batch owns [0,n) plus disjoint sibling ranges. Admission is
    // ordered, but the large Plan copies and comparisons need not be.
    int reduced[ROUTES], source[ROUTES], position[ROUTES], link[ROUTES], head[ROOTS];
    int full_slot[ROUTES], pair_slot[ROUTES];
    int batch, previous_count, grouped, scratch[ROUND_HASH];
    int potential, allow_items, copy_span, pass, safe_opening, root_start;
    // A cheaper rescue and a zero-use control can end in the same worker.
    Plan zero_rows[BASE_WIDTH], advance_rows[BASE_WIDTH];
    Plan prior, seeds[3], control;
    int seed_count, matched, following, control_reason, rescue_span;
    RiskWork rescue;
    int stalled, due, window;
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
    if (finished(b) || b.invalid || b.unknown || b.chance_count || b.uncertain_loot) return false;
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
// A committed item is gone from the new snapshot. Only recheck a
// common, item-free prefix after that exact transition. Nothing beyond a
// reveal, pickup or known injury can be inherited from the earlier policy.
__device__ bool after_dose(const Plan& p) {
    if (!p.length || !p.alive || !p.potion || p.potion>=DICE || p.uses!=1 ||
        p.first_pickups || p.collected || p.secondary || p.before[0] ||
        p.reply_partial || p.response || p.light_cost || !p.safe_paid ||
        (p.split && (p.split<2 || p.span<1 || p.span!=p.samples))) return false;
    for (int k=1;k<p.length;++k) if (p.before[k]) return false;
    return true;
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
    w.control.length=0;
    w.seed_count=w.matched=w.following=w.rescue_span=0;
    w.repeat = q.force_progress;
    w.stalled=w.window=0; w.due=q.depth;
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
        // Retain a low-water mark. A regenerating shield or healed enemy
        // cannot keep resetting the clock to the same amount of progress.
        h.hp=hp; h.shield=shield;
        h.deadline=0;
        if (rewind) h.previous.length=0;
    } else if (q.seq>h.last_seq) {
        // The preceding search can end in any publisher. Learn its final
        // choice here, after validating the actual transition. Free commands
        // do not spend a turn. A reveal invalidates the old commitment.
        int eta=progress_turn(h.previous);
        if (!w.matched || q.turn>h.turn+1) h.deadline=0;
        else if (!h.previous.complete && eta<=DEPTH &&
                 (!h.previous.boundary || safe_advance(h.previous,q.depth))) {
            int promised=h.turn+eta;
            h.deadline=h.deadline ? lo(h.deadline,promised) : promised;
        }
    }
    if (!h.size || h.last_seq!=q.seq) {
        if (h.size && q.turn>h.turn) h.stalled+=q.turn-h.turn;
        // Normalize equivalent blocked states for cycle detection.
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
    int left=hi(1,DEPTH-h.stalled);
    if (h.deadline>0) left=lo(left,hi(1,h.deadline-q.turn));
    if (w.repeat || h.stalled>=2 || h.deadline>0) w.window=left;
    w.due=lo(q.depth,left);
    const Plan& old=h.previous;
    if (!w.prior.length && w.matched) {
        int played=-1;
        if (old.potion) {
            int remaining = (q.held_count >> ((old.potion-1)*4)) & 15;
            if (q.turn==h.turn && remaining+1==h.potion_count) played=0;
        } else {
            int action=old.actions[0].kind;
            bool turned=action==FLIP && (q.prev_action==FACE_LEFT || q.prev_action==FACE_RIGHT || q.prev_action==FLIP);
            // The action field retains the previous paid command after a free turn.
            bool free_flip=action==FLIP && q.data.free_flip && q.turn==h.turn &&
                           (b.free_flip_used || q.data.free_flip==2) && b.units[0].facing!=h.facing;
            bool loaded=q.turn==h.turn && free_load(b,old.actions[0]) && queued(b,old.actions[0].a);
            bool removed=q.turn==h.turn && action==UNQUEUE && !queued(b,old.actions[0].a);
            if (((q.prev_action==action || turned) && q.turn==h.turn+1) || free_flip || loaded || removed) played=1;
        }
        // Discard suffix hints past the observed draw.
        if (played>=0 && old.length>played && (!old.split || played<old.split)) {
            suffix_seed(old,played,w.prior);
            // A matched first step is permission to re-simulate, never to
            // submit an old move. Only a deterministic, unspent suffix is a
            // fallback. After a reveal, the new outcome group must be solved.
            int elapsed=q.turn-h.turn;
            // A draw *after* the target cannot invalidate what comes before
            // it. Preserve only the fully checked common prefix. Never
            // borrow anything past the first chance command from a sibling.
            int goal=old.arrival%TURN_COST;
            if (played==1 && (!old.split || goal<old.split) && !old.uses && goal>1 &&
                elapsed>=0 && elapsed<=1 && old.arrival/TURN_COST>=elapsed &&
                safe_advance(old,lo(q.depth,old.horizon))) {
                w.prior.arrival=old.arrival-elapsed*TURN_COST-1;
                if (old.split) --w.prior.length;
                w.prior.checkpoint=old.checkpoint || old.split;
                w.prior.horizon=lo(MAIN_LIMIT,hi(q.depth,old.horizon-elapsed));
            }
            // Only the exact observed item transition can carry a rescue.
            // Retain the paid command, never the reply after the reveal.
            if (q.follow && !played && old.checkpoint && old.uses==1 && old.length==1) {
                w.rescue_span=old.split ? old.span:1;
                w.prior.first_lost=old.first_lost;
            }
            if (q.follow && !played && after_dose(old) && !clean_win(old)) {
                if (old.split) --w.prior.length;
                // This is a replay limit, never a promise of progress.
                // Require the new simulation itself to attain a real goal.
                w.prior.safe_paid=old.safe_paid;
                w.prior.horizon=q.depth;
                w.prior.checkpoint=1;
            }
            // Only the commands through the paid defensive reply matter.
            // When the strike itself reveals an intent, its continuation
            // is merely a proposal. Re-evaluate every outcome before use.
            if (q.follow && played==1 && h.pressure && boss_window(old) &&
                old.boss_at%TURN_COST>1 && elapsed>=0 && elapsed<=1 &&
                old.boss_at/TURN_COST>elapsed) {
                w.prior.length=old.boss_reply-1;
                for (int k=0;k<w.prior.length;++k) {
                    w.prior.actions[k]=old.actions[k+1];
                    w.prior.before[k]=old.before[k+1];
                }
                if (old.split && old.split<=old.boss_reply) {
                    w.prior.split=old.split-1;
                    w.prior.span=old.span;
                }
                w.prior.boss_damage=old.boss_damage;
                w.prior.boss_at=w.prior.arrival=old.boss_at-elapsed*TURN_COST-1;
                w.prior.checkpoint=1; w.prior.horizon=q.depth;
            }
            if (q.follow && old.complete && !old.split && clean_win(old) &&
                checked_reply(old) && !old.first_pickups && !old.model_unknown) {
                // After a confirmed, predicted dose the remaining commands
                // are once again a zero-use finish. Never inherit a second dose.
                if ((played==1 && !old.uses && !old.potion) ||
                    (!played && old.potion && old.uses==1 && !old.collected))
                    w.prior.complete=1;
                if (played==1 && old.uses==1 && !old.potion && h.control.length>1 &&
                    !h.control.uses && same_prefix(h.control,old,1)) {
                    w.control={};
                    suffix_seed(h.control,1,w.control);
                    w.control_reason=h.control_reason;
                }
            }
            for (int j=0;j<h.n_alternatives;++j) {
                const Plan& v=h.alternatives[j];
                if (v.length>played && (!v.split || played<v.split))
                    suffix_seed(v,played,w.seeds[w.seed_count++]);
            }
        }
    }
    h.last_seq=q.seq; h.turn=q.turn; h.room=q.room;
    h.facing=b.units[0].facing;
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
// When storage fills, require the remaining deterministic steps to reach victory.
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
// Guard against repeated free turns within the same paid turn.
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
    CommittedTurn current={p,b,UNKNOWN_RISK,&trials,0,0,0,false,false};
    legal(b,current,false,false);
    if (!current.risk || current.risk==UNKNOWN_RISK) return false;
    CommittedTurn flipped={p,after,current.risk,&trials,ev.lost,ev.revived,ev.hits,false,false};
    legal(after,flipped,false,false);
    return flipped.risk<current.risk;
}
extern "C" __global__ void v8_begin(const Request* req, Openings* pools, Work* w, Output* out, Journal* history) {
    int arm=threadIdx.x;
    if (!out->budget) {
        if (!arm) { journal_begin(*req,*history,*w); w->pass=w->safe_opening=0; }
    } else if (!arm || !w->allow_items) return;
    if (arm>=POTION_ARMS) return;
    Openings& pool=pools[arm]; pool.count=pool.pairs=0;
    const Input& p=req->data;
    if ((arm && !out->budget) || !can_change_board(p,arm)) return;
    Board board=p.board;
    potion(p,board,arm);
    RawMoves visitor={pool};
    legal(board,visitor,can_open_flip(p,board));
}
extern "C" __global__ void v8_openings(const Request* req, Openings* pools, Work* work) {
    int id=blockIdx.x*blockDim.x+threadIdx.x;
    if (id>=ROOTS || work->following) return;
    int arm=id/MAX_FIRST, index=id%MAX_FIRST;
    if ((arm!=0)!=(work->pass==2) || (arm && !work->allow_items)) return;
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
        !b.chance_count && !b.sampled && !b.latent && !b.lights_guessed &&
        !b.uncertain_loot && !b.unknown;
    if (!acceptable(b,entry.first,event)) return;
    if (!arm && !pending) atomicMax(&work->safe_opening,opening_rank(b,event,entry.first));
    entry.seconds=0;
    if (p.board.lights>=0 || rei_escape(p)) work->audits[id]=hidden_draw(p,b);
    // Delay the second choice until random effects are visible.
    if (finished(b) || b.chance_count) return;
    CountMoves moves={p,b,0,0,&work->seconds[id],pending,FATAL_OPEN};
    legal(b,moves,!p.free_flip || entry.first.kind!=FLIP || kick_in_reach(p,b));
    if (pending) atomicMax(&work->safe_opening,moves.count ? moves.reply_rank:int(POSSIBLE_ESCAPE));
    entry.seconds=moves.count;
    work->probes[id]+=moves.trials;
    if (p.board.lights>=0 && p.free_flip && entry.first.kind==FLIP && b.free_flip_used) {
        // Reuse lane storage until v8_seed starts. Each root needs its own board.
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
    // Reuse the opening cache only with matching inventory and prefix.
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
    if (p.board.units[0].ice || p.board.units[0].stun || p.board.stock[DICE]<=0 ||
        !(p.board.potions & (1<<DICE)) || (dice_fixed(p.board) && !dice_frees_slot(p.board))) return 0;
    int count=1;
    for (int i=1;i<p.board.count;++i) count*=reroll_options(p.board,i).count;
    return count;
}
// The same hardware unit covers all positions, including stalled plans.
__device__ void allocate_search(Request& q,const Work& w,Output& o) {
    HybridReport& x=o.hybrid;
    x.requested=q.budget;
    x.idle=w.stalled;
    x.remaining=hi(0,DEPTH-w.stalled);
    if (w.window) x.remaining=lo(x.remaining,w.window);
    x.stalled_guard=w.repeat;
    q.budget=lo(q.budget,ROUTES);
    x.tier=1;
    x.nominal=q.depth;
}

// Reserve enough space for every reroll outcome or skip the group.
__device__ int reserve_dice(int faces,int unit) {
    return faces>0 && faces<=DICE_OUTCOME_LIMIT && faces<=unit/2 ? faces : 0;
}
// Tenths of one occupancy-sized unit. Allocate whole 64-thread blocks
// where possible. Small units still get one control and one rescue lane.
enum { PROBE_SHARE=3, INJURY_SHARE=5, OPENING_SHARE=8 };
__device__ int share(int total,int tenths) {
    int quantum=total>=10*64 ? 64 : 1;
    return hi(1,(int)(((long long)total*tenths+5*quantum)/(10*quantum))*quantum);
}
__device__ int opening_cap(int total) {
    return lo(total,hi(lo(2,total),share(total,OPENING_SHARE)));
}
__device__ void pack_arms(const Request& req,Openings* pools,Work* w,Output* o,bool items) {
    const Input& p=req.data;
    for (int arm=items?1:0;arm<(items?POTION_ARMS:1);++arm) {
        Openings& list=pools[arm];
        w->paid_count[arm]=-1;
        int seen=0;
        for (int k=0;k<list.count;++k) {
            int id=arm*MAX_FIRST+k;
            o->transitions+=w->probes[id];
            ++o->first_candidates;
            o->second_candidates+=w->probes[id]-1;
            Opening entry=list.items[k];
            if (entry.seconds<0) { ++o->discarded; continue; }
            list.items[seen]=entry;
            int root=arm*MAX_FIRST+seen++;
            w->roots[root]=id;
            if (p.board.lights>=0 || rei_escape(p)) {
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

    o->hybrid.warm=w->prior_root>=0;
    // Resolve alternatives only when all their arms have been materialized.
    if (items || !w->potential) {
        int kept=0;
        for (int j=0;j<w->seed_count;++j) {
            Plan& a=w->seeds[j];
            Openings& group=pools[a.potion];
            for (int k=0;k<group.count;++k) if (same_move(group.items[k].first,a.actions[0])) {
                a.root=a.potion*MAX_FIRST+k;
                if (kept!=j) w->seeds[kept]=a;
                ++kept; break;
            }
        }
        w->seed_count=kept;
    }
}
__device__ void prepare_primary(Work& w,Output& o,int cap) {
    w.base_cap=lo(ROUTES,hi(0,cap));
    w.n=w.extra=0;
    if (!w.base_cap || !w.firsts) return;
    int span=hi(1,w.copy_span);
    int reserve=w.combos ? lo(w.base_cap-1,hi(span-1,w.base_cap/4)) : 0;
    int n=span>1 ? w.base_cap/lo(16,span) : w.base_cap;
    w.n=lo(w.base_cap-reserve,hi(w.firsts,n));
    w.root_start=w.pass==1 ? lo(w.firsts,w.root_cursor) : 0;
    if (!w.pairs && !w.combos && !w.allow_items) w.n=lo(w.n,w.firsts-w.root_start);
    if (!w.pass && w.safe_opening==IMMEDIATE_WIN) w.n=lo(w.n,w.firsts);
    w.seed_pairs=lo(w.pairs,hi(0,w.n-w.firsts-(w.prior_root>=0)));
    w.root_cursor=lo(w.firsts,w.root_start+w.n);
    o.roots_truncated=w.firsts-w.root_cursor;
    o.primary+=w.n;
}
extern "C" __global__ void v8_pack(Request* req, Openings* pools, Work* w, Output* o) {
    if (threadIdx.x || blockIdx.x) return;
    const Input& p=req->data;
    w->batch=w->pass=w->allow_items=0;
    w->potential=!p.reserve_items && (p.board.bag_count || p.board.drop_count);
    w->phase=PRIMARY; w->depth=w->goal=req->depth; w->limit=req->budget;
    w->firsts=w->pairs=w->focus_n=w->more=w->root_cursor=0;
    w->best=w->runner=w->prior_root=-1;
    w->combos=p.chilling_combo || p.curse_combo;
    // Reserve room for ordered outcomes even without a combo.
    int copy_span=0;
    w->sato_draw=0;
    for(int i=1;i<p.board.count;++i) if(p.board.units[i].kind==SATO || p.board.units[i].kind==KABUKAI) {
        const Unit& u=p.board.units[i];
        int cards=__popc(sato_hand(p,p.board,u.kind==KABUKAI));
        copy_span=hi(copy_span,u.kind==SATO && (u.flags&CORRUPTED) ? cards*cards : cards);
        w->sato_draw|=(u.action==FIRE && holds(p,u,U_COPY_MIRROR));
        int last=u.kind==KABUKAI?u.copied:p.last_sato_tile;
        w->combos=(w->combos<=1 && last>=-1 && last<p.board.tiles_count) ? 3:2;
    }
    if(p.intent_pools) {
        // Mixed draws may have unequal weights.
        w->combos=w->combos?2:4;
        for(int i=0;i<p.pool_count;++i) if(p.intent_pools&(1<<i))
            copy_span=hi(copy_span,__popc((unsigned)p.pools[i].mask));
    }
    o->budget=req->budget; o->repeated=w->repeat; o->compared_depth=req->depth;
    allocate_search(*req,*w,*o);
    w->limit=o->budget=req->budget;
    w->copy_span=copy_span;
    w->grouped=req->adaptive && copy_span>1;
    w->dice_budget=0;
    o->hybrid.checked=w->matched;
    if (w->following) {
        // No new openings, dose trials, extensions or alternative lines.
        w->n=w->extra=w->potential=0;
        o->hybrid.warm=1;
        // The scheduled pair consists solely of replays. Retain a mixed
        // allocation for the one authorized comparison, never new rollouts.
        int scheduled=o->selection.stop==FOLLOW_DOSE;
        o->selection.mixed_target=scheduled;
        o->selection.review_target=req->budget-scheduled;
        return;
    }
    // A failed local replay cannot seed a blind continuation after a
    // draw. Its actual simulation cost stays in this request's budget.
    if ((w->prior.boss_damage || w->prior.safe_paid) && !req->hint.length) {
        w->prior={};
        o->selection.bound=0;
    }
    pack_arms(*req,pools,w,o,false);
    if (w->matched && !req->hint.length && w->prior.arrival>0) {
        o->selection.bound=w->prior.arrival;
        // Reserve a single review, even when all ordinary lanes are full.
        if (!o->selection.replay_status && w->prior_root>=0 && w->limit>1) --w->limit;
    }
    o->selection.immediate=w->firsts && w->safe_opening==FATAL_OPEN;
    o->selection.forced_hit=w->firsts && w->safe_opening==HURT_OPEN;
    const int cap=opening_cap(req->budget);
    o->selection.zero_target=w->potential?lo(cap,share(req->budget,PROBE_SHARE)):cap;
    o->selection.review_target=req->budget-cap;
    prepare_primary(*w,*o,o->selection.zero_target-o->attempts);
}

// Stop only at a completed zero-dose batch. Never race lanes. Minimize
// inside that batch first, then spend no more time looking for an equivalent
// line when a deterministic finish or an immediate useful strike is ready.
__device__ int useful_batch(const Request& q,const Work& w,const Output& o) {
    if (!q.adaptive || q.force_progress || q.hint.length || w.repeat || o.selection.bound ||
        o.selection.immediate || o.selection.replay_status || o.roots_truncated || !o.first_available ||
        o.first_covered!=o.first_available || q.data.board.lights>=0 ||
        o.extra.draw_roots || o.extra.draw_partial) return SEARCH_MORE;
    // A measured hit plus an observed reply is enough. Outcomes after
    // that reply do not have to run the boss all the way down to zero HP.
    if (!o.certified.length && prefer_pressure(o)) {
        const Plan& a=o.pressure;
        int hp=0;
        for (int i=1;i<q.data.board.count;++i) {
            const Unit& u=q.data.board.units[i];
            if ((u.flags&BOSS) && u.kind!=TWIN_SIDE) hp=hi(hp,u.hp);
        }
        if (hp>0 && a.boss_at/TURN_COST<=3 && 10LL*a.boss_damage>=hp &&
            !a.first_pickups && !a.first_hits && !a.first_lost && !a.first_revived &&
            !a.first_shield_breaks && (!a.boss_threat || a.safe_paid>a.boss_at/TURN_COST+1))
            return READY_BOSS;
    }
    if (o.selection.partial_groups || o.incomplete || o.deferred) return SEARCH_MORE;
    if (o.certified.length) {
        const Plan& win=o.certified;
        return clean_win(win) && !win.uses && !win.potion && !win.split &&
            !win.model_unknown && checked_reply(win) && command_count(win)<=3
            ? SHORT_FINISH : SEARCH_MORE;
    }
    const Plan& a=can_advance(o.advance,o.baseline,q.depth)?o.advance:o.baseline;
    if (!safe_advance(a,q.depth) || !checked_reply(a) || a.checkpoint || a.split ||
        a.urgent || a.first_pickups || a.arrival%TURN_COST!=1 || a.arrival/TURN_COST>1 ||
        (a.model_unknown&~(a.boundary?1:0)) || !a.first_kill ||
        a.first_kill!=a.arrival || a.actions[0].kind!=FIRE) return SEARCH_MORE;
    // The enemy reply must be included, even when the strike opens a wave.
    return a.boundary && a.turns==a.covered ? READY_IMPACT : SEARCH_MORE;
}
// The second and third batches *complete* the targets, including all chance
// siblings already paid for. The control is never removed from the result pool.
extern "C" __global__ void v8_branch(const Request* req,Openings* pools,Work* w,Output* o,int pass) {
    if (blockIdx.x || threadIdx.x) return;
    w->n=w->extra=0; w->pass=pass;
    if (o->selection.stop) return;
    if (pass==1 && (o->selection.stop=useful_batch(*req,*w,*o))) {
        o->selection.zero_target=opening_cap(req->budget);
        o->selection.mixed_target=0;
        return;
    }
    if (!w->potential) {
        // A replay that did not confirm the opening must restore normal breadth.
    if (pass==1 && w->safe_opening==IMMEDIATE_WIN && !o->certified.length)
            prepare_primary(*w,*o,o->selection.zero_target-o->attempts);
        return;
    }
    Selection& s=o->selection;
    const int cap=opening_cap(req->budget);
    bool safe=o->certified.length && !o->certified.uses && clean_win(o->certified);
    if (pass==1) {
        const Plan& b=o->baseline;
        bool urgent=!b.length || !b.alive || b.revived || !covers(b,req->depth);
        s.zero_target=safe ? cap : lo(cap,share(req->budget,urgent?PROBE_SHARE:INJURY_SHARE));
        s.mixed_target=cap-s.zero_target;
        if (safe && command_count(o->certified)==1 && !protected_shields(o->certified)) return;
        if (!w->pairs && !w->combos && w->root_cursor>=w->firsts) return;
        prepare_primary(*w,*o,s.zero_target-o->attempts);
    } else if (pass==2) {
        if (safe) { s.zero_target=cap; s.mixed_target=0; return; }
        w->allow_items=1;
        if (req->data.board.bag_count-req->data.board.stock[DICE]>6) ++s.dose_limit;
        int faces=dice_size(req->data);
        o->dice_outcomes=faces;
        s.dice_reserved=w->dice_budget=reserve_dice(faces,hi(0,cap-o->attempts));
        // Leave some of the review share for omissions of late frontier winners.
        w->limit-=lo(12,s.review_target/4);
    }
}
extern "C" __global__ void v8_mixed(const Request* req,Openings* pools,Work* w,Output* o) {
    if (blockIdx.x || threadIdx.x || !w->allow_items) return;
    pack_arms(*req,pools,w,o,true);
    // Rotate through the held types before filling a second opening of one type.
    int dst=0,ends=0;
    for (int j=0;j<MAX_FIRST && dst<w->firsts;++j)
        for (int arm=1;arm<=POTION_ARMS;++arm) {
            int a=arm%POTION_ARMS;
            if (j>=pools[a].count) continue;
            w->jobs[dst]=a*MAX_FIRST+j;
            w->rank[dst++]=ends+=pools[a].items[j].seconds;
        }
    prepare_primary(*w,*o,opening_cap(req->budget)-o->attempts-w->dice_budget);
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
        !(b.units[0].flags&SATO_ROOM) && !b.living.waves_entered && !b.lights_guessed &&
        !(b.unknown&~64) && !b.sampled &&
        (b.count==1 || (b.wave<=0 && b.held>0 && b.count-1<b.held));
}
__device__ void close_plan(Plan& r, const Board& b, int depth) {
    r.wave_ready=r.boundary && ordinary_wave(b);
    r.urgent=!b.won && b.units[0].hp>0 && danger(b);
    r.horizon=depth; r.samples=1;
    r.readiness=readiness(b);
    r.score+=position(b) + r.readiness - r.turns*3 + 16*b.units[0].hp - 22*r.urgent;
    if (r.boundary && !b.won && !(b.units[0].flags & SATO_ROOM) && !b.lights_guessed) r.model_unknown|=1;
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
__device__ void start_line(const Input& p,Lane& f,int root,int second,unsigned seed,int stage,int greedy,int target) {
    f.plan={}; f.board=p.board; f.rng=seed ? seed:1u;
    f.board.stream=(seed^0xa54ff53au)|1u;
    f.protected_path=f.forced=f.trials=0; f.stage=stage;
    f.greedy=greedy; f.wanted=second; f.search_id=(int)seed;
    f.plan.root=root; f.plan.potion=root/MAX_FIRST;
    f.plan.alive=1; f.plan.first_progress=target+1;
    potion(p,f.board,f.plan.potion);
    f.plan.potion_healing=f.board.units[0].hp-p.board.units[0].hp;
    f.seek=0;
    // Keep distinct trials for no item use, immediate use and delayed use.
    f.item_mode=greedy ? 1 : (int)((seed>>6)%4);
    if (p.board.drop_count) {
        if (greedy || (seed%5)<2) {
            f.seek=pickup_goal(f.board,(int)(seed&0xffff));
            if (f.seek) f.item_mode=1;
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
__device__ int planned_response(const Input& p,const Board& b,const Plan& r,int mode,int seek,unsigned rng) {
    int mask=b.potions & ((1<<DICE)-1);
    if (!mode || !mask || (!r.length && !r.potion)) return 0;
    // Keep item selection independent of the action stream.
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

// Expensive finalists also check the opponent's committed response. Let
// neighbouring threads score their alternatives, then fold in legal order.
// Each group keeps one logical trajectory, including its own random stream.
#if defined(__CUDA_ARCH__)
enum { REVIEW_WIDTH=8 };
static_assert(REVIEW_WIDTH>0 && 32%REVIEW_WIDTH==0, "invalid review group");
__device__ bool aligned_block() {
    return blockDim.x<=64 && !(blockDim.x%32);
}
// Use surplus resident threads on small batches. Logical IDs, decision
// order and random streams stay unchanged across both execution modes.
__device__ bool cooperative(int jobs) {
    return aligned_block() && jobs>0 && jobs<=(int)(gridDim.x*blockDim.x);
}
struct ReviewMove {
    int wanted, count;
    MoveCode move;
    __device__ void operator()(MoveCode m) {
        if (count++==wanted) move=m;
    }
};
struct ReviewScore { Rated value; int valid,calls; };
__device__ __noinline__ int review_moves(Choices& v,bool flip,bool greedy,unsigned draw) {
    __shared__ ReviewScore scored[64];
    int lane=threadIdx.x%REVIEW_WIDTH, start=threadIdx.x-lane;
    unsigned mask=(0xffffffffu>>(32-REVIEW_WIDTH))<<(start&31);
    ReviewScore& slot=scored[threadIdx.x];
    int offset=0,n;
    do {
        ReviewMove item={offset+lane,0,{}};
        legal(v.board,item,flip);
        n=lo(REVIEW_WIDTH,item.count-offset);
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
                const ReviewScore& a=scored[start+i];
                v.trials+=a.calls;
                if (a.valid) v.admit_step(a.value);
            }
        }
        __syncwarp(mask);
        offset+=REVIEW_WIDTH;
    } while (n==REVIEW_WIDTH);
    int result=!lane && v.count ? (int)save_move(v.pick(greedy,draw)) : -1;
    return __shfl_sync(mask,result,0,REVIEW_WIDTH);
}
#endif

__device__ __noinline__ void advance_line(const Input& p,const Openings* pools,Lane& f,int until,int target,
                                         const Plan* hint,int force_count,bool strict,const Work* cache=0,bool grouped=false,const Plan* bound=nullptr) {
    Board& b=f.board; Plan& r=f.plan;
    while (!finished(b) && !b.invalid && r.turns<until && r.length<ACTIONS) {
        if (bound && beyond_finish(r,*bound)) { b.invalid=1; break; }
        int k=r.length;
        bool admitted=hint && k<force_count;
        // Preserve omissions and revalidate inventory throughout a forced prefix.
        int extra=admitted ? hint->before[k] :
                  (k<2 && f.protected_path && f.wanted>=0 ? 0 : planned_response(p,b,r,f.item_mode,f.seek,f.rng));
        if (extra && !take_sequence(p,b,r,extra)) {
            if (r.before[k]) { b.invalid=1; break; }
            if (strict) { b.invalid=1; break; }
            force_count=f.forced=k; r.continued=0;
        }
        if (!admitted && f.item_mode>=2 && extra && b.bag_count && !r.split) {
            unsigned local=f.rng ^ (unsigned)(k+1)*0x85ebca6bu;
            for (int j=1;j<6 && b.bag_count && (random_number(local)&1);++j) {
                int next=planned_response(p,b,r,3,0,local);
                if (!next || !take_item(p,b,r,next)) break;
            }
        }
        MoveCode move=pools[r.potion].items[r.root%MAX_FIRST].first;
        if (!k && r.before[0]) {
            FindMove check={move,false};
            legal(b,check,can_open_flip(p,b));
            if (!check.found) { b.invalid=1; break; }
        }
        if (k) {
            bool free_turn=p.free_flip && r.actions[k-1].kind==FLIP && !kick_in_reach(p,b);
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
#if defined(__CUDA_ARCH__)
                    if (grouped) {
                        int packed=review_moves(v,!free_turn,f.greedy,draw);
                        if (packed<0) { f.trials+=v.trials; b.invalid=1; break; }
                        move=saved_move((unsigned short)packed);
                    } else
#endif
                    {
                        legal(b,v,!free_turn);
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
__device__ void seed_line(const Request* req,const Openings* pools,Work* w,Output* o,int id,bool grouped) {
    int second=-1,root;
    const int lane=id;
    const int start=w->firsts;
    bool protect=lane<start+w->seed_pairs;
    int batch=w->batch;
    unsigned generation=route_seed(lane,w->pass*11,batch);
    if (lane<w->firsts) root=w->jobs[(lane+(batch?w->root_cursor:w->root_start))%w->firsts];
    else if (lane<start+w->seed_pairs) {
        int slot=pair_slot(lane-start,w->seed_pairs,w->pairs);
        if (batch) slot=(slot+(int)(route_seed(0,1,batch)%(unsigned)w->pairs))%w->pairs;
        root=nth_pair(*w,slot,second);
    } else if (w->pairs && (lane%4)!=0) {
        int slot=(int)(generation%(unsigned)w->pairs);
        root=nth_pair(*w,slot,second);
    } else root=w->jobs[lane%w->firsts];
    int idx=w->n-id-1;
    // Re-evaluate several continuations of a pending commitment, varying the
    // prefix length and the rollout. Never displace unique opening pairs or
    // carry a hint beyond its first reveal.
    bool retry=w->window && w->window<=3 && w->matched && !protect && idx>w->seed_count &&
               w->prior_root>=0 && w->prior.length>0 && !(idx&7);
    bool use_hint=retry || (!batch && !protect && idx<=w->seed_count && w->prior_root>=0);
    if (!w->allow_items && idx && !retry && w->potential) use_hint=false;
    int hint_index=use_hint && !retry ? idx:0;
    const Plan* seed=hint_index?&w->seeds[hint_index-1]:&w->prior;
    if (use_hint && !w->allow_items) {
        if (seed->potion) use_hint=false;
        for (int k=0;k<seed->length && use_hint;++k) if (seed->before[k]) use_hint=false;
    }
    if (use_hint) {
        root=hint_index?seed->root:w->prior_root;
        second=-1;
#if defined(__CUDA_ARCH__)
        if (!grouped || !(threadIdx.x%REVIEW_WIDTH))
#endif
            atomicAdd(&o->hybrid.warm_lanes,1);
    }
    // Use the existing matching shield opening to play the known win with
    // protection. All later moves still run on the actual shielded board.
    const Plan& base=o->baseline;
    bool paired=!batch && lane<w->firsts && root/MAX_FIRST==SHIELD &&
        o->selection.forced_hit && base.complete && base.first_lost && !base.split &&
        same_move(pools[SHIELD].items[root%MAX_FIRST].first,base.actions[0]);
    if (paired) seed=&base;
    Lane f;
    start_line(req->data,f,root,second,generation,PRIMARY,!batch && lane<w->firsts,w->goal);
    if (!w->allow_items || (lane<w->firsts && !use_hint)) f.item_mode=0;
    f.protected_path=protect || use_hint || f.seek;
    f.seed_index=paired ? -1:hint_index;
    f.forced=use_hint || paired ? seed->length : 0;
    if (use_hint && retry && (idx&8)) f.forced=1+(int)(generation%(unsigned)f.forced);
    f.plan.continued=use_hint;
    advance_line(req->data,pools,f,3,w->goal,seed,f.forced,false,w,grouped);
#if defined(__CUDA_ARCH__)
    if (grouped && threadIdx.x%REVIEW_WIDTH) return;
#endif
    atomicAdd(&o->transitions,f.trials);
    f.trials=0;
    w->lanes[0][id]=f;
}
extern "C" __global__ void v8_seed(const Request* req,const Openings* pools,Work* w,Output* o) {
    int id=blockIdx.x*blockDim.x+threadIdx.x;
#if defined(__CUDA_ARCH__)
    if (w->combos && cooperative(w->n)) {
        for (int lane=id;lane<w->n*REVIEW_WIDTH;lane+=gridDim.x*blockDim.x)
            seed_line(req,pools,w,o,lane/REVIEW_WIDTH,true);
        return;
    }
#endif
    if (id<w->n) seed_line(req,pools,w,o,id,false);
}
// Protect opening representatives while pruning partial routes in small groups.
__device__ bool better_partial(const Lane& a,const Lane& b) {
    if (a.plan.revived!=b.plan.revived) return a.plan.revived<b.plan.revived;
    if (a.plan.lost!=b.plan.lost) return a.plan.lost<b.plan.lost;
    if (a.plan.hits!=b.plan.hits) return a.plan.hits<b.plan.hits;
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
    w.coin[id]=f.greedy;
    w.seek[id]=f.seek;
    w.item_mode[id]=f.item_mode;
}
__device__ void layer_line(const Request* req,const Openings* pools,Work* w,Output* o,int stage,int id,bool grouped) {
    const Lane* source=w->lanes[stage];
    const Lane& own=source[id];
    int pick=id;
    // Reserve regular batches for breadth.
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
#if defined(__CUDA_ARCH__)
        if (!grouped || !(threadIdx.x%REVIEW_WIDTH))
#endif
            atomicAdd(&o->beam_promotions,1);
    }
    int until=stage==0 ? 6 : w->goal;
    const Plan* seed=f.seed_index<0 ? &o->baseline : f.seed_index ? &w->seeds[f.seed_index-1]:&w->prior;
    advance_line(req->data,pools,f,until,w->goal,seed,f.forced,false,nullptr,grouped);
#if defined(__CUDA_ARCH__)
    if (grouped && threadIdx.x%REVIEW_WIDTH) return;
#endif
    atomicAdd(&o->transitions,f.trials); f.trials=0;
    if (!stage) w->lanes[1][id]=f;
    else store_rollout(req->data,*w,*o,f,id);
}
extern "C" __global__ void v8_layer(const Request* req,const Openings* pools,Work* w,Output* o,int stage) {
    int id=blockIdx.x*blockDim.x+threadIdx.x;
#if defined(__CUDA_ARCH__)
    if (cooperative(w->n)) {
        for (int lane=id;lane<w->n*REVIEW_WIDTH;lane+=gridDim.x*blockDim.x)
            layer_line(req,pools,w,o,stage,lane/REVIEW_WIDTH,true);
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
    int first_deferred=w->n;
    for (int i=0;i<w->n;++i) {
        const Plan& p=w->rows[i];
        w->base[i]=-1;
        if (!p.length) { ++o->incomplete; continue; }
        int slot=find_slot(p,w->scratch,w->rows,false,ROUND_HASH,w->full_slot[i]);
        if (w->scratch[slot]) { ++o->duplicates; continue; }
        w->scratch[slot]=i+1;
        int need=p.split ? p.span-1 : 0;
        if (need<0 || need>=(UNITS-1)*(UNITS-1) || w->n+w->extra+need>w->base_cap) {
            first_deferred=lo(first_deferred,i);
            ++o->deferred;
            continue;
        }
        w->base[i]=w->n+w->extra;
        if (need) ++o->bundles;
        for (int s=1;s<=need;++s) w->siblings[w->extra++]={i,s};
    }
    o->attempts+=w->extra; o->siblings+=w->extra;
    if (w->phase==PRIMARY) {
        if (w->allow_items) o->selection.mixed_routes+=w->n+w->extra;
        else o->selection.zero_routes+=w->n+w->extra;
    }
    if (w->grouped && w->phase==PRIMARY) {
        // Retry the first incomplete group, including slot zero after a short batch.
        w->root_cursor=(w->batch?w->root_cursor:w->root_start)+lo(w->firsts,first_deferred);
        o->roots_truncated=hi(0,w->firsts-w->root_cursor);
    }
}
__device__ void outcome_line(const Request* req,const Openings* pools,Work* w,Output* o,int id,bool grouped) {
    Partner job=w->siblings[id];
    const Plan& canonical=w->rows[job.parent];
    Lane branch;
    start_line(req->data,branch,canonical.root,-1,w->policy[job.parent],w->phase,w->coin[job.parent],w->goal);
    if (w->phase==EXTEND && job.parent>=128) branch.stage=PRIMARY;
    branch.board.scenario=job.outcome;
    branch.seek=w->seek[job.parent]; branch.item_mode=w->item_mode[job.parent];
    advance_line(req->data,pools,branch,w->goal,w->goal,&canonical,canonical.split,true,nullptr,grouped);
#if defined(__CUDA_ARCH__)
    if (grouped && threadIdx.x%REVIEW_WIDTH) return;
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
        for (int lane=id;lane<w->extra*REVIEW_WIDTH;lane+=gridDim.x*blockDim.x)
            outcome_line(req,pools,w,o,lane/REVIEW_WIDTH,true);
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
    if (!o.roots_seen[p.root]++) ++o.first_covered;
    o.potions_covered|=1<<p.potion;
    if (p.length>=2 && p.split!=1 && !p.before[0] && !p.before[1]) {
        int pair=find_slot(p,o.pair_table,o.plans,true,HASH,batch?w.pair_slot[i]:-1,batch,first);
        if (!o.pair_table[pair]) { o.pair_table[pair]=index+1; ++o.pairs_covered; }
    }
    o.peak_depth=hi(o.peak_depth,p.turns);
    if (!p.alive) ++o.dead;
    else if (p.clear) ++o.clear;
    else if (p.turns>=p.horizon) ++o.full;
    return index;
}
__device__ bool ahead(const Output& o,int a,int b) {
    return a>=0 && (b<0 || compare_plan(o.plans[a],o.plans[b])>0);
}
__device__ void rank_final(Work& w,Output& o,int zero) {
    int chosen[FINALISTS]={-1,-1,-1,-1};
    int drinks[POTION_ARMS]={};
    for (int i=0;i<w.firsts;++i) {
        int c=w.root_winner[w.jobs[i]];
        if (c<0) continue;
        int arm=o.plans[c].potion;
        if (arm && ahead(o,c,drinks[arm]-1)) drinks[arm]=c+1;
    }
    for (int i=0;i<w.firsts;++i) {
        int c=w.root_winner[w.jobs[i]];
        if (c<0 || !ahead(o,c,chosen[FINALISTS-1])) continue;
        int arm=o.plans[c].potion;
        if (arm && drinks[arm]!=c+1) continue;
        int slot=FINALISTS-1;
        while (slot>0 && ahead(o,c,chosen[slot-1])) {
            chosen[slot]=chosen[slot-1]; --slot;
        }
        chosen[slot]=c;
    }
    if (zero>=0 && w.allow_items) {
        int slot=0;
        while (slot<FINALISTS && chosen[slot]>=0 && o.plans[chosen[slot]].uses) ++slot;
        if (slot==FINALISTS || chosen[slot]<0) chosen[lo(slot,FINALISTS-1)]=zero;
    }
    w.focus_n=0;
    for (int k=0;k<FINALISTS && chosen[k]>=0;++k) w.focus[w.focus_n++]=chosen[k];
    w.best=chosen[0]; w.runner=chosen[1];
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
    if (o->extra.draw_roots) attach_draw(*w,p);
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
    if (span>1 && mass && !sampled && !uncertain && !p.reply_partial && !p.response && !p.light_cost &&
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
            bool won=finished_leaf(p);
            if (won!=finished_leaf(kept) ? !won : compare_plan(p,kept,LEAF_ORDER)<=0) continue;
            // A branch spending an item must not erase its free control.
            if (p.uses>kept.uses || (solved_unhurt(kept) && (p.shield_breaks>kept.shield_breaks ||
                p.turns>kept.turns || command_count(p)>command_count(kept) ||
                equip_count(p)>equip_count(kept))))
                keep_prior_group(w,o,first);
            kept=p;
        }
    }
}
// Pending table entries alias an immutable group result until all dense
// indices are known. This keeps both hash tables independent of warp order.
__device__ void admit_batch(Work& w,Output& o,int first) {
    for (int i=0;i<w.n;++i) {
        int row=w.reduced[i];
        if (row<0) continue;
        const Plan& p=w.rows[row];
        int pos=w.position[i]=admit(w,o,p,i,first);
        if (pos<0) continue;
        int group=w.phase==EXTEND ? i%w.focus_n:p.root;
        w.link[i]=w.head[group];
        w.head[group]=i+1;
    }
}
struct BatchWinners {
    int row[ROLE_COUNT], zero, intact;
    unsigned mask;
};
__device__ void collect_roles(const Work& w,const Output& o,BatchWinners& best,int row,unsigned mask) {
    for (;mask;mask&=mask-1) {
        int role=__ffs(mask)-1;
        if (!(best.mask&(1u<<role)) || wins_role(o,role,w.rows[row],w.rows[best.row[role]])) {
            best.row[role]=row;
            best.mask|=1u<<role;
        }
    }
}
__device__ void merge_roles(const Work& w,const Output& o,BatchWinners& best,const BatchWinners& right) {
    for (unsigned mask=right.mask;mask;mask&=mask-1) {
        int role=__ffs(mask)-1;
        collect_roles(w,o,best,right.row[role],1u<<role);
    }
    best.intact=hi(best.intact,right.intact);
    if (ahead(o,right.zero,best.zero)) best.zero=right.zero;
}
__device__ int slice_boundary(int size,int lane,int width) {
    return (size/width)*lane+lo(lane,size%width);
}
extern "C" __global__ void v8_reduce(Work* w,Output* o) {
    const int lane=threadIdx.x,width=reduction_width();
    if (blockIdx.x || lane>=width || !w->n) return;
    __shared__ BatchWinners winners[REDUCE_THREADS];
    const int batch_start=o->count;
    const int groups=w->phase==EXTEND ? w->focus_n:ROOTS;
    for (int k=lane;k<groups;k+=width) w->head[k]=0;
    if (w->extra) {
        for (int i=lane;i<ROUND_HASH;i+=width) w->scratch[i]=0;
        __syncthreads();
        if (!lane) visible_responses(*w,*o);
        __syncthreads();
    }
    // No two parents share a sibling slot. No plan is published yet.
    for (int i=lane;i<w->n;i+=width) {
        int row=w->reduced[i]=w->base[i]<0 ? -1:reduce_outcomes(w,o,i,nullptr);
        if (row<0) continue;
        const Plan& p=w->rows[row];
        w->full_slot[i]=path_hash(p,p.length)&(HASH-1);
        if (p.length>=2) w->pair_slot[i]=path_hash(p,2)&(HASH-1);
    }
    __syncthreads();
    if (!lane) admit_batch(*w,*o,batch_start);
    __syncthreads();
    for (int j=batch_start+lane;j<o->count;j+=width) o->plans[j]=w->rows[w->source[j]];
    BatchWinners& best=winners[lane];
    best.mask=0; best.zero=-1; best.intact=0;
    // Each lane owns a contiguous slice. Adjacent slices merge left to
    // right so an exact tie preserves the original serial result.
    int end=slice_boundary(w->n,lane+1,width);
    for (int i=slice_boundary(w->n,lane,width);i<end;++i) {
        int row=w->reduced[i];
        if (row<0) continue;
        int pos=w->position[i];
        const Plan& p=w->rows[row];
        if (pos>=batch_start && w->source[pos]==row && !p.checkpoint) {
            best.intact=hi(best.intact,prefix_intact(p));
            collect_roles(*w,*o,best,row,plan_roles(*o,p));
        } else if (clean_win(p)) {
            // Even a duplicate can carry a certificate from another group.
            collect_roles(*w,*o,best,row,1u<<WIN_ROLE);
        }
    }
    __syncthreads();
    for (int k=lane;k<groups;k+=width) {
        if (!w->head[k]) continue;
        int& lead=w->phase==EXTEND ? w->ext_winner[k]:w->root_winner[k];
        int candidate=-1;
        // The list is newest first. Restore the earliest equal row before
        // comparing against the winner from a previous batch.
        for (int x=w->head[k];x;x=w->link[x-1]) {
            int pos=w->position[x-1];
            if (candidate<0 || !ahead(*o,candidate,pos)) candidate=pos;
        }
        if (ahead(*o,candidate,lead)) lead=candidate;
    }
    if (w->phase!=EXTEND && w->allow_items) {
        int last=slice_boundary(o->count,lane+1,width);
        for (int j=slice_boundary(o->count,lane,width);j<last;++j)
            if (!o->plans[j].uses && ahead(*o,j,best.zero)) best.zero=j;
    }
    __syncthreads();
    for (int stride=1;stride<width;stride*=2) {
        if (!(lane%(2*stride)) && lane+stride<width) merge_roles(*w,*o,best,winners[lane+stride]);
        __syncthreads();
    }
    for (int r=lane;r<ROLE_COUNT;r+=width)
        if (winners[0].mask&(1u<<r)) put_role(*o,r,w->rows[winners[0].row[r]]);
    __syncthreads();
    if (lane) return;
    o->selection.zero_intact=hi(o->selection.zero_intact,best.intact);
    if (w->phase!=EXTEND) {
        rank_final(*w,*o,best.zero);
        return;
    }
    // Replace a checkpoint only after the entire comparison finishes.
    int first=-1,second=-1;
    for (int k=0;k<w->focus_n;++k) {
        int candidate=w->ext_winner[k];
        if (candidate<0) { ++o->incomplete; return; }
        if (ahead(*o,candidate,first)) { second=first; first=candidate; }
        else if (ahead(*o,candidate,second)) second=candidate;
    }
    w->best=first; w->runner=second;
    o->compared_depth=w->goal;
}
// An extra paid turn needs at least one more command. A certified win
// with no hits, doses or shield breaks can therefore close the horizon.
__device__ bool needs_continuation(const Work& w,const Output& o) {
    if (w.depth>=MAIN_LIMIT) return false;
    const Plan& win=o.certified;
    if (win.length && clean_win(win) && !win.uses && !protected_shields(win)
        && command_count(win)<=w.depth) return false;
    // A clean early wave boundary needs a new observation. Keep the
    // review at the common checkpoint unless the progress guard is active.
    // Never use this shortcut to protect a costly win from its challengers.
    if (w.best>=0 && !win.length && !w.repeat && !w.stalled) {
        const Plan& lead=o.plans[w.best];
        if (lead.boundary && !lead.complete && lead.turns<w.depth && unhurt(lead)
            && !lead.uses && !protected_shields(lead) && !lead.reply_partial
            && protected_cost(lead)<HIT_UNIT && !(lead.model_unknown&~(1|64))) return false;
    }
    for (int k=0;k<w.focus_n;++k) {
        const Plan& p=o.plans[w.focus[k]];
        // Once an unresolved draw or phase transition has been guessed,
        // a longer suffix cannot make that prefix a verified finish. Use
        // the lanes for alternate prefixes at the current horizon instead.
        if (p.alive && !p.complete && !p.boundary && p.turns>=w.depth &&
            !p.sampled_events && !p.reply_partial && !(p.model_unknown & ~64) &&
            (!p.split || (p.span>0 && p.samples>=p.span))) return true;
    }
    return false;
}
// A failed rollout after a second draw does not prove its first step
// loses. Recheck that step only when a known injury is about to be taken.
// The first reveal is AND. For each distinct observation we need just one
// legal motion sequence (OR), safe against every final outcome (AND).
// ao_expand enumerates the current visible draw with stream=0. A latent
// pool only invalidates a later draw from that pool (draw_index sets 256,
// then ao_closed fails). Do not retroactively discard the current outcome.
__device__ bool quiet_successor(const AoOutcome& next,MoveCode action,int uses=0) {
    return !(next.flags&(AO_BOUNDARY|AO_HIT|AO_DEAD)) && !next.events.hits &&
        !next.events.lost && !next.events.revived && !next.events.shield_breaks &&
        !next.board.unknown && !next.board.collected && next.board.consumptions==uses &&
        !next.board.sampled && !next.board.invalid &&
        next.board.units[0].hp>0 && acceptable(next.board,action,next.events);
}
__device__ __noinline__ void prepare_escape(const Request& q,Work& w,const Output& o) {
    EscapeAudit& audit=w.escape;
    audit.branches=audit.prefix_cost=0;
    const Plan& a=o.evade;
    if (!q.adaptive || !w.focus_n || w.best<0 || !escape_needed(o) || o.certified.length ||
        !local_escape(a) || a.alive || a.turns<=a.covered || a.turns<=a.safe_paid ||
        !a.model_unknown || a.safe_paid<hi(2,o.baseline.covered) || a.safe_paid>=q.depth ||
        a.split<2 || a.split>a.length || a.span<2 || a.span>ESCAPE_WIDTH ||
        q.data.board.unknown || q.data.board.lights>=0 || rei_escape(q.data)) return;
    // A bounded part of the remaining reviews. Prefix and failed trials
    // count too. The balance returns to the ordinary scheduler immediately.
    int cap=lo((w.limit-o.attempts-w.dice_budget)/2,ESCAPE_WIDTH*32);
    if (cap<a.split-1+2*a.span) return;
    const Input& p=q.data;
    Board board=p.board;
    Plan& prefix=audit.prefix;
    prefix={}; prefix.alive=1; prefix.root=a.root; prefix.first_progress=q.depth+1;
    for (int k=0;k<a.split;++k) {
        MoveCode m=a.actions[k];
        if (a.before[k] || m.kind==UNQUEUE) return;
        FindMove valid={m,false};
        legal(board,valid,m.kind==FLIP && can_open_flip(p,board));
        if (!valid.found) return;
        bool reveal=k+1==a.split;
        int n=reveal ? a.span:1;
        AoExpansion x=ao_expand(p,board,m,audit.split,n);
        audit.prefix_cost+=x.trials;
        if (!ao_closed(x) || x.count!=n || x.groups!=n) return;
        for (int j=0;j<n;++j) if (!quiet_successor(audit.split[j],m)) return;
        const AoOutcome& next=audit.split[0];
        if (reveal) {
            // Commit only through the command *before* this observation.
            if (!prefix.turns || prefix.safe_paid!=prefix.turns || unpaid(next.board,m)) return;
            int steps=a.safe_paid-prefix.turns;
            if (steps<1 || steps>ESCAPE_TAIL || cap-audit.prefix_cost<steps*n) return;
            for (int j=1;j<n;++j) if (unpaid(audit.split[j].board,m)) return;
            audit.allowance=lo(32,(cap-audit.prefix_cost)/n);
            audit.steps=steps;
            audit.branches=n;
            prefix.checkpoint=1;
            close_plan(prefix,board,prefix.turns);
            return;
        }
        int equips=move_equips(board,m);
        board=next.board;
        if (finished(board)) return;
        record_move(prefix,board,m,next.events,q.depth,true,equips,&p);
    }
}
__device__ __noinline__ bool escape_motion(const Input& p,EscapeAudit& audit,int j,int code,int& used) {
    Board b=audit.split[j].board;
    AoOutcome* next=audit.next[j];
    for (int k=0;k<audit.steps;++k) {
        if (used>=audit.allowance) return false;
        MoveCode m={code%3,-1,-1,-1};
        code/=3;
        FindMove check={m,false};
        legal(b,check,false);
        if (!check.found) { ++used; return false; }
        bool last=k+1==audit.steps;
        int cap=last ? lo(ESCAPE_WIDTH,audit.allowance-used):1;
        AoExpansion x=ao_expand(p,b,m,next,cap);
        used+=x.trials;
        if (!ao_closed(x) || (!last && x.count!=1)) return false;
        for (int i=0;i<x.count;++i) {
            if (!quiet_successor(next[i],m) || unpaid(next[i].board,m)) return false;
        }
        if (!last) b=next[0].board;
    }
    return true;
}
__device__ void check_escape(const Input& p,EscapeAudit& audit,int j) {
    // First try staying put and moving consistently in either direction.
    // Then enumerate the remaining base-3 strings, ending at the quota.
    int count=1, used=0;
    for (int k=0;k<audit.steps;++k) count*=3;
    int stride=(count-1)/2;
    bool safe=false;
    for (int i=-3;i<count && !safe && used<audit.allowance;++i) {
        if (i>=0 && (i==0 || i==stride || i==2*stride)) continue;
        safe=escape_motion(p,audit,j,i<0 ? (i+3)*stride:i,used);
    }
    audit.used[j]=used;
    audit.safe[j]=safe;
}
__device__ void finish_escape(Work& w,Output& o) {
    const EscapeAudit& audit=w.escape;
    int cost=audit.prefix_cost;
    bool safe=audit.branches>1;
    for (int j=0;j<audit.branches;++j) {
        cost+=audit.used[j];
        safe=safe && audit.safe[j];
    }
    o.attempts+=cost; o.review+=cost; o.transitions+=cost;
    o.selection.escape_checks+=cost;
    if (!safe || !audit.prefix.length) return;
    o.escape_prefix=audit.prefix;
    o.selection.escape_branches=audit.branches;
    o.selection.escape_turns=audit.prefix.turns+1+audit.steps;
}
// A draw inside the fatal turn can leave the fast opening pass undecided.
// Resolve that ambiguity only on demand. One unknown branch, a surviving
// response or a truncated search is enough to abandon the death proof.
struct FatalReplies {
    const Input& p; const Board& board; AoOutcome* out;
    int used,cap; bool all_dead;
    __device__ __noinline__ void operator()(MoveCode m) {
        if (!all_dead) return;
        if (used>=cap || m.kind==UNQUEUE || free_load(board,m)) { all_dead=false; return; }
        AoExpansion x=reviewed_move(p,board,m,out,used,cap);
        if (!ao_closed(x)) { all_dead=false; return; }
        for (int i=0;i<x.count;++i) {
            const AoOutcome& n=out[i];
            if (!(n.flags&AO_DEAD) || n.events.revived || n.board.invalid ||
                unpaid(n.board,m) || n.board.unknown || n.board.collected) { all_dead=false; return; }
        }
    }
};
__device__ __noinline__ bool all_openings_fatal(const Input& p,AoOutcome* out,int cap,int& used) {
    const Board& start=p.board;
    const Unit& h=start.units[0];
    if (p.free_flip && start.special==SHARP_TURN) return false;
    for (int i=0;i<start.tiles_count;++i) if (start.tiles[i].free_play && ready(start.tiles[i]))
        return false;
    // Without free equips or damaging rotations each subset of removals
    // commutes with facing changes. The second free skill rotation can
    // apply curse. Both facings with that status must also be covered.
    int mobile=!h.ice && !h.stun;
    int sets=mobile && (h.flags&ALLOW_UNQUEUE) ? 1<<start.queued:1;
    int views=!mobile || !p.free_flip ? 1:p.free_flip==1 && !h.curse ? 4:2;
    for (int mask=0;mask<sets;++mask) {
        Board state=start;
        for (int j=0;j<start.queued;++j) if (mask&(1<<j)) {
            if (used>=cap) return false;
            Events e={};
            step(p,state,{UNQUEUE,start.queue[j],-1,-1},e); ++used;
            if (state.invalid || finished(state) || unobserved_turn(state)) return false;
        }
        for (int i=0;i<views;++i) {
            if (i) {
                if (used>=cap) return false;
                Events e={}; step(p,state,{FLIP,-1,-1,-1},e); ++used;
                if (state.invalid || finished(state) || unobserved_turn(state)) return false;
            }
            FatalReplies v={p,state,out,used,cap,true};
            legal(state,v,!p.free_flip,false,true);
            used=v.used;
            if (!v.all_dead) return false;
        }
    }
    return used>0;
}
// Enumerate legal replies on the observed board. A reply succeeds only
// when every one of its own outcomes is safe and consumes a turn.
struct SafeReply {
    const Input& p; const Board& board; AoOutcome* next;
    int& used; int cap, uses, count;
    __device__ __noinline__ void operator()(MoveCode m) {
        if (count || used>=cap || free_load(board,m)) return;
        AoExpansion x=reviewed_move(p,board,m,next,used,cap);
        if (!ao_closed(x)) return;
        for (int k=0;k<x.count;++k)
            if (!quiet_successor(next[k],m,uses) || unpaid(next[k].board,m)) return;
        count=x.count;
    }
};
// AND over distinct observations, OR over replies. ao_closed rejects
// indistinguishable observations with different hidden board states.
__device__ __noinline__ int safe_replies(const Input& p,EscapeAudit& w,int n,int& used,int cap,int uses) {
    int total=0;
    for (int i=0;i<n;++i) {
        if (used+n-i>cap) return 0;
        const Board& b=w.split[i].board;
        SafeReply reply={p,b,w.next[1],used,cap,uses,0};
        legal(b,reply,!p.free_flip,false);
        if (!reply.count) return 0;
        total+=reply.count;
    }
    return total;
}
// A distant death after an unresolved draw cannot refute the observed
// first two turns. Verify an attack or the longest existing retreat.
// Keep only the first command. The next board must be read again.
__device__ __noinline__ void review_escape(const Request& q,const Openings& pool,Work& w,Output& o,int cap) {
    if (!escape_needed(o) || escape_verified(o) || direct_escape(o) || o.certified.length ||
        can_advance(o.advance,o.baseline,o.compared_depth) || prefer_pressure(o) ||
        q.data.board.unknown || q.data.board.lights>=0 || rei_escape(q.data) || o.extra.draw_roots) return;
    const Input& p=q.data;
    const Board& start=p.board;
    AoOutcome* outcomes=w.escape.split;
    int used=0;
    for (int i=0;i<pool.count && used+2<=cap;++i) {
        MoveCode m=pool.items[i].first;
        if (m.kind==UNQUEUE || (m.kind==FLIP && p.free_flip) || free_load(start,m)) continue;
        // The root leader may rely on later doses. The no-item witness
        // remains valid even when that mixed plan survives longer.
        bool retreat=o.evade.safe_paid>=2 && uncertain_tail(o.evade) && same_move(m,o.evade.actions[0]);
        int j=w.root_winner[i];
        if (!retreat && (j<0 || !uncertain_tail(o.plans[j]) ||
            (m.kind!=FIRE && m.kind!=LEFT && m.kind!=RIGHT))) continue;
        AoExpansion x=reviewed_move(p,start,m,outcomes,used,cap);
        if (!ao_closed(x) || x.count!=x.groups || used+x.count>cap) continue;
        Events e=outcomes[0].events;
        bool safe=true;
        for (int k=0;k<x.count;++k) {
            const AoOutcome& a=outcomes[k];
            if (!quiet_successor(a,m) || unpaid(a.board,m) || finished(a.board)) { safe=false; break; }
            e.damage=lo(e.damage,a.events.damage);
            e.kills=lo(e.kills,a.events.kills);
            e.shields=lo(e.shields,a.events.shields);
        }
        if (!safe || !(retreat || e.damage || e.kills || e.shields)) continue;
        Plan r={}; r.root=i; r.first_progress=q.depth+1;
        record_move(r,outcomes[0].board,m,e,q.depth,true,move_equips(start,m),&p);
        close_plan(r,outcomes[0].board,1);
        r.safe_paid=r.checkpoint=1;
        if (x.count>1) { r.split=1; r.span=r.samples=x.count; }
        if (!r.length || (o.escape_prefix.length && r.progress<=o.escape_prefix.progress) ||
            !safe_replies(p,w.escape,x.count,used,cap,0)) continue;
        o.escape_prefix=r;
        o.selection.escape_branches=x.count;
        o.selection.escape_turns=2;
        o.selection.zero_intact=hi(o.selection.zero_intact,2);
    }
    o.attempts+=used; o.review+=used; o.transitions+=used;
    o.selection.escape_checks+=used;
}
// Shared by the forecast and the fresh post-item board. Do not assume
// that a one-turn rescue avoids a hit or has a deterministic outcome.
__device__ __noinline__ int rescue_step(const Request& q,const Board& after,MoveCode m,
                                        AoOutcome* scratch,int& used,int cap,Plan& r) {
    const Input& p=q.data;
    FindMove valid={m,false};
    legal(after,valid,m.kind==FLIP && !p.free_flip);
    if (!valid.found || used>=cap) return 0;
    AoExpansion x=reviewed_move(p,after,m,scratch,used,cap);
    if (!ao_closed(x)) return 0;
    const AoOutcome& paid=scratch[0];
    for (int k=0;k<x.count;++k) {
        const AoOutcome& a=scratch[k]; const Board& b=a.board;
        if ((a.flags&(AO_DEAD|AO_BOUNDARY)) || a.events.revived ||
            unpaid(b,m) || b.collected || b.unknown || b.consumptions!=int(r.potion!=0) ||
            finished(b) || !acceptable(b,m,a.events) ||
            a.events.lost!=paid.events.lost || a.events.hits!=paid.events.hits ||
            a.events.shield_breaks!=paid.events.shield_breaks ||
            b.units[0].hp!=paid.board.units[0].hp) return 0;
    }
    r.first_progress=q.depth+1;
    r.potion_healing=after.units[0].hp-p.board.units[0].hp;
    record_move(r,paid.board,m,paid.events,q.depth,x.count==1,move_equips(after,m),&p);
    close_plan(r,paid.board,1); r.checkpoint=1;
    if (x.count>1) { r.split=1; r.span=r.samples=x.count; }
    return r.length==1 && r.alive && r.covered==1 ? x.count:0;
}
__device__ __noinline__ void verify_urgent(const Request& q,const Openings* pools,Work& w,Output& o,int cap) {
    const Input& p=q.data;
    if (!w.allow_items || p.reserve_items || !o.selection.mixed_target || !lost_opening(o.baseline) ||
        o.local.length || o.certified.length || o.roots_truncated ||
        p.board.lights>=0 || rei_escape(p) || p.board.unknown || cap<4) return;
    AoOutcome* scratch=w.escape.split;
    if (!o.selection.immediate || o.baseline.split) {
        int checks=0;
        bool dead=all_openings_fatal(p,scratch,cap-4,checks);
        o.selection.lethal_checks+=checks;
        o.attempts+=checks; o.review+=checks; o.transitions+=checks;
        cap-=checks;
        if (!dead) return;
        o.selection.immediate=1;
    }
    if (!certain_lethal(o)) return;
    int used=0;
    // Inspect actual first moves. A distant loss or an extra item in the
    // winning rollout for this root cannot disqualify a one-dose rescue.
    for (int j=0;j<w.firsts && used+4<=cap;++j) {
        int root=w.jobs[j];
        if (root<MAX_FIRST || root>=DICE*MAX_FIRST) continue;
        int dose=root/MAX_FIRST, k=root%MAX_FIRST;
        if (k>=pools[dose].count) continue;
        MoveCode m=pools[dose].items[k].first;
        if (m.kind==UNQUEUE || (m.kind==FLIP && p.free_flip) || free_load(p.board,m)) continue;
        FindMove legal_zero={m,false};
        legal(p.board,legal_zero,m.kind==FLIP);
        if (!legal_zero.found) continue;
        AoExpansion item=ao_expand_item(p,p.board,dose,w.escape.next[0],1);
        ++used;
        if (!ao_closed(item)) continue;
        const Board& after=w.escape.next[0][0].board;
        Plan r={}; r.root=root; r.potion=dose;
        int n=rescue_step(q,after,m,scratch,used,cap,r);
        if (!n || used+n+1>cap || (o.local.length && compare_plan(r,o.local)<=0)) continue;
        // Recheck the same paid action without the item, including draws
        // that have a different support from those on the post-dose board.
        AoOutcome* plain=w.escape.next[1];
        AoExpansion z=reviewed_move(p,p.board,m,plain,used,cap);
        if (!ao_closed(z)) continue;
        bool dead=true;
        for (int k=0;k<z.count;++k) {
            const AoOutcome& a=plain[k];
            if (!(a.flags&AO_DEAD) || a.events.revived || unpaid(a.board,m) ||
                !acceptable(a.board,m,a.events)) dead=false;
        }
        if (!dead) continue;
        int replies=safe_replies(p,w.escape,n,used,cap,1);
        if (!replies) continue;
        o.local=r;
        o.selection.rescue_outcomes=replies;
    }
    o.selection.rescue_checks+=used;
    o.attempts+=used; o.review+=used; o.transitions+=used;
}
// An uncertain summon can invalidate a distant rollout without affecting
// already observable boss damage. Reconstruct only through the safe reply.
// Never transfer a win, loss, hit, or resource from the discarded tail.
__device__ __noinline__ void verify_pressure(const Request& q,Work& w,Output& o,int cap) {
    const Plan& a=o.pressure;
    if (o.certified.length || o.repeated || o.selection.bound ||
        !uncertain_tail(o.baseline) || !pressure_candidate(a) || a.boss_reply>cap ||
        q.data.board.lights>=0 || rei_escape(q.data)) return;
    const Input& p=q.data;
    Board b=p.board;
    Plan r={}; r.alive=1; r.root=a.root; r.first_progress=q.depth+1;
    AoOutcome* scratch=w.escape.split;
    for (int k=0;k<a.boss_reply;++k) {
        MoveCode m=a.actions[k];
        if (a.before[k] || m.kind==UNQUEUE) return;
        FindMove valid={m,false};
        legal(b,valid,m.kind==FLIP && can_open_flip(p,b));
        if (!valid.found) return;
        AoExpansion x=ao_expand(p,b,m,scratch,1);
        ++o.attempts; ++o.review; ++o.transitions; ++o.selection.pressure_checks;
        if (!ao_closed(x) || !quiet_successor(*scratch,m) || finished(scratch->board)) return;
        int equips=move_equips(b,m);
        b=scratch->board;
        record_move(r,b,m,scratch->events,q.depth,true,equips,&p);
    }
    r.checkpoint=1;
    close_plan(r,b,r.turns);
    if (boss_window(r) && r.safe_paid==r.turns && r.boss_reply==r.length &&
        r.boss_damage>=a.boss_damage && r.boss_at==a.boss_at) o.pressure=r;
}
extern "C" __global__ void v8_schedule(const Request* req,const Openings* pools,Work* w,Output* o,int phase) {
    if (blockIdx.x || threadIdx.x>=reduction_width()) return;
    if (phase==REVIEW) {
        if (!threadIdx.x) prepare_escape(*req,*w,*o);
        __syncthreads();
        for (int j=threadIdx.x;j<w->escape.branches;j+=reduction_width())
            check_escape(req->data,w->escape,j);
        __syncthreads();
        if (!threadIdx.x) {
            finish_escape(*w,*o);
            int cap=lo(384,(w->limit-o->attempts-w->dice_budget)/2);
            if (req->adaptive && !o->selection.stop && cap>0) {
                if (lost_opening(o->baseline)) verify_urgent(*req,pools,*w,*o,cap);
                else {
                    if (o->pressure.length && !o->pressure.alive) verify_pressure(*req,*w,*o,cap);
                    review_escape(*req,pools[0],*w,*o,cap-o->selection.pressure_checks);
                }
            }
        }
    }
    if (threadIdx.x) return;
    w->phase=phase;
    w->n=w->extra=0;
    if (o->selection.stop || !w->focus_n || w->best<0) return;
    if (o->certified.length && !o->certified.uses && command_count(o->certified)==1 &&
        !protected_shields(o->certified)) return;
    const int left=lo(ROUTES,hi(0,w->limit-o->attempts-w->dice_budget));
    if (phase==REVIEW) {
        o->finalists=w->focus_n;
        if (!w->pairs && !w->combos && !w->allow_items) return;
        // Divide the remaining lanes between matched reviews and deeper
        // comparisons. Reserve whole sets of finalists, including reveals.
        int group=0;
        for (int k=0;k<w->focus_n;++k) group+=hi(1,o->plans[w->focus[k]].span);
        int reserve=needs_continuation(*w,*o) ? (left/2/group)*group : 0;
        w->more=reserve>0;
        w->base_cap=left-reserve;
    } else {
        // Recheck after the review. A finished or observation-limited
        // group releases its unused lanes to the common breadth pass.
        if (!w->more || !left || !needs_continuation(*w,*o)) return;
        w->goal=MAIN_LIMIT;
        w->base_cap=left;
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
    // Give each finalist the same seeds and trial count.
    int trials=hi(0,cap-reserve)/w->focus_n;
    if (w->sato_draw || req->data.intent_pools) {
        int cost=0;
        for (int k=0;k<w->focus_n;++k) cost+=hi(1,o->plans[w->focus[k]].span);
        // Account for all outcomes of each immediate reveal.
        if (cost>w->focus_n) trials=cap/cost;
    }
    w->n=trials*w->focus_n;
    if (phase==REVIEW) {
        // A rejected continuation has already spent its replay slots.
        // Keep that charge when the ordinary review batch is scheduled.
        o->review+=w->n;
        o->min_reviews=o->max_reviews=trials;
        o->rechecked=trials ? w->focus_n : 0;
    } else o->extension=w->n;
}
// Change one observed dose without carrying the outcome or value of the
// original plan. Regenerate the suffix if the change invalidates an action.
__device__ bool edit_dose(const Plan& old,Plan& dst,int ordinal,bool later,int& changed) {
    dst=old;
    const int end=old.split?old.split:old.length;
    int item=0;
    changed=0;
    if (old.potion && ordinal--==0) {
        item=old.potion;
        dst.potion=dst.before[0]&15;
        dst.before[0]>>=5;
    } else {
        for (int k=0;k<end && !item;++k) {
            unsigned code=old.before[k];
            for (int j=0;code;++j,code>>=5) if (ordinal--==0) {
                item=code&15; changed=k;
                unsigned lower=(1u<<(5*j))-1u;
                dst.before[k]=(old.before[k]&lower)|((code>>5)<<(5*j));
                break;
            }
        }
    }
    if (!item || item==DICE) return false;
    if (later) {
        // A second dose at this same decision is not a delay.
        if (changed+1>=end || dst.before[changed+1]>>25) return false;
        dst.before[changed+1]=(dst.before[changed+1]<<5)|item;
    }
    return true;
}
__device__ int match_opening(const Openings* pools,const Plan& a) {
    const Openings& pool=pools[a.potion];
    for (int j=0;j<pool.count;++j)
        if (same_move(a.actions[0],pool.items[j].first)) return a.potion*MAX_FIRST+j;
    return -1;
}
__device__ void focus_line(const Request* req,const Openings* pools,Work* w,Output* o,int id,bool grouped) {
    int k=id%w->focus_n, trial=id/w->focus_n;
    bool deep=w->phase==EXTEND;
    bool inherit=deep && trial>0 && trial%5!=4 && w->n_prefix[k]>0;
    int ordinal=trial-1-(trial+1)/5;
    int parent=inherit ? w->extension_pool[k][ordinal%w->n_prefix[k]] : w->focus[k];
    const Plan& anchor=o->plans[parent];
    unsigned seed=policy_seed(trial,w->phase);
    int available=anchor.split?anchor.split:anchor.length;
    // Branch before the cutoff to check for delayed threats.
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
    // Preserve the original anchor in trial zero and vary repeated greedy trials.
    if (trial && !deep && !w->more && !w->combos && !anchor.split && available>1) {
        bool repeated=greedy && !req->data.board.drop_count;
        // Align greedy trials across finalists.
        for (int j=0;repeated && j<w->focus_n;++j) {
            const Plan& z=o->plans[w->focus[j]];
            repeated=trial>pools[z.potion].items[z.root%MAX_FIRST].seconds+9;
        }
        if (forced==available || repeated) {
            forced=1+(int)((seed^(seed>>16))%(unsigned)(available-1));
            greedy=false;
        }
    }
    Plan edit;
    int changed=0, root=anchor.root;
    bool later=!(trial&1);
    bool revise=!deep && trial>0 && trial<=2*anchor.uses &&
                edit_dose(anchor,edit,(trial-1)/2,later,changed);
    if (revise) {
        root=match_opening(pools,edit);
        if (root<0) {
            // The omitted CoolUp may have been needed to load this tile.
            int count=pools[edit.potion].count;
            if (!count) { root=anchor.root; revise=false; }
            else root=edit.potion*MAX_FIRST+(int)(seed%(unsigned)count);
        }
        if (revise) { second=-1; greedy=true; forced=lo(available,changed+1+later); }
    }
    Lane f;
    start_line(req->data,f,root,second,seed,w->phase,greedy,w->goal);
    if (!w->allow_items || revise || (!anchor.uses && !(trial%2))) f.item_mode=0;
    if (deep && id>=128) f.stage=PRIMARY;
    advance_line(req->data,pools,f,w->goal,w->goal,revise?&edit:&anchor,forced,!revise,w,grouped,
                 o->certified.length?&o->certified:nullptr);
#if defined(__CUDA_ARCH__)
    if (grouped && threadIdx.x%REVIEW_WIDTH) return;
#endif
    if (revise) atomicAdd(later?&o->selection.delays:&o->selection.omissions,1);
    atomicAdd(&o->transitions,f.trials);
    store_rollout(req->data,*w,*o,f,id);
}
extern "C" __global__ void v8_focus(const Request* req,const Openings* pools,Work* w,Output* o) {
    int id=blockIdx.x*blockDim.x+threadIdx.x;
#if defined(__CUDA_ARCH__)
    if (cooperative(w->n)) {
        for (int lane=id;lane<w->n*REVIEW_WIDTH;lane+=gridDim.x*blockDim.x)
            focus_line(req,pools,w,o,lane/REVIEW_WIDTH,true);
        return;
    }
#endif
    if (id<w->n) focus_line(req,pools,w,o,id,false);
}
__device__ bool charge_review(Output& o,bool sibling);
__device__ __noinline__ bool replay_steps(const Request& q, const Work& w, Output& o, Plan& r,
                                            bool chain,bool group,int scenario) {
    const Input& p=q.data;
    Board b=p.board;
    const Plan& hint=w.prior;
    b.scenario=scenario;
    r.scenario_index=scenario;
    int depth=hi(o.compared_depth,lo(MAIN_LIMIT,hint.horizon));
    r.alive=1; r.root=w.prior_root; r.first_progress=depth+1;
    // Revalidate the actual remaining witness. Appending a greedy new
    // command at the far edge can manufacture a loss, even when the
    // guaranteed hit is only one step away. The normal search checks the
    // new horizon independently and wins ties when equally fast.
    for (int k=0;k<hint.length && !finished(b);++k) {
        bool flip=k ? !p.free_flip || r.actions[k-1].kind!=FLIP || kick_in_reach(p,b) : can_open_flip(p,b);
        if (hint.before[k]) return false;
        MoveCode m=hint.actions[k];
        FindMove check={m,false}; legal(b,check,flip);
        if (!check.found) return false;
        int equips=move_equips(b,m);
        Events ev={}; step(p,b,m,ev); ++o.risk.replayed;
        if (!acceptable(b,m,ev) || b.chance_count>(group?1:0) || b.sampled || b.latent ||
            b.lights_guessed || b.uncertain_loot || b.consumptions ||
            (b.unknown&~(b.wave_landed?65:64)) || ev.hits || ev.lost || ev.revived) return false;
        if (chain && (ev.shield_breaks || b.collected || (b.unknown&~(b.wave_landed?1:0)))) return false;
        if (group && (b.unknown || b.rejected || b.wave_landed ||
            (k+1<hint.split ? b.chance_count!=0 :
                b.chance_count!=1 || b.scenario || b.first_span!=hint.span || b.chance_span!=hint.span)))
            return false;
        record_move(r,b,m,ev,depth,true,equips,&p);
        if (chain && !group && hint.safe_paid && r.turns==hint.safe_paid) break;
    }
    if (r.length!=hint.length && !(chain && !group && hint.safe_paid && r.turns==hint.safe_paid))
        return false;
    r.checkpoint=!finished(b) && (hint.checkpoint || r.turns<o.compared_depth);
    // close_plan rejects a nonterminal route shorter than its requested
    // horizon. Check this witness against its actual verified length only.
    close_plan(r,b,finished(b) ? depth : r.turns);
    r.observed_draws=b.draws;
    return r.length>0;
}
// Revalidate one independent suffix after rollouts. This candidate does
// not have to survive beam pruning, prefix deduplication or a longer
// item-free control. Pay from this request's ordinary review allocation.
__device__ __noinline__ void replay_progress(const Request& q,Work& w,Output& o,bool chain=false) {
    Selection& s=o.selection;
    const Plan& hint=w.prior;
    bool terminal=chain && hint.complete;
    if (!s.bound && !terminal) return;
    if (!w.matched || q.hint.length || hint.potion || w.prior_root<0 ||
        w.prior_root>=MAX_FIRST || hint.length<=0 || hint.length>ACTIONS) { s.replay_status=-1;return; }
    if (o.attempts+w.dice_budget>=o.budget || !charge_review(o,false)) {
        s.replay_status=-2;return;
    }
    s.replay_status=-3;
    Plan r={};
    if (!replay_steps(q,w,o,r,chain,false,0)) return;
    if (o.extra.draw_roots) attach_draw(w,r);
    if (!safe_advance(r,o.compared_depth) || (s.bound && r.arrival>s.bound)) return;
    if (chain && (!checked_reply(r) || (terminal && !r.complete))) return;
    r.continued=1;
    if (s.bound) s.bound=r.arrival;
    s.replay_status=1;
    // A longer, verified suffix can still witness an earlier hit. The
    // control, however, must retain its common comparison horizon.
    if (advance_better(r,o.advance,o.compared_depth)) o.advance=r;
    offer(o,r);
}
// Retain a separate item-free control that starts with the same commands
// through the decision preceding the dose. Only an already authorized,
// single, held dose on a fully observed clean finish may use this shortcut.
__device__ int planned_dose(const Plan& p) {
    if (!p.length || p.length>ACTIONS || p.uses!=1 || p.potion || p.split || p.boundary ||
        p.model_unknown || p.collected || !clean_win(p) || !checked_reply(p)) return 0;
    int when=0;
    for (int k=0;k<p.length;++k) if (p.before[k]) {
        if (!k || when || p.before[k]>=DICE) return 0;
        when=k;
    }
    return when;
}
__device__ __noinline__ void publish_line(const Request& q,const Output& o,Journal& h) {
    const Plan& p=o.best;
    h.control.length=0;
    h.pressure=o.selection.advancing==3;
    h.potion_count=p.potion && p.potion<DICE ? (q.held_count>>((p.potion-1)*4))&15 : 0;
    bool rescue=p.checkpoint && o.selection.reason==LOCAL_SURVIVAL;
    if (!o.staged || !p.length || !p.alive || (!rescue && !makes_progress(p) && !after_dose(p))) {
        h.previous.length=0;
        return;
    }
    h.previous=p;
    if (!q.adaptive || q.data.reserve_items || o.selection.reason<PREVENT_DAMAGE ||
        o.selection.reason>PREVENT_REVIVAL) return;
    int when=planned_dose(p);
    if (!when || !q.data.board.stock[p.before[when]]) return;
    // Select before checking eligibility. Never discard a better zero-use
    // control just because a worse control would justify the item.
    int best=-1;
    for (int i=0;i<o.count;++i) {
        const Plan& z=o.plans[i];
        if (z.uses || z.length<=when || !same_prefix(z,p,when)) continue;
        if (best<0 || control_better(z,o.plans[best],o.compared_depth)) best=i;
    }
    const Plan& z=(o.baseline.length>when && same_prefix(o.baseline,p,when) &&
        (best<0 || control_better(o.baseline,o.plans[best],o.compared_depth))) ?
        o.baseline : (best<0 ? p : o.plans[best]);
    if (z.uses || z.potion || z.split || z.boundary || z.model_unknown || z.collected ||
        z.sampled_events || z.reply_partial || z.response || z.light_cost ||
        (!z.complete && z.alive) || clean_win(z) || z.turns>q.depth ||
        protected_cost(z)<HIT_UNIT) return;
    h.control=z;
    h.control_reason=o.selection.reason;
}

// Replay against the live snapshot. Removing the planned item must make
// this exact line illegal or unsafe. Uncertainty is not evidence of need.
enum ReplayKind { REPLAY_CONTROL, REPLAY_DOSE, REPLAY_OMISSION };
__device__ __noinline__ bool replay_pair_line(const Request& q,const Plan& hint,Plan& r,
                                              Output& o,int mode) {
    if (hint.length<1 || hint.length>ACTIONS || !charge_review(o,false)) return false;
    const Input& p=q.data;
    Board b=p.board;
    r={}; r.alive=1; r.first_progress=q.depth+1;
    for (int k=0;k<hint.length;++k) {
        if (finished(b) || r.turns>=q.depth) return false;
        unsigned item=k ? hint.before[k] : hint.potion;
        if (item && mode!=REPLAY_OMISSION) {
            if (mode!=REPLAY_DOSE || item>=DICE || b.consumptions ||
                !usable_potion(p,b,item) || b.units[0].ice || b.units[0].stun) return false;
            if (!k) {
                if (!can_change_board(p,item)) return false;
                r.potion=item;
                potion(p,b,item);
                r.potion_healing=b.units[0].hp-p.board.units[0].hp;
            } else if (!take_item(p,b,r,item)) return false;
            if (b.invalid || b.consumptions!=1 || b.unknown || b.collected) return false;
        }
        MoveCode m=hint.actions[k];
        bool flip=k ? !p.free_flip || r.actions[k-1].kind!=FLIP || kick_in_reach(p,b) : can_open_flip(p,b);
        FindMove check={m,false}; legal(b,check,flip);
        if (!check.found) return mode==REPLAY_OMISSION;
        int equips=move_equips(b,m);
        Events ev={}; step(p,b,m,ev); ++o.risk.replayed;
        if (!acceptable(b,m,ev) || b.chance_count || b.sampled || b.latent || b.rejected ||
            b.lights_guessed || b.uncertain_loot || b.unknown || b.wave_landed || b.collected) return false;
        if (mode==REPLAY_OMISSION && (ev.hits || ev.lost || ev.revived || b.units[0].hp<=0)) return true;
        record_move(r,b,m,ev,q.depth,true,equips,&p);
    }
    if (mode==REPLAY_OMISSION) return false;
    close_plan(r,b,q.depth);
    if (r.length!=hint.length || (!r.complete && r.alive)) return false;
    if (mode==REPLAY_CONTROL) return !r.uses && !clean_win(r);
    return r.uses==1 && clean_win(r) && checked_reply(r);
}
__device__ __noinline__ bool follow_dose(const Request& q,Work& w,Output& o) {
    if (q.data.reserve_items || q.budget<4) return false;
    Plan z={}, a={}, omit={};
    o.selection.replay_status=-3;
    if (!replay_pair_line(q,w.control,z,o,REPLAY_CONTROL) ||
        !replay_pair_line(q,w.prior,a,o,REPLAY_DOSE)) return false;
    ++o.selection.omissions;
    if (!replay_pair_line(q,w.prior,omit,o,REPLAY_OMISSION)) return false;
    o.baseline=z;
    int allowed=permission(o,a);
    if (!allowed || allowed!=w.control_reason) {
        o.baseline={};
        return false;
    }
    a.continued=1;
    offer(o,a);
    select_policy(o);
    o.plans[0]=a; o.plans[1]=z;
    o.count=2; o.safe_groups=1;
    o.selection.stop=FOLLOW_DOSE;
    o.selection.replay_status=1;
    o.first_covered=a.potion || !same_move(a.actions[0],z.actions[0]) ? 2:1;
    o.potions_covered=1 | (1<<a.potion);
    o.peak_depth=hi(a.turns,z.turns);
    return true;
}
// Replay one common, legal response against every possible first reveal.
// If a sibling needs a different response, do a fresh search. Never send
// a stored post-draw move. A new observation ends the sequence.
__device__ __noinline__ bool follow_boss(const Request& q,Work& w,Output& o) {
    const Plan& hint=w.prior;
    int n=hint.split ? hint.span:1;
    if (!hint.boss_damage || hint.potion || hint.length<2 || hint.length>ACTIONS ||
        hint.split<0 || hint.split>hint.length || n<1 || n>(UNITS-1)*(UNITS-1) ||
        o.attempts+n>=q.budget) return false;
    o.selection.replay_status=-3;
    Plan chosen={};
    for (int k=0;k<n;++k) {
        if (!charge_review(o,false)) return false;
        Plan r={};
        if (!replay_steps(q,w,o,r,true,hint.split!=0,k) || !r.checkpoint ||
            !r.alive || !checked_reply(r) || r.model_unknown || r.split!=hint.split ||
            r.boss_at!=hint.boss_at || r.boss_damage<hint.boss_damage ||
            r.boss_reply!=r.length || r.safe_paid!=r.turns || !r.arrival) return false;
        if (!k) chosen=r;
        else {
            if (r.turns!=chosen.turns || r.length!=chosen.length ||
                !same_prefix(r,chosen,r.length)) return false;
            chosen.boss_damage=lo(chosen.boss_damage,r.boss_damage);
            chosen.urgent|=r.urgent;
            chosen.boss_threat|=r.boss_threat;
            chosen.arrival=hi(chosen.arrival,r.arrival);
            chosen.first_kill=chosen.first_kill && r.first_kill ?
                hi(chosen.first_kill,r.first_kill):0;
        }
    }
    chosen.samples=n;
    if (!boss_window(chosen)) return false;
    chosen.continued=1;
    o.selection.bound=hint.boss_at;
    o.selection.replay_status=1;
    o.selection.stop=FOLLOW_BOSS;
    o.selection.advancing=3;
    o.best=o.pressure=chosen;
    return true;
}
// Run before any opening is scored. The caller and Journal both checked
// continuity. Only the previously selected deterministic line is interpreted.
// A failed validation is counted once and falls through to normal planning.
extern "C" __global__ void v8_follow(const Request* q,const Openings* pools,Work* w,Output* o) {
    if (blockIdx.x || threadIdx.x || !q->follow || !q->adaptive || q->reset ||
        q->force_progress || q->hint.length || q->seq<0 || q->budget<2 || !w->matched ||
        w->repeat || !w->prior.length || (!w->prior.arrival && !w->prior.complete && !w->control.length && !w->prior.safe_paid && !w->rescue_span) ||
        q->data.board.lights>=0 || rei_escape(q->data) || q->data.board.unknown) return;
    if (w->control.length) {
        o->budget=q->budget;
        o->compared_depth=q->depth;
        if (!follow_dose(*q,*w,*o)) return;
        o->first_available=pools[0].count;
        w->following=1;
        return;
    }
    int root=0;
    const Openings& list=pools[0];
    while (root<list.count && !same_move(list.items[root].first,w->prior.actions[0])) ++root;
    if (root==list.count) return;
    w->prior_root=root;
    w->dice_budget=0;
    o->budget=q->budget;
    o->compared_depth=q->depth;
    if (w->rescue_span) {
        if (w->rescue_span>=q->budget || w->prior.length!=1) return;
        Plan r={}; r.root=root;
        int used=0;
        int n=rescue_step(*q,q->data.board,w->prior.actions[0],w->escape.split,used,w->rescue_span,r);
        o->attempts+=used; o->review+=used; o->transitions+=used;
        o->selection.replay_status=-3;
        if (n!=w->rescue_span || r.first_lost!=w->prior.first_lost) return;
        r.continued=1;
        o->selection.stop=FOLLOW_RESCUE;
        o->selection.replay_status=1;
        o->best=o->baseline=r;
    } else if (w->prior.boss_damage) {
        if (!follow_boss(*q,*w,*o)) return;
    } else {
        o->selection.bound=w->prior.safe_paid ?
            w->prior.safe_paid*TURN_COST+w->prior.length:w->prior.arrival;
        replay_progress(*q,*w,*o,true);
        if (o->selection.replay_status!=1) return;
        o->selection.stop=FOLLOW_SEQUENCE;
        o->best=o->advance;
    }
    w->following=1;
    o->first_available=list.count;
    o->first_covered=1;
    o->potions_covered=1;
    o->plans[0]=o->best;
    o->count=1; o->safe_groups=unhurt(o->best) && !o->best.shield_breaks;
    o->peak_depth=o->best.turns;
}
extern "C" __global__ void v8_choose(const Request* req,Work* w,Output* o) {
    if (blockIdx.x || threadIdx.x) return;
    if (o->compared_depth!=req->depth) {
        // An extension needs a fresh control at the same horizon.
        bool matched=false;
        for (int j=0;j<o->count;++j) {
            const Plan& z=o->plans[j];
            if (!z.uses && z.horizon==o->compared_depth && covers(z,o->compared_depth)) {
                matched=true; break;
            }
        }
        if (!matched) o->compared_depth=req->depth;
        o->baseline.length=o->relief.length=o->advance.length=o->evade.length=0;
        o->covered_escape.length=0;
        if (!o->local.checkpoint) o->local.length=0;
        if (!o->pressure.checkpoint) o->pressure.length=0;
        for (int k=0;k<=MAIN_LIMIT;++k) o->by_window[k].length=0;
        for (int j=0;j<o->count;++j) offer(*o,o->plans[j]);
        if (o->certified.length) offer(*o,o->certified);
    }
    if (w->best>=0) o->best=o->plans[w->best];
    if (w->runner>=0) o->runner=o->plans[w->runner];
    if (!o->selection.replay_status) replay_progress(*req,*w,*o);
    select_policy(*o);
    if (w->dice_budget && !o->best.alive) o->dice_trials=w->dice_budget;
}
__device__ __noinline__ void rescue_sans_item(const Input& p,const Openings* pools,Output& o);
// Check whether the final hit opens a threat on the next turn.
enum ExtraCause { X_LOSS=1, X_SHIELD=2, X_EDGE=4, X_REPEAT=8, X_ELITES=16, X_KOWA=32, X_DRIFT=64, X_REPLY=128, X_LIGHT=256 };
enum { ELITE_MASK=QUICK|DOUBLE_ELITE|HEAVY_ELITE|REACTIVE|CORRUPTED_ELITE };
__device__ __noinline__ int cutoff_reply(const Input& p,const Plan& a,ExtraReport& x) {
    if (!unhurt(a) || a.complete || a.boundary || a.split || a.model_unknown ||
        a.shield_breaks || !a.length || a.potion==DICE) return 0;
    Board b=p.board;
    potion(p,b,a.potion);
    for (int k=0;k<a.length;++k) {
        for (unsigned doses=a.before[k];doses;doses>>=5) potion(p,b,doses&15);
        if (b.invalid || b.chance_count || b.unknown) return 0;
        Events ev={};
        step(p,b,a.actions[k],ev); ++x.checked;
        if (b.invalid || b.chance_count || b.unknown || finished(b) || ev.hits || ev.lost || ev.revived) return 0;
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
    // Count the hit even if net damage is zero.
    return best;
}
// Choose responses per visible layout while sharing the prefix before the reveal.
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
// Fix the first command, enumerate draws, then minimize response cost for each draw.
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
__device__ void flag_extra(const Request& req,const Work& w,Output& o) {
    const Plan& a=o.best; ExtraReport& x=o.extra;
    if (!a.length || !w.firsts || a.potion==DICE) return;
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
    bool damaged=a.hits || protected_cost(a)>=HIT_UNIT;
    bool exposed=a.urgent && !a.complete && !a.boundary;
    bool late=!a.complete && !a.boundary && (!makes_progress(a) || a.first_progress+1>=a.turns);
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
            ++x.light_partial;
        } else if (risk>0) {
            x.flags|=X_LIGHT;
            x.cutoff=(risk/HEALTH_UNIT)&1023;
            x.reply_shield=risk&255;
        }
    }
    if (w.window && !a.complete && !a.boundary && progress_turn(a)>w.window)
        x.flags|=X_DRIFT;
    if (exposed && (late || kowa || ready)) {
        x.cutoff=cutoff_reply(p,a,x);
        if (x.cutoff) x.flags|=X_REPLY;
    }
    if (!x.flags) return;
    x.next_due=w.due;
}
// Reuse matching suffixes and recompute their costs on the next board.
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
        if (!o->selection.stop) flag_extra(*q,*w,*o);
        o->extra.first_budget=o->budget;
        o->extra.first_attempts=o->attempts;
        if (q->seq>=0) remember_siblings(*o,*h);
    }
}
// The old suffix is only a hint. Check the full current pool for an equally
// safe line that meets its progress turn, or the earliest feasible setup.
__device__ void respect_window(Output& o) {
    HybridReport& h=o.hybrid;
    const Plan& old=o.best;
    int due=progress_window(h);
    if (safe_advance(old,o.compared_depth)) return;
    if (!due || old.complete || old.clear || !old.alive || !old.length ||
        old.potion==DICE || progress_turn(old)<=due) return;
    bool hard=due==1;
    int index=-1,soon=progress_turn(old);
    for (int i=0;i<o.count;++i) {
        const Plan& a=o.plans[i];
        int first=progress_turn(a);
        if (first>=progress_turn(old) || !a.length || !a.alive || a.potion==DICE ||
            a.reply_partial || (a.split && (!a.span || a.samples<a.span)) ||
            (a.model_unknown&~(old.model_unknown|64)) ||
            (!a.complete && !a.boundary && a.horizon<old.horizon)) continue;
        if (a.revived>old.revived || a.hits>old.hits || a.lost>old.lost ||
            a.first_revived>old.first_revived || a.first_hits>old.first_hits ||
            a.first_lost>old.first_lost || a.first_shield_breaks>old.first_shield_breaks ||
            a.uses>old.uses || compare_chance(a,old)<0 || compare_replies(a,old)<0 ||
            protected_cost(a)>protected_cost(old) || a.shield_breaks>old.shield_breaks ||
            (old.boundary && !a.boundary && !a.complete) ||
            (old.split && (!old.span || old.samples<old.span) && !a.complete && !a.boundary)) continue;
        if (index<0 || (soon>due && first<soon) ||
            ((first==soon || (first<=due && soon<=due)) && compare_plan(a,o.plans[index])>0)) {
            index=i; soon=first;
        }
    }
    if (index>=0) {
        o.runner=o.best; o.best=o.plans[index];
        h.stalled_guard=hard?3:2;
    } else if (hard) h.stalled_guard=4;
}
// Only the first command is actionable. The rest is an advisory forecast.
__device__ bool legal_commitment(const Input& p,const Output& o) {
    const Plan& a=o.best;
    if (a.potion==DICE) return o.selection.reason==REROLL_SURVIVAL && a.uses==1 &&
        !a.length && p.board.stock[DICE]>0 && !p.reserve_items;
    if (a.length<1 || a.length>ACTIONS || a.potion<0 || a.potion>=DICE ||
        (a.uses ? permission(o,a)!=o.selection.reason || !o.selection.reason : o.selection.reason)) return false;
    if (a.potion) return a.uses && can_change_board(p,a.potion);
    if (a.before[0]) return false;
    FindMove v={a.actions[0],false};
    legal(p.board,v,can_open_flip(p,p.board));
    return v.found;
}
// Every path publishes through the same ordering and inventory guard.
__device__ void publish_choice(const Request& q,const Openings* pools,Output& o,Journal* h) {
    if (o.selection.reason!=REROLL_SURVIVAL && !o.selection.stop && o.selection.advancing<2) {
        if (!o.best.uses) respect_window(o);
        prefer_plain_turn(q.data,pools,o.best);
    }
    o.staged=legal_commitment(q.data,o);
    if (q.seq>=0) publish_line(q,o,*h);
}
extern "C" __global__ void v8_end(const Request* req,const Openings* pools,Output* o,Journal* history) {
    if (blockIdx.x || threadIdx.x) return;
    o->attempts+=o->dice_checked;
    o->dice_trials=o->dice_checked;
    if (o->selection.reason!=REROLL_SURVIVAL) {
        select_policy(*o);
        // The emergency check already replayed this exact omission.
        if (o->best.uses && !o->best.checkpoint && o->selection.stop!=FOLLOW_DOSE) {
            rescue_sans_item(req->data,pools,*o);
            select_policy(*o);
        }
    }
    publish_choice(*req,pools,*o,history);
}

// Reuse both frontier buffers and verify each command prefix before selection.
enum RiskCause {
    R_LOSS=1, R_SHIELD=2, R_LETHAL=4, R_CUTOFF=8, R_NOW=16,
    R_USE=32, R_LOW=64, R_KNOWN=128, R_IWAO=256
};
// Check an alternate continuation only after the first hidden draw.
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
// A missing witness leaves the response unresolved.
__device__ __noinline__ bool iwao_response(const Input& p,const Board& at_draw,int& tried) {
    const Unit& u=at_draw.units[1];
    if (at_draw.count!=2 || u.kind!=IWAO || u.count || u.action!=LOAD ||
        !named(p,u.next,U_SPEAR) || at_draw.unknown!=256) return false;
    // Skip all suffixes of a rejected prefix.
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
    // Preserve visible threats when later attacks are unknown.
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
__device__ bool rescue_better(const Plan& a,const Plan& b) {
    return a.length && (!b.length || compare_plan(a,b)>0);
}
// Recheck a fixed sequence with its original inventory and outcome support.
__device__ bool charge_review(Output& o,bool sibling=false) {
    if (o.attempts>=o.budget) return false;
    ++o.attempts;
    if (sibling) ++o.siblings; else ++o.review;
    return true;
}
__device__ __noinline__ int verify_no_items(const Input& p,Output& o,int root) {
    const Plan& old=o.best;
    int expected_mass=old.mass;
    // Verify the replacement without relying on an unobserved pickup.
    if (old.model_unknown==64 && old.trade && old.collected==1 &&
        old.pickup_at && old.pickup_type>0 && old.pickup_type<=DICE &&
        p.board.bag_count==p.board.bag_slots && p.board.drop_count==1 &&
        p.board.drops[0]==((old.pickup_type<<4)|old.pickup_cell) &&
        !old.mass && !old.clean_mass && old.enemy_mass>0)
        expected_mass=old.enemy_mass;
    else if (old.model_unknown) return -2;
    if (!clean_win(old) || !old.uses || !old.split || old.split>old.length ||
        !old.length || old.length>ACTIONS || old.potion==DICE || old.boundary ||
        old.response || old.light_cost || old.hidden_retries ||
        old.span<2 || old.span>12 || old.samples!=old.span || expected_mass<=0 ||
        old.mass!=old.clean_mass || old.length*old.span>120 ||
        old.horizon<1 || old.horizon>DEPTH || root<0 || root>=MAX_FIRST) return -2;
    for (int i=0;i<old.length;++i)
        for (unsigned d=old.before[i];d;d>>=5) if ((d&15)==DICE) return -2;
    Plan worst={};
    int total=0, max_shields=0, max_turns=0, max_equips=0;
    long long weighted_score=0;
    if (old.span>o.budget-o.attempts) return -5;
    for (int index=0;index<old.span;++index) {
        if (!charge_review(o,index>0)) return -5;
        Board b=p.board;
        if (b.chance_count || b.scenario || b.stream || b.latent || b.invalid) return -2;
        b.scenario=index;
        Plan r={};
        r.root=root; r.alive=1; r.scenario_index=index; r.first_progress=old.horizon+1;
        for (int k=0;k<old.length;++k) {
            MoveCode m=old.actions[k];
            bool paid=m.kind!=UNQUEUE && !(p.free_flip && m.kind==FLIP) && !free_load(b,m);
            if (finished(b) || r.turns>=old.horizon || ao_incomplete(p,b,paid) ||
                (!paid && b.special==SHARP_TURN && m.kind==FLIP)) return -2;
            FindMove v={m,false};
            legal(b,v,k ? !p.free_flip || old.actions[k-1].kind!=FLIP || kick_in_reach(p,b) : can_open_flip(p,b));
            if (!v.found) return -2;
            Events e={};
            const int equips=move_equips(b,m);
            step(p,b,m,e); ++o.risk.replayed;
            if (!acceptable(b,m,e) || e.hits || e.lost || e.revived || b.units[0].hp<=0 ||
                b.unknown || b.latent || b.rejected || b.sampled || b.lights_guessed ||
                b.wave_landed || b.uncertain_loot || b.consumptions ||
                (!finished(b) && ao_pending_draw(p,b,!unpaid(b,m)))) return -2;
            if (k+1<old.split ? b.chance_count!=0 :
                (b.chance_count!=1 || b.scenario || b.first_span!=old.span || b.chance_span!=old.span))
                return -2;
            record_move(r,b,m,e,old.horizon,true,equips,&p);
        }
        close_plan(r,b,old.horizon);
        if (!r.length || !b.won || !solved_unhurt(r) || r.split!=old.split || r.span!=old.span ||
            r.length!=old.length || r.uses || r.turns>old.horizon) return -2;
        r.observed_draws=b.draws;
        const int weight=r.draw_mass ? r.draw_mass : 1;
        if (weight<=0 || total>2147483647-weight || (!!r.draw_mass!=!!old.enemy_mass) ||
            (!r.draw_mass && !(p.chilling_combo || p.curse_combo))) return -2;
        total+=weight;
        weighted_score+=(long long)r.score*weight;
        max_shields=hi(max_shields,r.shield_breaks);
        max_turns=hi(max_turns,r.turns);
        max_equips=hi(max_equips,equip_count(r));
        // Clear temporary outcome fields before comparing leaves.
        r.clean_mass=r.hit_mass=0;
        if (!index || compare_plan(r,worst,LEAF_ORDER)<0) worst=r;
    }
    if (total!=expected_mass) return -2;
    worst.samples=old.span;
    worst.mass=worst.clean_mass=total;
    worst.shield_breaks=max_shields; worst.turns=max_turns;
    worst.policy_equips=max_equips; worst.policy_commands=worst.length;
    if (old.enemy_mass) {
        worst.enemy_mass=total;
        worst.score=(int)((3LL*worst.score+weighted_score/total)/4);
    }
    if (!clean_win(worst) || compare_cost(worst,old)<=0) return -2;
    offer(o,worst);
    select_policy(o);
    return 1;
}
__device__ __noinline__ int recheck_dose(const Input& p,const Openings* pools,Output& o,
                                           const Plan& old,int ordinal,bool later) {
    Plan hint;
    int changed=0;
    if (ordinal<0) {
        hint=old; hint.potion=0;
        for (int k=0;k<hint.length;++k) hint.before[k]=0;
    } else if (!edit_dose(old,hint,ordinal,later,changed)) return -1;
    int root=match_opening(pools,hint);
    if (root<0 && (!hint.potion || !hint.before[0])) return -1;
    if (root<0) root=hint.potion*MAX_FIRST;
    if (!charge_review(o)) return -5;
    if (later) ++o.selection.delays; else ++o.selection.omissions;
    Board b=p.board; Plan r={};
    r.root=root; r.potion=hint.potion; r.alive=1; r.first_progress=old.horizon+1;
    potion(p,b,hint.potion);
    r.potion_healing=b.units[0].hp-p.board.units[0].hp;
    bool follow=true;
    for (int k=0;k<ACTIONS && !finished(b) && r.turns<old.horizon;++k) {
        if (follow && k<hint.length && !take_sequence(p,b,r,hint.before[k])) return -1;
        bool flip=k ? !p.free_flip || r.actions[k-1].kind!=FLIP || kick_in_reach(p,b) : can_open_flip(p,b);
        MoveCode m={};
        if (follow && k<hint.length) {
            m=hint.actions[k];
            FindMove v={m,false};
            legal(b,v,flip);
            follow=v.found;
        } else follow=false;
        if (!follow) {
            Choices v={p,b,-1,0,0,{},{},1u,{},0,0,0};
            legal(b,v,flip);
            o.risk.replayed+=v.trials;
            if (!v.count) return -1;
            m=v.best[0].move;
        }
        const int equips=move_equips(b,m);
        Events ev={}; step(p,b,m,ev); ++o.risk.replayed;
        if (!acceptable(b,m,ev)) return -1;
        if (b.chance_count) return ordinal<0 && follow ? verify_no_items(p,o,root) : -2;
        record_move(r,b,m,ev,old.horizon,true,equips,&p);
    }
    if (r.length>=ACTIONS && !finished(b) && r.turns<old.horizon) ++o.selection.action_limit;
    close_plan(r,b,old.horizon);
    if (!r.length) return -3;
    if (b.sampled || !covers(r,o.compared_depth)) {
        // An omission or deferral can invalidate the local permission even
        // when the far end of its line has a summon.
        offer_window(o,r);
        return -4;
    }
    offer(o,r);
    select_policy(o);
    return 1;
}
__device__ __noinline__ void rescue_sans_item(const Input& p,const Openings* pools,Output& o) {
    if (!o.best.uses || o.best.potion==DICE || !o.best.length) return;
    if (o.extra.draw_roots || (o.extra.flags&X_LIGHT)) { o.risk.paired=-2; return; }
    Plan old=o.best;
    o.risk.paired=recheck_dose(p,pools,o,old,-1,false);
    if (old.split) return;
    for (int j=0;j<old.uses && o.best.uses && o.attempts<o.budget;++j) {
        if (old.uses>1) recheck_dose(p,pools,o,old,j,false);
        if (o.best.uses) recheck_dose(p,pools,o,old,j,true);
    }
}
__device__ void reset_frontier(RiskWork& s) {
    s.eligible=s.rejected=s.cut=s.undecided=s.chance=s.policy=s.high_time=0;
    s.low_time=DEPTH+1; s.materialized=s.gaps=0;
}
// Regenerate legal moves after applying both items.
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
// Enumerate ordered pairs and triples. For larger sets, vary the first commitment.
// Rerolls require a new observation.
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
        if (!o->selection.stop && w->firsts>0 && !(a.length && clean_win(a) && !a.uses && !protected_shields(a) && command_count(a)==1)) {
            r.cause=rescue_reason(q->data,a,r);
            if (a.length && !r.cause && !w->repeat && iwao_crossing(q->data,a)) r.cause=R_IWAO;
            s.base=a;
            r.width=s.width=1024;
            s.target=hi(q->depth,o->compared_depth);
            s.n=s.total=r.roots=w->firsts;
        }
        reset_frontier(s);
    }
    __syncthreads();
    for (int k=i;k<OPEN_SETS;k+=blockDim.x) {
        MoveCode move;
        unsigned doses=(!w->allow_items || q->data.reserve_items) ? 0 : inventory_prefix(q->data.board,k);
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
// Use identical availability checks when counting and selecting items.
struct RiskMoves {
    int wanted, count, extra, selected;
    MoveCode move;
    ReplyCache* cache;
    __device__ void operator()(MoveCode m) {
        if (cache && count<CACHED_REPLIES) {
            cache->moves[count]=save_move(m);
            cache->doses[count]=extra;
        }
        if (count++==wanted) { move=m; selected=extra; }
    }
};
// Keep a canonical order per subset until the next observation.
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
__device__ void rescue_options(const Input& p,const Board& b,const Plan& plan,RiskMoves& v,bool allow_items=true) {
    bool flip=!p.free_flip || !plan.length || plan.actions[plan.length-1].kind!=FLIP || kick_in_reach(p,b);
    legal(b,v,flip);
    if (!allow_items || p.reserve_items || !b.bag_count || (v.wanted>=0 && v.count>v.wanted)) return;
    int mask=b.potions & ((1<<DICE)-1);
    for (int j=1;j<DICE;++j) if ((mask&(1<<j)) && may_use(p,b,plan,j)) {
        Board after=b; potion(p,after,j); v.extra=j;
        legal(after,v,flip);
        if (v.wanted>=0 && v.count>v.wanted) return;
    }
    if (b.bag_count>1 && plan.length)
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
// Buckets bound the beam. Replay each selected edge before advancing.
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
// Use this ranking only within one frontier bucket.
__device__ unsigned long long risk_priority(const Board& b,const Plan& p,int id) {
    // Monotone prefix costs precede the heuristic. Low bits break ties deterministically.
    int merit=position(b)+p.score+24*b.units[0].hp-45*(!!(p.model_unknown&~65));
    unsigned long long v=1;
    v=(v<<3)+(7-lo(7,p.revived));
    v=(v<<8)+(255-lo(255,p.lost));
    v=(v<<6)+(63-lo(63,p.hits));
    v=(v<<6)+(63-lo(63,p.uses));
    v=(v<<4)+(15-lo(15,p.shield_breaks));
    v=(v<<18)+lo(262143,hi(0,131072+merit));
    v=(v<<1)+(p.uses && p.delay>0);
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
extern "C" __global__ void risk_expand(const Request* q,const Openings* pools,Work* w,Output* o,int level) {
    RiskWork& s=w->rescue;
    int lane=blockIdx.x*blockDim.x+threadIdx.x;
    const int lanes=BASE_WIDTH;
    if (lane>=s.n || lane>=lanes) return;
    const Input& p=q->data;
    Plan& winner=w->rows[lane]; winner.length=0;
    w->advance_rows[lane].length=w->zero_rows[lane].length=0;
    if (o->selection.immediate) w->rows[BASE_WIDTH+lane].length=0;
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
            // Thin across all surviving parents if a layer exceeds capacity.
            int idx=(int)(((long long)id*s.total+(s.total-s.n)/2)/s.n);
            int j=rescue_parent(s,idx);
            if (j>=s.width) { ++skips; continue; }
            job.parent=j;
            int ordinal=idx-(j?s.ends[j-1]:0);
            if ((unsigned)ordinal<CACHED_REPLIES && ordinal<s.counts[j]) {
                const ReplyCache& reply=s.replies[j];
                job.move=saved_move(reply.moves[ordinal]);
                job.extra=reply.doses[ordinal];
            } else {
                const Lane& parent=w->lanes[(level-1)&1][j];
                RiskMoves v={ordinal,0,0,-1,{},nullptr};
                rescue_options(p,parent.board,parent.plan,v,w->allow_items);
                if (v.selected<0) { ++skips; continue; }
                job.move=v.move; job.extra=v.selected;
            }
        }
        Board b; Plan r;
        rescue_load(p,*w,level,job,b,r);
        if (b.invalid) { ++skips; continue; }
        const int equips=move_equips(b,job.move);
        Events ev={}; step(p,b,job.move,ev);
        int paid=r.turns+!unpaid(b,job.move);
        if (paid<=4) ++short_n; else if (paid<=8) ++mid_n; else ++long_n;
        if (!acceptable(b,job.move,ev)) { ++skips; continue; }
        high=hi(high,paid); low=lo(low,paid);
        if (b.chance_count && b.chance_span>1) { ++random; continue; }
        if (o->risk.cause&R_IWAO) {
            if (r.uses || b.consumptions || ev.lost || ev.hits || ev.shield_breaks || ev.revived) { ++policy; continue; }
            if (!(r.model_unknown&256) && (b.unknown&256)) {
                int tried=0;
                bool escape=iwao_response(p,b,tried);
                atomicAdd(&o->risk.replayed,tried);
                if (!escape) { ++unknown; continue; }
            }
        }
        record_move(r,b,job.move,ev,s.target,true,equips,&p);
        if (r.model_unknown&(2|4|8|16|128|256|PENDING_ITEM_DRAW)) atomicAdd(&s.gaps,1);
        // Replace a surviving prefix only with a verified tail.
        if (r.length==2*MAIN_LIMIT && !r.turns && !r.uses &&
            (!o->best.alive || o->best.revived || o->best.hits || o->best.lost) &&
            !finished(b) && unhurt(r) && !r.shield_breaks && !r.model_unknown &&
            !r.split && makes_progress(r) && kick_in_reach(p,b) && kicks_finish(p,b)) {
            close_plan(r,b,0);
            r.model_unknown=512; r.boundary=1;
            ++policy;
            if (!winner.length || rescue_better(r,winner)) winner=r;
            continue;
        }
        if (finished(b) || r.turns>=s.target) {
            close_plan(r,b,s.target);
            if (o->extra.draw_roots) attach_draw(*w,r);
            r.sampled_events=b.sampled;
            if (!r.uses) {
                Plan& z=w->zero_rows[lane];
                if (control_better(r,z,o->compared_depth)) z=r;
                Plan& early=w->advance_rows[lane];
                if (advance_better(r,early,o->compared_depth)) early=r;
                ++completed; continue;
            }
            if (!relief_candidate(r,o->compared_depth)) {
                // Keep partial survivors separate. They cannot push a
                // comparable rescue out of this worker's result slot.
                if (o->selection.immediate && safe_prefix(r)) {
                    Plan& local=w->rows[BASE_WIDTH+lane];
                    if (rescue_better(r,local)) local=r;
                }
                continue;
            }
            ++completed;
            if (rescue_better(r,winner)) winner=r;
            continue;
        }
        if (r.length>=ACTIONS) { ++policy; atomicAdd(&o->selection.action_limit,1); continue; }
        if (o->certified.length && beyond_finish(r,o->certified)) {
            ++cuts; continue;
        }
        // Healing cannot offset gross damage.
        const Plan& incumbent=r.uses?o->by_window[MAIN_LIMIT]:o->baseline;
        if (incumbent.length && incumbent.complete && !incumbent.split &&
            !incumbent.model_unknown && !incumbent.reply_partial && !incumbent.sampled_events &&
            injury_rank(plan_cost(r))>injury_rank(protected_cost(incumbent))) { ++cuts; continue; }
        if ((r.model_unknown & (2|4|8|16|128|256)) & ~s.base.model_unknown) { ++unknown; continue; }
        unsigned bucket=risk_bucket(b,r);
        ++eligible;
        // Preserve all prefixes while they fit and retain diverse moves on overflow.
        int slot=id;
        if (s.n>s.width) {
            int family=r.potion?7:(r.special_steps&1)?6:lo(5,r.actions[0].kind);
            bool reserve=(bucket&3u)==0;
            slot=reserve ? family*(s.width/32)+(int)((bucket>>2)%(s.width/32)) :
                           s.width/4+(int)((bucket>>2)%(3*s.width/4));
        }
        s.edge[id]=job;
        s.slot_ref[id]=slot;
        atomicMax(s.picks+slot,risk_priority(b,r,id));
    }
    if (completed) atomicAdd(&o->risk.completed,completed);
    if (unknown+random) atomicAdd(&o->risk.uncertain,unknown+random);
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
// Fill spare slots deterministically. Sample excess edges without replacement.
extern "C" __global__ void risk_refill(Work* w,Output* o,int level) {
    RiskWork& s=w->rescue;
    if (!s.n || !s.eligible || s.n<=s.width) return;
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
    for (int i=begin;i<end;++i) {
        int slot=s.slot_ref[i];
        if (slot<0 || (s.picks[slot]&65535ull)==(unsigned)(65535-i)) continue;
        int r=rank++;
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
    const int equips=move_equips(b,job.move);
    Events ev={}; step(p,b,job.move,ev);
    if (!acceptable(b,job.move,ev) || finished(b) || (b.chance_count && b.chance_span>1)) return;
    record_move(r,b,job.move,ev,s.target,true,equips,&p);
    if (r.turns>=s.target || r.length>=ACTIONS) return;
    Lane& next=w->lanes[level&1][j];
    next.plan=r; next.board=b;
    // Freeze links before exact comparisons. A bucket match only identifies candidates.
    unsigned hash=risk_bucket(b,r);
    int slot=(int)(hash&(2*s.width-1));
    next.search_id=(int)hash;
    next.trials=1;
    s.link[j]=atomicExch(s.heads+slot,j+1);
    s.counts[j]=-1;
    atomicAdd(&s.materialized,1);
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
__device__ int equivalent_frontier(const Lane& a,const Lane& b,int left,int right) {
    const Plan& u=a.plan;
    const Plan& v=b.plan;
    if (a.search_id!=b.search_id || u.turns!=v.turns || u.split || v.split ||
        u.model_unknown || v.model_unknown || u.collected || v.collected ||
        (u.actions[u.length-1].kind==FLIP)!=(v.actions[v.length-1].kind==FLIP)) return 0;
    // Disable pooling when equal openings may conceal different responses.
    const int u_loads=equip_count(u), v_loads=equip_count(v);
    if (u.revived>v.revived || u.hits>v.hits || u.lost>v.lost ||
        u_loads>v_loads || (u.uses && u.delay<v.delay) ||
        u.shield_breaks>v.shield_breaks || u.uses>v.uses || u.first_hits>v.first_hits ||
        u.first_lost>v.first_lost || u.first_shield_breaks>v.first_shield_breaks ||
        u.first_revived>v.first_revived || progress_rank(u)>progress_rank(v) || kill_rank(u)>kill_rank(v) ||
        u.statue_fell>v.statue_fell || u.progress<v.progress || u.score<v.score) return 0;
    bool dominates=u.revived<v.revived || u.hits<v.hits || u.lost<v.lost ||
        u_loads<v_loads || (u.uses && u.delay>v.delay) ||
        u.shield_breaks<v.shield_breaks || u.uses<v.uses || u.first_hits<v.first_hits ||
        u.first_lost<v.first_lost || u.first_shield_breaks<v.first_shield_breaks ||
        u.first_revived<v.first_revived || progress_rank(u)<progress_rank(v) || kill_rank(u)<kill_rank(v) ||
        u.statue_fell<v.statue_fell || u.progress>v.progress || u.score>v.score;
    if (!dominates) {
        int order=stable_order(u,v);
        if (order<0 || (!order && left>=right)) return 0;
    }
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
        // Keep eliminated entries in the traversal to avoid reading concurrent updates.
        for (int i=s.heads[slot]-1;i>=0;i=s.link[i]-1) if (i!=j)
            loser=hi(loser,equivalent_frontier(lanes[i],node,i,j));
    }
    if (loser) {
        s.counts[j]=0;
        atomicAdd(loser==2 ? &o->hybrid.dominated : &o->hybrid.merged,1);
        return;
    }
    RiskMoves opts={-1,0,0,-1,{},&s.replies[j]};
    if (w->allow_items && node.board.bag_count-node.board.stock[DICE]>6)
        atomicAdd(&o->selection.dose_limit,1);
    rescue_options(q->data,node.board,node.plan,opts,w->allow_items);
    s.counts[j]=opts.count;
}
extern "C" __global__ void risk_advance(const Request* q,Work* w,Output* o,int level) {
    RiskWork& s=w->rescue;
    // Read the layer size before thread zero publishes its successor.
    if (!s.n) return;
    const int nthreads=128;
    __shared__ int sums[nthreads],live[nthreads],best[nthreads],controls[nthreads],locals[nthreads],earliest[nthreads];
    int t=threadIdx.x,step_size=s.width/nthreads,first=t*step_size;
    for (int i=t;i<2*s.width;i+=nthreads) s.heads[i]=0;
    int sum=0, count=0, select=-1;
    for (int i=first;i<first+step_size;++i) {
        sum+=s.counts[i]; count+=s.counts[i]>0; s.ends[i]=sum;
    }
    int control=-1,early=-1;
    for (int i=t;i<lo(BASE_WIDTH,s.n);i+=nthreads) {
        if (w->rows[i].length && (select<0 ||
            rescue_better(w->rows[i],w->rows[select]))) select=i;
        if (w->zero_rows[i].length && (control<0 || control_better(w->zero_rows[i],w->zero_rows[control],
            o->compared_depth))) control=i;
        if (w->advance_rows[i].length && (early<0 ||
            advance_better(w->advance_rows[i],w->advance_rows[early],o->compared_depth))) early=i;
    }
    earliest[t]=early;
    int local=-1;
    if (o->selection.immediate) for (int i=t;i<lo(BASE_WIDTH,s.n);i+=nthreads) {
        int k=BASE_WIDTH+i;
        if (w->rows[k].length && (local<0 || rescue_better(w->rows[k],w->rows[local]))) local=k;
    }
    locals[t]=local;
    controls[t]=control;
    sums[t]=sum; live[t]=count; best[t]=select;
    __syncthreads();
    if (!t) {
        int total=0,kept=0;
        for (int j=0;j<nthreads;++j) {
            if (controls[j]>=0) offer(*o,w->zero_rows[controls[j]]);
            if (earliest[j]>=0) offer(*o,w->advance_rows[earliest[j]]);
            if (locals[j]>=0) offer(*o,w->rows[locals[j]]);
            int k=best[j];
            // Keep different covered windows through the final reduction.
            if (k>=0) offer(*o,w->rows[k]);
            int part=sums[j]; sums[j]=total; total+=part; kept+=live[j];
        }
        select_policy(*o);
        if (o->best.length && (!s.base.length || compare_plan(o->best,s.base)>0))
            o->risk.improved=1;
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
        if (kicks && total && level+1==2*MAIN_LIMIT && !y.truncated_at)
            y.truncated_at=level+1;
        if (!y.truncated_at && (s.total>s.n || s.eligible>s.materialized)) y.truncated_at=level+1;
        if (!y.lost_at && (s.gaps || s.undecided || s.chance || s.policy)) y.lost_at=level+1;
        if (!y.truncated_at && !y.lost_at) {
            y.prefix_actions=level+1;
            y.prefix_paid=kicks ? min_paid : lo(s.high_time,q->data.free_flip?(level+1)/2:level+1);
        }
        reset_frontier(s);
        r.depth=level+1; r.attempts+=s.n; r.kept+=kept; r.replayed+=kept;
        r.peak=hi(r.peak,kept);
        const Plan& a=o->best;
        // Another layer requires at least one more command. At equal
        // length it can still win on loads or paid turns, even with free moves.
        bool done=a.length && clean_win(a) && !protected_shields(a) && !a.uses &&
                  (!w->repeat || makes_progress(a)) && level+2>command_count(a);
        // A free load or queue edit need not advance the paid horizon.
        if (level+1>=2*MAIN_LIMIT) {
            if (total) { if (!y.truncated_at) y.truncated_at=level+1; ++o->selection.action_limit; }
            done=true;
        }
        s.total=done?0:total;
        s.n=lo(s.total,lo(RESCUE_EDGES,s.width*12));
        r.discarded+=s.total-s.n;
    }
    __syncthreads();
    for (int i=first;i<first+step_size;++i) s.ends[i]+=sums[t];
}
extern "C" __global__ void risk_finish(const Request* q,Work* w,Output* o) {
    if (blockIdx.x || threadIdx.x) return;
    select_policy(*o);
    o->dice_trials=w->dice_budget && !o->best.alive ? w->dice_budget : 0;
}
// Fill only the remainder of this unit, preserving complete chance groups.
extern "C" __global__ void breadth_begin(const Request* q,Work* w,Output* o) {
    if (blockIdx.x || threadIdx.x) return;
    ExtraReport& x=o->extra;
    int cap=lo(q->budget,o->budget)-o->attempts;
    w->n=w->extra=0;
    if (!w->pairs && !w->combos) cap=lo(cap,w->firsts-w->root_cursor);
    if (o->selection.reason==REROLL_SURVIVAL || (o->certified.length &&
        !o->certified.uses && !protected_shields(o->certified) && command_count(o->certified)==1)) return;
    if (cap<=0 || !w->firsts) return;
    w->batch=++x.batches;
    w->previous_count=o->count;
    w->phase=PRIMARY;
    w->base_cap=cap;
    w->goal=hi(q->depth,o->compared_depth);
    int cases=w->combos?hi(1,cap/2):cap;
    w->n=cases;
    w->seed_pairs=lo(w->pairs,hi(0,cases-w->firsts));
    o->primary+=cases;
}
extern "C" __global__ void breadth_finish(Work* w,Output* o) {
    if (blockIdx.x || threadIdx.x || !w->n) return;
    if (!w->grouped) w->root_cursor+=lo(w->n,w->firsts);
    o->roots_truncated=hi(0,w->firsts-w->root_cursor);
    o->extra.bonus_unique+=o->count-w->previous_count;
}
extern "C" __global__ void breadth_publish(const Request* q,const Openings* pools,Work* w,Output* o,Journal* h) {
    if (blockIdx.x || threadIdx.x) return;
    if (o->selection.reason==REROLL_SURVIVAL && !o->baseline.alive && !permission(*o,o->relief)) return;
    Plan old=o->best;
    select_policy(*o);
    publish_choice(*q,pools,*o,h);
    o->extra.bonus_adopted=o->best.potion!=old.potion || o->best.length!=old.length ||
        !same_prefix(o->best,old,lo(o->best.length,old.length));
    if (q->seq>=0) remember_siblings(*o,*h);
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
    if (b.stream || b.sampled || b.unknown || b.uncertain_loot || b.lights_guessed) return true;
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
        step(p,b,move,o.events);
        const int span=b.chance_span, remainder=b.scenario;
        const int draws=b.chance_count, mass=b.copy_weight;
        ao_reset_roll(b);
        // Clear inactive slots before matching observations. Spawns overwrite them in full.
        if (span>1) for (int j=b.count;j<in.count;++j) b.units[j]={};
        if (b.invalid || span<1) o.flags|=AO_INVALID;
        if (b.sampled || b.uncertain_loot || b.lights_guessed || (b.unknown & ~1) ||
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


// A matching journal is only permission to compare fresh, legal plans.
// Never carry its old score, its hidden draw, or an earlier item count.
__device__ bool follows_next(const Plan& v,const Plan& prior) {
    if (!prior.length || !v.length || prior.potion!=v.potion) return false;
    if (v.potion) return v.potion!=DICE;
    return v.before[0]==prior.before[0] && same_move(v.actions[0],prior.actions[0]);
}
__device__ bool retain_route(const Plan& a,const Plan& b,const Plan& prior,int due) {
    if (!follows_next(a,prior) || !unhurt(a) || a.reply_partial) return false;
    if (!clean_win(a) && (progress_rank(a)>progress_rank(b) ||
        (b.checkpoint && !safe_advance(a,b.horizon)))) return false;
    int n=lo(a.split ? a.split : a.length,prior.length);
    if (n<1 || !same_prefix(a,prior,n)) return false;
    if (a.uses || b.uses || a.potion || b.potion || compare_plan(a,b,PRESERVE_TIES)<0) return false;
    // The stable last tie-breaker (slot or move number) is useful on a
    // cold start. It must not churn an otherwise equally good continuation.
    if (clean_win(a)) return !clean_win(b) || compare_cost(a,b,true)>=0;
    // No promise on a sampled continuation can displace a verified policy.
    if (b.complete || b.policy_commands || !unhurt(b) || b.potion==DICE ||
        a.potion || a.before[0] || a.complete || a.boundary!=b.boundary ||
        a.clear!=b.clear || a.horizon<b.horizon || a.turns<b.turns) return false;
    if (a.uses>b.uses || a.shield_breaks>b.shield_breaks ||
        a.first_shield_breaks>b.first_shield_breaks || protected_cost(a)>protected_cost(b) ||
        compare_replies(a,b)<0 || compare_chance(a,b)<0 ||
        (a.model_unknown&~(b.model_unknown|64)) || a.sampled_events>b.sampled_events ||
        a.urgent>b.urgent || a.statue_fell>b.statue_fell || a.statue_value<b.statue_value ||
        (a.split && (!a.span || a.samples<a.span))) return false;
    if (!makes_progress(a) || progress_turn(a)>progress_turn(b) ||
        defers_progress(a,b,due) || (due && progress_turn(a)>due)) return false;
    if (a.uses==b.uses && a.shield_breaks==b.shield_breaks && command_tie(a,b)<0) return false;
    return a.progress>=b.progress;
}
// All current-snapshot plans have already completed their outcome groups.
// A stable reduction picks a continuation without touching any random stream.
__device__ bool prior_ahead(const Output& o,int i,int j) {
    if (i<0) return false;
    if (j<0) return true;
    int order=compare_plan(o.plans[i],o.plans[j]);
    return order>0 || (!order && i<j);
}
extern "C" __global__ void keep_route(const Request* q,const Work* w,Output* o,Journal* h) {
    if (q->seq<0 || q->hint.length || !w->matched || !w->prior.length ||
        !o->best.length || o->best.uses || o->selection.reason || o->selection.advancing>=2) return;
    int t=threadIdx.x;
    if (follows_next(o->best,w->prior)) {
        if (!t) o->best.continued=1;
        return;
    }
    int choice=-1;
    __shared__ int ids[128];
    int due=progress_window(o->hybrid);
    for (int i=t;i<o->count;i+=blockDim.x) {
        const Plan& v=o->plans[i];
        if (!clean_win(v) && (o->extra.bonus_adopted ||
            (o->extra.flags&(X_REPLY|X_LIGHT)))) continue;
        if (retain_route(v,o->best,w->prior,due) && prior_ahead(*o,i,choice)) choice=i;
    }
    ids[t]=choice;
    __syncthreads();
    if (t) return;
    for (int i=1;i<(int)blockDim.x;++i)
        if (prior_ahead(*o,ids[i],choice)) choice=ids[i];
    if (choice<0) { o->best.continued=0; return; }
    o->runner=o->best; o->best=o->plans[choice]; o->best.continued=1;
    o->staged=legal_commitment(q->data,*o);
    publish_line(*q,*o,*h);
    remember_siblings(*o,*h);
}
