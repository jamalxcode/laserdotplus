using LaserdotKit;
using Microsoft.UI;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using static LaserdotPlus.Strings;

namespace LaserdotPlus;

/// The places: All Places, This PC (its space), and each plugged-in drive
/// with its state and how full it is. A writable drive with no index is
/// indexed by itself; right-click a drive to index, unlock or eject it.
public sealed partial class MainWindow
{
    string? thisPCText;
    double thisPCUsed;
    readonly HashSet<string> indexingAsked = new(StringComparer.OrdinalIgnoreCase);
    readonly Dictionary<string, string> busy = new(StringComparer.OrdinalIgnoreCase);

    void DrivesChanged(List<Drive> ds)
    {
        drives = ds;
        foreach (var d in ds.Where(d => d.State.State == "unindexed" && !d.ReadOnly && indexingAsked.Add(d.Mount)))
            IndexDrive(d);
        // A chosen drive that left: back to everywhere.
        if (lib.Place is Place.OnDrive od && !ds.Any(d => d.Name == od.Name))
        {
            lib.Place = new Place.Everywhere();
            Search(keepSelection: false);
        }
        RebuildSidebar();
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

    void RebuildSidebar()
    {
        sidebar.Children.Clear();
        sidebar.Children.Add(Heading(Get("sidebar.places") ?? "Places"));
        sidebar.Children.Add(PlaceButton(new Place.Everywhere(), "\uE81E", L("place.everywhere"), null, null, 0, false, null));
        sidebar.Children.Add(PlaceButton(new Place.ThisPC(), "\uE7F8", L("place.thisMac"), null, thisPCText, thisPCUsed, false, null));
        sidebar.Children.Add(Heading(Get("sidebar.drives") ?? "Connected Drives"));
        if (drives.Count == 0)
            sidebar.Children.Add(new TextBlock { Text = "Plug in a drive to see it here.", Opacity = 0.6, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(8, 0, 8, 0) });
        foreach (var d in drives)
        {
            var used = d.TotalBytes > 0 ? (double)(d.TotalBytes - Math.Min(d.FreeBytes, d.TotalBytes)) / d.TotalBytes : 0;
            sidebar.Children.Add(PlaceButton(new Place.OnDrive(d.Name), "\uEDA2", d.Name, StateText(d), Format.Used(d.TotalBytes, d.FreeBytes), used, used >= 0.9, d));
        }
    }

    /// The drive's state in words, as the Mac says it.
    string StateText(Drive d)
    {
        if (busy.TryGetValue(d.Mount, out var b)) return b;
        return d.State.State switch
        {
            "attached" when d.Indexing => F("drive.state.indexing", (long)d.Entries),
            "attached" => F("drive.state.ready", (long)d.Entries),
            "opening" => L("drive.busy.attaching"),
            "locked" => L("drive.state.locked"),
            "unreadable" => L("drive.state.unreadable"),
            "not_answering" => L("drive.state.notAnswering"),
            "detached" when !string.IsNullOrEmpty(d.State.Detail) => L("drive.state.cannotOpen"),
            "detached" => L("drive.state.detached"),
            "unindexed" when d.ReadOnly => L("drive.state.readOnly"),
            "unindexed" => L("drive.state.waiting"),
            _ => d.State.State,
        };
    }

    static TextBlock Heading(string s) => new()
    {
        Text = s, FontWeight = FontWeights.SemiBold, Opacity = 0.6, Margin = new Thickness(8, 14, 8, 4),
    };

    Button PlaceButton(Place p, string glyph, string name, string? state, string? used, double fraction, bool full, Drive? drive)
    {
        var chosen = lib.Place == p;
        var content = new Grid { ColumnSpacing = 10 };
        content.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        content.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        content.Children.Add(new FontIcon { Glyph = glyph, FontSize = 18, VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 2, 0, 0) });
        var text = new StackPanel { Spacing = 2 };
        text.Children.Add(new TextBlock { Text = name, FontWeight = chosen ? FontWeights.SemiBold : FontWeights.Normal, TextTrimming = TextTrimming.CharacterEllipsis });
        if (state != null)
            text.Children.Add(new TextBlock { Text = state, FontSize = 12, Opacity = 0.65, TextWrapping = TextWrapping.Wrap });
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
        b.Click += (_, _) =>
        {
            if (drive != null && drive.State.State == "locked") { _ = Unlock(drive); return; }
            if (drive != null && drive.State.State == "not_answering")
            {
                ShowBanner(L("drive.notAnswering.title"), F("drive.notAnswering.body", drive.Mount.TrimEnd('\\')), InfoBarSeverity.Warning);
                return;
            }
            lib.Place = p;
            RebuildSidebar();
            Search(keepSelection: false);
        };
        if (drive != null && drive.State.State != "not_answering") b.ContextFlyout = DriveMenu(drive);
        return b;
    }

    MenuFlyout DriveMenu(Drive d)
    {
        var m = new MenuFlyout();
        void Add(string text, Action a)
        {
            var i = new MenuFlyoutItem { Text = text };
            i.Click += (_, _) => a();
            m.Items.Add(i);
        }
        Add(L("drive.about"), () => _ = AboutDrive(d));
        m.Items.Add(new MenuFlyoutSeparator());
        if (d.State.State == "unindexed") Add(L("drive.index"), () => IndexDrive(d));
        if (d.State.State == "locked") Add(L("drive.unlock"), () => _ = Unlock(d));
        Add(L("drive.eject"), () => _ = Eject(d));
        return m;
    }

    void IndexDrive(Drive d)
    {
        var mount = d.Mount;
        busy[mount] = L("drive.busy.indexing");
        RebuildSidebar();
        _ = Task.Run(() =>
        {
            try { engine.IndexDrive(mount); return (string?)null; }
            catch (EngineException e) { return e.Message; }
        }).ContinueWith(t => DispatcherQueue.TryEnqueue(() =>
        {
            busy.Remove(mount);
            if (t.Result != null) ShowBanner(d.Name, t.Result, InfoBarSeverity.Warning);
            Poll();
            Search();
        }));
    }

    async Task Eject(Drive d)
    {
        busy[d.Mount] = L("drive.busy.ejecting");
        RebuildSidebar();
        var error = await Task.Run(() =>
        {
            try { engine.DriveEject(d.Mount); return (string?)null; }
            catch (EngineException e) { return e.Message; }
        });
        busy.Remove(d.Mount);
        if (error != null) ShowBanner(d.Name, error, InfoBarSeverity.Warning);
        Poll();
    }

    async Task Unlock(Drive d)
    {
        var box = new PasswordBox { PlaceholderText = "Passphrase" };
        var panel = new StackPanel { Spacing = 10 };
        panel.Children.Add(new TextBlock { Text = L("drive.unlock.help"), TextWrapping = TextWrapping.Wrap });
        panel.Children.Add(box);
        var dialog = new ContentDialog
        {
            Title = F("drive.unlock.title", d.Name),
            Content = panel,
            PrimaryButtonText = L("drive.unlock"),
            CloseButtonText = L("action.cancel"),
            DefaultButton = ContentDialogButton.Primary,
            XamlRoot = root.XamlRoot,
        };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary || box.Password.Length == 0) return;
        var pass = box.Password;
        busy[d.Mount] = L("drive.busy.unlocking");
        RebuildSidebar();
        var error = await Task.Run(() =>
        {
            try { engine.DriveUnlock(d.Mount, pass); return (string?)null; }
            catch (EngineException e) { return e.Message; }
        });
        busy.Remove(d.Mount);
        if (error != null) ShowBanner(d.Name, error, InfoBarSeverity.Warning);
        Poll();
        Search();
    }

    async Task AboutDrive(Drive d)
    {
        var used = d.TotalBytes - Math.Min(d.FreeBytes, d.TotalBytes);
        var lines = new List<string>
        {
            F("drive.info.space", Format.Size(used), Format.Size(d.TotalBytes), Format.Size(d.FreeBytes)),
            F("drive.info.format", d.FsType),
            F("drive.info.state", StateText(d)),
        };
        if (d.Entries > 0) lines.Add(F("drive.info.files", Strings.Count((long)d.Entries, "file")));
        if (d.IndexPath != null)
            lines.Add(d.OnDrive ? F("drive.info.indexOn", Format.Size(d.IndexBytes)) : F("drive.info.indexMac", Format.Size(d.IndexBytes)));
        if (d.LastScan is long ls && ls > 0) lines.Add(F("drive.info.checked", Format.Date(ls)));
        if (d.ReadOnly) lines.Add(L("drive.info.readOnly"));
        if (d.Encrypted) lines.Add(L("drive.info.encrypted"));
        var dialog = new ContentDialog
        {
            Title = d.Name,
            Content = new TextBlock { Text = string.Join("\n", lines), TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true },
            CloseButtonText = L("action.done"),
            XamlRoot = root.XamlRoot,
        };
        await dialog.ShowAsync();
    }
}
