// KeePassRPC (C# server) side of the KPRPC interop vectors.
//
// Compiled against KeePassRPC.dll built from the keepassrpc checkout (run.sh). It uses the real classes:
// KeePassRPC.BigInteger; the internal SRP and KeyChallengeResponse classes and Utils (through reflection);
// SrpPairing and PairingThrottle (built by their own public constructors, with injected clocks);
// KeePassRPCClientConnection.ReceiveMessage / OnPairingTimeout / Encrypt / Decrypt (the real entry points, with a
// fake websocket that records Send and Close); the Jayrock serialiser; and the Models.DataExchange wire classes.
//
// Randomness: the server's random draws (GetRandomBytes in SRP.CalculatePasswordHash and SRP.Setup,
// SRPIdentifyToServer, KeyChallengeResponse1, RijndaelManaged.GenerateIV) cannot be injected into the real
// methods. For those, the harness repeats the same few lines with the fixed bytes from inputs.json and says
// so in the output ("mirror"). Everything else is the real code path.
//
// Modes:
//   server1 <inputs.json> <out server1.json>
//   verify  <inputs.json> <server1.json> <client.json> <out csharp.json>     (exit 1 on any mismatch)
using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Security.Cryptography;
using System.Text;
using Fleck2.Interfaces;
using Jayrock.Json.Conversion;
using KeePassRPC;
using KeePassRPC.Models.DataExchange;

internal static class KprpcVectorHarness
{
    const BindingFlags ANY = BindingFlags.Instance | BindingFlags.Static | BindingFlags.Public | BindingFlags.NonPublic;
    const string NHEX = "d4c7f8a2b32c11b8fba9581ec4ba4f1b04215642ef7355e37c0fc0443ef756ea2c6b8eeb755a1c723027663caa265ef785b8ff6a9b35227a52d86633dbdfca43";
    const string KHEX = "b7867f1299da8cc24ab93e08986ebc4d6a478ad0";

    static int failures = 0;
    static readonly List<string> failureList = new List<string>();

    static readonly BigInteger N = new BigInteger(NHEX, 16);
    static readonly BigInteger G = new BigInteger(2);
    static readonly BigInteger KCONST = new BigInteger(KHEX, 16);

    // ------------------------------------------------------------------ small reflection / JSON helpers
    static Type TypeNamed(string name)
    {
        return typeof(KeePassRPCClientConnection).Assembly.GetType("KeePassRPC." + name, true);
    }

    static void Check(string what, bool ok)
    {
        if (!ok)
        {
            failures++;
            failureList.Add(what);
            Console.Error.WriteLine("CHECK FAILED: " + what);
        }
    }

    static object Fget(object o, string name)
    {
        Type t = o as Type ?? o.GetType();
        FieldInfo f = t.GetField(name, ANY);
        if (f == null) throw new Exception("no field " + name + " on " + t.Name);
        return f.GetValue(o is Type ? null : o);
    }

    static void Fset(object o, string name, object v)
    {
        FieldInfo f = o.GetType().GetField(name, ANY);
        if (f == null) throw new Exception("no field " + name + " on " + o.GetType().Name);
        f.SetValue(o, v);
    }

    static object Pget(object o, string name)
    {
        Type t = o as Type ?? o.GetType();
        PropertyInfo p = t.GetProperty(name, ANY);
        if (p == null) throw new Exception("no property " + name + " on " + t.Name);
        return p.GetValue(o is Type ? null : o, null);
    }

    static object Call(object o, string name, params object[] args)
    {
        // Chosen by name and parameter count: KeyChallengeResponse2 has an overload that also takes the time.
        MethodInfo m = null;
        foreach (MethodInfo candidate in o.GetType().GetMethods(ANY))
        {
            if (candidate.Name != name || candidate.GetParameters().Length != args.Length) continue;
            if (m != null) throw new Exception("more than one method " + name + " with " + args.Length + " parameters on " + o.GetType().Name);
            m = candidate;
        }
        if (m == null) throw new Exception("no method " + name + " on " + o.GetType().Name);
        return m.Invoke(o, args);
    }

    // Utils.Hash(string): SHA-256 of the UTF-8 bytes (Utils is an internal static class).
    static byte[] UtilsHash(string s)
    {
        MethodInfo m = TypeNamed("Utils").GetMethod("Hash", ANY, null, new[] { typeof(string) }, null);
        return (byte[])m.Invoke(null, new object[] { s });
    }

    static string Hex(byte[] b)
    {
        StringBuilder sb = new StringBuilder();
        foreach (byte x in b) sb.Append(x.ToString("x2"));
        return sb.ToString();
    }

    static byte[] FromHex(string h)
    {
        byte[] b = new byte[h.Length / 2];
        for (int i = 0; i < b.Length; i++) b[i] = Convert.ToByte(h.Substring(i * 2, 2), 16);
        return b;
    }

    static string TypeablePassword(byte[] pw4)
    {
        // Utils.GetTypeablePassword(byte[]): base32 of BitConverter.ToUInt32
        return (string)TypeNamed("Utils").GetMethod("GetTypeablePassword", ANY).Invoke(null, new object[] { pw4 });
    }

    static IDictionary Obj(object o) { return (IDictionary)o; }
    static IDictionary Parse(string json) { return Obj(JsonConvert.Import(json)); }

    static int ProtocolVersion()
    {
        // KeePassRPCClientConnection.ProtocolVersion (static, private)
        return (int)Pget(typeof(KeePassRPCClientConnection), "ProtocolVersion");
    }

    static Version PluginVersion()
    {
        return (Version)Fget(TypeNamed("KeePassRPCExt"), "PluginVersion");
    }

    static string[] FeaturesOffered()
    {
        return (string[])Fget(typeof(KeePassRPCClientConnection), "featuresOffered");
    }

    static string Serialise(KPRPCMessage m) { return JsonConvert.ExportToString(m); }

    static int ErrorCodeInt(string wire)
    {
        IDictionary err = Obj(Parse(wire)["error"]);
        if (err == null) return -1;
        object code = err["code"];
        if (code is string) return (int)Enum.Parse(typeof(ErrorCode), (string)code);
        return Convert.ToInt32(code);
    }

    // ------------------------------------------------------------------ fake websocket, connection setup
    internal class FakeWs : IWebSocketConnection
    {
        public readonly List<string> Sent = new List<string>();
        public int CloseCount;
        public bool Closed { get { return CloseCount > 0; } }
        public void Send(string message) { Sent.Add(message); }
        public void Send(byte[] message) { throw new NotSupportedException(); }
        // The real connection calls Close() (AbandonPairing) after the reply of a failed or refused pairing step.
        public void Close() { CloseCount++; }
        public IWebSocketConnectionInfo ConnectionInfo { get { return null; } }
        public Fleck2.Fleck2Extensions.Action OnOpen { get; set; }
        public Fleck2.Fleck2Extensions.Action OnClose { get; set; }
        public Action<string> OnMessage { get; set; }
        public Action<byte[]> OnBinary { get; set; }
        public Action<Exception> OnError { get; set; }
    }

    // A connection without running the constructor (which needs the KeePassRPCExt host and config).
    // Only the fields used by the paths we execute are set. KPRPC stays null, so AbandonPairing skips the dialog
    // close and only stops the (absent) pairing timer and closes the socket. _srpPairing and _pairingThrottle are
    // null until a caller sets them (WithPairing, WithThrottle).
    // features: the client's features as the real ReceiveMessage stores them from the identify message
    // (kprpcm.features is kept when _clientFeatures is null). They are only checked when the version differs.
    static KeePassRPCClientConnection NewConnection(FakeWs ws, int clientMinimum, string[] features)
    {
        KeePassRPCClientConnection c = (KeePassRPCClientConnection)RuntimeHelpers.GetUninitializedObject(typeof(KeePassRPCClientConnection));
        Fset(c, "_webSocketConnection", ws);
        Fset(c, "_authorised", false);
        Fset(c, "securityLevel", 2);
        Fset(c, "securityLevelClientMinimum", clientMinimum);
        Fset(c, "_clientFeatures", features);
        return c;
    }

    // What the constructor does with `_srpPairing = new SrpPairing()`, but with the SRP object the server would hold
    // after a successful identify: SrpPairing's own constructor builds it; its private fields are then set to the
    // prepared SRP, a live handshake and the start time (SrpPairing.Identify cannot be used because it draws
    // randomness internally).
    static object NewLivePairing(object srp, TimeSpan timeout, Func<DateTime> clock, DateTime started)
    {
        object pairing = Activator.CreateInstance(TypeNamed("SrpPairing"), new object[] { timeout, clock });
        Fset(pairing, "_srp", srp);
        Fset(pairing, "_handshakeLive", true);
        Fset(pairing, "_handshakeStarted", started);
        return pairing;
    }

    static TimeSpan DefaultPairingTimeout()
    {
        return (TimeSpan)Fget(TypeNamed("SrpPairing"), "DefaultPairingTimeout");
    }

    static string[] FeaturesOf(string identifyWire)
    {
        IList list = (IList)Parse(identifyWire)["features"];
        string[] r = new string[list.Count];
        for (int i = 0; i < r.Length; i++) r[i] = (string)list[i];
        return r;
    }

    static KeyContainerClass KeyObj(string keyHex, string username, DateTime expires)
    {
        return new KeyContainerClass(keyHex, expires, username, "Kee");
    }

    // KeyChallengeResponse is internal; its constructor is public: (protocolVersion, features)
    static object NewKcr(string sc)
    {
        object kcr = Activator.CreateInstance(TypeNamed("KeyChallengeResponse"), new object[] { ProtocolVersion(), FeaturesOffered() });
        Fset(kcr, "sc", sc);
        return kcr;
    }

    // SRP is internal with a default constructor. Fields are set to the values the server would have drawn.
    static object NewSrpFromServer(IDictionary sv, string I)
    {
        object srp = Activator.CreateInstance(TypeNamed("SRP"), true);
        string password = (string)sv["password"];
        string sDec = (string)sv["sDecimal"];
        BigInteger x = new BigInteger(UtilsHash(sDec + password));
        BigInteger v = G.modPow(x, N);
        BigInteger b = new BigInteger((string)sv["b"], 16);
        BigInteger B = KCONST * v + G.modPow(b, N);
        Fset(srp, "_I", I);
        Fset(srp, "_s", sDec);
        Fset(srp, "_x", x);
        Fset(srp, "_v", v);
        Fset(srp, "_b", b);
        Fset(srp, "_B", B);
        Fset(srp, "_Bstr", B.ToString(16));
        return srp;
    }

    // A server SRP object that has done the real Handshake for this client, with no proof checked yet.
    static object NewHandshakenSrp(IDictionary sv, string I, string Astr)
    {
        object srp = NewSrpFromServer(sv, I);
        object err = Call(srp, "Handshake", I, Astr);
        Check("handshake for a fresh SRP object returns SUCCESS", Convert.ToInt32(Fget(err, "code")) == 0);
        return srp;
    }

    // ------------------------------------------------------------------ mode server1
    static int ModeServer1(string inputsPath, string outPath)
    {
        IDictionary inputs = Parse(File.ReadAllText(inputsPath));
        IDictionary srpIn = Obj(inputs["srp"]);
        IDictionary kcrIn = Obj(inputs["kcr"]);
        int pv = ProtocolVersion();

        Dictionary<string, object> outSrp = new Dictionary<string, object>();
        foreach (DictionaryEntry e in srpIn)
        {
            string id = (string)e.Key;
            IDictionary i = Obj(e.Value);
            byte[] pw4 = FromHex((string)i["pw4"]);
            byte[] s32 = FromHex((string)i["s32"]);
            byte[] b32 = FromHex((string)i["b32"]);

            // mirror of SRP.CalculatePasswordHash: s = BigInteger(32 random bytes).ToString(); x = H(s + pw); v = g^x
            string password = TypeablePassword(pw4);
            string sDec = new BigInteger(s32).ToString();
            BigInteger x = new BigInteger(UtilsHash(sDec + password));
            BigInteger v = G.modPow(x, N);

            // mirror of SRP.Setup: b = BigInteger(32 random bytes); B = k*v + g^b (not reduced mod N)
            BigInteger b = new BigInteger(b32);
            BigInteger B = KCONST * v + G.modPow(b, N);
            string Bstr = B.ToString(16);   // exactly the string the server sends and hashes

            // mirror of SRPIdentifyToServer's success branch (the real method draws its randomness internally)
            KPRPCMessage m = new KPRPCMessage();
            m.protocol = "setup";
            m.srp = new SRPParams();
            m.srp.stage = "identifyToClient";
            m.version = pv;
            m.features = FeaturesOffered();
            m.srp.s = sDec;
            m.srp.B = Bstr;
            m.srp.securityLevel = 2;

            Dictionary<string, object> o = new Dictionary<string, object>();
            o["password"] = password;
            o["pw4"] = Hex(pw4);
            o["sDecimal"] = sDec;
            o["x"] = x.ToString(16);
            o["v"] = v.ToString(16);
            o["b"] = b.ToString(16);
            o["B"] = Bstr;
            o["BModNIsZero"] = (B % N) == 0;
            Dictionary<string, object> wire = new Dictionary<string, object>();
            wire["identifyToClient"] = Serialise(m);
            o["wire"] = wire;
            outSrp[id] = o;
        }

        Dictionary<string, object> outKcr = new Dictionary<string, object>();
        foreach (DictionaryEntry e in kcrIn)
        {
            string id = (string)e.Key;
            IDictionary i = Obj(e.Value);
            // mirror of KeyChallengeResponse1: sc = BigInteger(32 random bytes).ToString().ToLower()
            string sc = new BigInteger(FromHex((string)i["sc32"])).ToString().ToLower();
            KPRPCMessage m = new KPRPCMessage();
            m.protocol = "setup";
            m.key = new KeyParams();
            m.key.sc = sc;
            m.key.securityLevel = 2;
            m.version = pv;
            m.features = FeaturesOffered();
            Dictionary<string, object> o = new Dictionary<string, object>();
            o["sc"] = sc;
            Dictionary<string, object> wire = new Dictionary<string, object>();
            wire["step1"] = Serialise(m);
            o["wire"] = wire;
            outKcr[id] = o;
        }

        Dictionary<string, object> root = new Dictionary<string, object>();
        root["generatedBy"] = Generated();
        root["srp"] = outSrp;
        root["kcr"] = outKcr;
        File.WriteAllText(outPath, JsonConvert.ExportToString(root) + "\n");
        Console.WriteLine("server1 written: " + outPath);
        return 0;
    }

    static Dictionary<string, object> Generated()
    {
        Dictionary<string, object> g = new Dictionary<string, object>();
        g["csharp"] = "KeePassRPC " + PluginVersion() + " (keepassrpc commit " + Environment.GetEnvironmentVariable("KEEPASSRPC_COMMIT") + ")";
        g["csharpRuntime"] = Type.GetType("Mono.Runtime") != null ? "mono " + Environment.Version : Environment.Version.ToString();
        return g;
    }

    // Mirror of KeePassRPCClientConnection.Encrypt with the IV given (the real method's IV comes from GenerateIV).
    static JSONRPCContainer EncryptWithIv(byte[] key, string plaintext, byte[] iv)
    {
        byte[] plaintextBytes = Encoding.UTF8.GetBytes(plaintext);
        using (SHA1 sha = new SHA1CryptoServiceProvider())
        using (RijndaelManaged rj = new RijndaelManaged())
        {
            rj.Key = key;
            rj.IV = iv;
            ICryptoTransform encryptor = rj.CreateEncryptor();
            byte[] encrypted = encryptor.TransformFinalBlock(plaintextBytes, 0, plaintextBytes.Length);
            byte[] hmacKey = sha.ComputeHash(key);
            byte[] src = new byte[hmacKey.Length + encrypted.Length + iv.Length];
            Array.Copy(hmacKey, src, hmacKey.Length);
            Array.Copy(encrypted, 0, src, hmacKey.Length, encrypted.Length);
            Array.Copy(iv, 0, src, hmacKey.Length + encrypted.Length, iv.Length);
            byte[] hmac = sha.ComputeHash(src);
            JSONRPCContainer cont = new JSONRPCContainer();
            cont.iv = Convert.ToBase64String(iv);
            cont.message = Convert.ToBase64String(encrypted);
            cont.hmac = Convert.ToBase64String(hmac);
            return cont;
        }
    }

    static string JsonrpcWire(JSONRPCContainer c)
    {
        // as KPRPCReceiveJSONRPC builds it
        KPRPCMessage m = new KPRPCMessage();
        m.protocol = "jsonrpc";
        m.version = ProtocolVersion();
        m.jsonrpc = c;
        return Serialise(m);
    }

    static Dictionary<string, object> ContainerObj(JSONRPCContainer c)
    {
        Dictionary<string, object> d = new Dictionary<string, object>();
        d["message"] = c.message;
        d["iv"] = c.iv;
        d["hmac"] = c.hmac;
        return d;
    }

    static Dictionary<string, object> VersionObj()
    {
        Version v = PluginVersion();
        Dictionary<string, object> d = new Dictionary<string, object>();
        d["csharp"] = ProtocolVersion();
        d["csharpPluginVersion"] = v.ToString();
        d["csharpBytesBuildMinorMajorZero"] = Hex(new byte[] { (byte)v.Build, (byte)v.Minor, (byte)v.Major, 0 });
        d["csharpDerivation"] = "BitConverter.ToInt32(new byte[]{Build, Minor, Major, 0}, 0) (little-endian)";
        return d;
    }

    // socketClosed: whether the connection closed its socket after the reply (the fake websocket counts Close calls);
    // null for an envelope that was not executed. scenario: how the connection was set up, for the cases that need it.
    static Dictionary<string, object> ErrorEntry(string id, string description, string source, string wire, bool? socketClosed, Dictionary<string, object> scenario)
    {
        Dictionary<string, object> d = new Dictionary<string, object>();
        d["id"] = id;
        d["description"] = description;
        d["source"] = source;
        d["wire"] = wire;
        if (wire != null)
        {
            IDictionary err = Obj(Parse(wire)["error"]);
            d["code"] = ErrorCodeInt(wire);
            d["codeName"] = Enum.GetName(typeof(ErrorCode), ErrorCodeInt(wire));
            d["messageParams"] = err == null ? null : err["messageParams"];
        }
        d["socketClosed"] = socketClosed;
        if (scenario != null) d["scenario"] = scenario;
        return d;
    }

    // The common case: the entry comes from one ReceiveMessage on a FakeWs.
    static Dictionary<string, object> ExecutedEntry(string id, string description, FakeWs ws)
    {
        return ErrorEntry(id, description, ExecutedSource, FirstSent(ws), ws.Closed, null);
    }

    const string ExecutedSource = "executed: KeePassRPCClientConnection.ReceiveMessage (real code, fake websocket)";

    static string FirstSent(FakeWs ws)
    {
        return ws.Sent.Count > 0 ? ws.Sent[0] : null;
    }

    static string IsoUtc(DateTime t)
    {
        return t.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", System.Globalization.CultureInfo.InvariantCulture);
    }

    // ------------------------------------------------------------------ mode verify
    static string UsernameOf(IDictionary clientSrpCase)
    {
        return (string)Obj(Parse((string)clientSrpCase["identifyToServer"])["srp"])["I"];
    }

    static int ModeVerify(string inputsPath, string serverPath, string clientPath, string outPath)
    {
        IDictionary server = Parse(File.ReadAllText(serverPath));
        IDictionary client = Parse(File.ReadAllText(clientPath));
        IDictionary inputs = Parse(File.ReadAllText(inputsPath));
        int pv = ProtocolVersion();
        IDictionary srpServer = Obj(server["srp"]);
        IDictionary srpClient = Obj(client["srp"]);
        IDictionary kcrServer = Obj(server["kcr"]);
        IDictionary kcrClient = Obj(client["kcr"]);
        IDictionary encClient = Obj(client["enc"]);
        IDictionary encInputs = Obj(inputs["enc"]);

        Dictionary<string, object> outSrp = new Dictionary<string, object>();
        Dictionary<string, string> keys = new Dictionary<string, string>();
        Dictionary<string, string> usernames = new Dictionary<string, string>();

        // ---- SRP pairing: real SRP Handshake / Authenticate / Key, real ReceiveMessage for a rejected proof
        foreach (DictionaryEntry e in srpClient)
        {
            string id = (string)e.Key;
            IDictionary ts = Obj(e.Value);
            IDictionary sv = Obj(srpServer[id]);
            string I = UsernameOf(ts);
            string Astr = (string)Obj(Parse((string)ts["identifyToServer"])["srp"])["A"];
            usernames[id] = I;

            object srp = NewSrpFromServer(sv, I);
            object err = Call(srp, "Handshake", I, Astr);
            int errCode = Convert.ToInt32(Fget(err, "code"));
            Check(id + ": C# handshake returns SUCCESS", errCode == 0);

            string Mts = (string)ts["M"];
            Call(srp, "Authenticate", Mts);
            bool authenticated = (bool)Pget(srp, "Authenticated");

            string Bwire = (string)sv["B"];
            BigInteger uCs = new BigInteger(UtilsHash(Astr + Bwire));
            string Ssrv = ((BigInteger)Fget(srp, "_S")).ToString(16);
            string Mcs = (string)Fget(srp, "_M");
            string M2cs = (string)Fget(srp, "M2");
            Dictionary<string, object> o = new Dictionary<string, object>();
            o["A"] = new BigInteger(Astr, 16).ToString(16);
            o["x"] = ((BigInteger)Fget(srp, "_x")).ToString(16);
            o["u"] = uCs.ToString(16);
            o["S"] = Ssrv;
            o["M"] = Mcs;
            o["M2"] = M2cs;
            o["authenticated"] = authenticated;

            bool expectOk = !id.Contains("wrong-password");
            Check(id + ": A equals TS A", new BigInteger(Astr, 16).ToString(16).ToUpper() == ((string)ts["Astr"]).ToUpper());
            if (expectOk)
            {
                Check(id + ": C# x equals TS x", ((BigInteger)Fget(srp, "_x")).ToString(16).ToLower() == ((string)ts["x"]).ToLower());
                Check(id + ": C# u equals TS u", uCs.ToString(16).ToLower() == ((string)ts["u"]).ToLower());
                Check(id + ": C# S equals TS S", Ssrv.ToUpper() == ((string)ts["S"]).ToUpper());
                Check(id + ": C# M equals TS M", Mcs.ToLower() == Mts.ToLower());
                Check(id + ": C# M2 equals TS M2", M2cs.ToLower() == ((string)ts["M2"]).ToLower());
            }
            else
            {
                // the TS side used the wrong password, so its x, S, M and M2 must differ from the server's
                Check(id + ": TS x differs from the server's x (wrong password typed)", ((BigInteger)Fget(srp, "_x")).ToString(16).ToLower() != ((string)ts["x"]).ToLower());
                Check(id + ": TS M differs from the server's M (wrong password typed)", Mcs.ToLower() != Mts.ToLower());
            }
            Check(id + ": authenticated as expected", authenticated == expectOk);

            if (authenticated)
            {
                string K = (string)Pget(srp, "Key");
                keys[id] = K;
                o["K"] = K;
                Check(id + ": C# K equals TS K", K == ((string)ts["K"]).ToLower());
                // proofToClient success wire: mirror of SRPProofToServer's success branch (the wire text only; the real branch also
                // stores the key through the config-backed KeyContainer setter, promotes the connection and records the success)
                KPRPCMessage pm = new KPRPCMessage();
                pm.protocol = "setup";
                pm.srp = new SRPParams();
                pm.srp.stage = "proofToClient";
                pm.version = pv;
                pm.srp.M2 = M2cs;
                pm.srp.securityLevel = 2;
                o["proofToClient"] = Serialise(pm);
            }
            else
            {
                // real SRPProofToServer error branch, reached through ReceiveMessage. The connection's SrpPairing holds a
                // fresh SRP object that has done the real Handshake, with a live handshake that has just started.
                FakeWs ws = new FakeWs();
                KeePassRPCClientConnection conn = NewConnection(ws, 2, FeaturesOf((string)ts["identifyToServer"]));
                Fset(conn, "_srpPairing", NewLivePairing(NewHandshakenSrp(sv, I, Astr), DefaultPairingTimeout(), null, DateTime.UtcNow));
                conn.ReceiveMessage((string)ts["proofToServer"], null);
                string wire = FirstSent(ws);
                o["proofWire"] = wire;
                o["proofErrorCode"] = wire == null ? -1 : ErrorCodeInt(wire);
                o["proofSocketClosed"] = ws.Closed;
                Check(id + ": C# rejects the wrong proof with AUTH_FAILED (8)", wire != null && ErrorCodeInt(wire) == 8);
                Check(id + ": C# closes the socket after the wrong proof reply", ws.Closed && ws.CloseCount == 1 && ws.Sent.Count == 1);
            }
            outSrp[id] = o;
        }

        // ---- key challenge-response: real KeyChallengeResponse2 / ReceiveMessage
        Dictionary<string, object> outKcr = new Dictionary<string, object>();
        foreach (DictionaryEntry e in kcrClient)
        {
            string id = (string)e.Key;
            IDictionary ts = Obj(e.Value);
            string srpCase = (string)ts["srp"];
            string K = keys[srpCase];
            string username = usernames[srpCase];
            string sc = (string)Obj(kcrServer[id])["sc"];
            string cc = (string)ts["cc"];
            string crTs = (string)Obj(Parse((string)ts["step2"])["key"])["cr"];
            Dictionary<string, object> o = new Dictionary<string, object>();

            if (ts["wrongKeyFrom"] != null)
            {
                // real ReceiveMessage: stored key K of srpCase, client answered with another session's key
                FakeWs ws = new FakeWs();
                KeePassRPCClientConnection conn = NewConnection(ws, 2, FeaturesOf((string)Obj(srpClient[srpCase])["identifyToServer"]));
                Fset(conn, "_kcp", NewKcr(sc));
                Fset(conn, "_keyContainer", KeyObj(K, username, DateTime.UtcNow.AddDays(1)));
                conn.ReceiveMessage((string)ts["step2"], null);
                string wire = ws.Sent.Count > 0 ? ws.Sent[0] : null;
                o["authorised"] = false;
                o["errorWire"] = wire;
                o["errorCode"] = wire == null ? -1 : ErrorCodeInt(wire);
                o["errorSocketClosed"] = ws.Closed;
                Check(id + ": C# rejects the wrong-key response with AUTH_FAILED (8)", wire != null && ErrorCodeInt(wire) == 8);
            }
            else
            {
                object kcr = NewKcr(sc);
                object[] args = new object[] { cc, crTs, KeyObj(K, username, DateTime.UtcNow.AddDays(1)), 2, false };
                string resp = (string)Call(kcr, "KeyChallengeResponse2", args);
                bool authorised = (bool)args[4];
                string crCs = (string)Fget(kcr, "cr");
                string srCs = (string)Fget(kcr, "sr");
                o["cr"] = crCs;
                o["sr"] = srCs;
                o["authorised"] = authorised;
                o["step3"] = resp;
                Check(id + ": C# cr equals TS cr", crCs.ToLower() == crTs.ToLower());
                Check(id + ": C# authorises the TS response", authorised);
            }
            outKcr[id] = o;
        }

        // ---- server acceptance and error envelopes: real ReceiveMessage on the TS messages
        string I1 = usernames["srp-1"];
        string K1 = keys["srp-1"];
        string step1 = (string)Obj(kcrClient["kcr-1"])["keyStep1"];
        string sc1 = (string)Obj(kcrServer["kcr-1"])["sc"];
        Dictionary<string, object> acceptance = new Dictionary<string, object>();
        List<object> errorEnvelopes = new List<object>();

        {
            // a reconnect with a valid stored key: the server answers step 1 with its own sc (random; not compared)
            FakeWs ws = new FakeWs();
            KeePassRPCClientConnection conn = NewConnection(ws, 2, FeaturesOf(step1));
            Fset(conn, "_kcp", NewKcr(sc1));
            Fset(conn, "_keyContainer", KeyObj(K1, I1, DateTime.UtcNow.AddDays(1)));
            conn.ReceiveMessage(step1, null);
            IDictionary reply = Parse(ws.Sent[0]);
            IDictionary replyKey = reply["key"] as IDictionary;
            Dictionary<string, object> a = new Dictionary<string, object>();
            a["clientMessageVersion"] = Obj(Parse(step1))["version"];
            a["clientMessageHasFeatures"] = Parse(step1).Contains("features");
            a["serverErrorPresent"] = reply.Contains("error");
            a["serverSendsScDecimal"] = replyKey != null && replyKey.Contains("sc");
            acceptance["keyStep1WithStoredKey"] = a;
            Check("C# accepts the TS step-1 message (no error, sc sent)", !reply.Contains("error") && replyKey != null && replyKey.Contains("sc"));
        }

        // error envelopes: each is one ReceiveMessage on a message that differs from the TS one in one field
        {
            FakeWs ws = new FakeWs();
            KeePassRPCClientConnection conn = NewConnection(ws, 2, FeaturesOf(step1));
            conn.ReceiveMessage("not json", null);
            errorEnvelopes.Add(ExecutedEntry("invalid-message", "message is not JSON", ws));
        }
        {
            FakeWs ws = new FakeWs();
            KeePassRPCClientConnection conn = NewConnection(ws, 2, FeaturesOf(step1));
            conn.ReceiveMessage("{\"protocol\":\"bogus\",\"version\":" + pv + "}", null);
            errorEnvelopes.Add(ExecutedEntry("unrecognised-protocol", "protocol is not setup or jsonrpc", ws));
        }
        {
            // version differs from the server's and the client sends no features: RejectClientVersion
            IDictionary m = Parse(step1);
            m.Remove("features");
            FakeWs ws = new FakeWs();
            KeePassRPCClientConnection conn = NewConnection(ws, 2, null);
            Fset(conn, "_kcp", NewKcr(sc1));
            Fset(conn, "_keyContainer", KeyObj(K1, I1, DateTime.UtcNow.AddDays(1)));
            conn.ReceiveMessage(JsonConvert.ExportToString(m), null);
            errorEnvelopes.Add(ExecutedEntry("version-client-too-low", "TS version 131072 differs and no required features are sent", ws));
        }
        {
            IDictionary m = Parse(step1);
            Obj(m["key"])["securityLevel"] = 1;
            FakeWs ws = new FakeWs();
            KeePassRPCClientConnection conn = NewConnection(ws, 2, FeaturesOf(step1));
            Fset(conn, "_kcp", NewKcr(sc1));
            Fset(conn, "_keyContainer", KeyObj(K1, I1, DateTime.UtcNow.AddDays(1)));
            conn.ReceiveMessage(JsonConvert.ExportToString(m), null);
            errorEnvelopes.Add(ExecutedEntry("auth-client-security-level-too-low", "client security level 1 below server minimum 2 (TS message with securityLevel set to 1)", ws));
        }
        {
            FakeWs ws = new FakeWs();
            KeePassRPCClientConnection conn = NewConnection(ws, 2, FeaturesOf(step1));
            Fset(conn, "_authorised", true);
            conn.ReceiveMessage(step1, null);
            errorEnvelopes.Add(ExecutedEntry("auth-restart-already-authorised", "setup sent on an authorised connection", ws));
        }
        {
            FakeWs ws = new FakeWs();
            KeePassRPCClientConnection conn = NewConnection(ws, 2, FeaturesOf(step1));
            Fset(conn, "_kcp", NewKcr(sc1));
            Fset(conn, "_keyContainer", KeyObj(K1, I1, DateTime.UtcNow.AddDays(-1)));
            conn.ReceiveMessage(step1, null);
            errorEnvelopes.Add(ExecutedEntry("auth-expired", "stored key past AuthExpires", ws));
        }
        {
            FakeWs ws = new FakeWs();
            KeePassRPCClientConnection conn = NewConnection(ws, 2, FeaturesOf(step1));
            Fset(conn, "_kcp", NewKcr(sc1));
            Fset(conn, "_keyContainer", KeyObj(K1, "some-other-username", DateTime.UtcNow.AddDays(1)));
            conn.ReceiveMessage(step1, null);
            errorEnvelopes.Add(ExecutedEntry("auth-failed-username-mismatch", "stored key belongs to another username", ws));
        }
        {
            // the wrong SRP proof and the wrong key response were executed in the loops above
            errorEnvelopes.Add(ErrorEntry("auth-failed-srp-proof", "client M does not match (TS run with the wrong password); the server closes the socket after the reply", ExecutedSource, (string)Obj(outSrp["srp-5-wrong-password"])["proofWire"], (bool)Obj(outSrp["srp-5-wrong-password"])["proofSocketClosed"], null));
            errorEnvelopes.Add(ErrorEntry("auth-failed-keys-do-not-match", "key challenge response cr does not match the stored key", ExecutedSource, (string)Obj(outKcr["kcr-3-wrong-key"])["errorWire"], (bool)Obj(outKcr["kcr-3-wrong-key"])["errorSocketClosed"], null));
        }
        {
            // The server's own security level is set to 3 here, so that the KeyContainer getter finds no stored key
            // without asking KPRPC._host for the config (levels 1 and 2 read it). The client's level stays 2.
            FakeWs ws = new FakeWs();
            KeePassRPCClientConnection conn = NewConnection(ws, 2, FeaturesOf(step1));
            Fset(conn, "securityLevel", 3);
            Fset(conn, "_kcp", NewKcr(sc1));
            conn.ReceiveMessage(step1, null);
            errorEnvelopes.Add(ExecutedEntry("auth-failed-stored-key-missing", "no stored key for this username; the server closes the socket after the reply", ws));
        }
        {
            // key step 2 on a connection that never had a step 1: there is no server challenge
            FakeWs ws = new FakeWs();
            KeePassRPCClientConnection conn = NewConnection(ws, 2, FeaturesOf(step1));
            Fset(conn, "_kcp", NewKcr(null));
            Fset(conn, "_keyContainer", KeyObj(K1, I1, DateTime.UtcNow.AddDays(1)));
            conn.ReceiveMessage((string)Obj(kcrClient["kcr-1"])["step2"], null);
            errorEnvelopes.Add(ExecutedEntry("auth-failed-key-challenge-not-started", "key step 2 without step 1 on this connection", ws));
        }
        string identify1 = (string)Obj(srpClient["srp-1"])["identifyToServer"];
        string proof1 = (string)Obj(srpClient["srp-1"])["proofToServer"];
        IDictionary sv1 = Obj(srpServer["srp-1"]);
        string Astr1 = (string)Obj(Parse(identify1)["srp"])["A"];
        string[] clientFeatures1 = FeaturesOf(identify1);
        DateTime clockStart = new DateTime(2026, 1, 1, 0, 0, 0, DateTimeKind.Utc);

        {
            // executed: SRPIdentifyToServer draws its random password before the I and A checks, and the reply of the
            // missing-parameter branch holds nothing random, so the real code runs. The connection has the
            // SrpPairing the constructor would give it and no throttle (null, as in the unit tests).
            IDictionary m = Parse(identify1);
            Obj(m["srp"]).Remove("I");
            FakeWs ws = new FakeWs();
            KeePassRPCClientConnection conn = NewConnection(ws, 2, clientFeatures1);
            Fset(conn, "_srpPairing", Activator.CreateInstance(TypeNamed("SrpPairing")));
            conn.ReceiveMessage(JsonConvert.ExportToString(m), null);
            errorEnvelopes.Add(ErrorEntry("auth-missing-param-I", "identifyToServer without I", "executed: KeePassRPCClientConnection.ReceiveMessage (real code, fake websocket, real SrpPairing)", FirstSent(ws), ws.Closed, null));
            // the earlier harness wrote this envelope from reading the source; the executed one must be identical
            KPRPCMessage mirror = new KPRPCMessage();
            mirror.protocol = "setup";
            mirror.srp = new SRPParams();
            mirror.srp.stage = "identifyToClient";
            mirror.version = pv;
            mirror.features = FeaturesOffered();
            mirror.error = new Error(ErrorCode.AUTH_MISSING_PARAM, new[] { "I" });
            Check("auth-missing-param-I: executed envelope equals the one built from reading the source", FirstSent(ws) == Serialise(mirror));
            Check("auth-missing-param-I: socket stays open", !ws.Closed && ws.Sent.Count == 1);
        }

        // Pairing throttle: a real PairingThrottle with a fixed clock (the clock is the variable `now`).
        // The default limits are read from the real class: 5 free attempts, 30 s first cool-down (doubling),
        // 15 minutes at most, forgotten after 1 hour of quiet.
        {
            int free = (int)Fget(TypeNamed("PairingThrottle"), "DefaultFreeAttempts");
            TimeSpan cool = (TimeSpan)Fget(TypeNamed("PairingThrottle"), "DefaultInitialCooldown");
            TimeSpan maxCool = (TimeSpan)Fget(TypeNamed("PairingThrottle"), "DefaultMaxCooldown");
            TimeSpan quiet = (TimeSpan)Fget(TypeNamed("PairingThrottle"), "DefaultQuietReset");

            // case 1: the free attempts are used up at the start, then an identify 7.5 s later (22.5 s remain: rounded up)
            // case 2: a sixth attempt is allowed once 30 s have passed, then an identify 40 s later (the cool-down is
            //         now 60 s, so 20 s remain)
            object[][] cases = new object[][]
            {
                new object[] { "auth-failed-pairing-throttled", "identifyToServer refused by the throttle: the five free attempts were used at once and the cool-down (30 s) has 22.5 s left, shown as 23 seconds",
                    new int[] { 0, 0, 0, 0, 0 }, 7500 },
                new object[] { "auth-failed-pairing-throttled-doubled-cooldown", "identifyToServer refused by the throttle after a sixth attempt, allowed 30 s after the free ones: the cool-down is now 60 s and 20 s are left",
                    new int[] { 0, 0, 0, 0, 0, 30000 }, 70000 }
            };
            foreach (object[] tc in cases)
            {
                DateTime now = clockStart;
                Func<DateTime> clock = delegate { return now; };
                object throttle = Activator.CreateInstance(TypeNamed("PairingThrottle"), new object[] { clock, free, cool, maxCool, quiet });
                MethodInfo tryBegin = throttle.GetType().GetMethod("TryBeginAttempt", ANY);
                int[] attemptsAtMs = (int[])tc[2];
                int identifyAtMs = (int)tc[3];
                foreach (int at in attemptsAtMs)
                {
                    now = clockStart.AddMilliseconds(at);
                    object[] a = new object[] { null };
                    Check((string)tc[0] + ": the setup attempt at " + at + " ms is allowed", (bool)tryBegin.Invoke(throttle, a));
                }

                now = clockStart.AddMilliseconds(identifyAtMs);
                FakeWs ws = new FakeWs();
                KeePassRPCClientConnection conn = NewConnection(ws, 2, clientFeatures1);
                Fset(conn, "_srpPairing", Activator.CreateInstance(TypeNamed("SrpPairing")));
                Fset(conn, "_pairingThrottle", throttle);
                conn.ReceiveMessage(identify1, null);

                // a probe of the same real throttle at the same instant (a refused attempt changes nothing)
                object[] probe = new object[] { null };
                bool probeAllowed = (bool)tryBegin.Invoke(throttle, probe);
                TimeSpan retryAfter = (TimeSpan)probe[0];

                Dictionary<string, object> sc = new Dictionary<string, object>();
                Dictionary<string, object> lim = new Dictionary<string, object>();
                lim["freeAttempts"] = free;
                lim["initialCooldownMs"] = (long)cool.TotalMilliseconds;
                lim["maxCooldownMs"] = (long)maxCool.TotalMilliseconds;
                lim["quietResetMs"] = (long)quiet.TotalMilliseconds;
                sc["throttle"] = lim;
                sc["clockStartUtc"] = IsoUtc(clockStart);
                sc["allowedAttemptsAtMs"] = new List<object>(Array.ConvertAll(attemptsAtMs, delegate (int v) { return (object)v; }));
                sc["identifyAtMs"] = identifyAtMs;
                sc["retryAfterMs"] = (long)retryAfter.TotalMilliseconds;
                sc["note"] = "Real PairingThrottle with a fixed clock: the allowed attempts were made with TryBeginAttempt at the given offsets from clockStartUtc, then the identify (real ReceiveMessage) arrived at identifyAtMs. retryAfterMs comes from a second TryBeginAttempt at the same instant, which is refused and changes nothing.";
                Check((string)tc[0] + ": the probe is refused", !probeAllowed);
                Check((string)tc[0] + ": reply is the only message and the socket was closed", ws.Sent.Count == 1 && ws.Closed && ws.CloseCount == 1);
                errorEnvelopes.Add(ErrorEntry((string)tc[0], (string)tc[1], "executed: KeePassRPCClientConnection.ReceiveMessage with _pairingThrottle = a real PairingThrottle (fake websocket, fixed clock)", FirstSent(ws), ws.Closed, sc));
            }
        }

        // Pairing that is not completed in time. The SrpPairing is built with its (TimeSpan, Func<DateTime>)
        // constructor and a fixed clock; its handshake is live from clockStart with the SRP object of srp-1.
        {
            TimeSpan timeout = DefaultPairingTimeout();

            // (a) the pairing timer fires: the real OnPairingTimeout (internal, called by reflection)
            {
                DateTime now = clockStart;
                Func<DateTime> clock = delegate { return now; };
                FakeWs ws = new FakeWs();
                KeePassRPCClientConnection conn = NewConnection(ws, 2, clientFeatures1);
                Fset(conn, "_srpPairing", NewLivePairing(NewHandshakenSrp(sv1, usernames["srp-1"], Astr1), timeout, clock, clockStart));
                // just before the timeout the call does nothing
                now = clockStart.Add(timeout).AddMilliseconds(-1);
                conn.GetType().GetMethod("OnPairingTimeout", ANY).Invoke(conn, null);
                Check("pairing timeout: nothing happens one millisecond early", ws.Sent.Count == 0 && !ws.Closed);
                now = clockStart.Add(timeout);
                conn.GetType().GetMethod("OnPairingTimeout", ANY).Invoke(conn, null);
                Dictionary<string, object> sc = new Dictionary<string, object>();
                sc["pairingTimeoutMs"] = (long)timeout.TotalMilliseconds;
                sc["clockStartUtc"] = IsoUtc(clockStart);
                sc["handshakeStartedAtMs"] = 0;
                sc["calledAtMs"] = (long)timeout.TotalMilliseconds;
                sc["note"] = "KeePassRPCClientConnection.OnPairingTimeout called when the handshake is exactly one pairing timeout old (it is overdue at >=). Called one millisecond earlier it sent nothing and did not close the socket (checked, not stored).";
                errorEnvelopes.Add(ErrorEntry("auth-expired-pairing-timeout", "the pairing timer fires for a handshake nobody completed: AUTH_EXPIRED at stage proofToClient, then the socket is closed", "executed: KeePassRPCClientConnection.OnPairingTimeout (internal, by reflection; real SrpPairing with a fixed clock; fake websocket)", FirstSent(ws), ws.Closed, sc));
                Check("pairing timeout: one reply, socket closed once", ws.Sent.Count == 1 && ws.CloseCount == 1);
            }

            // (b) a proof (here a correct one) arrives after the timeout: ReceiveMessage -> SRPProofToServer -> VerifyProof
            {
                DateTime now = clockStart.Add(timeout);
                Func<DateTime> clock = delegate { return now; };
                FakeWs ws = new FakeWs();
                KeePassRPCClientConnection conn = NewConnection(ws, 2, clientFeatures1);
                Fset(conn, "_srpPairing", NewLivePairing(NewHandshakenSrp(sv1, usernames["srp-1"], Astr1), timeout, clock, clockStart));
                conn.ReceiveMessage(proof1, null);
                Dictionary<string, object> sc = new Dictionary<string, object>();
                sc["pairingTimeoutMs"] = (long)timeout.TotalMilliseconds;
                sc["clockStartUtc"] = IsoUtc(clockStart);
                sc["handshakeStartedAtMs"] = 0;
                sc["proofAtMs"] = (long)timeout.TotalMilliseconds;
                sc["proofIsCorrect"] = true;
                sc["note"] = "The proof of srp-1 (correct for this handshake) arrives when the handshake is exactly one pairing timeout old. The timer has not run (no timer exists), so only the clock check in SrpPairing.VerifyProof applies.";
                errorEnvelopes.Add(ErrorEntry("auth-expired-late-proof", "a correct proof arrives after the pairing timeout: AUTH_EXPIRED at stage proofToClient, then the socket is closed", ExecutedSource + " with a real SrpPairing and a fixed clock", FirstSent(ws), ws.Closed, sc));
                Check("late proof: one reply, socket closed once", ws.Sent.Count == 1 && ws.CloseCount == 1);
            }
        }

        {
            // a proof with no live handshake (no identify first): the connection's own SrpPairing from its constructor
            FakeWs ws = new FakeWs();
            KeePassRPCClientConnection conn = NewConnection(ws, 2, clientFeatures1);
            Fset(conn, "_srpPairing", Activator.CreateInstance(TypeNamed("SrpPairing")));
            conn.ReceiveMessage(proof1, null);
            Dictionary<string, object> sc = new Dictionary<string, object>();
            sc["note"] = "The proofToServer message of srp-1 sent on a connection with no identify before it (SrpPairing as the constructor makes it, handshake never live). The proof's value is irrelevant: it is never compared.";
            errorEnvelopes.Add(ErrorEntry("auth-failed-proof-without-handshake", "proofToServer with no live handshake: AUTH_FAILED at stage proofToClient, then the socket is closed", ExecutedSource + " with a real SrpPairing", FirstSent(ws), ws.Closed, sc));
            Check("proof without handshake: one reply, socket closed once", ws.Sent.Count == 1 && ws.CloseCount == 1);
        }

        // ---- message encryption, with the real Decrypt / Encrypt
        Dictionary<string, object> enc = new Dictionary<string, object>();
        foreach (DictionaryEntry e in encClient)
        {
            string id = (string)e.Key;
            IDictionary ts = Obj(e.Value);
            string K = keys[(string)ts["srp"]];
            string plaintext = (string)ts["plaintext"];
            string reply = (string)Obj(encInputs[id])["replyPlaintext"];
            byte[] serverIv = FromHex((string)Obj(encInputs[id])["serverIv16"]);

            FakeWs ws = new FakeWs();
            KeePassRPCClientConnection conn = NewConnection(ws, 2, FeaturesOf(step1));
            Fset(conn, "_keyContainer", KeyObj(K, usernames[(string)ts["srp"]], DateTime.UtcNow.AddDays(1)));
            IDictionary cont = Obj(Parse((string)ts["wire"])["jsonrpc"]);
            JSONRPCContainer jc = new JSONRPCContainer();
            jc.message = (string)cont["message"];
            jc.iv = (string)cont["iv"];
            jc.hmac = (string)cont["hmac"];
            string dec = conn.Decrypt(jc);
            Check(id + ": C# Decrypt of the TS container equals the plaintext", dec == plaintext);

            JSONRPCContainer mirror = EncryptWithIv(FromHex(K), reply, serverIv);
            JSONRPCContainer real = conn.Encrypt(reply);
            Check(id + ": real Encrypt returns a container", real != null);
            Check(id + ": C# real Encrypt output decrypts with C# Decrypt", real != null && conn.Decrypt(real) == reply);

            Dictionary<string, object> o = new Dictionary<string, object>();
            o["csDecryptsTs"] = dec;
            o["serverIv"] = Hex(serverIv);
            Dictionary<string, object> mir = new Dictionary<string, object>();
            mir["container"] = ContainerObj(mirror);
            mir["wire"] = JsonrpcWire(mirror);
            o["mirror"] = mir;
            Dictionary<string, object> rl = new Dictionary<string, object>();
            rl["container"] = ContainerObj(real);
            rl["wire"] = JsonrpcWire(real);
            o["real"] = rl;
            enc[id] = o;
        }

        Dictionary<string, object> root = new Dictionary<string, object>();
        root["generatedBy"] = Generated();
        root["version"] = VersionObj();
        root["featuresOffered"] = FeaturesOffered();
        root["srp"] = outSrp;
        root["kcr"] = outKcr;
        root["enc"] = enc;
        root["serverAcceptance"] = acceptance;
        root["errorEnvelopes"] = errorEnvelopes;
        root["failures"] = failureList;
        File.WriteAllText(outPath, JsonConvert.ExportToString(root) + "\n");
        Console.WriteLine("verify written: " + outPath + " failures=" + failures);
        return failures == 0 ? 0 : 1;
    }

    static int Main(string[] args)
    {
        try
        {
            if (args.Length == 3 && args[0] == "server1") return ModeServer1(args[1], args[2]);
            if (args.Length == 5 && args[0] == "verify") return ModeVerify(args[1], args[2], args[3], args[4]);
            Console.Error.WriteLine("usage: server1 <inputs> <out> | verify <inputs> <server1> <client> <out>");
            return 2;
        }
        catch (TargetInvocationException ex)
        {
            Console.Error.WriteLine(ex.InnerException != null ? ex.InnerException.ToString() : ex.ToString());
            return 1;
        }
    }
}
