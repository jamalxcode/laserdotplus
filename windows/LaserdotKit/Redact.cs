using System.Text.RegularExpressions;

namespace LaserdotKit;

/// Hides file paths in a message (Laserdot+ never keeps a file's name
/// outside its own disk), as the engine's crash.Redact does.
public static partial class Redact
{
    [GeneratedRegex(@"(~|/|[A-Za-z]:[\\/]|\\\\)[^\s""'(),]*[^\s""'(),.:;]")]
    private static partial Regex PathLike();

    public static string Paths(string s) => PathLike().Replace(s, "<path>");
}
