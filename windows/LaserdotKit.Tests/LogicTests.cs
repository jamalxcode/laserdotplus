using System.Text.Json;
using LaserdotKit;
using Xunit;

// The Mac app's RefineLogicTests, ChoiceBandsTests, NameSenseTests and
// RevealPlanTests, ported.
public sealed class RefineLogicTests
{
    static RefineOption Opt(string token, bool selected = false, ulong count = 3) =>
        new() { Token = token, Label = token, Count = count, Selected = selected };

    static RefineGroup G(string id, string? family, params RefineOption[] o) => new() { Id = id, Family = family, Options = o.ToList() };

    [Fact]
    public void ChoosingAddsSwitchesAndRemoves()
    {
        var res = G("resolution", null, Opt("res:4k"), Opt("res:1440p"), Opt("res:1080p"));
        Assert.Equal("res:1440p mov", RefineLogic.Applying(Opt("res:1440p"), res, "mov"));
        var chosen = G("resolution", null, Opt("res:4k"), Opt("res:1440p", selected: true));
        Assert.Equal("res:4k mov a.count:>=1", RefineLogic.Applying(Opt("res:4k"), chosen, "mov res:1440p a.count:>=1"));
        Assert.Equal("mov a.count:>=1", RefineLogic.Applying(Opt("res:1440p", selected: true), chosen, "mov  res:1440p a.count:>=1"));
        Assert.Equal("orientation:portrait mov res:1440p", RefineLogic.Applying(Opt("orientation:portrait"), null, "mov res:1440p"));
        Assert.Equal("ext:pdf", RefineLogic.Applying(Opt("ext:pdf"), null, "  "));
    }

    [Fact]
    public void RemovingHandlesQuotedTokensAndCase()
    {
        Assert.Equal("trip gps:true", RefineLogic.Removing("camera:\"canon eos r5\"", "trip camera:\"canon eos r5\" gps:true"));
        Assert.Equal("mov", RefineLogic.Removing("RES:4K", "mov RES:4K"));
        Assert.Equal("mov res:4k", RefineLogic.Removing("res:8k", "mov res:4k"));
    }

    [Fact]
    public void ChoicesDecodeFromTheEngineWithAndWithoutSelected()
    {
        var json = """[{"id":"resolution","options":[{"token":"res:4k","label":"4K","count":3},{"token":"res:1080p","label":"1080p","count":0,"selected":true}]},{"id":"type","options":null}]""";
        var groups = JsonSerializer.Deserialize<List<RefineGroup>>(json, EngineClient.Json)!;
        Assert.False(groups[0].Options[0].Selected);
        Assert.True(groups[0].Options[1].Selected);
        Assert.Null(groups[0].Options[0].Key);
        Assert.Empty(groups[1].Options);
    }

    [Fact]
    public void BringingALeftOutChoiceBack()
    {
        var o = new RefineOption { Token = "-ext:pdf", Label = "PDF", Count = 0, Selected = true, Excluded = true };
        Assert.Equal("report", RefineLogic.Applying(o, null, "report -ext:pdf"));
        var json = """[{"id":"type","options":[{"token":"-ext:pdf","label":"PDF","count":0,"selected":true,"excluded":true}]}]""";
        Assert.True(JsonSerializer.Deserialize<List<RefineGroup>>(json, EngineClient.Json)![0].Options[0].Excluded);
    }

    [Fact]
    public void TechnicalGroupsWaitUnderMoreChoices()
    {
        var groups = new List<RefineGroup> { G("kind", "what", Opt("kind:video", count: 2)), G("software", "doc", Opt("software:x", count: 2), Opt("software:y", count: 2)) };
        var (shown, hidden) = RefineLogic.Compact(groups, expanded: false);
        Assert.Equal(new[] { "kind" }, shown.Select(g => g.Id));
        Assert.Equal(2, hidden);
        Assert.Equal(2, RefineLogic.Compact(groups, expanded: true).Shown.Count);
    }

    [Fact]
    public void ArrangedPutsWhatCanBeChosenFirst()
    {
        RefineOption O(string t, ulong n) => Opt(t, count: n);
        var groups = new List<RefineGroup>
        {
            G("kind", "what", O("video", 0), O("image", 5), O("doc", 2)),
            G("camera", "photo", O("canon", 0)),
            G("size", "file", O("small", 0)),
            G("modified", "file", O("today", 1)),
        };
        var a = RefineLogic.Arranged(groups);
        Assert.Equal(new[] { "kind", "modified", "size", "camera" }, a.Select(g => g.Id));
        Assert.Equal(new[] { "image", "doc", "video" }, a[0].Options.Select(o => o.Token));
    }

    [Fact]
    public void AWaitingDriveCountsAsChoosable()
    {
        var drive = new RefineOption { Token = "volume:\"x\"", Label = "X", Count = 0, Mount = "/v/X", State = "unindexed" };
        Assert.True(drive.IsWaitingDrive);
        var (shown, hidden) = RefineLogic.Compact(new[] { G("drive", "where", drive) }, expanded: false);
        Assert.Single(shown);
        Assert.Equal(0, hidden);
    }

    [Fact]
    public void GroupsFormBandsByFamily()
    {
        var o = Opt("x", count: 1);
        var groups = new List<RefineGroup>
        {
            G("drive", "where", o), G("folder", "where", o), G("kind", "what", o),
            G("size", "file", o), G("modified", "file", o), G("resolution", "picture", o),
        };
        var bands = RefineLogic.Bands(groups);
        Assert.Equal(new[] { "where", "what", "file", "picture" }, bands.Select(b => b.Family));
        Assert.Equal(new[] { "drive", "folder" }, bands[0].Groups.Select(g => g.Id));
        Assert.Equal(new[] { "size", "modified" }, bands[2].Groups.Select(g => g.Id));
    }

    [Fact]
    public void CompactHidesWhatDoesNotApplyAndCountsIt()
    {
        RefineOption O(string t, ulong n) => Opt(t, count: n);
        var groups = new List<RefineGroup>
        {
            G("folder", "where", O("a", 5), O("b", 0)),
            G("kind", "what", O("k", 3)),
            G("size", "file", O("s", 2)),
            G("resolution", "picture", O("8k", 1), O("4k", 9), O("1440p", 2), O("1080p", 20), O("720p", 7), O("sd", 3)),
            G("sound", "time", O("with", 4), O("none", 1)),
        };
        var (shown, hidden) = RefineLogic.Compact(groups, expanded: false);
        Assert.Equal(new[] { "folder", "kind", "size", "resolution" }, shown.Select(g => g.Id));
        Assert.Equal(new[] { "a" }, shown[0].Options.Select(o => o.Token));
        Assert.Equal(new[] { "4k", "1080p", "720p", "sd" }, shown[3].Options.Select(o => o.Token));
        Assert.Equal(1 + 2 + 2, hidden);
        var all = RefineLogic.Compact(groups, expanded: true);
        Assert.Equal(groups, all.Shown);
        Assert.Equal(0, all.Hidden);
    }
}

public sealed class NameSenseTests
{
    [Fact]
    public void UnclearNames()
    {
        foreach (var n in new[] { "IMG_1234.jpg", "VID_20240812_183011.mp4", "DSC00042.JPG", "untitled 3.pdf", "PXL_20230101_120000.jpg",
                     "8f14e45fceea167a5a36dedd4bea2543.mov", "20230814_101500.jpg", "Screenshot 2024-01-05 at 10.11.12.png",
                     "GOPR0042.MP4", "Copy of IMG_9.png" })
            Assert.True(NameSense.IsUnclear(n), n);
        foreach (var n in new[] { "rome trip.txt", "IMG_1234 Rome beach.jpg", "invoice-march.pdf", "Wedding speech.mp4", "beach trip.jpg" })
            Assert.False(NameSense.IsUnclear(n), n);
    }

    [Fact]
    public void SuggestedNames()
    {
        var rows = new Dictionary<string, string>
        {
            ["photo.taken"] = "14/08/23 15:04", ["photo.camera"] = "Apple iPhone 12 Pro",
            ["video.resolution"] = "1920 × 1080", ["general.duration"] = "0:42",
        };
        Assert.Equal("2023-08-14 Apple iPhone 12 Pro 1080p 0m42s.mp4", NameSense.Suggest("VID_0001.mp4", "video", rows));
        Assert.Equal("Canon-EOS.jpg", NameSense.Suggest("IMG_1.jpg", "image", new Dictionary<string, string> { ["photo.camera"] = "Canon/EOS" }));
        Assert.Equal("Fairuz - Live.mp3", NameSense.Suggest("track01.mp3", "audio", new Dictionary<string, string> { ["tags.artist"] = "Fairuz", ["tags.album"] = "Live" }));
        Assert.Equal("Why- Live.mp3", NameSense.Suggest("t.mp3", "audio", new Dictionary<string, string> { ["tags.title"] = "Why? Live" }));
    }

    [Fact]
    public void NoSuggestionWithoutRealDetails()
    {
        Assert.Equal("IMG_0001.png", NameSense.Suggest("IMG_0001.png", "image", new Dictionary<string, string> { ["image.size"] = "512 × 512" }));
        Assert.Equal("VID_2034.mp4", NameSense.Suggest("VID_2034.mp4", "video",
            new Dictionary<string, string> { ["video.resolution"] = "320 × 240", ["general.duration"] = "0:04" }));
    }

    [Fact]
    public void DetailsWithNullSectionsStillDecode()
    {
        var json = """{"path":"/a/IMG_1.png","name":"IMG_1.png","kind":"image","is_dir":false,"size":3,"modified":1700000000,"sections":null}""";
        var d = JsonSerializer.Deserialize<FileDetails>(json, EngineClient.Json)!;
        Assert.Empty(d.Sections);
        Assert.Null(d.SuggestedName());
    }
}

public sealed class RevealPlanTests
{
    [Fact]
    public void AFileInsideAPackageIsShownInItsOwnFolder()
    {
        var dir = Path.Combine(Path.GetTempPath(), "rp-" + Guid.NewGuid().ToString("N"));
        try
        {
            var media = Path.Combine(dir, "Notes", "Sheet.app", "Contents", "Media");
            Directory.CreateDirectory(media);
            var picture = Path.Combine(media, "Screenshot.png");
            File.WriteAllBytes(picture, new byte[] { 0 });
            var plain = Path.Combine(dir, "Notes", "plain.txt");
            File.WriteAllBytes(plain, new byte[] { 0 });
            static bool IsPackage(string d) => d.EndsWith(".app", StringComparison.OrdinalIgnoreCase) && Directory.Exists(d);

            Assert.Equal(new RevealPlan.Select(), RevealPlan.For(plain, IsPackage));
            var package = Path.Combine(dir, "Notes", "Sheet.app");
            Assert.Equal(new RevealPlan.InsidePackage(media, package), RevealPlan.For(picture, IsPackage));
            Assert.Null(RevealPlan.OutermostPackage(package, IsPackage));
            // File Explorer goes into any folder: no package test, no detour.
            Assert.Equal(new RevealPlan.Select(), RevealPlan.For(picture));
        }
        finally { Directory.Delete(dir, true); }
    }
}

public sealed class WireTests
{
    [Fact]
    public void ResultsDecodeLeniently()
    {
        var json = """{"total":1,"hits":[{"path":"/m/a.mkv","name":"a.mkv","kind":"video","is_dir":false,"size":5,"modified":1,"created":1,"width":3840,"height":2160,"typo":false,"media":{"duration_ms":3725000,"bitrate":null,"fps":23.976,"video_codec":"hevc","hdr":["hdr10"],"audio":["eac3 5.1 en","aac 2.0 fr"],"subtitles":null},"volume":null,"match":[[0,1]]}],"typo_fallback":false,"warnings":null,"elapsed_us":12}""";
        var r = JsonSerializer.Deserialize<SearchResults>(json, EngineClient.Json)!;
        Assert.Empty(r.Warnings);
        var h = r.Hits[0];
        Assert.Equal(new[] { "3840×2160", "hevc hdr10", "eac3 5.1 en +1", "1:02:05" }, h.Badges);
        Assert.Equal(new[] { (0, 1) }, h.MatchRanges);
        Assert.Empty(h.Media!.Subtitles);
    }

    [Fact]
    public void TaggedHitsKeepTheHitsFields()
    {
        var json = """[{"path":"/p/x.jpg","name":"x.jpg","kind":"image","is_dir":false,"size":1,"modified":0,"created":0,"width":null,"height":null,"typo":false,"media":null,"volume":"Archive","reason":"kind","detail":"image","own":"video"}]""";
        var t = JsonSerializer.Deserialize<List<TaggedHit>>(json, EngineClient.Json)![0];
        Assert.Equal(("x.jpg", "Archive", "kind", "video"), (t.Name, t.Volume, t.Reason, t.Own));
    }

    [Fact]
    public void RequestsCarryOnlyTheirFields()
    {
        var r = JsonSerializer.Serialize(new Request
        {
            Op = "cleanup_plan",
            Body = new CleanupRequest
            {
                Groups = { new CleanupGroup { Keep = { new CleanupItem { Path = "/a", Size = 1 } }, Remove = { new CleanupItem { Path = "/b", Size = 1 } }, Exact = true } },
                Dest = CleanupDest.ToFolder("/out"),
            },
        }, EngineClient.Json);
        Assert.Equal("""{"op":"cleanup_plan","request":{"groups":[{"keep":[{"path":"/a","size":1,"modified":0}],"remove":[{"path":"/b","size":1,"modified":0}],"exact":true}],"dest":{"to":"folder","folder":"/out"}}}""", r);
        Assert.Equal("""{"op":"dupes","options":{"scope":"x","min_size":1,"exact":true,"images":false,"videos":false,"image_distance":7,"video_distance":12,"duration_tolerance_ms":2000}}""",
            JsonSerializer.Serialize(new Request { Op = "dupes", Options = new DupeOptions { Scope = "x", Images = false, Videos = false } }, EngineClient.Json));
    }

    [Fact]
    public void ScalarOffsets()
    {
        var q = "🎵 kind:au";
        Assert.Equal(9, Scalars.Count(q));
        Assert.Equal(3, Scalars.ToUtf16(q, 2));
        Assert.Equal(2, Scalars.FromUtf16(q, 3));
        var s = new Suggestion { Insert = "kind:audio", Start = 2, End = 9 };
        Assert.Equal("🎵 kind:audio", s.ApplyTo(q));
    }

    [Fact]
    public void EngineErrorsSayWhatKind()
    {
        var e = JsonSerializer.Deserialize<RemoteError>("""{"message":"x","span":{"start":2,"end":4},"suggestion":"res:4k"}""", EngineClient.Json)!;
        Assert.True(new EngineException(e.Message, e).IsQueryError);
        Assert.Equal(2, e.Span!.Start);
        Assert.True(new EngineException("", new RemoteError { Code = "unsupported" }).IsUnsupported);
        Assert.True(new EngineException("", new RemoteError { Code = "drive_locked" }).IsLocked);
    }
}
