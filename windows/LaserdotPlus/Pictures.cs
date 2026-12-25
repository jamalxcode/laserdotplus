using Windows.Data.Pdf;
using Windows.Graphics.Imaging;
using Windows.Media.Editing;
using Windows.Storage;
using Windows.Storage.Streams;

namespace LaserdotPlus;

/// Pictures of files — a photo, a video's frame, a PDF's first page — decoded
/// by the app, in memory, off the UI thread, three at a time. Never through
/// Windows' thumbnail cache (it would keep a copy of a drive's pictures on
/// this PC: CI fails on the shell's thumbnail calls). Kept in a cache limited
/// by bytes (120 MB), forgotten when the app quits.
static class Pictures
{
    static readonly SemaphoreSlim slots = new(3);
    // Windows' video frame reader fails when several run at once: one at a time.
    static readonly SemaphoreSlim videoSlot = new(1);
    static readonly object gate = new();
    static readonly LinkedList<(string Key, SoftwareBitmap Bitmap, long Bytes)> lru = new();
    static readonly Dictionary<string, LinkedListNode<(string Key, SoftwareBitmap Bitmap, long Bytes)>> byKey = new();
    static long cached;
    const long Limit = 120L * 1024 * 1024;
    const long MaxFileBytes = 300L * 1024 * 1024; // a bigger picture is not read whole for a thumbnail

    public static bool CanShow(string kind, string name)
    {
        var ext = Path.GetExtension(name).ToLowerInvariant();
        return kind == "image" || kind == "video" || ext == ".pdf";
    }

    static string Key(string path, ulong size, long modified, int width, double at) => $"{path}\n{size}\n{modified}\n{width}\n{at}";

    /// The last load's failure, its kind only (no file names): the self-test reports it.
    internal static string? LastError
    {
        get { lock (errors) return string.Join(" | ", errors); }
        set { if (value != null) lock (errors) errors.Add(value); }
    }
    static readonly SortedSet<string> errors = new();
    internal static int Started, Decoded;

    public static SoftwareBitmap? Cached(string path, ulong size, long modified, int width, double at = -1)
    {
        lock (gate)
        {
            if (!byKey.TryGetValue(Key(path, size, modified, width, at), out var node)) return null;
            lru.Remove(node);
            lru.AddFirst(node);
            return node.Value.Bitmap;
        }
    }

    /// A picture of the file at most `width` pixels wide; null when there is
    /// none (not a picture, unreadable, cancelled). `at` is a video's time in
    /// seconds (-1: a tenth of the way in).
    public static async Task<SoftwareBitmap?> Load(string path, string kind, ulong size, long modified, int width, CancellationToken cancel, double at = -1)
    {
        if (Cached(path, size, modified, width, at) is { } hit) return hit;
        Interlocked.Increment(ref Started);
        try
        {
            await slots.WaitAsync(cancel);
        }
        catch (OperationCanceledException) { return null; }
        try
        {
            if (cancel.IsCancellationRequested) return null;
            var bmp = await Task.Run(() => Decode(path, kind, size, width, at), cancel);
            if (bmp != null) Interlocked.Increment(ref Decoded);
            if (bmp != null) Put(Key(path, size, modified, width, at), bmp);
            return bmp;
        }
        catch (Exception e) { LastError = $"{e.GetType().Name} 0x{e.HResult:X8}"; return null; }
        finally { slots.Release(); }
    }

    static void Put(string key, SoftwareBitmap bmp)
    {
        long bytes = (long)bmp.PixelWidth * bmp.PixelHeight * 4;
        lock (gate)
        {
            if (byKey.ContainsKey(key)) return;
            byKey[key] = lru.AddFirst((key, bmp, bytes));
            cached += bytes;
            while (cached > Limit && lru.Last is { } last)
            {
                lru.RemoveLast();
                byKey.Remove(last.Value.Key);
                cached -= last.Value.Bytes;
            }
        }
    }

    public static void Forget()
    {
        lock (gate)
        {
            lru.Clear();
            byKey.Clear();
            cached = 0;
        }
    }

    static async Task<SoftwareBitmap?> Decode(string path, string kind, ulong size, int width, double at)
    {
        IRandomAccessStream? stream = null;
        var stage = new System.Runtime.CompilerServices.StrongBox<string>("read");
        try
        {
            stage.Value = kind == "video" ? "video frame" : "read";
            if (kind == "video")
            {
                await videoSlot.WaitAsync();
                try { stream = await VideoFrame(path, width, at, stage); }
                finally { videoSlot.Release(); }
            }
            else if (Path.GetExtension(path).Equals(".pdf", StringComparison.OrdinalIgnoreCase))
                stream = await PdfPage(path, width, stage);
            else if (size <= MaxFileBytes)
                stream = await FileBytes(path);
            if (stream == null) return null;
            return await Scaled(stream, width, stage);
        }
        catch (Exception e) when (e is not OperationCanceledException)
        {
            LastError = $"{kind} {Path.GetExtension(path).ToLowerInvariant()} {stage.Value}: {e.GetType().Name} 0x{e.HResult:X8}";
            throw;
        }
        finally
        {
            stream?.Dispose();
        }
    }

    /// The file read into memory with full sharing (Explorer can rename or
    /// delete it meanwhile).
    static async Task<IRandomAccessStream> FileBytes(string path)
    {
        byte[] bytes;
        using (var f = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, 1 << 16, useAsync: true))
        using (var buf = new MemoryStream())
        {
            await f.CopyToAsync(buf);
            bytes = buf.ToArray();
        }
        // Into a Windows stream with Windows' own writer (the .NET wrapper
        // around it closed it too early on some PCs: ObjectDisposedException).
        var mem = new InMemoryRandomAccessStream();
        var dw = new DataWriter(mem);
        dw.WriteBytes(bytes);
        await dw.StoreAsync();
        await dw.FlushAsync();
        dw.DetachStream();
        dw.Dispose();
        mem.Seek(0);
        return mem;
    }

    static async Task<IRandomAccessStream?> VideoFrame(string path, int width, double at, System.Runtime.CompilerServices.StrongBox<string> stage)
    {
        stage.Value = "video file";
        var file = await StorageFile.GetFileFromPathAsync(path);
        stage.Value = "video clip";
        var clip = await MediaClip.CreateFromFileAsync(file);
        var comp = new MediaComposition();
        comp.Clips.Add(clip);
        var length = clip.OriginalDuration;
        var when = at >= 0 ? TimeSpan.FromSeconds(at) : TimeSpan.FromTicks(length.Ticks / 10);
        if (when >= length) when = length > TimeSpan.FromSeconds(1) ? length - TimeSpan.FromSeconds(1) : TimeSpan.Zero;
        var props = clip.GetVideoEncodingProperties();
        var h = props.Width > 0 ? (int)(width * (double)props.Height / props.Width) : width * 9 / 16;
        stage.Value = $"video thumbnail {width}x{Math.Max(h, 1)}";
        var frame = await comp.GetThumbnailAsync(when, width, Math.Max(h, 1), VideoFramePrecision.NearestKeyFrame);
        return frame;
    }

    /// A video's length in seconds (0 when unknown).
    public static async Task<double> VideoSeconds(string path)
    {
        try
        {
            await videoSlot.WaitAsync();
            try
            {
                var file = await StorageFile.GetFileFromPathAsync(path);
                var clip = await MediaClip.CreateFromFileAsync(file);
                return clip.OriginalDuration.TotalSeconds;
            }
            finally { videoSlot.Release(); }
        }
        catch (Exception) { return 0; }
    }

    static async Task<IRandomAccessStream?> PdfPage(string path, int width, System.Runtime.CompilerServices.StrongBox<string> stage)
    {
        stage.Value = "pdf read";
        using var bytes = await FileBytes(path);
        stage.Value = "pdf open";
        var doc = await PdfDocument.LoadFromStreamAsync(bytes);
        if (doc.PageCount == 0) return null;
        using var page = doc.GetPage(0);
        var mem = new InMemoryRandomAccessStream();
        stage.Value = "pdf render";
        await page.RenderToStreamAsync(mem, new PdfPageRenderOptions { DestinationWidth = (uint)width });
        mem.Seek(0);
        return mem;
    }

    static async Task<SoftwareBitmap> Scaled(IRandomAccessStream stream, int width, System.Runtime.CompilerServices.StrongBox<string> stage)
    {
        stage.Value = "decoder";
        var dec = await BitmapDecoder.CreateAsync(stream);
        var w = dec.OrientedPixelWidth;
        var h = dec.OrientedPixelHeight;
        var t = new BitmapTransform { InterpolationMode = BitmapInterpolationMode.Fant };
        if (w > width && w > 0)
        {
            var scale = (double)width / w;
            // Scaling applies before the rotation: give it the stored size.
            var rotated = dec.OrientedPixelWidth != dec.PixelWidth;
            t.ScaledWidth = (uint)Math.Max(1, Math.Round((rotated ? h : w) * scale));
            t.ScaledHeight = (uint)Math.Max(1, Math.Round((rotated ? w : h) * scale));
        }
        stage.Value = "pixels";
        try
        {
            return await dec.GetSoftwareBitmapAsync(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied, t,
                ExifOrientationMode.RespectExifOrientation, ColorManagementMode.ColorManageToSRgb);
        }
        catch (ArgumentException)
        {
            // Some Windows builds refuse colour management for some pictures
            // (E_INVALIDARG): the picture as it is stored is still right.
            stage.Value = "pixels (no colour management)";
            return await dec.GetSoftwareBitmapAsync(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied, t,
                ExifOrientationMode.RespectExifOrientation, ColorManagementMode.DoNotColorManage);
        }
    }
}
