using System.Text.Json;
using LaserdotKit;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Graphics.Imaging;

namespace LaserdotPlus;

/// The self-test (LASERDOT_SELFTEST=<out dir>, LASERDOT_SELFTEST_FOLDER=<files>):
/// drives the real window — indexes the folder, types a search, picks a kind,
/// chooses a file — takes screenshots and writes report.json, then quits.
/// CI judges the report and prints the screenshots in its log.
sealed class SelfTest
{
    readonly MainWindow w;
    readonly string outDir;
    readonly Dictionary<string, object?> report = new();

    public SelfTest(MainWindow window, string outDir)
    {
        w = window;
        this.outDir = outDir;
        Directory.CreateDirectory(outDir);
    }

    Task Searched()
    {
        var done = new TaskCompletionSource();
        void Once() { w.SearchDone -= Once; done.TrySetResult(); }
        w.SearchDone += Once;
        w.Search();
        return Task.WhenAny(done.Task, Task.Delay(10_000));
    }

    public async Task Run()
    {
        try
        {
            var folder = Environment.GetEnvironmentVariable("LASERDOT_SELFTEST_FOLDER") ?? throw new InvalidOperationException("LASERDOT_SELFTEST_FOLDER is not set");
            var engine = w.EngineForTest;
            var st = await Task.Run(engine.Status);
            report["network_denied"] = st.NetworkDenied;
            report["protocol"] = st.Protocol;
            await Task.Run(() => engine.Index(folder));
            await Searched();
            await Task.Delay(800);
            report["all_count"] = w.Hits.Count;
            report["all_names"] = w.Hits.Select(h => h.Name).ToList();
            await Shot("all");

            w.LibraryForTest.Text = "invoice";
            await Searched();
            report["search_invoice"] = w.Hits.Select(h => h.Name).ToList();

            w.LibraryForTest.Text = "";
            w.LibraryForTest.ToggleKind("kind:image");
            await Searched();
            await Task.Delay(500);
            report["images"] = w.Hits.Select(h => h.Name).ToList();
            w.SelectFirst();
            await Task.Delay(1500);
            await Shot("images");
            report["drives"] = (await Task.Run(engine.Drives)).Count;
            report["ok"] = true;
        }
        catch (Exception e)
        {
            report["ok"] = false;
            report["error"] = e.GetType().Name + ": " + e.Message;
        }
        File.WriteAllText(Path.Combine(outDir, "report.json"), JsonSerializer.Serialize(report, new JsonSerializerOptions { WriteIndented = true }));
        w.Close();
    }

    async Task Shot(string name)
    {
        try
        {
            var r = new RenderTargetBitmap();
            await r.RenderAsync(w.RootElement);
            var pixels = await r.GetPixelsAsync();
            using var file = File.Create(Path.Combine(outDir, name + ".png"));
            using var stream = file.AsRandomAccessStream();
            var enc = await BitmapEncoder.CreateAsync(BitmapEncoder.PngEncoderId, stream);
            enc.SetPixelData(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied, (uint)r.PixelWidth, (uint)r.PixelHeight, 96, 96,
                System.Runtime.InteropServices.WindowsRuntime.WindowsRuntimeBufferExtensions.ToArray(pixels));
            await enc.FlushAsync();
            report["shot_" + name] = true;
        }
        catch (Exception e)
        {
            report["shot_" + name] = e.Message;
        }
    }
}
