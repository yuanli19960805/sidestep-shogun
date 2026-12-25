using System;
using System.Collections.Generic;
using System.Text;

public partial class StateLoggerPlugin
{
    // The combat manager schedules native and expanded bombs as the same Bomb
    // object. Walk this list once, in execution order. No mod assembly reference
    // or access to Sky Shot's random generator is needed.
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
                    // An empty schedule is rejected by the solver. Never report
                    // a changed task layout as an empty, supposedly safe board.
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

    private static string PendingHazard(object task, int cells, bool sky)
    {
        StringBuilder record = new StringBuilder();
        if (task is CorruptionAttackCombatTask)
        {
            var groups = PendingField<List<List<Cell>>>(task, "cellsToStrike");
            int start = Math.Max(0, PendingField<int>(task, "iCurrentCellGroup") - 1);
            if (groups == null || start >= groups.Count) return null;
            record.Append("{\"damage\":").Append(PendingField<int>(task, "damage")).Append(",\"groups\":[");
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
        // Both tasks pre-decrement and resolve below zero. Zero means due
        // at the end of the next paid turn. Preserve the solver's sorted
        // blast footprint, which also identifies the occupied item cell.
        int wait = PendingField<int>(task, sky ? "Remaining" : "nTurnsLeft");
        if (wait < 0) return null;
        if (wait > 9) throw new InvalidOperationException("Invalid hazard countdown.");
        int damage = sky ? 1 : PendingField<int>(task, "damage");
        object effect = PendingField<object>(task, sky ? "Effect" : "attackEffect");
        record.Append("{\"damage\":").Append(damage).Append(",\"heals_boss\":false,\"effect\":").Append(Str(effect.ToString()));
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
