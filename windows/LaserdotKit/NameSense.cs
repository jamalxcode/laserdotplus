using System.Globalization;
using System.Text.RegularExpressions;

namespace LaserdotKit;

/// Names that say nothing, and better ones. Plain rules on the name and the
/// file's details — no AI (the Mac app's NameSense).
public static partial class NameSense
{
    const string Camera = "(img|dsc|dscn|dscf|dcim|pxl|vid|mov|mvi|gopr|gp|gh|dji|cimg|sam|wp|pict|imag|photo|image|video|clip|file|scan|document|doc|recording|audio|untitled|new|copy|screenshot|screen shot|screen recording|capture)";

    // A camera/app prefix with a number, a bare number or date stamp, a long
    // hex or id string, or "untitled"-like words alone.
    static readonly Regex UnclearRe = new(
        "^(?:" + Camera + @"[ _\-]?\(?\d*\)?([ _\-].*)?" + @"|[\d _\-.]{4,}" + @"|[0-9a-f\-]{16,}" + @"|p\d{6,}" + ")$",
        RegexOptions.IgnoreCase | RegexOptions.CultureInvariant | RegexOptions.Singleline);

    /// A bare number, date stamp or long hex id: says nothing on its own.
    static readonly Regex Bare = new(@"^([\d _\-.]{4,}|[0-9a-f\-]{16,}|p\d{6,})$", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

    static readonly HashSet<string> CamWords = new()
    {
        "img", "dsc", "dscn", "dscf", "dcim", "pxl", "vid", "mov", "mvi", "gopr", "gp", "gh", "dji", "cimg", "sam", "wp",
        "pict", "imag", "photo", "image", "video", "clip", "file", "scan", "document", "doc", "recording", "audio",
        "untitled", "new", "copy", "screenshot", "screen", "shot", "capture", "at", "pm", "am", "edited", "final", "of",
    };

    static string Stem(string name)
    {
        var dot = name.LastIndexOf('.');
        return dot > 0 ? name[..dot] : name;
    }

    static string Extension(string name)
    {
        var dot = name.LastIndexOf('.');
        return dot > 0 ? name[(dot + 1)..] : "";
    }

    /// Whether a file's name says nothing about what it is ("IMG_1234.jpg",
    /// "VID_20240812_183011.mp4", "untitled 3.pdf", "8f14e45fceea167a.mov").
    public static bool IsUnclear(string name)
    {
        var stem = Stem(name).Trim(' ');
        if (stem.Length == 0) return true;
        if (Bare.IsMatch(stem)) return true;
        if (!UnclearRe.IsMatch(stem)) return false;
        // "IMG_1234 Rome beach" has words of its own: it says something.
        var words = stem.ToLowerInvariant().Split(new[] { ' ', '_', '-', '.', '(', ')' }, StringSplitOptions.RemoveEmptyEntries)
            .Select(w => new string(w.Where(c => !char.IsNumber(c)).ToArray()))
            .Where(w => w.Length > 0 && !CamWords.Contains(w));
        return !words.Any();
    }

    /// A day as it sorts: "14/08/23 15:04" (how the window writes it) becomes
    /// "2023-08-14"; "2023-08-14 …" stays.
    internal static string? SortableDay(string s)
    {
        if (s.Length >= 8 && s[2] == '/' && s[5] == '/') return "20" + s[6..8] + "-" + s[3..5] + "-" + s[0..2];
        return s.Length >= 10 && s[4] == '-' ? s[..10] : null;
    }

    /// A name built from what the file holds: when the photo was taken, its
    /// title, or the camera, or the artist and album, then a video's
    /// resolution and length ("2023-08-14 iPhone 12 Pro 1080p 0m42s.mp4").
    /// Only real details count; with none, the name stays. rows: the details'
    /// "section.key" → value (FileDetails.RowMap()).
    public static string Suggest(string name, string kind, IReadOnlyDictionary<string, string> rows)
    {
        var parts = new List<string>();
        string? Row(string k) => rows.TryGetValue(k, out var v) ? v : null;
        if (Row("photo.taken") is { } taken && SortableDay(taken) is { } day) parts.Add(day);
        if (Row("tags.title") is { Length: > 0 } title) parts.Add(title);
        else if (Row("photo.camera") is { Length: > 0 } cam) parts.Add(cam);
        else if (Row("tags.artist") is { Length: > 0 } artist)
        {
            parts.Add(artist);
            if (Row("tags.album") is { Length: > 0 } a) parts.Add("- " + a);
        }
        else if (Row("tags.album") is { Length: > 0 } album) parts.Add(album);
        if (parts.Count == 0) return name;
        if (kind == "video" && Row("video.resolution") is { } res &&
            res.Split('×', StringSplitOptions.RemoveEmptyEntries).LastOrDefault() is { } last &&
            int.TryParse(last.Trim(), NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out var h))
            parts.Add(h >= 2000 ? "4K" : h >= 1000 ? "1080p" : h >= 700 ? "720p" : "SD");
        if (Row("general.duration") is { } d && Seconds(d) is { } secs && secs > 0 && (kind == "video" || kind == "audio"))
            parts.Add(secs >= 3600 ? $"{secs / 3600}h{secs % 3600 / 60}m" : $"{secs / 60}m{secs % 60}s");
        var stem = string.Join(" ", parts).Replace("/", "-").Replace(":", "-");
        // Windows also refuses these in a name.
        foreach (var c in new[] { '\\', '*', '?', '"', '<', '>', '|' }) stem = stem.Replace(c, '-');
        var ext = Extension(name);
        return ext.Length == 0 ? stem : stem + "." + ext;
    }

    /// "1:02:03" or "0:42" → seconds.
    internal static int? Seconds(string clock)
    {
        var n = new List<int>();
        foreach (var p in clock.Split(':', StringSplitOptions.RemoveEmptyEntries))
            if (int.TryParse(p, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out var v)) n.Add(v);
        if (n.Count == 0 || n.Count > 3) return null;
        return n.Aggregate(0, (acc, x) => acc * 60 + x);
    }
}
