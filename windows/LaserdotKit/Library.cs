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

/// What the window searches: the typed words, the place, the chosen values
/// of each filter group and the left-out values, turned into the engine's
/// query as the Mac app does (LibraryModel.effectiveQuery). Privacy:
/// nothing here is written to disk.
public sealed class Library
{
    public string Text { get; set; } = "";
    public Place Place { get; set; } = new Place.Everywhere();
    /// Chosen tokens per group (several in a group: any of them).
    public Dictionary<string, List<string>> Filters { get; } = new();
    /// Left-out tokens ("-token").
    public List<string> Excluded { get; } = new();
    /// The words shown for chosen tokens (pills, menus).
    public Dictionary<string, string> Labels { get; } = new();
    /// The groups' order on screen (the engine's arranged order); groups not
    /// in it follow, sorted.
    public List<string> GroupOrder { get; set; } = new();
    public string Sort { get; set; } = "modified";
    public bool Reverse { get; set; } = true;

    public string Query() => QueryWithout(null);

    /// The query without one group's choice (a range's bars are counted
    /// without its own range).
    public string QueryWithout(string? skip)
    {
        var parts = new List<string>();
        var typed = Text.Trim();
        if (typed.Length > 0) parts.Add(typed);
        if (Place.Token is { } t) parts.Add(t);
        var order = GroupOrder.Where(Filters.ContainsKey).Concat(Filters.Keys.Where(k => !GroupOrder.Contains(k)).OrderBy(k => k, StringComparer.Ordinal));
        foreach (var g in order)
            if (g != skip && Filters.TryGetValue(g, out var toks) && toks.Count > 0) parts.Add(string.Join(" OR ", toks));
        parts.AddRange(Excluded.Select(x => "-" + x));
        if (typed.Length == 0) parts.Add("-kind:folder");
        return string.Join(" ", parts);
    }

    public bool IsOn(string group, string token) => Filters.TryGetValue(group, out var t) && t.Contains(token);
    public bool IsExcluded(string token) => Excluded.Contains(token);

    public void Toggle(string group, string token, string? label = null)
    {
        if (label != null) Labels[token] = label;
        Excluded.Remove(token);
        if (!Filters.TryGetValue(group, out var toks)) Filters[group] = toks = new List<string>();
        if (!toks.Remove(token)) toks.Add(token);
        if (toks.Count == 0) Filters.Remove(group);
    }

    /// Leaves a value out (Alt-click).
    public void Exclude(string group, string token, string? label = null)
    {
        if (label != null) Labels[token] = label;
        if (Filters.TryGetValue(group, out var toks))
        {
            toks.Remove(token);
            if (toks.Count == 0) Filters.Remove(group);
        }
        if (!Excluded.Contains(token)) Excluded.Add(token);
    }

    /// Only this group's value: replaces what the group had.
    public void Set(string group, string? token, string? label = null)
    {
        Filters.Remove(group);
        if (token != null) Toggle(group, token, label);
    }

    public void ClearFilters()
    {
        Filters.Clear();
        Excluded.Clear();
        Place = new Place.Everywhere();
    }

    public bool HasFilters => Filters.Count > 0 || Excluded.Count > 0 || Place is not Place.Everywhere;

    /// Every chosen or left-out token.
    public HashSet<string> Tokens() => Filters.Values.SelectMany(t => t).Concat(Excluded).ToHashSet();

    // The kinds (the big buttons) are the "kind" group.
    public List<string> Kinds => Filters.TryGetValue("kind", out var t) ? t : new List<string>();
    public void ToggleKind(string token) => Toggle("kind", token);

    public static readonly (string Label, string Sort, bool Reverse)[] Sorts =
    {
        ("Date modified", "modified", true),
        ("Name", "name", false),
        ("Size", "size", true),
        ("Kind", "kind", false),
        ("Best match", "relevance", false),
        ("Last opened", "opened", true),
    };
}
