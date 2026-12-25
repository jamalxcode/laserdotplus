using System.Globalization;
using System.Text;

namespace LaserdotPlus;

/// The Mac app's English words (Strings.generated.cs, from its en.lproj):
/// both apps say the same thing.
static partial class Strings
{
    public static string? Get(string key) =>
        windowsOnly.TryGetValue(key, out var w) ? w : table.TryGetValue(key, out var v) ? Windows(v) : null;

    /// Where Windows does it differently (not only in other words).
    static readonly Dictionary<string, string> windowsOnly = new()
    {
        ["updates.available.help"] = "You have %@. Install it now: Laserdot+ downloads it from GitHub, Windows asks for permission once, and the new version replaces this one and opens.",
    };

    /// The Mac's words, as Windows says them.
    static readonly (string Mac, string Pc)[] words =
    {
        ("Show in Finder", "Show in File Explorer"), ("in Finder", "in File Explorer"), ("Finder ▸ Empty Trash", "Empty Recycle Bin"),
        ("Finder", "File Explorer"), ("Quick Look", "Preview"),
        ("Move to Trash", "Move to Recycle Bin"), ("the Trash", "the Recycle Bin"), ("Trash", "Recycle Bin"),
        ("This Mac", "This PC"), ("this Mac", "this PC"), ("Mac's", "PC's"),
        ("⌘⌫", "Delete"), ("⌫", "Delete"), ("⌘", "Ctrl+"), ("⌥-click", "Alt-click"), ("⌥", "Alt+"), ("⇧", "Shift+"),
        ("Get Info", "Properties"),
    };

    static string Windows(string s)
    {
        foreach (var (mac, pc) in words)
            if (s.Contains(mac, StringComparison.Ordinal)) s = s.Replace(mac, pc, StringComparison.Ordinal);
        return s;
    }

    /// The word for a key; the key itself when there is none (as on the Mac).
    public static string L(string key) => Get(key) ?? key;

    /// "1 file", "2,491 files" (unit: item, file, folder, group, copy).
    public static string Count(long n, string unit) =>
        L("unit." + unit + (n == 1 ? ".one" : ".many")).Replace("%d", n.ToString("N0", CultureInfo.InvariantCulture));

    /// A Mac format string (%@, %d, %ld, %1$@, %.1f, %%) filled in.
    public static string F(string key, params object[] args) => Fill(L(key), args);

    public static string Fill(string format, params object[] args)
    {
        var b = new StringBuilder();
        var next = 0;
        for (var i = 0; i < format.Length; i++)
        {
            var c = format[i];
            if (c != '%' || i + 1 >= format.Length) { b.Append(c); continue; }
            if (format[i + 1] == '%') { b.Append('%'); i++; continue; }
            var j = i + 1;
            var index = -1;
            var digits = j;
            while (digits < format.Length && char.IsDigit(format[digits])) digits++;
            if (digits < format.Length && format[digits] == '$' && digits > j)
            {
                index = int.Parse(format[j..digits], CultureInfo.InvariantCulture) - 1;
                j = digits + 1;
            }
            int? precision = null;
            if (j < format.Length && format[j] == '.')
            {
                var k = j + 1;
                while (k < format.Length && char.IsDigit(format[k])) k++;
                precision = int.Parse(format[(j + 1)..k], CultureInfo.InvariantCulture);
                j = k;
            }
            while (j < format.Length && (format[j] == 'l' || format[j] == 'h' || format[j] == 'q')) j++;
            if (j >= format.Length) { b.Append(format[i..]); break; }
            var spec = format[j];
            var arg = index >= 0 ? (index < args.Length ? args[index] : null) : (next < args.Length ? args[next++] : null);
            switch (spec)
            {
                case '@': b.Append(Convert.ToString(arg, CultureInfo.InvariantCulture)); break;
                case 'd': case 'i': case 'u':
                    b.Append(Convert.ToInt64(arg ?? 0, CultureInfo.InvariantCulture).ToString(CultureInfo.InvariantCulture)); break;
                case 'f':
                    b.Append(Convert.ToDouble(arg ?? 0, CultureInfo.InvariantCulture).ToString("F" + (precision ?? 6), CultureInfo.InvariantCulture)); break;
                default: b.Append(format[i..(j + 1)]); break;
            }
            i = j;
        }
        return b.ToString();
    }
}
