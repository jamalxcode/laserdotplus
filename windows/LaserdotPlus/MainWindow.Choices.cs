using LaserdotKit;
using Microsoft.UI;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Media;
using static LaserdotPlus.Strings;

namespace LaserdotPlus;

/// The choices, as on the Mac (0.1.49): a row of drop-downs (Folder, Date,
/// Size, Camera… each listing its values with how many files), "More" for
/// every choice as rows, Clear filters; the kinds as big buttons; what is
/// chosen as pills that take it out. Alt-click leaves a value out.
public sealed partial class MainWindow
{
    bool allChoices;
    const int MaxMenus = 7;

    void LoadChoices(string q, int gen)
    {
        _ = Task.Run(() =>
        {
            try { return engine.Refine(q); }
            catch (EngineException) { return null; }
        }).ContinueWith(t => DispatcherQueue.TryEnqueue(() =>
        {
            if (gen != generation || t.Result == null) return;
            // Drives are the sidebar's places, not filters.
            groups = t.Result.Where(g => g.Id != "drive").ToList();
            lib.GroupOrder = RefineLogic.Arranged(groups).Select(g => g.Id).ToList();
            RebuildChoices();
            ChoicesDone?.Invoke();
        }));
    }

    public event Action? ChoicesDone;

    static string GroupTitle(string id) => Get("refine.group." + id) ?? (id.Length == 0 ? id : char.ToUpperInvariant(id[0]) + id[1..]);

    static string OptionLabel(RefineOption o) =>
        (o.Key != null ? Get("refine." + o.Key) : null) ?? (o.Label.Length > 0 ? o.Label : o.Token);

    static bool IsLive(RefineOption o) => o.Count > 0 || o.IsWaitingDrive;

    bool IsOn(RefineGroup g, RefineOption o) => !o.Excluded && !lib.IsExcluded(o.Token) && (o.Selected || lib.IsOn(g.Id, o.Token));

    static bool AltDown() =>
        Microsoft.UI.Input.InputKeyboardSource.GetKeyStateForCurrentThread(Windows.System.VirtualKey.Menu).HasFlag(Windows.UI.Core.CoreVirtualKeyStates.Down);

    void Choose(RefineGroup g, RefineOption o)
    {
        var label = OptionLabel(o);
        if (AltDown()) lib.Exclude(g.Id, o.Token, label);
        else lib.Toggle(g.Id, o.Token, label);
        Search(keepSelection: false);
    }

    void RebuildChoices()
    {
        RebuildPills();
        menuRow.Children.Clear();
        kindRow.Children.Clear();
        bands.Children.Clear();
        var arranged = RefineLogic.Arranged(groups).Where(g => g.Options.Any(o => IsLive(o) || IsOn(g, o))).ToList();
        var kinds = arranged.FirstOrDefault(g => g.Id == "kind");
        var menus = arranged.Where(g => g.Id != "kind").ToList();
        foreach (var g in menus.Take(MaxMenus)) menuRow.Children.Add(Menu(g));
        if (menus.Count > MaxMenus || allChoices)
        {
            var more = new Button { Content = allChoices ? L("choices.fewer") : "+ " + F("filters.more", menus.Count - MaxMenus) };
            ToolTipService.SetToolTip(more, L("filters.more.help"));
            more.Click += (_, _) => { allChoices = !allChoices; RebuildChoices(); };
            menuRow.Children.Add(more);
        }
        if (lib.HasFilters)
        {
            var clear = new HyperlinkButton { Content = L("filters.clear"), VerticalAlignment = VerticalAlignment.Center };
            clear.Click += (_, _) => { lib.ClearFilters(); RebuildSidebar(); Search(keepSelection: false); };
            menuRow.Children.Add(clear);
        }
        if (kinds != null)
            foreach (var o in kinds.Options.Where(o => IsLive(o) || IsOn(kinds, o)).Take(8))
                kindRow.Children.Add(KindButton(kinds, o));
        if (allChoices) BuildBands(menus);
    }

    DropDownButton Menu(RefineGroup g)
    {
        var picked = g.Options.Count(o => IsOn(g, o));
        var flyout = new MenuFlyout { Placement = FlyoutPlacementMode.BottomEdgeAlignedLeft };
        foreach (var o in g.Options.Where(o => IsLive(o) || IsOn(g, o)).Take(40))
        {
            var label = OptionLabel(o);
            var item = new ToggleMenuFlyoutItem { Text = o.Count > 0 ? $"{label}   {o.Count:N0}" : label, IsChecked = IsOn(g, o) };
            ToolTipService.SetToolTip(item, F("choices.help", label));
            var (gg, oo) = (g, o);
            item.Click += (_, _) => Choose(gg, oo);
            flyout.Items.Add(item);
        }
        if (picked > 0)
        {
            flyout.Items.Add(new MenuFlyoutSeparator());
            var clear = new MenuFlyoutItem { Text = L("filters.clearOne") };
            clear.Click += (_, _) => { lib.Filters.Remove(g.Id); Search(keepSelection: false); };
            flyout.Items.Add(clear);
        }
        var b = new DropDownButton
        {
            Content = new TextBlock { Text = GroupTitle(g.Id) + (picked > 0 ? $" · {picked}" : ""), FontWeight = picked > 0 ? FontWeights.SemiBold : FontWeights.Normal },
            Flyout = flyout,
        };
        if (picked > 0) b.Style = (Style)Application.Current.Resources["AccentButtonStyle"];
        ToolTipService.SetToolTip(b, F("filters.menu.help", GroupTitle(g.Id)));
        return b;
    }

    ToggleButton KindButton(RefineGroup kinds, RefineOption o)
    {
        var on = IsOn(kinds, o);
        var label = OptionLabel(o);
        var kind = o.Token.StartsWith("kind:", StringComparison.Ordinal) ? o.Token[5..] : "";
        var panel = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        panel.Children.Add(new FontIcon { Glyph = on ? "\uE73E" : FileViews.Glyph(kind, kind == "folder"), FontSize = 14, Foreground = on ? null : new SolidColorBrush(Palette.Kind(kind)) });
        panel.Children.Add(new TextBlock { Text = label, FontWeight = FontWeights.SemiBold });
        panel.Children.Add(new TextBlock { Text = o.Count.ToString("N0"), Opacity = 0.75 });
        var t = new ToggleButton { Content = panel, IsChecked = on, CornerRadius = new CornerRadius(15), Padding = new Thickness(12, 5, 12, 5) };
        ToolTipService.SetToolTip(t, F("choices.help", label));
        t.Click += (_, _) => Choose(kinds, o);
        return t;
    }

    /// More: every group as a row of chips, by family (a coloured edge).
    void BuildBands(List<RefineGroup> menus)
    {
        var (shown, _) = RefineLogic.Compact(menus, expanded: true);
        foreach (var band in RefineLogic.Bands(shown))
        {
            var row = new Grid { ColumnSpacing = 8 };
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(4) });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            row.Children.Add(new Border { Background = new SolidColorBrush(Palette.Family(band.Family)), CornerRadius = new CornerRadius(2) });
            var lines = new StackPanel { Spacing = 4 };
            foreach (var g in band.Groups)
            {
                var line = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
                line.Children.Add(new TextBlock { Text = GroupTitle(g.Id), Opacity = 0.7, VerticalAlignment = VerticalAlignment.Center, MinWidth = 90 });
                foreach (var o in g.Options.Where(o => IsLive(o) || IsOn(g, o)).Take(24))
                {
                    var on = IsOn(g, o);
                    var chip = new ToggleButton
                    {
                        Content = $"{OptionLabel(o)}  {o.Count:N0}",
                        IsChecked = on,
                        CornerRadius = new CornerRadius(12),
                        Padding = new Thickness(10, 2, 10, 2),
                        FontSize = 12,
                    };
                    var (gg, oo) = (g, o);
                    chip.Click += (_, _) => Choose(gg, oo);
                    line.Children.Add(chip);
                }
                lines.Children.Add(new ScrollViewer { Content = line, HorizontalScrollBarVisibility = ScrollBarVisibility.Auto, VerticalScrollBarVisibility = ScrollBarVisibility.Disabled });
            }
            Grid.SetColumn(lines, 1);
            row.Children.Add(lines);
            bands.Children.Add(row);
        }
    }

    /// What is chosen, as pills: the place, each value ("not …" when left
    /// out); ✕ takes it out.
    void RebuildPills()
    {
        pills.Children.Clear();
        if (lib.Place is Place.OnDrive d) pills.Children.Add(Pill(d.Name, () => { lib.Place = new Place.Everywhere(); RebuildSidebar(); }));
        else if (lib.Place is Place.ThisPC) pills.Children.Add(Pill(L("place.thisMac"), () => { lib.Place = new Place.Everywhere(); RebuildSidebar(); }));
        foreach (var (g, toks) in lib.Filters.ToList())
            foreach (var tok in toks.ToList())
                pills.Children.Add(Pill(lib.Labels.GetValueOrDefault(tok, tok), () => lib.Toggle(g, tok)));
        foreach (var tok in lib.Excluded.ToList())
            pills.Children.Add(Pill(F("choices.not", lib.Labels.GetValueOrDefault(tok, tok)), () => lib.Excluded.Remove(tok)));
        pills.Visibility = pills.Children.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
    }

    Button Pill(string text, Action remove)
    {
        var panel = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        panel.Children.Add(new TextBlock { Text = text, FontSize = 12 });
        panel.Children.Add(new FontIcon { Glyph = "\uE711", FontSize = 10 });
        var b = new Button { Content = panel, CornerRadius = new CornerRadius(12), Padding = new Thickness(10, 2, 8, 2) };
        ToolTipService.SetToolTip(b, L("choices.remove"));
        b.Click += (_, _) => { remove(); Search(keepSelection: false); };
        return b;
    }
}

/// Colour-blind-safe Okabe–Ito colours, always beside an icon (as on the Mac).
static class Palette
{
    static Windows.UI.Color Rgb(byte r, byte g, byte b) => Windows.UI.Color.FromArgb(255, r, g, b);

    public static Windows.UI.Color Kind(string kind) => kind switch
    {
        "video" => Rgb(213, 94, 0),
        "image" => Rgb(0, 158, 115),
        "audio" => Rgb(204, 121, 167),
        "document" => Rgb(0, 114, 178),
        "archive" => Rgb(230, 159, 0),
        _ => Rgb(120, 120, 120),
    };

    public static Windows.UI.Color Family(string family) => family switch
    {
        "where" => Rgb(0, 114, 178),
        "what" => Rgb(230, 159, 0),
        "file" => Rgb(86, 180, 233),
        "picture" => Rgb(0, 158, 115),
        "time" => Rgb(240, 228, 66),
        "photo" => Rgb(213, 94, 0),
        "music" => Rgb(204, 121, 167),
        _ => Rgb(120, 120, 120),
    };
}
