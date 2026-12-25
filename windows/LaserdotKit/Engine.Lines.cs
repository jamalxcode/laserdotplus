namespace LaserdotKit;

/// The engine's connections, as the Mac app keeps them: the shared one
/// (Call), and lines of their own for searches, the drive list, a file's
/// details and the quick choices, so none of them waits behind a slow
/// request on another. Long jobs open a connection each, with no time limit.
public sealed partial class Engine
{
    /// One lazily opened connection with its own lock and time limit. If it
    /// cannot be used, the shared connection answers instead.
    sealed class Line : IDisposable
    {
        readonly object gate = new();
        readonly TimeSpan timeout;
        EngineClient? client;
        public Line(TimeSpan timeout) => this.timeout = timeout;

        public T Call<T>(Engine e, Request r)
        {
            lock (gate)
            {
                if (client == null)
                {
                    client = EngineClient.ConnectLive(e.SocketPath);
                    client?.SetTimeout(timeout);
                }
                if (client != null)
                {
                    try { return client.Call<T>(r); }
                    catch (EngineException x) when (x.Remote != null) { e.Remember(r.Op, x); throw; }
                    catch (EngineException)
                    {
                        client.Dispose(); // broken or too slow: the shared line below
                        client = null;
                    }
                }
            }
            return e.Call<T>(r);
        }

        public void Dispose()
        {
            lock (gate) { client?.Dispose(); client = null; }
        }
    }

    readonly Line searchLine = new(TimeSpan.FromSeconds(30));
    readonly Line drivesLine = new(TimeSpan.FromSeconds(60));
    readonly Line detailsLine = new(TimeSpan.FromSeconds(30));
    readonly Line guideLine = new(TimeSpan.FromSeconds(5));
    readonly HashSet<string> unsupported = new();

    /// Whether the engine has not (yet) refused op as unsupported.
    public bool Supports(string op)
    {
        lock (unsupported) return !unsupported.Contains(op);
    }

    void Remember(string op, EngineException e)
    {
        if (e.IsUnsupported) lock (unsupported) unsupported.Add(op);
    }

    /// One call on a connection of its own with no time limit (a long job:
    /// searches go on meanwhile). It is never sent twice. If no connection
    /// can be opened, the shared one is used.
    T Long<T>(Request r)
    {
        EngineClient? own = null;
        try { own = new EngineClient(SocketPath, TimeSpan.Zero); }
        catch (EngineException) { }
        if (own == null) return Call<T>(r);
        using (own)
        {
            try { return own.Call<T>(r); }
            catch (EngineException x) when (x.Remote != null) { Remember(r.Op, x); throw; }
        }
    }

    /// A quick answer on the choices' line: default when the engine is not
    /// running, lacks the request or refuses it (the Mac app's guide()).
    T? Guide<T>(Request r)
    {
        if (!Supports(r.Op)) return default;
        try { return guideLine.Call<T>(this, r); }
        catch (EngineException) { return default; }
    }

    /// default instead of an error (for answers the window can do without).
    T? Quiet<T>(Func<T> f)
    {
        try { return f(); }
        catch (EngineException) { return default; }
    }

    void CloseLines()
    {
        searchLine.Dispose();
        drivesLine.Dispose();
        detailsLine.Dispose();
        guideLine.Dispose();
    }
}
