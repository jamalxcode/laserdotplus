using System.Diagnostics;
using System.Text;

namespace LaserdotKit;

/// The app's engine: starts laserdotd (bundled beside the app), waits for its
/// socket, and serializes calls on one connection. Long jobs (indexing) get
/// a connection of their own so searches keep answering.
public sealed partial class Engine : IDisposable
{
    readonly object gate = new();
    EngineClient? client;
    Process? process;
    readonly StringBuilder messages = new(); // the engine's messages, in memory only (privacy)

    public string DbPath { get; }
    public string SocketPath { get; }
    /// Where drives are looked for; null = the drive letters. The self-test
    /// gives an empty folder, so it never sees (or indexes) a real drive.
    public string? VolumesDir { get; }

    public Engine(string dbPath, string? socketPath = null, string? volumesDir = null)
    {
        DbPath = dbPath;
        VolumesDir = volumesDir;
        SocketPath = socketPath ?? Path.Combine(Path.GetDirectoryName(dbPath)!, "laserdotd.sock");
    }

    /// This PC's index: %LOCALAPPDATA%\laserdotplus\index.db (never synced
    /// to another computer).
    public static string DefaultDbPath()
    {
        var local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        return Path.Combine(local, "laserdotplus", "index.db");
    }

    /// laserdotd beside the app, or LASERDOTD.
    public static string? FindEngine()
    {
        var env = Environment.GetEnvironmentVariable("LASERDOTD");
        if (!string.IsNullOrEmpty(env) && File.Exists(env)) return env;
        foreach (var name in new[] { "laserdotd.exe", "laserdotd" })
        {
            var p = Path.Combine(AppContext.BaseDirectory, name);
            if (File.Exists(p)) return p;
        }
        return null;
    }

    /// What the engine said when it would not start (no paths: they are
    /// replaced as the engine's crash log does).
    public string LastMessages { get { lock (messages) return messages.ToString(); } }

    /// Connects to a running engine, or starts one and waits for it.
    public void Start(TimeSpan? wait = null)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(DbPath)!);
        var live = EngineClient.ConnectLive(SocketPath);
        if (live != null) { lock (gate) client = live; return; }
        var exe = FindEngine() ?? throw new EngineException("laserdotd is missing from the app's folder: reinstall Laserdot+");
        var psi = new ProcessStartInfo(exe)
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardError = true,
            RedirectStandardOutput = true,
        };
        psi.ArgumentList.Add("--db");
        psi.ArgumentList.Add(DbPath);
        psi.ArgumentList.Add("--socket");
        psi.ArgumentList.Add(SocketPath);
        if (VolumesDir != null)
        {
            psi.ArgumentList.Add("--volumes");
            psi.ArgumentList.Add(VolumesDir);
        }
        process = Process.Start(psi) ?? throw new EngineException("laserdotd did not start");
        process.ErrorDataReceived += (_, e) => Note(e.Data);
        process.OutputDataReceived += (_, e) => Note(e.Data);
        process.BeginErrorReadLine();
        process.BeginOutputReadLine();
        var end = DateTime.UtcNow + (wait ?? TimeSpan.FromSeconds(30));
        while (DateTime.UtcNow < end)
        {
            if (process.HasExited)
            {
                process.WaitForExit();
                throw new EngineException("laserdotd stopped: " + LastMessages.Trim());
            }
            var c = EngineClient.ConnectLive(SocketPath);
            if (c != null) { lock (gate) client = c; return; }
            Thread.Sleep(100);
        }
        throw new EngineException("laserdotd did not answer");
    }

    void Note(string? line)
    {
        if (string.IsNullOrEmpty(line)) return;
        lock (messages)
        {
            messages.AppendLine(Redact.Paths(line));
            if (messages.Length > 8000) messages.Remove(0, messages.Length - 8000);
        }
    }

    internal T Call<T>(Request r)
    {
        lock (gate)
        {
            if (client == null) throw new EngineException("laserdotd is not running");
            if (!Supports(r.Op)) throw new EngineException($"`{r.Op}` is not supported by this laserdotd", new RemoteError { Message = "unsupported", Code = "unsupported" });
            try { return client.Call<T>(r); }
            catch (EngineException e) when (e.Remote != null) { Remember(r.Op, e); throw; }
            catch (EngineException)
            {
                // Broken: reconnect once to a live engine, never send twice.
                client.Dispose();
                client = EngineClient.ConnectLive(SocketPath);
                throw;
            }
        }
    }

    public Status Status() => Call<Status>(new Request { Op = "status" });

    /// A search, on a line of its own (typing never waits behind a slow request).
    public SearchResults Search(string query, string sort = "relevance", bool reverse = false, int offset = 0, int limit = 500, bool typo = true) =>
        searchLine.Call<SearchResults>(this, new Request { Op = "search", Query = query, Sort = sort, Reverse = reverse, Offset = offset, Limit = limit, Typo = typo });

    /// The mounted drives, on a line of its own (a sleeping disk takes seconds).
    public List<Drive> Drives() => drivesLine.Call<List<Drive>>(this, new Request { Op = "drives" });

    /// Everything known about one file, read from its header now, on a line
    /// of its own.
    public FileDetails Details(string path) => detailsLine.Call<FileDetails>(this, new Request { Op = "details", Path = path });

    /// The choices a search's results have (resolutions, sound, type…), with counts.
    public List<RefineGroup> Refine(string query) => guideLine.Call<List<RefineGroup>>(this, new Request { Op = "refine", Query = query });

    /// The indexed folders of this PC.
    public List<RootInfo> Roots() => Call<List<RootInfo>>(new Request { Op = "roots" });

    /// Indexes a folder (or refreshes it if already indexed) on a connection
    /// of its own, no time limit: a big folder can take more than an hour.
    public IndexStats Index(string path) => Long<IndexStats>(new Request { Op = "index", Path = path });

    /// Makes a drive's own index (on the drive) on a connection of its own,
    /// no time limit; a passphrase encrypts it.
    public IndexStats IndexDrive(string mount, string? passphrase = null) =>
        Long<IndexStats>(new Request { Op = "drive_index", Mount = mount, Passphrase = passphrase });

    /// Asks the engine this app started to stop.
    public void Dispose()
    {
        lock (gate)
        {
            if (process != null && !process.HasExited)
            {
                try { client?.Call<System.Text.Json.JsonElement>(new Request { Op = "shutdown" }); } catch (EngineException) { }
                if (!process.WaitForExit(3000)) { try { process.Kill(); } catch (InvalidOperationException) { } }
            }
            client?.Dispose();
            client = null;
        }
        CloseLines();
    }
}
