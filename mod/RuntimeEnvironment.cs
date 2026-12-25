// SPDX-License-Identifier: MIT
// UMM is optional. No references to private player data or mod-specific DLLs.
using System;
using System.Collections;
using System.Reflection;
using System.Text;
using System.Threading;
using BepInEx.Bootstrap;
using UnityEngine;

public partial class StateLoggerPlugin
{
    private static class RuntimeEnvironment
    {
        private const BindingFlags Flags = BindingFlags.NonPublic | BindingFlags.Public |
                                           BindingFlags.Static | BindingFlags.Instance;
        private static Type manager;
        private static FieldInfo uiInstance, uiOpen;
        private static int epoch, observed = -1;
        private static float nextScan;
        private static bool panelWasOpen;
        private static readonly string[] Known = {
            "EnemyBossRandomizerElite", "ShogunShowdownHeroesExpanded",
            "ShogunShowdownWeaponsExpanded", "ShogunShowdownMechanicalFixes",
            "ShogunShowdownUndoRedo", "ShogunShowdownNaruto"
        };
        private static readonly string[] Features = {
            "elite", "heroes", "weapons", "mechanics", "undo", "naruto"
        };
        internal static string Snapshot = "{\"profile\":\"unknown\"}";
        internal static Assembly WeaponsAssembly;

        private static Assembly ActiveAssembly(object mod)
        {
            try
            {
                Assembly dll = Read(mod, "Assembly") as Assembly ?? Read(mod, "assembly") as Assembly;
                if (dll != null) return dll;
                // Some UMM versions only expose the module through these hooks.
                Delegate hook = Read(mod, "OnUnload") as Delegate ?? Read(mod, "OnUpdate") as Delegate
                    ?? Read(mod, "OnToggle") as Delegate;
                return hook == null ? null : hook.Method.Module.Assembly;
            }
            catch { return null; }
        }

        static RuntimeEnvironment()
        {
            AppDomain.CurrentDomain.AssemblyLoad += delegate { Interlocked.Increment(ref epoch); };
        }

        private static object Read(object obj, string name)
        {
            if (obj == null) return null;
            Type t = obj.GetType();
            FieldInfo field = t.GetField(name, Flags);
            if (field != null) return field.GetValue(obj);
            PropertyInfo prop = t.GetProperty(name, Flags);
            return prop == null ? null : prop.GetValue(obj, null);
        }

        private static void FindManager()
        {
            if (manager != null) return;
            foreach (Assembly candidate in AppDomain.CurrentDomain.GetAssemblies())
            {
                Type type = candidate.GetType("UnityModManagerNet.UnityModManager", false);
                if (type == null) continue;
                Type ui = type.GetNestedType("UI", Flags);
                if (ui != null)
                {
                    uiInstance = ui.GetField("mInstance", Flags);
                    uiOpen = ui.GetField("mOpened", Flags);
                }
                manager = type;
                break;
            }
        }

        internal static bool PanelOpen()
        {
            if (uiInstance == null || uiOpen == null) return false;
            try
            {
                object window = uiInstance.GetValue(null);
                return window != null && (bool)uiOpen.GetValue(window);
            }
            catch { return false; }
        }

        private static string Detect()
        {
            bool uncertain = false;
            Assembly weapons = null;
            int knownMask = 0, unknown = 0, enabled = 0;
            foreach (var plugin in Chainloader.PluginInfos)
            {
                if (plugin.Key == "local.shogunautoplay.statelogger" ||
                    plugin.Key == "sidestep.shogun.frameguard" ||
                    plugin.Key == "local.shogunshowdown.warriorgamble.zhhant") continue;
                if (plugin.Value.Instance == null) continue;
                if (!plugin.Value.Instance.isActiveAndEnabled) continue;
                unknown++;
                enabled++;
            }
            if (manager != null)
            {
                FieldInfo entries = manager.GetField("modEntries", Flags);
                FieldInfo started = manager.GetField("started", Flags);
                IEnumerable mods = entries == null ? null : entries.GetValue(null) as IEnumerable;
                if (started == null || !object.Equals(started.GetValue(null), true) || mods == null)
                    uncertain = true;
                if (mods != null)
                {
                    foreach (object mod in mods)
                    {
                        object active = Read(mod, "Active");
                        if (!(active is bool)) { uncertain = true; continue; }
                        if (object.Equals(Read(mod, "ErrorOnLoading"), true)) { uncertain = true; continue; }
                        if (!(bool)active) continue;
                        string id = Read(Read(mod, "Info"), "Id") as string;
                        if (id == "ShogunShowdownWeaponsExpanded") weapons = ActiveAssembly(mod);
                        int match = Array.IndexOf(Known, id);
                        if (match < 0) unknown++;
                        else knownMask |= 1 << match;
                        enabled++;
                    }
                }
            }

            WeaponsAssembly = weapons;
            string profile = enabled != 0 ? "modded" : uncertain ? "unknown" : "vanilla";
            StringBuilder json = new StringBuilder("{\"profile\":\"").Append(profile)
                .Append("\",\"active\":").Append(enabled).Append(",\"other\":").Append(unknown)
                .Append(",\"incomplete\":").Append(uncertain ? "true" : "false")
                .Append(",\"features\":[");
            bool more = false;
            for (int i=0; i<Known.Length; ++i)
            {
                if ((knownMask & (1 << i)) == 0) continue;
                if (more) json.Append(',');
                json.Append('"').Append(Features[i]).Append('"');
                more = true;
            }
            return json.Append("]}").ToString();
        }

        internal static void Refresh()
        {
            float now = Time.realtimeSinceStartup;
            int current = Interlocked.CompareExchange(ref epoch, 0, 0);
            string value;
            try
            {
                if (observed != current) FindManager();
                bool open = PanelOpen();
                bool closed = panelWasOpen && !open;
                panelWasOpen = open;
                if (!closed && now < nextScan && observed == current) return;
                value = Detect();
            }
            catch { WeaponsAssembly = null; value = "{\"profile\":\"unknown\",\"incomplete\":true}"; }
            nextScan = now + 2f;
            observed = current;
            if (value == Snapshot) return;
            Snapshot = value;
            if (instance != null) instance.Logger.LogInfo("Sidestep runtime " + value);
        }
    }
}
