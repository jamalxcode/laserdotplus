namespace LaserdotKit;

// Searching beyond `search`: search help, browsing and exploring (the Mac
// app's Engine.swift, Refine.swift and Browse.swift).
public sealed partial class Engine
{
    /// The whole search in order of last opened (newest first; reverse:
    /// oldest, then never opened). Slower than a search: each match's date is
    /// read from its file. On a connection of its own.
    public SearchResults ByOpened(string query, int offset = 0, int limit = 500, bool reverse = false) =>
        Long<SearchResults>(new Request { Op = "by_opened", Query = query, Offset = offset, Limit = limit, Reverse = reverse });

    /// Files in folder were renamed, moved, trashed or made by the app: the
    /// engine lists it again at once (also on a drive). Errors are ignored.
    public void Touched(string folder)
    {
        try { Call<System.Text.Json.JsonElement>(new Request { Op = "touched", Path = folder }); }
        catch (EngineException) { }
    }

    /// Looks at every indexed folder again: deleted files leave the index,
    /// new and changed ones come in. On a connection of its own.
    public UpdateStats Refresh() => Long<UpdateStats>(new Request { Op = "refresh" });

    /// For a search that found nothing: what to drop to find something
    /// (empty when the engine cannot say). keep: parts never offered (the Mac
    /// app keeps "-kind:folder").
    public List<Relax> Relax(string query, IEnumerable<string> keep) =>
        Guide<List<Relax>>(new Request { Op = "relax", Query = query, Paths = keep.ToArray() }) ?? new();

    /// Suggestions for the word at cursor of query, counted in place (its
    /// volume: word — Place.Token — or "" for everywhere). cursor is in
    /// Unicode scalars: Scalars.Count(query) for the end, Scalars.FromUtf16
    /// for a caret. Empty when the engine cannot say.
    public List<Suggestion> Suggest(string query, int cursor, string place) =>
        Guide<List<Suggestion>>(new Request { Op = "suggest", Query = query, Cursor = cursor, Place = place }) ?? new();

    /// A search for files like the one at path; null when the engine cannot say.
    public string? Similar(string path) => Guide<string>(new Request { Op = "similar", Path = path });

    /// A search for files like the one at path, compared by `by` (place,
    /// shoot, length, size, name, type); throws the engine's reason when the
    /// file does not say (no place, no length…).
    public string SimilarBy(string path, string by) => Long<string>(new Request { Op = "similar", Path = path, By = by });

    /// Two places compared ("local" or a drive's name): mode only_a, only_b
    /// or both; scope a search ("" all). On a connection of its own.
    public Comparison Compare(string a, string b, string scope, string mode, int limit = 2000) =>
        Long<Comparison>(new Request
        {
            Op = "compare",
            Body = new CompareRequest { A = a, B = b, Scope = scope, Mode = mode, Limit = limit },
        });

    /// The results of query split by `by` (year, month, folder, kind, res,
    /// artist…), per files in each (the Mac app asks 24).
    public List<HitGroup> Groups(string query, string by, int per) =>
        Long<List<HitGroup>>(new Request { Op = "groups", Query = query, By = by, Limit = per });

    /// What the folder at path holds; null when the engine cannot say.
    public FolderSummary? FolderSummary(string path) =>
        Quiet(() => Long<FolderSummary>(new Request { Op = "folder_summary", Path = path }));

    /// The files of place ("" everywhere, "local", a drive's name) that don't
    /// fit their folder.
    public List<TaggedHit> OddOnesOut(string place) =>
        Long<List<TaggedHit>>(new Request { Op = "odd", Place = place });

    /// Files related to the one at path (empty when the engine cannot say).
    public List<TaggedHit> Related(string path) =>
        Quiet(() => Long<List<TaggedHit>>(new Request { Op = "related", Path = path })) ?? new();

    /// Pictures of place ("" everywhere, "local", a drive's name) that look
    /// like the one at path; each call reads more of them (a few seconds), so
    /// ask again until Done.
    public Looks LooksLike(string path, string place) =>
        Long<Looks>(new Request { Op = "looks_like", Path = path, Place = place });

    /// How the files query finds spread over field (fsize, duration,
    /// modified, height); null when the engine cannot say.
    public Histogram? Histogram(string query, string field) =>
        Quiet(() => Long<Histogram>(new Request { Op = "histogram", Query = query, By = field }));

    /// For each file, how many other indexed files have its name and size
    /// (only files with a copy are listed; nothing is read). Empty on failure.
    public Dictionary<string, int> Copies(IEnumerable<string> paths) =>
        Quiet(() => Long<Dictionary<string, int>?>(new Request { Op = "copies", Paths = paths.ToArray() })) ?? new();

    /// What every file at paths shares, the most telling first.
    public List<SharedFact> Common(IEnumerable<string> paths) =>
        Long<List<SharedFact>>(new Request { Op = "common", Paths = paths.ToArray() });

    /// The dates of these files (last opened as the system records it), read
    /// from the files, on a connection of its own, 2000 at a time. A batch
    /// that fails is left out.
    public List<FileTime> FileTimes(IReadOnlyList<string> paths)
    {
        var out_ = new List<FileTime>();
        for (var i = 0; i < paths.Count; i += 2000)
        {
            var batch = paths.Skip(i).Take(2000).ToArray();
            out_.AddRange(Quiet(() => Long<List<FileTime>>(new Request { Op = "file_times", Paths = batch })) ?? new());
        }
        return out_;
    }

    /// Waits (up to 25 s) until the index's change count differs from since,
    /// and returns it; null when the engine does not answer.
    public ulong? WaitChange(ulong since)
    {
        try { return Long<ulong>(new Request { Op = "wait_change", Offset = (int)Math.Min(since, int.MaxValue) }); }
        catch (EngineException) { return null; }
    }

    /// Pauses or resumes background work (on battery, hot, battery saver);
    /// returns whether it is paused now.
    public bool Background(bool paused) =>
        Call<Dictionary<string, bool>>(new Request { Op = "background", Paused = paused }).GetValueOrDefault("paused");

    /// What fills a folder ("" = the indexed folders and the drives), largest first.
    public StorageReport Storage(string path, int limit = 60) =>
        Call<StorageReport>(new Request { Op = "storage", Path = path, Limit = limit });
}
