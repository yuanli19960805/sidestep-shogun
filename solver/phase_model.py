"""Validate phase data before passing it to the CUDA simulator."""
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

def _alive(e):
    return e.get('alive',True) is True and e.get('hp',1)>0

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


def phase_two_hp(row):
    """Only HP is sent to the device. Placement uses the board at transition time."""
    hero = row.get('hero')
    bosses = [e for e in row['enemies'] if e.get('kind') == 'ShogunPhase1Boss']
    if not hero or not _alive(hero) or len(bosses) != 1 or bosses[0].get('facing') not in (L, R):
        return
    cells, boss = row.get('cells'), bosses[0]
    occupied = [hero.get('cell'), boss.get('cell')]
    occupied.extend(e.get('cell') for e in row['enemies'] if e is not boss and
                    _alive(e) and e.get('kind', '').endswith('Boss'))
    if type(cells) is not int or any(type(x) is not int or not 0 <= x < cells for x in occupied):
        return
    high = (row.get('encounter') or {}).get('higherHp')
    if type(high) is bool:
        return 50 if high else 40
    day = (row.get('progression') or {}).get('day')
    if type(day) is int and day >= 1:
        return 50 if day >= 5 else 40
    if boss.get('maxHp') in (40, 50):
        return boss['maxHp']
