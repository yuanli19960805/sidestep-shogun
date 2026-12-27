// CPU only. Use the solver directory from the assembled source tree.
// clang++ -std=c++14 -I solver tests/ThreePotions.cpp -o threepotions_test
#define __device__
#define __global__
#define __noinline__
#define __shared__ static
#define __syncthreads()
#define __popc __builtin_popcount
#define __ffs __builtin_ffs
#define __expf __builtin_expf
#define __longlong_as_double(bits) __builtin_bit_cast(double, (long long)(bits))
static int __clz(unsigned n) { return n ? __builtin_clz(n) : 32; }
struct Dim { int x; };
static Dim blockIdx={0},threadIdx={0},blockDim={1};
template<class T> static T atomicAdd(T* p,T n) { T old=*p; *p+=n; return old; }
template<class T> static void atomicMin(T* p,T n) { if (*p>n) *p=n; }
template<class T> static void atomicMax(T* p,T n) { if (*p<n) *p=n; }
template<class T> static T atomicExch(T* p,T n) { T old=*p; *p=n; return old; }
#include "cuda_search.cu"

extern "C" int printf(const char*,...);
#define CHECK(test) do { if (!(test)) { printf("ThreePotions.cpp line %d failed: %s\n",__LINE__,#test); return 1; } } while (0)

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
        legal(b,visit,true);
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
    // Exercise the production opening table and decoder, with a single
    // virtual worker traversing all indices, including those above 127.
    work.firsts=1; out.best.length=1;
    risk_begin(&request,nullptr,&work,&out);
    RiskWork& s=work.rescue;
    int winning=0;
    for (int k=1;k<OPEN_SETS;++k) {
        int n=s.opening_ends[k]-s.opening_ends[k-1];
        unsigned doses=s.opening_masks[k];
        if (!n || !(doses>>10)) continue;
        for (int j=0;j<n;++j) {
            RiskEdge job={int(doses&15)*MAX_FIRST,int(doses>>5),{}};
            CHECK(pair_moves(p,doses&15,job.extra,j,job.move)==n);
            if (job.move.kind!=FIRE || job.move.a!=0) continue;
            Board b; Plan r;
            rescue_load(p,work,0,job,b,r);
            CHECK(!b.invalid && b.consumptions==3 && !b.bag_count);
            CHECK(r.potion==int(doses&15) && r.before[0]==doses>>5);
            Exact line={p};
            Events ev={}; step(p,b,job.move,ev);
            CHECK(!b.invalid && !ev.lost && !ev.hits && ev.shield_breaks==1);
            line.search(b,1);
            CHECK(!line.unsupported && line.wins==2);
            ++winning;
        }
    }
    CHECK(winning==6);
    return 0;
}
static int big_bags() {
    Input p=ambush(true);
    Board& b=p.board;
    b.bag_slots=b.bag_count=6;
    for (int i=1;i<=6;++i) { b.stock[i]=1; b.potions|=1<<i; }
    int seen[128]={},count=0;
    for (int k=TRIPLES;k<OPEN_SETS;++k) {
        unsigned prefix=inventory_prefix(b,k);
        if (!prefix) continue;
        int first=prefix&31,mask=0;
        for (unsigned d=prefix;d;d>>=5) {
            unsigned item=d&31;
            CHECK(item>=1 && item<=6 && !(mask&(1<<item)));
            mask|=1<<item;
        }
        CHECK(__popc(mask)>=4 && !(seen[mask]&(1<<first)));
        seen[mask]|=1<<first;
        ++count;
    }
    CHECK(count==96); // 15 subsets of four, six of five, one of six.
    for (int mask=0;mask<128;mask+=2)
        if (__popc(mask)>=4) CHECK(seen[mask]==mask);

    // Below the root a threatened position must be able to spend all six,
    // and those doses must survive serialization in a single before[] slot.
    Plan plan={}; plan.length=plan.turns=1; plan.actions[0]={WAIT,-1,-1,-1};
    RiskMoves options={-1,0,0,-1,{}};
    rescue_options(p,b,plan,options);
    int found=0,three=0;
    for (int j=0;j<options.count;++j) {
        RiskMoves v={j,0,0,-1,{}};
        rescue_options(p,b,plan,v);
        CHECK(v.selected>=0);
        if (v.move.kind!=FIRE || v.move.a!=0) continue;
        three+=v.selected==(COOL|(MASS_CURSE<<5)|(SHIELD<<10));
        if (!(v.selected>>25)) continue;
        Board after=b; Plan line=plan;
        CHECK(take_sequence(p,after,line,v.selected));
        CHECK(!after.bag_count && after.consumptions==6 && line.before[1]==unsigned(v.selected));
        CHECK(after.units[0].shield && after.units[0].hp==4 && after.units[1].facing==-1);
        ++found;
    }
    CHECK(found==1 && three==1);
    // A pair of identical healing items offers one possible first type.
    // The D6 cannot be folded into an unobserved multi-dose sequence.
    p=ambush(true);
    b.bag_slots=b.bag_count=6; b.units[0].maximum=8;
    b.stock[HEAL]=2; b.stock[DICE]=1; b.potions|=(1<<HEAL)|(1<<DICE);
    int firsts=0;
    for (int k=TRIPLES;k<OPEN_SETS;++k) {
        unsigned prefix=inventory_prefix(b,k);
        for (unsigned d=prefix;d;d>>=5) CHECK((d&31)!=DICE);
        if (!(prefix>>20)) continue;
        CHECK(!(firsts&(1<<(prefix&31))));
        firsts|=1<<(prefix&31);
        Board after=b; Plan line=plan;
        CHECK(take_sequence(p,after,line,prefix));
        CHECK(after.units[0].hp==7 && after.bag_count==1 && after.stock[DICE]==1);
    }
    CHECK(firsts==(b.potions&~(1<<DICE)));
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
    CHECK(compare_plan(slow,fast,false)>0 && compare_plan(fast,slow,true)<0);
    CHECK(rescue_better(slow,fast,0) && !rescue_better(fast,slow,1));
    CHECK(scout_better(slow,fast,1) && !scout_better(fast,slow,1));
    CHECK(should_replace(work,out.extra,slow,fast) && !should_replace(work,out.extra,fast,slow));
    CHECK(supplemental_better(slow,fast,out) && !supplemental_better(fast,slow,out));

    // An incomplete reveal cannot lock in the zero-item route.
    slow.split=slow.samples=1; slow.span=2;
    out.certified={}; retain_win(out,slow);
    CHECK(!out.certified.length && compare_plan(fast,slow,false)>0);
    slow.samples=2;
    retain_win(out,slow); retain_win(out,fast);
    out.best=fast; guard_win(out);
    CHECK(clean_win(out.best) && !out.best.uses && out.best.shield_breaks==1);
    out.best=fast; out.best.lost=out.best.hits=1;
    out.dice_checked=out.dice_outcomes=2;
    out.dice_baseline=DEATH_RISK; out.dice_worst=0;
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
