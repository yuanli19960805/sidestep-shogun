// Compile together with mod/RuntimeEnvironment.cs only. No game assemblies required.
using System;
using System.Collections.Generic;

namespace UnityEngine
{
    public static class Time { public static float realtimeSinceStartup; }
}
namespace BepInEx.Bootstrap
{
    public class Plugin { public Plugin Instance { get { return this; } } public bool isActiveAndEnabled = true; }
    public static class Chainloader
    {
        public static Dictionary<string, Plugin> PluginInfos = new Dictionary<string, Plugin>();
    }
}
#if MODDED
namespace UnityModManagerNet
{
    class UnityModManager
    {
        internal static bool started = true;
        internal static List<Entry> modEntries = new List<Entry>();
        internal class Metadata { public string Id; }
        internal class Entry
        {
            internal Metadata Info = new Metadata();
            internal bool Enabled = true;
            internal bool Active { get; set; }
            internal bool ErrorOnLoading { get; set; }
        }
        internal class UI
        {
            internal static UI mInstance;
            internal bool mOpened;
        }
    }
}
#endif
public partial class StateLoggerPlugin
{
    private static StateLoggerPlugin instance = new StateLoggerPlugin();
    public StateLoggerPlugin Logger { get { return this; } }
    public void LogInfo(string value) { Console.WriteLine(value); }
    private static void Expect(string text)
    {
        UnityEngine.Time.realtimeSinceStartup += 3f;
        RuntimeEnvironment.Refresh();
        if (!RuntimeEnvironment.Snapshot.Contains(text)) throw new Exception("Missing " + text);
    }
    public static void Main()
    {
        var plugins = BepInEx.Bootstrap.Chainloader.PluginInfos;
        plugins.Add("sidestep.shogun.frameguard", new BepInEx.Bootstrap.Plugin());
        plugins.Add("local.shogunautoplay.statelogger", new BepInEx.Bootstrap.Plugin());
        Expect("\"vanilla\"");
        plugins.Add("extra", new BepInEx.Bootstrap.Plugin());
        Expect("\"modded\"");
        plugins["extra"].isActiveAndEnabled = false;
        Expect("\"vanilla\"");
        if (RuntimeEnvironment.PanelOpen()) throw new Exception("Unexpected panel");
#if MODDED
        var entry = new UnityModManagerNet.UnityModManager.Entry();
        entry.Info.Id = "ShogunShowdownWeaponsExpanded";
        UnityModManagerNet.UnityModManager.modEntries.Add(entry);
        Expect("\"vanilla\"");
        entry.Active = true;
        Expect("\"weapons\"");
        entry.Info.Id = "UnlistedMod";
        Expect("\"other\":1");
        if (RuntimeEnvironment.Snapshot.Contains(entry.Info.Id)) throw new Exception("Identifier leaked");
        entry.ErrorOnLoading = true;
        Expect("\"unknown\"");
        entry.ErrorOnLoading = false;
        entry.Active = false;
        UnityModManagerNet.UnityModManager.started = false;
        Expect("\"unknown\"");
        UnityModManagerNet.UnityModManager.UI.mInstance = new UnityModManagerNet.UnityModManager.UI();
        UnityModManagerNet.UnityModManager.UI.mInstance.mOpened = true;
        if (!RuntimeEnvironment.PanelOpen()) throw new Exception("Panel not detected");
        UnityModManagerNet.UnityModManager.UI.mInstance.mOpened = false;
        if (RuntimeEnvironment.PanelOpen()) throw new Exception("Panel state cached");
#endif
        Console.WriteLine("PASS");
    }
}
