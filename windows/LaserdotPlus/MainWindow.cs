using LaserdotKit;
using Microsoft.UI;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using static LaserdotPlus.Strings;
using VirtualKey = Windows.System.VirtualKey;
using VirtualKeyModifiers = Windows.System.VirtualKeyModifiers;

namespace LaserdotPlus;

/// The window: places and drives on the left; the search, its choices and
/// the files in the middle; the chosen file's details on the right; a
/// status bar below. Rule: the window never waits on a disk — every call to
/// the engine and every file read runs off the UI thread.
public sealed partial class MainWindow : Window
{
    readonly Engine engine;
    readonly Library lib = new();
    readonly Settings settings;
    readonly SelfTest? selfTest;
    readonly string dbPath;

    // State shown by the window.
    HitCollection results = new();
    List<Drive> drives = new();
    List<RefineGroup> groups = new();
    ulong lastChanges;
    int generation;
    bool engineReady;
    string? problem;

    // Controls.
    readonly Grid root = new();
    readonly StackPanel sidebar = new() { Spacing = 2, Padding = new Thickness(12, 12, 12, 12) };
    readonly AutoSuggestBox searchBox = new() { PlaceholderText = L("search.prompt"), QueryIcon = new SymbolIcon(Symbol.Find) };
    readonly StackPanel menuRow = new() { Orientation = Orientation.Horizontal, Spacing = 6 };
    readonly StackPanel kindRow = new() { Orientation = Orientation.Horizontal, Spacing = 8 };
    readonly StackPanel bands = new() { Spacing = 6 };
    readonly StackPanel pills = new() { Orientation = Orientation.Horizontal, Spacing = 6 };
    readonly ComboBox sortBox = new() { MinWidth = 150 };
    readonly ToggleButton listButton = new() { Content = new FontIcon { Glyph = "\uE8FD", FontSize = 16 } };
    readonly ToggleButton gridButton = new() { Content = new FontIcon { Glyph = "\uF0E2", FontSize = 16 } };
    readonly Slider tileSlider = new() { Minimum = 90, Maximum = 320, Width = 120, VerticalAlignment = VerticalAlignment.Center };
    readonly FileViews views = new();
    readonly Grid listHeader = new();
    readonly StackPanel emptyHelp = new() { Spacing = 8, Padding = new Thickness(16), Visibility = Visibility.Collapsed };
    readonly StackPanel details = new() { Spacing = 8, Padding = new Thickness(16) };
    readonly TextBlock countText = new() { VerticalAlignment = VerticalAlignment.Center };
    readonly TextBlock progressText = new() { VerticalAlignment = VerticalAlignment.Center, Opacity = 0.75 };
    readonly TextBlock pathText = new() { VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis, Opacity = 0.7 };
    readonly Button selectAllButton = new() { Content = L("menu.selectAll"), Padding = new Thickness(10, 2, 10, 2) };
    readonly InfoBar banner = new() { IsClosable = true, Margin = new Thickness(0, 0, 0, 4) };
    readonly DispatcherQueueTimer poll;
    readonly DispatcherQueueTimer typing;
    readonly DispatcherQueueTimer bannerFade;

    public MainWindow()
    {
        Title = "Laserdot+";
        SetAppIcon(this);
        SystemBackdrop = new MicaBackdrop();
        FitToScreen(1440, 900);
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
        dbPath = string.IsNullOrEmpty(db) ? Engine.DefaultDbPath() : db;
        engine = new Engine(dbPath, volumesDir: volumes);
        settings = Settings.Load(dbPath);
        lib.Sort = settings.Sort;
        lib.Reverse = settings.Reverse;
        Build();
        poll = DispatcherQueue.CreateTimer();
        poll.Interval = TimeSpan.FromSeconds(3);
        poll.Tick += (_, _) => Poll();
        typing = DispatcherQueue.CreateTimer();
        typing.Interval = TimeSpan.FromMilliseconds(150);
        typing.IsRepeating = false;
        typing.Tick += (_, _) => Search();
        bannerFade = DispatcherQueue.CreateTimer();
        bannerFade.Interval = TimeSpan.FromSeconds(8);
        bannerFade.IsRepeating = false;
        bannerFade.Tick += (_, _) => { if (banner.Severity != InfoBarSeverity.Error) banner.IsOpen = false; };
        Closed += (_, _) => { poll.Stop(); Pictures.Forget(); engine.Dispose(); };
        _ = StartEngine();
    }

    /// The Mac app's icon in a window's title bar (and the taskbar).
    internal static void SetAppIcon(Window w)
    {
        var ico = Path.Combine(AppContext.BaseDirectory, "AppIcon.ico");
        if (File.Exists(ico)) w.AppWindow.SetIcon(ico);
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

    readonly ColumnDefinition sideColumn = new() { Width = new GridLength(230) };
    readonly ColumnDefinition detailsColumn = new() { Width = new GridLength(320) };
    ScrollViewer? detailsPanel;

    /// The files always keep room: on a narrow window the details panel goes
    /// first, then the sidebar narrows.
    void Adapt(double width)
    {
        var showDetails = width >= 980;
        detailsColumn.Width = new GridLength(showDetails ? 320 : 0);
        if (detailsPanel != null) detailsPanel.Visibility = showDetails ? Visibility.Visible : Visibility.Collapsed;
        sideColumn.Width = new GridLength(width >= 760 ? 230 : 190);
    }

    public double ListWidth => views.Current.ActualWidth;

    static T At<T>(T e, int row, int col = 0, int colSpan = 1) where T : FrameworkElement
    {
        Grid.SetRow(e, row);
        Grid.SetColumn(e, col);
        if (colSpan > 1) Grid.SetColumnSpan(e, colSpan);
        return e;
    }

    void Build()
    {
        root.ColumnDefinitions.Add(sideColumn);
        root.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star), MinWidth = 380 });
        root.ColumnDefinitions.Add(detailsColumn);
        root.SizeChanged += (_, e) => Adapt(e.NewSize.Width);
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(40) });

        root.Children.Add(new ScrollViewer { Content = sidebar });

        // The top area: search row, chosen pills, menus, kinds, every choice.
        var middle = new Grid { Padding = new Thickness(12, 12, 12, 0), RowSpacing = 8 };
        foreach (var star in new[] { false, false, false, false, false, false, true })
            middle.RowDefinitions.Add(new RowDefinition { Height = star ? new GridLength(1, GridUnitType.Star) : GridLength.Auto });
        middle.Children.Add(At(banner, 0));

        var searchRow = new Grid { ColumnSpacing = 8 };
        foreach (var star in new[] { true, false })
            searchRow.ColumnDefinitions.Add(new ColumnDefinition { Width = star ? new GridLength(1, GridUnitType.Star) : GridLength.Auto });
        BuildSearchBox();
        searchRow.Children.Add(searchBox);
        ToolTipService.SetToolTip(listButton, L("view.list") + " (Ctrl+1)");
        ToolTipService.SetToolTip(gridButton, L("view.grid") + " (Ctrl+2)");
        listButton.Click += (_, _) => SetView("list");
        gridButton.Click += (_, _) => SetView("grid");
        var viewBar = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        viewBar.Children.Add(listButton);
        viewBar.Children.Add(gridButton);
        tileSlider.Value = settings.Tile;
        ToolTipService.SetToolTip(tileSlider, L("view.size"));
        tileSlider.ValueChanged += (_, e) => { views.SetTile(e.NewValue); settings.Tile = e.NewValue; settings.Save(dbPath); };
        viewBar.Children.Add(tileSlider);
        foreach (var s in Library.Sorts) sortBox.Items.Add(L("sort.label") + " " + L("sort." + s.Sort));
        sortBox.SelectedIndex = Math.Max(0, Array.FindIndex(Library.Sorts, s => s.Sort == lib.Sort));
        sortBox.SelectionChanged += (_, _) =>
        {
            var s = Library.Sorts[Math.Max(0, sortBox.SelectedIndex)];
            if (s.Sort == lib.Sort) return;
            lib.Sort = s.Sort;
            lib.Reverse = s.Reverse;
            settings.Sort = s.Sort;
            settings.Reverse = s.Reverse;
            settings.Save(dbPath);
            Search();
        };
        viewBar.Children.Add(sortBox);
        searchRow.Children.Add(At(ToolsButton(), 0, 1));
        middle.Children.Add(At(searchRow, 1));
        middle.Children.Add(At(new ScrollViewer { Content = pills, HorizontalScrollBarVisibility = ScrollBarVisibility.Auto, VerticalScrollBarVisibility = ScrollBarVisibility.Disabled }, 2));
        var menuBar = new Grid { ColumnSpacing = 8 };
        menuBar.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        menuBar.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        menuBar.Children.Add(new ScrollViewer { Content = menuRow, HorizontalScrollBarVisibility = ScrollBarVisibility.Auto, VerticalScrollBarVisibility = ScrollBarVisibility.Disabled });
        menuBar.Children.Add(At(viewBar, 0, 1));
        middle.Children.Add(At(menuBar, 3));
        middle.Children.Add(At(new ScrollViewer { Content = kindRow, HorizontalScrollBarVisibility = ScrollBarVisibility.Auto, VerticalScrollBarVisibility = ScrollBarVisibility.Disabled }, 4));
        middle.Children.Add(At(new ScrollViewer { Content = bands, MaxHeight = 260, VerticalScrollBarVisibility = ScrollBarVisibility.Auto }, 5));

        // The files.
        var files = new Grid();
        files.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        files.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        BuildListHeader();
        files.Children.Add(listHeader);
        views.Opened += h => Shell.Open(h.Path);
        foreach (var v in new ListViewBase[] { views.List, views.Grid })
        {
            v.SelectionChanged += (_, _) => SelectionChanged();
            v.KeyDown += FilesKeyDown;
            v.ContextFlyout = FileMenu();
            files.Children.Add(At(v, 1));
        }
        files.Children.Add(At(emptyHelp, 1));
        middle.Children.Add(At(files, 6));
        root.Children.Add(At(middle, 0, 1));

        var panel = new ScrollViewer { Content = details, Background = (Brush)Application.Current.Resources["LayerFillColorDefaultBrush"] };
        detailsPanel = panel;
        root.Children.Add(At(panel, 0, 2));

        var status = new Grid { Padding = new Thickness(16, 0, 16, 0), ColumnSpacing = 16 };
        foreach (var star in new[] { false, false, true, false })
            status.ColumnDefinitions.Add(new ColumnDefinition { Width = star ? new GridLength(1, GridUnitType.Star) : GridLength.Auto });
        status.Children.Add(countText);
        status.Children.Add(At(progressText, 0, 1));
        status.Children.Add(At(pathText, 0, 2));
        selectAllButton.Click += (_, _) => _ = SelectAll();
        status.Children.Add(At(selectAllButton, 0, 3));
        root.Children.Add(At(status, 1, 0, 3));

        Content = root;
        AddShortcuts();
        views.SetItems(results);
        SetView(settings.View, save: false);
        RebuildSidebar();
        ShowDetails(null);
    }

    void BuildListHeader()
    {
        listHeader.ColumnSpacing = 12;
        listHeader.Padding = new Thickness(12, 4, 28, 4);
        foreach (var w in new[] { 26.0, -3, 80, 120, -2 })
            listHeader.ColumnDefinitions.Add(new ColumnDefinition { Width = w < 0 ? new GridLength(-w, GridUnitType.Star) : new GridLength(w) });
        var cols = new (string Label, string Sort)[] { (L("sort.name"), "name"), (L("sort.size"), "size"), (L("sort.modified"), "modified"), (Strings.Get("details.where") ?? "Where", "") };
        for (var i = 0; i < cols.Length; i++)
        {
            var (label, sort) = cols[i];
            var b = new HyperlinkButton
            {
                Content = new TextBlock { Text = label, FontWeight = FontWeights.SemiBold },
                Padding = new Thickness(0),
                HorizontalAlignment = i == 1 ? HorizontalAlignment.Right : HorizontalAlignment.Left,
                Foreground = (Brush)Application.Current.Resources["TextFillColorPrimaryBrush"],
                IsEnabled = sort.Length > 0,
            };
            // A column's title sorts by it; again, the other way round.
            b.Click += (_, _) =>
            {
                if (lib.Sort == sort) lib.Reverse = !lib.Reverse;
                else { lib.Sort = sort; lib.Reverse = sort != "name"; }
                settings.Sort = lib.Sort;
                settings.Reverse = lib.Reverse;
                settings.Save(dbPath);
                sortBox.SelectedIndex = Math.Max(0, Array.FindIndex(Library.Sorts, s => s.Sort == lib.Sort));
                Search();
            };
            listHeader.Children.Add(At(b, 0, i + 1));
        }
    }

    void SetView(string view, bool save = true)
    {
        var grid = view == "grid";
        views.Show(grid);
        views.SetTile(tileSlider.Value);
        listButton.IsChecked = !grid;
        gridButton.IsChecked = grid;
        tileSlider.Visibility = grid ? Visibility.Visible : Visibility.Collapsed;
        listHeader.Visibility = grid ? Visibility.Collapsed : Visibility.Visible;
        if (!save) return;
        settings.View = grid ? "grid" : "list";
        settings.Save(dbPath);
    }

    void AddShortcuts()
    {
        void Key(VirtualKey key, VirtualKeyModifiers mods, Action a)
        {
            var k = new KeyboardAccelerator { Key = key, Modifiers = mods };
            k.Invoked += (_, e) => { a(); e.Handled = true; };
            root.KeyboardAccelerators.Add(k);
        }
        Key(VirtualKey.Number1, VirtualKeyModifiers.Control, () => SetView("list"));
        Key(VirtualKey.Number2, VirtualKeyModifiers.Control, () => SetView("grid"));
        Key(VirtualKey.F, VirtualKeyModifiers.Control, () => searchBox.Focus(FocusState.Keyboard));
        Key(VirtualKey.Z, VirtualKeyModifiers.Control, () => _ = Undo());
        Key(VirtualKey.A, VirtualKeyModifiers.Control | VirtualKeyModifiers.Menu, () => _ = SelectAll());
        Key(VirtualKey.Escape, VirtualKeyModifiers.None, () => views.Current.SelectedItems.Clear());
    }

    // MARK: engine

    async Task StartEngine()
    {
        ShowBanner("Starting…", "", InfoBarSeverity.Informational, fade: false);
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
            StartUpdateChecks();
        }
        catch (EngineException e)
        {
            ShowBanner("Laserdot+ could not start its engine", e.Message, InfoBarSeverity.Error, fade: false);
        }
    }

    /// The first time: this PC's user folder is indexed (AppData is left out).
    async Task IndexHome()
    {
        var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        try
        {
            await Task.Run(() => engine.Index(home));
        }
        catch (EngineException e)
        {
            ShowBanner("Could not read your files", e.Message, InfoBarSeverity.Warning);
        }
        Search();
    }

    /// Every 3 s: the drives, the indexing, and whether anything changed
    /// (then search again, at most every 15 s while indexing, as on the Mac).
    DateTime lastRefresh = DateTime.MinValue;

    void Poll()
    {
        if (!engineReady) return;
        _ = Task.Run(() =>
        {
            Status? st = null;
            List<Drive>? ds = null;
            try { st = engine.Status(); } catch (EngineException) { }
            try { ds = engine.Drives(); } catch (EngineException) { }
            return (st, ds);
        }).ContinueWith(t =>
        {
            var (st, ds) = t.Result;
            DispatcherQueue.TryEnqueue(() =>
            {
                if (ds != null) DrivesChanged(ds);
                if (st == null) return;
                ShowProgress(st);
                if (st.Changes != lastChanges)
                {
                    var calm = st.Indexing != null && DateTime.UtcNow - lastRefresh < TimeSpan.FromSeconds(15);
                    if (!calm)
                    {
                        lastChanges = st.Changes;
                        lastRefresh = DateTime.UtcNow;
                        Search(keepSelection: true);
                    }
                }
            });
        });
    }

    DateTime? indexStart;
    ulong indexStartDone;

    void ShowProgress(Status st)
    {
        if (st.Indexing is not { } p)
        {
            progressText.Text = "";
            indexStart = null;
            return;
        }
        var where = PlaceName(p.Root);
        if (p.Total == 0)
        {
            progressText.Text = F("status.indexing", where);
            return;
        }
        var pct = (int)Math.Min(99, 100 * p.Done / Math.Max(p.Total, 1));
        var text = F("status.indexingPct", where, pct);
        indexStart ??= DateTime.UtcNow;
        if (indexStart == DateTime.UtcNow) indexStartDone = p.Done;
        var secs = (DateTime.UtcNow - indexStart.Value).TotalSeconds;
        var done = p.Done - Math.Min(indexStartDone, p.Done);
        if (secs > 10 && done > 0)
        {
            var left = (p.Total - Math.Min(p.Done, p.Total)) * secs / done;
            text += " · " + F("status.left", Duration(left));
        }
        progressText.Text = text;
    }

    string PlaceName(string root)
    {
        var d = drives.FirstOrDefault(d => root.StartsWith(d.Mount, StringComparison.OrdinalIgnoreCase));
        if (d != null) return d.Name;
        return Strings.L("place.thisMac");
    }

    static string Duration(double secs) =>
        secs < 90 ? $"{Math.Max(1, (int)secs)} s" : secs < 5400 ? $"{(int)Math.Round(secs / 60)} min" : $"{secs / 3600:0.#} h";

    /// Searches off the UI thread; an older answer arriving late is dropped.
    public void Search(bool keepSelection = true)
    {
        if (!engineReady) return;
        var gen = ++generation;
        var q = lib.Query();
        var (sort, reverse) = (lib.Sort, lib.Reverse);
        // The chosen files stay chosen when they are still in the results.
        var keep = Selected().Select(h => h.Path).ToHashSet(StringComparer.OrdinalIgnoreCase);
        _ = Task.Run(() =>
        {
            try
            {
                var r = sort == "opened" ? engine.ByOpened(q, 0, Page, reverse) : engine.Search(q, sort, reverse, 0, Page);
                return (r, (string?)null);
            }
            catch (EngineException e) { return ((SearchResults?)null, e.Message); }
        }).ContinueWith(t =>
        {
            var (r, error) = t.Result;
            DispatcherQueue.TryEnqueue(() =>
            {
                if (gen != generation) return;
                problem = error;
                if (r != null) Show(r, q, sort, reverse, keep);
                else ShowEmptyHelp(q, error);
                LoadChoices(q, gen);
                SearchDone?.Invoke();
            });
        });
    }

    const int Page = 500;
    public event Action? SearchDone;

    void Show(SearchResults r, string q, string sort, bool reverse, HashSet<string> keep)
    {
        var items = new HitCollection { Total = r.Total };
        foreach (var h in r.Hits) items.Add(h);
        items.More = offset => Task.Run(() =>
        {
            try
            {
                var page = sort == "opened" ? engine.ByOpened(q, offset, Page, reverse) : engine.Search(q, sort, reverse, offset, Page);
                return page.Hits;
            }
            catch (EngineException) { return new List<Hit>(); }
        });
        results = items;
        views.SetItems(items);
        foreach (var h in items)
            if (keep.Contains(h.Path)) views.Current.SelectedItems.Add(h);
        ulong bytes = 0;
        foreach (var h in r.Hits) bytes += h.Size;
        countText.Text = CountText(r.Total) + (r.Total > 0 ? "   " + Format.Size(bytes) + (r.Total > (ulong)r.Hits.Count ? "+" : "") : "");
        selectAllButton.Visibility = r.Total > 1 ? Visibility.Visible : Visibility.Collapsed;
        if (r.Total == 0) ShowEmptyHelp(q, null);
        else emptyHelp.Visibility = Visibility.Collapsed;
        if (r.Warnings.FirstOrDefault() is { } w) ShowBanner(w.Message, w.Suggestion ?? "", InfoBarSeverity.Informational);
        UpdateSelectionText();
    }

    static string CountText(ulong n) => Strings.Count((long)n, "item");

    // MARK: selection

    public IEnumerable<Hit> Selected() => views.Current.SelectedItems.OfType<Hit>();

    public void SelectFirst() { if (results.Count > 0) views.Current.SelectedIndex = 0; }

    public IReadOnlyList<Hit> Hits => results;

    void SelectionChanged()
    {
        UpdateSelectionText();
        var chosen = Selected().Take(2).ToList();
        ShowDetails(chosen.Count == 1 ? chosen[0] : null, views.Current.SelectedItems.Count);
    }

    void UpdateSelectionText()
    {
        var n = views.Current.SelectedItems.Count;
        if (n == 1 && Selected().FirstOrDefault() is { } h) pathText.Text = h.Path;
        else if (n > 1)
        {
            ulong bytes = 0;
            foreach (var x in Selected()) bytes += x.Size;
            pathText.Text = $"{n:N0} chosen · {Format.Size(bytes)}";
        }
        else pathText.Text = "";
    }

    void ShowBanner(string title, string message, InfoBarSeverity severity, bool fade = true, (string Label, Action Do)? action = null)
    {
        banner.Title = title;
        banner.Message = message;
        banner.Severity = severity;
        if (action is { } a)
        {
            var b = new Button { Content = a.Label };
            b.Click += (_, _) => { banner.IsOpen = false; a.Do(); };
            banner.ActionButton = b;
        }
        else banner.ActionButton = null;
        banner.IsOpen = true;
        bannerFade.Stop();
        if (fade) bannerFade.Start();
    }

    public UIElement RootElement => root;
    public Engine EngineForTest => engine;
    public Library LibraryForTest => lib;
    public void SetViewForTest(string v) => SetView(v, save: false);
}
