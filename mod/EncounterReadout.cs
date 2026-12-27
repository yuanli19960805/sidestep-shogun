using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Text;
using AgentEnums;
using Parameters;

public partial class StateLoggerPlugin
{
    // Read existing state without advancing any generators.
    private static class EncounterReadout
    {
        private sealed class Actor { internal int Number; }
        private static int counter;
        private static readonly ConditionalWeakTable<Enemy, Actor> Ids = new ConditionalWeakTable<Enemy, Actor>();
        private static readonly FieldInfo KabukaiCard = typeof(KabukaiEnemy).GetField("previousTileCopied", AnyInstance);
        private static readonly FieldInfo Members = typeof(Wave).GetField("enemiesToSpawn", AnyInstance);
        private static readonly FieldInfo WaveSummon = typeof(Wave).GetField("<Summoned>k__BackingField", AnyInstance);
        private static readonly FieldInfo Normal = typeof(AgentsFactory).GetField("<EliteEnemyRandomizer>k__BackingField", AnyInstance);
        private static readonly FieldInfo Corrupt = typeof(AgentsFactory).GetField("<CorruptedEliteEnemyRandomizer>k__BackingField", AnyInstance);
        private static readonly FieldInfo Heal = typeof(PickupFactory).GetField("<RandomHealingPickupGenerator>k__BackingField", AnyInstance);
        private static readonly FieldInfo Potion = typeof(PickupFactory).GetField("<RandomPotionPickupGenerator>k__BackingField", AnyInstance);
        private static readonly FieldInfo Scroll = typeof(PickupFactory).GetField("<RandomScrollPickupGenerator>k__BackingField", AnyInstance);
        private const BindingFlags AnyStatic = BindingFlags.Static | BindingFlags.Public | BindingFlags.NonPublic;
        private static readonly CultureInfo Ci = CultureInfo.InvariantCulture;

        // Weak keys preserve identity off the grid without extending actor lifetimes.
        private static int ActorNumber(Enemy enemy)
        {
            Actor token;
            if (!Ids.TryGetValue(enemy, out token))
            {
                token = new Actor { Number = ++counter };
                Ids.Add(enemy, token);
            }
            return token.Number;
        }

        private static void Number(List<string> items, string key, int number)
        {
            items.Add(Str(key) + ":" + number.ToString(Ci));
        }

        private static void Rate(List<string> items, string key, float number)
        {
            if (number >= 0 && !float.IsInfinity(number))
                items.Add(Str(key) + ":" + number.ToString("R", Ci));
        }

        private static string Pack(List<string> fields)
        {
            return "{" + string.Join(",", fields.ToArray()) + "}";
        }

        private static object Read(object instance, string name)
        {
            if (instance == null) return null;
            FieldInfo field = instance.GetType().GetField(name, AnyInstance);
            return field == null ? null : field.GetValue(instance);
        }

        private static void Interval(Type t, string field, string key, List<string> items)
        {
            FieldInfo f = t.GetField(field, AnyStatic);
            if (f != null && f.FieldType == typeof(int)) Number(items, key, (int)f.GetValue(null));
        }

        private static bool? Unlocked()
        {
            UnlocksManager mgr = UnlocksManager.Instance;
            if (ReferenceEquals(mgr,null) || mgr.unlocksSaveData == null || mgr.unlocksSaveData.unlocked == null)
                return null;
            return mgr.unlocksSaveData.unlocked.Contains(UnlocksID.UnlockID.q_shogun_defeated);
        }

        private static string Label(object value)
        {
            if (value is EnemyEnum) return Str(value.ToString());
            if (value is Enemy) return Str(((Enemy)value).EnemyEnum.ToString());
            return null;
        }

        // Preserve item order and duplicates.
        private static string Names(object value)
        {
            if (value == null) return null;
            string single = Label(value);
            if (single != null) return "[" + single + "]";
            IList source = value as IList;
            if (source == null || source.Count < 1 || source.Count > 64) return null;
            string[] names = new string[source.Count];
            for (int i = 0; i < names.Length; ++i)
            {
                names[i] = Label(source[i]);
                if (names[i] == null) return null;
            }
            return "[" + string.Join(",", names) + "]";
        }

        private static void ArrayField(List<string> parts, string key, string array)
        {
            if (array != null) parts.Add(Str(key) + ":" + array);
        }

        private static void ActList(SatoBoss boss, List<string> parts, string name)
        {
            List<TheatreBossActLayout> layouts = Read(boss, name) as List<TheatreBossActLayout>;
            if (layouts == null) return;
            string[] ids = new string[layouts.Count];
            string[] labels = { "stormingTheWallsAct", "ambushAct", "mirrorClashAct", "greatWaveAct",
                "explosiveSituationAct", "finalAct1", "finalAct2", "finalActCorrupted" };
            for (int i = 0; i < ids.Length; ++i)
            {
                if (layouts[i] == null) return;
                foreach (string label in labels)
                    if (ReferenceEquals(layouts[i], Read(boss, label))) { ids[i] = Str(label); break; }
                if (ids[i] == null) return;
            }
            ArrayField(parts, name, "[" + string.Join(",", ids) + "]");
        }

        private static string NobunagaList(Enemy boss, string name, bool? unlocked)
        {
            if (!unlocked.HasValue) return null;
            var original = Read(boss,name) as List<EnemyEnum>;
            if (original == null || original.Count == 0) return null;
            if (!unlocked.Value) return Names(original);
            var extra = Read(boss,"extraToSummonPostShogunDefeated") as List<EnemyEnum>;
            if (extra == null) return null;
            var combined = new List<EnemyEnum>(original);
            combined.AddRange(extra);
            return Names(combined);
        }

        private static void Summons(Enemy enemy, List<string> parts)
        {
            if (enemy is SatoBoss)
            {
                ActList((SatoBoss)enemy, parts, "minionActs");
                ActList((SatoBoss)enemy, parts, "finalActs");
                return;
            }
            if (enemy is FumikoBoss)
            {
                ArrayField(parts, "enemiesToSummon", Names(EnemyEnum.BlightCharger));
                return;
            }
            if (enemy is DaisukeBoss || enemy is ReiBoss || enemy is WardenEnemy || enemy is GenericBoss)
            {
                ArrayField(parts, "enemiesToSummon", Names(Read(enemy, "enemyToSummon")));
                return;
            }
            if (enemy is BaruBoss)
            {
                ArrayField(parts,"summonChoices",Names(Read(enemy,"enemiesToSummon")));
                return;
            }
            if (enemy is ShogunSummonerEnemy)
            {
                string easy = Names(Read(enemy,"enemiesToSummonEasy"));
                string hard = Names(Read(enemy,"enemiesToSummonHard"));
                ArrayField(parts, "summonEasy", easy);
                ArrayField(parts, "summonHard", hard);
                Interval(typeof(ShogunSummonerEnemy),"nTurnsBetweenAttacksEasy","summonIntervalEasy",parts);
                Interval(typeof(ShogunSummonerEnemy),"nTurnsBetweenAttacksHard","summonIntervalHard",parts);
                var combat = CombatManager.Instance;
                if (!ReferenceEquals(combat,null) && combat.Enemies != null)
                {
                    int count = 0;
                    foreach (Enemy unit in combat.Enemies)
                        if (unit is ShogunSummonerEnemy) ++count;
                    if (count > 0) ArrayField(parts, "summonChoices", count == 2 ? easy : hard);
                }
                return;
            }
            if (!(enemy is SummonerEnemy || enemy is KowaBoss || enemy is IwaoBoss ||
                enemy is HideyoshiBoss || enemy is IeyasuBoss || enemy is NobunagaBoss)) return;
            object index = Read(enemy, "iSummon");
            if (index is int) Number(parts, "iSummon", (int)index);
            if (enemy is NobunagaBoss)
            {
                bool? priorWin = Unlocked();
                string easy = NobunagaList(enemy,"toSummonEasy",priorWin);
                string hard = NobunagaList(enemy,"toSummonHard",priorWin);
                string corrupt = Names(Read(enemy,"toSummonCorrupted"));
                ArrayField(parts,"summonEasy",easy);
                ArrayField(parts,"summonHard",hard);
                ArrayField(parts,"summonCorrupted",corrupt);
                var stats = enemy.AgentStats;
                if (((Boss)enemy).Corrupted) ArrayField(parts,"enemiesToSummon",corrupt);
                else if (stats != null && stats.maxHP > 0)
                    ArrayField(parts,"enemiesToSummon", stats.HP <= stats.maxHP / 2 ? hard : easy);
                return;
            }
            if (enemy is KowaBoss) Interval(typeof(KowaBoss),"nTunrsBetweenSpawning","summonInterval",parts);
            string key = enemy is HideyoshiBoss || enemy is IeyasuBoss ? "toSummon" : "enemiesToSummon";
            ArrayField(parts, "enemiesToSummon", Names(Read(enemy,key)));
        }

        internal static void AppendMemory(Enemy enemy, List<string> parts)
        {
            try
            {
                parts.Add("\"summoned\":" + Bool(enemy.Summoned));
                Number(parts, "actorId", ActorNumber(enemy));
                Summons(enemy, parts);
            }
            catch (Exception) { /* Omit unavailable actor fields. */ }
        }

        internal static int LastKabukaiTile(Enemy enemy, List<Tile> tiles)
        {
            return PhysicalCard(KabukaiCard,enemy,tiles);
        }

        private static int PhysicalCard(FieldInfo source, Enemy enemy, List<Tile> tiles)
        {
            try
            {
                if (source == null || source.FieldType != typeof(Tile)) return -2;
                Tile previous = source.GetValue(enemy) as Tile;
                if (ReferenceEquals(previous, null)) return -1;
                int slot = -2;
                for (int i = 0; i < tiles.Count; ++i)
                    if (ReferenceEquals(previous,tiles[i]))
                    {
                        if (slot >= 0 || i >= 10) return -2;
                        slot = i;
                    }
                return slot;
            }
            catch (Exception) { return -2; }
        }

        private static string WaveJson(Wave wave)
        {
            if (wave == null || Members == null || WaveSummon == null) return null;
            string enemies = Names(Members.GetValue(wave));
            object summoned = WaveSummon.GetValue(wave);
            if (enemies == null || !(summoned is bool)) return null;
            return "{\"enemies\":" + enemies + ",\"duration\":" + wave.Duration.ToString(Ci)
                + ",\"summoned\":" + Bool((bool)summoned) + "}";
        }

        internal static void AppendWaveDetails(StringBuilder sb, WaveRoom room)
        {
            try
            {
                sb.Append(",\"oneEnemyCap\":").Append(GameParams.maxTurnsBeforeNextWaveWhenOneEnemyLeft);
                List<Wave> waves = room.Waves;
                int pos = room.WaveNumber + 1;
                if (waves == null || pos < 0 || pos >= waves.Count) return;
                string next = WaveJson(waves[pos]);
                if (next == null) return;
                sb.Append(",\"next\":").Append(next);
                if (pos + 1 >= waves.Count) return;
                string[] later = new string[waves.Count - pos - 1];
                for (int j = 0; j < later.Length; ++j)
                {
                    later[j] = WaveJson(waves[pos + 1 + j]);
                    if (later[j] == null) return;
                }
                sb.Append(",\"later\":[").Append(string.Join(",",later)).Append("]");
            }
            catch (Exception) { /* Keep only observed waves. */ }
        }

        private static string DropJson(bool lower)
        {
            List<string> data = new List<string>(14);
            MetricsManager metrics = MetricsManager.Instance;
            if (!ReferenceEquals(metrics,null) && metrics.runMetrics != null && metrics.runMetrics.runStats != null)
            {
                RunStats stats = metrics.runMetrics.runStats;
                Number(data,"rooms",stats.numberOfCombatRoomsCleared);
                Number(data,"heal",stats.nHealPickupDrops);
                Number(data,"potion",stats.nPotionsPickupDrops);
                Number(data,"scroll",stats.nScrollsPickupDrops);
            }
            Number(data,"perRoom",GameParams.approximateNumberOfEnemiesPerRoom);
            Number(data,"convertCoins",HealSmallPotion.sellingPrice / 2);
            Rate(data,"variance",GameParams.pickupDropVariance);
            Rate(data,"coinRate",lower ? GameParams.enemyCoinDropProbabilityLow : GameParams.enemyCoinDropProbabilityHigh);
            Rate(data,"healRate",lower ? GameParams.edamameDropRatePerRoomLow : GameParams.edamameDropRatePerRoomHigh);
            Rate(data,"potionRate",lower ? GameParams.potionsDropRatePerRoomLow : GameParams.potionsDropRatePerRoomHigh);
            Rate(data,"scrollRate",lower ? GameParams.scrollsDropRatePerRoomLow : GameParams.scrollsDropRatePerRoomHigh);
            PickupFactory factory = PickupFactory.Instance;
            EnemyDrawSnapshot.Factory(factory, Heal, "healPool", data);
            EnemyDrawSnapshot.Factory(factory, Potion, "potionPool", data);
            EnemyDrawSnapshot.Factory(factory, Scroll, "scrollPool", data);
            return Pack(data);
        }

        private static string SatoMemory(SatoBoss boss)
        {
            List<string> fields = new List<string>();
            AppendMemory(boss,fields);
            Number(fields,"iAct",boss.ActNumber);
            fields.Add("\"firstTurn\":" + Bool(boss.FirstTurn));
            fields.Add("\"corrupted\":" + Bool(boss.Corrupted));
            object attacked = Read(boss,"alreadyAttackedInThisAct");
            if (attacked is bool) fields.Add("\"alreadyAttackedInThisAct\":" + Bool((bool)attacked));
            return Pack(fields);
        }

        // An offstage actor may retain a stale cell.
        private static void OffstageSato(List<string> parts, CombatManager combat, Room room, List<Tile> tiles)
        {
            BossRoom arena = room as BossRoom;
            if (ReferenceEquals(arena,null)) return;
            SatoBoss boss = arena.Boss as SatoBoss;
            if (ReferenceEquals(boss,null) || !boss.IsAlive || combat.Enemies == null) return;
            foreach (Enemy e in combat.Enemies) if (ReferenceEquals(e,boss)) return;
            StringBuilder sb = new StringBuilder();
            AppendAgent(sb, boss, boss.EnemyEnum.ToString(), tiles, true);
            sb.Append(",\"elite\":").Append(Str(boss.EliteType.ToString()));
            sb.Append(",\"inanimate\":").Append(Bool(boss.Inanimate));
            sb.Append(",\"traits\":[").Append(JoinEnums((EnemyTraitsEnum[])typeof(Enemy).GetProperty("EnemyTraits",AnyInstance).GetValue(boss,null))).Append("]");
            sb.Append(",\"pattern\":").Append(PatternIndex(boss));
            sb.Append(",\"tileToPlay\":").Append(Str(TileToPlay(boss)));
            sb.Append(",\"memory\":").Append(SatoMemory(boss));
            sb.Append(",\"lastSatoTile\":").Append(PhysicalCard(SatoCopyField,boss,tiles).ToString(Ci));
            sb.Append("}");
            parts.Add("\"sato\":" + sb.ToString());
        }

        private static void WardenPrefab(List<string> parts, AgentsFactory factory)
        {
            if (ReferenceEquals(factory,null) || factory.EnemiesPrefabs == null) return;
            Enemy prefab;
            if (!factory.EnemiesPrefabs.TryGetValue(EnemyEnum.Warden,out prefab) || !(prefab is WardenEnemy)) return;
            string kind = Label(Read(prefab,"enemyToSummon"));
            if (kind != null) parts.Add("\"wardenSummon\":" + kind);
        }

        internal static void AppendEncounter(StringBuilder sb, CombatManager combat, Hero hero, Room room, List<Tile> tiles, List<Skill> skills)
        {
            try
            {
                if (!(room is CombatRoom) || Globals.InCamp) return;
                bool lower = Ascension.LowerDrops;
                List<string> parts = new List<string>(12);
                parts.Add("\"lowerDrops\":" + Bool(lower));
                parts.Add("\"eliteEnabled\":" + Bool(Ascension.EliteEnemies));
                parts.Add("\"corruptEnabled\":" + Bool(Ascension.CorruptionEverywhere));
                parts.Add("\"higherHp\":" + Bool(Ascension.HigherEnemiesHP));
                Number(parts, "killStreak", combat.KillStreak);
                if (combat.EndOfTurnTasks != null)
                {
                    bool active = false;
                    foreach (var task in combat.EndOfTurnTasks)
                        if (task is CorruptionAttackCombatTask) { active = true; break; }
                    parts.Add("\"corruptionActive\":" + Bool(active));
                }
                bool? prior = Unlocked();
                if (prior.HasValue) parts.Add("\"shogunDefeated\":" + Bool(prior.Value));
                object evasive = Read(hero.SpecialMove, "<IsGoodEvasiveSpecialMove>k__BackingField");
                if (evasive is bool) parts.Add("\"specialEvasive\":" + Bool((bool)evasive));
                try
                {
                    foreach (Skill skill in skills)
                    {
                        if (!(skill is ComboDealSkill)) continue;
                        object value = Read(skill, "nConsumableUsedInTurn");
                        if (value is int && (int)value >= 0) Number(parts, "consumablesThisTurn", (int)value);
                        break;
                    }
                }
                catch (Exception) { /* Optional skill. */ }
                AgentsFactory units = AgentsFactory.Instance;
                try { WardenPrefab(parts,units); }
                catch (Exception) { /* Omit an unknown prefab. */ }
                try { OffstageSato(parts,combat,room,tiles); }
                catch (Exception) { /* Keep the board snapshot. */ }
                EnemyDrawSnapshot.Factory(units,Normal,"normalElite",parts);
                EnemyDrawSnapshot.Factory(units,Corrupt,"corruptElite",parts);
                try { parts.Add("\"drop\":" + DropJson(lower)); }
                catch (Exception) { /* Optional drop data. */ }
                sb.Append(",\"encounter\":").Append(Pack(parts));
            }
            catch (Exception) { /* Preserve the rest of the combat record. */ }
        }
    }
}
