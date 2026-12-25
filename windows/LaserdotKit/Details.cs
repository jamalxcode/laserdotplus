namespace LaserdotKit;

/// Helpers on a file's details (the panel's content, read from the file's
/// header on request; nothing is stored).
public static class DetailsExtensions
{
    /// The rows by key ("photo.taken" → value; the first wins), what
    /// NameSense.Suggest takes.
    public static Dictionary<string, string> RowMap(this FileDetails d)
    {
        var map = new Dictionary<string, string>();
        foreach (var s in d.Sections)
            foreach (var r in s.Rows)
                map.TryAdd(r.Key, r.Value);
        return map;
    }

    /// The name suggested for the file from its details; null when it would
    /// stay the same (as the Mac app's suggestedName).
    public static string? SuggestedName(this FileDetails d)
    {
        var name = NameSense.Suggest(d.Name, d.Kind, d.RowMap());
        return name == d.Name ? null : name;
    }
}
