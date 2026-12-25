using LaserdotKit;
using Microsoft.UI;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using VirtualKey = Windows.System.VirtualKey;

namespace LaserdotPlus;

/// The window: places and drives on the left, search and the files in the
/// middle, the chosen file's details on the right, a status bar below.
/// Rule: the window never waits on a disk — every call to the engine and
/// every file read runs off the UI thread.
public sealed partial class MainWindow : Window
{
    readonly Engine engine;
    readonly Library lib = new();
    readonly SelfTest? selfTest;

    // State shown by the window.
    List<Hit> hits = new();
    ulong total;
    List<Drive> drives = new();
    List<RefineGroup> kindGroups = new();
    ulong lastChanges;
    int generation;
    bool engineReady;
    readonly HashSet<string> indexingAsked = new();
    string? thisPCText;
    double thisPCUsed;

    // Controls.
    readonly Grid root = new();
    readonly StackPanel sidebar = new() { Spacing = 2, Padding = new Thickness(12, 12, 12, 12) };
    readonly TextBox searchBox = new() { PlaceholderText = "Search names, or try: 4K videos, photos from 2024" };
    readonly StackPanel kindRow = new() { Orientation = Orientation.Horizontal, Spacing = 8 };
    readonly ComboBox sortBox = new() { MinWidth = 180 };
    readonly ListView list = new() { SelectionMode = ListViewSelectionMode.Extended };
    readonly StackPanel details = new() { Spacing = 8, Padding = new Thickness(16) };
    readonly Image preview = new() { MaxHeight = 220, Stretch = Stretch.Uniform, HorizontalAlignment = HorizontalAlignment.Left };
    readonly TextBlock countText = new() { VerticalAlignment = VerticalAlignment.Center };
    readonly TextBlock pathText = new() { VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis, Opacity = 0.7 };
    readonly InfoBar banner = new() { IsClosable = true, Margin = new Thickness(12, 8, 12, 0) };
    readonly DispatcherQueueTimer poll;
    readonly DispatcherQueueTimer typing;

    public MainWindow()
    {
        Title = "Laserdot+";
        SystemBackdrop = new MicaBackdrop();
        FitToScreen(1360, 860);
        var testDir = Environment.GetEnvironmentVariable("LASERDOT_SELFTEST");
        var db = Environment.GetEnvironmentVariable("LASERDOT_DB");
        string? volumes = null;
        if (!string.IsNullOrEmpty(testDir))
        {
            // The self-test only runs on its own index and its own (empty)
            // drives folder: it must never read this PC's files or drives.
            volumes = Environment.GetEnvironmentVariable("LASERDOT_VOLUMES");
            if (string.IsNullOrEmpty(db) || string.IsNullOrEmpty(volumes))
                throw new InvalidOperationException("the self-test needs LASERDOT_DB and LASERDOT_VOLUMES");
            selfTest = new SelfTest(this, testDir);
        }
        engine = new Engine(string.IsNullOrEmpty(db) ? Engine.DefaultDbPath() : db, volumesDir: volumes);
        Build();
        poll = DispatcherQueue.CreateTimer();
        poll.Interval = TimeSpan.FromSeconds(3);
        poll.Tick += (_, _) => Poll();
        typing = DispatcherQueue.CreateTimer();
        typing.Interval = TimeSpan.FromMilliseconds(150);
        typing.IsRepeating = false;
        typing.Tick += (_, _) => Search();
        Closed += (_, _) => { poll.Stop(); engine.Dispose(); };
        _ = StartEngine();
    }

    // MARK: layout

    [System.Runtime.InteropServices.DllImport("user32.dll")]
    static extern uint GetDpiForWindow(IntPtr hwnd);

    /// Resize takes screen pixels: the size in points is scaled by the
    /// display's scale (200% on most laptops), then kept inside the screen.
    void FitToScreen(double width, double height)
    {
        var dpi = GetDpiForWindow(WinRT.Interop.WindowNative.GetWindowHandle(this));
        var scale = dpi > 0 ? dpi / 96.0 : 1.0;
        var area = Microsoft.UI.Windowing.DisplayArea.GetFromWindowId(AppWindow.Id, Microsoft.UI.Windowing.DisplayAreaFallback.Nearest).WorkArea;
        var w = (int)Math.Min(width * scale, area.Width * 0.95);
        var h = (int)Math.Min(height * scale, area.Height * 0.95);
        AppWindow.MoveAndResize(new Windows.Graphics.RectInt32(area.X + (area.Width - w) / 2, area.Y + (area.Height - h) / 2, w, h));
    }

    readonly ColumnDefinition sideColumn = new() { Width = new GridLength(270) };
    readonly ColumnDefinition detailsColumn = new() { Width = new GridLength(340) };
    ScrollViewer? detailsPanel;

    /// The files always keep room: on a narrow window the details panel goes
    /// first, then the sidebar narrows.
    void Adapt(double width)
    {
        var showDetails = width >= 1000;
        detailsColumn.Width = new GridLength(showDetails ? 340 : 0);
        if (detailsPanel != null) detailsPanel.Visibility = showDetails ? Visibility.Visible : Visibility.Collapsed;
        sideColumn.Width = new GridLength(width >= 760 ? 270 : 200);
    }

    public double ListWidth => list.ActualWidth;

    /// The words on screen in the kind row and the details panel (self-test:
    /// the kinds are named, the details' labels are words, not keys).
    public List<string> VisibleTexts()
    {
        var all = new List<string>();
        void Walk(DependencyObject o)
        {
            if (o is TextBlock t && !string.IsNullOrEmpty(t.Text)) all.Add(t.Text);
            for (var i = 0; i < VisualTreeHelper.GetChildrenCount(o); i++) Walk(VisualTreeHelper.GetChild(o, i));
        }
        Walk(kindRow);
        Walk(details);
        return all;
    }

    void Build()
    {
        root.ColumnDefinitions.Add(sideColumn);
        root.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star), MinWidth = 360 });
        root.ColumnDefinitions.Add(detailsColumn);
        root.SizeChanged += (_, e) => Adapt(e.NewSize.Width);
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(40) });

        var side = new ScrollViewer { Content = sidebar };
        root.Children.Add(side);

        var middle = new Grid { Padding = new Thickness(12, 12, 12, 0), RowSpacing = 10 };
        for (var i = 0; i < 5; i++)
            middle.RowDefinitions.Add(new RowDefinition { Height = i == 4 ? new GridLength(1, GridUnitType.Star) : GridLength.Auto });
        searchBox.TextChanged += (_, _) => { lib.Text = searchBox.Text; typing.Stop(); typing.Start(); };
        Grid.SetRow(banner, 0);
        middle.Children.Add(banner);
        Grid.SetRow(searchBox, 1);
        middle.Children.Add(searchBox);
        var kinds = new ScrollViewer { Content = kindRow, HorizontalScrollBarVisibility = ScrollBarVisibility.Auto, VerticalScrollBarVisibility = ScrollBarVisibility.Disabled };
        Grid.SetRow(kinds, 2);
        middle.Children.Add(kinds);

        var bar = new Grid();
        bar.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        bar.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        foreach (var s in Library.Sorts) sortBox.Items.Add("Sort: " + s.Label);
        sortBox.SelectedIndex = 0;
        sortBox.SelectionChanged += (_, _) =>
        {
            var s = Library.Sorts[Math.Max(0, sortBox.SelectedIndex)];
            lib.Sort = s.Sort;
            lib.Reverse = s.Reverse;
            Search();
        };
        bar.Children.Add(sortBox);
        Grid.SetRow(bar, 3);
        middle.Children.Add(bar);

        var files = new Grid();
        files.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        files.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        var header = Row(null, "Name", "Size", "Modified", "Where", header: true);
        header.Padding = new Thickness(12, 4, 12, 4);
        files.Children.Add(header);
        var stretch = new Style(typeof(ListViewItem));
        stretch.Setters.Add(new Setter(Control.HorizontalContentAlignmentProperty, HorizontalAlignment.Stretch));
        list.ItemContainerStyle = stretch;
        list.SelectionChanged += (_, _) => SelectionChanged();
        list.DoubleTapped += (_, _) => OpenSelected();
        list.KeyDown += ListKeyDown;
        list.ContextFlyout = ContextMenu();
        Grid.SetRow(list, 1);
        files.Children.Add(list);
        Grid.SetRow(files, 4);
        middle.Children.Add(files);
        Grid.SetColumn(middle, 1);
        root.Children.Add(middle);

        var panel = new ScrollViewer { Content = details, Background = (Brush)Application.Current.Resources["LayerFillColorDefaultBrush"] };
        detailsPanel = panel;
        Grid.SetColumn(panel, 2);
        Grid.SetRowSpan(panel, 1);
        root.Children.Add(panel);

        var status = new Grid { Padding = new Thickness(16, 0, 16, 0), ColumnSpacing = 16 };
        status.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        status.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        status.Children.Add(countText);
        Grid.SetColumn(pathText, 1);
        status.Children.Add(pathText);
        Grid.SetRow(status, 1);
        Grid.SetColumnSpan(status, 3);
        root.Children.Add(status);

        Content = root;
        RebuildSidebar();
        ShowDetails(null);
    }

    static readonly FontFamily Icons = new("Segoe Fluent Icons,Segoe MDL2 Assets");

    static string Glyph(string kind, bool isDir) => isDir ? "\uE8B7" : kind switch
    {
        "video" => "\uE714",
        "image" => "\uEB9F",
        "audio" => "\uE8D6",
        "document" => "\uE8A5",
        "archive" => "\uF012",
        _ => "\uE7C3",
    };

    /// A row of the file list (or its header).
    static Grid Row(Hit? h, string name, string size, string modified, string where, bool header = false)
    {
        var g = new Grid { ColumnSpacing = 12, Tag = h };
        // Name and Where share the room (3:2); size and date are fixed.
        foreach (var w in new[] { 24.0, -3, 80, 120, -2 })
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = w < 0 ? new GridLength(-w, GridUnitType.Star) : new GridLength(w) });
        if (h != null)
            g.Children.Add(new FontIcon { Glyph = Glyph(h.Kind, h.IsDir), FontFamily = Icons, FontSize = 16 });
        var cells = new[] { name, size, modified, where };
        for (var i = 0; i < cells.Length; i++)
        {
            var t = new TextBlock
            {
                Text = cells[i],
                TextTrimming = TextTrimming.CharacterEllipsis,
                VerticalAlignment = VerticalAlignment.Center,
                Opacity = header || i == 0 ? 1 : 0.75,
                FontWeight = header ? FontWeights.SemiBold : FontWeights.Normal,
                TextAlignment = i == 1 ? TextAlignment.Right : TextAlignment.Left,
            };
            Grid.SetColumn(t, i + 1);
            g.Children.Add(t);
        }
        return g;
    }

    MenuFlyout ContextMenu()
    {
        var m = new MenuFlyout();
        void Add(string text, Action a)
        {
            var i = new MenuFlyoutItem { Text = text };
            i.Click += (_, _) => a();
            m.Items.Add(i);
        }
        Add("Open", OpenSelected);
        Add("Show in File Explorer", () => { if (Selected().FirstOrDefault() is { } h) Shell.ShowInExplorer(h.Path); });
        m.Items.Add(new MenuFlyoutSeparator());
        Add("Move to Recycle Bin", RecycleSelected);
        return m;
    }

    // MARK: sidebar

    void RebuildSidebar()
    {
        sidebar.Children.Clear();
        sidebar.Children.Add(Heading("Places"));
        sidebar.Children.Add(PlaceButton(new Place.Everywhere(), "\uE81E", "All Places", null, null, 0, false));
        sidebar.Children.Add(PlaceButton(new Place.ThisPC(), "\uE7F8", "This PC", null, thisPCText, thisPCUsed, false));
        sidebar.Children.Add(Heading("Connected Drives"));
        if (drives.Count == 0)
            sidebar.Children.Add(new TextBlock { Text = "Plug in a drive to see it here.", Opacity = 0.6, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(8, 0, 8, 0) });
        foreach (var d in drives)
        {
            var used = d.TotalBytes > 0 ? (double)(d.TotalBytes - Math.Min(d.FreeBytes, d.TotalBytes)) / d.TotalBytes : 0;
            var state = d.Indexing || indexingAsked.Contains(d.Mount) && !d.Complete ? "Indexing…"
                : d.State.State == "attached" ? "Indexed"
                : d.ReadOnly ? "Read-only" : d.State.State == "unindexed" ? "Not indexed" : d.State.State;
            sidebar.Children.Add(PlaceButton(new Place.OnDrive(d.Name), "\uEDA2", d.Name, state, Format.Used(d.TotalBytes, d.FreeBytes), used, used >= 0.9));
        }
    }

    static TextBlock Heading(string s) => new()
    {
        Text = s, FontWeight = FontWeights.SemiBold, Opacity = 0.6, Margin = new Thickness(8, 14, 8, 4),
    };

    Button PlaceButton(Place p, string glyph, string name, string? state, string? used, double fraction, bool full)
    {
        var chosen = lib.Place == p;
        var content = new Grid { ColumnSpacing = 10 };
        content.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        content.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        content.Children.Add(new FontIcon { Glyph = glyph, FontFamily = Icons, FontSize = 18, VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 2, 0, 0) });
        var text = new StackPanel { Spacing = 2 };
        var top = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        top.Children.Add(new TextBlock { Text = name, FontWeight = chosen ? FontWeights.SemiBold : FontWeights.Normal, TextTrimming = TextTrimming.CharacterEllipsis });
        if (state != null)
            top.Children.Add(new TextBlock { Text = state, FontSize = 12, Opacity = 0.65, VerticalAlignment = VerticalAlignment.Center });
        text.Children.Add(top);
        if (!string.IsNullOrEmpty(used))
        {
            text.Children.Add(new TextBlock { Text = used, FontSize = 12, Opacity = 0.7, TextWrapping = TextWrapping.Wrap });
            var bar = new ProgressBar { Maximum = 1, Value = fraction, Margin = new Thickness(0, 2, 0, 0) };
            if (full) bar.Foreground = new SolidColorBrush(Colors.Firebrick);
            text.Children.Add(bar);
        }
        Grid.SetColumn(text, 1);
        content.Children.Add(text);
        var b = new Button
        {
            Content = content,
            HorizontalAlignment = HorizontalAlignment.Stretch,
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
            Padding = new Thickness(8, 6, 8, 6),
            Background = chosen ? (Brush)Application.Current.Resources["SubtleFillColorSecondaryBrush"] : new SolidColorBrush(Colors.Transparent),
            BorderThickness = new Thickness(0),
        };
        b.Click += (_, _) => { lib.Place = p; RebuildSidebar(); Search(); };
        return b;
    }

    // MARK: kinds

    void RebuildKinds()
    {
        kindRow.Children.Clear();
        var kinds = kindGroups.FirstOrDefault(g => g.Id == "kind");
        if (kinds == null) return;
        foreach (var o in kinds.Options.Where(o => o.Count > 0 || lib.Kinds.Contains(o.Token)).Take(8))
        {
            var on = lib.Kinds.Contains(o.Token);
            var panel = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
            panel.Children.Add(new FontIcon { Glyph = Glyph(o.Token.Replace("kind:", ""), o.Token == "kind:folder"), FontFamily = Icons, FontSize = 14 });
            var label = (o.Key != null ? Strings.Get("refine." + o.Key) : null) ?? (o.Label.Length > 0 ? o.Label : KindName(o.Token.Replace("kind:", "")));
            panel.Children.Add(new TextBlock { Text = label });
            panel.Children.Add(new TextBlock { Text = o.Count.ToString("N0"), Opacity = 0.7 });
            var t = new ToggleButton { Content = panel, IsChecked = on, CornerRadius = new CornerRadius(14), Padding = new Thickness(12, 4, 12, 4) };
            var token = o.Token;
            t.Click += (_, _) => { lib.ToggleKind(token); Search(); };
            kindRow.Children.Add(t);
        }
        if (lib.Kinds.Count > 0)
        {
            var clear = new HyperlinkButton { Content = "Clear filters", VerticalAlignment = VerticalAlignment.Center };
            clear.Click += (_, _) => { lib.Kinds.Clear(); Search(); };
            kindRow.Children.Add(clear);
        }
    }

    // MARK: engine

    async Task StartEngine()
    {
        ShowBanner("Starting…", "", InfoBarSeverity.Informational);
        try
        {
            var roots = await Task.Run(() => { engine.Start(); return engine.Roots(); });
            engineReady = true;
            banner.IsOpen = false;
            _ = ReadThisPC();
            poll.Start();
            Poll();
            if (selfTest != null)
            {
                await selfTest.Run();
                return;
            }
            Search();
            if (roots.Count == 0) _ = IndexHome();
        }
        catch (EngineException e)
        {
            ShowBanner("Laserdot+ could not start its engine", e.Message, InfoBarSeverity.Error);
        }
    }

    /// The first time: this PC's user folder is indexed (AppData is left out).
    async Task IndexHome()
    {
        var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        ShowBanner("Reading your files…", "Search works already and gets more complete as it goes.", InfoBarSeverity.Informational);
        try
        {
            await Task.Run(() => engine.Index(home));
            banner.IsOpen = false;
        }
        catch (EngineException e)
        {
            ShowBanner("Could not read your files", e.Message, InfoBarSeverity.Warning);
        }
        Search();
    }

    async Task ReadThisPC()
    {
        var sys = Environment.GetEnvironmentVariable("SystemDrive") ?? "C:";
        var (text, used) = await Task.Run(() =>
        {
            try
            {
                var d = new DriveInfo(sys + "\\");
                var t = (ulong)d.TotalSize;
                var f = (ulong)d.AvailableFreeSpace;
                return (Format.Used(t, f), t > 0 ? (double)(t - f) / t : 0);
            }
            catch (IOException) { return ("", 0.0); }
        });
        thisPCText = text;
        thisPCUsed = used;
        RebuildSidebar();
    }

    /// Every 3 s: the drives, and whether anything changed (then search again).
    void Poll()
    {
        if (!engineReady) return;
        _ = Task.Run(() =>
        {
            try { return (engine.Status(), engine.Drives()); }
            catch (EngineException) { return ((Status?)null, (List<Drive>?)null); }
        }).ContinueWith(t =>
        {
            var (st, ds) = t.Result;
            DispatcherQueue.TryEnqueue(() =>
            {
                if (ds != null)
                {
                    drives = ds;
                    foreach (var d in ds.Where(d => d.State.State == "unindexed" && !d.ReadOnly && indexingAsked.Add(d.Mount)))
                    {
                        var mount = d.Mount;
                        _ = Task.Run(() => { try { engine.IndexDrive(mount); } catch (EngineException) { } });
                    }
                    RebuildSidebar();
                }
                if (st != null)
                {
                    if (st.Indexing is { } p && p.Total > 0 && !banner.IsOpen)
                        countText.Text = $"Indexing… {100 * p.Done / Math.Max(p.Total, 1)}%";
                    if (st.Changes != lastChanges)
                    {
                        lastChanges = st.Changes;
                        Search();
                    }
                }
            });
        });
    }

    /// Searches off the UI thread; an older answer arriving late is dropped.
    public void Search()
    {
        if (!engineReady) return;
        var gen = ++generation;
        var q = lib.Query();
        var counts = lib.QueryForKindCounts();
        var (sort, reverse) = (lib.Sort, lib.Reverse);
        _ = Task.Run(() =>
        {
            try { return (engine.Search(q, sort, reverse, 0, 500), engine.Refine(counts), (string?)null); }
            catch (EngineException e) { return ((SearchResults?)null, (List<RefineGroup>?)null, e.Message); }
        }).ContinueWith(t =>
        {
            var (r, groups, error) = t.Result;
            DispatcherQueue.TryEnqueue(() =>
            {
                if (gen != generation) return;
                if (r != null) Show(r);
                if (groups != null) { kindGroups = groups; RebuildKinds(); }
                if (error != null) countText.Text = error;
                SearchDone?.Invoke();
            });
        });
    }

    public event Action? SearchDone;

    void Show(SearchResults r)
    {
        var keep = Selected().Select(h => h.Path).ToHashSet();
        hits = r.Hits;
        total = r.Total;
        var rows = hits.Select(h => (object)Row(h, h.Name, h.IsDir ? "" : Format.Size(h.Size), Format.Date(h.Modified), Format.Where(h.Path))).ToList();
        list.ItemsSource = rows;
        for (var i = 0; i < hits.Count; i++)
            if (keep.Contains(hits[i].Path)) list.SelectedItems.Add(rows[i]);
        ulong bytes = 0;
        foreach (var h in hits) bytes += h.Size;
        countText.Text = (total == 1 ? "1 item" : $"{total:N0} items") + "   " + Format.Size(bytes);
    }

    // MARK: selection and actions

    public IEnumerable<Hit> Selected() => list.SelectedItems.OfType<Grid>().Select(g => g.Tag).OfType<Hit>();

    public void SelectFirst() { if (list.Items.Count > 0) list.SelectedIndex = 0; }

    public IReadOnlyList<Hit> Hits => hits;

    void SelectionChanged()
    {
        var chosen = Selected().ToList();
        pathText.Text = chosen.Count == 1 ? chosen[0].Path : "";
        ShowDetails(chosen.Count == 1 ? chosen[0] : null, chosen.Count);
    }

    void ListKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key == VirtualKey.Enter) { OpenSelected(); e.Handled = true; }
        else if (e.Key == VirtualKey.Delete) { RecycleSelected(); e.Handled = true; }
    }

    void OpenSelected()
    {
        foreach (var h in Selected().Take(10)) Shell.Open(h.Path);
    }

    void RecycleSelected()
    {
        var paths = Selected().Select(h => h.Path).ToList();
        if (paths.Count == 0) return;
        _ = Task.Run(() => Shell.Recycle(paths)).ContinueWith(t => DispatcherQueue.TryEnqueue(() =>
        {
            ShowBanner(t.Result ? (paths.Count == 1 ? "Moved to the Recycle Bin" : $"Moved {paths.Count} files to the Recycle Bin") : "Some files could not be moved",
                t.Result ? "Restore them from the Recycle Bin if you change your mind." : "", t.Result ? InfoBarSeverity.Success : InfoBarSeverity.Warning);
            Search();
        }));
    }

    void ShowBanner(string title, string message, InfoBarSeverity severity)
    {
        banner.Title = title;
        banner.Message = message;
        banner.Severity = severity;
        banner.IsOpen = true;
    }

    // MARK: details

    int detailsGen;

    void ShowDetails(Hit? h, int count = 0)
    {
        var gen = ++detailsGen;
        details.Children.Clear();
        preview.Source = null;
        if (h == null)
        {
            details.Children.Add(new TextBlock
            {
                Text = count > 1 ? $"{count} files chosen" : "Choose a file to see what it is.",
                Opacity = 0.7, TextWrapping = TextWrapping.Wrap,
            });
            return;
        }
        if (h.Kind == "image" && h.Size < 200_000_000) { details.Children.Add(preview); _ = LoadPreview(h, gen); }
        details.Children.Add(new TextBlock { Text = h.Name, FontSize = 18, FontWeight = FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap });
        details.Children.Add(new TextBlock { Text = (h.IsDir ? "Folder" : KindName(h.Kind)) + (h.IsDir ? "" : " · " + Format.Size(h.Size)), Opacity = 0.7 });
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        var open = new Button { Content = "Open" };
        open.Click += (_, _) => Shell.Open(h.Path);
        var show = new Button { Content = "Show in File Explorer" };
        show.Click += (_, _) => Shell.ShowInExplorer(h.Path);
        buttons.Children.Add(open);
        buttons.Children.Add(show);
        details.Children.Add(buttons);
        AddSection("Dates", new[] { ("Modified", Format.Date(h.Modified)), ("Created", Format.Date(h.Created)) });
        _ = Task.Run(() => { try { return engine.Details(h.Path); } catch (EngineException) { return null; } })
            .ContinueWith(t => DispatcherQueue.TryEnqueue(() =>
            {
                if (gen != detailsGen || t.Result == null) return;
                // As on the Mac: the engine's dates are shown once (ours, above).
                foreach (var s in t.Result.Sections.Where(s => s.Id != "dates"))
                    AddSection(SectionTitle(s.Id), s.Rows.Select(r => (KeyName(r.Key), r.Value == "yes" ? Strings.Get("details.yes") ?? "Yes" : r.Value)));
                AddSection("Where", new[] { ("Full path", h.Path) });
            }));
    }

    void AddSection(string title, IEnumerable<(string Key, string Value)> rows)
    {
        var list = rows.Where(r => !string.IsNullOrEmpty(r.Value)).ToList();
        if (list.Count == 0) return;
        details.Children.Add(new TextBlock { Text = title, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 10, 0, 0) });
        foreach (var (k, v) in list)
        {
            var g = new Grid { ColumnSpacing = 10 };
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(110) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            g.Children.Add(new TextBlock { Text = k, Opacity = 0.65, TextWrapping = TextWrapping.Wrap });
            var val = new TextBlock { Text = v, TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true };
            Grid.SetColumn(val, 1);
            g.Children.Add(val);
            details.Children.Add(g);
        }
    }

    static string KindName(string k) => k switch
    {
        "video" => "Video", "image" => "Picture", "audio" => "Music", "document" => "Document",
        "archive" => "Archive", "folder" => "Folder", _ => "File",
    };

    /// The engine's part titles, as the Mac app words them ("file" is the
    /// format: the file itself is described above).
    static string SectionTitle(string id)
    {
        var t = Strings.Get("details.section." + id) ?? (id.Length == 0 ? id : char.ToUpperInvariant(id[0]) + id[1..]);
        return t == (Strings.Get("details.fold.file") ?? "File") ? Strings.Get("details.fold.format") ?? "Format" : t;
    }

    static string KeyName(string k)
    {
        if (Strings.Get("details.key." + k) is { } s) return s;
        var last = k[(k.LastIndexOf('.') + 1)..].Replace('_', ' ');
        return last.Length == 0 ? k : char.ToUpperInvariant(last[0]) + last[1..];
    }

    /// A picture, decoded by the app at the panel's size, off the UI thread,
    /// in memory only (Windows' thumbnail cache would keep a copy on this PC).
    async Task LoadPreview(Hit h, int gen)
    {
        try
        {
            var bytes = await Task.Run(() =>
            {
                using var f = new FileStream(h.Path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
                using var m = new MemoryStream();
                f.CopyTo(m);
                return m.ToArray();
            });
            if (gen != detailsGen) return;
            using var stream = new Windows.Storage.Streams.InMemoryRandomAccessStream();
            await stream.WriteAsync(System.Runtime.InteropServices.WindowsRuntime.WindowsRuntimeBufferExtensions.AsBuffer(bytes));
            stream.Seek(0);
            var bmp = new BitmapImage { DecodePixelWidth = 600 };
            await bmp.SetSourceAsync(stream);
            if (gen == detailsGen) preview.Source = bmp;
        }
        catch (Exception)
        {
            if (gen == detailsGen) details.Children.Remove(preview);
        }
    }

    public UIElement RootElement => root;
    public Engine EngineForTest => engine;
    public Library LibraryForTest => lib;
}
