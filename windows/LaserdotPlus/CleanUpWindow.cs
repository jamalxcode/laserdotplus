using LaserdotKit;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using static LaserdotPlus.Strings;

namespace LaserdotPlus;

/// Clean Up, as on the Mac: Duplicates, Junk, Big & Old, Broken, Odd Ones
/// Out, Unclear Names and Compare Places, for the place chosen in the main
/// window. Nothing is deleted: ticked files go to the Recycle Bin after a
/// question (Ctrl+Z in the main window puts them back); duplicates after a
/// dry run that skips a group whose kept copy changed.
public sealed partial class CleanUpWindow : Window
{
    readonly MainWindow main;
    readonly Engine engine;
    readonly Grid root = new();
    readonly NavigationView nav = new()
    {
        PaneDisplayMode = NavigationViewPaneDisplayMode.Top,
        IsBackButtonVisible = NavigationViewBackButtonVisible.Collapsed,
        IsSettingsVisible = false,
    };
    readonly Dictionary<string, FrameworkElement> pages = new();
    readonly ContentControl page = new() { HorizontalContentAlignment = HorizontalAlignment.Stretch, VerticalContentAlignment = VerticalAlignment.Stretch };
    readonly DispatcherQueueTimer poll;

    public static readonly string[] Tabs = { "duplicates", "junk", "bigOld", "broken", "odd", "unclear", "compare" };

    public CleanUpWindow(MainWindow main)
    {
        this.main = main;
        engine = main.Engine;
        Title = "Laserdot+ — " + L("cleanup.title");
        MainWindow.SetAppIcon(this);
        SystemBackdrop = new MicaBackdrop();
        Fit(1000, 760);
        poll = DispatcherQueue.CreateTimer();
        poll.Interval = TimeSpan.FromMilliseconds(1200);
        poll.Tick += (_, _) => Poll();
        foreach (var t in Tabs)
            nav.MenuItems.Add(new NavigationViewItem { Content = TabTitle(t), Tag = t });
        nav.SelectionChanged += (_, e) => { if (e.SelectedItem is NavigationViewItem i) Show((string)i.Tag); };
        nav.Content = page;
        root.Children.Add(nav);
        Content = root;
        Closed += (_, _) =>
        {
            poll.Stop();
            // Leaving: a scan still running is stopped (what it found is kept by nothing).
            _ = Task.Run(() => { engine.StopDuplicates(); engine.StopJunk(); });
        };
        nav.SelectedItem = nav.MenuItems[0];
    }

    [System.Runtime.InteropServices.DllImport("user32.dll")]
    static extern uint GetDpiForWindow(IntPtr hwnd);

    void Fit(double width, double height)
    {
        var dpi = GetDpiForWindow(WinRT.Interop.WindowNative.GetWindowHandle(this));
        var scale = dpi > 0 ? dpi / 96.0 : 1.0;
        var area = Microsoft.UI.Windowing.DisplayArea.GetFromWindowId(AppWindow.Id, Microsoft.UI.Windowing.DisplayAreaFallback.Nearest).WorkArea;
        var w = (int)Math.Min(width * scale, area.Width * 0.95);
        var h = (int)Math.Min(height * scale, area.Height * 0.95);
        AppWindow.MoveAndResize(new Windows.Graphics.RectInt32(area.X + (area.Width - w) / 2, area.Y + (area.Height - h) / 2, w, h));
    }

    static string TabTitle(string t) => t switch
    {
        "duplicates" => L("cleanup.duplicates"),
        "junk" => L("cleanup.junk"),
        "bigOld" => L("cleanup.bigOld"),
        "broken" => L("broken.short"),
        "odd" => L("odd.short"),
        "unclear" => Get("sweep.short") ?? "Unclear Names",
        _ => L("compare.title"),
    };

    public void Show(string tab)
    {
        if (!pages.TryGetValue(tab, out var p))
        {
            p = tab switch
            {
                "duplicates" => DuplicatesPage(),
                "junk" => JunkPage(),
                "bigOld" => BigOldPage(),
                "broken" => BrokenPage(),
                "odd" => OddPage(),
                "unclear" => UnclearPage(),
                _ => ComparePage(),
            };
            pages[tab] = p;
        }
        page.Content = p;
        var item = nav.MenuItems.OfType<NavigationViewItem>().FirstOrDefault(i => (string)i.Tag == tab);
        if (item != null && !ReferenceEquals(nav.SelectedItem, item)) nav.SelectedItem = item;
    }

    public UIElement RootElement => root;

    // MARK: shared parts

    /// A page: its intro, its options and Check, a status line, the list,
    /// and a footer with what is chosen and the action.
    sealed class Page
    {
        public readonly Grid Root = new() { Padding = new Thickness(20, 12, 20, 12), RowSpacing = 10 };
        public readonly StackPanel Options = new() { Orientation = Orientation.Horizontal, Spacing = 10 };
        public readonly TextBlock Status = new() { Opacity = 0.75, TextWrapping = TextWrapping.Wrap };
        public readonly ProgressBar Busy = new() { IsIndeterminate = true, Visibility = Visibility.Collapsed };
        public readonly StackPanel List = new() { Spacing = 2 };
        public readonly TextBlock Chosen = new() { VerticalAlignment = VerticalAlignment.Center };
        public readonly StackPanel Actions = new() { Orientation = Orientation.Horizontal, Spacing = 8 };
        public readonly List<Row> Rows = new();

        public Page(string intro)
        {
            foreach (var star in new[] { false, false, false, true, false })
                Root.RowDefinitions.Add(new RowDefinition { Height = star ? new GridLength(1, GridUnitType.Star) : GridLength.Auto });
            Root.Children.Add(new TextBlock { Text = intro, TextWrapping = TextWrapping.Wrap, Opacity = 0.8 });
            var top = new StackPanel { Spacing = 6 };
            top.Children.Add(Options);
            Grid.SetRow(top, 1);
            Root.Children.Add(top);
            var status = new StackPanel { Spacing = 4 };
            status.Children.Add(Status);
            status.Children.Add(Busy);
            Grid.SetRow(status, 2);
            Root.Children.Add(status);
            var scroll = new ScrollViewer { Content = List };
            Grid.SetRow(scroll, 3);
            Root.Children.Add(scroll);
            var foot = new Grid { ColumnSpacing = 12 };
            foot.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            foot.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            foot.Children.Add(Chosen);
            Grid.SetColumn(Actions, 1);
            foot.Children.Add(Actions);
            Grid.SetRow(foot, 4);
            Root.Children.Add(foot);
        }
    }

    /// A file in a list: ticked or not, its note (why it is listed).
    sealed class Row
    {
        public string Path = "";
        public string Name = "";
        public ulong Size;
        public string Kind = "";
        public bool IsDir;
        public string Note = "";
        public string? NewName;
        public CheckBox Box = new();
        public bool Ticked => Box.IsChecked == true;
    }

    const int MaxRows = 1500;

    void Fill(Page p, List<Row> rows, bool ticked, Action changed)
    {
        p.Rows.Clear();
        p.Rows.AddRange(rows);
        p.List.Children.Clear();
        foreach (var r in rows.Take(MaxRows))
        {
            r.Box = new CheckBox { IsChecked = ticked, MinWidth = 0, VerticalAlignment = VerticalAlignment.Center };
            ToolTipService.SetToolTip(r.Box, L("cleanup.tick.help"));
            r.Box.Checked += (_, _) => changed();
            r.Box.Unchecked += (_, _) => changed();
            p.List.Children.Add(RowView(r));
        }
        // Rows past the cap are counted, and follow the tick-all choice.
        foreach (var r in rows.Skip(MaxRows)) r.Box = new CheckBox { IsChecked = ticked };
        if (rows.Count > MaxRows)
            p.List.Children.Add(new TextBlock { Text = F("cleanup.moreRows", rows.Count - MaxRows), Opacity = 0.7, Margin = new Thickness(0, 6, 0, 0) });
        changed();
    }

    FrameworkElement RowView(Row r)
    {
        var g = new Grid { ColumnSpacing = 10, Padding = new Thickness(4, 2, 4, 2) };
        foreach (var w in new[] { 32.0, 22, -3, -3, 90 })
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = w < 0 ? new GridLength(-w, GridUnitType.Star) : new GridLength(w) });
        g.Children.Add(r.Box);
        var icon = new FontIcon { Glyph = FileViews.Glyph(r.Kind, r.IsDir), FontSize = 14 };
        Grid.SetColumn(icon, 1);
        g.Children.Add(icon);
        var name = new TextBlock
        {
            Text = r.NewName == null ? r.Name : $"{r.Name}  →  {r.NewName}",
            TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center,
        };
        ToolTipService.SetToolTip(name, r.Path);
        Grid.SetColumn(name, 2);
        g.Children.Add(name);
        var note = new TextBlock { Text = r.Note, Opacity = 0.7, TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center };
        Grid.SetColumn(note, 3);
        g.Children.Add(note);
        var size = new TextBlock { Text = r.IsDir ? "" : Format.Size(r.Size), HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
        Grid.SetColumn(size, 4);
        g.Children.Add(size);
        g.ContextFlyout = FileMenu(r.Path, r.Name, r.Kind, r.IsDir, r.Size);
        return g;
    }

    MenuFlyout FileMenu(string path, string name, string kind, bool isDir, ulong size)
    {
        var m = new MenuFlyout();
        void Add(string text, Action a)
        {
            var i = new MenuFlyoutItem { Text = text };
            i.Click += (_, _) => a();
            m.Items.Add(i);
        }
        Add(L("action.open"), () => Shell.Open(path));
        Add(L("action.reveal"), () => Shell.ShowInExplorer(path));
        Add(Get("action.details") ?? "Show Details", () => main.ShowFile(new Hit { Path = path, Name = name, Kind = kind, IsDir = isDir, Size = size }));
        return m;
    }

    static string Count(Page p, out ulong bytes)
    {
        var chosen = p.Rows.Where(r => r.Ticked).ToList();
        bytes = 0;
        foreach (var r in chosen) bytes += r.Size;
        return Strings.Count(chosen.Count, "file");
    }

    /// The footer for a list whose ticked files go to the Recycle Bin.
    Action RecycleFooter(Page p, Func<Task> after)
    {
        var button = new Button { Style = (Style)Application.Current.Resources["AccentButtonStyle"], IsEnabled = false };
        var all = new Button { Content = L("cleanup.tick") + " / " + L("cleanup.untick") };
        all.Click += (_, _) =>
        {
            var tick = p.Rows.Any(r => !r.Ticked);
            foreach (var r in p.Rows) r.Box.IsChecked = tick;
        };
        p.Actions.Children.Add(all);
        p.Actions.Children.Add(button);
        void Changed()
        {
            var n = Count(p, out var bytes);
            p.Chosen.Text = F("cleanup.chosen", n, Format.Size(bytes));
            button.Content = F("cleanup.trash", n, Format.Size(bytes));
            button.IsEnabled = p.Rows.Any(r => r.Ticked);
        }
        button.Click += async (_, _) =>
        {
            var chosen = p.Rows.Where(r => r.Ticked).ToList();
            var n = Count(p, out var bytes);
            if (!await Confirm(F("cleanup.confirm", n, Format.Size(bytes)), L("dupes.confirm.help"))) return;
            p.Busy.Visibility = Visibility.Visible;
            var moved = await main.MoveToRecycleBin(chosen.Select(r => r.Path).ToList(),
                (done, total) => p.Status.Text = F("cleanup.move.progress", "the Recycle Bin", done, total));
            p.Busy.Visibility = Visibility.Collapsed;
            var failed = chosen.Count - moved.Count;
            p.Status.Text = failed == 0 ? F("notice.trashed", moved.Count) : F("notice.trashedSome", moved.Count, failed);
            lastMoved = moved.Count;
            await after();
        };
        return Changed;
    }

    int lastMoved;

    async Task<bool> Confirm(string title, string text)
    {
        if (SelfTesting) return true;
        var d = new ContentDialog
        {
            Title = title,
            Content = new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap },
            PrimaryButtonText = L("dupes.trash"),
            CloseButtonText = L("action.cancel"),
            DefaultButton = ContentDialogButton.Primary,
            XamlRoot = root.XamlRoot,
        };
        return await d.ShowAsync() == ContentDialogResult.Primary;
    }

    /// The self-test answers the questions itself.
    internal bool SelfTesting { get; set; }

    ComboBox Choice<T>(IEnumerable<(T Value, string Label)> items, T selected, Action<T> changed)
    {
        var list = items.ToList();
        var box = new ComboBox();
        foreach (var (_, label) in list) box.Items.Add(label);
        box.SelectedIndex = Math.Max(0, list.FindIndex(i => EqualityComparer<T>.Default.Equals(i.Value, selected)));
        box.SelectionChanged += (_, _) => changed(list[Math.Max(0, box.SelectedIndex)].Value);
        return box;
    }

    TextBlock PlaceLabel() => new() { Text = main.PlaceTitle, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center };

    static Row FromHit(Hit h, string note) => new()
    {
        Path = h.Path, Name = h.Name, Size = h.Size, Kind = h.Kind, IsDir = h.IsDir, Note = note,
    };

    static string Folder(string path) => System.IO.Path.GetFileName(System.IO.Path.GetDirectoryName(path) ?? "") ?? "";

    // MARK: polling (duplicates and junk report progress while they run)

    Action? pollDupes;
    Action? pollJunk;

    void Poll()
    {
        pollDupes?.Invoke();
        pollJunk?.Invoke();
        if (pollDupes == null && pollJunk == null) poll.Stop();
    }
}
