using System.Text.Json.Serialization;

namespace LaserdotKit;

// Duplicates, the cleanup dry run, junk, broken media and checksums
// (internal/core dupes.go, cleanup.go, junk.go, broken.go, checksums.go).

/// dupes options; the defaults are the engine's.
public sealed class DupeOptions
{
    /// Only files matching this query ("" every indexed file).
    [JsonPropertyName("scope")] public string Scope { get; init; } = "";
    [JsonPropertyName("min_size")] public ulong MinSize { get; init; } = 1;
    [JsonPropertyName("exact")] public bool Exact { get; init; } = true;
    [JsonPropertyName("images")] public bool Images { get; init; } = true;
    [JsonPropertyName("videos")] public bool Videos { get; init; } = true;
    [JsonPropertyName("image_distance")] public int ImageDistance { get; init; } = 7;
    [JsonPropertyName("video_distance")] public int VideoDistance { get; init; } = 12;
    [JsonPropertyName("duration_tolerance_ms")] public ulong DurationToleranceMs { get; init; } = 2000;
}

public sealed class DupeMember
{
    [JsonPropertyName("path")] public string Path { get; init; } = "";
    [JsonPropertyName("size")] public ulong Size { get; init; }
    /// Unix seconds.
    [JsonPropertyName("modified")] public long Modified { get; init; }
    /// Which file it was (0: not known), so a cleanup can tell it was replaced.
    [JsonPropertyName("inode")] public ulong Inode { get; init; }
    /// The drive it is on (null: this PC).
    [JsonPropertyName("volume")] public string? Volume { get; init; }
    [JsonPropertyName("width")] public uint? Width { get; init; }
    [JsonPropertyName("height")] public uint? Height { get; init; }
    [JsonPropertyName("hdr")] public bool Hdr { get; init; }
    /// Bits per pixel (per frame for a video): how much detail was kept.
    [JsonPropertyName("bpp")] public double? Bpp { get; init; }
    [JsonPropertyName("channels")] public uint? Channels { get; init; }
    [JsonPropertyName("bitrate")] public ulong? Bitrate { get; init; }
    [JsonPropertyName("duration_ms")] public ulong? DurationMs { get; init; }
    /// The recommended copy to keep (one per group).
    [JsonPropertyName("keep")] public bool Keep { get; init; }
    /// "3840×2160 · HDR · 0.12 bpp · 5.1"
    [JsonPropertyName("summary")] public string Summary { get; init; } = "";

    /// A video or song (Bpp is then per frame).
    [JsonIgnore] public bool Timed => DurationMs != null;
}

public sealed class DupeGroup
{
    /// exact, similar_image or reencoded_video.
    [JsonPropertyName("kind")] public string Kind { get; init; } = "exact";
    /// Best first.
    [JsonPropertyName("members")] public List<DupeMember> Members { get; init; } = new();
    [JsonPropertyName("reclaimable")] public ulong Reclaimable { get; init; }
}

public sealed class DupeReport
{
    [JsonPropertyName("groups")] public List<DupeGroup> Groups { get; init; } = new();
    [JsonPropertyName("reclaimable")] public ulong Reclaimable { get; init; }
    /// Files checked.
    [JsonPropertyName("files")] public ulong Files { get; init; }
    /// Files read.
    [JsonPropertyName("read")] public ulong Read { get; init; }
    [JsonPropertyName("bytes_read")] public ulong BytesRead { get; init; }
    [JsonPropertyName("unreadable")] public ulong Unreadable { get; init; }
    /// null: re-encoded videos are not compared on this computer.
    [JsonPropertyName("video_decoder")] public string? VideoDecoder { get; init; }
    [JsonPropertyName("ms")] public ulong Ms { get; init; }
    /// Stopped early: the groups are what it had found.
    [JsonPropertyName("stopped")] public bool Stopped { get; init; }
}

/// A file as the duplicate scan saw it.
public sealed class CleanupItem
{
    [JsonPropertyName("path")] public string Path { get; init; } = "";
    [JsonPropertyName("size")] public ulong Size { get; init; }
    [JsonPropertyName("modified")] public long Modified { get; init; }
    /// The file the scan saw (null: not known): one put in its place since is left alone.
    [JsonPropertyName("inode")] public ulong? Inode { get; init; }

    public static CleanupItem From(DupeMember m) =>
        new() { Path = m.Path, Size = m.Size, Modified = m.Modified, Inode = m.Inode == 0 ? null : m.Inode };
}

public sealed class CleanupGroup
{
    /// At least one; never touched.
    [JsonPropertyName("keep")] public List<CleanupItem> Keep { get; init; } = new();
    [JsonPropertyName("remove")] public List<CleanupItem> Remove { get; init; } = new();
    /// An exact group: each copy let go is compared with a kept one.
    [JsonPropertyName("exact")] public bool? Exact { get; init; }
}

/// {"to":"trash"} or {"to":"folder","folder":"…"}.
public sealed class CleanupDest
{
    [JsonPropertyName("to")] public string To { get; init; } = "trash";
    [JsonPropertyName("folder")] public string? Folder { get; init; }

    public static CleanupDest Trash => new();
    public static CleanupDest ToFolder(string folder) => new() { To = "folder", Folder = folder };
}

public sealed class CleanupRequest
{
    [JsonPropertyName("groups")] public List<CleanupGroup> Groups { get; init; } = new();
    [JsonPropertyName("dest")] public CleanupDest Dest { get; init; } = CleanupDest.Trash;
    /// For exact groups: "quick" (start, middle, end) or "full" (every byte).
    [JsonPropertyName("check")] public string? Check { get; init; }
}

public sealed class PlannedMove
{
    [JsonPropertyName("from")] public string From { get; init; } = "";
    /// The folder destination; null for the Trash (Recycle Bin).
    [JsonPropertyName("to")] public string? To { get; init; }
    [JsonPropertyName("size")] public ulong Size { get; init; }
}

/// cleanup_plan: the dry run.
public sealed class CleanupPlan
{
    [JsonPropertyName("moves")] public List<PlannedMove> Moves { get; init; } = new();
    [JsonPropertyName("bytes")] public ulong Bytes { get; init; }
    /// Files or groups left alone, and why.
    [JsonPropertyName("skipped")] public List<string> Skipped { get; init; } = new();
}

/// A group as the user decided it: what stays, what goes.
public sealed class CleanupSet
{
    public List<DupeMember> Keep { get; init; } = new();
    public List<DupeMember> Remove { get; init; } = new();
    /// An exact group: the copies let go are compared byte for byte with a kept one.
    public bool Exact { get; init; }
}

/// The dry run shown before anything moves, over every batch.
public sealed class CleanupPreview
{
    public int Files { get; set; }
    public ulong Bytes { get; set; }
    public List<string> Skipped { get; } = new();
    /// The files that would move (each checked unchanged and not the kept copy).
    public List<string> Paths { get; } = new();
}

/// A file or folder nobody needs.
public sealed class JunkItem
{
    [JsonPropertyName("path")] public string Path { get; init; } = "";
    [JsonPropertyName("size")] public long Size { get; init; }
    /// system, partial, empty_file, empty_folder.
    [JsonPropertyName("why")] public string Why { get; init; } = "";
}

/// A junk walk while it runs.
public sealed class JunkProgress
{
    [JsonPropertyName("running")] public bool Running { get; init; }
    [JsonPropertyName("folders")] public ulong Folders { get; init; }
    [JsonPropertyName("current")] public string Current { get; init; } = "";
    /// The finds from From on.
    [JsonPropertyName("items")] public List<JunkItem> Items { get; init; } = new();
    [JsonPropertyName("from")] public int From { get; init; }
    /// Finds so far.
    [JsonPropertyName("total")] public int Total { get; init; }
    /// The place being walked (or last walked).
    [JsonPropertyName("root")] public string Root { get; init; } = "";
    /// Files and folders the walk could not read.
    [JsonPropertyName("unreadable")] public int Unreadable { get; init; }
}

/// A picture, video or song that cannot be what it claims.
public sealed class BrokenItem
{
    [JsonPropertyName("path")] public string Path { get; init; } = "";
    [JsonPropertyName("size")] public ulong Size { get; init; }
    /// empty, unreadable, no_picture, no_length.
    [JsonPropertyName("why")] public string Why { get; init; } = "";
    [JsonPropertyName("volume")] public string? Volume { get; init; }
}

/// A drive's checksum list (bit-rot protection), kept on the drive.
public sealed class ChecksumStatus
{
    [JsonPropertyName("exists")] public bool Exists { get; init; }
    [JsonPropertyName("files")] public ulong Files { get; init; }
    [JsonPropertyName("saved_at")] public long SavedAt { get; init; }
    /// Files on the drive not in the list yet.
    [JsonPropertyName("unlisted")] public ulong Unlisted { get; init; }
    /// There is a list, but it cannot be read (saving keeps it aside).
    [JsonPropertyName("damaged")] public bool Damaged { get; init; }
}

public sealed class ChecksumReport
{
    /// Listed (save) or checked (check).
    [JsonPropertyName("files")] public ulong Files { get; init; }
    [JsonPropertyName("read")] public ulong Read { get; init; }
    /// Same size and date, different contents.
    [JsonPropertyName("damaged")] public List<string> Damaged { get; init; } = new();
    [JsonPropertyName("missing")] public List<string> Missing { get; init; } = new();
    /// Edited since (new date): not damage.
    [JsonPropertyName("changed")] public ulong Changed { get; init; }
    [JsonPropertyName("stopped")] public bool Stopped { get; init; }
    [JsonPropertyName("ms")] public ulong Ms { get; init; }
}

public sealed class ChecksumProgress
{
    [JsonPropertyName("running")] public bool Running { get; init; }
    /// saving, checking.
    [JsonPropertyName("phase")] public string Phase { get; init; } = "";
    [JsonPropertyName("done")] public ulong Done { get; init; }
    [JsonPropertyName("total")] public ulong Total { get; init; }
    [JsonPropertyName("bytes")] public ulong Bytes { get; init; }
    [JsonPropertyName("current")] public string Current { get; init; } = "";
}
