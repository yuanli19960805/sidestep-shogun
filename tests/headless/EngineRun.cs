// SPDX-License-Identifier: MIT
// Compiled into the private batch-mode plugin only. Never shipped in mod/.
using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using AgentEnums;
using CombatEnums;
using UnityEngine;

public partial class StateLoggerPlugin
{
    private static readonly string LabDir = BepInEx.Paths.GameRootPath;
    private static readonly string LabLog = Path.Combine(LabDir, "engine-run.log");
    private bool labBoot, labRun, labPlayed, labDone, labResume;
    private int labRooms, labCombats, labMoves, labLastSeq = -1;
    private float labStart, labTouched, labBeat;
    private Room labRoom;
    private bool labStopOnTile, labSprint, labDifficultyLogged;
    private HeroEnum labHero = HeroEnum.Wanderer;
    private bool labCheckHero;
    private int labDay;
    private string labPhase = "";

    private void LabNote(string text)
    {
        labTouched = Time.realtimeSinceStartup;
        File.AppendAllText(LabLog, (labTouched - labStart).ToString("F2", System.Globalization.CultureInfo.InvariantCulture)
            + " " + text + System.Environment.NewLine);
    }

    private void LabFinish(string reason)
    {
        if (labDone) return;
        labDone = true;
        string line = reason + " rooms=" + labRooms + " combats=" + labCombats +
            " combatTurns=" + labMoves + " seconds=" +
            (Time.realtimeSinceStartup-labStart).ToString("F2", System.Globalization.CultureInfo.InvariantCulture);
        LabNote(line);
        File.WriteAllText(Path.Combine(LabDir, "outcome.txt"), line);
        SetAutoplay(false, "lab end");
        Application.Quit();
    }

    private void LabGameOver(bool win)
    {
        LabFinish(win ? "WIN" : "LOSS");
    }

    private void LabCount()
    {
        if (!Globals.InCamp && labRoom is CombatRoom) ++labMoves;
    }

    private void LabPrepare()
    {
        File.WriteAllText(Path.Combine(LabDir, "boot.log"), "batch=" + Application.isBatchMode +
            " graphics=" + SystemInfo.graphicsDeviceType + " " + string.Join(" ",System.Environment.GetCommandLineArgs()));
        Application.runInBackground = true;
        gameObject.hideFlags = HideFlags.HideAndDontSave;
        DontDestroyOnLoad(gameObject);
        var hook = new HarmonyLib.Harmony("local.sidestep.engine-test");
        hook.Patch(typeof(MouseTileInteractionRayCaster).GetMethod("Update", AnyInstance),
            prefix:new HarmonyLib.HarmonyMethod(typeof(StateLoggerPlugin).GetMethod("LabSkipOverlay")));
        hook.Patch(typeof(GameInitialization).GetMethod("Start", AnyInstance),
            postfix:new HarmonyLib.HarmonyMethod(typeof(StateLoggerPlugin).GetMethod("LabAfterInit")));
    }

    public static void LabAfterInit()
    {
        File.AppendAllText(Path.Combine(LabDir, "boot.log"), "\nafter init, instance=" + (instance != null));
        if (instance == null) return;
        instance.LabTick();
    }

    private bool labUI;
    public static bool LabSkipOverlay() { return false; }

    private void LabMuteOverlay()
    {
        if (labUI) return;
        foreach (var a in AppDomain.CurrentDomain.GetAssemblies())
        {
            if (a.GetName().Name != "UnityModManager") continue;
            Type ui = a.GetType("UnityModManagerNet.UnityModManager+UI", false);
            if (ui == null) continue;
            var update = ui.GetMethod("Update", AnyInstance);
            if (update == null) continue;
            labUI = true;
            new HarmonyLib.Harmony("local.sidestep.test-overlay").Patch(update,
                prefix:new HarmonyLib.HarmonyMethod(typeof(StateLoggerPlugin).GetMethod("LabSkipOverlay")));
            LabNote("Test overlay input disabled");
            return;
        }
    }

    private void LabTick()
    {
        if (labDone || quitting) return;
        try
        {
            if (!labBoot)
            {
                File.AppendAllText(Path.Combine(LabDir, "boot.log"), "\nfirst tick at " + Time.frameCount + " batch=" + Application.isBatchMode);
                string[] args = System.Environment.GetCommandLineArgs();
                if (!Application.isBatchMode || Array.IndexOf(args, "-sidestep-lab") < 0 ||
                    !File.Exists(Path.Combine(LabDir, "sidestep-lab.flag")) ||
                    !Directory.Exists(Path.Combine(LabDir, "test-profile")))
                {
                    labDone = true;
                    Application.Quit();
                    return;
                }
                labStart = Time.realtimeSinceStartup;
                labBoot = true;
                labResume = Array.IndexOf(args, "-lab-continue") >= 0;
                int heroIndex = Array.IndexOf(args, "-lab-hero");
                labCheckHero = !labResume || heroIndex >= 0;
                if (heroIndex >= 0)
                {
                    if (heroIndex + 1 >= args.Length || !Enum.IsDefined(typeof(HeroEnum), args[heroIndex + 1]))
                    {
                        LabFinish("STOP invalid test hero");
                        return;
                    }
                    labHero = (HeroEnum)Enum.Parse(typeof(HeroEnum), args[heroIndex + 1]);
                }
                int dayIndex = Array.IndexOf(args, "-lab-day");
                labDay = labResume ? 0 : 1;
                if (dayIndex >= 0 && (dayIndex + 1 >= args.Length ||
                    !int.TryParse(args[dayIndex + 1], out labDay) || labDay < 1 ||
                    labDay > Globals.CurrentlyImplementedMaxDay))
                {
                    LabFinish("STOP invalid test day");
                    return;
                }
                labStopOnTile = Array.IndexOf(args, "-lab-check-tile") >= 0;
                labSprint = Array.IndexOf(args, "-lab-sprint") >= 0;
                File.WriteAllText(LabLog, "");
                LabNote("Unity " + Application.unityVersion + " graphics=" + SystemInfo.graphicsDeviceType +
                    " batch=" + Application.isBatchMode + " resume=" + labResume + " sprint=" + labSprint);
                if (SystemInfo.graphicsDeviceType != UnityEngine.Rendering.GraphicsDeviceType.Null)
                {
                    UnityEngine.Rendering.OnDemandRendering.renderFrameInterval = 100000000;
                    LabNote("On-demand rendering disabled for test frames");
                    if (UnityEngine.Rendering.OnDemandRendering.renderFrameInterval != 100000000)
                    {
                        LabFinish("STOP render interval");
                        return;
                    }
                }
                Application.runInBackground = true;
                QualitySettings.vSyncCount = 0;
                Application.targetFrameRate = labSprint ? -1 : 240;
                Time.captureDeltaTime = 1f / 20f;
            }
            LabMuteOverlay();
            if (File.Exists(StopRequest)) { LabFinish("STOP requested"); return; }
            if (!labRun && TitleScreenManager.Instance != null && SaveDataManager.Instance != null)
            {
                labRun = true;
                QualitySettings.vSyncCount = 0;
                if (labResume)
                {
                    if (!SaveDataManager.Instance.runSaveData.hasRunInProgress) { LabFinish("STOP no run"); return; }
                    LabNote("Continue isolated save through F11");
                    runReporter = LabNote;
                    StartFullRun("isolated batch continue");
                }
                else
                {
                    SaveData defaults = SaveDataManager.Instance.saveData;
                    defaults.lastSelectedHero = labHero;
                    defaults.lastSelectedDeckIndex = 0;
                    defaults.lastSelectedDay = labDay;
                    LabNote("New run, " + labHero + ", day " + labDay);
                    TitleScreenManager.Instance.NewRun();
                }
                return;
            }
            if ((labPlayed || (labRun && labResume)) && !autoplay) { LabFinish("STOP automation paused, see state.jsonl"); return; }
            float now = Time.realtimeSinceStartup;
            if (labLastSeq != lastStateSequence)
            {
                labLastSeq = lastStateSequence;
                labTouched = now;
            }
            if (now - labTouched > (solver.Busy ? 150f : 40f))
            {
                LabFinish("STOP no progress in " + labPhase);
                return;
            }
            if (now >= labBeat)
            {
                labBeat = now + 10f;
                File.AppendAllText(LabLog, (now-labStart).ToString("F1") + " status " + labPhase +
                    " seq=" + lastStateSequence + " turn=" + DisplayTurn + " busy=" + solver.Busy +
                    " frames=" + Time.frameCount + " rendered=" + Time.renderedFrameCount + " scale=" + Time.timeScale + System.Environment.NewLine);
            }
            CombatSceneManager scene = CombatSceneManager.Instance;
            if (scene == null || scene.Room == null || Globals.Hero == null || EventsManager.Instance == null) return;
            if (!labPlayed)
            {
                EventsManager.Instance.GameOver.AddListener(LabGameOver);
                EventsManager.Instance.EndOfCombatTurn.AddListener(LabCount);
                runReporter = LabNote;
                if (!fullRun) StartFullRun("isolated batch test");
                labPlayed = true;
            }
            if (labRoom != scene.Room)
            {
                Time.captureDeltaTime = scene.Room is RewardRoom || scene.Room is ShopRoom ? 1f / 60f : 1f / 20f;
                labRoom = scene.Room;
                ++labRooms;
                if (labRoom is CombatRoom) ++labCombats;
                LabNote("Room " + labRooms + " " + scene.progression.CurrentLocation.locationEnum +
                    " " + labRoom.GetType().Name + " hp=" + Globals.Hero.AgentStats.HP + " coins=" + Globals.Coins);
            }
            string phase = labRoom.GetType().Name + "/" + scene.CurrentMode;
            if (phase != labPhase)
            {
                labPhase = phase;
                labTouched = now;
            }
            if (labRoom is CampRoom && Globals.InCamp && Globals.Hero != null && !labResume &&
                ((CampRoom)labRoom).HeroSelection.goButton.Interactable)
            {
                if (Globals.Day != labDay) ((CampRoom)labRoom).HeroSelection.UpdateDay(labDay - Globals.Day);
                if (Globals.Hero.HeroEnum != labHero || Globals.Day != labDay)
                {
                    LabFinish("STOP unexpected camp selection, active hero=" + Globals.Hero.HeroEnum +
                        " day=" + Globals.Day);
                    return;
                }
            }
            // Measure the active game rules after the camp selection,
            // never infer difficulty from the command line or the save.
            if (labRoom is CombatRoom && !Globals.InCamp && !(labRoom is CampRoom))
            {
                if (labCheckHero && Globals.Hero.HeroEnum != labHero)
                {
                    LabFinish("STOP game hero mismatch, active hero=" + Globals.Hero.HeroEnum);
                    return;
                }
                if ((labDay > 0 && Globals.Day != labDay) || (Globals.Day == 7 &&
                    !(Ascension.EliteEnemies && Ascension.LowerDrops && Ascension.CorruptedBosses &&
                      Ascension.HigherEnemiesHP && Ascension.LowerHeroHP && Ascension.CorruptionEverywhere)))
                {
                    LabFinish("STOP game difficulty mismatch, active day=" + Globals.Day);
                    return;
                }
                if (!labDifficultyLogged)
                {
                    LabNote("Active day=" + Globals.Day + " hero=" + Globals.Hero.HeroEnum +
                        " maxHP=" + Globals.Hero.AgentStats.maxHP + " corruption=" + Ascension.CorruptionEverywhere);
                    labDifficultyLogged = true;
                }
            }
            if (labStopOnTile && runDelivered != null && labRoom is CombatRoom &&
                scene.CurrentMode == CombatSceneManager.Mode.combat &&
                TilesManager.Instance.Deck.Contains(runDelivered) && runDelivered.TileContainer is HandTileContainer)
            {
                LabFinish("TILE confirmed in next fight " + runDelivered.Attack.AttackEnum);
                return;
            }
        }
        catch (Exception error)
        {
            LabFinish("STOP " + error.ToString());
        }
    }
}
