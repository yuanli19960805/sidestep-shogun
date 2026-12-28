// CPU only. Use the solver directory from the assembled source tree.
// clang++ -std=c++14 -I solver tests/ThreePotions.cpp -o threepotions_test
#include "Device.hpp"


static Request request;
static Work work;
static Output out;

// Two adjacent foes attack immediately. CoolUp enables a free-play Katana,
// Mass Curse makes its damage lethal, and Shield absorbs the other attack.
// The Arrow still needs to be loaded. CoolUp also recharges Swap, so the
// enemy in front must be immovable in the variant with that ability.
static Input ambush(bool swap) {
    Input p={};
    for (int i=0;i<96;++i) p.kinds[i]=i;
    for (int i=1;i<=2;++i) {
        Attack& a=p.defs[i];
        a.kind=DIRECT; a.value=2; a.target=-1;
        a.first=a.direction=1; a.count=i==1?1:10;
        for (int j=0;j<a.count;++j) a.offsets[j]=j+1;
    }
    p.standard[U_KATANA]=1; p.standard[U_ARROW]=2;
    Board& b=p.board;
    b.count=3; b.cells=7; b.wave=999; b.lights=-1; b.chance_span=1;
    b.special=swap?SWAP:NO_SPECIAL; b.swap_cooldown=3; b.two_way=swap?0:-1;
    Unit& h=b.units[0];
    h.kind=HERO; h.cell=3; h.hp=h.facing=1; h.maximum=5; h.flags=FREEZABLE;
    for (int i=1;i<=2;++i) {
        Unit& e=b.units[i];
        e.kind=ASHIGARU; e.cell=i*2; e.facing=i==1?1:-1;
        e.hp=e.maximum=4; e.flags=FREEZABLE;
        e.next=e.last=e.ai_wait=e.ai_full=-1; e.count=1;
        e.action=FIRE; e.queue[0]={1,2,-1,PLAIN};
    }
    if (swap) b.units[2].flags|=HEAVY|HEAVY_ELITE;
    b.tiles_count=2;
    b.tiles[0]={{1,2,-1,PLAIN},1,3,1,3};
    b.tiles[1]={{2,2,-1,PLAIN},1,3,0,3};
    b.bag_slots=b.bag_count=3;
    b.stock[COOL]=b.stock[MASS_CURSE]=b.stock[SHIELD]=1;
    b.potions=(1<<COOL)|(1<<MASS_CURSE)|(1<<SHIELD);
    return p;
}

// Use the combat rules directly. Visit every ordering of the inventory,
// including using zero items. Prune only after HP loss or four paid turns.
struct Exact {
    const Input& p;
    int wins,unsupported,shorter,without_three;
    void search(const Board& b,int turns) {
        if (b.won) { ++wins; shorter+=turns<4; return; }
        if (turns>=4) return;
        for (int i=1;i<DICE;++i) if (b.stock[i]) {
            Board t=b; potion(p,t,i);
            if (t.invalid) ++unsupported;
            else search(t,turns);
        }
        auto visit=[&](MoveCode m) {
            Board t=b; Events ev={}; step(p,t,m,ev);
            if (t.invalid || t.unknown || t.chance_count) { ++unsupported; return; }
            if (ev.lost || ev.hits || ev.revived || t.units[0].hp<=0) return;
            if (!turns && b.consumptions<3) ++without_three;
            search(t,turns+1);
        };
        legal(p,b,visit,true);
    }
};
static int test(bool swap) {
    Input& p=request.data;
    p=ambush(swap);
    Exact all={p};
    all.search(p.board,0);
    CHECK(!all.unsupported && !all.without_three && !all.shorter);
    CHECK(all.wins==12); // Six permutations times two orders for Flip and Load.
    for (int i=1;i<DICE;++i) if (p.board.stock[i]) {
        Board b=p.board;
        --b.stock[i]; --b.bag_count; b.potions&=~(1<<i);
        Exact missing={p};
        missing.search(b,0);
        CHECK(!missing.unsupported && !missing.wins && !missing.without_three);
    }
    // Reach the same reduced inventory by different orderings. The
    // damage point and the elapsed turns belong to the original root.
    for (int i=1;i<DICE;++i) for(int j=1;j<DICE;++j) for(int k=1;k<DICE;++k) {
        if(i==j || i==k || j==k || !p.board.stock[i] || !p.board.stock[j] || !p.board.stock[k]) continue;
        Prefix s={}; s.board=p.board; s.plan.alive=1;
        CHECK(use_at(p,s,i) && use_at(p,s,j) && use_at(p,s,k));
        CHECK(s.plan.uses==3 && s.plan.potion==i && s.plan.before[0]==unsigned(j+(k<<5)));
        CHECK(!s.plan.length && !s.plan.turns && s.plan.dose_at==1);
        CHECK(!s.board.bag_count && !use_at(p,s,i));
        Board next=s.board; Events ev={};
        step(p,next,{FIRE,0,-1,-1},ev);
        CHECK(!next.invalid && !ev.lost && !ev.hits && ev.shield_breaks==1);
        Exact line={p}; line.search(next,1);
        CHECK(!line.unsupported && line.wins==2);
    }
    return 0;
}
static int big_bags() {
    Input p=ambush(true);
    Board& b=p.board;
    b.bag_slots=b.bag_count=6;
    for (int i=1;i<=6;++i) { b.stock[i]=1; b.potions|=1<<i; }
    Plan plan={}; plan.length=plan.turns=1;
    unsigned doses=0;
    for (int i=1;i<=6;++i) doses|=unsigned(i)<<(5*(i-1));
    Board after=b;
    CHECK(take_sequence(p,after,plan,doses));
    CHECK(!after.bag_count && after.consumptions==6 && plan.before[1]==doses);
    CHECK(!take_item(p,after,plan,SHIELD));
    p=ambush(true);
    p.board.stock[HEAL]=2; p.board.stock[DICE]=1;
    p.board.bag_slots=p.board.bag_count=6; p.board.units[0].maximum=8;
    p.board.potions|=(1<<HEAL)|(1<<DICE);
    Prefix state={}; state.board=p.board;
    CHECK(!use_at(p,state,DICE));
    CHECK(use_at(p,state,HEAL) && use_at(p,state,HEAL));
    CHECK(!use_at(p,state,HEAL) && state.board.bag_count==4);
    CHECK(state.plan.uses==2 && state.plan.potion==HEAL && state.plan.before[0]==HEAL);
    return 0;
}
static int conserve() {
    // A quicker win can save a shield and replace a spent item in a full bag.
    Plan slow={};
    slow.complete=slow.clear=slow.alive=slow.shield_breaks=1;
    slow.turns=slow.length=4;
    Plan fast=slow;
    fast.shield_breaks=0; fast.turns=fast.length=fast.uses=1;
    fast.potion=COOL; fast.trade=fast.collected=fast.stock_gain=1;
    CHECK(clean_win(slow) && clean_win(fast));
    CHECK(compare_plan(slow,fast)>0 && compare_plan(fast,slow)<0);
    CHECK(!injury_branch(slow,fast));
    static Output pick;
    pick.compared_depth=12;
    offer(pick,fast); offer(pick,slow); select_policy(pick);
    CHECK(pick.best.length==4 && !pick.best.uses && pick.best.shield_breaks==1);

    // An incomplete reveal cannot certify a win. It does not authorize spending.
    slow.split=slow.samples=1; slow.span=2;
    out.certified={}; offer(out,slow);
    CHECK(!out.certified.length && compare_plan(fast,slow)<0);
    slow.samples=2;
    offer(out,slow); offer(out,fast);
    out.best=fast; select_policy(out);
    CHECK(clean_win(out.best) && !out.best.uses && out.best.shield_breaks==1);
    out.best=fast; out.best.lost=out.best.hits=1;
    out.dice_checked=out.dice_outcomes=2;
    out.dice_baseline=DEATH_RISK; out.dice_worst=0;
    select_policy(out);
    choose_dice(&out);
    CHECK(clean_win(out.best) && !out.best.uses && !out.best.potion && out.best.turns==4);
    return 0;
}

int main() {
    if (big_bags()) return 1;
    if (test(false) || test(true)) return 1;
    Input p=ambush(true);
    p.board.units[2].flags=FREEZABLE;
    p.board.bag_count=1; p.board.potions=1<<COOL;
    p.board.stock[MASS_CURSE]=p.board.stock[SHIELD]=0;
    Exact ordinary={p}; ordinary.search(p.board,0);
    CHECK(!ordinary.unsupported && ordinary.wins>0);
    if (conserve()) return 1;
    printf("Three-potion regression passed\n");
    return 0;
}
