namespace LaserdotKit;

/// Groups of one family, side by side in one shaded band.
public sealed record RefineBand(string Family, IReadOnlyList<RefineGroup> Groups);

/// The choice row's rules, as plain functions (the Mac app's RefineLogic;
/// the window only calls them).
public static class RefineLogic
{
    /// The query after clicking o (in group): a chosen value leaves it;
    /// another value of a group with a choice takes that choice's place (a
    /// video has one resolution); otherwise it is added. Choices go in front
    /// of the typed words.
    public static string Applying(RefineOption o, RefineGroup? group, string query)
    {
        var q = query;
        if (o.Selected) return Removing(o.Token, q).Trim(' ');
        var current = group?.Options.FirstOrDefault(x => x.Selected && !x.Excluded);
        if (current != null) q = Removing(current.Token, q);
        return Prepending(o.Token, q);
    }

    /// token in front of the query (the choices come first).
    public static string Prepending(string token, string query)
    {
        var q = query.Trim(' ');
        return q.Length == 0 ? token : token + " " + q;
    }

    /// The query without one token (as written in it), spaces tidied.
    public static string Removing(string token, string q)
    {
        var words = q.Split(' ').ToList();
        var i = words.IndexOf(token);
        if (i >= 0) words.RemoveAt(i);
        else if (token.Length > 0 && q.IndexOf(token, StringComparison.Ordinal) is var at and >= 0)
            words = (q[..at] + q[(at + token.Length)..]).Split(' ').ToList();
        return string.Join(" ", words.Where(w => w.Length > 0));
    }

    /// Groups that rarely help a review (how a file was made, a data file's
    /// columns): only under More choices.
    public static readonly IReadOnlySet<string> Technical = new HashSet<string> { "software", "column", "rows", "codec", "hdr", "chapters" };

    static bool Live(RefineOption o) => o.Count > 0 || o.IsWaitingDrive;

    static RefineGroup With(RefineGroup g, List<RefineOption> options) => new() { Id = g.Id, Family = g.Family, Options = options };

    /// The calm view of the choices: values that would give nothing are left
    /// out, each group shows its perGroup values with the most results (in
    /// their usual order), and only the first bandLimit families show.
    /// Hidden counts what was left out, for the "More choices (N)" button;
    /// expanded shows everything.
    public static (List<RefineGroup> Shown, int Hidden) Compact(IReadOnlyList<RefineGroup> groups, bool expanded,
                                                               int perGroup = 4, int bandLimit = 4)
    {
        if (expanded) return (groups.ToList(), 0);
        var shown = new List<RefineGroup>();
        var hidden = 0;
        var families = new List<string>();
        foreach (var g in groups)
        {
            if (Technical.Contains(g.Id))
            {
                hidden += g.Options.Count;
                continue;
            }
            var family = g.Family ?? g.Id;
            if (!families.Contains(family)) families.Add(family);
            if (families.Count > bandLimit)
            {
                hidden += g.Options.Count;
                continue;
            }
            // A drive with no index yet stays in sight: it is how to index it.
            var applicable = g.Options.Where(Live).ToList();
            hidden += g.Options.Count - applicable.Count;
            var keep = applicable;
            if (keep.Count > perGroup)
            {
                var top = applicable.OrderByDescending(o => o.Count).Take(perGroup).Select(o => o.Token).ToHashSet();
                keep = applicable.Where(o => top.Contains(o.Token)).ToList();
                hidden += applicable.Count - keep.Count;
            }
            if (keep.Count > 0) shown.Add(With(g, keep));
        }
        return (shown, hidden);
    }

    /// All the choices, arranged so what can be chosen leads: within a group
    /// the values that give results first (in their usual order), then those
    /// that give none; within a family the groups with something to choose
    /// first; families with nothing to choose at the end. A drive waiting to
    /// be indexed counts as choosable.
    public static List<RefineGroup> Arranged(IReadOnlyList<RefineGroup> groups)
    {
        var sorted = groups.Select(g => With(g, g.Options.Where(Live).Concat(g.Options.Where(o => !Live(o))).ToList()));
        var families = new List<string>();
        var byFamily = new Dictionary<string, List<RefineGroup>>();
        foreach (var g in sorted)
        {
            var f = g.Family ?? g.Id;
            if (!byFamily.TryGetValue(f, out var list)) { families.Add(f); byFamily[f] = list = new(); }
            list.Add(g);
        }
        static bool HasLive(RefineGroup g) => g.Options.Any(Live);
        var ordered = families.Select(f => byFamily[f].Where(HasLive).Concat(byFamily[f].Where(g => !HasLive(g))).ToList()).ToList();
        return ordered.Where(fs => fs.Any(HasLive)).SelectMany(x => x)
            .Concat(ordered.Where(fs => !fs.Any(HasLive)).SelectMany(x => x)).ToList();
    }

    /// The choice row top down: consecutive groups of one family form a
    /// band, shaded by its family. The engine sends them in order.
    public static List<RefineBand> Bands(IReadOnlyList<RefineGroup> groups)
    {
        var out_ = new List<RefineBand>();
        foreach (var g in groups)
        {
            var f = g.Family ?? g.Id;
            if (out_.Count > 0 && out_[^1].Family == f)
                out_[^1] = out_[^1] with { Groups = out_[^1].Groups.Append(g).ToList() };
            else
                out_.Add(new RefineBand(f, new List<RefineGroup> { g }));
        }
        return out_;
    }
}
