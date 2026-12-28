using System;
using System.Collections.Generic;
using System.Globalization;
using System.Reflection;

// A selected tile may have an effect before it enters the queue.
public partial class StateLoggerPlugin
{
    private static class EnemyDrawSnapshot
    {
        private static readonly FieldInfo Effect = typeof(Enemy).GetField("attackEffectForTileToPlay", AnyInstance);
        private static readonly Dictionary<Type, Pool[]> Plans = new Dictionary<Type, Pool[]>();

        private sealed class Pool
        {
            internal FieldInfo Field, Choices, Weights, Picks, Repeat, Base, Factor;
            internal Pool(FieldInfo descriptor)
            {
                Field = descriptor;
                Type ft = descriptor.FieldType;
                Choices = ft.GetField("_choices", AnyInstance);
                Weights = ft.GetField("_currentProbabilities", AnyInstance);
                Picks = ft.GetField("_previousPicks", AnyInstance);
                Repeat = ft.GetField("_allowSameConsecutiveResults", AnyInstance);
                Base = ft.GetField("_baseProbabilities", AnyInstance);
                Factor = ft.GetField("_notPickedIncreaseFactor", AnyInstance);
            }
            private string Extra(object source, int count)
            {
                if (Base == null || Factor == null) return "";
                float[] bases = Base.GetValue(source) as float[];
                object multiplier = Factor.GetValue(source);
                if (bases == null || bases.Length != count || !(multiplier is float)) return "";
                float factor = (float)multiplier;
                if (!(factor > 0) || float.IsInfinity(factor)) return "";
                string[] numbers = new string[count];
                for (int i = 0; i < count; ++i)
                {
                    float x = bases[i];
                    if (!(x >= 0) || float.IsInfinity(x)) return "";
                    numbers[i] = x.ToString("R", CultureInfo.InvariantCulture);
                }
                return ",\"base\":[" + string.Join(",",numbers) + "],\"factor\":" +
                    factor.ToString("R", CultureInfo.InvariantCulture);
            }
            internal string Serialize(object owner, string key)
            {
                object source = Field.GetValue(owner);
                if (source == null) return null;
                Array values = Choices.GetValue(source) as Array;
                float[] weights = Weights.GetValue(source) as float[];
                int[] picks = Picks.GetValue(source) as int[];
                object repeat = Repeat.GetValue(source);
                if (values == null || weights == null || picks == null || !(repeat is bool)
                    || values.Length == 0 || values.Length > 64 || values.Length != weights.Length
                    || picks.Length > 1 || (picks.Length == 1 && (picks[0] < 0 || picks[0] >= values.Length)))
                    return null;
                string[] names = new string[values.Length], numbers = new string[values.Length];
                bool positive = false;
                for (int i = 0; i < values.Length; ++i)
                {
                    float w = weights[i];
                    if (w < 0 || float.IsInfinity(w) || float.IsNaN(w)) return null;
                    positive |= w > 0;
                    names[i] = Str(values.GetValue(i).ToString());
                    numbers[i] = w.ToString("R", CultureInfo.InvariantCulture);
                }
                if (!positive) return null;
                return Str(key) + ":{\"choices\":[" + string.Join(",",names)
                    + "],\"weights\":[" + string.Join(",",numbers)
                    + "],\"previous\":" + (picks.Length == 0 ? "-1" : picks[0].ToString(CultureInfo.InvariantCulture))
                    + ",\"allowRepeat\":" + ((bool)repeat ? "true" : "false") + Extra(source, values.Length) + "}";
            }
        }

        private static Pool[] FindPools(Type type)
        {
            Pool[] result;
            if (Plans.TryGetValue(type, out result)) return result;
            List<Pool> pools = new List<Pool>();
            // Include private fields declared on base classes.
            for (Type t = type; t != null && t != typeof(Enemy); t = t.BaseType)
            {
                foreach (FieldInfo field in t.GetFields(AnyInstance | BindingFlags.DeclaredOnly))
                {
                    Type ft = field.FieldType;
                    if (!ft.IsGenericType || ft.GetGenericTypeDefinition() != typeof(Utils.PseudoRandomWithMemory<>)
                        || !ft.GetGenericArguments()[0].IsEnum) continue;
                    Pool p = new Pool(field);
                    if (p.Choices != null && p.Weights != null && p.Picks != null && p.Repeat != null)
                        pools.Add(p);
                }
            }
            result = pools.ToArray();
            Plans[type] = result;
            return result;
        }

        private static readonly Dictionary<FieldInfo, Pool> FactoryPools = new Dictionary<FieldInfo, Pool>();
        internal static void Factory(object owner, FieldInfo field, string key, List<string> parts)
        {
            if (owner == null || field == null) return;
            try
            {
                Pool pool;
                if (!FactoryPools.TryGetValue(field, out pool)) FactoryPools[field] = pool = new Pool(field);
                if (pool.Choices == null || pool.Weights == null || pool.Picks == null || pool.Repeat == null) return;
                string entry = pool.Serialize(owner, key);
                if (entry != null) parts.Add(entry);
            }
            catch (Exception) { /* Omit unavailable pool data. */ }
        }

        // Read optional fields on the Unity thread.
        internal static void Append(Enemy enemy, List<string> parts)
        {
            if (enemy.Action == CombatEnums.ActionEnum.PlayTile)
            {
                object effect = null;
                try { if (Effect != null) effect = Effect.GetValue(enemy); }
                catch (Exception) { /* Keep the draw pools even if the effect was unavailable. */ }
                if (effect is Enum) parts.Add("\"tileEffectToPlay\":" + Str(effect.ToString()));
                else parts.Add("\"tileEffectUnavailable\":true");
            }
            try
            {
                Pool[] pools = FindPools(enemy.GetType());
                if (pools.Length == 0) return;
                List<string> items = new List<string>(pools.Length);
                foreach (Pool pool in pools)
                {
                    string entry = pool.Serialize(enemy, pool.Field.Name);
                    if (entry != null) items.Add(entry);
                }
                if (items.Count > 0) parts.Add("\"drawPools\":{" + string.Join(",",items.ToArray()) + "}");
            }
            catch (Exception) { /* Keep the other observed fields. */ }
        }
    }
}
