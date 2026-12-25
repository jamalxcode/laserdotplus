using System.Net.Sockets;
using System.Text;
using System.Text.Json;

namespace LaserdotKit;

/// Why a call to laserdotd failed.
public sealed class EngineException : Exception
{
    public RemoteError? Remote { get; }
    public EngineException(string message, RemoteError? remote = null) : base(message) => Remote = remote;

    /// The engine has no such request (code unsupported): hide or disable the feature.
    public bool IsUnsupported => Remote?.Code == "unsupported";
    /// The drive's index is encrypted: ask for its passphrase.
    public bool IsLocked => Remote?.Code == "drive_locked";
    /// The query is invalid: Span (Unicode scalars) is the place to underline.
    public bool IsQueryError => Remote?.Span != null;
    /// The engine answered (as opposed to: it could not be reached).
    public bool IsRemote => Remote != null;
}

/// A list the engine sent as null (Go's empty slice) reads as empty, as the
/// Mac app decodes it.
sealed class NullAsEmptyList : System.Text.Json.Serialization.JsonConverterFactory
{
    public override bool CanConvert(Type t) => t.IsGenericType && t.GetGenericTypeDefinition() == typeof(List<>);

    public override System.Text.Json.Serialization.JsonConverter CreateConverter(Type t, JsonSerializerOptions o) =>
        (System.Text.Json.Serialization.JsonConverter)Activator.CreateInstance(typeof(Conv<>).MakeGenericType(t.GetGenericArguments()[0]))!;

    sealed class Conv<T> : System.Text.Json.Serialization.JsonConverter<List<T>>
    {
        public override bool HandleNull => true;

        public override List<T> Read(ref Utf8JsonReader r, Type t, JsonSerializerOptions o)
        {
            var list = new List<T>();
            if (r.TokenType == JsonTokenType.Null) return list;
            if (r.TokenType != JsonTokenType.StartArray) throw new JsonException("expected a list");
            while (r.Read() && r.TokenType != JsonTokenType.EndArray)
                list.Add(JsonSerializer.Deserialize<T>(ref r, o)!);
            return list;
        }

        public override void Write(Utf8JsonWriter w, List<T> value, JsonSerializerOptions o)
        {
            if (value == null) { w.WriteNullValue(); return; }
            w.WriteStartArray();
            foreach (var v in value) JsonSerializer.Serialize(w, v, o);
            w.WriteEndArray();
        }
    }
}

/// One connection to laserdotd over its Unix socket: a JSON request per
/// line, a JSON response per line. Local only — the socket is a file; there
/// is no TCP anywhere in the app. Not thread-safe: one connection per
/// caller, or serialize calls.
public sealed class EngineClient : IDisposable
{
    internal static readonly JsonSerializerOptions Json = new()
    {
        DefaultIgnoreCondition = System.Text.Json.Serialization.JsonIgnoreCondition.WhenWritingNull,
        Converters = { new NullAsEmptyList() },
    };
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

    /// How long a call may wait for its answer (zero: no limit).
    public void SetTimeout(TimeSpan t)
    {
        var ms = (int)Math.Min(int.MaxValue, t.TotalMilliseconds);
        socket.ReceiveTimeout = ms;
        socket.SendTimeout = ms;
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
            if (resp.Result.ValueKind == JsonValueKind.Undefined) return default!;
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
