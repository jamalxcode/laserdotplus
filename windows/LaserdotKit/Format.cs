using System.Globalization;

namespace LaserdotKit;

/// How sizes, dates and places are written, as in the Mac app.
public static class Format
{
    /// "31 KB", "1.2 GB" (1000-based, as File Explorer's details pane is not:
    /// it matches the Mac app and the drive makers' labels).
    public static string Size(ulong bytes)
    {
        if (bytes < 1000) return bytes == 1 ? "1 byte" : $"{bytes} bytes";
        string[] units = { "KB", "MB", "GB", "TB", "PB" };
        double v = bytes;
        var i = -1;
        do { v /= 1000; i++; } while (v >= 1000 && i < units.Length - 1);
        var digits = v < 10 && i >= 1 ? "0.#" : "0";
        return v.ToString(digits, CultureInfo.InvariantCulture) + " " + units[i];
    }

    /// "Today 06:25", or "14/12/26 06:25" (day/month/year, 24-hour).
    public static string Date(long unix, DateTime? now = null)
    {
        if (unix <= 0) return "";
        var d = DateTimeOffset.FromUnixTimeSeconds(unix).LocalDateTime;
        var today = (now ?? DateTime.Now).Date;
        var time = d.ToString("HH:mm", CultureInfo.InvariantCulture);
        if (d.Date == today) return "Today " + time;
        if (d.Date == today.AddDays(-1)) return "Yesterday " + time;
        return d.ToString("dd/MM/yy", CultureInfo.InvariantCulture) + " " + time;
    }

    /// "583 GB of 994 GB used (59%)".
    public static string Used(ulong total, ulong free)
    {
        if (total == 0) return "";
        var used = total > free ? total - free : 0;
        var pct = (int)Math.Round(100.0 * used / total);
        return $"{Size(used)} of {Size(total)} used ({pct}%)";
    }

    /// The search word for a drive: volume:"name", folded as the engine folds.
    public static string VolumeToken(string driveName)
    {
        var folded = RemoveDiacritics(driveName).ToLowerInvariant().Replace("\"", "\\\"");
        return "volume:\"" + folded + "\"";
    }

    static string RemoveDiacritics(string s)
    {
        var d = s.Normalize(System.Text.NormalizationForm.FormD);
        var b = new System.Text.StringBuilder(d.Length);
        foreach (var c in d)
            if (CharUnicodeInfo.GetUnicodeCategory(c) != UnicodeCategory.NonSpacingMark) b.Append(c);
        return b.ToString().Normalize(System.Text.NormalizationForm.FormC);
    }

    /// The folder a file is in, as its last two folders ("Photos › 2024").
    public static string Where(string path)
    {
        var dir = System.IO.Path.GetDirectoryName(path) ?? "";
        var parts = dir.Split(new[] { '\\', '/' }, StringSplitOptions.RemoveEmptyEntries);
        return string.Join(" › ", parts.Skip(Math.Max(0, parts.Length - 2)));
    }
}
