using System.Text.Json;
using LaserdotKit;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Graphics.Imaging;

namespace LaserdotPlus;

/// The self-test (LASERDOT_SELFTEST=<out dir>, LASERDOT_SELFTEST_FOLDER=<files>,
/// its own LASERDOT_DB and an empty LASERDOT_VOLUMES): drives the real
/// window — indexes the folder, searches, chooses, switches views, asks for
/// suggestions and help — takes screenshots and writes report.json, then
/// quits. CI judges the report (windows/check-selftest.py) and prints the
/// screenshots only when nothing outside the test folder was shown.
sealed class SelfTest
{
    readonly MainWindow w;
    readonly string outDir;
    readonly Dictionary<string, object?> report = new();
    int outside;
    string root = "";

    public SelfTest(MainWindow window, string outDir)
    {
        w = window;
        this.outDir = outDir;
        Directory.CreateDirectory(outDir);
    }

    /// The results' names — only those inside the test folder. A result from
    /// anywhere else is counted, never named (the report is printed in CI).
    List<string> Names() => Names(w.Hits);

    List<string> Names(IEnumerable<Hit> hits)
    {
        var all = hits.ToList();
        var inside = all.Where(h => h.Path.StartsWith(root, StringComparison.OrdinalIgnoreCase)).ToList();
        outside += all.Count - inside.Count;
        return inside.Select(h => h.Name).OrderBy(n => n, StringComparer.Ordinal).ToList();
    }

    static Task Wait(Action<Action> subscribe, Action<Action> unsubscribe, Action start, int ms = 10_000)
    {
        var done = new TaskCompletionSource();
        void Once() { unsubscribe(Once); done.TrySetResult(); }
        subscribe(Once);
        start();
        return Task.WhenAny(done.Task, Task.Delay(ms));
    }

    Task Searched() => Wait(a => w.SearchDone += a, a => w.SearchDone -= a, () => w.Search(keepSelection: false));

    async Task Settle(int ms = 700) => await Task.Delay(ms);

    public async Task Run()
    {
        try
        {
            var folder = Environment.GetEnvironmentVariable("LASERDOT_SELFTEST_FOLDER") ?? throw new InvalidOperationException("LASERDOT_SELFTEST_FOLDER is not set");
            root = Path.GetFullPath(folder).TrimEnd('\\') + "\\";
            var engine = w.EngineForTest;
            var st = await Task.Run(engine.Status);
            report["network_denied"] = st.NetworkDenied;
            report["protocol"] = st.Protocol;
            await Task.Run(() => engine.Index(folder));
            // The media details are read after the walk: wait for them.
            await Task.Delay(1500);

            // Everything, as a list.
            await Searched();
            await Settle(1200);
            report["all_names"] = Names();
            report["list_width"] = Math.Round(w.ListWidth);
            report["menus"] = w.MenuTitles();
            await Shot("list");

            // Typing: suggestions with counts.
            report["suggestions"] = await w.SuggestForTest("kind:vi");
            w.TypeForTest("invoice");
            await Searched();
            report["search_invoice"] = Names();

            // Nothing found: what to leave out.
            w.TypeForTest("invoice zzqqxx");
            await Searched();
            await Settle(1500);
            report["relax_links"] = w.EmptyHelpLinks();
            await Shot("nothing");

            // A kind: only the picture; the grid shows its picture.
            w.TypeForTest("");
            w.LibraryForTest.ToggleKind("kind:image");
            await Searched();
            await Settle();
            report["images"] = Names();
            w.SetViewForTest("grid");
            w.LibraryForTest.Filters.Clear();
            await Searched();
            await Settle(3000);
            report["grid_pictures"] = w.PicturesShown();
            await Shot("grid");
            w.SetViewForTest("list");

            // A file chosen: its details, with links.
            w.TypeForTest("");
            await Searched();
            await Settle();
            w.SelectByName("holiday.mp4");
            await Wait(a => w.DetailsDone += a, a => w.DetailsDone -= a, () => { });
            await Settle(2500);
            report["texts"] = w.VisibleTexts();
            report["detail_links"] = w.DetailLinks();
            await Shot("details");

            // Part 2: a video's frames, a photo's place, a folder, what
            // several files share.
            await Settle(2000);
            report["frames"] = w.FramesShown;
            report["similar_menu"] = w.VisibleTexts().Contains(Strings.L("action.similar"));
            report["rename_offered"] = w.RenameOffered != null;
            w.SelectByName("beach trip.jpg");
            await Wait(a => w.DetailsDone += a, a => w.DetailsDone -= a, () => { });
            await Settle(1500);
            report["map"] = w.MapShown;
            await Shot("photo");
            w.SelectByNames("beach trip.jpg", "holiday.mp4", "song.mp3");
            await Settle(2500);
            report["common"] = w.CommonShown;
            await Shot("common");
            w.TypeForTest("kind:folder");
            await Searched();
            await Settle();
            w.SelectByName("Videos");
            await Settle(2500);
            report["folder"] = w.FolderShown;
            await Shot("folder");
            w.TypeForTest("");
            await Searched();
            await Settle();

            // Select All.
            await w.SelectAll();
            report["selected_all"] = w.SelectedCount;

            await CleanUp(folder);

            report["picture_error"] = Pictures.LastError ?? "";
            report["runtime"] = System.Runtime.InteropServices.RuntimeInformation.FrameworkDescription;
            report["windows"] = Environment.OSVersion.VersionString;
            report["pictures_started"] = Pictures.Started;
            report["pictures_decoded"] = Pictures.Decoded;
            report["drives"] = (await Task.Run(engine.Drives)).Count;
            // Tools ▸ Check for Updates… is there (the helper is bundled), and
            // this copy knows its version (the update compares it).
            report["updates_menu"] = w.OffersUpdates;
            report["version"] = MainWindow.CurrentVersion;
            report["outside"] = outside;
            report["ok"] = true;
        }
        catch (Exception e)
        {
            report["ok"] = false;
            report["error"] = e.GetType().Name + ": " + Redact.Paths(e.Message);
        }
        File.WriteAllText(Path.Combine(outDir, "report.json"), JsonSerializer.Serialize(report, new JsonSerializerOptions { WriteIndented = true }));
        w.Close();
    }

    /// Clean Up: a copy, junk and a broken video are made in the test folder,
    /// found, and the copy goes to the Recycle Bin and comes back (Ctrl+Z).
    async Task CleanUp(string folder)
    {
        var clean = Path.Combine(folder, "Clean");
        Directory.CreateDirectory(clean);
        var original = Path.Combine(folder, "Photos", "beach trip.jpg");
        var copy = Path.Combine(clean, "beach copy.jpg");
        File.Copy(original, copy, true);
        File.WriteAllBytes(Path.Combine(clean, "Thumbs.db"), new byte[64]);
        File.WriteAllBytes(Path.Combine(clean, "empty.txt"), Array.Empty<byte>());
        File.WriteAllBytes(Path.Combine(clean, "broken.mp4"), new byte[2000]);
        await Task.Run(() => w.EngineForTest.Index(folder));
        await Task.Delay(1500);

        var cw = w.OpenCleanUp();
        cw.SelfTesting = true;
        cw.SetPresetForTest("everything");
        await cw.FindDuplicates();
        report["dupe_groups"] = cw.DupeGroups;
        Inside(cw.ListedNames("duplicates"));
        await Settle();
        await Shot("cleanup", cw.RootElement);
        await cw.TrashCopiesForTest();
        var left = new[] { original, copy }.Count(File.Exists);
        report["dupes_moved"] = cw.LastMoved;
        report["dupes_left"] = left;
        await w.UndoLast();
        await Task.Delay(1000);
        report["undo_restored"] = File.Exists(original) && File.Exists(copy);

        cw.Show("junk");
        await cw.FindJunk();
        report["junk"] = cw.Listed("junk");
        Inside(cw.ListedNames("junk"));
        await Settle();
        await Shot("junk", cw.RootElement);
        cw.Show("broken");
        await cw.FindBroken();
        report["broken"] = cw.Listed("broken");
        Inside(cw.ListedNames("broken"));
        foreach (var tab in new[] { "bigOld", "odd", "unclear" })
        {
            cw.Show(tab);
            await (tab switch { "bigOld" => cw.FindBigOld(), "odd" => cw.FindOdd(), _ => cw.FindUnclear() });
            report["listed_" + tab] = cw.Listed(tab);
        }
        cw.Close();
    }

    /// Paths a Clean Up list showed: any outside the test folder is counted.
    void Inside(IEnumerable<string> paths) =>
        outside += paths.Count(p => !p.StartsWith(root, StringComparison.OrdinalIgnoreCase));

    Task Shot(string name) => Shot(name, w.RootElement);

    async Task Shot(string name, UIElement element)
    {
        try
        {
            var r = new RenderTargetBitmap();
            await r.RenderAsync(element);
            var pixels = await r.GetPixelsAsync();
            using var file = File.Create(Path.Combine(outDir, name + ".png"));
            using var stream = file.AsRandomAccessStream();
            var enc = await BitmapEncoder.CreateAsync(BitmapEncoder.PngEncoderId, stream);
            enc.SetPixelData(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied, (uint)r.PixelWidth, (uint)r.PixelHeight, 96, 96,
                System.Runtime.InteropServices.WindowsRuntime.WindowsRuntimeBufferExtensions.ToArray(pixels));
            await enc.FlushAsync();
            report["shot_" + name] = true;
        }
        catch (Exception e)
        {
            report["shot_" + name] = Redact.Paths(e.Message);
        }
    }
}

/// What the self-test reads from the window.
public sealed partial class MainWindow
{
    static IEnumerable<DependencyObject> Tree(DependencyObject o)
    {
        yield return o;
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(o); i++)
            foreach (var c in Tree(VisualTreeHelper.GetChild(o, i))) yield return c;
    }

    static string TextOf(object? content) => content switch
    {
        string s => s,
        TextBlock t => t.Text,
        Panel p => string.Join(" ", p.Children.OfType<TextBlock>().Select(t => t.Text)),
        _ => "",
    };

    /// The words in the kinds, the menus and the details panel.
    public List<string> VisibleTexts() =>
        new DependencyObject[] { kindRow, menuRow, details }.SelectMany(Tree).OfType<TextBlock>().Select(t => t.Text).Where(t => t.Length > 0).ToList();

    public List<string> MenuTitles() => menuRow.Children.OfType<DropDownButton>().Select(b => TextOf(b.Content)).ToList();

    public int EmptyHelpLinks() => emptyHelp.Visibility == Visibility.Visible ? emptyHelp.Children.OfType<HyperlinkButton>().Count() : -1;

    public int DetailLinks() => Tree(details).OfType<HyperlinkButton>().Count();

    public int PicturesShown() => Tree(views.Grid).OfType<Image>().Count(i => i.Source != null);

    public int SelectedCount => views.Current.SelectedItems.Count;

    public void SelectByName(string name)
    {
        var h = results.FirstOrDefault(x => x.Name == name);
        if (h == null) return;
        views.Current.SelectedItems.Clear();
        views.Current.SelectedItems.Add(h);
    }

    public void TypeForTest(string text) => SetSearchText(text);

    public void SelectByNames(params string[] names)
    {
        views.Current.SelectedItems.Clear();
        foreach (var h in results.Where(x => names.Contains(x.Name))) views.Current.SelectedItems.Add(h);
    }

    public async Task<int> SuggestForTest(string text)
    {
        SetSearchText(text);
        LoadSuggestions();
        for (var i = 0; i < 30 && suggestions.Count == 0; i++) await Task.Delay(100);
        var n = suggestions.Count;
        SetSearchText("");
        searchBox.IsSuggestionListOpen = false;
        return n;
    }
}
