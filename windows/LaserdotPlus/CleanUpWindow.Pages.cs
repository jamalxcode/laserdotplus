using LaserdotKit;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using static LaserdotPlus.Strings;

namespace LaserdotPlus;

public sealed partial class CleanUpWindow
{
    // MARK: duplicates

    sealed class DupeState
    {
        public List<DupeGroup> Groups = new();
        public HashSet<string> Keep = new(StringComparer.OrdinalIgnoreCase);
        public bool Running;
    }

    readonly DupeState dupes = new();
    Page? dupePage;
    Action? dupeChanged;

    /// Three ready-made looks, as on the Mac: Quick — files over 1 GB, exact
    /// copies; Thorough — over 100 MB, look-alikes too; Everything.
    static (ulong MinBytes, bool Similar) Preset(string p) => p switch
    {
        "quick" => (1_000_000_000, false),
        "thorough" => (100_000_000, true),
        _ => (1, true),
    };

    string dupePreset = "thorough";

    FrameworkElement DuplicatesPage()
    {
        var p = dupePage = new Page(L("dupes.intro"));
        p.Options.Children.Add(PlaceLabel());
        p.Options.Children.Add(Choice(new[] { "quick", "thorough", "everything" }.Select(x => (x, L("dupes.preset." + x))), dupePreset, v => dupePreset = v));
        var find = new Button { Content = L("dupes.find"), Style = (Style)Application.Current.Resources["AccentButtonStyle"] };
        var stop = new Button { Content = L("dupes.stop"), Visibility = Visibility.Collapsed };
        ToolTipService.SetToolTip(stop, L("dupes.stop.help"));
        stop.Click += (_, _) => _ = Task.Run(engine.StopDuplicates);
        p.Options.Children.Add(find);
        p.Options.Children.Add(stop);

        // Which copy stays, in every group at once.
        var keepRule = new DropDownButton { Content = L("dupes.keep") };
        ToolTipService.SetToolTip(keepRule, L("dupes.keep.help"));
        var rules = new MenuFlyout();
        foreach (var rule in new[] { "best", "oldest", "newest" })
        {
            var i = new MenuFlyoutItem { Text = L("dupes.keep." + rule) };
            var r = rule;
            i.Click += (_, _) => KeepBy(r);
            rules.Items.Add(i);
        }
        keepRule.Flyout = rules;
        var trash = new Button { Style = (Style)Application.Current.Resources["AccentButtonStyle"], IsEnabled = false };
        p.Actions.Children.Add(keepRule);
        p.Actions.Children.Add(trash);
        dupeChanged = () =>
        {
            var remove = ToRemove();
            ulong bytes = 0;
            foreach (var m in remove) bytes += m.Size;
            trash.Content = F("dupes.trashN", Strings.Count(remove.Count, "copy"), Format.Size(bytes));
            trash.IsEnabled = remove.Count > 0 && !dupes.Running;
            p.Chosen.Text = dupes.Groups.Count == 0 ? "" :
                F("dupes.summary", Strings.Count(dupes.Groups.Count, "group"), Strings.Count(remove.Count, "copy"), Format.Size(bytes));
        };
        find.Click += async (_, _) =>
        {
            find.IsEnabled = false;
            stop.Visibility = Visibility.Visible;
            await FindDuplicates();
            find.IsEnabled = true;
            find.Content = L("dupes.again");
            stop.Visibility = Visibility.Collapsed;
        };
        trash.Click += async (_, _) => await TrashCopies();
        dupeChanged();
        return p.Root;
    }

    public async Task FindDuplicates()
    {
        var p = dupePage!;
        var (min, similar) = Preset(dupePreset);
        var options = new DupeOptions { Scope = main.PlaceToken, MinSize = min, Exact = true, Images = similar, Videos = similar };
        dupes.Running = true;
        dupes.Groups = new();
        dupes.Keep.Clear();
        ShowGroups();
        p.Busy.Visibility = Visibility.Visible;
        p.Status.Text = L("dupes.scanning");
        pollDupes = () => _ = Task.Run(() => (engine.DupeProgress(), engine.DupesFound())).ContinueWith(t => DispatcherQueue.TryEnqueue(() =>
        {
            if (!dupes.Running) return;
            var (pr, found) = t.Result;
            if (pr != null)
                p.Status.Text = (Get("dupes.phase." + pr.Phase) ?? pr.Phase) + (pr.Total > 0 ? $" · {pr.Done:N0} / {pr.Total:N0}" : "")
                    + (found.Count > 0 ? " · " + F("dupes.soFar", Strings.Count(found.Count, "group")) : "");
        }));
        poll.Start();
        DupeReport? report = null;
        string? error = null;
        try { report = await Task.Run(() => engine.FindDuplicates(options)); }
        catch (EngineException e) { error = e.Message; }
        pollDupes = null;
        dupes.Running = false;
        p.Busy.Visibility = Visibility.Collapsed;
        if (report == null)
        {
            p.Status.Text = error ?? "";
            dupeChanged?.Invoke();
            return;
        }
        dupes.Groups = report.Groups;
        // The engine's recommendation: the best copy of each group stays.
        foreach (var g in report.Groups)
            foreach (var m in g.Members.Where(m => m.Keep)) dupes.Keep.Add(m.Path);
        foreach (var g in report.Groups.Where(g => !g.Members.Any(m => dupes.Keep.Contains(m.Path))))
            dupes.Keep.Add(g.Members[0].Path);
        p.Status.Text = report.Groups.Count == 0 ? L("dupes.none")
            : F("dupes.summary", Strings.Count(report.Groups.Count, "group"), Strings.Count(ToRemove().Count, "copy"), Format.Size(report.Reclaimable));
        ShowGroups();
    }

    List<DupeMember> ToRemove() => dupes.Groups.SelectMany(g => g.Members.Where(m => !dupes.Keep.Contains(m.Path))).ToList();

    void KeepBy(string rule)
    {
        foreach (var g in dupes.Groups)
        {
            foreach (var m in g.Members) dupes.Keep.Remove(m.Path);
            var keep = rule switch
            {
                "oldest" => g.Members.OrderBy(m => m.Modified).First(),
                "newest" => g.Members.OrderByDescending(m => m.Modified).First(),
                _ => g.Members.FirstOrDefault(m => m.Keep) ?? g.Members[0],
            };
            dupes.Keep.Add(keep.Path);
        }
        ShowGroups();
    }

    void ShowGroups()
    {
        var p = dupePage!;
        p.List.Children.Clear();
        foreach (var g in dupes.Groups.Take(400))
        {
            var head = new TextBlock
            {
                Text = (Get("dupes.kind." + g.Kind) ?? g.Kind) + " · " + Format.Size(g.Reclaimable),
                FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 10, 0, 2),
            };
            p.List.Children.Add(head);
            foreach (var m in g.Members)
            {
                var kept = dupes.Keep.Contains(m.Path);
                var toggle = new ToggleButton
                {
                    Content = kept ? L("dupes.keep") : L("dupes.trashOne"),
                    IsChecked = kept, MinWidth = 110,
                };
                ToolTipService.SetToolTip(toggle, kept ? L("dupes.kept") : L("dupes.goes"));
                var (gg, mm) = (g, m);
                toggle.Click += (_, _) => Toggle(gg, mm);
                var row = new Grid { ColumnSpacing = 10 };
                foreach (var w in new[] { 120.0, -3, -2, 90 })
                    row.ColumnDefinitions.Add(new ColumnDefinition { Width = w < 0 ? new GridLength(-w, GridUnitType.Star) : new GridLength(w) });
                row.Children.Add(toggle);
                var name = new TextBlock { Text = System.IO.Path.GetFileName(m.Path), TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center, Opacity = kept ? 1 : 0.6 };
                ToolTipService.SetToolTip(name, m.Path);
                Grid.SetColumn(name, 1);
                row.Children.Add(name);
                var note = new TextBlock
                {
                    Text = string.IsNullOrEmpty(m.Summary) ? Folder(m.Path) : m.Summary + " · " + Folder(m.Path),
                    Opacity = 0.7, TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center,
                };
                Grid.SetColumn(note, 2);
                row.Children.Add(note);
                var size = new TextBlock { Text = Format.Size(m.Size), HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
                Grid.SetColumn(size, 3);
                row.Children.Add(size);
                row.ContextFlyout = FileMenu(m.Path, System.IO.Path.GetFileName(m.Path), "", false, m.Size);
                p.List.Children.Add(row);
            }
        }
        if (dupes.Groups.Count > 400)
            p.List.Children.Add(new TextBlock { Text = F("cleanup.moreRows", dupes.Groups.Count - 400), Opacity = 0.7 });
        dupeChanged?.Invoke();
    }

    /// A copy clicked: kept ↔ goes. Every group keeps at least one copy.
    void Toggle(DupeGroup g, DupeMember m)
    {
        if (dupes.Keep.Contains(m.Path))
        {
            if (g.Members.Count(x => dupes.Keep.Contains(x.Path)) > 1) dupes.Keep.Remove(m.Path);
        }
        else dupes.Keep.Add(m.Path);
        ShowGroups();
    }

    /// The dry run (a group is skipped unless its kept copy is unchanged; an
    /// exact copy is compared with it), the question, then the Recycle Bin.
    async Task TrashCopies()
    {
        var p = dupePage!;
        var sets = dupes.Groups
            .Select(g => new CleanupSet
            {
                Keep = g.Members.Where(m => dupes.Keep.Contains(m.Path)).ToList(),
                Remove = g.Members.Where(m => !dupes.Keep.Contains(m.Path)).ToList(),
                Exact = g.Kind == "exact",
            })
            .Where(s => s.Keep.Count > 0 && s.Remove.Count > 0).ToList();
        if (sets.Count == 0) return;
        p.Busy.Visibility = Visibility.Visible;
        CleanupPreview? preview = null;
        string? error = null;
        try { preview = await Task.Run(() => engine.CleanupPreview(sets, null, "quick")); }
        catch (EngineException e) { error = e.Message; }
        p.Busy.Visibility = Visibility.Collapsed;
        if (preview == null)
        {
            p.Status.Text = error ?? "";
            return;
        }
        var text = L("dupes.confirm.help") + (preview.Skipped.Count > 0 ? "\n\n" + F("dupes.confirm.skipped", preview.Skipped.Count) : "");
        if (!await Confirm(F("dupes.confirm", preview.Files, Format.Size(preview.Bytes)), text)) return;
        p.Status.Text = L("dupes.cleaning");
        p.Busy.Visibility = Visibility.Visible;
        var moved = await main.MoveToRecycleBin(preview.Paths,
            (done, total) => p.Status.Text = F("cleanup.move.progress", "the Recycle Bin", done, total));
        p.Busy.Visibility = Visibility.Collapsed;
        var failed = preview.Paths.Count - moved.Count;
        ulong bytes = 0;
        var gone = moved.ToHashSet(StringComparer.OrdinalIgnoreCase);
        foreach (var g in dupes.Groups) foreach (var m in g.Members.Where(m => gone.Contains(m.Path))) bytes += m.Size;
        p.Status.Text = F("dupes.done", moved.Count, Format.Size(bytes)) + (failed > 0 ? " " + F("dupes.failed", failed) : "");
        lastMoved = moved.Count;
        // What moved leaves its group; a group with one copy left is done.
        dupes.Groups = dupes.Groups
            .Select(g => new DupeGroup { Kind = g.Kind, Members = g.Members.Where(m => !gone.Contains(m.Path)).ToList(), Reclaimable = g.Reclaimable })
            .Where(g => g.Members.Count > 1).ToList();
        ShowGroups();
    }

    // MARK: junk

    Page? junkPage;

    FrameworkElement JunkPage()
    {
        var p = junkPage = new Page(L("cleanup.junk.intro"));
        p.Options.Children.Add(PlaceLabel());
        var find = new Button { Content = L("cleanup.find"), Style = (Style)Application.Current.Resources["AccentButtonStyle"] };
        var stop = new Button { Content = L("dupes.stop"), Visibility = Visibility.Collapsed };
        ToolTipService.SetToolTip(stop, L("cleanup.junk.stop.help"));
        stop.Click += (_, _) => _ = Task.Run(engine.StopJunk);
        p.Options.Children.Add(find);
        p.Options.Children.Add(stop);
        var changed = RecycleFooter(p, FindJunk);
        find.Click += async (_, _) =>
        {
            find.IsEnabled = false;
            stop.Visibility = Visibility.Visible;
            await FindJunk();
            find.IsEnabled = true;
            stop.Visibility = Visibility.Collapsed;
        };
        junkChanged = changed;
        changed();
        return p.Root;
    }

    Action? junkChanged;

    /// Junk is ticked: nobody needs it (system files, unfinished downloads,
    /// empty files and folders).
    public async Task FindJunk()
    {
        var p = junkPage!;
        var path = main.PlacePath;
        p.Busy.Visibility = Visibility.Visible;
        p.Status.Text = L("cleanup.junk.scanning");
        pollJunk = () => _ = Task.Run(() => engine.JunkFound(0)).ContinueWith(t => DispatcherQueue.TryEnqueue(() =>
        {
            if (t.Result is { Running: true } pr) p.Status.Text = F("cleanup.junk.progress", (long)pr.Folders);
        }));
        poll.Start();
        List<JunkItem>? items = null;
        string? error = null;
        try { items = await Task.Run(() => engine.Junk(path)); }
        catch (EngineException e) { error = e.Message; }
        pollJunk = null;
        p.Busy.Visibility = Visibility.Collapsed;
        if (items == null)
        {
            p.Status.Text = L("cleanup.junk.failed") + (error != null ? " " + error : "");
            return;
        }
        var rows = items.OrderByDescending(i => i.Size).Select(i => new Row
        {
            Path = i.Path, Name = System.IO.Path.GetFileName(i.Path), Size = (ulong)Math.Max(0, i.Size),
            IsDir = i.Why == "empty_folder", Note = (Get("cleanup.why." + i.Why) ?? i.Why) + " · " + Folder(i.Path),
        }).ToList();
        p.Status.Text = rows.Count == 0 ? L("cleanup.junk.none") : "";
        Fill(p, rows, ticked: true, junkChanged!);
    }

    // MARK: big and old

    Page? bigPage;
    int bigMB = 500, bigYears = 2;

    FrameworkElement BigOldPage()
    {
        var p = bigPage = new Page(L("cleanup.big.intro"));
        p.Options.Children.Add(PlaceLabel());
        p.Options.Children.Add(new TextBlock { Text = L("dupes.larger"), VerticalAlignment = VerticalAlignment.Center });
        p.Options.Children.Add(Choice(new[] { 100, 500, 1000, 5000 }.Select(mb => (mb, mb >= 1000 ? $"{mb / 1000} GB" : $"{mb} MB")), bigMB, v => bigMB = v));
        p.Options.Children.Add(new TextBlock { Text = L("cleanup.untouched"), VerticalAlignment = VerticalAlignment.Center });
        p.Options.Children.Add(Choice(new[] { 1, 2, 5 }.Select(y => (y, F("cleanup.years", y))), bigYears, v => bigYears = v));
        var find = new Button { Content = L("cleanup.find"), Style = (Style)Application.Current.Resources["AccentButtonStyle"] };
        p.Options.Children.Add(find);
        var changed = RecycleFooter(p, FindBigOld);
        bigChanged = changed;
        find.Click += async (_, _) => { find.IsEnabled = false; await FindBigOld(); find.IsEnabled = true; };
        changed();
        return p.Root;
    }

    Action? bigChanged;

    /// Big files not changed for years, biggest first; nothing is ticked
    /// (big files: the user picks).
    public async Task FindBigOld()
    {
        var p = bigPage!;
        var size = bigMB >= 1000 ? $"fsize:>{bigMB / 1000}gb" : $"fsize:>{bigMB}mb";
        var q = string.Join(" ", new[] { main.PlaceToken, size, $"before:{bigYears}y", "-kind:folder" }.Where(s => s.Length > 0));
        p.Busy.Visibility = Visibility.Visible;
        p.Status.Text = L("cleanup.big.scanning");
        var (hits, notLooked) = await Task.Run(() =>
        {
            var all = new List<Hit>();
            ulong left = 0;
            try
            {
                for (var offset = 0; offset < 100_000;)
                {
                    var r = engine.Search(q, "size", false, offset, 5000);
                    if (r.Hits.Count == 0) break;
                    all.AddRange(r.Hits);
                    offset += r.Hits.Count;
                    if ((ulong)offset >= r.Total) break;
                    if (offset >= 100_000) left = r.Total - (ulong)offset;
                }
            }
            catch (EngineException) { }
            return (all, left);
        });
        p.Busy.Visibility = Visibility.Collapsed;
        p.Status.Text = hits.Count == 0 ? L("cleanup.big.none")
            : notLooked > 0 ? F("cleanup.big.notLooked", Strings.Count((long)notLooked, "file")) : "";
        Fill(p, hits.OrderByDescending(h => h.Size).Select(h => FromHit(h, L("cleanup.notChanged") + " " + Format.Date(h.Modified) + " · " + Folder(h.Path))).ToList(),
            ticked: false, bigChanged!);
    }

    // MARK: broken

    Page? brokenPage;
    Action? brokenChanged;

    FrameworkElement BrokenPage()
    {
        var p = brokenPage = new Page(L("broken.intro"));
        p.Options.Children.Add(PlaceLabel());
        var find = new Button { Content = L("cleanup.find"), Style = (Style)Application.Current.Resources["AccentButtonStyle"] };
        p.Options.Children.Add(find);
        brokenChanged = RecycleFooter(p, FindBroken);
        find.Click += async (_, _) => { find.IsEnabled = false; await FindBroken(); find.IsEnabled = true; };
        brokenChanged();
        return p.Root;
    }

    public async Task FindBroken()
    {
        var p = brokenPage!;
        var scope = main.PlaceToken;
        p.Busy.Visibility = Visibility.Visible;
        List<BrokenItem>? items = null;
        string? error = null;
        try { items = await Task.Run(() => engine.Broken(scope)); }
        catch (EngineException e) { error = e.Message; }
        p.Busy.Visibility = Visibility.Collapsed;
        if (items == null) { p.Status.Text = error ?? ""; return; }
        p.Status.Text = items.Count == 0 ? L("broken.none") : "";
        Fill(p, items.Select(i => new Row
        {
            Path = i.Path, Name = System.IO.Path.GetFileName(i.Path), Size = i.Size,
            Note = (Get("broken.why." + i.Why) ?? i.Why) + " · " + Folder(i.Path),
        }).ToList(), ticked: false, brokenChanged!);
    }

    // MARK: odd ones out

    Page? oddPage;
    Action? oddChanged;

    FrameworkElement OddPage()
    {
        var p = oddPage = new Page(L("odd.intro"));
        p.Options.Children.Add(PlaceLabel());
        var find = new Button { Content = L("cleanup.find"), Style = (Style)Application.Current.Resources["AccentButtonStyle"] };
        p.Options.Children.Add(find);
        oddChanged = RecycleFooter(p, FindOdd);
        find.Click += async (_, _) => { find.IsEnabled = false; await FindOdd(); find.IsEnabled = true; };
        oddChanged();
        return p.Root;
    }

    public async Task FindOdd()
    {
        var p = oddPage!;
        var place = main.PlaceToken;
        p.Busy.Visibility = Visibility.Visible;
        List<TaggedHit>? items = null;
        string? error = null;
        try { items = await Task.Run(() => engine.OddOnesOut(place)); }
        catch (EngineException e) { error = e.Message; }
        p.Busy.Visibility = Visibility.Collapsed;
        if (items == null) { p.Status.Text = error ?? ""; return; }
        p.Status.Text = items.Count == 0 ? L("odd.none") : "";
        Fill(p, items.Select(t => FromHit(t, OddNote(t) + " · " + Folder(t.Path))).ToList(), ticked: false, oddChanged!);
    }

    static string OddNote(TaggedHit t)
    {
        static string Res(string r) => r is "sd" or "4k" or "8k" ? r.ToUpperInvariant() : r;
        return t.Reason switch
        {
            "kind" => F("odd.kind", Get("kind." + t.Own) ?? t.Own, L("odd.kinds." + t.Detail)),
            "resolution" => F("odd.resolution", Res(t.Own), Res(t.Detail)),
            "bigger" => F("odd.bigger", t.Detail),
            "smaller" => F("odd.smaller", t.Detail),
            _ => t.Reason,
        };
    }

    // MARK: unclear names

    Page? unclearPage;
    Action? unclearChanged;

    FrameworkElement UnclearPage()
    {
        var p = unclearPage = new Page(L("sweep.help"));
        p.Options.Children.Add(PlaceLabel());
        var find = new Button { Content = L("cleanup.find"), Style = (Style)Application.Current.Resources["AccentButtonStyle"] };
        p.Options.Children.Add(find);
        var rename = new Button { Content = L("sweep.renameAll"), Style = (Style)Application.Current.Resources["AccentButtonStyle"], IsEnabled = false };
        ToolTipService.SetToolTip(rename, L("sweep.renameAll.help"));
        p.Actions.Children.Add(rename);
        unclearChanged = () =>
        {
            var n = p.Rows.Count(r => r.Ticked && r.NewName != null);
            p.Chosen.Text = n > 0 ? Strings.Count(n, "file") : "";
            rename.IsEnabled = n > 0;
        };
        rename.Click += async (_, _) => await RenameAll();
        find.Click += async (_, _) => { find.IsEnabled = false; await FindUnclear(); find.IsEnabled = true; };
        unclearChanged();
        return p.Root;
    }

    /// Files whose names say nothing, each with the name its details suggest
    /// (read from the file now; nothing is kept).
    public async Task FindUnclear()
    {
        var p = unclearPage!;
        var q = string.Join(" ", new[] { main.PlaceToken, "-kind:folder" }.Where(s => s.Length > 0));
        p.Busy.Visibility = Visibility.Visible;
        p.Status.Text = L("sweep.renameAll.reading");
        var rows = await Task.Run(() =>
        {
            var found = new List<Row>();
            try
            {
                for (var offset = 0; offset < 50_000 && found.Count < 500;)
                {
                    var r = engine.Search(q, "modified", true, offset, 5000);
                    if (r.Hits.Count == 0) break;
                    foreach (var h in r.Hits.Where(h => NameSense.IsUnclear(h.Name)))
                    {
                        if (found.Count >= 500) break;
                        FileDetails? d = null;
                        try { d = engine.Details(h.Path); } catch (EngineException) { }
                        var row = FromHit(h, Folder(h.Path));
                        row.NewName = d?.SuggestedName();
                        found.Add(row);
                    }
                    offset += r.Hits.Count;
                    if ((ulong)offset >= r.Total) break;
                }
            }
            catch (EngineException) { }
            return found;
        });
        p.Busy.Visibility = Visibility.Collapsed;
        p.Status.Text = rows.Count == 0 ? L("sweep.none") : rows.All(r => r.NewName == null) ? L("sweep.renameAll.none") : "";
        Fill(p, rows.OrderBy(r => r.NewName == null).ToList(), ticked: true, unclearChanged!);
        foreach (var r in p.Rows.Where(r => r.NewName == null)) { r.Box.IsChecked = false; r.Box.IsEnabled = false; }
    }

    async Task RenameAll()
    {
        var p = unclearPage!;
        var pairs = p.Rows.Where(r => r.Ticked && r.NewName != null)
            .Select(r => (r.Path, System.IO.Path.Combine(System.IO.Path.GetDirectoryName(r.Path) ?? "", r.NewName!))).ToList();
        if (pairs.Count == 0) return;
        if (!SelfTesting)
        {
            var d = new ContentDialog
            {
                Title = F("sweep.renameAll.confirm", pairs.Count),
                PrimaryButtonText = L("sweep.rename"),
                CloseButtonText = L("action.cancel"),
                DefaultButton = ContentDialogButton.Primary,
                XamlRoot = root.XamlRoot,
            };
            if (await d.ShowAsync() != ContentDialogResult.Primary) return;
        }
        var n = await main.RenameAll(pairs);
        p.Status.Text = n == pairs.Count ? F("sweep.renameAll.done", n) : F("sweep.renameAll.some", n, pairs.Count - n);
        await FindUnclear();
    }

    // MARK: compare places

    Page? comparePage;
    string compareA = "local", compareB = "", compareMode = "only_a";

    FrameworkElement ComparePage()
    {
        var p = comparePage = new Page(L("compare.help"));
        var places = new List<(string Token, string Label)> { ("local", L("place.thisMac")) };
        places.AddRange(main.DrivesNow.Select(d => (d.Name, d.Name)));
        if (compareB == "") compareB = places.Count > 1 ? places[1].Token : "local";
        p.Options.Children.Add(new TextBlock { Text = L("compare.a"), VerticalAlignment = VerticalAlignment.Center });
        p.Options.Children.Add(Choice(places, compareA, v => compareA = v));
        p.Options.Children.Add(new TextBlock { Text = L("compare.b"), VerticalAlignment = VerticalAlignment.Center });
        p.Options.Children.Add(Choice(places, compareB, v => compareB = v));
        var run = new Button { Content = L("compare.run"), Style = (Style)Application.Current.Resources["AccentButtonStyle"] };
        p.Options.Children.Add(run);
        var modes = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        p.Actions.Children.Add(modes);
        run.Click += async (_, _) => { run.IsEnabled = false; await Compare(modes); run.IsEnabled = true; };
        return p.Root;
    }

    async Task Compare(StackPanel modes)
    {
        var p = comparePage!;
        var (a, b, mode) = (compareA, compareB, compareMode);
        string Name(string t) => t == "local" ? L("place.thisMac") : t;
        p.Busy.Visibility = Visibility.Visible;
        Comparison? c = null;
        string? error = null;
        try { c = await Task.Run(() => engine.Compare(a, b, "", mode)); }
        catch (EngineException e) { error = e.Message; }
        p.Busy.Visibility = Visibility.Collapsed;
        if (c == null) { p.Status.Text = error ?? ""; return; }
        p.Status.Text = F("compare.size", Format.Size(c.Bytes));
        p.List.Children.Clear();
        foreach (var h in c.Files.Take(MaxRows))
        {
            var r = FromHit(h, Folder(h.Path));
            r.Box = new CheckBox { IsChecked = false, IsEnabled = false, MinWidth = 0 };
            p.List.Children.Add(RowView(r));
        }
        modes.Children.Clear();
        foreach (var (m, label) in new[]
        {
            ("only_a", F("compare.onlyA", Name(a), (long)c.OnlyA)),
            ("only_b", F("compare.onlyB", Name(b), (long)c.OnlyB)),
            ("both", F("compare.both", (long)c.Both)),
        })
        {
            var t = new ToggleButton { Content = label, IsChecked = m == mode };
            var mm = m;
            t.Click += async (_, _) => { compareMode = mm; await Compare(modes); };
            modes.Children.Add(t);
        }
        compareShown = c.Files.Count;
    }

    int compareShown = -1;

    // The self-test reads these.
    public int DupeGroups => dupes.Groups.Count;
    public int Listed(string tab) => tab switch
    {
        "junk" => junkPage?.Rows.Count ?? -1,
        "bigOld" => bigPage?.Rows.Count ?? -1,
        "broken" => brokenPage?.Rows.Count ?? -1,
        "odd" => oddPage?.Rows.Count ?? -1,
        "unclear" => unclearPage?.Rows.Count ?? -1,
        "compare" => compareShown,
        _ => DupeGroups,
    };
    public List<string> ListedNames(string tab) => tab switch
    {
        "junk" => junkPage?.Rows.Select(r => r.Path).ToList(),
        "broken" => brokenPage?.Rows.Select(r => r.Path).ToList(),
        _ => dupes.Groups.SelectMany(g => g.Members.Select(m => m.Path)).ToList(),
    } ?? new();
    public int LastMoved => lastMoved;
    public Task TrashCopiesForTest() => TrashCopies();
    public void SetPresetForTest(string preset) => dupePreset = preset;
}
