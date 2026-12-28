// CPU only. Use the solver directory from the assembled source tree.
// clang++ -std=c++14 -I solver tests/Window.cpp -o window_test
#include "Duel.hpp"

static int distinct_policies() {
    static Output r; r.compared_depth=12;
    Plan late=candidate(0,3);
    late.horizon=late.turns=late.covered=late.length=12;
    late.split=1; late.span=late.samples=2;
    late.arrival=3*TURN_COST+5;
    Plan early=late; --early.arrival;
    CHECK(same_prefix(early,late,late.length) && compare_plan(early,late)>0);
    CHECK(admit(work,r,late)==0 && admit(work,r,early)==1);
    CHECK(admit(work,r,early)==1 && r.duplicates==1);
    select_policy(r); CHECK(r.best.arrival==early.arrival);
    ++early.first_lost; CHECK(admit(work,r,early)==2);
    ++early.first_kill; CHECK(admit(work,r,early)==3);
    return 0;
}
static Plan safe_line() {
    Plan p={};
    p.alive=p.first_paid=1;
    p.horizon=12;
    p.length=4; p.turns=p.covered=p.intact=p.safe_paid=3;
    p.actions[0]={WAIT,-1,-1,-1};
    p.actions[1]={FLIP,-1,-1,-1};
    p.actions[2]={WAIT,-1,-1,-1};
    p.actions[3]={RIGHT,-1,-1,-1};
    p.first_progress=3;
    p.first_kill=p.arrival=3*TURN_COST+4;
    p.special_steps=8;
    return p;
}
static int consume() {
    Input data=duel();
    data.free_flip=1;
    Plan v=safe_line();
    CHECK(!pop_command(data,v));
    CHECK(pop_command(data,v,true));
    CHECK(v.length==3 && v.turns==2 && v.horizon==11 && v.covered==2);
    CHECK(!v.first_paid && v.safe_paid==2 && v.intact==2);
    CHECK(v.first_progress==2 && v.first_kill==2*TURN_COST+3 && v.arrival==v.first_kill);
    CHECK(v.special_steps==4 && pop_command(data,v));
    CHECK(v.first_paid && v.length==2 && v.turns==2 && v.horizon==11);
    CHECK(v.special_steps==2 && pop_command(data,v,true));
    CHECK(v.special_steps==1 && v.length==1 && v.horizon==10 && v.arrival==TURN_COST+1);
    CHECK(!pop_command(data,v,true));

    // Neither a reveal nor information from a projected pickup is a command.
    #define REPLAN(expr) do { v=safe_line(); expr; CHECK(!pop_command(data,v,true)); } while (0)
    REPLAN(v.split=1);
    REPLAN(v.safe_paid=1);
    REPLAN(v.covered=1);
    REPLAN(v.first_pickups=1);
    REPLAN(v.alive=0);
    REPLAN(v.potion=SHIELD);
    REPLAN(v.uses=1; v.before[2]=SHIELD);
    REPLAN(v.shield_breaks=1);
    REPLAN(v.hits=1; v.hurt_low=8);
    REPLAN(v.revived=1);
    REPLAN(v.lost=1);
    REPLAN(v.reply_partial=1);
    #undef REPLAN
    v=safe_line(); v.first_shield_breaks=v.shield_breaks=1;
    CHECK(pop_command(data,v,true) && !v.first_shield_breaks && !v.shield_breaks);
    return 0;
}
static int continuation() {
    static Journal history;
    request.data=duel(); request.data.free_flip=1;
    request.adaptive=request.follow=1;
    request.turn=8; request.prev_action=WAIT;
    history.turn=7; history.previous=history.control=safe_line();
    CHECK(!reuse_route(request,history,out,true));
    request.prev_action=RIGHT;
    CHECK(!reuse_route(request,history,out,false));
    request.prev_action=WAIT;
    request.turn++;
    CHECK(!reuse_route(request,history,out,false));
    --request.turn;
    request.follow=0;
    CHECK(!reuse_route(request,history,out,false));
    request.follow=1;
    CHECK(reuse_route(request,history,out,false));
    CHECK(out.selection.stop==FOLLOW_ROUTE && out.best.continued && out.best.length==3);
    CHECK(!out.attempts && !out.budget && out.best.actions[0].kind==FLIP);
    history.previous=out.best; history.control=out.baseline; history.turn=request.turn;
    CHECK(reuse_route(request,history,out,false));
    CHECK(out.selection.stop==FOLLOW_SEQUENCE && out.best.actions[0].kind==WAIT);
    CHECK(!out.attempts && out.best.horizon==11 && out.best.turns==2);
    Input changed=request.data;
    CHECK(exact_input(request.data,changed));
    ++changed.board.swap_charge;
    CHECK(!exact_input(request.data,changed));
    changed=request.data; changed.board.units[1].action=FIRE;
    CHECK(!exact_input(request.data,changed));
    changed=request.data; changed.board.stock[SHIELD]=1;
    CHECK(!exact_input(request.data,changed));
    return 0;
}
static int medication() {
    static Output out;
    Plan z=safe_line(), a=z;
    z.lost=3; z.hits=2; z.hurt_low=1u<<2;
    a.uses=1; a.dose_at=2; a.before[2]=SHIELD;
    a.shield_breaks=1; a.hits=1; a.lost=2;
    CHECK(injury_branch(z,a));
    ++a.actions[1].kind; CHECK(!injury_branch(z,a)); --a.actions[1].kind;
    a.split=2; CHECK(!injury_branch(z,a)); a.split=0;
    z.split=2; CHECK(!injury_branch(z,a)); z.split=0;
    z.hurt_low=2; CHECK(!injury_branch(z,a)); z.hurt_low=4;
    out.baseline=z; out.relief=a;
    select_policy(out);
    CHECK(out.selection.reason==PREVENT_DAMAGE && out.best.uses==1);
    out.relief.hits=z.hits; out.relief.lost=z.lost;
    select_policy(out);
    CHECK(out.selection.reason==SAVE_ITEM && !out.best.uses);
    z.length=ACTIONS; z.hurt_low=0; z.hurt_high=1u<<8;
    CHECK(hurt_at(z,40) && !hurt_at(z,8) && !hurt_at(z,ACTIONS));
    z.first_paid=0;
    CHECK(pop_command(request.data,z) && hurt_at(z,39));
    return 0;
}
static int second_dose() {
    Plan a=safe_line();
    a.potion=COOL; a.before[0]=MASS_CURSE | (SHIELD<<5);
    a.uses=3; a.dose_at=1;
    CHECK(!paid_item(a,SHIELD));
    CHECK(paid_item(a,COOL) && a.uses==2 && a.potion==MASS_CURSE && a.before[0]==SHIELD);
    CHECK(paid_item(a,MASS_CURSE) && a.uses==1 && a.potion==SHIELD && !a.before[0]);
    CHECK(paid_item(a,SHIELD) && !a.potion && !a.uses && !a.dose_at);
    CHECK(a.turns==3 && a.horizon==12 && a.length==4);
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

int main() {
    if (distinct_policies() || consume() || continuation() || medication() || second_dose() || reach_mask()) return 1;
    printf("Window tests passed\n");
    return 0;
}
