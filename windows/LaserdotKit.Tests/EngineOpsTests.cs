using LaserdotKit;
using Xunit;

/// A small library of real files, indexed once by a real laserdotd
/// (LASERDOTD), for every engine call the window makes. The engine looks for
/// drives in an empty folder: it never sees this computer's drives.
public sealed class TestLibrary : IDisposable
{
    public readonly string Dir = Path.Combine(Path.GetTempPath(), "ldo" + Guid.NewGuid().ToString("N")[..8]);
    public readonly Engine Engine;
    public string Files => Path.Combine(Dir, "files");
    public string F(params string[] parts) => Path.Combine(new[] { Files }.Concat(parts).ToArray());

    static string Corpus(string name)
    {
        var d = new DirectoryInfo(AppContext.BaseDirectory);
        while (d != null && !File.Exists(Path.Combine(d.FullName, "go.mod"))) d = d.Parent;
        return Path.Combine(d?.FullName ?? throw new InvalidOperationException("repo root"), "internal", "media", "testdata", name);
    }

    void Put(string corpus, params string[] at)
    {
        var to = F(at);
        Directory.CreateDirectory(Path.GetDirectoryName(to)!);
        File.Copy(Corpus(corpus), to);
    }

    void Write(string text, params string[] at)
    {
        var to = F(at);
        Directory.CreateDirectory(Path.GetDirectoryName(to)!);
        File.WriteAllText(to, text);
    }

    public TestLibrary()
    {
        Put("song.mp3", "Music", "song.mp3");
        Put("song.flac", "Music", "song.flac");
        Put("base.jpg", "Photos", "base.jpg");
        Put("base.jpg", "Backup", "base.jpg"); // an exact copy, same name and size
        Put("h264_4k.mp4", "Movies", "trip.mp4");
        Write("%PDF-1.4 invoice", "Docs", "invoice march.pdf");
        Write("# report", "Docs", "report final.md");
        Write("# report 2024", "Docs", "report-2024.md");
        Write("", "Junk", "empty.txt");
        Directory.CreateDirectory(F("Junk", "Nothing here"));
        Directory.CreateDirectory(Path.Combine(Dir, "volumes"));
        Directory.CreateDirectory(Path.Combine(Dir, "out"));
        Engine = new Engine(Path.Combine(Dir, "data", "index.db"), volumesDir: Path.Combine(Dir, "volumes"));
        Engine.Start();
        Engine.Index(Files);
        // Media details are read in the background after indexing: wait for them.
        var end = DateTime.UtcNow.AddSeconds(30);
        while (DateTime.UtcNow < end && Engine.Search("kind:audio OR kind:video").Hits.Any(h => h.Media == null)) Thread.Sleep(100);
    }

    public void Dispose()
    {
        Engine.Dispose();
        try { Directory.Delete(Dir, true); } catch (IOException) { } catch (UnauthorizedAccessException) { }
    }
}

public sealed class EngineOpsTests : IClassFixture<TestLibrary>
{
    readonly TestLibrary lib;
    Engine E => lib.Engine;
    public EngineOpsTests(TestLibrary lib) => this.lib = lib;

    [Fact]
    public void StatusRootsAndDrives()
    {
        var st = E.Status();
        Assert.True(st.NetworkDenied);
        Assert.False(string.IsNullOrEmpty(st.Watcher));
        Assert.True(st.Entries > 0);
        Assert.Null(st.Dupes);
        Assert.Contains(E.Roots(), r => r.Path == lib.Files && r.Complete);
        Assert.Empty(E.Drives());
        Assert.True(E.Supports("search"));
    }

    [Fact]
    public void SearchCarriesMediaAndMatches()
    {
        var r = E.Search("kind:audio", sort: "name");
        Assert.Equal(new[] { "song.flac", "song.mp3" }, r.Hits.Select(h => h.Name));
        Assert.All(r.Hits, h => Assert.NotNull(h.DurationMs));
        Assert.Contains(r.Hits[0].Badges, b => b.Contains(':'));
        Assert.Equal((0, 7), E.Search("invoice").Hits.Single().MatchRanges.First());
        var video = E.Search("kind:video").Hits.Single();
        Assert.Equal("trip.mp4", video.Name);
        Assert.Contains("3840×2160", video.Badges);
        var bad = Assert.Throws<EngineException>(() => E.Search("res:"));
        Assert.True(bad.IsRemote);
    }

    [Fact]
    public void ByOpenedPagesTheWholeSearch()
    {
        var r = E.ByOpened("-kind:folder", limit: 3);
        Assert.Equal(9UL, r.Total);
        Assert.Equal(3, r.Hits.Count);
    }

    [Fact]
    public void RefineSuggestAndRelax()
    {
        var kinds = E.Refine("-kind:folder").First(g => g.Id == "kind");
        Assert.Contains(kinds.Options, o => o.Token == "kind:audio" && o.Count == 2);
        var s = E.Suggest("kind:au", 7, "");
        Assert.Contains(s, x => x.Insert == "kind:audio" && x.Count == 2 && x.Start == 0 && x.End == 7);
        Assert.Contains(E.Suggest("kind:au", Scalars.Count("kind:au"), "volume:local"), x => x.Insert == "kind:audio");
        var relax = E.Relax("invoice kind:video -kind:folder", new[] { "-kind:folder" });
        Assert.Contains(relax, x => x.Removed == "kind:video" && x.Query == "invoice -kind:folder" && x.Count == 1);
        Assert.DoesNotContain(relax, x => x.Removed == "-kind:folder");
    }

    [Fact]
    public void DetailsAndANameFromThem()
    {
        var d = E.Details(lib.F("Music", "song.mp3"));
        Assert.Equal("song.mp3", d.Name);
        Assert.Equal("audio", d.Kind);
        Assert.NotEmpty(d.Sections);
        Assert.NotEmpty(d.RowMap());
        Assert.Throws<EngineException>(() => E.Details(lib.F("nowhere.txt")));
    }

    [Fact]
    public void SimilarAndSimilarBy()
    {
        var flac = lib.F("Music", "song.flac");
        Assert.False(string.IsNullOrEmpty(E.Similar(flac)));
        var q = E.SimilarBy(flac, "length");
        Assert.StartsWith("duration:", q);
        Assert.Contains(E.Search(q).Hits, h => h.Name == "song.mp3");
        Assert.Throws<EngineException>(() => E.SimilarBy(lib.F("Docs", "invoice march.pdf"), "length"));
    }

    [Fact]
    public void BrowsingAFolder()
    {
        var sum = E.FolderSummary(lib.F("Music"));
        Assert.NotNull(sum);
        Assert.Equal(2UL, sum!.Files);
        Assert.Contains(sum.Kinds, k => k.Kind == "audio" && k.Count == 2);
        Assert.Equal(2, sum.Biggest.Count);
        var groups = E.Groups("-kind:folder", "kind", 24);
        var audio = groups.First(g => g.Token == "kind:audio");
        Assert.Equal(2UL, audio.Count);
        Assert.Equal(2, audio.Files.Count);
        Assert.NotNull(E.OddOnesOut(""));
        Assert.NotNull(E.Related(lib.F("Music", "song.flac")));
        var looks = E.LooksLike(lib.F("Photos", "base.jpg"), "");
        Assert.All(looks.Hits, h => Assert.False(string.IsNullOrEmpty(h.Path)));
    }

    [Fact]
    public void ExploringAndCommonGround()
    {
        var h = E.Histogram("-kind:folder", "fsize");
        Assert.NotNull(h);
        Assert.NotEmpty(h!.Bins);
        Assert.Equal(h.Total, (ulong)h.Bins.Sum(b => (long)b.Count));
        Assert.Null(E.Histogram("", "colour"));
        var common = E.Common(new[] { lib.F("Music", "song.flac"), lib.F("Music", "song.mp3") });
        Assert.Contains(common, c => c.Field == "kind" && c.Value == "audio");
        Assert.Throws<EngineException>(() => E.Common(new[] { lib.F("Music", "song.flac") }));
        var copies = E.Copies(new[] { lib.F("Photos", "base.jpg"), lib.F("Docs", "report final.md") });
        Assert.Equal(1, copies[lib.F("Photos", "base.jpg")]);
        Assert.False(copies.ContainsKey(lib.F("Docs", "report final.md")));
    }

    [Fact]
    public void ComparingNeedsAPluggedInDrive()
    {
        var e = Assert.Throws<EngineException>(() => E.Compare("local", "Nowhere", "", "only_a"));
        Assert.True(e.IsRemote);
    }

    [Fact]
    public void DuplicatesAndTheDryRun()
    {
        Assert.Empty(E.DupesFound());
        Assert.Null(E.DupeProgress());
        var r = E.FindDuplicates("", exactOnly: true);
        var g = Assert.Single(r.Groups);
        Assert.Equal("exact", g.Kind);
        Assert.Equal(new[] { lib.F("Backup", "base.jpg"), lib.F("Photos", "base.jpg") }, g.Members.Select(m => m.Path).Order());
        Assert.Single(g.Members, m => m.Keep);
        Assert.Equal(242UL, g.Reclaimable);
        var keep = g.Members.Where(m => m.Keep).ToList();
        var go = g.Members.Where(m => !m.Keep).ToList();
        var steps = new List<(int, int)>();
        var p = E.CleanupPreview(new[] { new CleanupSet { Keep = keep, Remove = go, Exact = true } },
                                 Path.Combine(lib.Dir, "out"), "full", (d, t) => steps.Add((d, t)));
        Assert.Equal(1, p.Files);
        Assert.Equal(242UL, p.Bytes);
        Assert.Equal(new[] { go[0].Path }, p.Paths);
        Assert.Equal(new[] { (1, 1) }, steps);
        Assert.True(File.Exists(go[0].Path), "a dry run moves nothing");
        var trash = E.CleanupPreview(new[] { new CleanupSet { Keep = keep, Remove = go, Exact = true } }, null);
        Assert.Equal(1, trash.Files);
    }

    [Fact]
    public void JunkBrokenAndChecksums()
    {
        var junk = E.Junk(lib.F("Junk"));
        Assert.Contains(junk, j => j.Why == "empty_file" && j.Path == lib.F("Junk", "empty.txt"));
        Assert.Contains(junk, j => j.Why == "empty_folder" && j.Path == lib.F("Junk", "Nothing here"));
        var found = E.JunkFound(0);
        Assert.NotNull(found);
        Assert.False(found!.Running);
        Assert.Contains(E.JunkIndexed(lib.Files), j => j.Why == "empty_file");
        E.StopJunk();
        Assert.NotNull(E.Broken(""));
        Assert.NotNull(E.ChecksumProgress());
        E.StopChecksums();
        Assert.Throws<EngineException>(() => E.ChecksumStatus(Path.Combine(lib.Dir, "volumes", "Nowhere")));
    }

    [Fact]
    public void StorageTimesAndChanges()
    {
        var all = E.Storage("");
        Assert.Contains(all.Items, i => i.Path == lib.Files);
        var folder = E.Storage(lib.Files);
        Assert.Contains(folder.Items, i => i.Name == "Movies" && i.IsDir && i.Bytes == 35187);
        var times = E.FileTimes(new[] { lib.F("Music", "song.mp3") });
        Assert.True(Assert.Single(times).Modified > 0);
        Assert.Empty(E.FileTimes(Array.Empty<string>()));
        var changes = E.Status().Changes;
        Assert.Equal(changes, E.WaitChange(changes + 1000)); // differs at once: no wait
        E.Touched(lib.F("Docs"));
        Assert.NotNull(E.Refresh());
        Assert.True(E.Background(true));
        Assert.False(E.Background(false));
    }

    [Fact]
    public void DriveCallsNameTheMissingDrive()
    {
        var nowhere = Path.Combine(lib.Dir, "volumes", "Nowhere");
        Assert.Throws<EngineException>(() => E.DriveAttach(nowhere));
        Assert.Throws<EngineException>(() => E.IndexDrive(nowhere));
        Assert.Throws<EngineException>(() => E.DriveEject(nowhere));
    }
}
