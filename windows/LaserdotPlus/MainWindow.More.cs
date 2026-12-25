using System.Diagnostics;
using System.Globalization;
using LaserdotKit;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Graphics.Imaging;
using static LaserdotPlus.Strings;

namespace LaserdotPlus;

/// The details panel's extras, as on the Mac: a photo's place with a short
/// Map ↗ link, a video's frames, what a folder holds, the related files,
/// Find Similar by…, the name the file's details suggest, and — with several
/// files chosen — what they have in common.
public sealed partial class MainWindow
{
    static readonly string[] SimilarWays = { "look", "shoot", "place", "length", "size", "name", "type" };

    partial void ShowMore(Hit h, int gen)
    {
        if (gen != detailsGen) return;
        if (h.IsDir) _ = FolderPart(h, gen);
        else
        {
            if (h.Kind == "video") _ = Filmstrip(h, gen);
            SimilarPart(h);
            _ = RenamePart(h, gen);
            _ = RelatedPart(h, gen);
        }
    }

    partial void ShowNothingChosen(int count)
    {
        if (count > 1) _ = CommonPart(detailsGen);
    }

    void PanelHeading(string text) =>
        details.Children.Add(new TextBlock { Text = text, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 12, 0, 0) });

    // MARK: map

    /// "29.37590, 47.97740" → Google Maps at that point; null when it is not a place.
    public static string? MapUrl(string value)
    {
        var parts = value.Split(',').Select(p => p.Trim()).ToArray();
        if (parts.Length != 2
            || !double.TryParse(parts[0], NumberStyles.Float, CultureInfo.InvariantCulture, out var lat)
            || !double.TryParse(parts[1], NumberStyles.Float, CultureInfo.InvariantCulture, out var lon)
            || Math.Abs(lat) > 90 || Math.Abs(lon) > 180) return null;
        return $"https://www.google.com/maps?q={parts[0]},{parts[1]}";
    }

    /// The link goes to the web browser only when clicked (the owner's
    /// request): the app itself makes no request.
    static void OpenInBrowser(string url)
    {
        try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); }
        catch (System.ComponentModel.Win32Exception) { }
    }

    /// A value row's own control: a place gets "Map ↗" beside it.
    FrameworkElement? MapLink(string key, string value)
    {
        if (key != "photo.location" || MapUrl(value) is not { } url) return null;
        var b = new HyperlinkButton { Content = "Map ↗", Padding = new Thickness(6, 0, 0, 0) };
        ToolTipService.SetToolTip(b, url);
        b.Click += (_, _) => OpenInBrowser(url);
        return b;
    }

    /// Where it was taken, at the top under the buttons: the place, three
    /// decimals (about 100 m), and Map ↗.
    void AddPlace(FileDetails d, FrameworkElement after)
    {
        var loc = d.Sections.SelectMany(s => s.Rows).FirstOrDefault(r => r.Key == "photo.location");
        if (loc == null || MapLink(loc.Key, loc.Value) is not { } link) return;
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 4 };
        row.Children.Add(new FontIcon { Glyph = "\uE707", FontSize = 14 });
        row.Children.Add(new TextBlock { Text = ShortPlace(loc.Value), VerticalAlignment = VerticalAlignment.Center, IsTextSelectionEnabled = true });
        row.Children.Add(link);
        var i = details.Children.IndexOf(after);
        details.Children.Insert(i < 0 ? details.Children.Count : i + 1, row);
        mapShown = true;
    }

    bool mapShown;
    public bool MapShown => mapShown;

    static string ShortPlace(string value)
    {
        var parts = value.Split(',').Select(p => double.TryParse(p.Trim(), NumberStyles.Float, CultureInfo.InvariantCulture, out var v) ? v : double.NaN).ToArray();
        return parts.Length == 2 && !parts.Any(double.IsNaN)
            ? string.Format(CultureInfo.InvariantCulture, "{0:0.000}, {1:0.000}", parts[0], parts[1]) : value;
    }

    // MARK: video frames

    /// Six frames, evenly spread, decoded by the app in memory (never the
    /// system's thumbnail cache).
    async Task Filmstrip(Hit h, int gen)
    {
        var secs = await Pictures.VideoSeconds(h.Path);
        if (gen != detailsGen || secs <= 0) return;
        PanelHeading(Get("details.frames") ?? "Frames");
        var strip = new GridView { SelectionMode = ListViewSelectionMode.None, IsItemClickEnabled = false };
        details.Children.Add(strip);
        var cancel = previewCancel?.Token ?? CancellationToken.None;
        for (var i = 0; i < 6; i++)
        {
            var at = secs * (i + 0.5) / 6;
            var image = new Image { Width = 92, Height = 52, Stretch = Microsoft.UI.Xaml.Media.Stretch.UniformToFill };
            ToolTipService.SetToolTip(image, TimeText(at));
            strip.Items.Add(image);
            var bmp = await Pictures.Load(h.Path, h.Kind, h.Size, h.Modified, 184, cancel, at);
            if (gen != detailsGen || cancel.IsCancellationRequested) return;
            if (bmp == null) continue;
            var src = new SoftwareBitmapSource();
            await src.SetBitmapAsync(SoftwareBitmap.Convert(bmp, BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied));
            image.Source = src;
            framesShown++;
        }
    }

    int framesShown;

    static string TimeText(double secs)
    {
        var t = TimeSpan.FromSeconds(secs);
        return t.TotalHours >= 1 ? t.ToString(@"h\:mm\:ss") : t.ToString(@"m\:ss");
    }

    // MARK: folder

    async Task FolderPart(Hit h, int gen)
    {
        var s = await Task.Run(() => engine.FolderSummary(h.Path));
        if (gen != detailsGen || s == null) return;
        PanelHeading(L("summary.folder.title"));
        var holds = s.Folders == 0
            ? F("summary.folder.holdsFiles", Strings.Count((long)s.Files, "file"), Format.Size(s.Bytes))
            : F("summary.folder.holds", Strings.Count((long)s.Files, "file"), Strings.Count((long)s.Folders, "folder"), Format.Size(s.Bytes));
        details.Children.Add(new TextBlock { Text = holds, TextWrapping = TextWrapping.Wrap });
        if (s.Oldest > 0 && s.Newest > 0)
            details.Children.Add(new TextBlock { Text = F("summary.folder.dates", Format.Date(s.Oldest), Format.Date(s.Newest)), Opacity = 0.7, TextWrapping = TextWrapping.Wrap });
        if (s.Kinds.Count > 0)
            details.Children.Add(new TextBlock
            {
                Text = string.Join(" · ", s.Kinds.Take(5).Select(k => $"{KindText(k.Kind)} {k.Count:N0}")),
                TextWrapping = TextWrapping.Wrap,
            });
        if (s.Top.Count > 0)
        {
            PanelHeading(L("summary.folder.top"));
            foreach (var t in s.Top.Take(5))
                details.Children.Add(new TextBlock { Text = $"{t.Value}  ·  {t.Count:N0}", Opacity = 0.8, TextWrapping = TextWrapping.Wrap });
        }
        if (s.Biggest.Count > 0)
        {
            PanelHeading(L("summary.folder.biggest"));
            foreach (var b in s.Biggest.Take(5)) details.Children.Add(FileLink(b, Format.Size(b.Size)));
        }
        folderShown = true;
    }

    bool folderShown;

    /// A file in the panel: its name opens its details here.
    HyperlinkButton FileLink(Hit h, string? note = null)
    {
        var panel = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        panel.Children.Add(new FontIcon { Glyph = FileViews.Glyph(h.Kind, h.IsDir), FontSize = 14 });
        panel.Children.Add(new TextBlock { Text = h.Name, TextTrimming = TextTrimming.CharacterEllipsis, MaxWidth = 200 });
        if (note != null) panel.Children.Add(new TextBlock { Text = note, Opacity = 0.65 });
        var b = new HyperlinkButton { Content = panel, Padding = new Thickness(0, 2, 0, 2) };
        ToolTipService.SetToolTip(b, h.Path);
        b.Click += (_, _) => ShowDetails(h);
        return b;
    }

    // MARK: related

    async Task RelatedPart(Hit h, int gen)
    {
        var related = await Task.Run(() => engine.Related(h.Path));
        if (gen != detailsGen || related.Count == 0) return;
        PanelHeading(L("related.title"));
        foreach (var group in related.GroupBy(r => r.Reason).Take(5))
        {
            details.Children.Add(new TextBlock { Text = Get("related." + group.Key) ?? group.Key, Opacity = 0.65, FontSize = 12 });
            foreach (var r in group.Take(4)) details.Children.Add(FileLink(r, string.IsNullOrEmpty(r.Detail) ? null : r.Detail));
        }
        relatedShown = related.Count;
    }

    int relatedShown;

    // MARK: find similar

    void SimilarPart(Hit h)
    {
        var menu = new MenuFlyout();
        foreach (var by in SimilarWays)
        {
            if (by == "look" && h.Kind != "image") continue;
            if ((by == "shoot" || by == "place") && h.Kind != "image" && h.Kind != "video") continue;
            if (by == "length" && h.Kind != "video" && h.Kind != "audio") continue;
            var item = new MenuFlyoutItem { Text = L("similar.by." + by) };
            var way = by;
            item.Click += (_, _) => _ = FindSimilarBy(h, way);
            menu.Items.Add(item);
        }
        var b = new DropDownButton { Content = L("action.similar"), Flyout = menu, Margin = new Thickness(0, 8, 0, 0) };
        details.Children.Add(b);
    }

    async Task FindSimilarBy(Hit h, string by)
    {
        if (by == "look")
        {
            await LooksLike(h);
            return;
        }
        var (q, error) = await Task.Run(() =>
        {
            try { return (engine.SimilarBy(h.Path, by), (string?)null); }
            catch (EngineException e) { return ((string?)null, e.Message); }
        });
        if (q == null)
        {
            ShowBanner(L("similar.by." + by), error ?? "", InfoBarSeverity.Informational);
            return;
        }
        lib.Filters.Clear();
        lib.Excluded.Clear();
        SetSearchText(q);
        Search(keepSelection: false);
    }

    /// Pictures that look like this one: compared a batch at a time; the
    /// panel lists them as they are found.
    async Task LooksLike(Hit h)
    {
        var gen = detailsGen;
        PanelHeading(F("looks.title", h.Name));
        var status = new TextBlock { Text = L("looks.comparing"), Opacity = 0.7 };
        details.Children.Add(status);
        var list = new StackPanel { Spacing = 2 };
        details.Children.Add(list);
        var place = lib.Place.Token ?? "";
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        for (var round = 0; round < 20; round++)
        {
            Looks? looks;
            try { looks = await Task.Run(() => engine.LooksLike(h.Path, place)); }
            catch (EngineException e) { status.Text = e.Message; return; }
            if (gen != detailsGen) return;
            foreach (var x in looks.Hits.Where(x => seen.Add(x.Path))) list.Children.Add(FileLink(x));
            status.Text = F("looks.checked", (long)looks.Checked, (long)looks.Total);
            if (looks.Done) break;
        }
        if (seen.Count == 0) status.Text = L("looks.none");
    }

    // MARK: rename

    /// The name the file's details suggest ("2023-08-14 Apple iPhone 12 Pro
    /// 1080p 0m42s.mp4"), only for a name that doesn't say what it is.
    async Task RenamePart(Hit h, int gen)
    {
        if (!NameSense.IsUnclear(h.Name)) return;
        var d = await Task.Run(() => { try { return engine.Details(h.Path); } catch (EngineException) { return null; } });
        if (gen != detailsGen || d?.SuggestedName() is not { } name) return;
        var b = new Button { Content = F("sweep.renameTo", name).Replace("  R", ""), Margin = new Thickness(0, 8, 0, 0) };
        ToolTipService.SetToolTip(b, L("sweep.rename.help"));
        b.Click += (_, _) => _ = Rename(h, name);
        details.Children.Add(b);
        renameOffered = name;
    }

    string? renameOffered;

    async Task Rename(Hit h, string name)
    {
        var dir = Path.GetDirectoryName(h.Path) ?? "";
        var to = Path.Combine(dir, name);
        var error = await Task.Run(() =>
        {
            try
            {
                if (File.Exists(to) || Directory.Exists(to)) return "A file with that name is already there.";
                File.Move(h.Path, to);
                return null;
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { return Redact.Paths(e.Message); }
        });
        if (error != null)
        {
            ShowBanner(L("action.rename").TrimEnd('…'), error, InfoBarSeverity.Warning);
            return;
        }
        undo = async () =>
        {
            var back = await Task.Run(() =>
            {
                try
                {
                    if (File.Exists(h.Path)) return false;
                    File.Move(to, h.Path);
                    return true;
                }
                catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { return false; }
            });
            ShowBanner(back ? h.Name : L("notice.restore.gone"), "", back ? InfoBarSeverity.Success : InfoBarSeverity.Warning);
            Search();
        };
        ShowBanner(F("notice.renamed", name), "", InfoBarSeverity.Success, action: (L("action.undo"), () => _ = Undo()));
        Search();
    }

    // MARK: in common

    /// Several files chosen: what they all share, each one ticked; Show Files
    /// finds every file that shares the ticked ones.
    async Task CommonPart(int gen)
    {
        var paths = Selected().Take(1000).Select(h => h.Path).ToList();
        var n = views.Current.SelectedItems.Count;
        List<SharedFact> facts;
        try { facts = await Task.Run(() => engine.Common(paths)); }
        catch (EngineException) { return; }
        if (gen != detailsGen) return;
        PanelHeading(F("common.title", n));
        if (facts.Count == 0)
        {
            details.Children.Add(new TextBlock { Text = L("common.none"), Opacity = 0.7, TextWrapping = TextWrapping.Wrap });
            commonShown = 0;
            return;
        }
        details.Children.Add(new TextBlock { Text = L("common.help"), Opacity = 0.7, TextWrapping = TextWrapping.Wrap });
        var boxes = new List<(CheckBox Box, SharedFact Fact)>();
        foreach (var f in facts)
        {
            var box = new CheckBox { Content = $"{Get("common.field." + f.Field) ?? f.Field}: {f.Value}", IsChecked = true };
            boxes.Add((box, f));
            details.Children.Add(box);
        }
        var show = new Button { Content = L("common.show"), Style = (Style)Application.Current.Resources["AccentButtonStyle"] };
        show.Click += (_, _) =>
        {
            var tokens = boxes.Where(b => b.Box.IsChecked == true).Select(b => b.Fact.Token).ToList();
            if (tokens.Count == 0)
            {
                ShowBanner(L("common.nothingChosen"), "", InfoBarSeverity.Informational);
                return;
            }
            lib.Filters.Clear();
            lib.Excluded.Clear();
            lib.Place = new Place.Everywhere();
            RebuildSidebar();
            SetSearchText(string.Join(" ", tokens));
            Search(keepSelection: false);
        };
        details.Children.Add(show);
        commonShown = facts.Count;
    }

    int commonShown = -1;

    // The self-test reads these.
    public int FramesShown => framesShown;
    public bool FolderShown => folderShown;
    public int RelatedShown => relatedShown;
    public int CommonShown => commonShown;
    public string? RenameOffered => renameOffered;
}
