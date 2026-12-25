using LaserdotKit;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Windows.ApplicationModel.DataTransfer;
using static LaserdotPlus.Strings;
using VirtualKey = Windows.System.VirtualKey;

namespace LaserdotPlus;

/// What can be done with the chosen files: open, show in File Explorer,
/// copy their paths, move them to the Recycle Bin (Ctrl+Z puts them back) —
/// never deleted. Select All loads the rest of the results first.
public sealed partial class MainWindow
{
    /// What Ctrl+Z undoes: the last move to the Recycle Bin, or the last rename.
    Func<Task>? undo;

    MenuFlyout FileMenu()
    {
        var m = new MenuFlyout();
        m.Opening += (_, _) =>
        {
            m.Items.Clear();
            var chosen = Selected().ToList();
            var n = chosen.Count;
            if (n == 0) return;
            void Add(string text, string glyph, Action a)
            {
                var i = new MenuFlyoutItem { Text = text, Icon = new FontIcon { Glyph = glyph } };
                i.Click += (_, _) => a();
                m.Items.Add(i);
            }
            Add(n == 1 ? L("action.open") : F("action.openMany", n), "\uE8E5", OpenSelected);
            Add(n == 1 ? L("action.reveal") : F("action.revealMany", n), "\uEC50", RevealSelected);
            Add(n == 1 ? L("action.copy") : F("action.copyMany", n), "\uE8C8", CopyPaths);
            if (n == 1 && !chosen[0].IsDir)
            {
                m.Items.Add(new MenuFlyoutSeparator());
                Add(L("action.similar"), "\uE721", () => _ = FindSimilar(chosen[0]));
            }
            m.Items.Add(new MenuFlyoutSeparator());
            Add(n == 1 ? L("action.trash") : F("action.trashMany", n), "\uE74D", RecycleSelected);
        };
        return m;
    }

    void FilesKeyDown(object sender, KeyRoutedEventArgs e)
    {
        var ctrl = Microsoft.UI.Input.InputKeyboardSource.GetKeyStateForCurrentThread(VirtualKey.Control).HasFlag(Windows.UI.Core.CoreVirtualKeyStates.Down);
        switch (e.Key)
        {
            case VirtualKey.Enter: OpenSelected(); break;
            case VirtualKey.Delete: RecycleSelected(); break;
            case VirtualKey.C when ctrl: CopyPaths(); break;
            default: return;
        }
        e.Handled = true;
    }

    void OpenSelected()
    {
        foreach (var h in Selected().Take(10)) Shell.Open(h.Path);
    }

    void RevealSelected()
    {
        foreach (var h in Selected().Take(10)) Shell.ShowInExplorer(h.Path);
    }

    /// The paths go to the clipboard only (the user's own act); nothing is
    /// kept by the app.
    void CopyPaths()
    {
        var paths = Selected().Select(h => h.Path).ToList();
        if (paths.Count == 0) return;
        var data = new DataPackage();
        data.SetText(string.Join(Environment.NewLine, paths));
        Clipboard.SetContent(data);
    }

    void RecycleSelected() => Recycle(Selected().Select(h => h.Path).ToList());

    void Recycle(List<string> paths)
    {
        if (paths.Count == 0) return;
        _ = Task.Run(() =>
        {
            // One batch; what left its place was moved.
            Shell.Recycle(paths);
            return paths.Where(p => !File.Exists(p) && !Directory.Exists(p)).ToList();
        }).ContinueWith(t => DispatcherQueue.TryEnqueue(() =>
        {
            var moved = t.Result;
            undo = moved.Count > 0 ? () => Restore(moved) : null;
            var failed = paths.Count - moved.Count;
            var title = failed == 0 ? F("notice.trashed", moved.Count) : F("notice.trashedSome", moved.Count, failed);
            ShowBanner(title, "", failed == 0 ? InfoBarSeverity.Success : InfoBarSeverity.Warning,
                action: moved.Count > 0 ? (L("action.undo"), () => _ = Undo()) : null);
            // Gone from the results at once; the engine follows.
            var gone = moved.ToHashSet(StringComparer.OrdinalIgnoreCase);
            foreach (var h in results.Where(h => gone.Contains(h.Path)).ToList()) results.Remove(h);
            Search();
        }));
    }

    /// Ctrl+Z: undoes the last move to the Recycle Bin or rename.
    async Task Undo()
    {
        var u = undo;
        undo = null;
        if (u != null) await u();
    }

    /// Puts files moved to the Recycle Bin back.
    async Task Restore(List<string> paths)
    {
        var n = await RecycleBin.Restore(paths);
        var missing = paths.Count - n;
        ShowBanner(missing == 0 ? F("notice.restored", n) : F("notice.restoredSome", n, missing, L("notice.restore.gone")), "",
            missing == 0 ? InfoBarSeverity.Success : InfoBarSeverity.Warning);
        Search();
    }

    /// Loads the rest of the results (up to 200,000), then selects them all.
    public async Task SelectAll()
    {
        const int cap = 200_000;
        var target = (int)Math.Min(results.Total, (ulong)cap);
        if (results.Count < target)
        {
            ShowBanner(L("notice.selectingAll"), "", InfoBarSeverity.Informational, fade: false);
            var (q, sort, reverse, gen) = (lib.Query(), lib.Sort, lib.Reverse, generation);
            var have = results.Count;
            var more = await Task.Run(() =>
            {
                var all = new List<Hit>();
                try
                {
                    while (have + all.Count < target)
                    {
                        var page = sort == "opened"
                            ? engine.ByOpened(q, have + all.Count, 5000, reverse)
                            : engine.Search(q, sort, reverse, have + all.Count, 5000);
                        if (page.Hits.Count == 0) break;
                        all.AddRange(page.Hits);
                    }
                }
                catch (EngineException) { }
                return all;
            });
            if (gen != generation)
            {
                ShowBanner(L("notice.selectAllAgain"), "", InfoBarSeverity.Warning);
                return;
            }
            foreach (var h in more) results.Add(h);
            banner.IsOpen = false;
        }
        views.Current.SelectAll();
        if (results.Total > (ulong)cap)
            ShowBanner(F("notice.selectedSome", cap.ToString("N0"), results.Total.ToString("N0")), "", InfoBarSeverity.Informational);
    }

    /// Right-click ▸ Find Similar: the engine's words for files like this one.
    async Task FindSimilar(Hit h)
    {
        var q = await Task.Run(() => engine.Similar(h.Path));
        if (string.IsNullOrEmpty(q)) return;
        lib.Filters.Clear();
        lib.Excluded.Clear();
        SetSearchText(q);
        Search(keepSelection: false);
    }

    Button ToolsButton()
    {
        var m = new MenuFlyout();
        var index = new MenuFlyoutItem { Text = L("menu.indexFolder"), Icon = new FontIcon { Glyph = "\uE8B7" } };
        index.Click += (_, _) => _ = IndexFolder();
        m.Items.Add(index);
        AddTools(m);
        AddUpdates(m);
        return new DropDownButton { Content = new FontIcon { Glyph = "\uE90F", FontSize = 16 }, Flyout = m };
    }

    /// The parts' tools (Clean Up, Review, Compare Places…) add themselves.
    partial void AddTools(MenuFlyout m);

    async Task IndexFolder()
    {
        var picker = new Windows.Storage.Pickers.FolderPicker();
        picker.FileTypeFilter.Add("*");
        WinRT.Interop.InitializeWithWindow.Initialize(picker, WinRT.Interop.WindowNative.GetWindowHandle(this));
        var folder = await picker.PickSingleFolderAsync();
        if (folder == null) return;
        var path = folder.Path;
        _ = Task.Run(() =>
        {
            try { engine.Index(path); return (string?)null; }
            catch (EngineException e) { return e.Message; }
        }).ContinueWith(t => DispatcherQueue.TryEnqueue(() =>
        {
            if (t.Result != null) ShowBanner(L("menu.indexFolder"), t.Result, InfoBarSeverity.Warning);
            Search();
        }));
    }
}
