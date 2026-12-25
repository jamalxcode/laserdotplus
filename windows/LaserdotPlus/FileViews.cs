using System.Collections.ObjectModel;
using LaserdotKit;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Data;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Markup;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Foundation;
using Windows.Graphics.Imaging;

namespace LaserdotPlus;

/// The results, as more are needed: the list and the grid ask for the next
/// page when they scroll near the end (the engine sorts; 500 at a time).
sealed class HitCollection : ObservableCollection<Hit>, ISupportIncrementalLoading
{
    public ulong Total { get; set; }
    public Func<int, Task<List<Hit>>>? More { get; set; }
    bool loading;

    public bool HasMoreItems => More != null && (ulong)Count < Total && !loading;

    public IAsyncOperation<LoadMoreItemsResult> LoadMoreItemsAsync(uint count) =>
        System.Runtime.InteropServices.WindowsRuntime.AsyncInfo.Run(async _ =>
        {
            if (More == null || loading) return new LoadMoreItemsResult { Count = 0 };
            loading = true;
            try
            {
                var page = await More(Count);
                foreach (var h in page) Add(h);
                if (page.Count == 0) Total = (ulong)Count;
                return new LoadMoreItemsResult { Count = (uint)page.Count };
            }
            finally { loading = false; }
        });
}

/// The two views of the results — a list with columns and a grid of
/// pictures — built from templates so only the rows on screen exist.
/// Pictures load a moment after a row appears, only if it is still there
/// (scrolling past thousands of files reads none of them).
sealed class FileViews
{
    public readonly ListView List;
    public readonly GridView Grid;
    public double Tile { get; private set; } = 160;
    public event Action<Hit>? Opened;

    const string Ns = "xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'";

    static readonly string RowXaml = $@"<DataTemplate {Ns}>
  <Grid ColumnSpacing='12' Height='34'>
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width='26'/><ColumnDefinition Width='3*'/><ColumnDefinition Width='80'/>
      <ColumnDefinition Width='120'/><ColumnDefinition Width='2*'/>
    </Grid.ColumnDefinitions>
    <Grid Width='26' Height='26'>
      <FontIcon FontFamily='Segoe Fluent Icons,Segoe MDL2 Assets' FontSize='16'/>
      <Image Stretch='UniformToFill'/>
    </Grid>
    <TextBlock Grid.Column='1' VerticalAlignment='Center' TextTrimming='CharacterEllipsis'/>
    <TextBlock Grid.Column='2' VerticalAlignment='Center' TextAlignment='Right' Opacity='0.75'/>
    <TextBlock Grid.Column='3' VerticalAlignment='Center' Opacity='0.75'/>
    <TextBlock Grid.Column='4' VerticalAlignment='Center' TextTrimming='CharacterEllipsis' Opacity='0.75'/>
  </Grid>
</DataTemplate>";

    static readonly string TileXaml = $@"<DataTemplate {Ns}>
  <Grid Padding='4' RowSpacing='4'>
    <Grid.RowDefinitions><RowDefinition Height='*'/><RowDefinition Height='Auto'/></Grid.RowDefinitions>
    <Border CornerRadius='6' Background='{{ThemeResource SubtleFillColorSecondaryBrush}}'>
      <Grid>
        <FontIcon FontFamily='Segoe Fluent Icons,Segoe MDL2 Assets' FontSize='40' Opacity='0.6'/>
        <Image Stretch='Uniform'/>
      </Grid>
    </Border>
    <TextBlock Grid.Row='1' TextAlignment='Center' TextTrimming='CharacterEllipsis' TextWrapping='Wrap' MaxLines='2' FontSize='12'/>
  </Grid>
</DataTemplate>";

    public FileViews()
    {
        var stretch = new Style(typeof(ListViewItem));
        stretch.Setters.Add(new Setter(Control.HorizontalContentAlignmentProperty, HorizontalAlignment.Stretch));
        List = new ListView
        {
            SelectionMode = ListViewSelectionMode.Extended,
            ItemTemplate = (DataTemplate)XamlReader.Load(RowXaml),
            ItemContainerStyle = stretch,
            IncrementalLoadingThreshold = 3,
        };
        Grid = new GridView
        {
            SelectionMode = ListViewSelectionMode.Extended,
            ItemTemplate = (DataTemplate)XamlReader.Load(TileXaml),
            IncrementalLoadingThreshold = 3,
            Visibility = Visibility.Collapsed,
        };
        List.ContainerContentChanging += (_, a) => Fill(a, list: true);
        Grid.ContainerContentChanging += (_, a) => Fill(a, list: false);
        List.DoubleTapped += (_, _) => { if (List.SelectedItem is Hit h) Opened?.Invoke(h); };
        Grid.DoubleTapped += (_, _) => { if (Grid.SelectedItem is Hit h) Opened?.Invoke(h); };
    }

    public bool IsGrid => Grid.Visibility == Visibility.Visible;
    public ListViewBase Current => IsGrid ? Grid : List;

    public void SetItems(HitCollection items)
    {
        List.ItemsSource = items;
        Grid.ItemsSource = items;
    }

    /// Shows the list or the grid, keeping the chosen files.
    public void Show(bool grid)
    {
        if (grid == IsGrid) return;
        var chosen = Current.SelectedItems.ToList();
        Grid.Visibility = grid ? Visibility.Visible : Visibility.Collapsed;
        List.Visibility = grid ? Visibility.Collapsed : Visibility.Visible;
        var to = Current;
        to.SelectedItems.Clear();
        foreach (var o in chosen) to.SelectedItems.Add(o);
        if (chosen.Count > 0) to.ScrollIntoView(chosen[0]);
    }

    public void SetTile(double size)
    {
        Tile = size;
        if (Grid.ItemsPanelRoot is ItemsWrapGrid w)
        {
            w.ItemWidth = size;
            w.ItemHeight = size + 36;
        }
    }

    static readonly FontFamily Icons = new("Segoe Fluent Icons,Segoe MDL2 Assets");

    public static string Glyph(string kind, bool isDir) => isDir ? "\uE8B7" : kind switch
    {
        "video" => "\uE714",
        "image" => "\uEB9F",
        "audio" => "\uE8D6",
        "document" => "\uE8A5",
        "archive" => "\uF012",
        "app" => "\uECAA",
        _ => "\uE7C3",
    };

    sealed class Slot
    {
        public CancellationTokenSource? Cancel;
        public string? Path;
    }

    void Fill(ContainerContentChangingEventArgs a, bool list)
    {
        if (a.ItemContainer.Tag is not Slot slot) a.ItemContainer.Tag = slot = new Slot();
        if (a.InRecycleQueue || a.Item is not Hit h)
        {
            slot.Cancel?.Cancel();
            slot.Path = null;
            return;
        }
        var root = (Panel)a.ItemContainer.ContentTemplateRoot;
        Image image;
        FontIcon icon;
        if (list)
        {
            var box = (Grid)root.Children[0];
            icon = (FontIcon)box.Children[0];
            image = (Image)box.Children[1];
            ((TextBlock)root.Children[1]).Text = h.Name;
            ((TextBlock)root.Children[2]).Text = h.IsDir ? "" : Format.Size(h.Size);
            ((TextBlock)root.Children[3]).Text = Format.Date(h.Modified);
            ((TextBlock)root.Children[4]).Text = Format.Where(h.Path);
        }
        else
        {
            root.Width = Tile;
            root.Height = Tile + 36;
            var inner = (Grid)((Border)root.Children[0]).Child;
            icon = (FontIcon)inner.Children[0];
            image = (Image)inner.Children[1];
            ((TextBlock)root.Children[1]).Text = h.Name;
            ToolTipService.SetToolTip(root, h.Name);
            root.PointerMoved -= Scrub;
            root.PointerExited -= ScrubEnd;
            if (h.Kind == "video")
            {
                root.PointerMoved += Scrub;
                root.PointerExited += ScrubEnd;
            }
        }
        icon.Glyph = Glyph(h.Kind, h.IsDir);
        icon.Visibility = Visibility.Visible;
        image.Source = null;
        slot.Cancel?.Cancel();
        slot.Path = h.Path;
        if (h.IsDir || !Pictures.CanShow(h.Kind, h.Name)) return;
        var cts = slot.Cancel = new CancellationTokenSource();
        var width = list ? 64 : (int)(Tile * 2);
        _ = ShowPicture(h, image, icon, slot, cts.Token, width, -1);
    }

    static async Task ShowPicture(Hit h, Image image, FontIcon icon, Slot slot, CancellationToken cancel, int width, double at)
    {
        if (Pictures.Cached(h.Path, h.Size, h.Modified, width, at) is null)
        {
            // Only for rows that stay on screen.
            try { await Task.Delay(120, cancel); } catch (OperationCanceledException) { return; }
        }
        var bmp = await Pictures.Load(h.Path, h.Kind, h.Size, h.Modified, width, cancel, at);
        if (bmp == null || cancel.IsCancellationRequested || slot.Path != h.Path) return;
        var src = new SoftwareBitmapSource();
        try { await src.SetBitmapAsync(SoftwareBitmap.Convert(bmp, BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied)); }
        catch (Exception e) { Pictures.LastError = $"show: {e.GetType().Name} 0x{e.HResult:X8}"; return; }
        if (cancel.IsCancellationRequested || slot.Path != h.Path) return;
        image.Source = src;
        icon.Visibility = Visibility.Collapsed;
    }

    // Videos flip under the pointer: ten frames across the tile's width.
    static readonly Dictionary<string, double> lengths = new();

    async void Scrub(object sender, PointerRoutedEventArgs e)
    {
        var root = (Panel)sender;
        if (FindContainer(root) is not { Tag: Slot slot, Content: Hit hit }) return;
        var x = e.GetCurrentPoint(root).Position.X;
        var step = Math.Clamp((int)(x / Math.Max(root.ActualWidth, 1) * 10), 0, 9);
        if (!lengths.TryGetValue(hit.Path, out var secs))
            lengths[hit.Path] = secs = await Pictures.VideoSeconds(hit.Path);
        if (secs <= 0 || slot.Path != hit.Path) return;
        var inner = (Grid)((Border)root.Children[0]).Child;
        slot.Cancel?.Cancel();
        var cts = slot.Cancel = new CancellationTokenSource();
        _ = ShowPicture(hit, (Image)inner.Children[1], (FontIcon)inner.Children[0], slot, cts.Token, (int)(Tile * 2), Math.Round(secs * (step + 0.5) / 10, 1));
    }

    void ScrubEnd(object sender, PointerRoutedEventArgs e) { }

    static SelectorItem? FindContainer(DependencyObject o)
    {
        while (o != null && o is not SelectorItem) o = VisualTreeHelper.GetParent(o);
        return o as SelectorItem;
    }
}
