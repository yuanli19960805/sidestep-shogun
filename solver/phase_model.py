"""Estimate phase transitions from the supplied event state."""
from copy import deepcopy
from math import isfinite

L,R='Left','Right'
# Hero slot, boss slot, ordered placements.
SATO_LAYOUTS={
    'duelAct':(2,4,()),
    'stormingTheWallsAct':(3,-1,(('Charger',0,R),('Ashigaru',1,R),('Barricade',4,L),('Sniper',5,R),('Sniper',6,L))),
    'ambushAct':(3,-1,(('Archer',0,R),('YariMaster',1,R),('YariMaster',5,L),('Archer',6,L))),
    'mirrorClashAct':(3,-1,(('Kabukai',0,R),('Strider',1,R),('Strider',5,L),('Kabukai',6,L))),
    'greatWaveAct':(0,-1,(('Ashigaru',2,L),('Charger',3,L),('Charger',4,L),('Charger',5,L),('Sniper',6,L))),
    'explosiveSituationAct':(3,-1,(('Warden',0,R),('Warden',1,R),('Warden',5,L),('Warden',6,L))),
    'finalAct1':(1,5,(('Guardian',0,R),('Guardian',2,L),('Archer',4,L),('Sniper',6,L))),
    'finalAct2':(2,6,(('YariMaster',0,R),('YariMaster',4,L),('Warden',5,L))),
    'finalActCorrupted':(3,6,(('Sniper',0,L),('Kabukai',1,R),('BlightCharger',2,R),('BlightCharger',4,L),('Kabukai',5,L))),
}
MINIONS=tuple(k for k,(_,boss,_) in SATO_LAYOUTS.items() if boss<0)
FINALS=tuple(k for k in SATO_LAYOUTS if k.startswith('final'))
# Base health before modifiers.
_BASE={'Ashigaru':(3,4),'Archer':(2,3),'YariMaster':(4,5),'Kabukai':(5,6),
       'Strider':(4,5),'Charger':(1,2),'Barricade':(5,5),'Sniper':(3,4),
       'Warden':(1,2),'Guardian':(5,7),'BlightCharger':(1,2)}
def _alive(e):
    return e.get('alive',True) is True and e.get('hp',1)>0

def _env(row):
    return row.get('encounter') or {}

def _hp(row,pair):
    high=_env(row).get('higherHp')
    if type(high) is bool: return pair[high]
    day=(row.get('progression') or {}).get('day')
    if type(day) is int and day>=1: return pair[day>=5]
    if pair[0]==pair[1]:return pair[0]

def _summon(row,kind,cell,facing):
    memory={'summoned':True,'firstTurn':False}
    if kind=='Warden':
        memory['previousAttack']=20
        source=_env(row).get('wardenSummon')
        if isinstance(source,str) and source:
            memory['enemiesToSummon']=[source]
    out=dict(kind=kind,cell=cell,facing=facing,memory=memory,action='Wait',queue=[],
             inanimate=kind=='Barricade',baseHp=_hp(row,_BASE[kind]),
             canBeElite=kind not in ('Warden','Barricade'))
    if kind=='Kabukai':out['lastKabukaiTile']=-1
    return out

def _pool(memory,key,act):
    allowed=MINIONS if key=='minionActs' else FINALS
    corrupted=memory.get('corrupted')
    if corrupted is False:allowed=allowed[:-1]
    if key in memory:
        seen=memory[key]
        if not isinstance(seen,(list,tuple)) or not seen or any(x not in allowed for x in seen):return ()
        return tuple(seen) if len(set(seen))==len(seen) else ()
    # Leave missing history unresolved.
    if type(corrupted) is bool and (key=='finalActs' or act==1):return allowed
    return ()

def sato_transitions(row,event=None):
    """Return possible layouts after a resolved event, or an empty mapping if unknown."""
    if row.get('cells')!=7 or not row.get('hero') or not _alive(row['hero']):return {}
    if not isinstance(row.get('enemies'),list):return {}
    living=[e for e in row['enemies'] if _alive(e)]
    visible=[e for e in living if e.get('kind')=='SatoBoss']
    hidden=_env(row).get('sato')
    if len(visible)>1 or (visible and hidden):return {}
    boss=visible[0] if visible else hidden
    if not boss or boss.get('kind')!='SatoBoss' or not _alive(boss):return {}
    m=boss.get('memory') or {}
    act=m.get('iAct')
    if type(act) is not int or act not in (1,2,3,4):return {}
    if event is None:
        if visible:
            if boss.get('action')!='Attack' or not any(x.get('name')=='Maku' for x in boss.get('queue',[])):return {}
            event='maku'
        else:event='clear'
    if event=='maku' and visible and act in (1,3):
        pool=_pool(m,'minionActs',act)
    elif event=='clear' and hidden and act in (2,4):
        if any(e.get('inanimate') is not True for e in living):return {}
        pool=('duelAct',) if act==2 else _pool(m,'finalActs',act)
    else:return {}
    result={}
    for key in pool:
        hero_pos,boss_pos,spawns=SATO_LAYOUTS[key]
        # Preserve the returning actor and its history.
        s=deepcopy(boss)
        s.update(cell=boss_pos,action='Wait',tileToPlay=None)
        if boss_pos>=0:s['facing']=L
        state=s['memory']
        state.update(iAct=act+1,firstTurn=boss_pos<0,alreadyAttackedInThisAct=False)
        if event=='maku':
            state['minionActs']=[x for x in pool if x!=key]
            s['queue']=[]
        result[key]=dict(probability=1/len(pool),hero={'cell':hero_pos,'facing':R},
                         sato=s,spawns=[_summon(row,*x) for x in spawns],
                         clearInanimate=[e.get('cell') for e in living if e.get('inanimate') is True])
    return result

def nearest_index(distances):
    """Return the nearest grid index, or None for invalid distances."""
    if not distances or not all(type(x) in (float,int) and isfinite(x) and x>=0 for x in distances):return None
    return min(range(len(distances)),key=distances.__getitem__)

def phase2_cell(cells,nearest,occupied):
    if type(cells) is not int or cells<1 or type(nearest) is not int or not 0<=nearest<cells:return None
    if occupied is None or not isinstance(occupied,(set,frozenset,tuple,list)):return None
    if any(type(x) is not int or not 0<=x<cells for x in occupied):return None
    for x in (nearest,nearest-1,nearest+1):
        if 0<=x<cells and x not in occupied:return x
    # The fallback may be occupied.
    return nearest

def shogun_transition(row,*,nearest_cell=None,occupied=None):
    """Estimate the next phase. Supply resolved occupancy and location for precise placement."""
    if not row.get('hero') or not _alive(row['hero']):return {}
    actors=row.get('enemies') or []
    candidates=[e for e in actors if e.get('kind')=='ShogunPhase1Boss']
    if len(candidates)!=1:return {}
    boss=candidates[0]
    if boss.get('facing') not in (L,R):return {}
    others=[e for e in actors if e is not boss and _alive(e)]
    retained=[e for e in others if e.get('kind','').endswith('Boss')]
    removed=[e for e in others if e not in retained]
    nearest=boss.get('cell') if nearest_cell is None else nearest_cell
    occupied_now=occupied if occupied is not None else [row['hero'].get('cell')]+[e.get('cell') for e in retained]
    cell=phase2_cell(row.get('cells'),nearest,occupied_now)
    if cell is None:return {}
    hp=_hp(row,(40,50))
    if hp is None and boss.get('maxHp') in (40,50):hp=boss['maxHp']
    memory=dict(firstTurn=False,summoned=True,previousPattern=0,drawPools={
        'patternGen':dict(choices=['dashAttack','dashBackAndMirror','corruptedBarrage'],
                          base=[1,1,1],weights=[1,1,1],factor=2,allowRepeat=True,previous=-1)})
    if type((boss.get('memory') or {}).get('corrupted')) is bool:
        memory['corrupted']=boss['memory']['corrupted']
    phase2=dict(kind='ShogunPhase2Boss',cell=cell,facing=boss['facing'],hp=hp,maxHp=hp,alive=True,
                ice=0,poison=0,curse=False,shield=False,action='Wait',queue=[],traits=['Quick','Unfreezable'],
                memory=memory,elite='None',inanimate=False,pattern=3)
    return dict(probability=1.0,spawns=[phase2],commitSeppuku=[e.get('cell') for e in removed],
                shieldDrops=[e.get('cell') for e in removed if e.get('kind')=='ShogunSummoner'],
                placementEstimated=nearest_cell is None or occupied is None,occupiedFallback=cell in occupied_now)
