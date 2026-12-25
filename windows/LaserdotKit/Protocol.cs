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
    [JsonPropertyName("mount")] public string? Mount { get; init; }
}

public sealed class RemoteError
{
    [JsonPropertyName("message")] public string Message { get; init; } = "";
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
}

public sealed class Hit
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
}

public sealed class SearchResults
{
    [JsonPropertyName("total")] public ulong Total { get; init; }
    [JsonPropertyName("hits")] public List<Hit> Hits { get; init; } = new();
    [JsonPropertyName("elapsed_us")] public ulong ElapsedUs { get; init; }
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
}

public sealed class RefineOption
{
    [JsonPropertyName("token")] public string Token { get; init; } = "";
    [JsonPropertyName("label")] public string Label { get; init; } = "";
    [JsonPropertyName("key")] public string? Key { get; init; }
    [JsonPropertyName("count")] public ulong Count { get; init; }
    [JsonPropertyName("selected")] public bool Selected { get; init; }
    [JsonPropertyName("excluded")] public bool Excluded { get; init; }
}

public sealed class RefineGroup
{
    [JsonPropertyName("id")] public string Id { get; init; } = "";
    [JsonPropertyName("family")] public string? Family { get; init; }
    [JsonPropertyName("options")] public List<RefineOption> Options { get; init; } = new();
}
