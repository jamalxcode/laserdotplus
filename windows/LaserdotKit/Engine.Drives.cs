namespace LaserdotKit;

// Drives (the Mac app's Engine+Library.swift).
public sealed partial class Engine
{
    /// Attaches an encrypted drive index with its passphrase (a wrong one
    /// throws; EngineException.IsLocked when it is still locked).
    public Drive DriveUnlock(string mount, string passphrase) =>
        Call<Drive>(new Request { Op = "drive_attach", Mount = mount, Passphrase = passphrase });

    /// Searches an indexed drive again (after "Stop Searching"). On a
    /// connection of its own: opening a big index takes a while.
    public Drive DriveAttach(string mount) => Long<Drive>(new Request { Op = "drive_attach", Mount = mount });

    /// Deletes a drive's index; whether there was one.
    public bool DriveDelete(string mount) => Call<bool>(new Request { Op = "drive_delete", Mount = mount });

    /// Lets the drive go and ejects it.
    public void DriveEject(string mount) => Call<string>(new Request { Op = "drive_eject", Mount = mount });
}
