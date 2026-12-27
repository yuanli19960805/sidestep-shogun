// CPU only. Use the solver directory from the assembled source tree.
// clang++ -std=c++14 -I solver tests/Monk.cpp -o monk_test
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
#define CHECK(test) do { if (!(test)) { printf("Monk.cpp line %d failed: %s\n",__LINE__,#test); return 1; } } while (0)

static Request request;
static Work work;
static Output out;

static Input corner(int hp) {
    Input p={}; p.free_flip=1;
    for (int i=0;i<96;++i) p.kinds[i]=i;
    p.standard[U_KATANA]=1;
    Attack& a=p.defs[1];
    a.kind=DIRECT; a.value=2; a.target=-1;
    a.first=a.direction=a.count=a.offsets[0]=1;
    Board& b=p.board;
    b.cells=7; b.count=2; b.wave=999; b.lights=-1;
    b.special=SHARP_TURN; b.swap_cooldown=3; b.chance_span=1;
    b.tiles_count=1; b.tiles[0]={{1,2,-1,PLAIN},0,3,0,3};
    Unit& h=b.units[0];
    h.kind=HERO; h.hp=h.facing=1; h.maximum=5;
    Unit& u=b.units[1];
    u.kind=ASHIGARU; u.hp=u.maximum=hp;
    u.cell=u.count=1; u.facing=u.last=u.next=-1;
    u.flags=FREEZABLE; u.action=FIRE; u.queue[0]={1,2,-1,PLAIN};
    return p;
}

static int chain(int hp) {
    Input& p=request.data;
    p=corner(hp);
    const MoveCode flip={FLIP,-1,-1,-1};
    Board b=p.board; Events hit={};
    step(p,b,{WAIT,-1,-1,-1},hit);
    CHECK(!b.units[0].hp && hit.hits==1);
    b=p.board;
    Plan line={}; line.first_progress=MAIN_LIMIT+1;
    for (int i=0;i<2*hp;++i) {
        CHECK(can_open_flip(p,b));
        RiskMoves pick={1,0,0,-1,{}};
        rescue_options(p,b,line,pick);
        CHECK(!pick.selected && same_move(pick.move,flip));
        if (i==2*MAIN_LIMIT-1) {
            // Feed the actual last edge into the main frontier. A long
            // continuation may be useful without claiming a completed win.
            RiskWork& s=work.rescue;
            s.n=s.total=s.ends[0]=2; s.width=1; s.target=MAIN_LIMIT;
            Lane& parent=work.lanes[0][0]; parent.board=b; parent.plan=line;
            out.best={}; out.best.length=out.best.alive=out.best.hits=out.best.lost=1;
            out.best.complete=1; s.base=out.best;
            threadIdx.x=1; risk_expand(&request,nullptr,&work,&out,i); threadIdx.x=0;
            const Plan& result=work.rows[1];
            CHECK(result.length==2*MAIN_LIMIT && !result.turns && unhurt(result));
            CHECK(!result.complete && !result.clear && result.boundary && result.model_unknown==512);
            CHECK(!solved_unhurt(result) && rescue_comparable(result,out.best));
            rescue_adopt(out,result);
            CHECK(out.risk.improved && out.best.actions[0].kind==FLIP);
            return 0;
        }
        Events ev={};
        int equips=move_equips(b,flip);
        CHECK(!equips);
        step(p,b,flip,ev); record_move(line,b,flip,ev,MAIN_LIMIT,true,equips);
        CHECK(!line.turns && !line.hits && !line.lost && b.free_flip_used);
        CHECK(b.units[0].curse==(i!=0));
        if (!i) {
            Input observed=p; observed.board=b;
            CHECK(agrees_with_prediction(p,observed,line));
            observed.board.units[1].action=WAIT;
            CHECK(!agrees_with_prediction(p,observed,line));
        }
    }
    CHECK(line.complete && solved_unhurt(line) && makes_progress(line));
    return 0;
}
int main() {
    if (chain(1) || chain(3) || chain(MAIN_LIMIT+1)) return 1;
    Input p=corner(1);
    p.board.free_flip_used=1; p.board.units[1].cell=3;
    CHECK(!kick_in_reach(p,p.board) && !can_open_flip(p,p.board));
    p=corner(1); p.board.special=SWAP;
    CHECK(!kick_in_reach(p,p.board));
    p=corner(ACTIONS); CHECK(!kicks_finish(p,p.board));
    p=corner(1); p.board.unknown=4; CHECK(!kicks_finish(p,p.board));
    p=corner(1); p.board.chance_count=1; CHECK(!kicks_finish(p,p.board));
    printf("Monk tests passed\n");
    return 0;
}
