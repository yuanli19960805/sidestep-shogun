// CPU only. Use the solver directory from the assembled source tree.
// clang++ -std=c++14 -I solver tests/Monk.cpp -o monk_test
#include "Device.hpp"


static Request request;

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
    Plan line={}; line.first_progress=13;
    for (int i=0;i<2*hp;++i) {
        CHECK(can_open_flip(p,b));
        CHECK(!i || next_rotation(p,b,FLIP)==MAY_FLIP);
        FindMove pick={flip,false};
        legal(p,b,pick,MAY_FLIP);
        CHECK(pick.found);
        Events ev={};
        int equips=move_equips(b,flip);
        CHECK(!equips);
        step(p,b,flip,ev); record_move(line,b,flip,ev,12,true,equips);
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
    if (chain(1) || chain(3) || chain(ACTIONS/2)) return 1;
    Input p=corner(1);
    p.board.free_flip_used=1; p.board.units[1].cell=3;
    CHECK(!kick_in_reach(p,p.board) && next_rotation(p,p.board,FLIP)==FIXED_FACING);
    p=corner(1); p.board.special=SWAP;
    CHECK(!kick_in_reach(p,p.board));
    p=corner(1); p.board.units[0].ice=1; CHECK(!can_open_flip(p,p.board));
    p=corner(1); p.board.units[0].stun=1; CHECK(!can_open_flip(p,p.board));
    printf("Monk tests passed\n");
    return 0;
}
