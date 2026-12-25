namespace LaserdotPlus;

/// The words the engine's keys stand for (details.key.*, details.section.*,
/// refine.*), the Mac app's English, in Strings.generated.cs.
static partial class Strings
{
    public static string? Get(string key) => table.TryGetValue(key, out var v) ? v : null;
}
