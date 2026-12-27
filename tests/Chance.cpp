// CPU only. Use the solver directory from the assembled source tree.
// clang++ -std=c++14 -I solver tests/Chance.cpp -o chance_test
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
#define CHECK(test) do { if (!(test)) { printf("Chance.cpp line %d failed: %s\n",__LINE__,#test); return 1; } } while (0)

// The reference divides each draw by the sum of its own available weights.
// Testing the actual sampler also checks the ordering of the two selectors.
static int copies() {
    Input x={};
    for (int n=2;n<=TILES;++n) for (int far=0;far<=n;++far) {
        Board& b=x.board;
        b.tiles_count=n;
        for (int i=0;i<n;++i) {
            b.tiles[i].shot.id=i+1;
            Attack& a=x.defs[i+1];
            a.kind=DIRECT; a.count=2; a.offsets[0]=1;
            a.offsets[1]=i>=far ? 2 : (i%2 ? -3 : 3);
        }
        for (int last=-2;last<n;++last) for (int two=0;two<2;++two) {
            x.last_sato_tile=last;
            int size=two ? n*n:n,weights[TILES*TILES]={},sum=0;
            for (int k=0;k<size;++k) {
                Board r=b;
                Unit boss={};
                boss.kind=SATO; boss.flags=two?CORRUPTED:0;
                r.scenario=k;
                sato_copy(x,r,boss);
                CHECK(boss.count==1+two && r.chance_span==size);
                CHECK(boss.queue[0].id==k%n+1);
                CHECK(!two || boss.queue[1].id==k/n+1);
                weights[k]=r.copy_weight;
                sum+=weights[k];
            }
            if (last==-2) { CHECK(sum==0); continue; }
            CHECK(sum>0);
            for (int k=0;k<size;++k) {
                int i=k%n,j=k/n;
                int first=0,second=0,den1=0,den2=0;
                for (int t=0;t<n;++t) {
                    int base=t<far ? 10:30;
                    int a=t==last ? 3:base, b2=t==i ? 3:base;
                    den1+=a; den2+=b2;
                    if (t==i) first=a;
                    if (t==j) second=b2;
                }
                CHECK((long long)weights[k]*den1*(two?den2:1)==(long long)sum*first*(two?second:1));
            }
        }
    }
    // Only the queued slot is excluded, even if two tiles share an ID.
    Board hand={};
    hand.tiles_count=3; hand.queued=1; hand.queue[0]=1;
    hand.tiles[0].shot.id=hand.tiles[1].shot.id=1;
    hand.tiles[2].shot.id=3; x.last_sato_tile=-1;
    CHECK(sato_hand(x,hand)==5u);
    for (int k=0;k<4;++k) {
        Board b=hand; b.scenario=k;
        Unit boss={}; boss.kind=SATO; boss.flags=CORRUPTED;
        sato_copy(x,b,boss);
        CHECK(boss.count==2 && b.chance_span==4);
        CHECK(boss.queue[0].id==1+2*(k%2) && boss.queue[1].id==1+2*(k/2));
    }
    return 0;
}

// Two actions before the reveal and a suffix decided afterwards.
static Plan branch(int index,int lost,int suffix=WAIT,int span=2) {
    Plan p={};
    p.alive=p.complete=p.clear=p.progress=1;
    p.length=p.turns=3; p.horizon=4; p.samples=1;
    p.split=2; p.span=span; p.scenario_index=index; p.reveal=index+1;
    p.actions[2].kind=suffix;
    p.lost=lost; p.hits=lost>0;
    return p;
}
static Work work;
static Output result;
static Plan reduce(const Plan* rows,int count,int span,int mode) {
    // The device stores canonical rows first, then each group's siblings.
    __builtin_memset(&result,0,sizeof(result));
    work.n=count; work.extra=count*(span-1); work.combos=mode;
    work.phase=PRIMARY; work.firsts=1; work.jobs[0]=0; work.root_winner[0]=-1;
    for (int i=0;i<count;++i) {
        work.base[i]=count+(span-1)*i;
        work.rows[i]=rows[i*span];
        for (int j=1;j<span;++j) work.rows[work.base[i]+j-1]=rows[i*span+j];
    }
    v8_reduce(&work,&result);
    return work.best<0?Plan{}:result.plans[work.best];
}
static int groups() {
    Plan rows[]={branch(0,0,LEFT),branch(1,2,LEFT),branch(0,1,RIGHT),branch(1,0,RIGHT)};
    Plan adaptive=reduce(rows,2,2,1);
    CHECK(adaptive.mass==2 && adaptive.clean_mass==2 && !adaptive.lost);
    rows[2].before[1]=rows[3].before[1]=SHIELD;
    CHECK(reduce(rows,2,2,1).clean_mass==1);
    rows[2].before[1]=rows[3].before[1]=0;
    rows[3].reveal=rows[1].reveal=rows[0].reveal;
    CHECK(reduce(rows,2,2,1).clean_mass==1);
    rows[1].scenario_index=0;
    CHECK(!reduce(rows,1,2,1).length);
    rows[1]=branch(1,2);
    rows[1].model_unknown=8;
    Plan partial=reduce(rows,1,2,1);
    CHECK(!partial.mass && !partial.complete && partial.lost==2);
    rows[1].model_unknown=0;
    rows[0].complete=rows[0].clear=0;
    Plan uniform=reduce(rows,1,2,1);
    CHECK(!uniform.complete && !uniform.clear && uniform.clean_mass==1);
    CHECK(uniform.hit_mass==1 && uniform.lost_mass==2);
    rows[0].draw_mass=3; rows[1].draw_mass=10;
    Plan weighted=reduce(rows,1,2,3);
    CHECK(weighted.mass==13 && weighted.clean_mass==3 && weighted.hit_mass==10 && weighted.lost_mass==20);
    CHECK(compare_plan(uniform,weighted,false)>0);
    Plan fallback=reduce(rows,1,2,2);
    CHECK(!fallback.mass && fallback.lost==2);
    rows[0].draw_mass=0;
    CHECK(!reduce(rows,1,2,3).mass);
    rows[0].draw_mass=10;
    rows[1].draw_mass=3;
    Plan better=reduce(rows,1,2,3);
    CHECK(compare_plan(better,uniform,false)>0);
    Plan sure=branch(0,1);
    sure.span=sure.split=0;
    CHECK(compare_plan(better,sure,false)>0);
    CHECK(!rescue_better(sure,better,false) && !scout_better(sure,better,3));
    rows[1].alive=rows[1].complete=rows[1].clear=0;
    Plan fatal=reduce(rows,1,2,3);
    CHECK(!fatal.alive && fatal.clean_mass==10);
    CHECK(compare_plan(fatal,sure,false)<0 && compare_plan(sure,fatal,false)>0);
    // Equal clean fractions. Minimize expected hits before HP, then the worst case.
    Plan a[]={branch(0,0),branch(1,4)};
    Plan b[]={branch(0,0),branch(1,2)};
    b[1].hits=2;
    CHECK(compare_plan(reduce(a,1,2,1),reduce(b,1,2,1),false)>0);
    b[1].hits=1;
    CHECK(compare_plan(reduce(a,1,2,1),reduce(b,1,2,1),false)<0);
    Plan c[]={branch(0,0,WAIT,4),branch(1,0,WAIT,4),branch(2,1,WAIT,4),branch(3,3,WAIT,4)};
    CHECK(compare_plan(reduce(b,1,2,1),reduce(c,1,4,1),false)>0);
    return 0;
}
static int priorities() {
    Plan once=branch(0,3),twice=branch(0,2);
    once.split=twice.split=once.span=twice.span=0;
    twice.hits=2;
    ExtraReport extra={};
    extra.flags=X_LOSS;
    CHECK(plan_cost(once)<plan_cost(twice));
    CHECK(compare_plan(once,twice,false)>0);
    CHECK(rescue_better(once,twice,false) && scout_better(once,twice,3));
    CHECK(should_replace(work,extra,once,twice));
    CHECK(!should_replace(work,extra,twice,once));
    CHECK(plus_harm(harm(false,0,1,0,1),harm(false,0,1,0,1))==plan_cost(twice));
    CHECK(plus_harm(harm(false,0,1023,255,1),harm(false,0,2,1,1))==harm(false,0,1023,255,2));
    CHECK(harm(false,0,1023,255,255)<harm(false,1,0,0));
    CHECK(harm(false,3,1023,255,255)<harm(true,0,0,0));
    return 0;
}
static int solved() {
    // Each support member must survive and finish unhurt. Exercise both
    // outcome orders and all three weighting modes.
    for (int mode=1;mode<=3;++mode) for (int i=0;i<2;++i) {
        Plan rows[]={branch(0,0),branch(1,0)};
        rows[0].draw_mass=10; rows[1].draw_mass=3;
        rows[i].shield_breaks=1; rows[i].uses=1;
        Plan win=reduce(rows,1,2,mode);
        CHECK(solved_unhurt(win));
        Plan partial=branch(0,0);
        partial.complete=partial.clear=partial.split=partial.span=0;
        CHECK(compare_plan(win,partial,true)>0);
        CHECK(rescue_better(win,partial,1) && scout_better(win,partial,1));
        ExtraReport x={}; x.flags=X_SHIELD;
        CHECK(should_replace(work,x,win,partial));
        // An unverified hidden reply cannot beat an all-outcome clean win
        // merely because the winning policy spends a shield.
        partial.reply_partial=1; x.flags=X_LIGHT;
        CHECK(compare_plan(win,partial,false)>0 && compare_plan(partial,win,false)<0);
        CHECK(rescue_better(win,partial,0) && scout_better(win,partial,1));
        CHECK(should_replace(work,x,win,partial) && !should_replace(work,x,partial,win));
        rows[i].complete=0;
        CHECK(!solved_unhurt(reduce(rows,1,2,mode)));
        rows[i].complete=1; rows[i].model_unknown=8;
        CHECK(!solved_unhurt(reduce(rows,1,2,mode)));
        rows[i].model_unknown=0; rows[i].lost=rows[i].hits=1;
        CHECK(!solved_unhurt(reduce(rows,1,2,mode)));
        rows[i].lost=rows[i].hits=0; rows[i].revived=1;
        CHECK(!solved_unhurt(reduce(rows,1,2,mode)));
        rows[i].revived=0; rows[i].alive=rows[i].complete=rows[i].clear=0;
        Plan fatal=reduce(rows,1,2,mode);
        CHECK(!fatal.alive && !solved_unhurt(fatal));
        CHECK(compare_plan(partial,fatal,true)>0);
    }
    Plan reply=branch(0,0);
    reply.reply_partial=1;
    CHECK(!solved_unhurt(reply));
    reply.reply_partial=0; reply.response=harm(false,0,1,0,1);
    CHECK(!solved_unhurt(reply));
    reply.response=0; reply.light_cost=harm(true,0,0,0);
    CHECK(!solved_unhurt(reply));
    return 0;
}
int main() {
    if (copies() || groups() || priorities() || solved()) return 1;
    printf("Chance tests passed\n");
    return 0;
}
