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
static int advancing() {
    window(18,5);
    work.due=work.window=6; work.stalled=18;
    Plan slow=candidate(1,18); slow.horizon=slow.turns=slow.length=24;
    Plan earlier=candidate(2,5); earlier.urgent=1;
    CHECK(!control_better(slow,earlier,12) && compare_plan(slow,earlier)<0);
    CHECK(defers_progress(slow,earlier,6));
    Plan beyond=candidate(3,9);
    CHECK(defers_progress(slow,beyond,6));
    CHECK(!defers_progress(beyond,slow,6));
    CHECK(!defers_progress(slow,earlier,0));
    CHECK(!defers_progress(earlier,slow,6));
    Plan safe=earlier; safe.hits=1;
    CHECK(control_better(slow,safe,12));
    safe=earlier; safe.shield_breaks=1;
    CHECK(control_better(slow,safe,12));
    safe=earlier; safe.reply_partial=1;
    CHECK(!defers_progress(slow,safe,6));
    slow.complete=slow.clear=1;
    CHECK(control_better(slow,earlier,12) && clean_win(slow));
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
    select_policy(out);CHECK(clean_win(out.best) && !out.best.uses && !out.best.root);
    window(5,1);out.hybrid.remaining=1;out.best.urgent=1;
    Plan z=candidate(8,4); z.boundary=1;
    CHECK(defers_progress(z,out.best,1));
    z.complete=z.clear=1;
    CHECK(!defers_progress(z,out.best,1) && compare_plan(z,out.best)>0);
    return 0;
}
static int opening_progress() {
    // A full waiting horizon can remain the item control without blocking
    // an attack which finishes the current response before a new wave.
    static Output o;
    o.compared_depth=12;
    Plan late=candidate(5,12), early=candidate(6,1);
    late.horizon=late.covered=late.length=late.turns=12;
    early.horizon=12; early.covered=early.turns=1; early.length=2;
    late.boundary=early.boundary=1;
    late.first_kill=late.arrival=12*TURN_COST+12;
    early.first_kill=early.arrival=TURN_COST+2;
    early.actions[0]={FLIP,-1,-1,-1};
    early.actions[1]={FIRE,0,-1,-1};
    offer(o,early); offer(o,late); select_policy(o);
    CHECK(o.best.root==6 && o.baseline.root==5 && o.selection.advancing && !o.selection.reason);
    Plan shot=early;
    shot.root=7; shot.actions[0]=early.actions[1]; shot.length=1;
    shot.first_kill=shot.arrival=TURN_COST+1;
    offer(o,shot); select_policy(o); CHECK(o.best.root==7);
    CHECK(!advance_better(early,shot,12));
    for (int i=0;i<9;++i) {
        Plan bad=shot;
        if (i==0) bad.hits=bad.first_hits=1;
        if (i==1) bad.shield_breaks=bad.first_shield_breaks=1;
        if (i==2) bad.reply_partial=1;
        if (i==3) bad.model_unknown=256;
        if (i==4) bad.boundary=0;
        if (i==5) bad.uses=1;
        if (i==6) bad.sampled_events=1;
        if (i==7) { bad.split=1; bad.samples=1; bad.span=2; }
        if (i==8) bad.response=HIT_UNIT;
        CHECK(!can_advance(bad,late,12));
    }
    late.complete=late.clear=1;
    offer(o,late); select_policy(o);
    CHECK(clean_win(o.best) && o.best.root==5 && !o.selection.advancing);
    Input q=duel(); q.board.free_flip_used=1;
    Plan kick={}; Events effect={}; effect.damage=1;
    record_move(kick,q.board,early.actions[0],effect,12,true,0);
    CHECK(!kick.turns && kick.arrival==1 && !kick.first_kill);
    Plan idle={}; Events empty={};
    record_move(idle,q.board,early.actions[0],empty,12,true,0);
    CHECK(!idle.arrival && !makes_progress(idle));
    record_move(idle,q.board,early.actions[1],effect,12,true,0);
    CHECK(idle.arrival==TURN_COST+2);
    return 0;
}
static int before_reveal() {
    static Journal j;
    Request q={};q.seq=10; q.turn=8; q.room=1; q.depth=12; q.data=duel();
    q.data.board.units[1].ice=5;
    journal_begin(q,j,work);
    Plan& p=j.previous;
    p=candidate(0,3); p.horizon=12; p.length=p.covered=p.turns=6;
    p.boundary=1; p.split=6; p.span=p.samples=2; p.arrival=3*TURN_COST+4;
    for(int k=0;k<6;++k) p.actions[k]={WAIT,-1,-1,-1};
    Input next=q.data; Events ev={};
    step(q.data,next.board,p.actions[0],ev);
    for(int i=0;i<next.board.count;++i) next.board.units[i].moved=0;
    q.data=next; q.prev_action=WAIT; ++q.seq; ++q.turn;
    journal_begin(q,j,work);
    CHECK(work.matched && j.deadline==11 && work.prior.checkpoint);
    CHECK(work.prior.length==4 && work.prior.arrival==2*TURN_COST+3);
    Plan prefix=candidate(4,2);
    prefix.turns=prefix.covered=prefix.horizon=3; prefix.length=4;
    prefix.checkpoint=1; prefix.arrival=2*TURN_COST+3;
    CHECK(safe_advance(prefix,12));
    static Output partial; partial.compared_depth=12;
    offer(partial,prefix);
    CHECK(!partial.baseline.length && !partial.advance.length && !partial.relief.length);
    prefix.checkpoint=0; CHECK(!safe_advance(prefix,12));
    return 0;
}
static int partial_escape() {
    static Output r; r.compared_depth=12;
    Plan b=candidate(2,5), a=candidate(1,3);
    b.turns=a.turns=b.horizon=a.horizon=12;
    a.safe_paid=a.covered=4; b.covered=5;
    b.hits=b.first_hits=1; b.lost=b.first_lost=2;
    b.model_unknown=a.model_unknown=2|256;
    a.actions[0]={LEFT,-1,-1,-1}; a.split=2; a.span=a.samples=3;
    offer(r,b); offer(r,a); select_policy(r);
    CHECK(r.best.root==1 && r.baseline.root==2 && r.selection.advancing==2);
    CHECK(!r.best.uses && !r.selection.reason && !clean_win(r.best));
    r.repeated=1; select_policy(r); CHECK(r.best.root==2); r.repeated=0;
    r.baseline.complete=1; r.baseline.model_unknown=0;
    select_policy(r); CHECK(r.best.root==2);
    --a.samples; CHECK(!local_escape(a)); ++a.samples;
    a.safe_paid=0; CHECK(!local_escape(a)); a.safe_paid=2;
    a.uses=1; CHECK(!local_escape(a)); a.uses=0;
    a.first_shield_breaks=1; CHECK(!local_escape(a)); a.first_shield_breaks=0;
    // Seeing one extra turn cannot justify taking an earlier hit.
    b.intact=2; b.covered=9; b.first_hits=b.first_lost=0;
    a.safe_paid=a.covered=8;
    CHECK(control_better(b,a,12));
    // This section injects a single escape directly. Clear the second
    // witness that the preceding pool offered.
    r.covered_escape={};
    r.baseline=b; r.evade=a; select_policy(r);
    CHECK(r.best.root==1 && r.selection.advancing==2);
    Plan short_hit=a; short_hit.root=3; short_hit.actions[0]={FIRE,0,-1,-1};
    short_hit.safe_paid=short_hit.intact=2; short_hit.first_progress=1;
    short_hit.lost=3; short_hit.hits=1;
    offer(r,short_hit); select_policy(r);
    CHECK(r.evade.root==1 && r.best.root==1 && compare_plan(a,short_hit)>0);
    r.baseline.intact=8; select_policy(r); CHECK(r.best.root==2);
    r.baseline.intact=2; --r.evade.safe_paid; select_policy(r); CHECK(r.best.root==2);
    r.evade.safe_paid=8; r.evade.alive=0; select_policy(r); CHECK(r.best.root==2);
    a.safe_paid=2;
    // Observation on the first turn. Later sampled damage cannot make an
    // immediate guaranteed death a better opening.
    a.model_unknown|=8; a.split=1; a.sampled_events=2; a.alive=0;
    a.hits=a.lost=1; a.turns=3; b.turns=1; b.alive=0;
    r.baseline=b; r.evade=a; select_policy(r);
    CHECK(r.best.root==1 && r.selection.advancing==2 && !r.selection.reason);
    b.turns=3; b.first_lost=b.first_hits=0; b.covered=3; b.model_unknown=0;
    a.turns=6; a.safe_paid=a.covered=4;
    r.baseline=b; r.evade=a; select_policy(r);
    CHECK(r.best.root==1 && r.selection.advancing==2);
    r.evade.safe_paid=2; select_policy(r);
    CHECK(r.best.root==2 && !r.selection.advancing);
    CHECK(!r.best.complete && !clean_win(r.best));
    return 0;
}

static int escape_order() {
    Plan ref=candidate(0,5);
    ref.horizon=ref.turns=ref.length=12; ref.covered=9; ref.model_unknown=258;
    ref.intact=ref.safe_paid=2; ref.lost=2; ref.hits=1;
    ref.actions[0]={LEFT,-1,-1,-1};
    Plan safe=ref; safe.root=1; safe.covered=safe.safe_paid=6;
    safe.intact=12; safe.lost=safe.hits=0; safe.actions[0]={RIGHT,-1,-1,-1};
    Plan late=ref; late.root=2; late.covered=8; late.safe_paid=late.intact=7;
    late.lost=3; late.actions[0]={WAIT,-1,-1,-1};
    for (int test=0;test<2;++test) {
        const Plan* plans[]={&ref,&safe,&late};
        for (int first=0;first<3;++first) for (int step=1;step<=2;++step) {
            static Output r;
            __builtin_memset(&r,0,sizeof(r)); r.compared_depth=12;
            for (int i=0;i<3;++i) offer(r,*plans[(first+i*step)%3]);
            select_policy(r);
            CHECK(r.baseline.root==0 && r.best.root==1 && r.selection.advancing==2);
        }
        // At a one-turn cutoff, only a progressing counter qualifies.
        ref.covered=1; ref.safe_paid=ref.intact=0; ref.first_hits=1; ref.lost=ref.first_lost=1;
        safe.covered=safe.safe_paid=1; safe.intact=3; safe.first_progress=1; safe.lost=3; safe.hits=1;
        late.covered=late.safe_paid=late.intact=1; late.lost=2;
    }
    return 0;
}
static int boss_objective() {
    Input p=duel(); Board b=p.board;
    Unit& u=p.board.units[1];
    u.kind=DAISUKE; u.flags|=BOSS; u.source=1;
    u.hp=u.maximum=35;
    b=p.board; b.units[1].hp=28;
    Plan a={}; Events hit={}; hit.damage=7;
    MoveCode fire={FIRE,0,-1,-1}, wait={WAIT,-1,-1,-1};
    record_move(a,b,fire,hit,12,true,0,&p);
    CHECK(!boss_window(a) && a.safe_paid==1);
    Plan hurt=a, healed=a;
    Events wound={}; wound.lost=wound.hits=1;
    record_move(hurt,b,wait,wound,12,true,0,&p);
    CHECK(!boss_window(hurt));
    b.units[1].hp=35; Events empty={};
    record_move(healed,b,wait,empty,12,true,0,&p);
    CHECK(!boss_window(healed));
    b.units[1].hp=28;
    record_move(a,b,wait,empty,12,true,0,&p);
    CHECK(a.boss_at==TURN_COST+1 && a.boss_damage==7 && a.boss_reply==2);
    CHECK(boss_window(a) && a.safe_paid==2);
    a.span=a.samples=3; a.split=1; CHECK(boss_window(a));
    --a.samples; CHECK(!boss_window(a)); ++a.samples;
    a.sampled_events=1; a.model_unknown=258; a.length=a.turns=a.horizon=12;
    static Output r; r.compared_depth=12; r.first_available=r.first_covered=1;
    Plan ref=candidate(3,8); ref.turns=ref.horizon=ref.covered=12;
    ref.hits=ref.lost=1; ref.model_unknown=258;
    offer(r,ref); offer(r,a); select_policy(r);
    CHECK(r.selection.advancing==3 && r.best.boss_damage==7 && !clean_win(r.best));
    Request q={}; q.data=p; q.adaptive=1;
    static Work w;
    CHECK(useful_batch(q,w,r)==READY_BOSS);
    r.pressure.boss_threat=1; CHECK(useful_batch(q,w,r)==SEARCH_MORE);
    r.pressure.safe_paid=3; CHECK(useful_batch(q,w,r)==READY_BOSS);
    r.pressure.boss_damage=3; CHECK(useful_batch(q,w,r)==SEARCH_MORE);
    r.pressure=a; r.selection.stop=READY_IMPACT;
    CHECK(!prefer_pressure(r)); r.selection.stop=SEARCH_MORE;
    ref.complete=1; ref.model_unknown=0; ref.turns=2; ref.length=2;
    r.baseline=ref; select_policy(r);
    CHECK(r.best.root==3 && !r.selection.advancing && secured_win(r.best));
    // There is no turn-three cliff for a win that costs HP.
    ref.length=ref.covered=ref.turns=4; r.baseline=ref; select_policy(r);
    CHECK(compare_plan(ref,a)>0 && r.best.root==3 && !r.selection.advancing);
    Plan safe=ref; safe.complete=safe.clear=safe.lost=safe.hits=0;
    safe.covered=safe.turns=safe.length=12; safe.arrival=TURN_COST+1;
    CHECK(safe_advance(safe,12) && !can_advance(safe,ref,12));
    safe.uses=1; safe.potion=HEAL; CHECK(permission(r,safe)==SAVE_ITEM);
    safe.complete=safe.clear=1; CHECK(permission(r,safe)==PREVENT_DAMAGE);
    Plan two=ref,one=ref; two.hits=two.lost=2; one.hits=1; one.lost=4;
    CHECK(compare_plan(two,one)>0);
    return 0;
}

static int conditional_prefixes() {
    Request q={}; q.depth=12; q.budget=2560; q.adaptive=1; q.data=duel();
    Board& b=q.data.board;
    Unit& u=b.units[1]; u.source=1; u.flags=BOSS|FREEZABLE;
    u.hp=u.maximum=12; u.ice=6; b.tiles[0].free_play=0;
    b.queued=1; b.queue[0]=0;
    static Work w;
    static Output o;
    o.compared_depth=q.depth; o.budget=q.budget;
    Plan& z=o.baseline;
    z.length=z.turns=z.horizon=12; z.covered=5; z.model_unknown=258;
    z.lost=z.hits=1;
    Plan a=z; a.safe_paid=2; a.boss_damage=1;
    a.boss_at=TURN_COST+1; a.boss_reply=2;
    a.actions[0]={FIRE,0,-1,-1}; a.actions[1]={WAIT,-1,-1,-1};
    a.split=a.span=a.samples=2;
    CHECK(!pressure_candidate(a));
    ++a.split;
    CHECK(pressure_candidate(a) && !boss_window(a));
    offer(o,a);
    CHECK(o.pressure.length && !boss_window(o.pressure) && !prefer_pressure(o));
    verify_pressure(q,w,o,1);
    CHECK(!boss_window(o.pressure) && !o.review);
    ++o.pressure.boss_damage;
    verify_pressure(q,w,o,2);
    CHECK(!boss_window(o.pressure) && o.review==2);
    o.pressure=a;
    verify_pressure(q,w,o,2); select_policy(o);
    CHECK(o.selection.advancing==3 && o.selection.pressure_checks==4 && o.review==4);
    CHECK(o.best.alive && o.best.checkpoint && o.best.boss_damage==1 &&
          o.best.covered==2 && !o.best.complete && !o.best.split && !o.best.uses);
    z.alive=1; select_policy(o);
    CHECK(o.selection.advancing!=3);
    return 0;
}

static int observed_replies() {
    // On a two-cell board the only escape from a lethal strike is a swap.
    // Mirroring the visible position requires the opposite paid move.
    Request q={}; q.data=duel(); q.depth=12; q.adaptive=1;
    Board& b=q.data.board;
    b.tiles_count=0; b.two_way=1; b.special=SWAP;
    Unit& u=b.units[1];
    u.action=FIRE; u.count=1; u.flags=FREEZABLE; u.queue[0]={1,2,-1,PLAIN};
    static Work w;
    w.escape.split[0].board=w.escape.split[1].board=b;
    Board& other=w.escape.split[1].board;
    other.units[0].cell=1; other.units[0].facing=-1;
    other.units[1].cell=0; other.units[1].facing=1;
    int used=0;
    CHECK(safe_replies(q.data,w.escape,2,used,32,0)==2 && used<=32);
    int tight=0;
    CHECK(!safe_replies(q.data,w.escape,2,tight,used-1,0) && tight<used);
    other.units[0].stun=1;
    used=0; CHECK(!safe_replies(q.data,w.escape,2,used,32,0));

    // A three-item root leader cannot suppress an independently verified
    // escape from the same first action. A known finish always blocks it.
    static Output o; static Openings pool;
    o.compared_depth=12; o.count=1;
    o.plans[0]=candidate(0,2); o.plans[0].uses=3; w.root_winner[0]=0;
    Plan& ref=o.baseline;
    ref=candidate(1,2); ref.covered=5; ref.model_unknown=258;
    ref.first_lost=ref.lost=ref.hits=ref.first_hits=1;
    o.evade=ref; o.evade.alive=0; o.evade.safe_paid=3; o.evade.root=0;
    o.evade.first_hits=o.evade.first_lost=0;
    pool.count=1; pool.items[0].first=o.evade.actions[0]={RIGHT,-1,-1,-1};
    review_escape(q,pool,w,o,1); CHECK(!o.review && !o.escape_prefix.length);
    review_escape(q,pool,w,o,32); select_policy(o);
    CHECK(o.best.checkpoint && o.best.length==1 && !o.best.uses && !o.best.first_lost);
    CHECK(o.selection.advancing==4 && o.selection.escape_turns==2 && o.selection.escape_branches==1);
    CHECK(o.review>=2 && o.review<=32 && o.review==o.attempts && o.review==o.selection.escape_checks);
    ref.complete=1; ref.model_unknown=0; select_policy(o);
    CHECK(o.best.complete && !o.selection.advancing);
    return 0;
}

static int shield_window() {
    static Output result;
    result.compared_depth=12;
    Plan& z=result.baseline;
    Input q=duel();
    Board& b=q.board;
    MoveCode load={LOAD,0,-1,-1};
    Plan free={};
    record_move(free,b,load,{},12,true,1,&q);
    CHECK(!free.first_paid && !free.turns);
    b.tiles[0].free_play=0;
    Events hit={}; hit.lost=hit.hits=1;
    record_move(z,b,load,hit,12,true,1,&q);
    Plan shield={}; shield.potion=SHIELD; b.consumptions=1;
    Events block={}; block.shield_breaks=1;
    record_move(shield,b,load,block,12,true,1,&q);
    CHECK(z.first_paid && shield.first_paid && window_relief(result,shield));
    z.covered=z.turns=3;
    CHECK(!window_relief(result,shield));
    shield.intact=shield.covered=shield.turns=3;
    CHECK(window_relief(result,shield));
    shield.first_paid=0;
    CHECK(!window_relief(result,shield));
    shield.first_paid=1; result.selection.zero_intact=1;
    CHECK(!window_relief(result,shield));
    return 0;
}
static int emergency_item() {
    Request q={}; q.data=duel(); q.depth=12; q.budget=2560; q.adaptive=1;
    Board& b=q.data.board; Unit& u=b.units[1];
    b.units[0].maximum=5; b.tiles[0].free_play=0;
    b.tiles[0].charge=0; b.tiles[0].cooldown=8;
    u.flags=FREEZABLE; u.action=FIRE; u.count=1; u.queue[0]={1,2,-1,PLAIN};
    b.stock[HEAL]=b.bag_count=1; b.potions=1<<HEAL;
    static Work w; static Output o;
    static Openings pools[POTION_ARMS];
    pools[HEAL].count=1;
    pools[HEAL].items[0].first={WAIT,-1,-1,-1};
    w.firsts=w.allow_items=1; w.jobs[0]=HEAL*MAX_FIRST; w.root_winner[w.jobs[0]]=-1;
    o.count=1; o.compared_depth=q.depth; o.budget=q.budget;
    Plan& a=o.plans[0]; a.potion=HEAL; a.uses=1; a.length=a.turns=4;
    a.actions[0]=a.actions[1]={WAIT,-1,-1,-1};
    Plan& z=o.baseline; z.length=z.turns=z.covered=1; z.lost=z.hits=1;
    o.selection.mixed_target=256;
    z.turns=2;
    verify_urgent(q,pools,w,o,32); CHECK(!o.review);
    z.turns=1;
    o.selection.immediate=1; q.data.reserve_items=1;
    verify_urgent(q,pools,w,o,32); CHECK(!o.review);
    q.data.reserve_items=0;
    verify_urgent(q,pools,w,o,3); CHECK(!o.review);
    // Certify the paid step on both boards and a further safe reply.
    verify_urgent(q,pools,w,o,32); select_policy(o);
    CHECK(o.attempts==o.review && o.review==4 && o.selection.rescue_outcomes==1);
    CHECK(o.best.checkpoint && o.best.potion==HEAL && o.best.turns==1 &&
          o.best.alive && o.best.first_lost==2 && !o.best.complete);
    CHECK(o.selection.reason==LOCAL_SURVIVAL && o.selection.emergency && !a.alive);
    CHECK(legal_commitment(q.data,o) && permission(o,o.best)==LOCAL_SURVIVAL);
    // A confirmed item transition must resume the one paid action.
    // A change of even one HP invalidates the request to follow it.
    static Journal j; static Output next;
    q.seq=1; q.turn=7; q.room=3; q.follow=1; q.held_count=1<<((HEAL-1)*4);
    journal_begin(q,j,w); o.staged=1; publish_line(q,o,j);
    CHECK(j.previous.length==1 && j.previous.potion==HEAL);
    Journal previous=j;
    Request post=q; ++post.seq; post.held_count=0;
    post.data.board.stock[HEAL]=post.data.board.bag_count=post.data.board.potions=0;
    post.data.board.units[0].hp=3;
    v8_begin(&post,pools,&w,&next,&j); v8_follow(&post,pools,&w,&next);
    CHECK(!w.matched && !w.following && !next.selection.stop);
    post.data.board.units[0].hp=4; j=previous;
    v8_begin(&post,pools,&w,&next,&j); v8_follow(&post,pools,&w,&next);
    CHECK(w.matched && w.following && next.selection.stop==FOLLOW_RESCUE);
    v8_pack(&post,pools,&w,&next); v8_choose(&post,&w,&next);
    v8_end(&post,pools,&next,&j);
    CHECK(next.staged && !next.best.uses && next.best.continued && next.review==1);
    CHECK(next.best.first_lost==2 && next.best.actions[0].kind==WAIT && !next.primary);
    Plan wrong=o.best; wrong.actions[0].kind=LEFT;
    CHECK(!permission(o,wrong));
    z.split=1; z.span=z.samples=7;
    CHECK(!legal_commitment(q.data,o));
    o.selection.lethal_checks=185;
    o.selection.rescue_checks=19; o.selection.rescue_outcomes=6;
    o.review=o.attempts=204;
    o.local.split=1; o.local.samples=o.local.span=6;
    select_policy(o); CHECK(legal_commitment(q.data,o) && o.best.checkpoint);
    --o.review; CHECK(!legal_commitment(q.data,o)); ++o.review;
    --o.best.samples; CHECK(!legal_commitment(q.data,o)); ++o.best.samples;
    z.split=z.span=z.samples=0;
    z.alive=1; select_policy(o); CHECK(!o.selection.reason && !o.best.uses);
    z.alive=0; o.local={}; o.selection.rescue_outcomes=0; o.review=0;
    u.queue[0].value=5;
    verify_urgent(q,pools,w,o,32); select_policy(o);
    CHECK(!o.selection.reason && !o.best.uses && !o.local.length);
    return 0;
}

static int replay_boss_hit() {
    Request q={}; q.data=duel(); q.depth=12; q.budget=2560;
    Unit& enemy=q.data.board.units[1];
    enemy.source=1; enemy.flags=BOSS|FREEZABLE; enemy.hp=enemy.maximum=12; enemy.ice=6;
    q.data.board.tiles[0].free_play=0;
    q.data.board.queued=1; q.data.board.queue[0]=0;
    static Output o;
    o.budget=q.budget; o.compared_depth=q.depth;
    work.prior={}; work.prior_root=0;
    Plan& a=work.prior;
    a.length=2; a.horizon=12; a.checkpoint=1;
    a.boss_at=a.arrival=TURN_COST+1; a.boss_damage=2;
    a.actions[0]={FIRE,0,-1,-1}; a.actions[1]={WAIT,-1,-1,-1};
    // A changed damage value or a missing reveal cannot inherit the proof.
    CHECK(!follow_boss(q,work,o));
    CHECK(o.attempts==1 && o.review==1 && !o.selection.stop && !o.pressure.length);
    a.boss_damage=1; a.split=1; a.span=2;
    CHECK(!follow_boss(q,work,o) && !o.selection.stop);
    a.span=a.split=0;
    CHECK(follow_boss(q,work,o));
    select_policy(o);
    CHECK(o.best.checkpoint && o.best.boss_damage==1 && o.best.safe_paid==2);
    CHECK(!o.best.complete && o.best.alive && o.selection.stop==FOLLOW_BOSS);
    CHECK(o.attempts==3 && o.review==3 && !o.selection.reason);
    work.prior={};
    return 0;
}

static int failed_replay_budget() {
    static Output r; static Work w; Request q={};
    w.limit=r.budget=q.budget=2560; w.best=0; w.focus_n=1;
    w.depth=12; w.pairs=1; r.plans[0]=candidate(0,2);
    r.attempts=r.primary=2048; r.selection.zero_routes=2048;
    CHECK(charge_review(r)); r.selection.replay_status=-3;
    v8_schedule(&q,nullptr,&w,&r,REVIEW);
    CHECK(w.n>0 && r.review==1+w.n && r.review+r.primary<=r.budget);
    return 0;
}

static int prepared_sequence() {
    static Journal j;
    static Openings pools[POTION_ARMS];
    static Output result;
    Request q={}; q.seq=1; q.turn=1; q.room=8; q.depth=12;
    q.adaptive=1; q.follow=1; q.budget=2560;
    q.data=duel();
    q.data.board.units[1].ice=6;
    q.data.board.tiles[0].free_play=0;
    q.data.board.tiles[0].charge=3;
    journal_begin(q,j,work);
    Plan& old=j.previous;
    old={}; old.horizon=12; old.alive=old.clear=old.complete=1;
    old.length=old.covered=old.turns=old.first_progress=3;
    old.arrival=old.first_kill=3*TURN_COST+3; old.progress=1;
    old.actions[0]={WAIT,-1,-1,-1};
    old.actions[1]={LOAD,0,-1,-1};
    old.actions[2]={FIRE,0,-1,-1};
    Input before=q.data, after=before;
    Events ev={};
    step(before,after.board,old.actions[0],ev);
    for (int i=0;i<after.board.count;++i) after.board.units[i].moved=0;
    q.data=after; ++q.seq; ++q.turn; q.prev_action=WAIT;
    Journal saved=j;
    // Identical turn number with changed inventory must invalidate the series.
    q.data.board.stock[HEAL]=q.data.board.bag_count=1;
    q.data.board.potions=1<<HEAL;
    v8_begin(&q,pools,&work,&result,&j);
    v8_follow(&q,pools,&work,&result);
    CHECK(!work.matched && !work.following && !result.selection.stop);
    q.data=after; j=saved;
    v8_begin(&q,pools,&work,&result,&j);
    v8_follow(&q,pools,&work,&result);
    CHECK(work.matched && work.following && result.selection.stop==FOLLOW_SEQUENCE);
    v8_pack(&q,pools,&work,&result);
    CHECK(result.review==1 && result.attempts==1 && !result.primary && !work.n);
    v8_branch(&q,pools,&work,&result,1);
    v8_schedule(&q,pools,&work,&result,REVIEW);
    v8_choose(&q,&work,&result);
    v8_end(&q,pools,&result,&j);
    CHECK(result.staged && !result.best.uses && result.best.actions[0].kind==LOAD);
    CHECK(result.best.length==2 && result.best.arrival==2*TURN_COST+2);
    CHECK(result.best.actions[1].kind==FIRE && result.best.continued && !work.n);
    before=q.data; ev={};
    step(before,q.data.board,result.best.actions[0],ev);
    for (int i=0;i<q.data.board.count;++i) q.data.board.units[i].moved=0;
    ++q.turn; ++q.seq; q.prev_action=LOAD;
    __builtin_memset(&result,0,sizeof(result));
    v8_begin(&q,pools,&work,&result,&j);
    v8_follow(&q,pools,&work,&result);
    CHECK(work.following && result.best.length==1 && result.best.actions[0].kind==FIRE);
    CHECK(clean_win(result.best) && result.review==1 && !result.primary);
    // Batch termination is independent of lane order. A missing arm or
    // an unaccounted shield must force ordinary search.
    result.selection={}; result.first_covered=result.first_available=1;
    CHECK(useful_batch(q,work,result)==SHORT_FINISH);
    result.deferred=1; CHECK(!useful_batch(q,work,result)); result.deferred=0;
    result.certified.shield_breaks=1; CHECK(!useful_batch(q,work,result));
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
    // Publish only a legal command. Leave the adjacent cell open.
    q.data=duel(); q.data.board.cells=3; q.data.board.units[1].cell=2;
    work.prior=prior; work.matched=0;out.best=b;out.certified={};out.plans[0]=a;out.count=1;
    keep_route(&q,&work,&out,&h);CHECK(out.best.root==b.root);
    work.matched=1;keep_route(&q,&work,&out,&h);
    CHECK(out.best.root==a.root && out.best.continued && h.previous.root==a.root);
    return 0;
}
int main() {
    CHECK(!shield_window());
    CHECK(!distinct_policies());
    CHECK(!escape_order());
    CHECK(!observed_replies());
    if (lower_bounds() || reach_mask()) return 1;
    if (advancing() || opening_progress() || before_reveal() || chronology()) return 1;
    if (carry_cases() || prepared_sequence() || partial_escape() || failed_replay_budget() || boss_objective() || conditional_prefixes() || emergency_item() || replay_boss_hit()) return 1;
    printf("Progress window, late override, safety, full outcome and history checks passed\n");
    return 0;
}
