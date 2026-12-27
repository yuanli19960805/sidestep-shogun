// CPU only. Use the solver directory from the assembled source tree.
// clang++ -std=c++14 -I solver tests/Guard.cpp -o guard_test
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
static int checks,failures;
#define CHECK(x) do { ++checks; if (!(x)) {++failures; printf("Guard.cpp %d FAIL %s\n",__LINE__,#x);} } while (0)

// Isolated tests of paid turn expiry, inter-turn free actions and replacement.
enum { SWORD_ID=1, TURN_ID, TONFA_ID, FROST_ID, SHIELD_ID, BLADE_ID };
static Input board() {
    Input p={};
    for (int i=0;i<96;++i) p.kinds[i]=i;
    p.standard[U_KATANA]=SWORD_ID;
    p.standard[U_TURN]=TURN_ID;
    p.standard[U_SHIELD]=SHIELD_ID;
    p.standard[U_PATIENCE]=BLADE_ID;
    Attack& a=p.defs[SWORD_ID];
    a.kind=DIRECT; a.target=-1;
    a.value=a.first=a.direction=a.count=a.offsets[0]=1;
    p.defs[TURN_ID].kind=TURN;
    p.defs[TONFA_ID].kind=TONFA;
    p.defs[FROST_ID].kind=FROST_SHIELD;
    p.defs[SHIELD_ID].kind=SHIELD_TILE;
    p.defs[BLADE_ID].kind=PATIENCE;
    p.free_flip=1;
    Board& b=p.board;
    b.cells=7; b.count=2; b.wave=999; b.lights=-1;
    b.special=SHARP_TURN; b.two_way=1; b.swap_cooldown=b.swap_charge=4;
    Unit& h=b.units[0]; Unit& f=b.units[1];
    h.hp=h.maximum=f.hp=f.maximum=6;
    h.kind=HERO; h.flags=WEAPONS_EXPANDED|FREEZABLE;
    h.cell=3; h.facing=1;
    f.kind=ASHIGARU; f.flags=FREEZABLE; f.cell=2; f.facing=1;
    f.next=f.last=-1;
    b.tiles_count=1; b.tiles[0]={{BLADE_ID,1,-1,PLAIN},4,4,FREE_BLADE,1};
    return p;
}
static void raise_card(Input& p,int who,int id,Events& e) {
    fire(p,p.board,who,{id,id==TONFA_ID?2:1,-1,PLAIN},false,e);
}
static void sequence(int id) {
    Input p=board(); Board& b=p.board; Unit& h=b.units[0]; Unit& f=b.units[1];
    f.action=FIRE; f.count=1; f.queue[0]={id,2,-1,PLAIN};
    Events e={};
    step(p,b,{WAIT,-1,-1,-1},e,true);
    int flag=id==TONFA_ID?GUARD_TONFA:GUARD_FROST;
    CHECK((f.guard&flag) && !f.shield);
    Input paid=p;
    step(paid,paid.board,{LEFT,-1,-1,-1},e,true);
    CHECK(!paid.board.units[1].guard && paid.board.units[1].hp==5 && paid.board.units[0].hp==6);
    step(p,b,{LOAD,0,-1,-1},e,true);
    CHECK(b.queued==1 && (f.guard&flag));
    e={};
    step(p,b,{FLIP,-1,-1,-1},e,true);
    CHECK(f.hp==6 && !f.guard && b.free_flip_used && !h.ice);
    CHECK(e.lost==(id==TONFA_ID?2:0) && h.hp==6-e.lost);
}
static void replacement() {
    Input p=board(); Board& b=p.board; Unit& h=b.units[0]; Events e={};
    h.shield=1;
    raise_card(p,0,FROST_ID,e);
    CHECK(!h.shield && h.guard==GUARD_FROST && e.shield_breaks==1);
    raise_card(p,0,FROST_ID,e);
    CHECK(!h.shield && h.guard==GUARD_FROST);
    raise_card(p,0,TONFA_ID,e);
    CHECK((h.guard&3)==(GUARD_TONFA|GUARD_FROST));
    Input tile=p;
    raise_card(tile,0,SHIELD_ID,e);
    CHECK(tile.board.units[0].shield && (tile.board.units[0].guard&3)==GUARD_TONFA);
    Input overflow=p;
    overflow.overflow_guard=1;
    heal_hero(overflow,overflow.board,1);
    CHECK(overflow.board.units[0].shield && (overflow.board.units[0].guard&3)==GUARD_TONFA);
    b.bag_count=b.bag_slots=b.stock[SHIELD]=1;
    b.potions=1<<SHIELD;
    CHECK(usable_potion(p,b,SHIELD));
    potion(p,b,SHIELD);
    CHECK(!b.invalid && h.shield && (h.guard&3)==GUARD_TONFA);
    step(p,b,{WAIT,-1,-1,-1},e,true);
    CHECK(h.shield && !h.guard);
}
static void from_back() {
    Input p=board(); Board& b=p.board; Unit& h=b.units[0]; Unit& f=b.units[1]; Events e={};
    raise_card(p,0,FROST_ID,e);
    raise_card(p,1,SWORD_ID,e);
    CHECK(h.hp==5 && !h.shield && h.guard==GUARD_FROST && !f.ice);
    h.facing=-1;
    raise_card(p,1,SWORD_ID,e);
    CHECK(h.hp==5 && !h.shield && !h.guard && f.ice);
    raise_card(p,0,FROST_ID,e);
    f.ice=0;
    step(p,b,{WAIT,-1,-1,-1},e,true);
    CHECK(!h.guard && !h.shield);
}
static void collision(int facing,int id) {
    Input p=board(); Board& b=p.board; Unit& h=b.units[0]; Unit& f=b.units[1]; Events e={};
    h.facing=facing;
    raise_card(p,0,id,e);
    // The other agent recoils into the hero from the left.
    recoil(p,b,1,1,e);
    bool front=facing<0;
    CHECK(h.hp==(front?6:5) && bool(h.guard)==!front);
    CHECK(!f.ice && f.hp==(front && id==TONFA_ID?3:5));
}
static void collision_source() {
    // The hero recoils into an enemy behind. Karma targets that enemy.
    Input p=board(); Board& b=p.board; Unit& h=b.units[0]; Unit& f=b.units[1]; Events e={};
    p.karma=1;
    recoil(p,b,0,-1,e);
    CHECK(h.hp==5 && f.hp==4);
    // The obstacle dies from the first half of a two-body collision.
    // Its cell still determines the side of the return hit.
    for (int id=TONFA_ID; id<=FROST_ID; ++id) {
        Input q=board(); Board& z=q.board;
        z.units[0].facing=-1;
        z.units[1].hp=1;
        e={};
        raise_card(q,0,id,e);
        recoil(q,z,0,-1,e);
        CHECK(z.units[1].hp==0 && z.units[0].hp==6 && !z.units[0].guard);
    }
}
static void both_guards() {
    Input p=board(); Board& b=p.board; Unit& h=b.units[0]; Unit& f=b.units[1]; Events e={};
    h.facing=-1;
    h.curse=1;
    raise_card(p,0,FROST_ID,e);
    raise_card(p,0,TONFA_ID,e);
    raise_card(p,1,SWORD_ID,e);
    CHECK(h.hp==6 && h.guard==GUARD_FROST && h.curse && f.hp==4);
    raise_card(p,1,SWORD_ID,e);
    CHECK(h.hp==6 && !h.guard && h.curse && f.ice);
    // A floor effect has no contact side. Frost cannot stop it.
    raise_card(p,0,FROST_ID,e);
    hit(p,b,-1,0,1,0,false,true,false,e);
    CHECK(h.hp==4 && h.guard==GUARD_FROST && !h.curse);
}
int main() {
    sequence(TONFA_ID); sequence(FROST_ID);
    replacement(); from_back();
    collision(-1,FROST_ID); collision(1,FROST_ID);
    collision(-1,TONFA_ID); collision(1,TONFA_ID);
    collision_source(); both_guards();
    printf("%d checks, %d failures\n",checks,failures);
    return failures!=0;
}
