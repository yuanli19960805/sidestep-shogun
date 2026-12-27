// CPU only. Use the solver directory from the assembled source tree.
// clang++ -std=c++14 -I solver tests/Frontier.cpp -o frontier_test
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
#define CHECK(test) do { if (!(test)) { printf("Frontier.cpp line %d failed: %s\n",__LINE__,#test); return 1; } } while (0)

static Request request;
static Work work;
static Output out;

static Input duel() {
    Input p={};
    for (int i=0;i<96;++i) p.kinds[i]=i;
    p.standard[U_KATANA]=1;
    Attack& a=p.defs[1];
    a.kind=DIRECT; a.target=-1;
    a.value=a.first=a.direction=a.count=a.offsets[0]=1;
    Board& b=p.board;
    b.count=b.cells=2; b.wave=999; b.lights=-1; b.special=NO_SPECIAL; b.two_way=-1;
    Unit& hero=b.units[0];
    hero.kind=HERO; hero.hp=hero.maximum=hero.facing=1;
    Unit& foe=b.units[1];
    foe.kind=ASHIGARU; foe.hp=foe.maximum=foe.cell=1;
    foe.facing=-1; foe.flags=QUICK|FREEZABLE; foe.next=foe.last=-1;
    b.tiles_count=1; b.tiles[0]={{1,1,-1,PLAIN},0,4,1,1};
    p.mindfulness=1;
    return p;
}

static int guards() {
    Lane a={}; a.board=duel().board;
    a.plan.length=a.plan.turns=1;
    a.plan.actions[0]={WAIT,-1,-1,-1};
    Lane b=a;
    CHECK(equivalent_frontier(a,b,0,1)==1 && !equivalent_frontier(b,a,1,0));
    // Force the same hash even for distinct positions.
    #define SEPARATE(change) do { b=a; change; CHECK(!equivalent_frontier(a,b,0,1)); \
        CHECK(!equivalent_frontier(b,a,1,0)); } while (0)
    SEPARATE(++b.plan.turns);
    SEPARATE(b.plan.actions[0].kind=FLIP);
    SEPARATE(b.plan.split=1);
    SEPARATE(b.plan.model_unknown=8);
    SEPARATE(b.plan.collected=1);
    SEPARATE(b.board.free_flip_used=1);
    SEPARATE(b.board.units[0].shield=1);
    SEPARATE(b.board.units[0].facing=-1);
    SEPARATE(b.board.units[1].ai_wait=1);
    SEPARATE(b.board.units[1].action=FIRE);
    SEPARATE(b.board.stock[SHIELD]=1);
    SEPARATE(b.board.uncertain_loot=1<<HEAL);
    SEPARATE(++b.board.tiles[0].charge);
    SEPARATE(++b.board.swap_charge);
    SEPARATE(++b.board.copy_slot);
    SEPARATE(++b.board.wave);
    SEPARATE(++b.board.queued);
    #undef SEPARATE
    b=a; ++b.plan.shield_breaks;
    CHECK(equivalent_frontier(a,b,1,0)==2);
    CHECK(!equivalent_frontier(b,a,0,1));
    ++a.plan.hits;
    CHECK(!equivalent_frontier(a,b,0,1) && !equivalent_frontier(b,a,1,0));
    // Position equality is insufficient when a light or a hidden reply
    // still depends on the opening commitment.
    request.data=duel();
    RiskWork& s=work.rescue;
    s.n=s.width=2;
    work.lanes[0][0]=work.lanes[0][1]=a;
    s.heads[0]=2; s.link[1]=1; s.link[0]=0;
    for (int mode=0;mode<3;++mode) {
        s.counts[0]=s.counts[1]=-1;
        out.extra.draw_roots=mode==1;
        request.data.board.lights=mode==2?0:-1;
        threadIdx.x=1; risk_merge(&request,&work,&out,0);
        CHECK((s.counts[1]>0)==(mode!=0));
    }
    threadIdx.x=0;
    return 0;
}

struct Search { Plan best; int clean, examined, merged; };

// Enumerate every available continuation without any beam limits. Optionally
// call the actual risk_merge after each layer, varying hash-chain order.
static int explore(const Input& p,int horizon,int mode,Search& result) {
    request.data=p;
    out.extra.draw_roots=0;
    RiskWork& s=work.rescue;
    s.width=BASE_WIDTH;
    Lane* start=work.lanes[1];
    int count=0;
    for (int item=0;item<DICE;++item) if (can_change_board(p,item)) {
        Lane& n=start[count++];
        n.board=p.board; n.plan={}; n.plan.alive=1; n.plan.potion=item;
        n.plan.first_progress=horizon+1;
        potion(p,n.board,item);
        n.trials=1;
    }
    for (int level=0;level<2*horizon && count;++level) {
        Lane* from=work.lanes[(level+1)&1];
        Lane* to=work.lanes[level&1];
        int next=0;
        for (int i=0;i<count;++i) if (from[i].trials) {
            RiskMoves all={-1,0,0,-1,{}};
            rescue_options(p,from[i].board,from[i].plan,all);
            for (int j=0;j<all.count;++j) {
                RiskMoves pick={j,0,0,-1,{}};
                rescue_options(p,from[i].board,from[i].plan,pick);
                CHECK(pick.selected>=0);
                Board b=from[i].board;
                Plan r=from[i].plan;
                if (pick.selected) CHECK(take_sequence(p,b,r,pick.selected));
                int equips=move_equips(b,pick.move);
                Events e={}; step(p,b,pick.move,e); ++result.examined;
                if (!acceptable(b,pick.move,e)) continue;
                CHECK(!b.unknown && !b.chance_count && !b.invalid);
                record_move(r,b,pick.move,e,horizon,true,equips);
                if (finished(b) || r.turns==horizon) {
                    close_plan(r,b,horizon);
                    CHECK(r.length);
                    result.clean+=solved_unhurt(r);
                    if (!result.best.length || compare_plan(r,result.best,false)>0) result.best=r;
                } else {
                    CHECK(next<s.width);
                    Lane& lane=to[next++];
                    lane.board=b; lane.plan=r; lane.trials=1;
                    lane.search_id=(int)risk_bucket(b,r);
                }
            }
        }
        count=next;
        if (!mode) continue;
        __builtin_memset(s.heads,0,sizeof(s.heads));
        s.n=count;
        for (int k=0;k<count;++k) {
            int j=mode==1?k:count-k-1;
            int slot=to[j].search_id&(2*s.width-1);
            s.link[j]=s.heads[slot]; s.heads[slot]=j+1; s.counts[j]=-1;
        }
        for (int k=0;k<count;++k) {
            int j=mode==1?count-k-1:k;
            threadIdx.x=j; risk_merge(&request,&work,&out,level);
            to[j].trials=s.counts[j]>0;
            result.merged+=!to[j].trials;
        }
        threadIdx.x=0;
    }
    CHECK(result.best.length);
    return 0;
}

static int primary_duel() {
    // Verify the search actually selects the unique solution found by
    // exhaustive enumeration, before any review or rescue can intervene.
    static Openings pools[POTION_ARMS];
    static Journal journal;
    request.data=duel(); request.seq=request.turn=-1;
    request.depth=12; request.budget=ROUTES;
    __builtin_memset(&out,0,sizeof(out));
    for (int i=0;i<POTION_ARMS;++i) { threadIdx.x=i; v8_begin(&request,pools,&work,&out,&journal); }
    for (int i=0;i<ROOTS;++i) { threadIdx.x=i; v8_openings(&request,pools,&work); }
    threadIdx.x=0; v8_pack(&request,pools,&work,&out);
    for (int i=0;i<work.n;++i) { threadIdx.x=i; v8_seed(&request,pools,&work,&out); }
    for (int stage=0;stage<2;++stage)
        for (int i=0;i<work.n;++i) { threadIdx.x=i; v8_layer(&request,pools,&work,&out,stage); }
    threadIdx.x=0; v8_reserve(&work,&out);
    CHECK(work.extra==0);
    v8_reduce(&work,&out);
    v8_choose(&request,&work,&out);
    const Plan& win=out.best;
    CHECK(solved_unhurt(win) && win.length==3 && win.turns==3);
    CHECK(win.actions[0].kind==WAIT && win.actions[1].kind==WAIT && win.actions[2].kind==FIRE);
    return 0;
}
static int searches() {
    // Mindfulness charges the tile twice on Wait and once on Turn.
    // The adjacent Quick enemy loads on turn two and strikes on turn three.
    // The hero has one HP and a Free Play tile needing four more charges.
    Input p=duel();
    Search exact={};
    CHECK(!explore(p,3,0,exact));
    CHECK(exact.clean==1 && exact.best.turns==3);
    CHECK(exact.best.actions[0].kind==WAIT && exact.best.actions[1].kind==WAIT &&
          exact.best.actions[2].kind==FIRE && !exact.best.lost);
    int merged=0,full=0,reduced=0;
    for (int i=0;i<16;++i) {
        p=duel(); p.mindfulness=!!(i&1); p.free_flip=!!(i&2);
        p.board.units[0].shield=!!(i&4);
        if (i&8) {
            p.board.bag_count=p.board.bag_slots=2;
            p.board.stock[COOL]=p.board.stock[SHIELD]=1;
            p.board.potions=(1<<SHIELD)|(1<<COOL);
        }
        Search raw={},forward={},reverse={};
        CHECK(!explore(p,4,0,raw));
        CHECK(!explore(p,4,1,forward));
        CHECK(!explore(p,4,2,reverse));
        CHECK(!compare_plan(raw.best,forward.best,false));
        CHECK(!compare_plan(raw.best,reverse.best,false));
        CHECK(forward.merged==reverse.merged && forward.examined==reverse.examined);
        merged+=forward.merged; full+=raw.examined; reduced+=forward.examined;
    }
    CHECK(merged>0 && full>reduced);
    printf("16 cases: %d edges exhaustive, %d after merging, %d merged nodes\n",full,reduced,merged);
    return 0;
}
static Plan candidate(int root,int progress) {
    Plan p={};
    p.root=root; p.alive=1; p.horizon=p.length=p.turns=MAIN_LIMIT;
    p.progress=progress>0; p.first_progress=progress?progress:MAIN_LIMIT+1;
    return p;
}
static void window(int idle,int progress) {
    out.hybrid={};
    out.hybrid.idle=idle; out.hybrid.remaining=hi(0,DEPTH-idle);
    out.best=candidate(0,progress); out.count=0;
}
static int deadlines() {
    CHECK(DEPTH==24);
    // With no legal immediate hit, select the earliest verified setup.
    window(24,0);
    out.plans[0]=candidate(1,4); out.plans[1]=candidate(2,2);
    out.plans[2]=candidate(3,1); out.plans[2].alive=0;
    out.plans[3]=candidate(4,1); out.plans[3].reply_partial=1;
    out.plans[4]=candidate(5,1); out.plans[4].revived=1;
    out.plans[5]=candidate(6,1); out.plans[5].model_unknown=8;
    out.count=6; respect_window(out);
    CHECK(out.best.root==2 && out.hybrid.stalled_guard==3);
    window(24,0);
    out.plans[0]=candidate(1,0); out.count=1;
    respect_window(out);
    CHECK(out.best.root==0 && out.hybrid.stalled_guard==4);
    // An already proved clean win survives a competing immediate hit.
    window(24,3); out.best.complete=out.best.clear=1;
    out.plans[0]=candidate(1,1); out.count=1;
    respect_window(out);
    CHECK(out.best.root==0 && solved_unhurt(out.best));
    // With 22 idle turns, two more paid actions remain. At 23, prefer
    // progress on the next action when doing so costs no extra health.
    window(22,2); out.count=1; respect_window(out);
    CHECK(out.best.root==0 && out.hybrid.stalled_guard==0);
    window(23,2); out.count=1; respect_window(out);
    CHECK(out.best.root==1 && out.hybrid.stalled_guard==3);
    window(24,2); out.count=1; respect_window(out);
    CHECK(out.best.root==1 && out.hybrid.stalled_guard==3);
    window(23,0); out.count=1; out.plans[0].hits=out.plans[0].lost=1;
    respect_window(out);
    CHECK(out.best.root==0);
    window(22,0); out.count=1; out.plans[0]=candidate(1,2);
    respect_window(out);
    CHECK(out.best.root==1 && out.hybrid.stalled_guard==2);
    // A later scout cannot erase the deadline at equal cost, but avoiding
    // a hit has priority over an earlier opening.
    work.stalled=DEPTH; work.due=1;
    ExtraReport x={}; x.flags=X_REPEAT;
    Plan prompt=candidate(1,1), slow=candidate(2,3);
    CHECK(!should_replace(work,x,slow,prompt));
    prompt.hits=prompt.lost=1;
    CHECK(should_replace(work,x,slow,prompt));
    slow.complete=slow.clear=1;
    CHECK(should_replace(work,x,slow,prompt));
    window(24,0); out.count=1; out.best.split=1;
    respect_window(out);
    CHECK(out.best.root==0 && out.hybrid.stalled_guard==4);
    return 0;
}
// Use distinct prefixes so deduplication cannot hide an over-budget draw.
static int reserve_draws(int limit) {
    CHECK(work.n>0 && work.n<=ROUTES);
    int before=out.attempts;
    for (int i=0;i<work.n;++i) {
        Plan& row=work.rows[i];
        row={}; row.length=MAIN_LIMIT; row.split=1; row.span=3;
        for (int j=0;j<row.length;++j) row.actions[j].kind=(i>>j)&1 ? LEFT : RIGHT;
    }
    v8_reserve(&work,&out);
    CHECK(!out.duplicates && !out.incomplete);
    CHECK(work.extra%2==0 && work.n+work.extra<=work.base_cap);
    CHECK(out.attempts==before+work.n+work.extra && out.attempts<=limit);
    return 0;
}
static int capped_batches(int unit,bool danger) {
    Request q={}; q.data=duel(); q.seq=-1; q.depth=12;
    q.data.board.units[0].hp=5;
    q.data.board.stock[DICE]=1; q.data.board.potions=1<<DICE;
    q.data.pool_count=q.data.intent_pools=1; q.data.pools[0].mask=7;
    q.budget=unit; q.adaptive=1;
    static Openings pools[POTION_ARMS];
    pools[0].count=1; pools[0].items[0].seconds=1;
    __builtin_memset(&out,0,sizeof(out));
    work.repeat=work.stalled=work.seed_count=0;
    v8_pack(&q,pools,&work,&out);
    CHECK(work.dice_budget==dice_size(q.data) && work.dice_budget>0);
    CHECK(!reserve_draws(unit-work.dice_budget) && work.extra>0);
    CHECK(out.budget==unit);

    out.best=candidate(0,1);
    if (danger) out.best.hits=out.best.lost=1;
    out.dice_checked=work.dice_budget;
    v8_end(&q,pools,&out,nullptr);
    int limit=unit;
    static Journal journal;
    extra_probe(&q,&work,&out,&journal);
    CHECK(out.budget==limit && out.attempts<=unit);
    while (out.attempts<limit) {
        breadth_begin(&q,&work,&out);
        CHECK(!reserve_draws(limit) && out.budget==limit);
    }
    breadth_begin(&q,&work,&out);
    CHECK(!work.n && !work.extra && out.attempts==limit);
    CHECK(out.primary+out.siblings+out.dice_trials==out.attempts);
    return 0;
}
static int pair_spacing(int n,int pairs) {
    int previous=-1;
    for (int i=0;i<n;++i) {
        int slot=pair_slot(i,n,pairs);
        CHECK(slot>previous && slot<pairs);
        long long scaled=(long long)i*pairs;
        CHECK((long long)slot*n<=scaled && scaled<(long long)(slot+1)*n);
        previous=slot;
    }
    return 0;
}
static int budgets() {
    Request q={}; q.data.board.units[0].hp=5;
    work.firsts=work.pairs=1; work.repeat=work.combos=0;
    out.extra={}; out.roots_truncated=0;
    for (int unit=ROUTES/4;unit<=ROUTES;unit*=2) {
        q.adaptive=1; q.budget=work.limit=out.budget=unit;
        q.seq=-1;
        static Journal journal;
        out.best=candidate(0,1); out.best.complete=out.best.clear=1;
        extra_probe(&q,&work,&out,&journal);
        CHECK(out.budget==unit && out.extra.first_budget==unit);
        out.best.shield_breaks=1;
        extra_probe(&q,&work,&out,&journal);
        CHECK(out.budget==unit && out.extra.first_budget==unit);
        out.best.shield_breaks=0; out.best.uses=1;
        extra_probe(&q,&work,&out,&journal);
        CHECK(out.budget==unit && out.extra.first_budget==unit);
        out.best.uses=0; out.best.hits=out.best.lost=1;
        extra_probe(&q,&work,&out,&journal);
        CHECK(out.budget==unit && out.extra.first_budget==unit);
        q.adaptive=0;
        extra_probe(&q,&work,&out,&journal);
        CHECK(out.budget==unit && out.extra.first_budget==unit);
        q.adaptive=1;
        out.best=candidate(0,1);
        extra_probe(&q,&work,&out,&journal);
        CHECK(out.budget==unit && out.extra.first_budget==unit);
        out.best.reply_partial=1;
        extra_probe(&q,&work,&out,&journal);
        CHECK(out.budget==unit && out.extra.first_budget==unit);
        out.best.reply_partial=0; out.best.potion=DICE; out.best.uses=1;
        extra_probe(&q,&work,&out,&journal);
        CHECK(out.budget==unit && out.extra.first_budget==unit);
    }
    // Cover partial and full batches, then force the product above 32 bits.
    for (int pairs=1;pairs<=32;++pairs) for (int n=1;n<=pairs;++n)
        CHECK(!pair_spacing(n,pairs));
    CHECK(!pair_spacing(ROUTES,ROOTS*MAX_FIRST));
    CHECK(!capped_batches(ROUTES/4,false));
    CHECK(!capped_batches(ROUTES/4,true));
    return 0;
}

static int schedules() {
    __builtin_memset(&out,0,sizeof(out));
    __builtin_memset(&work,0,sizeof(work));
    Request q={}; q.depth=12; q.seq=-1; q.adaptive=1; q.budget=2560;
    work.depth=work.goal=12; work.focus_n=work.firsts=4; work.pairs=30;
    work.limit=out.budget=q.budget; out.attempts=2048; out.compared_depth=12;
    work.best=0; work.runner=1; out.count=4;
    for (int i=0;i<4;++i) {
        Plan& p=out.plans[i]; p=candidate(i,3); p.length=p.turns=p.horizon=12;
        p.span=1;p.actions[0].kind=i+1;
        work.focus[i]=i;
    }
    for (int i=0;i<8;++i) {
        q.data.board.units[0].hp=(i&1)?1:7; work.stalled=(i&2)?5:0; work.repeat=(i&4);
        out.plans[0].urgent=out.plans[0].hits=i&1;
        allocate_search(q,work,out); CHECK(q.depth==12 && q.budget==2560);
        v8_schedule(&q,&work,&out,REVIEW);
        CHECK(work.n==256 && work.base_cap==256 && work.more && out.review==256);
        CHECK(out.min_reviews==64 && out.max_reviews==64);
    }
    out.plans[0].urgent=out.plans[0].hits=work.repeat=work.stalled=0;
    for(int i=0;i<4;++i) out.plans[i].boundary=1;
    v8_schedule(&q,&work,&out,REVIEW);
    CHECK(!work.more && work.n==512 && work.base_cap==512);
    for(int i=0;i<4;++i) out.plans[i].boundary=0;
    out.plans[0].boundary=1;out.plans[0].turns=7;out.plans[0].model_unknown=1;
    CHECK(!needs_continuation(work,out));
    work.stalled=1;CHECK(needs_continuation(work,out));work.stalled=0;
    out.plans[0].uses=1;CHECK(needs_continuation(work,out));out.plans[0].uses=0;
    out.plans[0].shield_breaks=1;CHECK(needs_continuation(work,out));out.plans[0].shield_breaks=0;
    out.plans[0].reply_partial=1;CHECK(needs_continuation(work,out));out.plans[0].reply_partial=0;
    out.plans[0].model_unknown=8;CHECK(needs_continuation(work,out));
    out.plans[0].boundary=out.plans[0].model_unknown=0;out.plans[0].turns=12;
    for(int i=0;i<4;++i) out.plans[i].model_unknown=16;
    CHECK(!needs_continuation(work,out));
    out.plans[2].model_unknown=64;
    CHECK(needs_continuation(work,out));
    out.plans[2].sampled_events=1;
    CHECK(!needs_continuation(work,out));
    out.plans[2].sampled_events=0;out.plans[2].split=3;out.plans[2].span=4;out.plans[2].samples=3;
    CHECK(!needs_continuation(work,out));
    out.plans[2].samples=4;CHECK(needs_continuation(work,out));
    out.plans[2].samples=out.plans[2].split=0;out.plans[2].span=1;
    for(int i=0;i<4;++i) out.plans[i].model_unknown=0;
    out.certified=out.plans[1];out.certified.complete=out.certified.clear=1;
    CHECK(!needs_continuation(work,out));
    out.certified.shield_breaks=1;CHECK(needs_continuation(work,out));out.certified.shield_breaks=0;
    out.certified.uses=1;CHECK(needs_continuation(work,out));out.certified.uses=0;
    out.certified.length=13;CHECK(needs_continuation(work,out));
    out.certified={};
    work.dice_budget=30;work.combos=1; q.data.intent_pools=1;
    for(int i=0;i<4;++i) out.plans[i].span=3;
    v8_schedule(&q,&work,&out,REVIEW);
    CHECK(work.more && work.n%4==0 && work.n*3<=work.base_cap);
    CHECK(work.base_cap==242 && work.base_cap+work.dice_budget+out.attempts<=work.limit);
    work.combos=work.dice_budget=q.data.intent_pools=0;
    for(int i=0;i<4;++i) out.plans[i].span=1;
    v8_schedule(&q,&work,&out,REVIEW);
    out.attempts+=work.n;
    v8_schedule(&q,&work,&out,EXTEND);
    CHECK(work.goal==16 && work.n==256 && out.extension==256 && out.attempts+work.n==2560);
    work.n=1; work.extra=0;work.base[0]=0;
    work.rows[0]=out.plans[0];work.rows[0].horizon=16; work.rows[0].turns=work.rows[0].length=16;
    v8_reduce(&work,&out);
    CHECK(work.best==0 && work.runner==1 && out.compared_depth==12 && out.incomplete==1);
    CHECK(out.plans[0].horizon==12);
    work.n=4;
    for (int i=0;i<4;++i) {
        work.base[i]=i; work.rows[i]=out.plans[i];work.rows[i].horizon=16;
        work.rows[i].length=work.rows[i].turns=16;work.rows[i].actions[0].kind=i+1;
        work.ext_winner[i]=-1;
    }
    v8_reduce(&work,&out);
    CHECK(out.compared_depth==16 && work.best>=4 && work.runner>=4);
    Plan a=out.plans[1];a.boundary=1;
    int old=admit(work,out,a);a.horizon=16;int deep=admit(work,out,a);
    CHECK(old>=0 && deep>=0 && old!=deep && out.plans[old].horizon==12);
    printf("12/16 schedule tests passed\n");
    return 0;
}

int main() {
    if (guards() || searches() || primary_duel() || deadlines() || budgets() || schedules()) return 1;
    printf("Frontier tests passed\n");
    return 0;
}
