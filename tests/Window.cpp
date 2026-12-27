// CPU only. Use the solver directory from the assembled source tree.
// clang++ -std=c++14 -I solver tests/Window.cpp -o window_test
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
#define CHECK(test) do { if (!(test)) { printf("Window.cpp line %d failed: %s\n",__LINE__,#test); return 1; } } while (0)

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
static int advancing() {
    window(18,5);
    work.due=work.window=6; work.stalled=18;
    ExtraReport x={};x.flags=X_EDGE;
    Plan slow=candidate(1,18); slow.horizon=slow.turns=slow.length=24;
    Plan earlier=candidate(2,5); earlier.urgent=1;
    CHECK(!should_replace(work,x,slow,earlier));
    CHECK(!supplemental_better(slow,earlier,out));
    CHECK(defers_progress(slow,earlier,6));
    Plan beyond=candidate(3,9);
    CHECK(!should_replace(work,x,slow,beyond));
    CHECK(!defers_progress(beyond,slow,6));
    CHECK(!defers_progress(slow,earlier,0));
    CHECK(!defers_progress(earlier,slow,6));
    Plan safe=earlier; safe.hits=1;
    CHECK(should_replace(work,x,slow,safe));
    safe=earlier; safe.shield_breaks=1;
    CHECK(should_replace(work,x,slow,safe));
    safe=earlier; safe.reply_partial=1;
    CHECK(!defers_progress(slow,safe,6));
    slow.complete=slow.clear=1;
    CHECK(should_replace(work,x,slow,earlier));
    CHECK(supplemental_better(slow,earlier,out));
    window(4,7);out.hybrid.remaining=1;
    out.plans[0]=candidate(1,1);out.count=1;
    respect_window(out);
    CHECK(out.best.root==1 && out.hybrid.stalled_guard==3);
    for (int i=0;i<13;i++) {
        window(4,7);out.hybrid.remaining=1;
        Plan a=candidate(1,1);
        switch (i) {
            case 0:a.hits=1;break;
            case 1:a.first_hits=1;break;
            case 2:a.lost=1;break;
            case 3:a.shield_breaks=1;break;
            case 4:a.uses=a.trade=1;break;
            case 5:a.potion=DICE;a.uses=1;break;
            case 6:a.reply_partial=1;break;
            case 7:a.response=HIT_UNIT;break;
            case 8:a.light_cost=1;break;
            case 9:a.split=2;a.span=4;a.samples=3;break;
            case 10:a.horizon=a.turns=12;break;
            case 11:a.model_unknown=8;break;
            case 12:a.revived=1;break;
        }
        out.plans[0]=a;out.count=1;respect_window(out);
        CHECK(out.best.root==0);
    }
    window(5,8);out.hybrid.remaining=2;
    Plan two=candidate(4,2);two.split=3;two.samples=two.span=4;
    out.plans[0]=two;out.count=1;respect_window(out);CHECK(out.best.root==4);
    window(10,7);out.hybrid.remaining=1;
    out.best.clear=out.best.complete=1;
    out.plans[0]=candidate(6,1);out.count=1;
    respect_window(out);CHECK(clean_win(out.best) && !out.best.root);
    out.certified=out.best;out.best=out.plans[0];
    out.best.complete=out.best.clear=1;out.best.uses=out.best.trade=1;
    guard_win(out);CHECK(clean_win(out.best) && !out.best.uses && !out.best.root);
    window(5,1);out.hybrid.remaining=1;out.best.urgent=1;
    MValue v={};v.type=2;v.first=4;v.turns=4;
    Plan z=candidate(8,4);z.boundary=1;
    CHECK(m_promote(out,v,z)==0);
    v.type=3;z.complete=z.clear=1;
    CHECK(m_promote(out,v,z)==1);
    return 0;
}
static int chronology() {
    static Journal j;
    Request q={};q.seq=24;q.turn=8;q.room=7;q.depth=12;q.adaptive=1;
    q.data=duel();q.data.board.units[1].hp=q.data.board.units[1].maximum=8;
    q.data.board.units[1].ice=5;  // Three safe waits. Thawing changes the board.
    journal_begin(q,j,work);
    CHECK(!work.stalled && !j.deadline && !work.window);
    for(int k=0;k<3;k++) {
        j.previous=candidate(1,8);
        j.previous.actions[0]={WAIT,-1,-1,-1};
        Input ss=q.data;Events e={};step(q.data,ss.board,j.previous.actions[0],e);
        CHECK(!e.damage && !e.kills && !ss.board.chance_count && !e.hits && ss.board.units[0].hp==1);
        for(int n=0;n<ss.board.count;n++)ss.board.units[n].moved=0;
        q.data=ss;q.prev_action=WAIT;++q.seq;++q.turn;
        journal_begin(q,j,work);
        CHECK(work.matched && work.stalled==k+1 && j.deadline==16 && work.window==7-k);
        journal_begin(q,j,work);
        CHECK(j.stalled==k+1 && j.deadline==16);
    }
    q.data.board.units[1].hp--;q.seq++;q.turn++;
    journal_begin(q,j,work);
    CHECK(!j.deadline && !work.stalled && !work.window);
    j.deadline=18;
    q.seq++;q.turn++;q.data.board.units[0].shield=1;
    journal_begin(q,j,work);
    CHECK(!work.matched && !j.deadline);
    ++q.room;++q.seq;++q.turn;
    journal_begin(q,j,work);
    CHECK(!work.stalled && !j.deadline && !j.previous.length);
    q.data=duel();q.reset=1;++q.seq;
    journal_begin(q,j,work);q.reset=0;
    for(int i=0;i<3;i++) {
        j.previous=candidate(1,8);
        j.previous.actions[0]={WAIT,-1,-1,-1};
        Input ss=q.data;Events e={};step(q.data,ss.board,j.previous.actions[0],e);
        for(int n=0;n<ss.board.count;n++)ss.board.units[n].moved=0;
        q.data=ss;++q.seq;++q.turn;journal_begin(q,j,work);
    }
    CHECK(q.data.board.units[0].hp==0 && !work.matched && !j.deadline);
    return 0;
}
static int lower_bounds() {
    Plan win={};
    win.alive=win.complete=win.clear=1; win.length=win.policy_commands=5;
    win.policy_equips=2; win.turns=4;
    Plan line={}; line.alive=1;line.length=4;line.turns=4;line.policy_equips=2;
    CHECK(!beyond_finish(line,win));
    ++line.length; CHECK(beyond_finish(line,win)); --line.length;
    ++line.policy_equips; CHECK(beyond_finish(line,win)); --line.policy_equips;
    win.uses=1; line.length=20;line.shield_breaks=1;
    CHECK(!beyond_finish(line,win));
    win.uses=0;line.length=1;CHECK(beyond_finish(line,win));
    win.shield_breaks=1; line.shield_breaks=0; line.length=8;
    CHECK(!beyond_finish(line,win));
    line.uses=1;CHECK(beyond_finish(line,win));
    line.uses=0;line.hits=1; CHECK(beyond_finish(line,win));
    line.hits=0;line.lost=1; CHECK(beyond_finish(line,win));
    win.split=2;win.span=3;win.samples=2; CHECK(!beyond_finish(line,win));
    win.samples=3;CHECK(beyond_finish(line,win));line.split=1;CHECK(!beyond_finish(line,win));
    line.split=0;win.complete=0;CHECK(!beyond_finish(line,win));
    win.complete=1;win.sampled_events=1;CHECK(!beyond_finish(line,win));
    return 0;
}
static int reach_mask() {
    Board b={};b.cells=12;b.count=4;
    for(int i=0;i<4;++i)b.units[i].hp=2;
    b.units[3].cell=9;
    int total=0;
    for(int dir=-1;dir<=1;dir+=2) for(int cell=0;cell<12;++cell)
    for(int victim=0;victim<12;++victim) for(int block=0;block<12;++block)
    for(int choice=0;choice<5;++choice) {
        b.units[0].cell=victim;b.units[1].cell=cell;b.units[1].facing=dir;
        b.units[2].cell=block;b.units[2].flags=(block%3==2?HOVERING:0);
        Attack a={};a.first=choice!=4;a.count=choice==3?2:choice==2?4:11;
        for(int i=0;i<a.count;++i) {
            int off=choice==1?-i-1:choice==2?2*i-3:i+1;
            a.offsets[i]=off; a.reach|=1u<<(CELLS-1+off);
        }
        if (choice==0 || choice==3) a.reach|=1u<<(2*CELLS);
        int slow[RANGE],fast[RANGE],n=0;
        for(int j=0;j<a.count;++j) {
            int t=at(b,cell+dir*a.offsets[j]);
            if (t<0) continue;
            slow[n++]=t;
            if(a.first)break;
        }
        CHECK(n==targets(b,1,a,fast));
        for(int k=0;k<n;++k) {
            CHECK(slow[k]==fast[k]);
            CHECK(range_possible(b.units[1],a,b.units[slow[k]].cell));
        }
        ++total;
    }
    printf("Reach: %d matching cases\n",total);
    return 0;
}
static int carry_cases() {
    Plan a=candidate(1,2),b=candidate(2,2);
    a.policy_equips=b.policy_equips=1;
    a.actions[0]={RIGHT,-1,-1,-1}; a.actions[1]={LOAD,0,-1,-1};
    b.actions[0]={LEFT,-1,-1,-1}; b.actions[1]={WAIT,-1,-1,-1};
    Plan prior=a;prior.length=2;
    CHECK(retain_route(a,b,prior,2));
    CHECK(!retain_route(a,b,prior,1));
    a.hits=1; CHECK(!retain_route(a,b,prior,2)); a.hits=0;
    a.shield_breaks=1; CHECK(!retain_route(a,b,prior,2)); a.shield_breaks=0;
    a.uses=1; CHECK(!retain_route(a,b,prior,2)); a.uses=0;
    a.first_progress=3; CHECK(!retain_route(a,b,prior,5));a.first_progress=2;
    a.model_unknown=256; CHECK(!retain_route(a,b,prior,3));a.model_unknown=0;
    a.actions[1]=b.actions[1]; CHECK(!retain_route(a,b,prior,3));a.actions[1]=prior.actions[1];
    a.split=1;a.span=2;a.samples=1;CHECK(!retain_route(a,b,prior,3));a.split=0;
    b.complete=b.clear=1;CHECK(!retain_route(a,b,prior,3));
    a.complete=a.clear=1; a.policy_equips=b.policy_equips=1;
    CHECK(retain_route(a,b,prior,3)); --b.length;--b.turns;
    CHECK(!retain_route(a,b,prior,3));++b.length;++b.turns;
    static Journal h;
    static Request q;
    work.prior=prior; work.matched=0;out.best=b;out.certified={};out.plans[0]=a;out.count=1;
    keep_route(&q,&work,&out,&h);CHECK(out.best.root==b.root);
    work.matched=1;keep_route(&q,&work,&out,&h);
    CHECK(out.best.root==a.root && out.best.continued && h.previous.root==a.root);
    return 0;
}
int main() {
    if (lower_bounds() || reach_mask()) return 1;
    if (advancing() || chronology()) return 1;
    if (carry_cases()) return 1;
    printf("Progress window, late override, safety, full outcome and history checks passed\n");
}
