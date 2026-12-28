// CPU only. Use the solver directory from the assembled source tree.
// clang++ -std=c++14 -I solver tests/Mirror.cpp -o mirror_test
#include "Device.hpp"


// Keep this filename for existing CPU test runners. Exercise the common
// transition rules and the production device selection, without a search graph.
static Request q;

static void enemy(Board& b,int offset,int hp) {
    Unit& u=b.units[b.count++];
    u.cell=3+offset; u.facing=offset>0?-1:1;
    u.kind=ASHIGARU; u.flags=FREEZABLE; u.hp=u.maximum=hp;
    u.next=u.last=-1; u.action=FIRE; u.count=1;
    u.queue[0]={1,1,-1,PLAIN};
}
static Input duel(int special,int face) {
    Input p={};
    for(int i=0;i<96;++i) p.kinds[i]=i;
    p.standard[U_KATANA]=1; p.standard[U_TURN]=2;
    Attack& a=p.defs[1];
    a.kind=DIRECT; a.target=-1;
    a.value=a.first=a.direction=a.count=a.offsets[0]=1;
    p.defs[2].kind=TURN;
    Board& b=p.board;
    b.count=1; b.cells=7; b.lights=-1; b.wave=999;
    b.units[0].kind=HERO; b.units[0].cell=3; b.units[0].facing=face;
    b.units[0].hp=1; b.units[0].maximum=5;
    b.special=special; b.swap_charge=b.swap_cooldown=4;
    p.swap_damage=1;
    switch(special) {
    case SWAP:
        p.curse_swap=2; // Cursing Move acquired before Damaging Move
        enemy(b,face,2); break;
    case SHOVE:
        enemy(b,face,2); enemy(b,3*face,1); break;
    case THROW:
        enemy(b,-face,2); enemy(b,3*face,1); break;
    case PHASE:
        enemy(b,face,1); enemy(b,2*face,1);
        for(int i=1;i<b.count;++i) b.units[i].flags|=HEAVY|HEAVY_ELITE;
        break;
    case SWAP_TOSS:
        enemy(b,face,1); enemy(b,-face,1); break;
    case SHARP_TURN:
        p.swap_damage=0; enemy(b,face,1); enemy(b,-face,1); break;
    case ONI_LEAP:
        p.swap_damage=0; enemy(b,face,1); enemy(b,3*face,1); break;
    }
    return p;
}

static bool winning_move(const Input& p,MoveCode& win) {
    Openings pool={};
    RawMoves moves={pool};
    legal(p.board,moves,true);
    for (int k=0;k<pool.count;++k) {
        AoOutcome outcome={};
        MoveCode move=pool.items[k].first;
        if (ao_closed(ao_probe(p,p.board,move,outcome)) && outcome.board.won &&
            outcome.events.special_used && !(outcome.flags&(AO_DEAD|AO_HIT))) {
            win=move; return true;
        }
    }
    return false;
}
static int techniques() {
    for(int s=SWAP;s<=ONI_LEAP;++s) for(int face=-1;face<=1;face+=2) {
        q.data=duel(s,face);
        Board& b=q.data.board;
        AoOutcome o={};
        CHECK(ao_closed(ao_probe(q.data,b,{WAIT,-1,-1,-1},o)));
        CHECK((o.flags&AO_DEAD) && o.events.lost==1);
        MoveCode win={};
        CHECK(winning_move(q.data,win));
        CHECK(win.kind==LEFT || win.kind==RIGHT);
        CHECK(ao_closed(ao_probe(q.data,b,win,o)));
        CHECK(o.board.won && o.board.units[0].hp==1 && !o.events.lost);
        CHECK(o.events.special_used && o.events.kills==b.count-1);
        b.two_way=-1; // Disabled, even though fully charged.
        CHECK(!winning_move(q.data,win));
    }
    return 0;
}
static int outcomes() {
    q.data=duel(SWAP,1);
    Board& b=q.data.board;
    b.stock[DICE]=b.bag_slots=b.bag_count=1; b.potions=1<<DICE;
    AoOutcome out[4]={};
    AoExpansion probe=ao_probe_item(q.data,b,DICE,*out);
    CHECK(!ao_closed(probe) && (probe.flags&AO_LIMIT) && probe.needed==2 && !probe.weight);
    AoExpansion all=ao_expand_item(q.data,b,DICE,out,4);
    CHECK(ao_closed(all) && all.count==2 && all.groups==2);
    CHECK((all.flags&AO_UNWEIGHTED) && !all.weight && !out[0].weight && !out[1].weight);
    static Output d;
    d.baseline.length=1; d.dice_baseline=DEATH_RISK;
    d.dice_outcomes=d.selection.dice_reserved=all.count;
    d.dice_checked=1;
    choose_dice(&d); CHECK(!d.best.potion);
    d.dice_checked=all.count; d.dice_worst=DEATH_RISK;
    choose_dice(&d); CHECK(!d.best.potion);
    d.dice_worst=UNKNOWN_RISK;
    choose_dice(&d); CHECK(!d.best.potion);
    d.dice_worst=0; d.dice_baseline=UNKNOWN_RISK;
    choose_dice(&d); CHECK(!d.best.potion);
    d.dice_baseline=DEATH_RISK;
    choose_dice(&d);
    CHECK(d.best.potion==DICE && d.best.uses==1 && !d.best.length && d.selection.emergency);
    CHECK(!ao_same_observation(q.data,out[0].board,out[1].board));
    Board hidden=out[0].board;
    ++hidden.copy_slot; ++hidden.scenario; ++hidden.units[1].ai_wait;
    CHECK(ao_same_observation(q.data,hidden,out[0].board));
    b.units[1].flags|=HOVERING;
    CHECK(ao_probe_item(q.data,b,DICE,*out).flags&AO_HIDDEN);
    return 0;
}
static int baru_wall() {
    for (int dir=-1;dir<=1;dir+=2) {
        Input p=duel(SWAP,dir);
        Board& b=p.board;
        Unit& h=b.units[0];
        Unit& wall=b.units[1];
        h.cell=dir==1 ? 4 : 2;
        wall.cell=h.cell+dir;
        wall.kind=WALL; wall.flags=INANIMATE; wall.count=0; wall.action=WAIT;
        enemy(b,3*dir,10);
        Unit& boss=b.units[2];
        boss.kind=BARU; boss.flags=BOSS;
        CHECK(into_baru_wall(b,1) && can_step(b,dir) && can_step(b,-dir));
        // Movement and both swap tiles must agree about this legal target.
        Board copy=b;
        Events ev={};
        CHECK(move_hero(p,copy,dir,ev) && !copy.invalid && copy.units[0].cell==wall.cell);
        for(int n=0;n<2;++n) {
            p.defs[1].kind=n ? SMOKE : TILE_SWAP;
            copy=b; ev={};
            fire_one(p,copy,0,{1,0,-1,PLAIN},false,ev,h.cell);
            CHECK(!copy.invalid && copy.units[0].cell==wall.cell);
        }
        // Attacking the wall is still possible.
        p.defs[1].kind=DIRECT;
        copy=b; ev={};
        fire_one(p,copy,0,{1,1,-1,PLAIN},false,ev,h.cell);
        CHECK(!copy.invalid && copy.units[1].hp<wall.hp);
        boss.kind=WARDEN; CHECK(can_step(b,dir)); boss.kind=BARU;
        boss.hp=0; CHECK(can_step(b,dir)); boss.hp=10;
        wall.flags|=PLAYER_WALL; CHECK(can_step(b,dir)); wall.flags=INANIMATE;
        wall.kind=CHARGER; CHECK(can_step(b,dir)); wall.kind=WALL;
        b.special=SHOVE; CHECK(can_step(b,dir)); b.special=SWAP;
        int former=h.cell; h.cell=wall.cell; wall.cell=former; h.facing=-dir;
        CHECK(can_step(b,-dir));
        ev={}; CHECK(move_hero(p,b,-dir,ev) && !b.invalid && h.cell==former);
    }
    return 0;
}

static int effort_ties() {
    Plan a={},b={};
    a.complete=b.complete=a.clear=b.clear=a.alive=b.alive=1;
    a.turns=b.turns=2; a.length=b.length=2;
    a.actions[0].kind=LOAD; b.actions[0].kind=WAIT;
    a.actions[1].kind=b.actions[1].kind=FIRE;
    a.score=5000; b.score=0;
    CHECK(compare_plan(b,a)>0 && compare_plan(a,b)<0);
    b.actions[2].kind=FLIP; b.length=3;
    CHECK(compare_plan(a,b)>0);
    a.lost=a.hits=1; CHECK(compare_plan(b,a)>0);
    a.lost=a.hits=0; a.shield_breaks=1; CHECK(compare_plan(b,a)>0);
    a.shield_breaks=0; b.uses=1; CHECK(command_count(b)==4);
    a.actions[1].kind=LOAD;
    CHECK(equip_count(a)==2 && equip_count(b)==0);
    // A later drink breaks a genuine tie. An extra command loses that tie.
    a=b; a.delay=1;
    CHECK(compare_plan(a,b)>0);
    ++a.length;
    CHECK(compare_plan(a,b)<0);
    return 0;
}

static int lighting() {
    Input p=duel(SWAP,1);
    Board& b=p.board;
    Unit& boss=b.units[1];
    boss.kind=NOBUNAGA; boss.flags|=BOSS;
    b.lights=1<<3;
    const int effects[]={PLAIN,PERFECT,DOUBLE,SHOCKWAVE};
    for (int effect : effects) {
        Events e={};
        fire(p,b,0,{1,1,-1,effect},true,e);
        CHECK(e.wasted && boss.hp==2);
    }
    Events e={};
    fire(p,b,0,{1,1,-1,POISON},true,e);
    CHECK(!e.wasted && boss.hp==2 && boss.poison==3);
    enemy(b,2,2);
    fire(p,b,0,{1,1,-1,SHOCKWAVE},true,e);
    CHECK(!e.wasted && boss.hp==2 && b.units[2].hp==1);
    b.lights=1<<boss.cell;
    fire(p,b,0,{1,1,-1,PLAIN},true,e);
    CHECK(!e.wasted && boss.hp==1);
    return 0;
}

static int eligibility() {
    static Output o;
    o.compared_depth=12;
    Plan z={};
    z.length=z.turns=z.covered=2; z.horizon=12; z.hits=z.lost=1;
    Plan p=z;
    p.potion=COOL; p.uses=3; p.turns=4;
    offer(o,z); offer(o,p); select_policy(o);
    CHECK(!o.best.alive && !o.best.uses); // Spending three only delays death.
    p.alive=p.complete=1;
    CHECK(permission(o,p)==PREVENT_DEATH); // Saves a life even with damage.
    z.alive=z.complete=1; z.lost=3; o.baseline=z;
    CHECK(permission(o,p)==SAVE_ITEM); // Partial injury mitigation.
    Plan block=p;
    block.uses=block.first_shield_breaks=block.shield_breaks=1;
    block.potion=SHIELD; block.lost=2;
    o.selection.forced_hit=o.baseline.first_lost=1;
    CHECK(permission(o,block)==PREVENT_DAMAGE);
    block.lost=3;
    CHECK(permission(o,block)==SAVE_ITEM);
    block.lost=2; o.selection.zero_intact=1;
    CHECK(permission(o,block)==SAVE_ITEM);
    o.selection.zero_intact=o.selection.forced_hit=o.baseline.first_lost=0;
    p.lost=3; CHECK(permission(o,p)==SAVE_ITEM);
    p.hits=p.lost=0;
    CHECK(permission(o,p)==PREVENT_DAMAGE);
    z.revived=1; o.baseline=z;
    CHECK(permission(o,p)==PREVENT_REVIVAL);
    p.complete=0; p.boundary=1; p.covered=1;
    CHECK(permission(o,p)==SAVE_ITEM); // Too short to compare.
    p.boundary=0; p.model_unknown=8; p.covered=2;
    CHECK(permission(o,p)==SAVE_ITEM);
    o.baseline.model_unknown=8;
    CHECK(permission(o,p)==SAVE_ITEM);
    o.selection.immediate=1;
    CHECK(permission(o,p)==LOCAL_SURVIVAL);
    p.split=p.samples=1; p.span=2;
    CHECK(permission(o,p)==SAVE_ITEM);
    o.selection.immediate=0;
    z.hits=z.lost=z.revived=0; z.shield_breaks=1;
    p=z; p.shield_breaks=0; p.uses=1; p.potion=SHIELD;
    offer(o,p); offer(o,z); select_policy(o);
    CHECK(clean_win(o.best) && !o.best.uses && o.best.shield_breaks);
    return 0;
}

static int bonus_draw() {
    Input p=duel(SWAP,1);
    p.duel.bonus=4;
    p.board.stock[SHIELD]=p.board.stock[COOL]=1;
    p.board.bag_count=p.board.bag_slots=2;
    p.board.potions=(1<<SHIELD)|(1<<COOL);
    for (int initial=-1;initial<=1;++initial) {
        Board b=p.board;
        b.living.consumed=initial;
        potion(p,b,SHIELD);
        CHECK(b.units[0].shield && b.bag_count==1);
        CHECK(bool(b.unknown&PENDING_ITEM_DRAW)==(initial!=0));
        if (!initial) {
            CHECK(b.living.consumed==1);
            potion(p,b,COOL);
            CHECK(b.unknown&PENDING_ITEM_DRAW);
            CHECK(!b.bag_count && b.consumptions==2);
        }
    }
    return 0;
}

static int ordering() {
    Plan rows[8]={};
    for (int k=0;k<8;++k) {
        Plan& p=rows[k];
        p.alive=p.length=p.turns=1;
        p.complete=k<4; p.uses=k&1; p.potion=p.uses?COOL:0;
        p.shield_breaks=(k>>1)&1; p.actions[0]={LOAD,k,-1,-1};
        p.hits=k>=6; p.lost=k>=6;
        p.delay=k/3;
    }
    for (auto& a:rows) for (auto& b:rows) {
        int ab=compare_plan(a,b), ba=compare_plan(b,a);
        CHECK((ab>0)==(ba<0) && (!ab)==(!ba));
        for (auto& c:rows)
            if (ab>0 && compare_plan(b,c)>0) CHECK(compare_plan(a,c)>0);
    }
    Plan later=rows[0]; later.actions[0].a=2;
    CHECK(compare_plan(rows[0],later)>0);
    return 0;
}

int main() {
    if (techniques() || outcomes() || baru_wall() || effort_ties() || lighting() || eligibility() || bonus_draw() || ordering()) return 1;
    printf("Transition and item policy checks passed\n");
    return 0;
}
