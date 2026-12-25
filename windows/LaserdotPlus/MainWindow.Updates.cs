using System.Diagnostics;
using System.Reflection;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using static LaserdotPlus.Strings;

namespace LaserdotPlus;

/// Updates, as on the Mac (the owner: "build the windows updater like the mac
/// one"): the bundled laserdotplus-update-check.exe — the only Windows code
/// that uses the network, speaking to GitHub only and sending nothing about
/// the user or their files — finds the latest release; when it is newer,
/// Install and Relaunch has a copy of the helper (in the temporary folder, as
/// the installer replaces this folder) download it, check it, run the
/// installer once Laserdot+ has quit, and open Laserdot+ again. Checked when
/// asked, and as often as Tools ▸ Look for updates says (once a day at first).
public sealed partial class MainWindow
{
    static readonly string[] rhythms = { "hourly", "daily", "weekly", "off" };
    DispatcherQueueTimer? updateTimer;
    bool checkingUpdates, installingUpdate;

    static string HelperPath => Path.Combine(AppContext.BaseDirectory, "laserdotplus-update-check.exe");
    static string UpdateTemp => Path.Combine(Path.GetTempPath(), "laserdotplus-update");

    /// This copy's version ("0.1.51"), set when it was built.
    internal static string CurrentVersion
    {
        get
        {
            var v = Assembly.GetExecutingAssembly().GetName().Version;
            return v == null ? "0" : $"{v.Major}.{v.Minor}.{v.Build}";
        }
    }

    /// Check for Updates… and Look for updates ▸ … in the Tools menu.
    void AddUpdates(MenuFlyout m)
    {
        if (!File.Exists(HelperPath)) return;
        m.Items.Add(new MenuFlyoutSeparator());
        var check = new MenuFlyoutItem { Text = L("updates.check"), Icon = new FontIcon { Glyph = "\uE895" } };
        check.Click += (_, _) => CheckForUpdates(quiet: false);
        m.Items.Add(check);
        var how = new MenuFlyoutSubItem { Text = L("updates.rhythm") };
        foreach (var r in rhythms)
        {
            var item = new RadioMenuFlyoutItem { Text = L("updates.rhythm." + r), GroupName = "updates", IsChecked = settings.UpdateRhythm == r };
            item.Click += (_, _) => { settings.UpdateRhythm = r; settings.Save(dbPath); };
            how.Items.Add(item);
        }
        m.Items.Add(how);
    }

    /// At start, then every hour while Laserdot+ stays open: when due.
    void StartUpdateChecks()
    {
        if (selfTest != null || !File.Exists(HelperPath)) return;
        // A copy of the helper left by the last update (it cannot remove itself).
        try { if (Directory.Exists(UpdateTemp)) Directory.Delete(UpdateTemp, true); }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
        CheckIfDue();
        updateTimer = DispatcherQueue.CreateTimer();
        updateTimer.Interval = TimeSpan.FromHours(1);
        updateTimer.Tick += (_, _) => CheckIfDue();
        updateTimer.Start();
    }

    void CheckIfDue()
    {
        var every = settings.UpdateRhythm switch
        {
            "hourly" => 3_500.0,
            "weekly" => 7 * 86_400.0,
            "off" => double.PositiveInfinity,
            _ => 86_400.0,
        };
        if (DateTimeOffset.UtcNow.ToUnixTimeSeconds() - settings.UpdateLast > every) CheckForUpdates(quiet: true);
    }

    /// `quiet`: say nothing unless a newer version exists.
    void CheckForUpdates(bool quiet)
    {
        if (checkingUpdates) return;
        checkingUpdates = true;
        _ = Task.Run(LatestVersion).ContinueWith(t => DispatcherQueue.TryEnqueue(async () =>
        {
            checkingUpdates = false;
            var latest = t.Result;
            if (latest != null)
            {
                settings.UpdateLast = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
                settings.Save(dbPath);
            }
            await ShowUpdate(latest, quiet);
        }));
    }

    async Task ShowUpdate(string? latest, bool quiet)
    {
        if (latest == null)
        {
            if (!quiet) await Tell(L("updates.failed"), L("updates.failed.help"));
            return;
        }
        if (Newer(latest, CurrentVersion))
        {
            var d = new ContentDialog
            {
                Title = F("updates.available", latest),
                Content = new TextBlock { Text = F("updates.available.help", CurrentVersion), TextWrapping = TextWrapping.Wrap },
                PrimaryButtonText = L("updates.install"),
                CloseButtonText = L("updates.later"),
                DefaultButton = ContentDialogButton.Primary,
                XamlRoot = root.XamlRoot,
            };
            if (await Show(d) == ContentDialogResult.Primary) InstallUpdate(latest);
        }
        else if (!quiet)
        {
            await Tell(L("updates.current"), F("updates.current.help", CurrentVersion));
        }
    }

    async Task Tell(string title, string text)
    {
        var d = new ContentDialog
        {
            Title = title,
            Content = new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap },
            CloseButtonText = "OK",
            XamlRoot = root.XamlRoot,
        };
        await Show(d);
    }

    /// One dialog at a time (WinUI refuses a second): when another is open,
    /// this one is not shown (a quiet check tries again later).
    static async Task<ContentDialogResult> Show(ContentDialog d)
    {
        try { return await d.ShowAsync(); }
        catch (System.Runtime.InteropServices.COMException) { return ContentDialogResult.None; }
    }

    /// The helper downloads and checks the new version (a banner says so);
    /// once it says "ready", Laserdot+ closes and the helper takes it from there.
    void InstallUpdate(string version)
    {
        if (installingUpdate) return;
        installingUpdate = true;
        ShowBanner(F("updates.downloading", version), "", InfoBarSeverity.Informational, fade: false);
        var app = AppContext.BaseDirectory.TrimEnd('\\');
        var pid = Environment.ProcessId;
        _ = Task.Run(() =>
        {
            try
            {
                // A copy of the helper outside this folder: the installer
                // replaces this folder while the helper waits for it.
                Directory.CreateDirectory(UpdateTemp);
                var copy = Path.Combine(UpdateTemp, $"laserdotplus-update-check-{Guid.NewGuid():N}.exe");
                File.Copy(HelperPath, copy);
                var psi = new ProcessStartInfo(copy)
                {
                    UseShellExecute = false, CreateNoWindow = true,
                    RedirectStandardOutput = true, RedirectStandardError = true,
                };
                foreach (var a in new[] { "--install", version, "--app", app, "--pid", pid.ToString() }) psi.ArgumentList.Add(a);
                using var p = Process.Start(psi)!;
                var err = p.StandardError.ReadToEndAsync();
                string? line;
                while ((line = p.StandardOutput.ReadLine()) != null)
                    if (line.Trim() == "ready") return (true, "");
                p.WaitForExit();
                return (false, err.Result.Trim());
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or System.ComponentModel.Win32Exception)
            {
                return (false, e.Message);
            }
        }).ContinueWith(t => DispatcherQueue.TryEnqueue(async () =>
        {
            installingUpdate = false;
            banner.IsOpen = false;
            var (ready, problem) = t.Result;
            if (ready)
            {
                cleanUp?.Close();
                Close(); // the engine stops with it; the helper installs and reopens
            }
            else
            {
                await Tell(L("updates.installFailed"), problem);
            }
        }));
    }

    /// The helper's answer ("0.1.51"), or null.
    static string? LatestVersion()
    {
        try
        {
            using var p = Process.Start(new ProcessStartInfo(HelperPath)
            {
                UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true,
            })!;
            var outText = p.StandardOutput.ReadToEndAsync();
            _ = p.StandardError.ReadToEndAsync();
            if (!p.WaitForExit(60_000)) { try { p.Kill(); } catch (InvalidOperationException) { } return null; }
            var lines = outText.Result.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
            if (p.ExitCode != 0 || lines.Length == 0) return null;
            // A newer version without a Windows installer yet: this copy is
            // the latest one there is for Windows.
            return lines.Contains("no-installer") ? CurrentVersion : lines[0];
        }
        catch (Exception e) when (e is IOException or System.ComponentModel.Win32Exception) { return null; }
    }

    /// "0.1.10" is newer than "0.1.9".
    internal static bool Newer(string a, string b)
    {
        var x = a.Split('.').Select(s => int.TryParse(s, out var n) ? n : 0).ToArray();
        var y = b.Split('.').Select(s => int.TryParse(s, out var n) ? n : 0).ToArray();
        for (var i = 0; i < Math.Max(x.Length, y.Length); i++)
        {
            var l = i < x.Length ? x[i] : 0;
            var r = i < y.Length ? y[i] : 0;
            if (l != r) return l > r;
        }
        return false;
    }

    /// The self-test: the menu offers updates (the helper is bundled).
    internal bool OffersUpdates => File.Exists(HelperPath);
}
