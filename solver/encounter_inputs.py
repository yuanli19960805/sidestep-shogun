"""Pack optional encounter data for CUDA."""
import ctypes as C
from math import isfinite
from encounter_model import gpu_inputs, profile, RANGED, _skills, summon_slot

I, F, U = C.c_int32, C.c_float, C.c_uint8
KINDS, WAVES, SLOTS, ACTORS = 38, 8, 12, 13
def fields(names, kind=I):
    return [(name,kind) for name in names.split()]


class Living(C.Structure):
    _fields_ = fields("enabled waves_entered spawned trials streak coins items simulated_loot") + [
        ("elite", F*4), ("drop_counts", I*3), ("item_mass", (F*9)*3)] + fields("last_item expected consumed") + [("loot_seed",C.c_uint32)] + fields(
        "act minions sato_hp sato_max sato_flags sato_ice sato_poison sato_curse sato_shield phase_cell phase_traits curtain transitions")


class Wave(C.Structure):
    _fields_ = fields("duration size flags") + [("members",U*SLOTS)]


class Sequence(C.Structure):
    _fields_ = fields("mode size harder interval fast") + [("members",U*SLOTS), ("alternate",U*SLOTS)]


class Species(C.Structure):
    _fields_ = fields("flags traits",U) + [("hp",U*6)]


class Theatre(C.Structure):
    _fields_ = fields("hero boss size") + [("slots",I*5)]


class Duel(C.Structure):
    _fields_ = fields("count remaining cap evasive elite_mode loot_mode bonus convert") + [
        ("rates",F*3), ("target",F*3), ("factor",F*5), ("elite_base",F*4),
        ("item_base",(F*9)*3), ("coin_rate",F), ("variance",F),
        ("species",Species*KINDS), ("waves",Wave*WAVES), ("summons",Sequence*ACTORS)] + fields(
        "phase_pool phase_hp finals warden") + [("acts",Theatre*9)]


def _cap(x, lo=0, hi=1000000, unknown=0):
    return x if type(x) is int and lo<=x<=hi else unknown


def _valid(x, maxval=1.e20):
    return type(x) in (float,int) and isfinite(x) and 0 <= x <= maxval


def _indices(names, kinds):
    if (not isinstance(names,(list,tuple)) or not 0<len(names)<=SLOTS or
        any(not isinstance(n,str) or n not in kinds[1:] for n in names)):
        return ()
    return tuple(kinds.index(n) for n in names)


def _read_weights(data,choices):
    if not isinstance(data,dict) or data.get("allowRepeat") is not True:
        return
    names,base,weights=(data.get(k,[]) for k in ("choices","base","weights"))
    factor=data.get("factor")
    if (not all(isinstance(a,list) for a in (names,base,weights)) or
        not 0<len(names)==len(base)==len(weights) or
        not _valid(factor,8.) or factor<1 or not all(_valid(x) for x in base+weights) or
        not all(n in choices and n is not None for n in names) or len(set(names))!=len(names)
        or not sum(base) or not sum(weights) or any((x>0)!=(y>0) for x,y in zip(base,weights))):
        return
    return factor,[(choices.index(n),x,y) for n,x,y in zip(names,base,weights)]


def _assemble_pools(env, g, q, b, potions):
    for i,name in enumerate(("normalElite","corruptElite")):
        x=_read_weights(env.get(name),("False","True"))
        if g[name]<0:
            q.elite_mode|=4<<i
        elif g[name] or (x and env.get(("eliteEnabled","corruptEnabled")[i]) is True):
            if x and len(x[1])==2:
                q.elite_mode|=1<<i
                q.factor[i]=x[0]
                for j,base,current in x[1]:
                    q.elite_base[i*2+j]=base
                    b.elite[i*2+j]=current
            else:
                q.elite_mode|=4<<i
    d=env.get("drop") or {}
    if _valid(g["coinRate"],1):
        q.coin_rate=g["coinRate"]
        q.loot_mode=1
    if not g["dropCategories"]:return
    per,variance,rooms=d.get("perRoom"),d.get("variance"),d.get("rooms")
    if not (_cap(per) and _valid(variance,100.) and variance>0 and _cap(rooms,unknown=-1)>=0):return
    q.variance=variance
    q.convert=_cap(g["convertCoins"],0,100)
    for i,key in enumerate(("heal","potion","scroll")):
        rate=d.get(key+"Rate")
        count=d.get(key)
        if not _valid(rate,10.) or _cap(count,unknown=-1)<0:return
        q.rates[i]=2*rate/per
        q.target[i]=rooms*rate
        b.drop_counts[i]=count
        x=_read_weights(d.get(key+"Pool"),potions)
        if not x:return
        q.factor[i+2]=x[0]
        for j,base,current in x[1]:
            q.item_base[i][j]=base
            b.item_mass[i][j]=current
    q.loot_mode|=2


def _encode_actor(q,u,i,e,g,env,kinds,needed):
    memory=e.get("memory") or {}
    summoned=memory.get("summoned")
    if type(summoned) is bool:u.summons=1 if summoned else 2
    plan=g["summons"].get(summon_slot(e))
    if not plan or e.get("kind")!=kinds[u.kind]:return
    s=q.summons[i]
    k=e["kind"]
    mode=plan["mode"]
    order=plan.get("rotation")
    if k=="CorruptedSoulBoss":
        s.mode=4
        needed.update(plan.get("support",()))
        # Include candidates needed by later draws.
        pool=(memory.get("drawPools") or {}).get("enemyToSummonGen")
        if isinstance(pool,dict) and isinstance(pool.get("choices"),(list,tuple)):
            needed.update(k for k in pool["choices"] if k in kinds)
        needed.add("CorruptedProgeny")
        return
    if mode=="fixed":
        order=plan["sequence"][:1]
    elif mode=="uniform":
        order=memory.get("summonChoices") or plan["support"]
    hard=()
    if k=="NobunagaBoss" and not memory.get("corrupted") or k=="ShogunSummoner":
        light=memory.get("summonEasy")
        heavy=memory.get("summonHard")
        if light and heavy:order,hard=light,heavy
    members=_indices(order,kinds)
    if not members or not plan["known"]:return
    s.mode={"fixed":1,"rotation":2,"uniform":3}.get(mode,0)
    s.size=len(members)
    s.members[:s.size]=members
    u.summon_cursor=_cap(plan.get("cursor"),-1,126,-1)
    alt=_indices(hard,kinds)
    if alt:
        s.harder=len(alt)
        s.alternate[:len(alt)]=alt
    s.interval=_cap(plan.get("interval"),0,300)
    if k=="ShogunSummoner":
        s.interval=_cap(memory.get("summonIntervalEasy"),0,300,7)
        s.fast=_cap(memory.get("summonIntervalHard"),0,300,4)
    needed.update(kinds[j] for j in members+alt)


def _phases(row,data,kinds,needed):
    from phase_model import SATO_LAYOUTS, _pool, shogun_transition
    actors=row.get("enemies") or []
    env=row.get("encounter") or {}
    q,l=data.duel,data.board.living
    if any(e.get("kind")=="ShogunPhase1Boss" for e in actors):
        plan=shogun_transition(row)
        if plan and data.pool_count<len(data.pools):
            j=data.pool_count
            d=data.pools[j]
            d.base[:3]=[1,1,1]
            d.repeat=1
            d.mask=7
            data.board.previous[j]=-1
            data.pool_count+=1
            q.phase_pool=data.pool_count
            q.phase_hp=plan["spawns"][0]["hp"]
    visible=[e for e in actors if e.get("kind")=="SatoBoss"]
    hidden=env.get("sato")
    if row.get("cells")!=7 or len(visible)+bool(hidden)!=1:return
    boss=visible[0] if visible else hidden
    memory=boss.get("memory") or {}
    act=_cap(memory.get("iAct"),1,5)
    if (boss.get("kind")!="SatoBoss" or not _cap(boss.get("hp")) or
            not _cap(boss.get("maxHp")) or not act or
            (hidden and act not in (2,4)) or (visible and act not in (1,3,5))):return
    l.act=act
    data.board.units[0].flags|=4096
    if hidden:
        if boss.get("queue") or not boss.get("alive",True):l.act=0;return
        l.sato_hp=boss["hp"];l.sato_max=boss["maxHp"]
        l.sato_flags=64|2|128*int(memory.get("corrupted") is True)
        l.sato_curse=int(bool(boss.get("curse")))
        l.sato_ice=_cap(boss.get("ice"),0,99)
        l.sato_poison=_cap(boss.get("poison"),0,99)
        l.sato_shield=int(bool(boss.get("shield")))
        data.last_sato_tile=_cap(boss.get("lastSatoTile"),-1,data.board.tiles_count-1,-2)
    minions=_pool(memory,"minionActs",act)
    finals=_pool(memory,"finalActs",act)
    for idx,(name,(hero,boss_pos,units)) in enumerate(SATO_LAYOUTS.items()):
        dest=q.acts[idx]
        if name in minions:l.minions|=1<<idx
        elif name in finals:q.finals|=1<<idx
        elif name!="duelAct":continue
        dest.hero=hero
        dest.boss=boss_pos
        dest.size=len(units)
        for j,(kind,cell,direction) in enumerate(units):
            needed.add(kind)
            dest.slots[j]=cell | (8 if direction=="Right" else 0) | (kinds.index(kind)<<4)
    q.warden=_cap(kinds.index(env["wardenSummon"]),1,len(kinds)-1) if env.get("wardenSummon") in kinds else 0
    if q.warden:needed.add(kinds[q.warden])


def _encode(row,state,data,kinds,potions):
    env=row.get("encounter") or {}
    wave=row.get("wave") or {}
    if not env and not wave.get("next"):return
    g=gpu_inputs(row)
    q,b=data.duel,data.board.living
    b.enabled=1
    b.consumed=_cap(env.get("consumablesThisTurn"),0,100,-1)
    b.streak=_cap(env.get("killStreak"),0,999)
    q.cap=_cap(g["oneEnemyCap"],0,999,6)
    q.evasive=int(env.get("specialEvasive",data.board.special in (0,1)) is True)
    skills=_skills(row)
    q.bonus=int("ComboCoin" in skills)+2*int("ComboBoon" in skills)+4*int("ComboDeal" in skills)
    _assemble_pools(env,g,q,b,potions)
    needed=set()
    number,total=wave.get("number"),wave.get("total")
    q.remaining=total-number if _cap(total) and _cap(number) and total>=number else -1
    if not data.board.last and g["waveSize"]>0:
        for x in [wave["next"],*(wave.get("later") or ())][:WAVES]:
            if not isinstance(x,dict):break
            seq=_indices(x.get("enemies"),kinds)
            if not seq or _cap(x.get("duration"),0,999,unknown=-1)<0:break
            slot=q.waves[q.count]
            slot.duration=x["duration"]
            slot.size=len(seq)
            slot.members[:slot.size]=seq
            slot.flags=int(x.get("summoned") is True)
            if "OddCurse" in skills and _cap(number) and (number+q.count+1)%2:slot.flags|=2
            needed.update(kinds[j] for j in seq)
            q.count+=1
        if q.count:
            data.board.held=max(1,(data.board.cells+1)//2-q.waves[0].size+1)
    for i in range(1,data.board.count):
        u=data.board.units[i]
        e=state.enemy_guards.get((u.cell,kinds[u.kind]),{})
        _encode_actor(q,u,i,e,g,env,kinds,needed)
    _phases(row,data,kinds,needed)
    if not q.warden and env.get("wardenSummon") in kinds:
        q.warden=kinds.index(env["wardenSummon"])
        needed.add(kinds[q.warden])
    for j,k in enumerate(kinds):
        species=q.species[j]
        if k in RANGED:species.flags|=1
        if k not in needed:continue
        info=g["profiles"].get(k) or profile(row,k)
        hp=info["hp"]
        if not hp or hp.get("None") is None:continue
        vals=("None","ReactiveShield","DoubleStrike","Heavy","Quick","Corrupted")
        for n,v in enumerate(vals):
            species.hp[n]=_cap(hp.get(v),0,255)
            if v in info["traits"]:species.traits|=1<<n
        if info["eligible"]:species.flags|=2
        if info["facing"]=="toward":species.flags|=4
    data.encounter_summary={
        "satoAct":b.act, "minionLayouts":b.minions.bit_count(), "finalLayouts":q.finals.bit_count(),
        "phaseTwoMaxHp":q.phase_hp or None,
        "futureWaves":q.count, "nextWaveSize":g["waveSize"], "oneEnemyCap":q.cap,
        "summonSources":sum(bool(s.mode) for s in q.summons),
        "normalElite":g["normalElite"],"corruptEliteIfNormalFailed":g["corruptElite"],
        "dropPools":bool(q.loot_mode & 2), "coin":g["coinRate"],
        "dropCategories":g["dropCategories"], "itemPools":g["itemPools"],
        "nextSummons":{str(k):v["next"] for k,v in g["summons"].items() if v["known"]},
        "dropIfNextKill":{str(k):{field:v[field] for field in ("fixedCoins","bonusCoins","coin","items","none")}
                         for k,v in g["drops"].items() if v["known"]}}


def encode_encounter(row,state,data,kinds,potions):
    if not row:return
    try:
        _encode(row,state,data,kinds,potions)
    except (ValueError,KeyError,IndexError,TypeError,OverflowError,AttributeError,ZeroDivisionError):
        # Discard incomplete optional data without interrupting play.
        data.duel=Duel()
        data.board.living=Living()
        data.encounter_summary={"unsupported":True}
