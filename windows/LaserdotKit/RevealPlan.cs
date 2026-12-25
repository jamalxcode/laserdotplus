namespace LaserdotKit;

/// How to show a file in the file manager (the Mac app's RevealPlan). Finder
/// stops outside packages (an .app or .photoslibrary folder), so a file
/// inside one is shown in a window on its own folder instead. File Explorer
/// has no packages and goes into any folder, so on Windows the plan is
/// Select unless a package test is given (a Mac drive's bundles, say).
public abstract record RevealPlan
{
    /// Select it in its folder (the usual way: explorer /select,).
    public sealed record Select : RevealPlan;
    /// Open a window on Folder (inside Package) with the file selected.
    public sealed record InsidePackage(string Folder, string Package) : RevealPlan;

    public static RevealPlan For(string path, Func<string, bool>? isPackage = null)
    {
        var package = OutermostPackage(path, isPackage);
        if (package == null) return new Select();
        return new InsidePackage(System.IO.Path.GetDirectoryName(path) ?? "", package);
    }

    /// The outermost package folder path is inside (not path itself); null
    /// when none (always, without a package test).
    public static string? OutermostPackage(string path, Func<string, bool>? isPackage = null)
    {
        if (isPackage == null) return null;
        string? found = null;
        var dir = System.IO.Path.GetDirectoryName(System.IO.Path.GetFullPath(path));
        while (!string.IsNullOrEmpty(dir))
        {
            if (isPackage(dir)) found = dir;
            dir = System.IO.Path.GetDirectoryName(dir);
        }
        return found;
    }
}
