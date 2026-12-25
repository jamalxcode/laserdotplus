using System.Net.Sockets;
using System.Text;
using System.Text.Json;

namespace LaserdotKit;

/// Why a call to laserdotd failed.
public sealed class EngineException : Exception
{
    public RemoteError? Remote { get; }
    public EngineException(string message, RemoteError? remote = null) : base(message) => Remote = remote;
}

/// One connection to laserdotd over its Unix socket: a JSON request per
/// line, a JSON response per line. Local only — the socket is a file; there
/// is no TCP anywhere in the app. Not thread-safe: one connection per
/// caller, or serialize calls.
public sealed class EngineClient : IDisposable
{
    static readonly JsonSerializerOptions Json = new() { DefaultIgnoreCondition = System.Text.Json.Serialization.JsonIgnoreCondition.WhenWritingNull };
    readonly Socket socket;
    readonly NetworkStream stream;
    readonly StreamReader reader;

    public EngineClient(string socketPath, TimeSpan? timeout = null)
    {
        socket = new Socket(AddressFamily.Unix, SocketType.Stream, ProtocolType.Unspecified);
        try
        {
            socket.Connect(new UnixDomainSocketEndPoint(socketPath));
        }
        catch (SocketException e)
        {
            socket.Dispose();
            throw new EngineException($"cannot reach laserdotd: {e.Message}");
        }
        var ms = (int)(timeout ?? TimeSpan.FromMinutes(10)).TotalMilliseconds;
        socket.ReceiveTimeout = ms;
        socket.SendTimeout = ms;
        stream = new NetworkStream(socket, ownsSocket: true);
        reader = new StreamReader(stream, new UTF8Encoding(false), false, 1 << 16);
    }

    /// Connects only if an engine answers ping on the socket.
    public static EngineClient? ConnectLive(string socketPath)
    {
        try
        {
            var c = new EngineClient(socketPath, TimeSpan.FromSeconds(5));
            if (c.Call<string>(new Request { Op = "ping" }) == "pong") return c;
            c.Dispose();
        }
        catch (Exception) { }
        return null;
    }

    public T Call<T>(Request req)
    {
        var line = JsonSerializer.Serialize(req, Json) + "\n";
        var bytes = Encoding.UTF8.GetBytes(line);
        try
        {
            stream.Write(bytes, 0, bytes.Length);
            stream.Flush();
            var answer = reader.ReadLine() ?? throw new EngineException("laserdotd closed the connection");
            var resp = JsonSerializer.Deserialize<Response>(answer) ?? throw new EngineException("laserdotd protocol error");
            if (!resp.Ok) throw new EngineException(resp.Error?.Message ?? "laserdotd refused the request", resp.Error);
            return resp.Result.Deserialize<T>(Json)!;
        }
        catch (IOException e)
        {
            throw new EngineException($"cannot reach laserdotd: {e.Message}");
        }
        catch (JsonException e)
        {
            throw new EngineException($"laserdotd protocol error: {e.Message}");
        }
    }

    public void Dispose()
    {
        reader.Dispose();
        stream.Dispose();
    }
}
