using System.Text.Json.Serialization;

namespace LaserdotKit;

// Search help, browsing, exploring, file dates and storage
// (internal/core searchhelp.go, browse.go, explore.go, filetimes.go, storage.go).

/// One way out of a search that found nothing: drop Removed, search Query, find Count.
public sealed class Relax
{
    [JsonPropertyName("removed")] public string Removed { get; init; } = "";
    [JsonPropertyName("query")] public string Query { get; init; } = "";
    [JsonPropertyName("count")] public ulong Count { get; init; }
}

/// Something to put in the search box: replace [Start, End) of the query
/// (Unicode scalars) with Insert. Count: files it finds in the place.
public sealed class Suggestion
{
    [JsonPropertyName("label")] public string Label { get; init; } = "";
    /// The filter it is a value of.
    [JsonPropertyName("detail")] public string Detail { get; init; } = "";
    [JsonPropertyName("insert")] public string Insert { get; init; } = "";
    [JsonPropertyName("start")] public int Start { get; init; }
    [JsonPropertyName("end")] public int End { get; init; }
    [JsonPropertyName("count")] public ulong Count { get; init; }

    /// The query with this suggestion put in.
    public string ApplyTo(string query)
    {
        var s = Scalars.ToUtf16(query, Start);
        var e = Scalars.ToUtf16(query, Math.Max(Start, End));
        return query[..s] + Insert + query[e..];
    }
}

/// compare: places A and B ("local" or a drive's name), the files Scope
/// finds ("" all), the list wanted (Mode: only_a, only_b, both) and its length.
public sealed class CompareRequest
{
    [JsonPropertyName("a")] public string A { get; init; } = "";
    [JsonPropertyName("b")] public string B { get; init; } = "";
    [JsonPropertyName("scope")] public string Scope { get; init; } = "";
    [JsonPropertyName("mode")] public string Mode { get; init; } = "";
    [JsonPropertyName("limit")] public int Limit { get; init; }
}

/// Two places compared: counts, and one side's files for the mode (biggest first).
public sealed class Comparison
{
    [JsonPropertyName("only_a")] public ulong OnlyA { get; init; }
    [JsonPropertyName("only_b")] public ulong OnlyB { get; init; }
    [JsonPropertyName("both")] public ulong Both { get; init; }
    /// The size of every file of the list asked (not only those sent).
    [JsonPropertyName("bytes")] public ulong Bytes { get; init; }
    [JsonPropertyName("files")] public List<Hit> Files { get; init; } = new();
}

/// One heading of the grouped list.
public sealed class HitGroup
{
    [JsonPropertyName("label")] public string Label { get; init; } = "";
    /// Narrows the search to this group ("" for the files without the detail).
    [JsonPropertyName("token")] public string Token { get; init; } = "";
    [JsonPropertyName("count")] public ulong Count { get; init; }
    [JsonPropertyName("bytes")] public ulong Bytes { get; init; }
    [JsonPropertyName("files")] public List<Hit> Files { get; init; } = new();

    [JsonIgnore] public string Id => Token.Length == 0 ? "-" + Label : Token;
}

public sealed class KindCount
{
    [JsonPropertyName("kind")] public string Kind { get; init; } = "";
    [JsonPropertyName("count")] public ulong Count { get; init; }
    [JsonPropertyName("bytes")] public ulong Bytes { get; init; }
}

public sealed class DetailCount
{
    [JsonPropertyName("field")] public string Field { get; init; } = "";
    [JsonPropertyName("value")] public string Value { get; init; } = "";
    [JsonPropertyName("count")] public ulong Count { get; init; }
}

/// What a folder holds.
public sealed class FolderSummary
{
    [JsonPropertyName("path")] public string Path { get; init; } = "";
    [JsonPropertyName("files")] public ulong Files { get; init; }
    [JsonPropertyName("folders")] public ulong Folders { get; init; }
    [JsonPropertyName("bytes")] public ulong Bytes { get; init; }
    [JsonPropertyName("kinds")] public List<KindCount> Kinds { get; init; } = new();
    [JsonPropertyName("oldest")] public long Oldest { get; init; }
    [JsonPropertyName("newest")] public long Newest { get; init; }
    [JsonPropertyName("top")] public List<DetailCount> Top { get; init; } = new();
    [JsonPropertyName("biggest")] public List<Hit> Biggest { get; init; } = new();
}

/// A hit with why it is listed: an odd one out (Reason kind, resolution,
/// bigger, smaller; Detail, Own), a related file (looks, shoot, place, album,
/// artist, length, folder) or a look-alike (Distance).
public sealed class TaggedHit : Hit
{
    [JsonPropertyName("reason")] public string Reason { get; init; } = "";
    [JsonPropertyName("detail")] public string Detail { get; init; } = "";
    [JsonPropertyName("own")] public string Own { get; init; } = "";
    [JsonPropertyName("distance")] public int Distance { get; init; }
}

/// Pictures that look like one, so far: ask again until Done.
public sealed class Looks
{
    [JsonPropertyName("hits")] public List<TaggedHit> Hits { get; init; } = new();
    [JsonPropertyName("checked")] public ulong Checked { get; init; }
    [JsonPropertyName("total")] public ulong Total { get; init; }
    [JsonPropertyName("done")] public bool Done { get; init; } = true;
}

/// One bar of a range slider: bars i…j are `field:bins[i].Lo..bins[j].Hi`.
public sealed class HistogramBin
{
    [JsonPropertyName("lo")] public string Lo { get; init; } = "";
    [JsonPropertyName("hi")] public string Hi { get; init; } = "";
    [JsonPropertyName("lo_text")] public string LoText { get; init; } = "";
    [JsonPropertyName("hi_text")] public string HiText { get; init; } = "";
    [JsonPropertyName("count")] public ulong Count { get; init; }
}

public sealed class Histogram
{
    [JsonPropertyName("field")] public string Field { get; init; } = "";
    [JsonPropertyName("bins")] public List<HistogramBin> Bins { get; init; } = new();
    [JsonPropertyName("total")] public ulong Total { get; init; }
}

/// One thing several files have in common, as a search word.
public sealed class SharedFact
{
    /// kind, ext, folder, res, camera, year…
    [JsonPropertyName("field")] public string Field { get; init; } = "";
    [JsonPropertyName("value")] public string Value { get; init; } = "";
    [JsonPropertyName("token")] public string Token { get; init; } = "";
}

/// One file's dates (Unix seconds; 0: not recorded).
public sealed class FileTime
{
    [JsonPropertyName("path")] public string Path { get; init; } = "";
    [JsonPropertyName("created")] public long Created { get; init; }
    [JsonPropertyName("modified")] public long Modified { get; init; }
    [JsonPropertyName("opened")] public long Opened { get; init; }
    [JsonPropertyName("added")] public long Added { get; init; }
}

/// storage: one entry of a folder, by total size.
public sealed class StorageItem
{
    [JsonPropertyName("path")] public string Path { get; init; } = "";
    [JsonPropertyName("name")] public string Name { get; init; } = "";
    [JsonPropertyName("is_dir")] public bool IsDir { get; init; }
    [JsonPropertyName("bytes")] public ulong Bytes { get; init; }
    /// Files outside packages; apps and other packages are counted apart.
    [JsonPropertyName("files")] public ulong Files { get; init; }
    [JsonPropertyName("apps")] public ulong Apps { get; init; }
    [JsonPropertyName("packages")] public ulong Packages { get; init; }
    /// A package inside is not measured yet: Bytes is at least.
    [JsonPropertyName("partial")] public bool Partial { get; init; }
    /// A plugged-in drive, listed whole with this PC's folders.
    [JsonPropertyName("drive")] public bool Drive { get; init; }
}

public sealed class StorageReport
{
    [JsonPropertyName("path")] public string Path { get; init; } = "";
    [JsonPropertyName("bytes")] public ulong Bytes { get; init; }
    [JsonPropertyName("files")] public ulong Files { get; init; }
    [JsonPropertyName("apps")] public ulong Apps { get; init; }
    [JsonPropertyName("packages")] public ulong Packages { get; init; }
    [JsonPropertyName("partial")] public bool Partial { get; init; }
    [JsonPropertyName("items")] public List<StorageItem> Items { get; init; } = new();
}

/// Converts the engine's Unicode-scalar (rune) offsets to .NET string
/// (UTF-16) indexes and back: a character outside the BMP (an emoji) is one
/// scalar but two chars.
public static class Scalars
{
    /// The UTF-16 index of scalar offset n (clamped to the string).
    public static int ToUtf16(string s, int n)
    {
        var i = 0;
        for (var k = 0; k < n && i < s.Length; k++)
            i += char.IsHighSurrogate(s[i]) && i + 1 < s.Length && char.IsLowSurrogate(s[i + 1]) ? 2 : 1;
        return i;
    }

    /// The scalar offset of UTF-16 index i (clamped to the string).
    public static int FromUtf16(string s, int i)
    {
        i = Math.Clamp(i, 0, s.Length);
        var n = 0;
        for (var j = 0; j < i; n++)
            j += char.IsHighSurrogate(s[j]) && j + 1 < s.Length && char.IsLowSurrogate(s[j + 1]) ? 2 : 1;
        return n;
    }

    /// How many scalars s has (the cursor at its end).
    public static int Count(string s) => FromUtf16(s, s.Length);
}
