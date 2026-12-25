using System.Text.Json;
using System.Text.Json.Serialization;

namespace LaserdotKit;

// The engine's wire shapes (internal/ipc and internal/core in Go), protocol 5.
// One JSON request per line, one JSON response per line, over a Unix socket.

public sealed class Request
{
    [JsonPropertyName("op")] public string Op { get; init; } = "";
    [JsonPropertyName("query")] public string? Query { get; init; }
    [JsonPropertyName("sort")] public string? Sort { get; init; }
    [JsonPropertyName("reverse")] public bool? Reverse { get; init; }
    [JsonPropertyName("offset")] public int? Offset { get; init; }
    [JsonPropertyName("limit")] public int? Limit { get; init; }
    [JsonPropertyName("path")] public string? Path { get; init; }
    [JsonPropertyName("paths")] public string[]? Paths { get; init; }
    [JsonPropertyName("typo")] public bool? Typo { get; init; }
    [JsonPropertyName("cursor")] public int? Cursor { get; init; }
    [JsonPropertyName("place")] public string? Place { get; init; }
    [JsonPropertyName("by")] public string? By { get; init; }
    [JsonPropertyName("paused")] public bool? Paused { get; init; }
    [JsonPropertyName("mount")] public string? Mount { get; init; }
    [JsonPropertyName("passphrase")] public string? Passphrase { get; init; }
    /// dupes: a DupeOptions.
    [JsonPropertyName("options")] public DupeOptions? Options { get; init; }
    /// cleanup_plan: a CleanupRequest; compare: a CompareRequest.
    [JsonPropertyName("request")] public object? Body { get; init; }
}

/// Characters [Start, End) of the query, counted in Unicode scalars (runes),
/// as the engine counts them (see Scalars to convert to string indexes).
public sealed class Span
{
    [JsonPropertyName("start")] public int Start { get; init; }
    [JsonPropertyName("end")] public int End { get; init; }
}

public sealed class RemoteError
{
    [JsonPropertyName("message")] public string Message { get; init; } = "";
    /// A query error's place, to underline.
    [JsonPropertyName("span")] public Span? Span { get; init; }
    /// Machine-readable kind: unsupported, drive_locked, bad_request, internal…
    [JsonPropertyName("code")] public string? Code { get; init; }
    [JsonPropertyName("suggestion")] public string? Suggestion { get; init; }
}

public sealed class Response
{
    [JsonPropertyName("ok")] public bool Ok { get; init; }
    [JsonPropertyName("result")] public JsonElement Result { get; init; }
    [JsonPropertyName("error")] public RemoteError? Error { get; init; }
}

public sealed class IndexProgress
{
    [JsonPropertyName("root")] public string Root { get; init; } = "";
    [JsonPropertyName("phase")] public string Phase { get; init; } = "";
    [JsonPropertyName("done")] public ulong Done { get; init; }
    [JsonPropertyName("total")] public ulong Total { get; init; }
}

public sealed class Status
{
    [JsonPropertyName("protocol")] public int Protocol { get; init; }
    [JsonPropertyName("version")] public string Version { get; init; } = "";
    [JsonPropertyName("pid")] public int Pid { get; init; }
    [JsonPropertyName("network_denied")] public bool NetworkDenied { get; init; }
    [JsonPropertyName("entries")] public ulong Entries { get; init; }
    [JsonPropertyName("changes")] public ulong Changes { get; init; }
    [JsonPropertyName("indexing")] public IndexProgress? Indexing { get; init; }
    /// How changes are noticed (FsEvents, Inotify, Poll, None…).
    [JsonPropertyName("watcher")] public string Watcher { get; init; } = "";
    [JsonPropertyName("db")] public string Db { get; init; } = "";
    [JsonPropertyName("catch_up")] public CatchUp? CatchUp { get; init; }
    [JsonPropertyName("bugs_caught")] public int BugsCaught { get; init; }
    /// The duplicate scan running now.
    [JsonPropertyName("dupes")] public DupeProgress? Dupes { get; init; }
}

/// The watcher's regular comparison with the disk.
public sealed class CatchUp
{
    [JsonPropertyName("last_catch_up")] public long LastCatchUp { get; init; }
    [JsonPropertyName("missed")] public ulong Missed { get; init; }
    [JsonPropertyName("restarts")] public ulong Restarts { get; init; }
}

/// How far a duplicate scan has got: Phase listing, quick, full, images,
/// videos or saving; Done of Total files; Current the file it reads.
public sealed class DupeProgress
{
    [JsonPropertyName("phase")] public string Phase { get; init; } = "";
    [JsonPropertyName("done")] public ulong Done { get; init; }
    [JsonPropertyName("total")] public ulong Total { get; init; }
    [JsonPropertyName("current")] public string? Current { get; init; }
}

/// One result (also the base of TaggedHit: Go embeds the hit's fields).
public class Hit
{
    [JsonPropertyName("path")] public string Path { get; init; } = "";
    [JsonPropertyName("name")] public string Name { get; init; } = "";
    [JsonPropertyName("kind")] public string Kind { get; init; } = "";
    [JsonPropertyName("is_dir")] public bool IsDir { get; init; }
    [JsonPropertyName("size")] public ulong Size { get; init; }
    [JsonPropertyName("modified")] public long Modified { get; init; }
    [JsonPropertyName("created")] public long Created { get; init; }
    [JsonPropertyName("width")] public uint? Width { get; init; }
    [JsonPropertyName("height")] public uint? Height { get; init; }
    [JsonPropertyName("volume")] public string? Volume { get; init; }
    /// Matched only through a typo alternative.
    [JsonPropertyName("typo")] public bool Typo { get; init; }
    [JsonPropertyName("media")] public MediaSummary? Media { get; init; }
    /// The letters of Name the search matched: [start, end) pairs in Unicode
    /// scalars (Scalars.ToUtf16 converts them).
    [JsonPropertyName("match")] public List<int[]> Match { get; init; } = new();
    /// The detail it was found by, when its name does not say it.
    [JsonPropertyName("why")] public Why? Why { get; init; }
    /// Last opened from Laserdot+ (Unix seconds; 0 never).
    [JsonPropertyName("opened")] public long Opened { get; init; }

    /// A video's or song's length (ms), from the index.
    [JsonIgnore] public ulong? DurationMs => Media?.DurationMs;

    /// The matched letters as valid [start, end) scalar ranges.
    [JsonIgnore]
    public IEnumerable<(int Start, int End)> MatchRanges =>
        Match.Where(r => r is { Length: 2 } && r[0] < r[1]).Select(r => (r[0], r[1]));

    /// Ready-to-show badges, as the Mac app makes them: dimensions, video
    /// codec + HDR, first audio track (+N), duration.
    [JsonIgnore]
    public List<string> Badges
    {
        get
        {
            var b = new List<string>();
            if (Width is { } w && Height is { } h) b.Add($"{w}×{h}");
            if (Media is { } m)
            {
                if (m.VideoCodec is { } v) b.Add(string.Join(" ", new[] { v }.Concat(m.Hdr)));
                if (m.Audio.Count > 0) b.Add(m.Audio.Count > 1 ? $"{m.Audio[0]} +{m.Audio.Count - 1}" : m.Audio[0]);
                if (m.DurationMs is { } d && d >= 1000)
                {
                    var sec = d / 1000;
                    b.Add(sec >= 3600 ? $"{sec / 3600}:{sec / 60 % 60:00}:{sec % 60:00}" : $"{sec / 60}:{sec % 60:00}");
                }
            }
            return b;
        }
    }
}

/// Compact media facts for a result row.
public sealed class MediaSummary
{
    [JsonPropertyName("duration_ms")] public ulong? DurationMs { get; init; }
    [JsonPropertyName("bitrate")] public ulong? Bitrate { get; init; }
    [JsonPropertyName("fps")] public double? Fps { get; init; }
    [JsonPropertyName("video_codec")] public string? VideoCodec { get; init; }
    [JsonPropertyName("hdr")] public List<string> Hdr { get; init; } = new();
    /// One entry per audio track: "ac3 5.1 ar".
    [JsonPropertyName("audio")] public List<string> Audio { get; init; } = new();
    [JsonPropertyName("subtitles")] public List<string> Subtitles { get; init; } = new();
}

/// The detail a result was found by (field: artist, camera…; value lower-cased).
public sealed class Why
{
    [JsonPropertyName("field")] public string Field { get; init; } = "";
    [JsonPropertyName("value")] public string Value { get; init; } = "";
}

/// A non-fatal note about the query, e.g. an unknown filter taken as a word.
public sealed class QueryWarning
{
    [JsonPropertyName("message")] public string Message { get; init; } = "";
    [JsonPropertyName("span")] public Span? Span { get; init; }
    [JsonPropertyName("suggestion")] public string? Suggestion { get; init; }
}

public sealed class SearchResults
{
    [JsonPropertyName("total")] public ulong Total { get; init; }
    [JsonPropertyName("hits")] public List<Hit> Hits { get; init; } = new();
    [JsonPropertyName("elapsed_us")] public ulong ElapsedUs { get; init; }
    [JsonPropertyName("typo_fallback")] public bool TypoFallback { get; init; }
    [JsonPropertyName("warnings")] public List<QueryWarning> Warnings { get; init; } = new();
    /// by_opened: how many matches are in last-opened order (0: all).
    [JsonPropertyName("ordered_up_to")] public ulong OrderedUpTo { get; init; }
}

public sealed class DriveState
{
    [JsonPropertyName("state")] public string State { get; init; } = "";
    [JsonPropertyName("detail")] public string? Detail { get; init; }
}

public sealed class Drive
{
    [JsonPropertyName("id")] public string? Id { get; init; }
    [JsonPropertyName("name")] public string Name { get; init; } = "";
    [JsonPropertyName("mount")] public string Mount { get; init; } = "";
    [JsonPropertyName("fs_type")] public string FsType { get; init; } = "";
    [JsonPropertyName("read_only")] public bool ReadOnly { get; init; }
    [JsonPropertyName("total_bytes")] public ulong TotalBytes { get; init; }
    [JsonPropertyName("free_bytes")] public ulong FreeBytes { get; init; }
    [JsonPropertyName("state")] public DriveState State { get; init; } = new();
    [JsonPropertyName("entries")] public ulong Entries { get; init; }
    [JsonPropertyName("complete")] public bool Complete { get; init; }
    [JsonPropertyName("indexing")] public bool Indexing { get; init; }
    /// The index lives on the drive itself (false: kept on this PC).
    [JsonPropertyName("on_drive")] public bool OnDrive { get; init; }
    [JsonPropertyName("index_path")] public string? IndexPath { get; init; }
    [JsonPropertyName("index_bytes")] public ulong IndexBytes { get; init; }
    [JsonPropertyName("encrypted")] public bool Encrypted { get; init; }
    /// When its files were last checked against the index (Unix seconds).
    [JsonPropertyName("last_scan")] public long? LastScan { get; init; }
}

public sealed class DetailRow
{
    [JsonPropertyName("key")] public string Key { get; init; } = "";
    [JsonPropertyName("value")] public string Value { get; init; } = "";
    [JsonPropertyName("filter")] public string? Filter { get; init; }
}

public sealed class DetailSection
{
    [JsonPropertyName("id")] public string Id { get; init; } = "";
    [JsonPropertyName("rows")] public List<DetailRow> Rows { get; init; } = new();
}

public sealed class FileDetails
{
    [JsonPropertyName("path")] public string Path { get; init; } = "";
    [JsonPropertyName("name")] public string Name { get; init; } = "";
    [JsonPropertyName("kind")] public string Kind { get; init; } = "";
    [JsonPropertyName("is_dir")] public bool IsDir { get; init; }
    [JsonPropertyName("size")] public ulong Size { get; init; }
    [JsonPropertyName("modified")] public long Modified { get; init; }
    [JsonPropertyName("sections")] public List<DetailSection> Sections { get; init; } = new();
}

public sealed class IndexStats
{
    [JsonPropertyName("root")] public string Root { get; init; } = "";
    [JsonPropertyName("files")] public ulong Files { get; init; }
    [JsonPropertyName("folders")] public ulong Folders { get; init; }
    [JsonPropertyName("probed")] public ulong Probed { get; init; }
    [JsonPropertyName("reused")] public ulong Reused { get; init; }
    [JsonPropertyName("probe_failed")] public ulong ProbeFailed { get; init; }
    [JsonPropertyName("dataless")] public ulong Dataless { get; init; }
    [JsonPropertyName("scan_errors")] public ulong ScanErrors { get; init; }
    [JsonPropertyName("scan_ms")] public ulong ScanMs { get; init; }
    [JsonPropertyName("probe_ms")] public ulong ProbeMs { get; init; }
    [JsonPropertyName("write_ms")] public ulong WriteMs { get; init; }
    /// A refresh of an indexed folder rather than a first index.
    [JsonPropertyName("incremental")] public bool Incremental { get; init; }
    [JsonPropertyName("added")] public ulong Added { get; init; }
    [JsonPropertyName("removed")] public ulong Removed { get; init; }
    [JsonPropertyName("renamed")] public ulong Renamed { get; init; }
    [JsonPropertyName("modified")] public ulong Modified { get; init; }
    [JsonPropertyName("pending")] public ulong Pending { get; init; }

    /// "3 added, 1 removed, 0 renamed" or "12 files, 3 folders", as the Mac app says it.
    [JsonIgnore]
    public string Summary => Incremental ? $"{Added} added, {Removed} removed, {Renamed} renamed" : $"{Files} files, {Folders} folders";
}

/// refresh, touched: what changed.
public sealed class UpdateStats
{
    [JsonPropertyName("dirs_scanned")] public ulong DirsScanned { get; init; }
    [JsonPropertyName("added")] public ulong Added { get; init; }
    [JsonPropertyName("removed")] public ulong Removed { get; init; }
    [JsonPropertyName("renamed")] public ulong Renamed { get; init; }
    [JsonPropertyName("modified")] public ulong Modified { get; init; }
    [JsonPropertyName("probed")] public ulong Probed { get; init; }
    [JsonPropertyName("probe_failed")] public ulong ProbeFailed { get; init; }
    [JsonPropertyName("pending")] public ulong Pending { get; init; }
    [JsonPropertyName("reused")] public ulong Reused { get; init; }
    [JsonPropertyName("offline_roots")] public List<string> OfflineRoots { get; init; } = new();
    [JsonPropertyName("ms")] public ulong Ms { get; init; }
}

/// roots: one indexed folder.
public sealed class RootInfo
{
    [JsonPropertyName("id")] public long Id { get; init; }
    [JsonPropertyName("path")] public string Path { get; init; } = "";
    [JsonPropertyName("last_verified")] public long LastVerified { get; init; }
    [JsonPropertyName("offline")] public bool Offline { get; init; }
    /// The first full index finished.
    [JsonPropertyName("complete")] public bool Complete { get; init; }
}

public sealed class RefineOption
{
    [JsonPropertyName("token")] public string Token { get; init; } = "";
    [JsonPropertyName("label")] public string Label { get; init; } = "";
    [JsonPropertyName("key")] public string? Key { get; init; }
    [JsonPropertyName("count")] public ulong Count { get; init; }
    [JsonPropertyName("selected")] public bool Selected { get; init; }
    [JsonPropertyName("excluded")] public bool Excluded { get; init; }
    /// A mounted drive not searchable yet: its mount, and why (unindexed,
    /// detached, locked). Choosing it offers to index (unlock, attach) it.
    [JsonPropertyName("mount")] public string? Mount { get; init; }
    [JsonPropertyName("state")] public string? State { get; init; }

    [JsonIgnore] public bool IsWaitingDrive => Mount != null && State != null;
}

public sealed class RefineGroup
{
    [JsonPropertyName("id")] public string Id { get; init; } = "";
    [JsonPropertyName("family")] public string? Family { get; init; }
    [JsonPropertyName("options")] public List<RefineOption> Options { get; init; } = new();
}
