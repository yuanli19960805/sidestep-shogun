// SPDX-License-Identifier: MIT
// Navigation shared by F11 and the isolated engine test. The combat path
// remains the F9 worker with the same cancellation and legality checks.
using System;
using System.Collections.Generic;
using CombatEnums;
using UnityEngine;

public partial class StateLoggerPlugin
{
    private bool fullRun, runFromTitle, runTitleSubmitted, runEntered, runRewardHooks;
    private EventsManager runEvents;
    private Room runRoom;
    private float runNext, runToast;
    private CombatSceneManager.Mode runMode;
    private int runBuys, runLastCell = -1;
    private bool runConfirm;
    private Tile runSelected;
    private TileUpgrade runOffer;
    private Action<string> runReporter = null;
    private string runStatus;
    private readonly HashSet<int> runShopped = new HashSet<int>();

    private void OnGUI()
    {
        if (Application.isBatchMode || (!fullRun && Time.unscaledTime >= runToast)) return;
        string label = !fullRun ? "F11  |  OFF" : (Time.timeScale == 0f || RuntimeEnvironment.PanelOpen())
            ? "F11  |  PAUSED" : runStatus;
        GUI.Box(new Rect((Screen.width - 158f) * 0.5f, 5f, 158f, 23f), label);
    }

    private void RunNote(string text)
    {
        if (runReporter != null) runReporter(text);
        else Logger.LogInfo("F11 " + text);
    }

    private void StartFullRun(string source)
    {
        if (fullRun || quitting) return;
        if (autoplay) SetAutoplay(false, "switch to full run");
        runFromTitle = TitleScreenManager.Instance != null && CombatSceneManager.Instance == null;
        runTitleSubmitted = runEntered = false;
        runRoom = null;
        runLastCell = -1;
        runStatus = "F11  |  FULL RUN";
        SetAutoplay(true, source);
        fullRun = true;
        RunNote("One run enabled. F11 or F9 stops.");
    }

    private void EndFullRun()
    {
        fullRun = false;
        runToast = Time.unscaledTime + 1.5f;
        if (runEvents != null) runEvents.GameOver.RemoveListener(RunGameOver);
        runEvents = null;
        runRoom = null;
        runConfirm = false;
        runSelected = runUpgradeTarget = null;
        runOffer = null;
        runCoinCheck = -1;
        // No new selection after stopping. A native animation already
        // submitted by the game can still finish on its own.
        runPendingName = null;
        runPendingTile = null;
        runPicked = false;
    }

    private void RunGameOver(bool won)
    {
        if (fullRun) SetAutoplay(false, won ? "victory" : "defeat");
    }

    private bool TickFullRun()
    {
        if (Time.timeScale == 0f || !autoplay) return false;
        CombatSceneManager scene = CombatSceneManager.Instance;
        if (scene == null)
        {
            if (runEntered || !runFromTitle) return PauseAutomation("left run");
            TitleScreenManager title = TitleScreenManager.Instance;
            if (runTitleSubmitted || title == null || SaveDataManager.Instance == null ||
                !Globals.GameInitialized || SaveDataManager.Instance.runSaveData == null) return false;
            // Never discard an existing run, start over after a return to the
            // title, or submit through a settings page or loading transition.
            GameObject logo = (GameObject)typeof(TitleScreenManager).GetField("title", AnyInstance).GetValue(title);
            if (logo == null || !logo.activeInHierarchy || InputManager.Instance == null ||
                !InputManager.Instance.gameObject.activeInHierarchy) return PauseAutomation("title menu unavailable");
            bool resume = SaveDataManager.Instance.runSaveData.hasRunInProgress;
            if (!resume && Globals.ForcePlayTutorial) return PauseAutomation("tutorial");
            if (!MaySubmit()) return false;
            runTitleSubmitted = true;
            if (resume) title.ContinueRun();
            else title.NewRun();
            return false;
        }
        if (Globals.Tutorial || !scene.HeroIsAlive) return PauseAutomation("outside normal run");
        runEntered = true;
        if (scene.Room == null || Globals.Hero == null || EventsManager.Instance == null) return false;
        if (runEvents != EventsManager.Instance)
        {
            if (runEvents != null) runEvents.GameOver.RemoveListener(RunGameOver);
            runEvents = EventsManager.Instance;
            runEvents.GameOver.AddListener(RunGameOver);
        }
        bool changing = runRoom != scene.Room;
        bool combat = scene.CurrentMode == CombatSceneManager.Mode.combat &&
            scene.Room is CombatRoom && !Globals.InCamp;
        // No inventory scan, reflection or menu work on the combat hot path.
        if (!changing && combat && runMode == scene.CurrentMode) return true;
        if (runPicked && runPendingName != null && runNewTile != null && Time.time >= runDeliveryTime)
        {
            RunCheckReward(runNewTile);
            runPicked = false;
        }
        RunCheckEffects(changing);
        if (!fullRun) return false;
        if (changing)
        {
            runRoom = scene.Room;
            runBuys = 0;
            runShopped.Clear();
            runConfirm = false;
            runSelected = null;
            runOffer = null;
            runRewardReady = 0f;
        }
        if (changing || runMode != scene.CurrentMode)
        {
            runMode = scene.CurrentMode;
            runNext = Time.time + (runRoom is ShopRoom ? 2.6f : 0.45f);
            runStatus = "F11  |  " + (runMode == CombatSceneManager.Mode.mapSelection ? "MAP" :
                runMode == CombatSceneManager.Mode.transition ? "TRAVEL" : runRoom is ShopRoom ? "SHOP" :
                runRoom is CampRoom ? "CAMP" : combat ? "COMBAT" : "REWARD");
        }
        if (combat) return true;
        if (runMode == CombatSceneManager.Mode.transition || Time.time < runNext || solver.Busy ||
            TilesManager.Instance == null || TilesManager.Instance.DraggingTile || Globals.FullInfoMode) return false;
        if (runMode == CombatSceneManager.Mode.mapSelection) { RunMap(); return false; }
        if (MapManager.Instance != null && (MapManager.Instance.mapScreen.IsOpen ||
            MapManager.Instance.mapScreen.IsInTransition)) return false;
        if (runRoom is CampRoom && Globals.InCamp) { RunCamp((CampRoom)runRoom); return false; }
        if (runMode != CombatSceneManager.Mode.reward) return false;
        // Never confirm or skip over a tile placed manually or a changed offer.
        var slot = TilesManager.Instance.EventTargetContainer;
        if (runConfirm && (slot == null || slot.Tile != runSelected))
        {
            runConfirm = false;
            runSelected = null;
            runOffer = null;
        }
        if (!runConfirm && slot != null && slot.HasTile)
        {
            runStatus = "F11  |  WAIT FOR TILE";
            return false;
        }
        runStatus = runRoom is ShopRoom ? "F11  |  SHOP" : "F11  |  REWARD";
        if (runRoom is RewardRoom) RunReward((RewardRoom)runRoom);
        else if (runRoom is ShopRoom) RunShop((ShopRoom)runRoom);
        return false;
    }

    private NewTilePedestal runChoice;
    private NewTileReward runNewTile;
    private bool runPicked;
    private Tile runPendingTile, runDelivered;
    private string runPendingName;
    private Tile runUpgradeTarget;
    private string runUpgradeBefore;
    private int runCoinCheck = -1;
    private float runRewardReady, runDeliveryTime;
    private static string RunTileSignature(Tile t)
    {
        return t.Attack.TechNameAndStats + "/" + t.Attack.AttackEffect + "/" + t.Attack.TileEffect +
            "/" + t.Attack.Level + "/" + t.Attack.MaxLevel;
    }

    private void RunCheckEffects(bool changing)
    {
        if (runPendingName != null)
        {
            if (runPendingTile != null && TilesManager.Instance.Deck.Contains(runPendingTile))
            {
                RunNote("Received " + runPendingName);
                runDelivered = runPendingTile;
                runPendingName = null;
                runPendingTile = null;
            }
            else if (changing)
            {
                PauseAutomation("tile transfer incomplete " + runPendingName);
                runPendingName = null;
            }
        }
        string signature = runUpgradeTarget == null ? null : RunTileSignature(runUpgradeTarget);
        if (signature != null && signature != runUpgradeBefore)
        {
            RunNote("Upgrade confirmed " + signature);
            runUpgradeTarget = null;
        }
        if (runCoinCheck >= 0 && Globals.Coins < runCoinCheck)
        {
            RunNote("Payment confirmed " + (runCoinCheck - Globals.Coins));
            runCoinCheck = -1;
        }
        if (changing)
        {
            if (runCoinCheck >= 0 || runUpgradeTarget != null) RunNote("Unconfirmed shop or upgrade action");
            runCoinCheck = -1;
            runUpgradeTarget = null;
        }
    }

    // Only an accepted F11 choice may use the delivery fallback. Leave
    // manual rewards and every other pedestal completely untouched.
    private void EnsureRewardHooks()
    {
        if (runRewardHooks) return;
        var hook = new HarmonyLib.Harmony("local.sidestep.full-run-rewards");
        hook.Patch(typeof(NewTileReward).GetMethod("UpgradePicked", AnyInstance),
            postfix:new HarmonyLib.HarmonyMethod(typeof(StateLoggerPlugin).GetMethod("RunPicked")));
        hook.Patch(typeof(NewTileReward).GetMethod("EndEvent", AnyInstance),
            prefix:new HarmonyLib.HarmonyMethod(typeof(StateLoggerPlugin).GetMethod("RunCheckReward")));
        hook.Patch(typeof(NewTilePedestal).GetMethod("SendTileToHand", AnyInstance),
            prefix:new HarmonyLib.HarmonyMethod(typeof(StateLoggerPlugin).GetMethod("RunDeliverOnce")));
        hook.Patch(typeof(NewTilePedestal).GetMethod("DestroyTile", AnyInstance),
            prefix:new HarmonyLib.HarmonyMethod(typeof(StateLoggerPlugin).GetMethod("RunDiscardUnclaimed")));
        runRewardHooks = true;
    }

    // With no camera draw the pedestal animation may not send its event.
    // Allow only the selection actually accepted by UpgradePicked. Let the
    // game finish the transfer once, at the latest before it closes the offer.
    public static void RunPicked(NewTileReward __instance, NewTilePedestal picked)
    {
        if (instance != null && instance.fullRun && instance.runNewTile == __instance && instance.runChoice == picked &&
            picked.Tile == instance.runPendingTile && __instance.InProgress)
        {
            instance.runPicked = true;
            instance.runDeliveryTime = Time.time + 0.45f;
            instance.RunNote("Accepted " + instance.runPendingName);
        }
    }

    private static bool TrackedReward(NewTilePedestal pedestal)
    {
        return instance != null && pedestal != null && pedestal == instance.runChoice && pedestal.Tile != null &&
            (pedestal.Tile == instance.runDelivered || pedestal.Tile == instance.runPendingTile);
    }

    public static bool RunDeliverOnce(NewTilePedestal __instance)
    {
        return !TrackedReward(__instance) ||
            (__instance.HasTile && !TilesManager.Instance.Deck.Contains(__instance.Tile));
    }

    // The animation can send a late discard on the selected pedestal.
    // Its transform has already moved to the hand and no longer belongs to
    // that pedestal. Let the engine clean up every actual unclaimed tile.
    public static bool RunDiscardUnclaimed(NewTilePedestal __instance)
    {
        return !TrackedReward(__instance) || __instance.HasTile || TilesManager.Instance == null ||
            !TilesManager.Instance.Deck.Contains(__instance.Tile);
    }

    public static void RunCheckReward(NewTileReward __instance)
    {
        if (instance == null || !instance.fullRun || instance.runNewTile != __instance || !instance.runPicked ||
            __instance.Exausted || !__instance.InProgress) return;
        NewTilePedestal picked = instance.runChoice;
        if (picked == null || !picked.HasTile || picked.Tile == null || picked.Tile != instance.runPendingTile ||
            TilesManager.Instance.Deck.Contains(picked.Tile)) return;
        instance.RunNote("Complete pending tile animation " + picked.Tile.Attack.AttackEnum);
        picked.SendTileToHand();
    }

    private void RunCamp(CampRoom camp)
    {
        CombatManager combat = ReadyCombat();
        if (combat == null) return;
        HeroSelection select = camp.HeroSelection;
        if (select.goButton.Interactable)
        {
            if (!Globals.Hero.Unlocked || !MaySubmit()) return;
            RunNote("Camp select " + Globals.Hero.HeroEnum + " day=" + Globals.Day +
                " deck=" + Globals.Hero.DeckIndex);
            select.GoToNextRoom();
            runNext = Time.time + 2f;
            return;
        }
        int index = Globals.Hero.Cell.IndexInGrid;
        if (runLastCell == index || !MaySubmit()) return;
        runLastCell = index;
        RunNote("Camp walk right from " + index);
        combat.PlayerInputsCombatAction(ActionEnum.MoveRight, false);
        runNext = Time.time + 0.75f;
    }

    private void RunMap()
    {
        MapManager m = MapManager.Instance;
        if (m == null || !m.Interactable || !m.mapScreen.IsOpen || m.mapScreen.IsInTransition ||
            !m.map.LocationSelectionMode || m.map.MovingInProgress || !m.map.CurrentMapLocation.Cleared) return;
        MapLocation best = null;
        int highest = -1;
        foreach (MapLocation item in m.map.MapLocations)
        {
            if (item == null || !item.Reachable || !item.Uncovered || item.Cleared) continue;
            string name = item.location.locationEnum.ToString();
            int score = item.location is ShopLocation ? (Globals.Coins >= 10 ? 30 : 5) : 10;
            if (name.Contains("Upgrade")) score += 19;
            if (name.Contains("Tile")) score += TilesManager.Instance.Deck.Count < 4 ? 17 : 0;
            if (score > highest) { highest = score; best = item; }
        }
        if (best == null || !MaySubmit()) return;
        RunNote("Travel " + best.location.locationEnum);
        best.Submit();
        runNext = Time.time + 1f;
    }

    private static int RunWeapon(Tile t)
    {
        switch (t.Attack.AttackEnum.ToString())
        {
            case "Arrow": return 100;
            case "Katana": return 95;
            case "Bo": case "DragonPunch": case "Swirl": return 90;
            case "SmokeBomb": case "Kunai": case "Shuriken": return 85;
            default: return 60;
        }
    }

    private bool RunUpgrade(TileUpgradeReward r, bool shop)
    {
        TilesManager tiles = TilesManager.Instance;
        if (r == null) return false;
        if (runConfirm && (!r.InProgress || r.TileUpgrade != runOffer))
        {
            PauseAutomation("upgrade changed");
            return true;
        }
        if (r.UpgradeAnimationInProgress) return true;
        if (!r.InProgress || r.TileUpgrade == null || tiles.EventTargetContainer == null) return false;
        string tag = r.TileUpgrade.TechName;
        if (tag == "Sacrifice" || tag == "WarriorGamble" || tag == "Attack_p2_Cooldown_p3") return false;
        if (runConfirm)
        {
            Tile current = tiles.EventTargetContainer.Tile;
            if (current == null || current != runSelected || !r.TileUpgrade.CanUpgradeTile(current))
            {
                PauseAutomation("upgrade target changed");
                return true;
            }
            MyButton confirm = (MyButton)typeof(TileUpgradeReward).GetField("button", AnyInstance).GetValue(r);
            if (!confirm.Interactable || !MaySubmit()) return true;
            runConfirm = false;
            RunNote((shop ? "Paid " : "Reward ") + tag + " " + current.Attack.AttackEnum);
            runUpgradeTarget = current;
            runUpgradeBefore = RunTileSignature(current);
            if (shop) runCoinCheck = Globals.Coins;
            confirm.Submit();
            if (shop) ++runBuys;
            runNext = Time.time + 2f;
            return true;
        }
        if (!tiles.CanInteractWithTiles) return true;
        Tile best = null;
        int highest = -1;
        foreach (Tile t in tiles.Deck)
        {
            if (t == null || !t.TileIsEnabled || !(t.TileContainer is HandTileContainer) ||
                !r.TileUpgrade.CanUpgradeTile(t)) continue;
            int score = RunWeapon(t);
            if (tag.StartsWith("Cooldown")) score += 9 * t.Attack.Cooldown;
            if (score > highest) { best = t; highest = score; }
        }
        if (best == null) return false;
        if (!MaySubmit()) return true;
        runSelected = best;
        runOffer = r.TileUpgrade;
        best.TileContainer.Submit();
        runConfirm = tiles.EventTargetContainer != null && tiles.EventTargetContainer.Tile == best;
        runNext = Time.time + 0.45f;
        return true;
    }

    private void RunReward(RewardRoom room)
    {
        Reward r = room.Reward;
        if (r == null || !r.InProgress || r.Exausted || (room.Busy && !runConfirm)) return;
        if (r is TileUpgradeReward && RunUpgrade((TileUpgradeReward)r, false)) return;
        NewTileReward offer = r as NewTileReward;
        if (offer != null)
        {
            NewTilePedestal best = null;
            int highest = -1;
            if (offer.NewTilePedestals == null) return;
            foreach (NewTilePedestal option in offer.NewTilePedestals)
            {
                if (option == null || option.Busy || !option.HasTile || option.Tile == null) return;
                int score = RunWeapon(option.Tile);
                if (score > highest) { best = option; highest = score; }
            }
            if (best != null && TilesManager.Instance.Deck.Count < 6)
            {
                if (runRewardReady == 0) { runRewardReady = Time.time + 0.6f; return; }
                if (Time.time < runRewardReady || runPendingName != null) return;
                MyButton button = (MyButton)typeof(NewTilePedestal).GetField("button", AnyInstance).GetValue(best);
                if (!button.Interactable) return;
                EnsureRewardHooks();
                if (!MaySubmit()) return;
                runPicked = false;
                runChoice = best;
                runNewTile = offer;
                runPendingTile = best.Tile;
                runPendingName = best.Tile.Attack.AttackEnum.ToString();
                RunNote("Choose " + runPendingName);
                best.Select();
                button.Submit();
                runNext = Time.time + 2f;
                return;
            }
        }
        if (!room.skipButton.Interactable || !MaySubmit()) return;
        RunNote("Skip " + r.GetType().Name);
        room.SkipButtonPressed();
        runNext = Time.time + 2f;
    }

    private void RunShop(ShopRoom room)
    {
        if (runConfirm) { RunUpgrade(room.TileUpgradeReward, true); return; }
        if (room.TileUpgradeReward.UpgradeAnimationInProgress) return;
        if (runBuys < 4)
        {
            ShopItemUI best = null;
            int high = 0;
            foreach (ShopItemUI item in room.Shop.GetComponentsInChildren<ShopItemUI>())
            {
                if (!item.Interactable || !item.InfoBoxEnabled || item.price == null || !item.price.CanAfford ||
                    item.price.Value <= 0 || runShopped.Contains(item.GetInstanceID())) continue;
                var data = item.shopItemData;
                int rank = 0;
                if (data is SkillShopItemData) rank = 50;
                if (data is ConsumableShopItem && PotionsManager.Instance.NPotions < PotionsManager.Instance.NPotionsSlots)
                    rank = 15;
                if (rank <= 0) continue;
                if (data.name.Contains("Shield") || data.name.Contains("QuickRecovery") ||
                    data.name.Contains("TwoFacedDancer") || data.name.Contains("ComboDeal")) rank += 20;
                if (rank > high) { high = rank; best = item; }
            }
            if (high < 50 && RunUpgrade(room.TileUpgradeReward, true)) return;
            if (best != null)
            {
                if (!best.Interactable || !best.price.CanAfford || !MaySubmit()) return;
                RunNote("Shop " + best.shopItemData.name + " price=" + best.price.Value);
                runShopped.Add(best.GetInstanceID());
                ++runBuys;
                runCoinCheck = Globals.Coins;
                best.Submit();
                runNext = Time.time + 2.4f;
                return;
            }
        }
        MyButton go = (MyButton)typeof(ShopRoom).GetField("goButton", AnyInstance).GetValue(room);
        if (!go.Interactable || !MaySubmit()) return;
        RunNote("Leave shop coins=" + Globals.Coins);
        go.Submit();
        runNext = Time.time + 2f;
    }
}
