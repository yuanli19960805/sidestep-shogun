"""Estimate encounter outcomes from one snapshot. Missing inputs can leave outcomes unknown."""
from collections import Counter
from functools import lru_cache
from itertools import permutations
from math import exp, fsum

_HP = {'Archer':(2,3),'Ashigaru':(3,4),'BlightCharger':(1,2),
       'Charger':(1,2),'Grappler':(5,6),'Guardian':(5,7),'Kabukai':(5,6),
       'ShadowDasher':(5,7),'Shinobi':(4,5),'Sniper':(3,4),'Strider':(4,5),
       'TwinTachi':(2,3),'YariMaster':(4,5)}
ELIGIBLE = frozenset(_HP)
_HP.update({'Barricade':(5,5),'Thorns':(1,1),'Dummy':(4,4),'CorruptedProgeny':(1,1),
            'Shielder':(4,5),'ShogunSummoner':(30,30),'Summoner':(15,15),
            'Swapper':(30,30),'Warden':(1,2)})
RANGED = frozenset(('Archer','BlightCharger','Charger','Grappler','ShadowDasher','Shinobi'))
NO_QUICK = frozenset(('BlightCharger','ShadowDasher','Shinobi'))
REGULAR = ('ReactiveShield','DoubleStrike','Heavy','Quick')
ITEMS = ('Edamame','CoolUp','Shield','D6','MassCurse','MassIce','MassPoison','RainOfMirrors')
_BOSS_COINS = dict.fromkeys(('BaruBoss','DaisukeBoss','HideyoshiBoss','IeyasuBoss',
                             'IwaoBoss','NobunagaBoss','ReiBoss'),10)
_BOSS_COINS.update(dict.fromkeys(('KowaBoss','StatueBoss','SatoBoss','FumikoBoss','GenericBoss'),5))
_BOSS_COINS.update(TwinMainBoss=3,TwinSideBoss=3,CorruptedSoulBoss=0,
                   ShogunPhase1Boss=0,ShogunPhase2Boss=0)
_FIXED = dict(DaisukeBoss='Charger',FumikoBoss='BlightCharger',ReiBoss='TwinTachi')
_ROTATIONS = {
    'IwaoBoss':(('YariMaster','Charger'),)*2,
    'IeyasuBoss':(('Sniper','Strider','Strider'),('Sniper','Strider','Warden')),
    'HideyoshiBoss':(('YariMaster','Archer','Shinobi'),('YariMaster','Shinobi','Grappler')),
    'KowaBoss':(('Ashigaru','Guardian','Ashigaru','Archer'),('Archer','Guardian','Ashigaru','Grappler')),
    'Summoner':(('Ashigaru','TwinTachi','Ashigaru','YariMaster'),)*2,
}
_CASTERS=set(_FIXED)|set(_ROTATIONS)|{'GenericBoss','Warden','ShogunSummoner','NobunagaBoss','CorruptedSoulBoss','BaruBoss'}

def _num(x):
    return type(x) in (int,float) and 0 <= x < 1e100

def _int(x):
    return type(x) is int and x >= 0

def _day(row):
    x=(row.get('progression') or {}).get('day')
    return x if _int(x) else -1

def _flag(row,key,day):
    flag=(row.get('encounter') or {}).get(key)
    if isinstance(flag,bool):return flag
    level=_day(row)
    return level>=day if level>=0 else None

def _floor(row):
    return [e for e in row.get('enemies',()) if e.get('alive',True) and not (e.get('soul') or {}).get('up')]

def _skills(row):
    return {x.get('name') if isinstance(x,dict) else x for x in row.get('skills',())}

def _names(value):
    if isinstance(value,(list,tuple)) and all(isinstance(x,str) and x for x in value):
        return tuple(value)
    return ()

def _read(raw):
    """Read a pool and its available history."""
    if not isinstance(raw,dict):return
    labels=_names(raw.get('choices'))
    w=raw.get('weights')
    if not labels or not isinstance(w,(list,tuple)) or len(labels)!=len(w) or not all(map(_num,w)):return
    if not any(w) or len(labels)>128:return
    prev=raw.get('previous')
    repeat=raw.get('allowRepeat')
    if type(repeat) is not bool:return
    if not repeat and (type(prev) is not int or not -1<=prev<len(labels)):return
    base=raw.get('base')
    if not isinstance(base,(list,tuple)) or len(base)!=len(w) or not all(map(_num,base)):base=()
    if base and any(bool(a)!=bool(b) for a,b in zip(w,base)):return
    factor=raw.get('factor')
    return labels,tuple(w),tuple(base),factor if _num(factor) and factor>0 else None,(-1 if repeat else prev),repeat

def _options(pool):
    labels,w,base,factor,prev,repeat=pool
    total=fsum(v for i,v in enumerate(w) if i!=prev)
    for i,value in enumerate(w):
        if i!=prev and value>0:yield i,value/total

def _advance(pool,index):
    labels,w,base,factor,prev,repeat=pool
    if not base or not factor:return
    return (labels,tuple(base[index] if j==index else x*factor for j,x in enumerate(w)),
            base,factor,-1 if repeat else index,repeat)

def probabilities(raw):
    p=_read(raw)
    result=Counter()
    if p:
        for i,w in _options(p):result[p[0][i]]+=w
    return dict(result)

def _orders(raw,count,sequential,limit):
    if not _int(count) or count>12:return {}
    if not count:return {():1.0}
    pool=_read(raw)
    if not pool:return {}
    out=Counter();nodes=0
    def rec(state,seq,mass):
        nonlocal nodes
        if len(seq)==count:
            out[seq]+=fsum(mass);return
        if not state:raise ValueError
        # Track arrivals and retries separately.
        total=fsum(state[1]) if sequential else fsum(pool[1])
        eligible=fsum(w for i,w in enumerate(state[1]) if i!=state[4])
        if not eligible:return
        a=eligible/total
        if sequential:
            accepted=[mass[0]*(1-(1-a)**101)]
        else:
            accepted=[0.];pending=0.
            for t in range(101):
                pending+=mass[t]
                accepted.append(pending*a)
                pending*=1-a
        for i,prob in _options(state):
            nodes+=1
            if nodes>limit:raise ValueError
            if sequential:
                nxt=_advance(state,i)
            else:
                weights=list(state[1]);weights[i]=0
                nxt=(state[0],tuple(weights),*state[2:])
            rec(nxt,seq+(state[0][i],),[m*prob for m in accepted])
    try:rec(pool,(),[1.] if sequential else [1.]+[0.]*101)
    except ValueError:return {}
    return dict(out)

def weighted_orders(raw,count,*,sequential=False,limit=20000,conditional=True):
    """Return ordered outcomes or an empty mapping on missing data or overflow."""
    out=_orders(raw,count,sequential,limit)
    z=fsum(out.values())
    if not z:return {}
    return {s:v/z for s,v in out.items()} if conditional else out

def eligible_traits(kind):
    if kind not in ELIGIBLE:return ()
    return REGULAR[:-1] if kind in NO_QUICK else REGULAR

def spawn_hp(kind,elite='None',higher=False):
    if kind not in _HP or type(higher) is not bool:return
    base,hard=_HP[kind];hp=hard if higher else base
    if elite=='None':return hp
    if kind not in ELIGIBLE or elite not in eligible_traits(kind)+('Corrupted',):return
    if elite=='ReactiveShield':return base+1
    return max(hp,base+(2 if elite=='DoubleStrike' else 1))

def _binary(row,corrupt):
    if corrupt and _flag(row,'eliteEnabled',2) is False:return 0.0
    key,active,threshold=('corruptElite','corruptEnabled',7) if corrupt else ('normalElite','eliteEnabled',2)
    enabled=_flag(row,active,threshold)
    if enabled is False:return 0.0
    pool=_read((row.get('encounter') or {}).get(key))
    if not pool or not enabled:return -1
    if len(pool[0])!=2 or set(pool[0])!={'True','False'} or not pool[-1]:return -1
    return pool[1][pool[0].index('True')]/fsum(pool[1])

def _elite(kind,normal,corrupt,summoned):
    if kind not in _HP and kind not in _BOSS_COINS:return {}
    choices=eligible_traits(kind)
    if not choices or normal==0 and (corrupt==0 or summoned):return {'None':1.0}
    if normal<0 or (normal<1 and not summoned and corrupt<0):return {}
    out={k:normal/len(choices) for k in choices if normal}
    if not summoned and corrupt>0 and normal<1:out['Corrupted']=(1-normal)*corrupt
    left=(1-normal)*(1 if summoned else 1-corrupt)
    if left>0:out['None']=left
    return out

def elite_distribution(row,kind,*,summoned=False,loaded=False):
    if loaded:return {'None':1.0}  # Keep persisted attributes.
    return _elite(kind,_binary(row,False),_binary(row,True),summoned)

def elite_orders(row,kinds,*,summoned=False):
    """Estimate promotions for the supplied order."""
    kinds=tuple(kinds)
    if len(kinds)>5 or any(k not in _HP and k not in _BOSS_COINS for k in kinds):return {}
    env=row.get('encounter') or {}
    a,b=(_read(env.get(k)) for k in ('normalElite','corruptElite'))
    ordinary,corrupt=_binary(row,False),_binary(row,True)
    if all(not eligible_traits(k) for k in kinds) or ordinary==0 and not a and (summoned or corrupt==0):
        return {('None',)*len(kinds):1.0}
    if ordinary<0 or not summoned and corrupt<0:return {}
    output=Counter()
    def binary(pool,enabled):
        if not enabled:
            yield False,1.0,pool
        else:
            if pool is None:raise ValueError
            for i,p in _options(pool):yield pool[0][i]=='True',p,_advance(pool,i)
    def visit(seq,mass,normal,evil):
        if len(seq)==len(kinds):
            output[seq]+=mass;return
        opts=eligible_traits(kinds[len(seq)])
        if not opts:
            visit(seq+('None',),mass,normal,evil);return
        for success,p,fresh in binary(normal,_flag(row,'eliteEnabled',2)):
            if success:
                for trait in opts:visit(seq+(trait,),mass*p/len(opts),fresh,evil)
            else:
                for yes,q,new in binary(evil,not summoned and _flag(row,'corruptEnabled',7)):
                    visit(seq+('Corrupted' if yes else 'None',),mass*p*q,fresh,new)
    try:visit((),1.0,a,b)
    except ValueError:return {}
    return dict(output)

def profile(row,kind):
    higher=_flag(row,'higherHp',5)
    variants=('None',)+eligible_traits(kind)+(('Corrupted',) if kind in ELIGIBLE else ())
    return dict(eligible=kind in ELIGIBLE,ranged=kind in RANGED,
                hp={v:spawn_hp(kind,v,higher) for v in variants} if higher is not None else {},
                traits=eligible_traits(kind),elite=elite_distribution(row,kind),
                summonedElite=elite_distribution(row,kind,summoned=True),
                facing='toward' if kind in ('CorruptedProgeny','Barricade','Dummy') else 'random' if kind in _HP else None,
                firstIntent=('PlayTile' if kind in ('Summoner','ShogunSummoner','Swapper') else 'Wait' if kind in _HP else None),
                firstTiles={'Summoner':{'Summon':1.},'Swapper':{'BossSwap':1.},
                            'ShogunSummoner':{'Summon':.5,'ShieldAllied':.5}}.get(kind,{}))

def wave_info(row,*,count=None):
    """Advance the wave clock using the final enemy count."""
    w=row.get('wave') or {}
    wave=w.get('next') or {}
    kinds=_names(wave.get('enemies'))
    size=len(kinds) if kinds else -1
    last=w.get('isLast')
    if last is None and _int(w.get('number')) and _int(w.get('total')):
        last=w['number']>=w['total']
    if count is None:count=len(_floor(row)) if 'enemies' in row else None
    cells=row.get('cells')
    timer=w.get('turnsUntilNext')
    cap=w.get('oneEnemyCap',6)
    if type(timer) is int and _int(count) and _int(cap):
        timer=(min(timer,cap) if count==1 else timer)-1
    else:timer=None
    blocked=None
    if _int(count) and size>0 and _int(cells):
        blocked=count+size>(cells+1)//2
    elif 'enemies' in row and count==len(_floor(row)):
        blocked=w.get('nextBlockedByCrowding')
    due=-1
    if last is True or not w and row.get('room') in ('BossRoom','CampRoom'):
        due=0;size=0;kinds=()
    elif last is False and _int(count):
        if count==0:due=1
        elif blocked is True or timer is not None and timer>0:due=0
        elif blocked is False and timer is not None:due=1
    odds=None
    if _int(w.get('number')) and 'skills' in row:
        odds='OddCurse' in _skills(row) and w['number']%2==0
    return dict(waveSize=size,waveDuration=wave.get('duration') if _int(wave.get('duration')) else -1,
        waveKinds=kinds,waveDue=due,waveSummoned=wave.get('summoned',False),
        waveTimerAfter=timer,blocked=blocked,oneEnemyCap=cap,oddCurse=odds)

def _layout(row):
    n=row.get('cells');hero=(row.get('hero') or {}).get('cell')
    if not _int(n) or not _int(hero) or hero>=n or n>24 or 'enemies' not in row:return
    cells=[None]*n;cells[hero]='Hero'
    for e in _floor(row):
        i=e.get('cell')
        if not _int(i) or i>=n or cells[i] is not None or not e.get('kind'):return
        cells[i]=e['kind']
    return tuple(cells)

def _veto_surround(row,layout):
    h=layout.index('Hero')
    if any(e.get('queue') and abs(e['cell']-h)==1 for e in _floor(row)):return True
    hero=row['hero']
    q=len(hero['queue']) if isinstance(hero.get('queue'),list) else None
    hand=[t for t in row.get('tiles',()) if t.get('where')=='HandTileContainer']
    charged=sum(t.get('charged') is True for t in hand)
    if q is not None and (q>=2 or q>=1 and charged>=1) or charged>=3:return False
    special=hero.get('special') or {}
    good=(row.get('encounter') or {}).get('specialEvasive')
    if good is None:
        name=special.get('name')
        if name in ('SwapSpecialMove','PushSpecialMove'):good=True
        if name in ('ThrowSpecialMove','PhaseSpecialMove','SwapTossSpecialMove','NoSpecialMove'):good=False
    if good and special.get('charged'):return False
    if good is None and special.get('charged') is not False or good and 'charged' not in special:return
    if q is None or 'tiles' not in row or any('charged' not in t for t in hand):return
    if any('queue' not in e and abs(e['cell']-h)==1 for e in _floor(row)):return
    return True

def _surrounded(layout,h):
    return len(layout)>1 and (h==0 or layout[h-1] is not None) and (h+1==len(layout) or layout[h+1] is not None)

@lru_cache(maxsize=4096)
def _weights(n,h,occupied):
    """Normalize relative placement weights."""
    ans=[]
    for i in range(n):
        if occupied>>i&1:continue
        edge=i in (0,n-1)
        adjacent=(i>0 and occupied>>(i-1)&1)+(i+1<n and occupied>>(i+1)&1)
        open_side=(occupied&((1<<h)-1)==0) if i<h else (occupied>>(h+1)==0)
        closing=abs(i-h)==1 and 0<=2*h-i<n and occupied>>(2*h-i)&1
        ans.append((i,1.0/(5-edge+10*adjacent-open_side+25*closing)))
    z=fsum(x[1] for x in ans)
    return tuple((i,p/z) for i,p in ans)

def placement_orders(row,kinds=None,*,limit=50000):
    """Enumerate ordered placements for a single wave."""
    if kinds is None:kinds=wave_info(row)['waveKinds']
    kinds=tuple(kinds)
    layout=_layout(row)
    if not layout or not kinds or len(kinds)>5 or layout.count(None)<len(kinds):return {}
    if any(k not in _HP and k not in _BOSS_COINS for k in kinds+layout if k not in (None,'Hero')):return {}
    h=layout.index('Hero')
    n=len(layout)
    flag=False if _surrounded(layout,h) else _veto_surround(row,layout)
    turns=set(permutations(kinds))
    nout=len(turns)
    for i in range(len(kinds)):nout*=layout.count(None)-i
    if nout>limit:return {}
    original=sum((v is not None)<<i for i,v in enumerate(layout))
    store=[];retry=0.0
    def choose(mask,positions,mass):
        nonlocal retry
        if len(positions)<len(kinds):
            for i,p in _weights(n,h,mask):choose(mask|1<<i,positions+(i,),mass*p)
            return
        left=(mask&((1<<h)-1)).bit_length()-1
        m=mask>>(h+1)
        right=h+(m&-m).bit_length() if m else n
        for order in turns:
            arr=list(layout)
            for i,k in zip(positions,order):arr[i]=k
            veto=left>=0 and right<n and arr[left] in RANGED and arr[right] in RANGED
            if not veto and _surrounded(arr,h):
                if flag is None:raise ValueError
                veto=flag
            q=mass/len(turns)
            retry+=q if veto else 0.0
            store.append((tuple(zip(order,positions)),q,veto))
    try:choose(original,(),1.0)
    except ValueError:return {}
    ok=sum(retry**i for i in range(5))
    return {k:q*(retry**4 if bad else ok) for k,q,bad in store}

def spawn_cells(row,kind):
    return {key[0][1]:mass for key,mass in placement_orders(row,[kind]).items()}

def _summon_rule(row,e):
    """Return the selection mode, data and cursor."""
    k=e['kind'];m=e.get('memory') or {};c=m.get('corrupted')
    env=row.get('encounter') or {};won=env.get('shogunDefeated')
    pos=m.get('iSummon')
    if k=='CorruptedSoulBoss':
        if len(_floor(row))>=5:return 'fixed',('CorruptedProgeny',),0
        return 'memory',(m.get('drawPools') or {}).get('enemyToSummonGen'),None
    if k=='BaruBoss':return 'uniform',_names(m.get('summonChoices')) or ('Charger','TwinTachi','Ashigaru','Sniper'),None
    if k=='ShogunSummoner':
        both=sum(x.get('kind')==k for x in _floor(row))==2
        names=_names(m.get('summonEasy' if both else 'summonHard')) or _names(m.get('summonChoices'))
        if not names and not both:names=('ShadowDasher','Guardian','Grappler')
        if not names and both and type(won) is bool:names=('TwinTachi','Ashigaru','YariMaster')+(('Sniper',) if won else ())
        return 'uniform',names,None
    names=_names(m.get('enemiesToSummon'))
    if k=='NobunagaBoss':
        if c is True:names=_names(m.get('summonCorrupted')) or names or ('Archer','YariMaster','Grappler','Sniper','Kabukai','Shinobi')
        elif c is False and _int(e.get('hp')) and _int(e.get('maxHp')):
            hard=e['hp']<=e['maxHp']//2
            names=_names(m.get('summonHard' if hard else 'summonEasy')) or names
            if not names and type(won) is bool:
                names=(('Guardian','Grappler','YariMaster') if hard else ('Archer','YariMaster'))+(('Sniper',) if won else ())
    if not names and k in _ROTATIONS and (type(c) is bool or k in ('IwaoBoss','Summoner')):
        names=_ROTATIONS[k][int(bool(c))]
        if k in ('KowaBoss','Summoner'):
            if type(won) is not bool:names=()
            elif won:names+=('Sniper',)
    if not names and k in _FIXED:names=(_FIXED[k],)
    if names and len(set(names))==1:return 'fixed',names,0
    return 'rotation' if names else 'unknown',names,pos

def _plan(row,e,limit):
    k=e['kind'];m=e.get('memory') or {}
    mode,data,pos=_summon_rule(row,e)
    seq=();dist={};support=()
    if mode=='memory':
        dist=probabilities(data);support=tuple(dist)
    elif mode=='uniform':
        dist={v:n/len(data) for v,n in Counter(data).items()};support=tuple(dist)
    elif data:
        support=tuple(dict.fromkeys(data))
        if type(pos) is int and pos>=-1:
            seq=tuple(data[(pos+j+1)%len(data)] for j in range(3))
            dist={seq[0]:1.0}
    now=sum(2 if z.get('effect')=='DoubleStrike' else 1 for z in e.get('queue',()) if z.get('name')=='Summon')
    pending=0
    if e.get('action')=='PlayTile' and e.get('tileToPlay')=='Summon':
        fx=m.get('tileEffectToPlay')
        pending=2 if fx=='DoubleStrike' else 1 if fx is not None else -1
    clock=m.get('waitBeforeSummoning',m.get('waitCountdown'))
    due=now if e.get('action')=='Attack' and not e.get('ice') else 0
    if k=='KowaBoss':
        clock=m.get('spawningCountdown')
        fills=max(0,m.get('maxEnemies',3)-len(_floor(row)))
        due=now=(fills if type(clock) is int and clock<=1 else 0)
    return dict(known=bool(dist),mode=mode,next=dist,sequence=seq,support=support,
                limit=limit, count=min(now,limit) if limit>=0 else -1,
                imminent=min(due,limit) if limit>=0 else -1,pending=pending,
                countdown=clock,summoned=True,rotation=data if mode=='rotation' else (),
                cursor=pos if mode=='rotation' else None)

def summon_orders(row,e,count=None):
    """Estimate consecutive spawns from the current snapshot."""
    limit=row['cells']-1-len(_floor(row)) if _int(row.get('cells')) else -1
    if limit<0:return {}
    if count is None:count=_plan(row,e,limit)['count']
    if not _int(count) or count>5:return {}
    count=min(count,limit)
    if not count:return {():1.}
    mode,data,pos=_summon_rule(row,e)
    if mode=='memory':
        active=min(count,max(0,5-len(_floor(row))))
        return {key+('CorruptedProgeny',)*(count-active):p for key,p in weighted_orders(data,active,sequential=True).items()}
    if not data:return {}
    if mode=='uniform':
        dist={v:n/len(data) for v,n in Counter(data).items()}
        result={():1.}
        for i in range(count):result={s+(k,):mass*p for s,mass in result.items() for k,p in dist.items()}
        return result
    if type(pos) is int and pos>=-1:return {tuple(data[(pos+i+1)%len(data)] for i in range(count)):1.}
    return {}

def drop_rate(count,rate,rooms,per_room=10,variance=0.5):
    """Estimate the rate before priority filtering."""
    if not all(map(_int,(count,rooms,per_room))) or not per_room or not _num(rate) or not _num(variance) or not variance:return
    target=rooms*rate
    exponent=((count-target)/target if target else count)/variance
    return min(1.0,2*rate/per_room/(1+exp(exponent))) if exponent<700 else 0.0

def drop_categories(row, *, combo_heal=False):
    """Return mutually exclusive drop categories."""
    env=row.get('encounter') or {}
    d=env.get('drop') or {}
    low=_flag(row,'lowerDrops',3)
    hero=row.get('hero') or {}
    potions=row.get('potions')
    if not isinstance(potions,(tuple,list)) or row.get('potionCount',len(potions))!=len(potions):return {}
    if not _int(hero.get('hp')) or not _int(hero.get('maxHp')):return {}
    hp=hero['hp']
    if combo_heal and hp>0:hp=min(hp+1,hero['maxHp'])
    doses=potions.count('Edamame')
    result={};left=1.
    for key,base in zip(('heal','potion','scroll'),(.30,.25,.25) if low else (.45,.40,.40)):
        r=d.get(key+'Rate',base if low is not None else None)
        p=drop_rate(d.get(key),r,d.get('rooms'),d.get('perRoom',10),d.get('variance',.5))
        if p is None:return {}
        if key=='heal' and not doses and hp<hero['maxHp']//2:p=min(1.,p*1.5)
        result[key]=p*left;left*=1-p
    result['convert']=0.
    if doses>=2:result['convert'],result['heal']=result['heal'],0.
    result['none']=left
    return result

def _coin(row):
    d=(row.get('encounter') or {}).get('drop') or {}
    low=_flag(row,'lowerDrops',3)
    x=d.get('coinRate',.30 if low else .45 if low is not None else None)
    return x if _num(x) and x<=1 else -1

def _items(row):
    d=(row.get('encounter') or {}).get('drop') or {}
    result={key:probabilities(d.get(key+'Pool')) for key in ('heal','potion','scroll')}
    return result

def _loot(row,e,ctx,streak,seppuku,cell):
    cats,items,coin,conversion,filled,skills=ctx
    k=e.get('kind');m=e.get('memory') or {}
    summoned=m.get('summoned')
    combo=bool(streak>0 and not seppuku and not e.get('inanimate',k in ('Thorns','Dummy','Barricade')))
    if combo and streak>=2 and 'TripleComboHeal' in skills:
        cats=drop_categories(row,combo_heal=True)
    boon=.2 if combo and 'ComboBoon' in skills else 0.
    extra=combo and 'ComboCoin' in skills and summoned is False
    fixed=_BOSS_COINS.get(k,0)+int(extra)
    shield=k=='ShogunSummoner'
    out=dict(known=False,eligible=None,coin=-1.,fixedCoins=fixed,bonusCoins=-1.,
             deathSpawn='CorruptedProgeny' if e.get('elite')=='Corrupted' else None,
             items={'Shield':1.} if shield else {},none=-1.,boon=boon,converted=0.,categories={})
    if type(summoned) is not bool:return out
    out.update(eligible=not summoned,coin=0. if summoned else coin)
    obstructed=shield or summoned or (filled is not None and cell in filled)
    if not obstructed and (not cats or filled is None):return out
    normal=0. if obstructed else 1.-boon
    probs={key:cats[key]*normal if normal else 0. for key in ('heal','potion','scroll','convert')}
    convert=probs['convert']
    if not _int(conversion):return out
    out.update(categories=probs,bonusCoins=convert*conversion,converted=convert)
    counts=Counter(out['items']);known=out['coin']>=0
    for key in ('heal','potion','scroll'):
        mass=probs[key]+(boon if key=='scroll' else 0.)
        if not mass:continue
        if not items[key] or any(name not in ITEMS for name in items[key]):known=False;continue
        for name,prob in items[key].items():counts[name]+=mass*prob
    out.update(items=dict(counts),known=known,none=0. if shield else max(0.,1.-boon-sum(probs[key] for key in ('heal','potion','scroll'))))
    return out

def _drop_ctx(row):
    d=(row.get('encounter') or {}).get('drop') or {}
    filled={x.get('cell') for x in row['groundItems'] if x.get('name')!='Coin'} if isinstance(row.get('groundItems'),list) else None
    return drop_categories(row),_items(row),_coin(row),d.get('convertCoins',2),filled,_skills(row)

def drop_distribution(row,e,*,prior_kills=0,seppuku=False,cell=None):
    """Use the state before the next death and count prior kills this turn."""
    return _loot(row,e,_drop_ctx(row),prior_kills,seppuku,e.get('cell') if cell is None else cell)

def combo_deal(row,consumed):
    if not _int(consumed) or 'skills' not in row:return {}
    if not consumed or consumed%2 or 'ComboDeal' not in _skills(row):return {'None':1.}
    return dict.fromkeys(ITEMS,1./len(ITEMS))

def _get_plan(row,e,spaces):
    plan=_plan(row,e,spaces)
    m=e.get('memory') or {}
    if e['kind']=='ShogunSummoner':
        both=sum(x.get('kind')=='ShogunSummoner' for x in _floor(row))==2
        plan['interval']=m.get('summonIntervalEasy',7) if both else m.get('summonIntervalHard',4)
    if e['kind']=='KowaBoss':plan['interval']=m.get('summonInterval',8)
    if e['kind']=='Summoner':plan['interval']=m.get('turnsToWaitBeforeSummoning')
    if e['kind']=='NobunagaBoss':
        plan['easy']=_names(m.get('summonEasy'))
        plan['hard']=_names(m.get('summonHard'))
    return plan

def summon_slot(e):
    # Keep projected and ground actors distinct.
    if e.get('kind')=='CorruptedSoulBoss' and (e.get('soul') or {}).get('up'):return -1
    cell=e.get('cell')
    return cell if _int(cell) else None

def gpu_inputs(row):
    """Build compact per-actor estimates. Outcomes may be correlated."""
    info=wave_info(row)
    actors=_floor(row)
    spaces=(row['cells']-1-len(actors)) if _int(row.get('cells')) else -1
    context=_drop_ctx(row)
    drops={};plans={};sure={};kinds=set(info['waveKinds'])
    for e in row.get('enemies',()):
        cell=summon_slot(e)
        if cell is None or not e.get('alive',True):continue
        up=(e.get('soul') or {}).get('up')
        if not up:drops[cell]=_loot(row,e,context,0,False,cell)
        if e.get('kind') not in _CASTERS:continue
        if cell in plans:
            plans.pop(cell,None);sure.pop(cell,None);continue
        plan=_get_plan(row,e,spaces)
        plans[cell]=plan;kinds.update(plan['support'])
        if len(plan['next'])==1:sure[cell]=next(iter(plan['next']))
    profiles={k:profile(row,k) for k in sorted(kinds)}
    info.update(day=_day(row),normalElite=_binary(row,False),corruptElite=_binary(row,True),
                summon=sure,summons=plans,drops=drops,profiles=profiles,dropCategories=context[0],
                itemPools=context[1],coinRate=context[2],convertCoins=context[3],
                avoidSurround=_veto_surround(row,layout) if (layout:=_layout(row)) else None)
    return info

def encounter(row):
    """Return a serializable encounter summary."""
    g=gpu_inputs(row)
    wave={k:g[k] for k in ('waveSize','waveDuration','waveKinds','waveDue','waveSummoned','waveTimerAfter','blocked','oneEnemyCap','oddCurse')}
    later=(row.get('wave') or {}).get('later',())
    wave['later']=[dict(kinds=_names(x.get('enemies')),duration=x.get('duration'),summoned=x.get('summoned')) for x in later if isinstance(x,dict)]
    elite=dict(normal=g['normalElite'],corrupt=g['corruptElite'],profiles=g['profiles'])
    return dict(wave=wave,elite=elite,drops=g['drops'],summons=g['summons'],gpu=g)
