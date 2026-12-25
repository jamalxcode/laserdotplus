// laserdotplus-update-check.exe: the only Windows code of Laserdot+ that uses
// the network (the owner: "build the windows updater like the mac one"). It
// speaks to GitHub only — no cookies, no cache — and sends nothing about the
// user or their files. The app and its engine have no network code (CI checks).
//
//   laserdotplus-update-check
//       asks which release is the latest (one HEAD request) and prints its
//       version ("0.1.51"), and "no-installer" on a second line when that
//       release has no Windows installer (yet).
//   laserdotplus-update-check --install 0.1.51 --app "C:\Program Files\LaserdotPlus" --pid 123
//       (run from a copy in the temporary folder) downloads that release's
//       installer from GitHub, checks it is Laserdot+ at that version and prints
//       "ready"; waits for the running Laserdot+ (pid) to quit; runs the
//       installer (Windows asks for permission once); opens Laserdot+ again.
//   --check-only: stops after "ready" (CI: download and check, install nothing).

using System.ComponentModel;
using System.Diagnostics;
using System.Net;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

const string Repo = "https://github.com/jamalxcode/laserdotplus";
// The installer's upgrade code (windows/installer/LaserdotPlus.wxs): an update
// is only ever the same product.
const string UpgradeCode = "{0B3C9E4A-58F1-4C2E-A6D7-91E2B4C7F305}";

var temporary = new List<string>();

int Finish(int code)
{
    foreach (var t in temporary)
        try { if (Directory.Exists(t)) Directory.Delete(t, true); } catch (IOException) { } catch (UnauthorizedAccessException) { }
    return code;
}

int Fail(string message)
{
    Console.Error.WriteLine(message);
    return Finish(1);
}

HttpClient Client()
{
    var handler = new HttpClientHandler
    {
        AllowAutoRedirect = false, // each redirect is checked (GitHub's hosts only)
        UseCookies = false,
        UseProxy = true,
    };
    var c = new HttpClient(handler) { Timeout = TimeSpan.FromMinutes(10) };
    c.DefaultRequestHeaders.UserAgent.ParseAdd("Laserdot+");
    c.DefaultRequestHeaders.CacheControl = new System.Net.Http.Headers.CacheControlHeaderValue { NoCache = true, NoStore = true };
    return c;
}

static bool GitHubHost(Uri u) =>
    u.Scheme == "https" && (u.Host == "github.com" || u.Host.EndsWith(".githubusercontent.com", StringComparison.Ordinal));

string? Latest(HttpClient c)
{
    // The answer is the redirect itself (…/releases/tag/v0.1.51): the page
    // it points to is never downloaded.
    using var req = new HttpRequestMessage(HttpMethod.Head, Repo + "/releases/latest");
    using var resp = c.Send(req);
    var loc = resp.Headers.Location?.ToString();
    if (loc == null) return null;
    var tag = loc.TrimEnd('/').Split('/').Last();
    return tag.StartsWith('v') && Regex.IsMatch(tag[1..], @"^[0-9]+\.[0-9]+\.[0-9]+$") ? tag[1..] : null;
}

bool HasInstaller(HttpClient c, string version)
{
    using var req = new HttpRequestMessage(HttpMethod.Head, $"{Repo}/releases/download/v{version}/LaserdotPlus-{version}-Setup.msi");
    using var resp = c.Send(req);
    var code = (int)resp.StatusCode;
    return code is >= 200 and < 400;
}

void Download(HttpClient c, string url, string to)
{
    var uri = new Uri(url);
    for (var hops = 0; ; hops++)
    {
        if (!GitHubHost(uri)) throw new InvalidOperationException($"not from GitHub: {uri.Host}");
        using var resp = c.Send(new HttpRequestMessage(HttpMethod.Get, uri), HttpCompletionOption.ResponseHeadersRead);
        if ((int)resp.StatusCode is >= 300 and < 400 && resp.Headers.Location != null && hops < 5)
        {
            uri = resp.Headers.Location.IsAbsoluteUri ? resp.Headers.Location : new Uri(uri, resp.Headers.Location);
            continue;
        }
        if (resp.StatusCode != HttpStatusCode.OK) throw new InvalidOperationException($"GitHub answered {(int)resp.StatusCode}");
        using var src = resp.Content.ReadAsStream();
        using var dst = File.Create(to);
        src.CopyTo(dst);
        return;
    }
}

int Install(string version, string app, int pid, bool checkOnly)
{
    if (!Regex.IsMatch(version, @"^[0-9]+\.[0-9]+\.[0-9]+$")) return Fail($"bad version {version}");
    var work = Path.Combine(Path.GetTempPath(), "laserdotplus-update", Guid.NewGuid().ToString("N"));
    Directory.CreateDirectory(work);
    temporary.Add(work); // the download: removed on the way out

    // 1. The release's installer, from GitHub.
    var msi = Path.Combine(work, $"LaserdotPlus-{version}-Setup.msi");
    try { using var c = Client(); Download(c, $"{Repo}/releases/download/v{version}/LaserdotPlus-{version}-Setup.msi", msi); }
    catch (Exception e) when (e is HttpRequestException or IOException or InvalidOperationException or TaskCanceledException)
    {
        return Fail($"download failed: {e.Message}");
    }

    // 2. It is Laserdot+ (the same upgrade code), at that version.
    var (code, ver) = (Msi.Property(msi, "UpgradeCode"), Msi.Property(msi, "ProductVersion"));
    if (!string.Equals(code, UpgradeCode, StringComparison.OrdinalIgnoreCase) || ver != version)
        return Fail($"the download is not Laserdot+ {version} (found {ver ?? "nothing"}): not installed");
    Console.WriteLine("ready");
    Console.Out.Flush();
    if (checkOnly) return Finish(0);

    // 3. Once Laserdot+ has quit (its engine with it): never installed under
    // a running copy.
    try
    {
        using var p = Process.GetProcessById(pid);
        if (!p.WaitForExit(60_000)) return Fail("Laserdot+ did not quit: not installed (try again)");
    }
    catch (ArgumentException) { } // already gone
    for (var i = 0; i < 100 && Process.GetProcessesByName("laserdotd").Length > 0; i++) Thread.Sleep(100);

    // 4. The installer: Windows asks for permission once (it installs for
    // everyone on this PC and sets the engine's firewall rules); it shows its
    // progress and replaces the old version.
    int exit;
    try
    {
        using var p = Process.Start(new ProcessStartInfo("msiexec.exe", $"/i \"{msi}\" /qb! /norestart")
        {
            UseShellExecute = true, Verb = "runas",
        })!;
        p.WaitForExit();
        exit = p.ExitCode;
    }
    catch (Win32Exception e) when (e.NativeErrorCode == 1223) // the permission was refused
    {
        Reopen(app);
        return Fail("the update was not installed: Windows was not given permission");
    }
    if (exit != 0 && exit != 3010)
    {
        Reopen(app);
        return Fail($"the installer stopped (code {exit}): Laserdot+ was not changed");
    }

    // 5. The new version opens.
    Reopen(app);
    return Finish(0);
}

static void Reopen(string app)
{
    var exe = Path.Combine(app, "LaserdotPlus.exe");
    if (Environment.GetEnvironmentVariable("LASERDOTPLUS_UPDATE_NO_OPEN") != null || !File.Exists(exe)) return;
    try { Process.Start(new ProcessStartInfo(exe) { UseShellExecute = true, WorkingDirectory = app }); }
    catch (Win32Exception) { }
}

string? Value(string flag)
{
    var i = Array.IndexOf(args, flag);
    return i >= 0 && i + 1 < args.Length ? args[i + 1] : null;
}

if (Value("--install") is { } v)
{
    var app = Value("--app") ?? "";
    var check = args.Contains("--check-only");
    if (!int.TryParse(Value("--pid"), out var pid) && !check) return Fail("usage: --install VERSION --app FOLDER --pid PID");
    return Install(v, app, pid, check);
}
try
{
    using var c = Client();
    var latest = Latest(c);
    if (latest == null) return Fail("no answer from GitHub: no release found");
    Console.WriteLine(latest);
    // A release can come out before its Windows installer (or without it):
    // then there is nothing to install yet.
    if (!HasInstaller(c, latest)) Console.WriteLine("no-installer");
    return 0;
}
catch (Exception e) when (e is HttpRequestException or TaskCanceledException)
{
    return Fail($"no answer from GitHub: {e.Message}");
}

/// An installer's properties, read with Windows Installer itself (msi.dll).
static class Msi
{
    [DllImport("msi.dll", CharSet = CharSet.Unicode)]
    static extern uint MsiOpenDatabaseW(string path, IntPtr persist, out IntPtr db);
    [DllImport("msi.dll", CharSet = CharSet.Unicode)]
    static extern uint MsiDatabaseOpenViewW(IntPtr db, string query, out IntPtr view);
    [DllImport("msi.dll")]
    static extern uint MsiViewExecute(IntPtr view, IntPtr record);
    [DllImport("msi.dll")]
    static extern uint MsiViewFetch(IntPtr view, out IntPtr record);
    [DllImport("msi.dll", CharSet = CharSet.Unicode)]
    static extern uint MsiRecordGetStringW(IntPtr record, uint field, StringBuilder? value, ref uint size);
    [DllImport("msi.dll")]
    static extern uint MsiCloseHandle(IntPtr h);

    public static string? Property(string path, string name)
    {
        if (!Regex.IsMatch(name, "^[A-Za-z]+$")) return null;
        if (MsiOpenDatabaseW(path, IntPtr.Zero /* read only */, out var db) != 0) return null;
        try
        {
            if (MsiDatabaseOpenViewW(db, $"SELECT `Value` FROM `Property` WHERE `Property`='{name}'", out var view) != 0) return null;
            try
            {
                if (MsiViewExecute(view, IntPtr.Zero) != 0 || MsiViewFetch(view, out var rec) != 0) return null;
                try
                {
                    uint size = 0;
                    var sb = new StringBuilder(1);
                    MsiRecordGetStringW(rec, 1, sb, ref size); // size without the terminator
                    sb = new StringBuilder((int)size + 1);
                    size++;
                    return MsiRecordGetStringW(rec, 1, sb, ref size) == 0 ? sb.ToString() : null;
                }
                finally { MsiCloseHandle(rec); }
            }
            finally { MsiCloseHandle(view); }
        }
        finally { MsiCloseHandle(db); }
    }
}
