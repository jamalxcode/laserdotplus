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
            return client.Call<T>(r);
        }
    }

    public Status Status() => Call<Status>(new Request { Op = "status" });

    public SearchResults Search(string query, string sort = "relevance", bool reverse = false, int offset = 0, int limit = 500) =>
        Call<SearchResults>(new Request { Op = "search", Query = query, Sort = sort, Reverse = reverse, Offset = offset, Limit = limit });

    public List<Drive> Drives() => Call<List<Drive>>(new Request { Op = "drives" });

    public FileDetails Details(string path) => Call<FileDetails>(new Request { Op = "details", Path = path });

    public List<RefineGroup> Refine(string query) => Call<List<RefineGroup>>(new Request { Op = "refine", Query = query });

    public List<string> Roots() => Call<List<string>>(new Request { Op = "roots" });

    /// Indexes a folder on a connection of its own (it can take minutes).
    public IndexStats Index(string path)
    {
        using var c = new EngineClient(SocketPath, TimeSpan.FromHours(6));
        return c.Call<IndexStats>(new Request { Op = "index", Path = path });
    }

    /// Makes a drive's own index (on the drive) on a connection of its own.
    public void IndexDrive(string mount)
    {
        using var c = new EngineClient(SocketPath, TimeSpan.FromHours(24));
        c.Call<System.Text.Json.JsonElement>(new Request { Op = "drive_index", Mount = mount });
    }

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
    }
}
