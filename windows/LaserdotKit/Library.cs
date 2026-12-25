namespace LaserdotKit;

/// Where a search looks: everywhere, this PC, or one drive.
public abstract record Place
{
    public sealed record Everywhere : Place;
    public sealed record ThisPC : Place;
    public sealed record OnDrive(string Name) : Place;

    /// The search word for it (volume:…), or null for everywhere.
    public string? Token => this switch
    {
        ThisPC => "volume:local",
        OnDrive d => Format.VolumeToken(d.Name),
        _ => null,
    };
}

/// What the window searches: the typed words, the place and the chosen
/// kinds, turned into the engine's query as the Mac app does. Privacy:
/// nothing here is written to disk.
public sealed class Library
{
    public string Text { get; set; } = "";
    public Place Place { get; set; } = new Place.Everywhere();
    /// Chosen kind tokens (kind:image…), joined with OR.
    public List<string> Kinds { get; } = new();
    public string Sort { get; set; } = "modified";
    public bool Reverse { get; set; } = true;

    public string Query()
    {
        var parts = new List<string>();
        var typed = Text.Trim();
        if (typed.Length > 0) parts.Add(typed);
        if (Place.Token is { } t) parts.Add(t);
        if (Kinds.Count > 0) parts.Add(string.Join(" OR ", Kinds));
        if (typed.Length == 0) parts.Add("-kind:folder");
        return string.Join(" ", parts);
    }

    /// The query without the chosen kinds: the kind buttons' counts.
    public string QueryForKindCounts()
    {
        var saved = Kinds.ToList();
        Kinds.Clear();
        try { return Query(); } finally { Kinds.AddRange(saved); }
    }

    public void ToggleKind(string token)
    {
        if (!Kinds.Remove(token)) Kinds.Add(token);
    }

    public static readonly (string Label, string Sort, bool Reverse)[] Sorts =
    {
        ("Date modified", "modified", true),
        ("Name", "name", false),
        ("Size", "size", true),
        ("Kind", "kind", false),
        ("Best match", "relevance", false),
    };
}
