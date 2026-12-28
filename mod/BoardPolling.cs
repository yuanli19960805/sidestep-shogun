// SPDX-License-Identifier: MIT
using System.Collections.Generic;
using UnityEngine;

public partial class StateLoggerPlugin
{
    // This watch can request an earlier log entry or discard a pending result.
    // It can never validate a command. Both ends of a solve still call Poll().
    private BoardWatch boardWatch;
    private static readonly Potion[] EmptyBag = new Potion[0];

    private static Potion[] ReadHeldPotions()
    {
        PotionsManager manager = PotionsManager.Instance;
        return manager == null ? EmptyBag : (manager.HeldPotions ?? EmptyBag);
    }

    private static bool PotionSlotClearing(Potion[] held)
    {
        foreach (Potion potion in held)
            if (potion == null || potion.AlreadyUsed) return true;
        return false;
    }

    // Cheap shared gate for observation, combat and camp movement.
    // Dispatch still checks the full snapshot and the stop controls.
    private static CombatManager ReadyCombat()
    {
        if (Time.timeScale == 0f) return null;
        CombatManager combat = CombatManager.Instance;
        return combat != null && combat.CombatInProgress && !combat.TurnInProgress && combat.AllowHeroAction
            ? combat : null;
    }

    private void PollBackground()
    {
        CombatManager combat = ReadyCombat();
        if (combat == null) return;
        if (boardWatch == null || turnOpen || lastStateTurn != DisplayTurn || boardWatch.Changed(combat))
            Poll();
    }

    private sealed class BoardWatch
    {
        // Enemy AI changes and third-party edits may not touch any cheap signal.
        private const float IdleAuditSeconds = 1f;
        private float nextAudit;
        private string runtime;
        private Hero hero;
        private Room room;
        private Cell cell;
        private int facing, hp, enemies, pickups;
        private bool shield;
        private PotionsManager bag;
        private int coins, capacity, count;
        private Potion[] potions;

        private struct TileState
        {
            public Tile Tile;
            public TileContainer Container;
            public int Charge;
            public bool Enabled;
        }

        private readonly List<TileState> deck = new List<TileState>();

        internal void Capture(CombatManager combat, Hero current, Room here, List<Tile> tiles, Potion[] held)
        {
            runtime = RuntimeEnvironment.Snapshot;
            hero = current;
            room = here;
            cell = hero.Cell;
            facing = (int)hero.FacingDir;
            hp = hero.AgentStats.HP;
            shield = hero.HasShield;
            enemies = combat.Enemies == null ? 0 : combat.Enemies.Count;
            pickups = room.Pickups == null ? 0 : room.Pickups.Count;
            bag = PotionsManager.Instance;
            coins = Globals.Coins;
            capacity = bag == null ? 0 : bag.NPotionsSlots;
            count = bag == null ? 0 : bag.NPotions;
            potions = held;
            deck.Clear();
            foreach (Tile tile in tiles)
                deck.Add(new TileState { Tile = tile, Container = tile.TileContainer,
                    Charge = tile.CooldownCharge, Enabled = tile.TileIsEnabled });
            nextAudit = Time.unscaledTime + IdleAuditSeconds;
        }

        internal bool InventoryChanged()
        {
            // HeldPotions allocates a new array via GetComponentsInChildren.
            // Observe removal on the old objects until the next full read.
            PotionsManager manager = PotionsManager.Instance;
            return manager != bag || Globals.Coins != coins ||
                (manager != null && (manager.NPotions != count || manager.NPotionsSlots != capacity)) ||
                potions == null || PotionSlotClearing(potions);
        }

        internal bool Changed(CombatManager combat)
        {
            if (Time.unscaledTime >= nextAudit || runtime != RuntimeEnvironment.Snapshot ||
                hero == null || hero != Globals.Hero || room == null || CombatSceneManager.Instance == null ||
                room != CombatSceneManager.Instance.Room || hero.Cell != cell || (int)hero.FacingDir != facing ||
                hero.AgentStats.HP != hp || hero.HasShield != shield || InventoryChanged() ||
                (combat.Enemies == null ? 0 : combat.Enemies.Count) != enemies ||
                (room.Pickups == null ? 0 : room.Pickups.Count) != pickups) return true;
            TilesManager manager = TilesManager.Instance;
            List<Tile> live = manager == null ? null : manager.Deck;
            if (live == null) return deck.Count != 0;
            int i = 0;
            foreach (Tile tile in live)
            {
                if (tile == null) continue;
                if (i == deck.Count) return true;
                TileState old = deck[i++];
                if (tile != old.Tile || tile.TileContainer != old.Container ||
                    tile.CooldownCharge != old.Charge || tile.TileIsEnabled != old.Enabled) return true;
            }
            return i != deck.Count;
        }
    }
}
