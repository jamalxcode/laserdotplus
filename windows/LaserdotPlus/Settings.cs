using System.Text.Json;

namespace LaserdotPlus;

/// The app's own settings: the view, the sort, the tile size and how often to
/// look for updates — nothing else (no file names, no searches, no places). %LOCALAPPDATA%\laserdotplus\
/// settings.json; the self-test keeps its own beside its index.
sealed class Settings
{
    public string View { get; set; } = "list";        // list · grid
    public string Sort { get; set; } = "modified";
    public bool Reverse { get; set; } = true;
    public double Tile { get; set; } = 160;
    public string UpdateRhythm { get; set; } = "daily"; // hourly · daily · weekly · off
    public double UpdateLast { get; set; }               // when updates were last looked for (Unix seconds)

    static string PathFor(string dbPath) => Path.Combine(Path.GetDirectoryName(dbPath)!, "settings.json");

    public static Settings Load(string dbPath)
    {
        try
        {
            var s = JsonSerializer.Deserialize<Settings>(File.ReadAllText(PathFor(dbPath))) ?? new Settings();
            if (s.View != "list" && s.View != "grid") s.View = "list";
            s.Tile = Math.Clamp(s.Tile, 90, 320);
            return s;
        }
        catch (Exception) { return new Settings(); }
    }

    public void Save(string dbPath)
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(dbPath)!);
            File.WriteAllText(PathFor(dbPath), JsonSerializer.Serialize(this));
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }
}
