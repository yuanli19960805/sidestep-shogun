// CPU only. Use the solver directory from the assembled source tree.
// clang++ -std=c++14 -I solver tests/Mirror.cpp -o mirror_test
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
#define CHECK(x) do { if (!(x)) {printf("Mirror.cpp %d failed: %s\n",__LINE__,#x); return 1;} } while (0)

// The production graph stores boards immediately after MGraph. Only the
// root is expanded in these tests. Live successors remain explicitly open.
static struct { MGraph g; Board root; } arena;
static MGraph& g=arena.g;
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

// Single-node fixed point, including the optimistic escape test for cycles.
static void backup() {
    mirror_reset(&g); mirror_escape(&g,-1);
    int parity=0;
    for(int round=0;round<4;++round) {
        mirror_zero(&g); mirror_backup(&g,parity);
        parity^=1; mirror_escape(&g,parity);
    }
    mirror_read(&g,parity,!g.r.changed && !g.r.changedPolicy);
}
static int root(int edges=32) {
    for(int i=0;i<M_H;++i) g.linked[i]=0;
    mirror_init(&q,&g,1,edges,1,0);
    mirror_select(&q,&g,0,0); mirror_reserve(&g); mirror_emit(&q,&g);
    int n=g.r.edges;
    for(int i=0;i<n;++i) { threadIdx.x=i; mirror_probe(&q,&g,0,n); }
    threadIdx.x=0; mirror_offsets(&g,0,n);
    CHECK(g.r.size>=0);
    for(int i=0;i<n;++i) {
        threadIdx.x=i; mirror_expand(&q,&g,0,n); mirror_link(&g,0,n);
    }
    threadIdx.x=0;
    backup();
    return 0;
}
static int techniques() {
    for(int s=SWAP;s<=ONI_LEAP;++s) for(int face=-1;face<=1;face+=2) {
        q.data=duel(s,face);
        Board& b=q.data.board;
        AoOutcome o={};
        CHECK(ao_closed(ao_probe(q.data,b,{WAIT,-1,-1,-1},o)));
        CHECK((o.flags&AO_DEAD) && o.events.lost==1);
        CHECK(!root());
        CHECK(g.r.result==3 && !g.r.pn && g.r.worstTurns==1 && g.r.commands==1);
        Plan win={};
        CHECK(m_witness(q.data,g,win) && solved_unhurt(win));
        CHECK(win.actions[0].kind==LEFT || win.actions[0].kind==RIGHT);
        CHECK(ao_closed(ao_probe(q.data,b,win.actions[0],o)));
        CHECK(o.board.won && o.board.units[0].hp==1 && !o.events.lost);
        CHECK(o.events.special_used && o.events.kills==b.count-1);
        b.two_way=-1; // Disabled, even though fully charged.
        CHECK(!root() && g.r.result!=3);
    }
    return 0;
}
static int outcomes() {
    q.data=duel(SWAP,1);
    CHECK(!root(1) && (g.r.flags&M_TRUNC) && !g.r.result && g.r.pn && g.r.dn);
    Board& b=q.data.board;
    b.stock[DICE]=b.bag_slots=b.bag_count=1; b.potions=1<<DICE;
    AoOutcome out[4]={};
    AoExpansion probe=ao_probe_item(q.data,b,DICE,*out);
    CHECK(!ao_closed(probe) && (probe.flags&AO_LIMIT) && probe.needed==2 && !probe.weight);
    AoExpansion all=ao_expand_item(q.data,b,DICE,out,4);
    CHECK(ao_closed(all) && all.count==2 && all.groups==2);
    CHECK(!ao_same_observation(q.data,out[0].board,out[1].board));
    Board hidden=out[0].board;
    ++hidden.copy_slot; ++hidden.scenario; ++hidden.units[1].ai_wait;
    CHECK(ao_same_observation(q.data,hidden,out[0].board));
    b.units[1].flags|=HOVERING;
    CHECK(ao_probe_item(q.data,b,DICE,*out).flags&AO_HIDDEN);
    return 0;
}
static int outcome_capacity() {
    unsigned long long layout[10]={};
    mirror_layout(layout);
    CHECK(layout[3]==24576 && layout[4]==147456 && layout[8]==1572864 && layout[9]==32);
    // A two-outcome action must fit as a whole, even at the final slot.
    for (int remaining=1; remaining<=2; ++remaining) {
        g.r={}; g.node[0]={}; g.edge[0]={}; g.job[0]={};
        g.job[0].count=2;
        for (int i=0;i<2;++i) {
            g.out[i]={};
            g.out[i].scenario=i;
            g.out[i].flags=AO_BOUNDARY;
            g.out[i].weight=1;
        }
        g.arc[M_A-1].scenario=-1;
        g.hash[0]=42;
        m_link_one(&g,0,0,M_A-remaining);
        CHECK(g.hash[0]==42);
        if (remaining==1) {
            CHECK(!g.edge[0].count && (g.edge[0].flags&AO_LIMIT));
            CHECK(g.r.layer[0].openMoves==1 && !g.r.layer[0].outcomes);
            CHECK(g.arc[M_A-1].scenario==-1);
        } else {
            CHECK(g.edge[0].count==2 && g.r.layer[0].outcomes==2);
            CHECK(g.arc[M_A-1].scenario==1);
        }
    }
    return 0;
}

static int cycles() {
    // The sole free action can win or loop forever. Even a very rare loop
    // prevents a finite guarantee. A missing outcome is inconclusive.
    g.r={}; g.r.nodes=1;
    m_init_node(g.node[0],0); g.node[0].head=0; g.node[0].count=1;
    g.edge[0]={}; g.edge[0].count=2;
    g.arc[0]={}; g.arc[0].dst=M_WON; g.arc[0].weight=999;
    g.arc[1]={}; g.arc[1].dst=0; g.arc[1].weight=1;
    backup(); CHECK(g.r.result<0 && !g.r.dn);
    g.arc[1].dst=M_OPEN;
    backup(); CHECK(!g.r.result && g.r.pn && g.r.dn);
    g.arc[1].dst=M_BOUND;
    backup(); CHECK(g.r.result==2 && g.r.pn);
    g.arc[1].dst=M_LOST;
    backup(); CHECK(g.r.result<0 && !g.r.dn);
    g.arc[1].dst=M_WON;
    backup(); CHECK(g.r.result==3 && !g.r.pn);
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
        CHECK(!can_step(b,dir) && can_step(b,-dir));
        // An old plan or a tile could otherwise bypass move generation.
        Board copy=b;
        Events ev={};
        CHECK(!move_hero(p,copy,dir,ev) && copy.invalid);
        for(int n=0;n<2;++n) {
            p.defs[1].kind=n ? SMOKE : TILE_SWAP;
            copy=b; ev={};
            fire_one(p,copy,0,{1,0,-1,PLAIN},false,ev,h.cell);
            CHECK(copy.invalid && copy.units[0].cell==h.cell);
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
    CHECK(compare_plan(b,a,false)>0 && compare_plan(a,b,false)<0);
    b.actions[2].kind=FLIP; b.length=3;
    CHECK(compare_plan(a,b,false)>0);
    a.lost=a.hits=1; CHECK(compare_plan(b,a,false)>0);
    a.lost=a.hits=0; a.shield_breaks=1; CHECK(compare_plan(b,a,false)>0);
    a.shield_breaks=0; b.uses=1; CHECK(command_count(b)==4);
    a.actions[1].kind=LOAD;
    CHECK(equip_count(a)==2 && equip_count(b)==0);
    // Policy backups use command counts including each free action.
    MValue u={},v={};
    u.type=v.type=3; u.length=v.length=2; u.equips=1;
    CHECK(m_prefer(v,u) && !m_prefer(u,v));
    v.length=3; CHECK(m_prefer(u,v));
    u.shields=1; CHECK(m_prefer(v,u));
    u.turns=u.length=4; u.equips=2;
    v.turns=v.uses=1; v.length=2;
    CHECK(m_prefer(u,v) && !m_prefer(v,u));
    static Output out;
    a.shield_breaks=1; a.turns=a.length=4;
    b.turns=b.length=1; b.potion=COOL; b.trade=1;
    out.best=a; CHECK(!m_promote(out,v,b));
    out.best=b; CHECK(m_promote(out,u,a));
    g.edge[0]={}; g.edge[0].count=1; g.arc[0]={}; g.arc[0].dst=M_WON;
    g.edge[0].move.kind=LOAD;
    MValue load=m_and(g,0,0);
    CHECK(load.length==1 && !load.turns && load.equips==1);
    g.edge[0].move.kind=M_DRINK;
    MValue drink=m_and(g,0,0);
    CHECK(drink.length==1 && !drink.turns && !drink.equips && drink.uses==1);
    return 0;
}

int main() {
    if(techniques() || outcomes() || outcome_capacity() || cycles() || baru_wall() || effort_ties()) return 1;
    printf("Mirror tests passed (techniques, outcomes, capacity, cycles, Baru and effort ties)\n");
    return 0;
}
