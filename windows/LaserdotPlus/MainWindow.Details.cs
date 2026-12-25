using LaserdotKit;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Graphics.Imaging;
using static LaserdotPlus.Strings;

namespace LaserdotPlus;

/// The side panel: the chosen file's picture and everything the engine read
/// from it. A value with a filter is a link: it shows the files that share
/// it (codec:h264, res:4k, camera:"…").
public sealed partial class MainWindow
{
    int detailsGen;
    CancellationTokenSource? previewCancel;

    void ShowDetails(Hit? h, int count = 0)
    {
        var gen = ++detailsGen;
        previewCancel?.Cancel();
        details.Children.Clear();
        if (h == null)
        {
            details.Children.Add(new TextBlock
            {
                Text = count > 1 ? Strings.Count(count, "file") : L("details.chooseFile"),
                Opacity = 0.7, TextWrapping = TextWrapping.Wrap,
            });
            ShowNothingChosen(count);
            return;
        }
        if (!h.IsDir && Pictures.CanShow(h.Kind, h.Name))
        {
            var image = new Image { MaxHeight = 260, Stretch = Microsoft.UI.Xaml.Media.Stretch.Uniform, HorizontalAlignment = HorizontalAlignment.Left };
            details.Children.Add(image);
            var cts = previewCancel = new CancellationTokenSource();
            _ = LoadPreview(h, image, cts.Token);
        }
        details.Children.Add(new TextBlock { Text = h.Name, FontSize = 18, FontWeight = FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true });
        details.Children.Add(new TextBlock { Text = (h.IsDir ? KindText("folder") : KindText(h.Kind)) + (h.IsDir ? "" : " · " + Format.Size(h.Size)), Opacity = 0.7 });
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        var open = new Button { Content = L("action.open") };
        open.Click += (_, _) => Shell.Open(h.Path);
        var show = new Button { Content = L("action.reveal") };
        show.Click += (_, _) => Shell.ShowInExplorer(h.Path);
        buttons.Children.Add(open);
        buttons.Children.Add(show);
        details.Children.Add(buttons);
        AddSection(L("details.fold.dates"), new (string, string, string?)[] { (L("details.modified"), Format.Date(h.Modified), null), (L("details.created"), Format.Date(h.Created), null) });
        _ = Task.Run(() => { try { return engine.Details(h.Path); } catch (EngineException) { return null; } })
            .ContinueWith(t => DispatcherQueue.TryEnqueue(() =>
            {
                if (gen != detailsGen || t.Result == null) return;
                // As on the Mac: the engine's dates are shown once (ours, above).
                foreach (var s in t.Result.Sections.Where(s => s.Id != "dates"))
                    AddSection(SectionTitle(s.Id), s.Rows.Select(r => (KeyName(r.Key), r.Value == "yes" ? L("details.yes") : r.Value, r.Filter)));
                AddSection(L("details.where"), new (string, string, string?)[] { (L("details.fullPath"), h.Path, null) });
                AddPlace(t.Result, buttons);
                ShowMore(h, gen);
                DetailsDone?.Invoke();
            }));
    }

    public event Action? DetailsDone;

    /// The parts that add more to the panel (related files, frames…).
    partial void ShowMore(Hit h, int gen);
    partial void ShowNothingChosen(int count);

    static string KindText(string kind) => Get("kind." + kind) ?? (kind.Length == 0 ? kind : char.ToUpperInvariant(kind[0]) + kind[1..]);

    void AddSection(string title, IEnumerable<(string Key, string Value, string? Filter)> rows)
    {
        var list = rows.Where(r => !string.IsNullOrEmpty(r.Value)).ToList();
        if (list.Count == 0) return;
        details.Children.Add(new TextBlock { Text = title, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 10, 0, 0) });
        foreach (var (k, v, filter) in list)
        {
            var g = new Grid { ColumnSpacing = 10 };
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(110) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            g.Children.Add(new TextBlock { Text = k, Opacity = 0.65, TextWrapping = TextWrapping.Wrap });
            FrameworkElement val;
            if (!string.IsNullOrEmpty(filter))
            {
                var link = new HyperlinkButton { Content = new TextBlock { Text = v, TextWrapping = TextWrapping.Wrap }, Padding = new Thickness(0) };
                ToolTipService.SetToolTip(link, L("details.link.help"));
                var f = filter;
                link.Click += (_, _) => FilterBy(f, v);
                val = link;
            }
            else val = new TextBlock { Text = v, TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true };
            Grid.SetColumn(val, 1);
            g.Children.Add(val);
            details.Children.Add(g);
        }
    }

    /// A detail link: only the files with this value (its group's choice).
    void FilterBy(string filter, string label)
    {
        var colon = filter.IndexOf(':');
        var group = colon > 0 ? filter[..colon].TrimStart('-') : filter;
        lib.Set(group, filter, label);
        Search(keepSelection: true);
    }

    /// The engine's part titles, as the Mac app words them ("file" is the
    /// format: the file itself is described above).
    static string SectionTitle(string id)
    {
        var t = Get("details.section." + id) ?? (id.Length == 0 ? id : char.ToUpperInvariant(id[0]) + id[1..]);
        return t == (Get("details.fold.file") ?? "File") ? L("details.fold.format") : t;
    }

    static string KeyName(string k)
    {
        if (Get("details.key." + k) is { } s) return s;
        var last = k[(k.LastIndexOf('.') + 1)..].Replace('_', ' ');
        return last.Length == 0 ? k : char.ToUpperInvariant(last[0]) + last[1..];
    }

    /// The panel's picture, decoded by the app at the panel's size, off the
    /// UI thread, in memory only.
    async Task LoadPreview(Hit h, Image image, CancellationToken cancel)
    {
        var bmp = await Pictures.Load(h.Path, h.Kind, h.Size, h.Modified, 720, cancel);
        if (cancel.IsCancellationRequested) return;
        if (bmp == null) { details.Children.Remove(image); return; }
        var src = new SoftwareBitmapSource();
        await src.SetBitmapAsync(SoftwareBitmap.Convert(bmp, BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied));
        if (!cancel.IsCancellationRequested) image.Source = src;
    }
}
