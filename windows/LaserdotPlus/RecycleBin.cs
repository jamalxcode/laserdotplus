namespace LaserdotPlus;

/// Putting files back from the Recycle Bin (Undo): the shell's Recycle Bin
/// folder lists each item with where it was; the ones moved by the last
/// action are restored with the shell's own "Restore" (undelete) verb.
static class RecycleBin
{
    const int BitBucket = 10; // ssfBITBUCKET

    /// Restores these paths (each file's newest copy in the bin). Returns how
    /// many came back. Runs on a background STA thread (shell COM objects).
    public static Task<int> Restore(IReadOnlyCollection<string> paths)
    {
        var done = new TaskCompletionSource<int>();
        var t = new Thread(() =>
        {
            try { done.SetResult(RestoreNow(paths)); }
            catch (Exception) { done.TrySetResult(0); }
        });
        t.SetApartmentState(ApartmentState.STA);
        t.IsBackground = true;
        t.Start();
        return done.Task;
    }

    static int RestoreNow(IReadOnlyCollection<string> paths)
    {
        var want = new HashSet<string>(paths, StringComparer.OrdinalIgnoreCase);
        var type = Type.GetTypeFromProgID("Shell.Application");
        if (type == null) return 0;
        dynamic shell = Activator.CreateInstance(type)!;
        dynamic bin = shell.NameSpace(BitBucket);
        var found = new Dictionary<string, (dynamic Item, DateTime When)>(StringComparer.OrdinalIgnoreCase);
        foreach (dynamic item in bin.Items())
        {
            string from = Convert.ToString(item.ExtendedProperty("System.Recycle.DeletedFrom")) ?? "";
            string name = Convert.ToString(item.Name) ?? "";
            // The shell may hide known extensions in Name: match on the folder
            // and the name with or without it.
            foreach (var p in want)
            {
                if (!string.Equals(Path.GetDirectoryName(p), from.TrimEnd('\\'), StringComparison.OrdinalIgnoreCase)) continue;
                var file = Path.GetFileName(p);
                if (!file.Equals(name, StringComparison.OrdinalIgnoreCase) && !Path.GetFileNameWithoutExtension(p).Equals(name, StringComparison.OrdinalIgnoreCase)) continue;
                DateTime when = DateTime.MinValue;
                try { when = Convert.ToDateTime(item.ExtendedProperty("System.Recycle.DateDeleted")); } catch (Exception) { }
                if (!found.TryGetValue(p, out var had) || when > had.When) found[p] = (item, when);
            }
        }
        var n = 0;
        foreach (var (p, (item, _)) in found)
        {
            if (File.Exists(p) || Directory.Exists(p)) continue; // never over another file
            item.InvokeVerb("undelete");
            if (File.Exists(p) || Directory.Exists(p)) n++;
        }
        return n;
    }
}
