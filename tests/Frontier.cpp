// CPU only. Use the solver directory from the assembled source tree.
// clang++ -std=c++14 -I solver tests/Frontier.cpp -o frontier_test
#include "Duel.hpp"

static int board_equivalence() {
    Input p=duel();
    Prefix a={}; a.board=p.board;
    work.nodes[0].start=a; work.nodes[0].rotation=MAY_FLIP;
    CHECK(register_state(work,a,MAY_FLIP,out));
    ++work.node_count;
    CHECK(!register_state(work,a,MAY_FLIP,out) && out.hybrid.merged==1);
    #define SEPARATE(change) do { Prefix v=a; change; \
        CHECK(!same_turn_data(a.board,v.board)); } while (0)
    SEPARATE(v.board.free_flip_used=1);
    SEPARATE(v.board.units[0].shield=1);
    SEPARATE(v.board.units[0].facing=-1);
    SEPARATE(++v.board.units[1].ai_wait);
    SEPARATE(v.board.units[1].action=FIRE);
    SEPARATE(v.board.stock[SHIELD]=1);
    SEPARATE(v.board.uncertain_loot=1<<HEAL);
    SEPARATE(++v.board.tiles[0].charge);
    SEPARATE(++v.board.swap_charge);
    SEPARATE(++v.board.copy_slot);
    SEPARATE(++v.board.wave);
    SEPARATE(++v.board.queued);
    #undef SEPARATE
    Prefix later=a; ++later.plan.turns;
    CHECK(register_state(work,later,MAY_FLIP,out));
    ++work.node_count; work.nodes[1].start=later; work.nodes[1].rotation=MAY_FLIP;
    CHECK(register_state(work,a,FIXED_FACING,out));
    return 0;
}

static int counterfactuals() {
    request.data=duel(); request.depth=12;
    work.goal=12;
    Plan& z=out.baseline;
    z.alive=1; z.length=z.turns=2;
    z.actions[0]={WAIT,-1,-1,-1}; z.actions[1]=z.actions[0];
    z.hits=z.lost=1; z.hurt_low=2;
    prepare_forks(request,work,out,CHANGE_ONE);
    CHECK(work.forks_count && work.distinct && work.first_hurt==1);
    int steps=out.selection.impact_steps;
    CHECK(steps==1 && work.prefix[1].plan.turns==1);
    CHECK(work.prefix[1].board.tiles[0].charge==2);
    for (int i=0;i<work.forks_count;++i) {
        const Fork& f=work.forks[i];
        CHECK(f.at<=1 && f.count>0);
        for (int j=0;j<f.count;++j)
            CHECK(!same_move(saved_move(f.moves[j]),z.actions[f.at]));
    }
    prepare_forks(request,work,out,CHANGE_TWO);
    CHECK(out.selection.impact_steps==steps);
    z.split=1;
    prepare_forks(request,work,out,CHANGE_ONE);
    CHECK(work.forks_count==1 && work.forks[0].at==0);
    z.split=0;
    CHECK(!cannot_improve(z,z));
    Plan line=z; ++line.hits;
    CHECK(cannot_improve(line,z));
    line=z; --line.hits; ++line.lost;
    CHECK(!cannot_improve(line,z));
    line=z; ++line.uses;
    CHECK(cannot_improve(line,z));
    z.alive=0;
    CHECK(!cannot_improve(line,z));
    return 0;
}

static int budgets() {
    work.combos=4; work.copy_span=6;
    out.attempts=out.primary=out.siblings=0;
    CHECK(batch_width(work,out,1200)==200);
    out.primary=200; out.siblings=25; out.attempts=225;
    CHECK(batch_width(work,out,1200)>200);
    for(int cap=0;cap<=ROUTES;++cap) {
        int n=batch_width(work,out,cap);
        CHECK(n>=int(cap!=0) && n<=cap);
    }
    CHECK(reserve_dice(2,4)==2 && !reserve_dice(3,4));
    CHECK(!reserve_dice(DICE_OUTCOME_LIMIT+1,ROUTES));
    work.allow_items=0; work.mode=OPEN; work.n=3; work.base_cap=8;
    for(int i=0;i<3;++i) {
        Plan& v=work.rows[i];
        v={}; v.length=v.split=1; v.span=3;
        v.actions[0]={i,-1,-1,-1};
    }
    out.selection={}; out.attempts=out.siblings=out.deferred=0; out.primary=3;
    v8_reserve(&work,&out);
    CHECK(out.attempts==7 && out.siblings==4 && out.deferred==1);
    CHECK(out.attempts==out.primary+out.siblings);
    CHECK(work.base[0]==3 && work.base[1]==5 && work.base[2]<0);
    CHECK(out.selection.zero_routes==7 && out.selection.opening_routes==7);
    CHECK(!out.review && !out.extension);
    return 0;
}

static int allocation() {
    work.firsts=work.pairs=1; work.combos=0; work.copy_span=1;
    work.potential=1; work.following=0; work.allow_items=0;
    work.safe_opening=0; work.prior_root=-1;
    out.budget=2560; out.attempts=1280; out.primary=1280;
    out.baseline={}; out.baseline.length=out.baseline.alive=1;
    v8_branch(&request,&work,&out,CHANGE_ONE);
    CHECK(work.mode==OPEN && work.cutoff==2560 && work.n==1280);
    out.baseline.hits=out.baseline.hurt_low=1;
    out.baseline.actions[0]={WAIT,-1,-1,-1};
    v8_branch(&request,&work,&out,CHANGE_ONE);
    CHECK(work.mode==CHANGE_ONE && work.cutoff==2048 && work.n>0);
    CHECK(work.n<=work.distinct && work.n<=768);
    work.following=1;
    v8_branch(&request,&work,&out,CHANGE_TWO);
    CHECK(!work.n);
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

int main() {
    if (board_equivalence() || counterfactuals() || budgets() || allocation()) return 1;
    if (pair_spacing(1,1) || pair_spacing(128,511) || pair_spacing(65535,800000)) return 1;
    printf("Frontier tests passed\n");
    return 0;
}
