#pragma once
#include "Device.hpp"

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
