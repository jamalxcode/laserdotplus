using System.Diagnostics;
using System.Runtime.InteropServices;

namespace LaserdotPlus;

/// What Windows does with a file: open it in its app, show it in File
/// Explorer, move it to the Recycle Bin (never deleted: it can be put back).
static class Shell
{
    public static void Open(string path) =>
        Process.Start(new ProcessStartInfo(path) { UseShellExecute = true });

    public static void ShowInExplorer(string path) =>
        Process.Start(new ProcessStartInfo("explorer.exe") { UseShellExecute = false, ArgumentList = { "/select," + path } });

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct SHFILEOPSTRUCT
    {
        public IntPtr hwnd;
        public uint wFunc;
        public string pFrom;
        public string? pTo;
        public ushort fFlags;
        public int fAnyOperationsAborted;
        public IntPtr hNameMappings;
        public string? lpszProgressTitle;
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    static extern int SHFileOperation(ref SHFILEOPSTRUCT op);

    /// Moves files to the Recycle Bin, without a dialog. False if any stayed.
    public static bool Recycle(IEnumerable<string> paths)
    {
        const uint foDelete = 3;
        const ushort fofSilent = 0x4, fofNoConfirmation = 0x10, fofAllowUndo = 0x40, fofNoErrorUI = 0x400;
        var op = new SHFILEOPSTRUCT
        {
            wFunc = foDelete,
            pFrom = string.Join("\0", paths) + "\0\0",
            fFlags = fofSilent | fofNoConfirmation | fofAllowUndo | fofNoErrorUI,
        };
        return SHFileOperation(ref op) == 0 && op.fAnyOperationsAborted == 0;
    }
}
