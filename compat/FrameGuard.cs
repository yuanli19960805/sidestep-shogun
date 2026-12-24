// SPDX-License-Identifier: MIT
// Optional, standalone BepInEx 5 plugin. No Heroes Expanded DLL or assets are included.
using BepInEx;
using HarmonyLib;
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Reflection;
using System.Reflection.Emit;
using System.Threading;

namespace Sidestep
{
    [BepInPlugin("sidestep.shogun.frameguard", "Sidestep Frame Guard", "1.1.0")]
    public sealed class FrameGuard : BaseUnityPlugin
    {
        private const string SkinPanel = "HeroSkins.SkinSelectorPanel";
        private const string Owner = "sidestep.shogun.frameguard";
        private static int generation;
        private static int cachedAt = -1;
        private static Type cached;
        private static int changes;
        private static int lookups;
        private static int validations;
        private int lastSeen = -1;
        private bool patched, failed;
        private bool shopDone, shopPatched;
        private int shopLastSeen = -1;
        private static readonly string[] UndoTypes = {
            "UndoMod.UndoBarrier", "UndoMod.ShopHistory", "UndoMod.UndoSystem"
        };
        private static readonly Type[] TypeCache = new Type[3];
        private static readonly int[] TypeEpoch = { -1, -1, -1 };
        private static int shopChanges, shopChecks, shopScans;
        private static Type instanceOwner;
        private static PropertyInfo instanceProperty;
        private readonly Stopwatch sw = new Stopwatch();
        private readonly int[] bins = new int[1001];
        private int samples, reports;
        private long previousMs, startedMs;
        private void Awake()
        {
            AppDomain.CurrentDomain.AssemblyLoad += NewAssembly;
            sw.Start();
        }
        private static void NewAssembly(object sender, AssemblyLoadEventArgs e)
        {
            Interlocked.Increment(ref generation);
        }
        private static Type FindByFullName(string fullName)
        {
            foreach (var a in AppDomain.CurrentDomain.GetAssemblies())
            {
                try
                {
                    Type type = a.GetType(fullName, false, false);
                    if (type != null) return type;
                }
                catch (NotSupportedException) { }
                catch (TypeLoadException) { }
                catch (System.IO.FileNotFoundException) { }
            }
            return null;
        }
        // Both a match and a miss are cached only until another assembly loads.
        public static Type OptionalPanel(string fullName)
        {
            if (fullName != SkinPanel) return AccessTools.TypeByName(fullName);
            ++lookups;
            int version = Interlocked.CompareExchange(ref generation, 0, 0);
            if (cachedAt != version)
            {
                cached = FindByFullName(SkinPanel);
                cachedAt = version;
                ++validations;
            }
            return cached;
        }
        public static IEnumerable<CodeInstruction> ReplacePanelQuery(IEnumerable<CodeInstruction> instructions)
        {
            // Only a literal immediately followed by this exact static lookup can match.
            var list = new List<CodeInstruction>(instructions);
            int pos = -1;
            for (int i = 1; i < list.Count; ++i)
            {
                if (list[i-1].opcode != OpCodes.Ldstr || (string)list[i-1].operand != SkinPanel ||
                    list[i].opcode != OpCodes.Call) continue;
                MethodInfo call = list[i].operand as MethodInfo;
                if (call == null || call.DeclaringType == null ||
                    call.DeclaringType.FullName != "HarmonyLib.AccessTools" ||
                    call.Name != "TypeByName" || !call.IsStatic || call.ReturnType != typeof(Type)) continue;
                var args = call.GetParameters();
                if (args.Length != 1 || args[0].ParameterType != typeof(string)) continue;
                if (pos >= 0) return list;
                pos = i;
            }
            if (pos >= 0)
            {
                list[pos].operand = typeof(FrameGuard).GetMethod("OptionalPanel");
                ++changes;
            }
            return list;
        }
        // Cache only reflection metadata, never the bool flags or the current undo object.
        public static Type UndoType(string name)
        {
            int i = Array.IndexOf(UndoTypes, name);
            if (i < 0) return AccessTools.TypeByName(name);
            ++shopChecks;
            int version = Interlocked.CompareExchange(ref generation, 0, 0);
            if (TypeEpoch[i] != version)
            {
                TypeCache[i] = FindByFullName(name);
                TypeEpoch[i] = version;
                ++shopScans;
            }
            return TypeCache[i];
        }
        public static PropertyInfo UndoProperty(Type type, string name)
        {
            if (type == null || name != "Instance" || type.FullName != UndoTypes[2])
                return AccessTools.Property(type, name);
            if (type != instanceOwner)
            {
                // Some Undo releases use a field, for which the original
                // property query yields null. Preserve that exact result.
                instanceProperty = AccessTools.Property(type, name);
                instanceOwner = type;
            }
            return instanceProperty;
        }
        public static IEnumerable<CodeInstruction> ReplaceShopLookups(IEnumerable<CodeInstruction> instructions)
        {
            var code = new List<CodeInstruction>(instructions);
            int mask = 0, property = -1;
            var positions = new List<int>();
            for (int i=1; i<code.Count; ++i)
            {
                if (code[i-1].opcode != OpCodes.Ldstr || code[i].opcode != OpCodes.Call) continue;
                MethodInfo method = code[i].operand as MethodInfo;
                if (method == null || !method.IsStatic || method.DeclaringType == null ||
                    method.DeclaringType.FullName != "HarmonyLib.AccessTools") continue;
                ParameterInfo[] args = method.GetParameters();
                string literal = code[i-1].operand as string;
                int slot = Array.IndexOf(UndoTypes, literal);
                if (slot >= 0 && method.Name == "TypeByName" && method.ReturnType == typeof(Type) &&
                    args.Length == 1 && args[0].ParameterType == typeof(string))
                {
                    mask |= 1 << slot;
                    positions.Add(i);
                }
                if (literal == "Instance" && method.Name == "Property" &&
                    method.ReturnType == typeof(PropertyInfo) && args.Length == 2 &&
                    args[0].ParameterType == typeof(Type) && args[1].ParameterType == typeof(string))
                {
                    if (property >= 0) return code;
                    property = i;
                }
            }
            if (mask != 7 || positions.Count != 3 || property < 0) return code;
            foreach (int i in positions) code[i].operand = typeof(FrameGuard).GetMethod("UndoType");
            code[property].operand = typeof(FrameGuard).GetMethod("UndoProperty");
            ++shopChanges;
            return code;
        }
        private void TryPatchShop()
        {
            if (shopDone) return;
            int version = Interlocked.CompareExchange(ref generation, 0, 0);
            if (shopLastSeen == version) return;
            shopLastSeen = version;
            try
            {
                Type shop = FindByFullName("MechanicalFixes.ShopDrag");
                if (shop == null || shop.Assembly.GetName().Name != "MechanicalFixes") return;
                shopDone = true;
                var getter = shop.GetMethod("get_Restoring", BindingFlags.Static |
                    BindingFlags.Public | BindingFlags.NonPublic, null, Type.EmptyTypes, null);
                if (getter == null || getter.ReturnType != typeof(bool)) return;
                int before = shopChanges;
                new Harmony(Owner).Patch(getter, transpiler:
                    new HarmonyMethod(typeof(FrameGuard).GetMethod("ReplaceShopLookups")));
                if (before == shopChanges) return;
                shopPatched = true;
                startedMs = previousMs = sw.ElapsedMilliseconds;
                Logger.LogInfo("Mechanical Fixes shop metadata cached. Undo state still read live.");
            }
            catch (Exception ex)
            {
                shopDone = true;
                Logger.LogWarning("Optional shop patch skipped (" + ex.GetType().Name + ").");
            }
        }
        private void Update()
        {
            TryPatchShop();
            if (!failed && !patched) TryPatchPanel();
            if (patched || shopPatched) Sample();
        }
        private void TryPatchPanel()
        {
            if (failed) return;
            if (!patched)
            {
                int version = Interlocked.CompareExchange(ref generation, 0, 0);
                if (version == lastSeen) return;
                lastSeen = version;
                try
                {
                    Type runtime = FindByFullName("NewHeroes.MonkRuntime");
                    if (runtime == null || runtime.Assembly.GetName().Name != "HeroesExpanded") return;
                    MethodInfo target = runtime.GetMethod("RegisterQuest", BindingFlags.Static |
                        BindingFlags.Public | BindingFlags.NonPublic, null, Type.EmptyTypes, null);
                    if (target == null || target.ReturnType != typeof(void)) { failed = true; return; }
                    int before = changes;
                    new Harmony(Owner).Patch(target, transpiler:
                        new HarmonyMethod(typeof(FrameGuard).GetMethod("ReplacePanelQuery")));
                    if (changes == before)
                    {
                        failed = true;
                        Logger.LogInfo("No matching optional panel query. No change required.");
                        return;
                    }
                    patched = true;
                    startedMs = previousMs = sw.ElapsedMilliseconds;
                    Logger.LogInfo("Heroes Expanded optional panel lookup cached. Quest behavior unchanged.");
                }
                catch (Exception e)
                {
                    failed = true;
                    Logger.LogWarning("Optional compatibility patch skipped (" + e.GetType().Name + ").");
                }
                return;
            }
        }
        private void Sample()
        {
            // Local aggregate only. Include the first shop even after a long run.
            long now = sw.ElapsedMilliseconds;
            if (reports >= 12 && samples == 0 && shopChecks == lastShopChecks)
            {
                startedMs = previousMs = now;
                return;
            }
            int dt = (int)Math.Min(1000L, Math.Max(0L, now - previousMs));
            previousMs = now;
            ++bins[dt];
            ++samples;
            if (now - startedMs < 10000) return;
            int p95 = 0, n = 0;
            for (; p95 < 1000; ++p95)
            {
                n += bins[p95];
                if (n * 100 >= samples * 95) break;
            }
            Logger.LogInfo(String.Format(System.Globalization.CultureInfo.InvariantCulture,
                "Update average {0:F1}/s, p95 interval {1} ms. Optional checks {2}, scans {3}. Shop checks {4}, scans {5}.",
                samples * 1000.0 / (now - startedMs), p95, lookups, validations, shopChecks, shopScans));
            lastShopChecks = shopChecks;
            ++reports;
            Array.Clear(bins, 0, bins.Length);
            samples = 0;
            startedMs = now;
        }
        private int lastShopChecks;
        private void OnDestroy()
        {
            AppDomain.CurrentDomain.AssemblyLoad -= NewAssembly;
        }
    }
}
