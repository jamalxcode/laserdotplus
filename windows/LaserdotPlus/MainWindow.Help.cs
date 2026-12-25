using LaserdotKit;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using static LaserdotPlus.Strings;
using VirtualKey = Windows.System.VirtualKey;

namespace LaserdotPlus;

/// Help while searching: suggestions with counts as you type (Tab or →
/// fills in the first — the owner: "where i can press the right arrow or
/// tab to fill in a suggestion"), and, when nothing is found, what to leave
/// out to find files.
public sealed partial class MainWindow
{
    List<Suggestion> suggestions = new();
    int suggestGen;
    bool settingText;

    void BuildSearchBox()
    {
        searchBox.TextChanged += (_, e) =>
        {
            // Only typing changes the search: the app's own changes (a
            // suggestion, a detail link) have set it already.
            if (settingText || e.Reason != AutoSuggestionBoxTextChangeReason.UserInput) return;
            lib.Text = searchBox.Text;
            typing.Stop();
            typing.Start();
            LoadSuggestions();
        };
        searchBox.SuggestionChosen += (_, e) =>
        {
            var i = searchBox.Items.IndexOf(e.SelectedItem);
            if (i >= 0 && i < suggestions.Count) Apply(suggestions[i]);
        };
        searchBox.QuerySubmitted += (_, e) =>
        {
            if (e.ChosenSuggestion == null) Search(keepSelection: false);
        };
        searchBox.PreviewKeyDown += (_, e) =>
        {
            if ((e.Key == VirtualKey.Tab || e.Key == VirtualKey.Right) && suggestions.Count > 0 && searchBox.IsSuggestionListOpen)
            {
                Apply(suggestions[0]);
                e.Handled = true;
            }
            else if (e.Key == VirtualKey.Down && !searchBox.IsSuggestionListOpen && results.Count > 0)
            {
                // ↓ from the search goes to the files.
                views.Current.Focus(FocusState.Keyboard);
                if (views.Current.SelectedIndex < 0) views.Current.SelectedIndex = 0;
                e.Handled = true;
            }
        };
    }

    void SetSearchText(string text)
    {
        settingText = true;
        searchBox.Text = text;
        settingText = false;
        lib.Text = text;
    }

    void LoadSuggestions()
    {
        var gen = ++suggestGen;
        var q = searchBox.Text;
        var place = lib.Place.Token ?? "";
        if (q.Trim().Length == 0)
        {
            suggestions = new();
            searchBox.ItemsSource = null;
            return;
        }
        _ = Task.Run(() => engine.Suggest(q, Scalars.Count(q), place)).ContinueWith(t => DispatcherQueue.TryEnqueue(() =>
        {
            if (gen != suggestGen || searchBox.Text != q) return;
            suggestions = t.Result.Take(8).ToList();
            searchBox.ItemsSource = suggestions.Select(s =>
                s.Label + (string.IsNullOrEmpty(s.Detail) ? "" : "   " + s.Detail) + (s.Count > 0 ? $"   {s.Count:N0}" : "")).ToList();
            searchBox.IsSuggestionListOpen = suggestions.Count > 0;
        }));
    }

    void Apply(Suggestion s)
    {
        var text = s.ApplyTo(searchBox.Text);
        SetSearchText(text);
        suggestions = new();
        searchBox.ItemsSource = null;
        searchBox.IsSuggestionListOpen = false;
        Search(keepSelection: false);
    }

    /// Nothing found: the query's parts that, left out, find files.
    void ShowEmptyHelp(string q, string? error)
    {
        emptyHelp.Children.Clear();
        emptyHelp.Visibility = Visibility.Visible;
        if (error != null)
        {
            emptyHelp.Children.Add(new TextBlock { Text = error, TextWrapping = TextWrapping.Wrap });
            countText.Text = "";
            return;
        }
        emptyHelp.Children.Add(new TextBlock { Text = L("results.noMatch"), FontSize = 16, FontWeight = FontWeights.SemiBold });
        if (!lib.HasFilters && lib.Text.Trim().Length == 0) return;
        var gen = generation;
        _ = Task.Run(() => engine.Relax(q, new[] { "-kind:folder" })).ContinueWith(t => DispatcherQueue.TryEnqueue(() =>
        {
            if (gen != generation || t.Result.Count == 0) return;
            emptyHelp.Children.Add(new TextBlock { Text = L("relax.help"), Opacity = 0.75 });
            foreach (var r in t.Result.Take(6))
            {
                var label = lib.Labels.GetValueOrDefault(r.Removed, r.Removed);
                var b = new HyperlinkButton { Content = F("relax.without", label, Strings.Count((long)r.Count, "file")) };
                b.Click += (_, _) => LeaveOut(r.Removed);
                emptyHelp.Children.Add(b);
            }
        }));
    }

    /// Takes one part out of the search: a chosen value, the place, or a
    /// typed word.
    void LeaveOut(string part)
    {
        foreach (var (g, toks) in lib.Filters.ToList())
            if (toks.Contains(part)) lib.Toggle(g, part);
        if (part.StartsWith('-')) lib.Excluded.Remove(part[1..]);
        if (lib.Place.Token == part) { lib.Place = new Place.Everywhere(); RebuildSidebar(); }
        var words = lib.Text.Split(' ', StringSplitOptions.RemoveEmptyEntries).ToList();
        if (words.Remove(part)) SetSearchText(string.Join(" ", words));
        Search(keepSelection: false);
    }
}
