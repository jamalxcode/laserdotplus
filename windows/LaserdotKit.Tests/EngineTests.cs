using LaserdotKit;
using Xunit;

// Against a real laserdotd (LASERDOTD: the built engine). The test folder
// holds a few files; the engine indexes it, finds them, describes them.
public sealed class EngineTests : IDisposable
{
    readonly string dir = Path.Combine(Path.GetTempPath(), "ldk" + Guid.NewGuid().ToString("N")[..8]);
    readonly Engine engine;

    public EngineTests()
    {
        Directory.CreateDirectory(Path.Combine(dir, "files", "Photos"));
        File.WriteAllText(Path.Combine(dir, "files", "invoice march.pdf"), "%PDF-1.4");
        File.WriteAllText(Path.Combine(dir, "files", "Photos", "beach trip.jpg"), "not really a picture");
        // An empty drives folder: the test never sees this computer's drives.
        Directory.CreateDirectory(Path.Combine(dir, "volumes"));
        engine = new Engine(Path.Combine(dir, "data", "index.db"), volumesDir: Path.Combine(dir, "volumes"));
    }

    [Fact]
    public void IndexesSearchesAndDescribes()
    {
        Assert.NotNull(Engine.FindEngine());
        engine.Start();
        var st = engine.Status();
        Assert.Equal(5, st.Protocol);
        Assert.True(st.NetworkDenied, "the engine runs without the network");
        var files = Path.Combine(dir, "files");
        engine.Index(files);
        var r = engine.Search("invoice");
        Assert.Contains(r.Hits, h => h.Name == "invoice march.pdf");
        var all = engine.Search("-kind:folder", sort: "name");
        Assert.Equal(new[] { "beach trip.jpg", "invoice march.pdf" }, all.Hits.Select(h => h.Name).ToArray());
        var d = engine.Details(all.Hits[1].Path);
        Assert.Equal("invoice march.pdf", d.Name);
        Assert.Empty(engine.Drives());
        var kinds = engine.Refine("-kind:folder").First(g => g.Id == "kind");
        Assert.Contains(kinds.Options, o => o.Token == "kind:image" && o.Count == 1);
    }

    [Fact]
    public void AnEngineErrorIsReadable()
    {
        engine.Start();
        var e = Assert.Throws<EngineException>(() => engine.Search("x", sort: "nonsense"));
        Assert.False(string.IsNullOrEmpty(e.Message));
    }

    public void Dispose()
    {
        engine.Dispose();
        try { Directory.Delete(dir, true); } catch (IOException) { } catch (UnauthorizedAccessException) { }
    }
}

public sealed class FormatTests
{
    [Fact]
    public void SizesDatesAndPlaces()
    {
        Assert.Equal("31 KB", Format.Size(31_083));
        Assert.Equal("6 bytes", Format.Size(6));
        Assert.Equal("1.2 GB", Format.Size(1_234_000_000));
        var now = new DateTime(2026, 12, 25, 10, 0, 0);
        var today = new DateTimeOffset(new DateTime(2026, 12, 25, 6, 25, 0)).ToUnixTimeSeconds();
        Assert.Equal("Today 06:25", Format.Date(today, now));
        var old = new DateTimeOffset(new DateTime(2026, 12, 14, 6, 25, 0)).ToUnixTimeSeconds();
        Assert.Equal("14/12/26 06:25", Format.Date(old, now));
        Assert.Equal("volume:\"cafe\"", Format.VolumeToken("Café"));
        Assert.Equal("583 GB of 994 GB used (59%)", Format.Used(994_000_000_000, 411_000_000_000));
    }

    [Fact]
    public void PathsAreHiddenInMessages()
    {
        foreach (var m in new[] { @"open C:\Users\sam\secret.jpg: denied", "read /Volumes/x/secret.mkv", @"at \\nas\share\secret.mov." })
            Assert.DoesNotContain("secret", Redact.Paths(m));
    }
}

public sealed class LibraryTests
{
    [Fact]
    public void BuildsTheQueryAsTheMacAppDoes()
    {
        var l = new Library();
        Assert.Equal("-kind:folder", l.Query());
        l.Text = "beach ";
        l.Place = new Place.OnDrive("Café");
        l.ToggleKind("kind:image");
        l.ToggleKind("kind:video");
        Assert.Equal("beach volume:\"cafe\" kind:image OR kind:video", l.Query());
        Assert.Equal("beach volume:\"cafe\"", l.QueryWithout("kind"));
        l.ToggleKind("kind:image");
        l.Text = "";
        l.Place = new Place.ThisPC();
        Assert.Equal("volume:local kind:video -kind:folder", l.Query());
        l.Toggle("camera", "camera:\"x100\"");
        l.GroupOrder = new() { "camera", "kind" };
        l.Exclude("ext", "ext:png");
        Assert.Equal("volume:local camera:\"x100\" kind:video -ext:png -kind:folder", l.Query());
        l.Toggle("ext", "ext:png");
        Assert.False(l.IsExcluded("ext:png"));
        Assert.True(l.HasFilters);
        l.ClearFilters();
        Assert.False(l.HasFilters);
        Assert.Equal("-kind:folder", l.Query());
    }
}
