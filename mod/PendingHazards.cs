using System;
using System.Collections.Generic;
using System.Text;

public partial class StateLoggerPlugin
{
    // Serialize pending effects in execution order.
    private static void AppendHazards(StringBuilder sb, int cells)
    {
        sb.Append('[');
        CombatManager combat = CombatManager.Instance;
        bool first = true;
        if (combat != null && combat.EndOfTurnTasks != null)
        {
            foreach (var task in combat.EndOfTurnTasks)
            {
                if (task == null) continue;
                bool sky = task.GetType().FullName == "Armas.SkyShotTask";
                if (!sky && !(task is Bomb) && !(task is CorruptionAttackCombatTask)) continue;
                string record;
                try
                {
                    if (task.Interrupted || task.IsFinished) continue;
                    record = PendingHazard(task, cells, sky);
                }
                catch (Exception ex)
                {
                    // An unreadable task must invalidate the forecast.
                    record = "{\"damage\":0,\"groups\":[],\"unsupported\":true}";
                    if (instance != null) instance.ReportError(ex);
                }
                if (record == null) continue;
                if (!first) sb.Append(',');
                first = false;
                sb.Append(record);
            }
        }
        sb.Append(']');
    }

    private static T PendingField<T>(object task, string name)
    {
        var field = task.GetType().GetField(name, AnyInstance);
        if (field == null) throw new MissingFieldException(task.GetType().FullName, name);
        return (T)field.GetValue(task);
    }

    // Use snapshot order for owner IDs. Cells can change occupants.
    private static int HazardOwner(Agent actor)
    {
        if (actor == null) return -1; // Includes destroyed Unity objects.
        // Reserve -2 for a former enemy with no current slot.
        if (!actor.IsAlive) return actor is Enemy && !((Enemy)actor).Inanimate ? -2 : -1;
        if (actor == Globals.Hero) return 0;
        int slot = 0;
        foreach (Enemy enemy in CombatManager.Instance.Enemies)
        {
            if (enemy == null) continue;
            ++slot;
            if (actor == enemy) return slot;
        }
        return actor is CorruptedSoulBoss ? slot + 1 : -1;
    }

    private static void AppendHazardOwner(StringBuilder record, Agent actor, int cells)
    {
        int owner = HazardOwner(actor);
        record.Append(",\"owner\":").Append(owner);
        // Preserve the last known origin of a delayed effect.
        if (owner == -2 && actor.Cell != null)
        {
            int cell = actor.Cell.IndexInGrid;
            if (cell >= 0 && cell < cells) record.Append(",\"ownerCell\":").Append(cell);
        }
    }

    private static string PendingHazard(object task, int cells, bool sky)
    {
        StringBuilder record = new StringBuilder();
        if (task is CorruptionAttackCombatTask)
        {
            var groups = PendingField<List<List<Cell>>>(task, "cellsToStrike");
            int next = PendingField<int>(task, "iCurrentCellGroup");
            if (next < 0) throw new InvalidOperationException("Invalid corruption countdown.");
            int start = Math.Max(0, next - 1);
            if (groups == null || start >= groups.Count) return null;
            record.Append("{\"damage\":").Append(PendingField<int>(task, "damage"));
            AppendHazardOwner(record, PendingField<Agent>(task, "attacker"), cells);
            record.Append(",\"groups\":[");
            // An empty group represents a warning turn.
            if (next == 0) record.Append("[],");
            for (int i = start; i < groups.Count; ++i)
            {
                if (i > start) record.Append(',');
                record.Append('[');
                for (int j = 0; j < groups[i].Count; ++j)
                {
                    if (j > 0) record.Append(',');
                    record.Append(groups[i][j].IndexInGrid);
                }
                record.Append(']');
            }
            return record.Append("]}").ToString();
        }
        // Zero means the effect is due after the next paid turn.
        // Keep bomb cells in grid order so the solver can recover the center.
        int wait = PendingField<int>(task, sky ? "Remaining" : "nTurnsLeft");
        if (wait < 0) return null;
        if (wait > 9) throw new InvalidOperationException("Invalid hazard countdown.");
        int damage = sky ? 1 : PendingField<int>(task, "damage");
        object effect = PendingField<object>(task, sky ? "Effect" : "attackEffect");
        record.Append("{\"damage\":").Append(damage).Append(",\"heals_boss\":false,\"effect\":").Append(Str(effect.ToString()));
        if (sky) record.Append(",\"owner\":0");
        else AppendHazardOwner(record, PendingField<Agent>(task, "agentWhoPlacedTheBomb"), cells);
        if (sky)
        {
            int arrows = PendingField<int>(task, "Count");
            if (arrows == 0) return null;
            if (arrows < 0 || arrows > 9 || !(PendingField<object>(task, "Owner") is Hero))
                throw new InvalidOperationException("Unsupported Sky Shot task.");
            record.Append(",\"arrows\":").Append(arrows);
        }
        record.Append(",\"groups\":[");
        for (int i = 0; i < wait; ++i) record.Append("[],");
        record.Append('[');
        if (!sky)
        {
            Cell cell = PendingField<Cell>(task, "cell");
            if (cell == null || cell.IndexInGrid < 0 || cell.IndexInGrid >= cells)
                throw new InvalidOperationException("Invalid bomb cell.");
            int left = Math.Max(0, cell.IndexInGrid - 1);
            for (int c = left; c <= Math.Min(cells - 1, cell.IndexInGrid + 1); ++c)
            {
                if (c > left) record.Append(',');
                record.Append(c);
            }
        }
        return record.Append("]]}").ToString();
    }
}
