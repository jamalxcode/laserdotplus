namespace LaserdotKit;

// Clean up: duplicates, junk, broken media, checksums (the Mac app's
// Engine+Library.swift, Details.swift and Integrity.swift). Nothing here
// moves a file: the app moves them (to the Recycle Bin or a folder) after
// the dry run.
public sealed partial class Engine
{
    /// How far the running duplicate scan has got (null: none).
    public DupeProgress? DupeProgress() => Quiet(() => Call<Status>(new Request { Op = "status" }))?.Dupes;

    /// Stops the running duplicate scan early: FindDuplicates then returns
    /// what it found so far.
    public bool StopDuplicates() => Quiet(() => Call<bool>(new Request { Op = "dupes_stop" }));

    /// The groups the running scan has found so far (shown while it goes on).
    public List<DupeGroup> DupesFound() =>
        Quiet(() => Call<List<DupeGroup>>(new Request { Op = "dupes_found" })) ?? new();

    /// Finds duplicates among files matching scope ("" everything);
    /// exactOnly: no look-alike pictures or re-encoded videos. On a connection
    /// of its own with no time limit (on big drives it takes hours).
    public DupeReport FindDuplicates(string scope, bool exactOnly) =>
        FindDuplicates(new DupeOptions { Scope = scope, Images = !exactOnly, Videos = !exactOnly });

    public DupeReport FindDuplicates(DupeOptions options) => Long<DupeReport>(new Request { Op = "dupes", Options = options });

    /// Groups per cleanup request: tens of thousands go in batches.
    public const int CleanupBatch = 500;

    /// One dry run as the engine answers it.
    public CleanupPlan CleanupPlan(CleanupRequest request) => Long<CleanupPlan>(new Request { Op = "cleanup_plan", Body = request });

    /// Dry run: what would move (folder null: to the Recycle Bin). check: how
    /// exact copies are compared with the kept copy — "quick" (start, middle,
    /// end) or "full" (every byte). progress gets files checked so far and in all.
    public CleanupPreview CleanupPreview(IReadOnlyList<CleanupSet> sets, string? folder, string? check = null,
                                         Action<int, int>? progress = null)
    {
        var preview = new CleanupPreview();
        var total = sets.Sum(s => s.Remove.Count);
        var done = 0;
        var dest = folder == null ? CleanupDest.Trash : CleanupDest.ToFolder(folder);
        for (var i = 0; i < sets.Count; i += CleanupBatch)
        {
            var batch = sets.Skip(i).Take(CleanupBatch).ToList();
            var req = new CleanupRequest
            {
                Groups = batch.Select(s => new CleanupGroup
                {
                    Keep = s.Keep.Select(CleanupItem.From).ToList(),
                    Remove = s.Remove.Select(CleanupItem.From).ToList(),
                    Exact = s.Exact ? true : null,
                }).ToList(),
                Dest = dest,
                Check = check,
            };
            var p = CleanupPlan(req);
            preview.Files += p.Moves.Count;
            preview.Bytes += p.Bytes;
            preview.Skipped.AddRange(p.Skipped);
            preview.Paths.AddRange(p.Moves.Select(m => m.From));
            done += batch.Sum(s => s.Remove.Count);
            progress?.Invoke(done, total);
        }
        return preview;
    }

    /// The junk under a folder ("" every place): a walk of the disk, on a
    /// connection of its own, no time limit.
    public List<JunkItem> Junk(string path) => Long<List<JunkItem>>(new Request { Op = "junk", Path = path });

    /// The junk the index already knows under a folder ("" every place): at
    /// once, no disk read. Throws when the engine could not answer (never an
    /// empty list for a failed look: "No junk here" must be true).
    public List<JunkItem> JunkIndexed(string path) => Long<List<JunkItem>>(new Request { Op = "junk_indexed", Path = path });

    /// The running junk walk: the finds from the from'th on, folders gone
    /// through, the one it is in (null: no answer).
    public JunkProgress? JunkFound(int from) => Quiet(() => Long<JunkProgress>(new Request { Op = "junk_found", Offset = from }));

    /// Ends the running junk walk early (it returns what it found).
    public void StopJunk() => Quiet(() => Long<bool>(new Request { Op = "junk_stop" }));

    /// Broken media in a scope (a search; "" everything), from the index.
    public List<BrokenItem> Broken(string scope) => Long<List<BrokenItem>>(new Request { Op = "broken", Query = scope });

    public ChecksumStatus ChecksumStatus(string mount) => Long<ChecksumStatus>(new Request { Op = "checksum_status", Mount = mount });

    /// Reads the drive's new or changed files and keeps their checksums on
    /// it (long: every file is read once; it can be stopped and continued).
    public ChecksumReport SaveChecksums(string mount) => Long<ChecksumReport>(new Request { Op = "checksum_save", Mount = mount });

    /// Reads the listed files again: damage, missing, changed.
    public ChecksumReport CheckChecksums(string mount) => Long<ChecksumReport>(new Request { Op = "checksum_check", Mount = mount });

    public ChecksumProgress? ChecksumProgress() => Quiet(() => Long<ChecksumProgress>(new Request { Op = "checksum_progress" }));

    public void StopChecksums() => Quiet(() => Long<bool>(new Request { Op = "checksum_stop" }));
}
