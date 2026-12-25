using LaserdotKit;
using Microsoft.UI.Xaml.Controls;
using static LaserdotPlus.Strings;

namespace LaserdotPlus;

/// What Clean Up asks of the main window: the engine, the place, moving to
/// the Recycle Bin (Ctrl+Z puts them back), renaming (undoable too), and
/// showing a file.
public sealed partial class MainWindow
{
    CleanUpWindow? cleanUp;

    partial void AddTools(MenuFlyout m)
    {
        var item = new MenuFlyoutItem { Text = L("cleanup.title") is var t && t != "cleanup.title" ? t : "Clean Up…", Icon = new FontIcon { Glyph = "\uE74D" } };
        item.Click += (_, _) => OpenCleanUp();
        m.Items.Insert(0, item);
    }

    public CleanUpWindow OpenCleanUp()
    {
        if (cleanUp == null)
        {
            cleanUp = new CleanUpWindow(this);
            cleanUp.Closed += (_, _) => cleanUp = null;
        }
        cleanUp.Activate();
        return cleanUp;
    }

    internal Engine Engine => engine;
    internal string PlaceToken => lib.Place.Token ?? "";
    internal string PlaceTitle => lib.Place switch
    {
        Place.OnDrive d => d.Name,
        Place.ThisPC => L("place.thisMac"),
        _ => L("place.everywhere"),
    };

    /// Where a walk of the disk starts: the chosen drive, or "" (every place).
    internal string PlacePath => lib.Place is Place.OnDrive od ? drives.FirstOrDefault(d => d.Name == od.Name)?.Mount ?? "" : "";

    internal IReadOnlyList<Drive> DrivesNow => drives;

    /// Moves paths to the Recycle Bin, 500 at a time, off the UI thread;
    /// returns those that moved. Ctrl+Z (or Undo) puts them back.
    internal async Task<List<string>> MoveToRecycleBin(List<string> paths, Action<int, int>? progress = null)
    {
        var moved = await Task.Run(() =>
        {
            var done = new List<string>();
            for (var i = 0; i < paths.Count; i += 500)
            {
                var batch = paths.Skip(i).Take(500).ToList();
                Shell.Recycle(batch);
                done.AddRange(batch.Where(p => !File.Exists(p) && !Directory.Exists(p)));
                var n = Math.Min(i + 500, paths.Count);
                DispatcherQueue.TryEnqueue(() => progress?.Invoke(n, paths.Count));
            }
            return done;
        });
        if (moved.Count > 0)
        {
            undo = () => Restore(moved);
            ShowBanner(F("notice.trashed", moved.Count), "", Microsoft.UI.Xaml.Controls.InfoBarSeverity.Success,
                action: (L("action.undo"), () => _ = Undo()));
        }
        Search();
        return moved;
    }

    /// Renames (from, to) pairs; Ctrl+Z puts the old names back. Returns how many.
    internal async Task<int> RenameAll(List<(string From, string To)> pairs)
    {
        var done = await Task.Run(() =>
        {
            var ok = new List<(string From, string To)>();
            foreach (var (from, to) in pairs)
            {
                try
                {
                    if (File.Exists(to) || Directory.Exists(to)) continue;
                    File.Move(from, to);
                    ok.Add((from, to));
                }
                catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { }
            }
            return ok;
        });
        if (done.Count > 0)
        {
            undo = async () =>
            {
                var back = await Task.Run(() => done.Count(p =>
                {
                    try
                    {
                        if (File.Exists(p.From)) return false;
                        File.Move(p.To, p.From);
                        return true;
                    }
                    catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { return false; }
                }));
                ShowBanner(F("sweep.renameAll.undoSome", back, done.Count - back), "", Microsoft.UI.Xaml.Controls.InfoBarSeverity.Success);
                Search();
            };
            ShowBanner(F("sweep.renameAll.done", done.Count), "", Microsoft.UI.Xaml.Controls.InfoBarSeverity.Success,
                action: (L("action.undo"), () => _ = Undo()));
        }
        Search();
        return done.Count;
    }

    internal Task UndoLast() => Undo();

    internal void ShowFile(Hit h)
    {
        ShowDetails(h);
        Activate();
    }
}
