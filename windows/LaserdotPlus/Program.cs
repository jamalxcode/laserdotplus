using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;

namespace LaserdotPlus;

public static class Program
{
    [STAThread]
    public static void Main()
    {
        AppDomain.CurrentDomain.UnhandledException += (_, e) => SelfTestCrash(e.ExceptionObject as Exception);
        try
        {
            WinRT.ComWrappersSupport.InitializeComWrappers();
            Application.Start(p =>
            {
                var context = new DispatcherQueueSynchronizationContext(DispatcherQueue.GetForCurrentThread());
                SynchronizationContext.SetSynchronizationContext(context);
                var app = new App();
                app.UnhandledException += (_, e) => SelfTestCrash(e.Exception);
            });
        }
        catch (Exception e)
        {
            SelfTestCrash(e);
            throw;
        }
    }

    /// In a self-test only: why the app stopped, next to its report (paths
    /// hidden). A normal run writes nothing.
    static void SelfTestCrash(Exception? e)
    {
        var dir = Environment.GetEnvironmentVariable("LASERDOT_SELFTEST");
        if (string.IsNullOrEmpty(dir) || e == null) return;
        try
        {
            Directory.CreateDirectory(dir);
            File.AppendAllText(Path.Combine(dir, "crash.txt"), LaserdotKit.Redact.Paths(e.ToString()) + "\n");
        }
        catch (IOException) { }
    }
}
