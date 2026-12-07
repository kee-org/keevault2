// KeePassRPC golden harness (K0 contract fixtures).
//
// Builds deterministic KDBX fixture vaults with KeePassLib, opens fresh copies of them for every request,
// runs the REAL compiled KeePassRPC service and writes the exact JSON-RPC responses as golden files.
// Requests go through KeePassRPC's own KprpcJsonRpcDispatcher (Jayrock), which is what KeePassRPCClient
// calls for each message, so the golden bytes are the wire output. Nothing in the golden output is written
// by hand; the only values KeePassRPC generates randomly are normalised (see index.json "normalisation").
//
// Usage: Harness <outDir> <keepassDir> <keepassrpcBinDir> <keepassrpcCommit> <keepassrpcBranch> <publicSuffixList> [set]
// Run it through tool/kprpc_golden/run.sh, which builds the inputs.
//
// Two case sets, each run from its own KeePassRPC build (run.sh):
//   base (default)  every case that existed before the passkey methods. Writes the fixture vaults, the fixture README
//                   and index.json. The committed goldens come from this set.
//   passkeys        the passkey cases (GetPasskeyCapabilities, FindPasskeys, CreatePasskey, GetPasskeyAssertion,
//                   RemovePasskey, SignalPasskeys) against the passkeys fixture vault. Writes only golden files and an
//                   index.json holding the passkey cases. Its fixture vault is built by the same code as the base set's,
//                   so the logical content is the same; the committed .kdbx bytes come from the base set.
//                   Every passkey case uses requestIds that no other case uses, because KeePassRPC's replay cache is
//                   per process and this harness runs every case in one process.
//
// Environment (debug aids, never used for the real outputs):
//   KPRPC_GOLDEN_ONLY=<case id>  run one case
//   KPRPC_GOLDEN_TRACE=1         print first-chance exceptions (mono does not fire the event; kept for other runtimes)
//
// What is stubbed, and why there is no GUI:
//   - IPluginHost (an interface) is implemented: Database, CustomConfig and MainWindow are real objects;
//     the other members are null because none of the v2 methods reach them.
//   - MainForm is created with FormatterServices.GetUninitializedObject and only the fields KeePassRPC reads
//     (DocumentManager) are set. Control.Invoke / BeginInvoke are not virtual, so run.sh patches the BUILD COPY
//     of KeePassRPC (never the repo) so that those GUI marshalling calls go through KeePassRPC.HarnessSeam:
//     BeginInvoke is recorded and not run (the disk save that KeePassRPC schedules after a write never happens;
//     the in-memory database is what gets captured), Invoke runs the delegate on this thread.
//   - KeePass asks the user before resolving a {REF:...P@I} placeholder (AceUI.ShowRefPPlhConfirmDialog). The
//     prompt is switched off in this process, so the golden shows the outcome of the user saying yes.
//   - The public suffix rules come from assets/public_suffix_list.dat (the list the app uses) through
//     TLDRulesCache.Init, as KeePassRPCExt.Initialize does at startup.
//   - Three fixture vaults: main, overrides and leakstatus. The leakstatus vault holds only entries with the status field of the
//     third-party HIBP Offline Check plugin, so adding leak status cases never changes a listing or search of the other two.
//   - GeneratePasswordFromProfile returns a random password. Its success is not recorded: the golden holds a fixed text and the
//     case gets a resultSummary (length and the rules the harness checked). Its errors are deterministic and recorded as sent.
//     KeePassRPC stores a backup entry of the password in the in-memory database, as in production; it is never captured.
//   - The plugin version in index.json is read from KeePassRPCExt.PluginVersion.
//   - The icon cache (IconCache<PwUuid>, public static) is primed with placeholder standard icons
//     "STD0".."STD68" and with the PNG base64 of the two fixture custom icons, so no icon is looked up in the GUI.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Runtime.Serialization;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using KeePass.App.Configuration;
using KeePass.DataExchange;
using KeePass.Ecas;
using KeePass.Forms;
using KeePass.Plugins;
using KeePass.UI;
using KeePass.Util;
using KeePassLib;
using KeePassLib.Cryptography.Cipher;
using KeePassLib.Cryptography.KeyDerivation;
using KeePassLib.Cryptography.PasswordGenerator;
using KeePassLib.Keys;
using KeePassLib.Security;
using KeePassLib.Serialization;
using KeePassLib.Utility;
using KeePassRPC;
using KeePassRPC.JsonRpc;
using KeePassRPC.Models.Persistent;
using KeePassRPC.Models.Shared;

namespace KprpcGolden
{
    internal static class Program
    {
        // ------------------------------------------------------------------------------------
        // Constants
        // ------------------------------------------------------------------------------------

        const string Password = "kprpc-fixture";
        const string MainLogicalPath = "/kprpc-fixtures/kprpc-main.kdbx";
        const string OverridesLogicalPath = "/kprpc-fixtures/kprpc-overrides.kdbx";
        const string LeakLogicalPath = "/kprpc-fixtures/kprpc-leakstatus.kdbx";
        // The passkeys vault is not a file on disk for KeePassRPC: its path is not a local file, so PasskeyEligibility
        // counts it as writable (canCreate) and the passkey writes run without a file. Like Kee Vault's own databases,
        // its identity is not a path on this machine.
        const string PasskeysLogicalPath = "keevault://kprpc-fixtures/kprpc-passkeys.kdbx";
        const string MainFile = "kprpc-main.kdbx";
        const string OverridesFile = "kprpc-overrides.kdbx";
        const string LeakFile = "kprpc-leakstatus.kdbx";
        const string PasskeysFile = "kprpc-passkeys.kdbx";
        // The status field the third-party "HIBP Offline Check" plugin writes (HibpStatus.DefaultColumnName)
        const string HibpField = "Have I been pwned?";
        const int KdfRounds = 100;

        static readonly DateTime T0 = new DateTime(2024, 1, 2, 3, 4, 5, DateTimeKind.Utc);
        static readonly DateTime T1 = new DateTime(2024, 6, 7, 8, 9, 10, DateTimeKind.Utc);

        static readonly string[] StandardIcons = Enumerable.Range(0, 69).Select(i => "STD" + i).ToArray();

        // Every fixed base64 field UUID the harness hands out (fixtures and request inputs). Field
        // UUIDs that are not in this set were generated by KeePassRPC itself and are normalised.
        static readonly HashSet<string> FixedFieldUuids = new HashSet<string>();

        // ------------------------------------------------------------------------------------
        // Fixture bookkeeping
        // ------------------------------------------------------------------------------------

        sealed class Row
        {
            public string Vault;
            public string Group;
            public string Title;
            public string Uuid;
            public string Description;
        }

        static readonly List<Row> FixtureRows = new List<Row>();
        static readonly Dictionary<string, string> EntryUuidByLabel = new Dictionary<string, string>();
        static readonly Dictionary<string, string> GroupUuidByLabel = new Dictionary<string, string>();

        static PwUuid U(string label)
        {
            byte[] h = SHA256.Create().ComputeHash(Encoding.UTF8.GetBytes("kprpc-fixture:" + label));
            byte[] b = new byte[16];
            Array.Copy(h, b, 16);
            return new PwUuid(b);
        }

        static string Hex(PwUuid u)
        {
            return MemUtil.ByteArrayToHexString(u.UuidBytes);
        }

        static string FU(string label)
        {
            string s = Convert.ToBase64String(U(label).UuidBytes);
            FixedFieldUuids.Add(s);
            return s;
        }

        // ------------------------------------------------------------------------------------
        // PNG (hand-encoded so the bytes do not depend on libgdiplus)
        // ------------------------------------------------------------------------------------

        static byte[] MakePng(int w, int h, int seed)
        {
            var raw = new List<byte>();
            for (int y = 0; y < h; y++)
            {
                raw.Add(0); // filter type 0
                for (int x = 0; x < w; x++)
                {
                    raw.Add((byte)((x * 32 + seed) & 0xFF));
                    raw.Add((byte)((y * 32 + seed * 3) & 0xFF));
                    raw.Add((byte)(((x + y) * 16 + seed * 7) & 0xFF));
                }
            }
            var ms = new MemoryStream();
            byte[] sig = { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A };
            ms.Write(sig, 0, sig.Length);
            var ihdr = new List<byte>();
            ihdr.AddRange(BigEndian((uint)w));
            ihdr.AddRange(BigEndian((uint)h));
            ihdr.AddRange(new byte[] { 8, 2, 0, 0, 0 }); // 8-bit, RGB, deflate, adaptive filter, no interlace
            WriteChunk(ms, "IHDR", ihdr.ToArray());
            WriteChunk(ms, "IDAT", Zlib(raw.ToArray()));
            WriteChunk(ms, "IEND", new byte[0]);
            return ms.ToArray();
        }

        static byte[] BigEndian(uint v)
        {
            return new[] { (byte)(v >> 24), (byte)(v >> 16), (byte)(v >> 8), (byte)v };
        }

        static void WriteChunk(Stream s, string type, byte[] data)
        {
            byte[] len = BigEndian((uint)data.Length);
            byte[] typeBytes = Encoding.ASCII.GetBytes(type);
            s.Write(len, 0, 4);
            s.Write(typeBytes, 0, 4);
            s.Write(data, 0, data.Length);
            var crcInput = new byte[typeBytes.Length + data.Length];
            Array.Copy(typeBytes, crcInput, typeBytes.Length);
            Array.Copy(data, 0, crcInput, typeBytes.Length, data.Length);
            byte[] crc = BigEndian(Crc32(crcInput));
            s.Write(crc, 0, 4);
        }

        static uint[] _crcTable;

        static uint Crc32(byte[] bytes)
        {
            if (_crcTable == null)
            {
                var table = new uint[256];
                for (uint n = 0; n < 256; n++)
                {
                    uint c = n;
                    for (int k = 0; k < 8; k++)
                        c = (c & 1) != 0 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
                    table[n] = c;
                }
                _crcTable = table;
            }
            uint crc = 0xFFFFFFFFu;
            foreach (byte b in bytes)
                crc = _crcTable[(crc ^ b) & 0xFF] ^ (crc >> 8);
            return crc ^ 0xFFFFFFFFu;
        }

        static byte[] Zlib(byte[] data)
        {
            var ms = new MemoryStream();
            ms.WriteByte(0x78);
            ms.WriteByte(0x9C);
            using (var ds = new DeflateStream(ms, CompressionMode.Compress, true))
            {
                ds.Write(data, 0, data.Length);
            }
            uint a = 1, b = 0;
            foreach (byte x in data)
            {
                a = (a + x) % 65521;
                b = (b + a) % 65521;
            }
            byte[] adler = BigEndian((b << 16) | a);
            ms.Write(adler, 0, 4);
            return ms.ToArray();
        }

        static readonly byte[] CustomIcon1Png = MakePng(8, 8, 11);
        static readonly byte[] CustomIcon2Png = MakePng(16, 16, 42);
        static readonly byte[] CustomIcon3Png = MakePng(4, 4, 99); // only used as an incoming icon in AddEntry

        // ------------------------------------------------------------------------------------
        // Fixture construction (KeePassLib)
        // ------------------------------------------------------------------------------------

        static CompositeKey Key()
        {
            var key = new CompositeKey();
            key.AddUserKey(new KcpPassword(Password));
            return key;
        }

        static PwDatabase NewDatabase(string tmpFile, string name)
        {
            var db = new PwDatabase();
            db.New(new IOConnectionInfo { Path = tmpFile }, Key());
            db.Name = name;
            db.NameChanged = T0;
            db.UseFileTransactions = false;
            var kdf = new AesKdf();
            KdfParameters p = kdf.GetDefaultParameters();
            p.SetUInt64(AesKdf.ParamRounds, KdfRounds);
            db.KdfParameters = p;
            db.RootGroup.Uuid = U("root");
            db.RootGroup.Name = "Root";
            db.RootGroup.CreationTime = T0;
            db.RootGroup.LastModificationTime = T0;
            db.RootGroup.LastAccessTime = T0;
            db.RootGroup.LocationChanged = T0;
            return db;
        }

        static PwGroup Group(PwGroup parent, string label, string name, int icon = 0)
        {
            var g = new PwGroup(false, false);
            g.Uuid = U(label);
            g.Name = name;
            g.IconId = (PwIcon)icon;
            g.CreationTime = T0;
            g.LastModificationTime = T0;
            g.LastAccessTime = T0;
            g.LocationChanged = T0;
            parent.AddGroup(g, true);
            GroupUuidByLabel[label] = Hex(g.Uuid);
            return g;
        }

        static readonly Dictionary<string, PwEntry> EntriesByLabel = new Dictionary<string, PwEntry>();

        static PwEntry Entry(string vault, PwGroup parent, string label, string title, string url, string user,
            string pass, string description)
        {
            var e = new PwEntry(false, false);
            e.Uuid = U(label);
            e.CreationTime = T0;
            e.LastModificationTime = T0;
            e.LastAccessTime = T0;
            e.LocationChanged = T0;
            e.Strings.Set(PwDefs.TitleField, new ProtectedString(false, title));
            e.Strings.Set(PwDefs.UrlField, new ProtectedString(false, url));
            e.Strings.Set(PwDefs.UserNameField, new ProtectedString(false, user));
            e.Strings.Set(PwDefs.PasswordField, new ProtectedString(true, pass));
            parent.AddEntry(e, true);
            EntriesByLabel[label] = e;
            EntryUuidByLabel[label] = Hex(e.Uuid);
            FixtureRows.Add(new Row
            {
                Vault = vault,
                Group = parent.GetFullPath("/", false),
                Title = title,
                Uuid = Hex(e.Uuid),
                Description = description
            });
            return e;
        }

        static EntryMatcherConfig UrlMatcher(MatchAccuracyMethod? method, int? weight = null, MatchAction? onMatch = null,
            MatchAction? onNoMatch = null)
        {
            return new EntryMatcherConfig
            {
                MatcherType = EntryMatcherType.Url,
                UrlMatchMethod = method,
                Weight = weight,
                ActionOnMatch = onMatch,
                ActionOnNoMatch = onNoMatch
            };
        }

        static FieldMatcherConfig Custom(string[] ids = null, string[] names = null, string[] types = null,
            string[] queries = null, string[] labels = null, string[] autocomplete = null, int? minLength = null,
            int? maxLength = null, MatcherLogic? logic = null, int? weight = null, MatchAction? onMatch = null)
        {
            return new FieldMatcherConfig
            {
                MatcherType = FieldMatcherType.Custom,
                CustomMatcher = new FieldMatcher
                {
                    Ids = ids,
                    Names = names,
                    Types = types,
                    Queries = queries,
                    Labels = labels,
                    AutocompleteValues = autocomplete,
                    MinLength = minLength,
                    MaxLength = maxLength,
                    MatchLogic = logic
                },
                Weight = weight,
                ActionOnMatch = onMatch
            };
        }

        static Field PropertyField(string label, string name, string valuePath, FieldType type, int page,
            PlaceholderHandling? ph, params FieldMatcherConfig[] matchers)
        {
            return new Field
            {
                Uuid = FU(label),
                Name = name,
                ValuePath = valuePath,
                Page = page,
                Type = type,
                PlaceholderHandling = ph,
                MatcherConfigs = matchers
            };
        }

        static Field ValueField(string label, string name, string value, FieldType type, int page,
            PlaceholderHandling? ph, params FieldMatcherConfig[] matchers)
        {
            return new Field
            {
                Uuid = FU(label),
                Name = name,
                ValuePath = ".",
                Value = value,
                Page = page,
                Type = type,
                PlaceholderHandling = ph,
                MatcherConfigs = matchers
            };
        }

        static void BuildMain(PwDatabase db)
        {
            PwGroup root = db.RootGroup;
            PwGroup plain = Group(root, "g-plain", "Plain", 1);
            PwGroup l1 = Group(root, "g-level1", "Level 1", 3);
            PwGroup l2 = Group(l1, "g-level2", "Level 2", 2);
            PwGroup l3 = Group(l2, "g-level3", "Level 3", 4);
            PwGroup v1 = Group(root, "g-legacy-v1", "Legacy v1 configs");
            PwGroup v2 = Group(root, "g-kee-v2", "Kee v2 configs");
            PwGroup icons = Group(root, "g-custom-icons", "Custom icons");
            icons.CustomIconUuid = U("icon-2");
            PwGroup idn = Group(root, "g-idn-ip", "IDN, IP and URL schemes");
            PwGroup rb = Group(root, "g-recycle-bin", "Recycle Bin");

            db.CustomIcons.Add(new PwCustomIcon(U("icon-1"), CustomIcon1Png));
            db.CustomIcons.Add(new PwCustomIcon(U("icon-2"), CustomIcon2Png));

            db.RecycleBinEnabled = true;
            db.RecycleBinUuid = rb.Uuid;

            // Plain entries (no Kee configuration at all)
            var basic = Entry("main", plain, "E-basic", "Basic login", "https://www.example.com/login", "alice",
                "alice-pass-1",
                "No KPRPC JSON at all. Default match accuracy (Domain). Used for registrable-domain, username-filter and placeholder probes.");
            Entry("main", plain, "E-port", "Plain with port", "https://port.example.com:8443/login", "bob", "bob-pass",
                "No KPRPC JSON. Explicit port in the URL.");
            var icon7 = Entry("main", plain, "E-icon7", "Standard icon 7", "https://icon.example.com/", "icon-user",
                "icon-pass", "No KPRPC JSON. Standard (KeePass) icon index 7.");
            icon7.IconId = (PwIcon)7;
            Entry("main", plain, "E-nourl", "No URL", "", "nourl-user", "nourl-pass",
                "No KPRPC JSON and no URL. Excluded from child lists (urlRequired) but still found by free-text search.");

            // Nested groups (three levels below Level 1)
            Entry("main", l2, "E-level2", "Level 2 entry", "https://level2.example.com/", "l2-user", "l2-pass",
                "No KPRPC JSON. An entry in the Level 2 group (the parent group used by the AddEntry cases).");
            Entry("main", l3, "E-deep", "Deep entry", "https://deep.example.com/", "deep-user", "deep-pass",
                "No KPRPC JSON. Three levels below Level 1.");

            // v1 configuration (protected KPRPC JSON string, no custom data)
            var v1Conf = new EntryConfigv1(MatchAccuracyMethod.Hostname)
            {
                FormActionURL = "https://v1.example.com/submit",
                HTTPRealm = "v1 realm",
                AlwaysAutoFill = true,
                NeverAutoSubmit = true,
                Priority = 1,
                AltURLs = new[] { "https://v1alt.example.com/" },
                BlockedURLs = new[] { "https://v1.example.com/blocked" },
                RegExURLs = new[] { "^https://v1rx\\.example\\.com/.*$" },
                RegExBlockedURLs = new[] { "^https://v1rx\\.example\\.com/private.*$" },
                FormFieldList = new[]
                {
                    new FormField { Name = "user", DisplayName = "Username field", Value = "{USERNAME}", Type = FormFieldType.FFTusername, Id = "user-id", Page = 1 },
                    new FormField { Name = "pass", Value = "{PASSWORD}", Type = FormFieldType.FFTpassword, Id = "", Page = 1 },
                    new FormField { Name = "remember", DisplayName = "Remember me", Value = "true", Type = FormFieldType.FFTcheckbox, Page = 1, PlaceholderHandling = PlaceholderHandling.Enabled },
                    new FormField { Name = "plan", DisplayName = "Plan", Value = "basic", Type = FormFieldType.FFTselect, Page = 2 }
                }
            };
            var v1Entry = Entry("main", v1, "E-v1", "V1 config only", "https://v1.example.com/login", "v1user", "v1-pass",
                "Only a v1 KPRPC JSON protected string (no custom data). Hostname match, AlwaysAutoFill, NeverAutoSubmit, alt URL, regex include and exclude, form fields incl. Existing (select) and a Page 2 field.");
            v1Entry.SetKPRPCConfig(v1Conf);

            var v1Hidden = new EntryConfigv1(MatchAccuracyMethod.Domain) { Hide = true };
            var v1HiddenEntry = Entry("main", v1, "E-v1-hidden", "V1 hidden", "https://v1hidden.example.com/", "v1h-user",
                "v1h-pass", "v1 config with Hide = true (hidden from Kee, becomes a Hide matcher on conversion).");
            v1HiddenEntry.SetKPRPCConfig(v1Hidden);

            // v2 configuration: every property
            var allProps = new EntryConfigv2
            {
                AltUrls = new[] { "https://alt.example.com/login", "https://alt2.example.com:444/" },
                BlockedUrls = new[] { "https://blocked.example.com/" },
                RegExBlockedUrls = new[] { "^https://[^/]*\\.blocked-regex\\.example\\.com/.*$" },
                RegExUrls = new[] { "^https://regex-v2\\.example\\.com/login$" },
                HttpRealm = "Realm A",
                AuthenticationMethods = new[] { "password", "facebook" },
                Behaviour = EntryAutomationBehaviour.AlwaysAutoFillNeverAutoSubmit,
                MatcherConfigs = new[]
                {
                    UrlMatcher(MatchAccuracyMethod.Domain, 2, MatchAction.WeightedMatch, MatchAction.TotalBlock),
                    new EntryMatcherConfig
                    {
                        MatcherType = EntryMatcherType.Custom,
                        CustomMatcher = new EntryMatcher { MatchLogic = MatcherLogic.Any, Queries = new[] { "form#login" }, PageTitles = new[] { "Sign in" } },
                        Weight = 3,
                        ActionOnMatch = MatchAction.TotalMatch,
                        ActionOnNoMatch = MatchAction.WeightedBlock
                    }
                },
                Fields = new[]
                {
                    PropertyField("f-user", "Login", PwDefs.UserNameField, FieldType.Text, 1, PlaceholderHandling.Enabled,
                        Custom(ids: new[] { "user-id" }, names: new[] { "user" }, types: new[] { "text", "email" },
                            labels: new[] { "Email" }, autocomplete: new[] { "username" }, minLength: 1, maxLength: 64,
                            logic: MatcherLogic.All, weight: 2, onMatch: MatchAction.TotalMatch),
                        new FieldMatcherConfig { MatcherType = FieldMatcherType.UsernameDefaultHeuristic, Weight = 1 }),
                    PropertyField("f-pass", "Password", PwDefs.PasswordField, FieldType.Password, 1, PlaceholderHandling.Disabled,
                        new FieldMatcherConfig { MatcherType = FieldMatcherType.PasswordDefaultHeuristic, ActionOnMatch = MatchAction.TotalMatch },
                        Custom(ids: new[] { "pass" }, types: new[] { "password" }, queries: new[] { "input[type=password]" })),
                    ValueField("f-acct", "Account number", "ACC-123", FieldType.Text, 1, null,
                        Custom(ids: new[] { "acct" }, names: new[] { "account" }, labels: new[] { "Account" },
                            autocomplete: new[] { "username" }, minLength: 2, maxLength: 20, logic: MatcherLogic.Any,
                            weight: 5, onMatch: MatchAction.WeightedMatch)),
                    ValueField("f-plan", "Plan", "basic", FieldType.Existing, 1, null,
                        Custom(types: new[] { "radio" }, names: new[] { "plan" }, labels: new[] { "Plan" })),
                    ValueField("f-remember", "Remember me", "true", FieldType.Toggle, 1, null,
                        Custom(types: new[] { "checkbox" }, names: new[] { "remember" })),
                    ValueField("f-otp", "One-time code", "otp-seed", FieldType.Otp, 2, PlaceholderHandling.Enabled,
                        Custom(ids: new[] { "otp" }, autocomplete: new[] { "one-time-code" })),
                    ValueField("f-somechars", "PIN character 2", "4", FieldType.SomeChars, 3, null,
                        Custom(labels: new[] { "Character 2" })),
                    ValueField("f-mirror", "Username mirror", "{USERNAME}", FieldType.Text, 2, PlaceholderHandling.Enabled,
                        Custom(names: new[] { "mirror" }))
                }
            };
            var v2All = Entry("main", v2, "E-v2-all", "V2 all properties", "https://app.example.com/signin?tenant=1",
                "app-user", "app-pass",
                "KPRPC JSON custom data using every EntryConfigv2 property: altUrls, regExUrls, blockedUrls, regExBlockedUrls, httpRealm, authenticationMethods, behaviour, Url matcher (Domain) and a Custom entry matcher, and fields of every FieldType on pages 1 to 3 with field matchers (ids, names, types, queries, labels, autocompleteValues, min/max length, matchLogic, weight, actionOnMatch) and placeholderHandling Enabled, Disabled and Default.");
            v2All.Strings.Set(PwDefs.NotesField, new ProtectedString(false, "Notes for the all-properties entry"));
            v2All.SetKPRPCConfig(allProps);

            Entry("main", v2, "E-exact", "URL match exact", "https://exact.example.com/a?b=1", "exact-user", "exact-pass",
                "Config with a single Url matcher using Exact URL matching.");
            var exactConf = new EntryConfigv2 { MatcherConfigs = new[] { UrlMatcher(MatchAccuracyMethod.Exact) }, Fields = BasicFields("exact") };
            EntriesByLabel["E-exact"].SetKPRPCConfig(exactConf);

            Entry("main", v2, "E-host", "URL match hostname", "https://host.example.com:9443/", "host-user", "host-pass",
                "Config with a Url matcher using Hostname (host and port) matching.");
            EntriesByLabel["E-host"].SetKPRPCConfig(new EntryConfigv2 { MatcherConfigs = new[] { UrlMatcher(MatchAccuracyMethod.Hostname) }, Fields = BasicFields("host") });

            Entry("main", v2, "E-domain", "URL match domain", "https://domain.example.org/", "domain-user", "domain-pass",
                "Config with a Url matcher using Domain matching (explicit, the same as the default).");
            EntriesByLabel["E-domain"].SetKPRPCConfig(new EntryConfigv2 { MatcherConfigs = new[] { UrlMatcher(MatchAccuracyMethod.Domain) }, Fields = BasicFields("domain") });

            Entry("main", v2, "E-regex-in", "Regex include", "https://regex-unrelated.test/", "rx-user", "rx-pass",
                "Plain URL unrelated to the probes; matches only through RegExUrls ^https://regex\\.example\\.com/(login|signin)$.");
            EntriesByLabel["E-regex-in"].SetKPRPCConfig(new EntryConfigv2
            {
                RegExUrls = new[] { "^https://regex\\.example\\.com/(login|signin)$" },
                MatcherConfigs = new[] { UrlMatcher(MatchAccuracyMethod.Domain) },
                Fields = BasicFields("regex-in")
            });

            Entry("main", v2, "E-regex-ex", "Regex and block list", "https://excluded.example.com/login", "ex-user", "ex-pass",
                "Matches example.com by domain but is excluded by BlockedUrls (substring semantics) and RegExBlockedUrls ^https://excluded\\.example\\.com/admin.");
            EntriesByLabel["E-regex-ex"].SetKPRPCConfig(new EntryConfigv2
            {
                BlockedUrls = new[] { "https://excluded.example.com/blocked" },
                RegExBlockedUrls = new[] { "^https://excluded\\.example\\.com/admin" },
                MatcherConfigs = new[] { UrlMatcher(MatchAccuracyMethod.Domain) },
                Fields = BasicFields("regex-ex")
            });

            var hidden = Entry("main", v2, "E-hidden", "Hidden entry", "https://hidden.example.com/", "hidden-user",
                "hidden-pass", "Has a Hide matcher: must never be returned by v2 searches or child lists.");
            hidden.SetKPRPCConfig(new EntryConfigv2
            {
                MatcherConfigs = new[] { UrlMatcher(MatchAccuracyMethod.Domain), new EntryMatcherConfig { MatcherType = EntryMatcherType.Hide } },
                Fields = BasicFields("hidden")
            });

            var multi = Entry("main", v2, "E-multipage", "Multi-page form", "https://multi.example.com/step1", "multi-user",
                "multi-pass", "Fields on pages 1, 2 and 3 (page 2 holds the password).");
            multi.SetKPRPCConfig(new EntryConfigv2
            {
                MatcherConfigs = new[] { UrlMatcher(MatchAccuracyMethod.Domain) },
                Fields = new[]
                {
                    PropertyField("mp-user", "User", PwDefs.UserNameField, FieldType.Text, 1, null, Custom(names: new[] { "username" })),
                    PropertyField("mp-pass", "Pass", PwDefs.PasswordField, FieldType.Password, 2, null, Custom(types: new[] { "password" })),
                    ValueField("mp-code", "Code", "123456", FieldType.Text, 3, null, Custom(names: new[] { "code" }))
                }
            });

            var ph = Entry("main", v2, "E-placeholder", "Placeholder credentials", "https://ph.example.com/",
                "{REF:U@I:" + Hex(basic.Uuid) + "}", "{REF:P@I:" + Hex(basic.Uuid) + "}",
                "Username and password are {REF:...} placeholders to the Basic login entry. Username field has placeholderHandling Enabled (resolved text sent to clients), a '.' field containing {USERNAME} with Default handling, and one with Disabled.");
            ph.SetKPRPCConfig(new EntryConfigv2
            {
                MatcherConfigs = new[] { UrlMatcher(MatchAccuracyMethod.Domain) },
                Fields = new[]
                {
                    PropertyField("ph-user", "Login", PwDefs.UserNameField, FieldType.Text, 1, PlaceholderHandling.Enabled, Custom(names: new[] { "user" })),
                    PropertyField("ph-pass", "Password", PwDefs.PasswordField, FieldType.Password, 1, null, Custom(types: new[] { "password" })),
                    ValueField("ph-mirror-default", "Mirror default", "{USERNAME}", FieldType.Text, 1, null, Custom(names: new[] { "mirror" })),
                    ValueField("ph-mirror-disabled", "Mirror disabled", "{USERNAME}", FieldType.Text, 1, PlaceholderHandling.Disabled, Custom(names: new[] { "mirror2" }))
                }
            });

            var expiring = Entry("main", v2, "E-expiring", "Expiring entry", "https://expires.example.com/", "exp-user",
                "exp-pass", "Expires at 2030-01-02T03:04:05Z (expiryTime in the DTO).");
            expiring.Expires = true;
            expiring.ExpiryTime = new DateTime(2030, 1, 2, 3, 4, 5, DateTimeKind.Utc);

            var customIconEntry = Entry("main", icons, "E-custom-icon", "Custom icon entry", "https://icons.example.com/",
                "icon-user2", "icon-pass2", "Uses fixture custom icon 1 (8x8 PNG). Its parent group uses custom icon 2 (16x16 PNG).");
            customIconEntry.CustomIconUuid = U("icon-1");

            Entry("main", rb, "E-recycle", "In recycle bin", "https://trash.example.com/", "trash-user", "trash-pass",
                "Inside the recycle bin group: excluded from URL search, free-text search and child lists. A UUID lookup still returns it.");

            Entry("main", idn, "E-idn", "IDN host (punycode)", "https://xn--bcher-kva.example/", "idn-user", "idn-pass",
                "Stored as the punycode form of bücher.example. Probed with both Unicode and punycode spellings.");
            Entry("main", idn, "E-ip", "IP address", "http://192.168.1.10:8080/admin", "ip-user", "ip-pass",
                "IPv4 literal with port and path.");
            Entry("main", idn, "E-file", "File URL", "file:///home/user/doc.html", "file-user", "file-pass",
                "file:// URL.");

        }

        static Field[] BasicFields(string prefix)
        {
            return new[]
            {
                PropertyField("basic-" + prefix + "-user", "Login", PwDefs.UserNameField, FieldType.Text, 1, null,
                    new FieldMatcherConfig { MatcherType = FieldMatcherType.UsernameDefaultHeuristic }),
                PropertyField("basic-" + prefix + "-pass", "Password", PwDefs.PasswordField, FieldType.Password, 1, null,
                    new FieldMatcherConfig { MatcherType = FieldMatcherType.PasswordDefaultHeuristic })
            };
        }

        static void BuildOverrides(PwDatabase db)
        {
            PwGroup root = db.RootGroup;
            var exact = Entry("overrides", root, "O-exact", "Override exact", "https://login.example.org/", "org-user",
                "org-pass", "Plain entry on a domain whose override is Exact.");
            Entry("overrides", root, "O-host", "Override hostname", "https://www.example.net/", "net-user", "net-pass",
                "Plain entry on a domain whose override is Hostname.");
            Entry("overrides", root, "O-ph", "Placeholder enabled", "https://ph.example.org/",
                "{REF:U@I:" + Hex(exact.Uuid) + "}", "{REF:P@I:" + Hex(exact.Uuid) + "}",
                "No KPRPC JSON. Username and password are {REF:...} placeholders to the Override exact entry; they resolve because the database default placeholderHandling is Enabled (no v2 config, so the fields use Default handling).");
            var v2Ph = Entry("overrides", root, "O-v2-disabled", "Placeholder disabled field", "https://v2.example.net/",
                "{REF:U@I:" + Hex(exact.Uuid) + "}", "org-pass",
                "KPRPC JSON with an explicit Disabled placeholderHandling on the username field, so the raw placeholder is sent.");
            v2Ph.SetKPRPCConfig(new EntryConfigv2
            {
                MatcherConfigs = new[] { UrlMatcher(MatchAccuracyMethod.Hostname) },
                Fields = new[]
                {
                    PropertyField("o-user", "Login", PwDefs.UserNameField, FieldType.Text, 1, PlaceholderHandling.Disabled, Custom(names: new[] { "user" })),
                    PropertyField("o-pass", "Password", PwDefs.PasswordField, FieldType.Password, 1, null, Custom(types: new[] { "password" }))
                }
            });
            Entry("overrides", root, "O-domain", "Domain default", "https://www.example.com/", "dom-user", "dom-pass",
                "Plain entry on example.com (not overridden; default Domain matching).");
        }

        // A third vault that holds only entries with a "Have I been pwned?" status (HibpStatus.Parse). It is separate
        // so that the listings and URL searches of the other two vaults do not change when status cases are added.
        static void BuildLeakStatus(PwDatabase db)
        {
            PwGroup root = db.RootGroup;
            Leak(root, "L-pwned-count", "Leak: pwned with count", "https://leak-count.example.com/", "Pwned (password count: 42)",
                "Status text written by HIBP Offline Check with BreachCountDetails on: passwordLeaked true and passwordLeakCount 42.");
            Leak(root, "L-pwned", "Leak: pwned", "https://leak-pwned.example.com/", "Pwned",
                "Status text with no count: passwordLeaked true, no passwordLeakCount.");
            Leak(root, "L-secure", "Leak: secure", "https://leak-secure.example.com/", "Secure",
                "Status text for a password that is not in the breach list: passwordLeaked false.");
            Leak(root, "L-excluded", "Leak: excluded", "https://leak-excluded.example.com/", "Excluded",
                "Status text the plugin writes for an excluded entry: neither member is sent.");
            Leak(root, "L-absent", "Leak: no status field", "https://leak-absent.example.com/", null,
                "No status field at all: neither member is sent.");
            Leak(root, "L-pwned-upper", "Leak: pwned in other case", "https://leak-upper.example.com/", "PWNED (password count: 7)",
                "Comparison with the status text is case-insensitive.");
            Leak(root, "L-pwned-garbage", "Leak: text after the pwned text", "https://leak-garbage.example.com/", "Pwnedxyz",
                "The pwned text must be followed by nothing or by a parenthesised suffix: neither member is sent.");
            Leak(root, "L-pwned-huge", "Leak: count too large", "https://leak-huge.example.com/", "Pwned (password count: 99999999999)",
                "A count that does not fit in an int: passwordLeaked true, no passwordLeakCount.");
            Leak(root, "L-pwned-odd-suffix", "Leak: unrecognised suffix", "https://leak-odd.example.com/", "Pwned (seen often)",
                "A parenthesised suffix that is not a count: passwordLeaked true, no passwordLeakCount.");
        }

        static void Leak(PwGroup parent, string label, string title, string url, string status, string description)
        {
            var e = Entry("leakstatus", parent, label, title, url, "leak-user", "leak-pass", description);
            if (status != null) e.Strings.Set(HibpField, new ProtectedString(false, status));
        }

        static void SetDatabaseConfig(PwDatabase db, bool overrides)
        {
            if (!overrides)
            {
                db.SetKPRPCConfig(new DatabaseConfig());
                return;
            }
            var conf = new DatabaseConfig
            {
                MatchedURLAccuracyOverrides = new Dictionary<string, MatchAccuracyMethod>
                {
                    { "example.org", MatchAccuracyMethod.Exact },
                    { "example.net", MatchAccuracyMethod.Hostname }
                },
                DefaultPlaceholderHandling = PlaceholderHandling.Enabled
            };
            db.SetKPRPCConfig(conf);
        }

        // ------------------------------------------------------------------------------------
        // Passkeys fixture vault (the passkeys set; built by both sets, its bytes written by the base set)
        // ------------------------------------------------------------------------------------

        // The shared vector key (test/kprpc/passkeys/passkey-vectors.json, "key"). A public test key whose scalar is test data.
        const string VectorD = "6b1f363a4b6d7a0f5c1ff3998647e4a61f2ac6bb6841fd81e358fb038cf072cb";
        const string VectorX = "f5de465f03a75286f5d01c97c0fc66a45cf4a30ad3aa8a5452a0b92a7df9721c";
        const string VectorY = "58057d65d9ca299a7739440de01b9106537070676856a4b20285cd559d4742a4";
        // The RFC 6979 A.2.5 key (KeePassRPCTest/PasskeyCryptoTests.cs), used for the other fixture passkeys.
        const string RfcD = "C9AFA9D845BA75166B5C215767B1D6934E50C3DB36E89B127B8A622B120F6721";
        const string RfcX = "60FED4BA255A9D31C961EB74C6356D68C049B8923B61FA6CE669622E60F29FB6";
        const string RfcY = "7903FE1008B8BC99A41AE9E95628BC64F2F1B20C2D7E9F5177A3C294D4462299";
        // The same keys as PKCS#8 PEM (the layout Pkcs8Ec.EncodePkcs8 writes; checked with openssl pkey). Written out here so
        // the harness does not depend on the passkey code of KeePassRPC, which the base commit does not have.
        const string VectorPem = "-----BEGIN PRIVATE KEY-----\nMIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgax82Oktteg9cH/OZ\nhkfkph8qxrtoQf2B41j7A4zwcsuhRANCAAT13kZfA6dShvXQHJfA/GakXPSjCtOq\nilRSoLkqfflyHFgFfWXZyimadzlEDeAbkQZTcHBnaFaksgKFzVWdR0Kk\n-----END PRIVATE KEY-----\n";
        const string RfcPem = "-----BEGIN PRIVATE KEY-----\nMIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgya+p2EW6dRZrXCFX\nZ7HWk05Qw9s26JsSe4piKxIPZyGhRANCAARg/tS6JVqdMclh63TGNW1owEm4kjth\n+mzmaWIuYPKftnkD/hAIuLyZpBrp6VYovGTy8bIMLX6fUXejwpTURiKZ\n-----END PRIVATE KEY-----\n";

        static byte[] Hx(string hex)
        {
            var b = new byte[hex.Length / 2];
            for (int i = 0; i < b.Length; i++)
                b[i] = Convert.ToByte(hex.Substring(2 * i, 2), 16);
            return b;
        }

        static byte[] Fill(byte start, int count)
        {
            var b = new byte[count];
            for (int i = 0; i < count; i++)
                b[i] = (byte)(start + i);
            return b;
        }

        // base64url without padding: the wire form of every binary passkey value
        static string B64Url(byte[] bytes)
        {
            return Convert.ToBase64String(bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');
        }

        static byte[] B64UrlDecode(string text)
        {
            string s = text.Replace('-', '+').Replace('_', '/');
            while (s.Length % 4 != 0)
                s += "=";
            return Convert.FromBase64String(s);
        }

        // A requestId: 16 bytes. Every passkey case has its own, because the replay cache lives as long as the process.
        static string RequestId(int n)
        {
            var b = new byte[16];
            b[0] = 0x52;
            b[1] = (byte)n;
            return B64Url(b);
        }

        // The canonical clientDataJson the server builds (ClientDataCanonical.Build)
        static string ClientData(string type, string challenge, string origin)
        {
            return "{\"type\":\"" + type + "\",\"challenge\":\"" + challenge + "\",\"origin\":\"" + origin +
                   "\",\"crossOrigin\":false}";
        }

        static PwEntry PasskeyEntry(PwGroup parent, string label, string title, string url, byte[] credentialId, string rpId,
            string userName, byte[] userHandle, string pem, string description, string siteUnknown)
        {
            // A password that is not empty: kdbx.dart reads an empty protected string as having no value (see the Dart test)
            PwEntry e = Entry("passkeys", parent, label, title, url, userName, "fixture-password", description);
            e.Strings.Set("KPEX_PASSKEY_CREDENTIAL_ID", new ProtectedString(true, B64Url(credentialId)));
            e.Strings.Set("KPEX_PASSKEY_RELYING_PARTY", new ProtectedString(false, rpId));
            e.Strings.Set("KPEX_PASSKEY_USERNAME", new ProtectedString(false, userName));
            e.Strings.Set("KPEX_PASSKEY_USER_HANDLE", new ProtectedString(true, B64Url(userHandle)));
            e.Strings.Set("KPEX_PASSKEY_FLAG_BE", new ProtectedString(false, "1"));
            e.Strings.Set("KPEX_PASSKEY_FLAG_BS", new ProtectedString(false, "1"));
            e.Strings.Set("KPEX_PASSKEY_PRIVATE_KEY_PEM", new ProtectedString(true, pem));
            if (siteUnknown != null)
                e.Strings.Set("KEE_PASSKEY_SITE_UNKNOWN", new ProtectedString(false, siteUnknown));
            e.SetKPRPCConfig(new EntryConfigv2
            {
                MatcherConfigs = new[] { UrlMatcher(MatchAccuracyMethod.Hostname) },
                AuthenticationMethods = new[] { "passkey" },
                Behaviour = EntryAutomationBehaviour.NeverAutoFillNeverAutoSubmit
            });
            return e;
        }

        static void BuildPasskeys(PwDatabase db)
        {
            PwGroup root = db.RootGroup;
            PwGroup logins = Group(root, "g-pk-logins", "Logins", 1);
            PwGroup pk = Group(root, "g-pk-passkeys", "Passkeys", 0);
            PwGroup rb = Group(root, "g-pk-recycle-bin", "Recycle Bin");
            db.RecycleBinEnabled = true;
            db.RecycleBinUuid = rb.Uuid;

            Entry("passkeys", logins, "PK-E-plain", "Plain login", "https://plain.example.com/login", "plain-user", "plain-pass",
                "No passkey. The entry that CreatePasskey adds a passkey to (existingEntryUuid).");
            string vectorPem = VectorPem;
            string rfcPem = RfcPem;
            PasskeyEntry(pk, "PK-fixed", "Fixture passkey", "https://passkey.example.com/", Fill(0xA0, 32), "example.com",
                "fixture-user", new byte[] { 1, 2, 3, 4 }, vectorPem,
                "Passkey with the shared vector key. Its assertion over vector 0 gives the vector's signature.", null);
            PasskeyEntry(pk, "PK-second", "Second passkey", "https://second.example.com/", Fill(0xB0, 32), "example.com",
                "second-user", new byte[] { 5, 6, 7, 8 }, rfcPem,
                "A second passkey for the same RP ID, with the RFC 6979 key.", null);
            PasskeyEntry(pk, "PK-other-rp", "Other site passkey", "https://other.example.net/", Fill(0xC0, 32), "other.example.net",
                "other-user", new byte[] { 9, 10 }, vectorPem, "A passkey for another RP ID.", null);
            PasskeyEntry(pk, "PK-site-unknown", "Site-unknown passkey", "https://gone.example.com/", Fill(0xD0, 32),
                "gone.example.com", "gone-user", new byte[] { 11 }, rfcPem,
                "A passkey the site has said is gone (KEE_PASSKEY_SITE_UNKNOWN): FindPasskeys does not list it.",
                "2030-01-02T03:04:05Z");
        }

        // Builds a fixture vault and returns its bytes (saved as KDBX by KeePassLib).
        static byte[] BuildFixture(string workDir, string name, out string savedFormat)
        {
            string tmp = Path.Combine(workDir, "build-" + name);
            string title = name == "overrides" ? "KeePassRPC fixture: overrides"
                : name == "leakstatus" ? "KeePassRPC fixture: leak status"
                : name == "passkeys" ? "KeePassRPC fixture: passkeys" : "KeePassRPC fixture: main";
            PwDatabase db = NewDatabase(tmp, title);
            db.RecycleBinChanged = T0;
            if (name == "overrides") BuildOverrides(db);
            else if (name == "leakstatus") BuildLeakStatus(db);
            else if (name == "passkeys") BuildPasskeys(db);
            else BuildMain(db);
            SetDatabaseConfig(db, name == "overrides");
            // Custom icons need an explicit change time for stable output
            db.SettingsChanged = T0;
            db.MasterKeyChanged = T0;
            db.SaveAs(new IOConnectionInfo { Path = tmp }, false, null);
            savedFormat = "KDBX " + ReadKdbxVersion(tmp);
            return File.ReadAllBytes(tmp);
        }

        static string ReadKdbxVersion(string file)
        {
            using (var fs = File.OpenRead(file))
            {
                var hdr = new byte[12];
                fs.Read(hdr, 0, 12);
                int minor = hdr[8] | (hdr[9] << 8);
                int major = hdr[10] | (hdr[11] << 8);
                return major + "." + minor;
            }
        }

        // ------------------------------------------------------------------------------------
        // Host stubs
        // ------------------------------------------------------------------------------------

        // IPluginHost is an interface. Only the members KeePassRPC reaches are real; the rest are null
        // (none of them is used by the v2 methods exercised here).
        sealed class StubHost : IPluginHost
        {
            public PwDatabase Active;
            public AceCustomConfig Config = new AceCustomConfig();
            public MainForm Form;

            public MainForm MainWindow { get { return Form; } }
            public PwDatabase Database { get { return Active; } }
            public CommandLineArgs CommandLineArgs { get { return null; } }
            public AceCustomConfig CustomConfig { get { return Config; } }
            public CipherPool CipherPool { get { return null; } }
            public KeyProviderPool KeyProviderPool { get { return null; } }
            public KeyValidatorPool KeyValidatorPool { get { return null; } }
            public FileFormatPool FileFormatPool { get { return null; } }
            public TempFilesPool TempFilesPool { get { return null; } }
            public EcasPool EcasPool { get { return null; } }
            public EcasTriggerSystem TriggerSystem { get { return null; } }
            public CustomPwGeneratorPool PwGeneratorPool { get { return null; } }
            public ColumnProviderPool ColumnProviderPool { get { return null; } }
            public System.Resources.ResourceManager Resources { get { return null; } }
        }

        static void SetField(object target, string name, object value)
        {
            FieldInfo fi = null;
            for (Type t = target.GetType(); t != null && fi == null; t = t.BaseType)
                fi = t.GetField(name, BindingFlags.NonPublic | BindingFlags.Public | BindingFlags.Instance);
            if (fi == null) throw new InvalidOperationException("No field " + name + " on " + target.GetType());
            fi.SetValue(target, value);
        }

        // ------------------------------------------------------------------------------------
        // Sessions: one fresh copy of the requested vaults per request
        // ------------------------------------------------------------------------------------

        sealed class Session
        {
            public StubHost Host;
            public MainForm Form;
            public KeePassRPCService Service;
            public object Dispatcher;
            public readonly Dictionary<string, PwDatabase> Open = new Dictionary<string, PwDatabase>();
        }

        static byte[] _mainBytes;
        static byte[] _overridesBytes;
        static byte[] _leakBytes;
        static byte[] _passkeysBytes;
        static string _workDir;
        static string _sessionRoot;
        static int _sessionCounter;
        static KeePassRPCExt _plugin;
        static Assembly _rpcAssembly;

        static PwDatabase OpenCopy(byte[] bytes, string fileName, string logicalPath)
        {
            string dir = Path.Combine(_sessionRoot, "s" + (++_sessionCounter).ToString(CultureInfo.InvariantCulture));
            Directory.CreateDirectory(dir);
            string file = Path.Combine(dir, fileName);
            File.WriteAllBytes(file, bytes);
            var db = new PwDatabase();
            db.Open(new IOConnectionInfo { Path = file }, Key(), null);
            db.IOConnectionInfo.Path = logicalPath;
            return db;
        }

        static Session NewSession(params string[] vaults)
        {
            var session = new Session();
            var docs = new List<PwDocument>();
            foreach (string v in vaults)
            {
                PwDatabase db = v == "main"
                    ? OpenCopy(_mainBytes, MainFile, MainLogicalPath)
                    : v == "leakstatus"
                        ? OpenCopy(_leakBytes, LeakFile, LeakLogicalPath)
                        : v == "passkeys"
                            ? OpenCopy(_passkeysBytes, PasskeysFile, PasskeysLogicalPath)
                            : OpenCopy(_overridesBytes, OverridesFile, OverridesLogicalPath);
                session.Open[v] = db;
                var doc = new PwDocument();
                SetField(doc, "m_pd", db);
                docs.Add(doc);
            }

            var docMgr = new DocumentManagerEx();
            SetField(docMgr, "m_lDocs", docs);

            // Never constructed (no GUI); the fields KeePassRPC reads are filled in below.
            var form = (MainForm)FormatterServices.GetUninitializedObject(typeof(MainForm));
            SetField(form, "m_docMgr", docMgr);
            session.Form = form;

            var host = new StubHost { Active = session.Open[vaults[0]], Form = form };
            host.Config.SetBool("KeePassRPC.KeeFox.editNewEntries", false);
            session.Host = host;

            SetField(_plugin, "_host", host);
            session.Service = new KeePassRPCService(host, StandardIcons, _plugin);

            Type dispatcherType = _rpcAssembly.GetType("KeePassRPC.JsonRpc.KprpcJsonRpcDispatcher", true);
            session.Dispatcher = Activator.CreateInstance(dispatcherType, new object[] { session.Service });
            return session;
        }

        static string Dispatch(Session session, string[] features, string request)
        {
            var cm = new ClientMetadata { Features = features };
            Type t = session.Dispatcher.GetType();
            t.GetField("ClientMetadata", BindingFlags.Public | BindingFlags.Instance).SetValue(session.Dispatcher, cm);
            var output = new StringWriter(CultureInfo.InvariantCulture);
            MethodInfo process = t.GetMethod("Process", new[] { typeof(TextReader), typeof(TextWriter), typeof(bool) });
            process.Invoke(session.Dispatcher, new object[] { new StringReader(request), output, true });
            return output.ToString();
        }

        // ------------------------------------------------------------------------------------
        // Icon cache priming (see the header comment)
        // ------------------------------------------------------------------------------------

        static PwUuid StandardIconCacheKey(int iconId)
        {
            // Mirrors IconConverter.iconToBase64 for a standard icon with no custom icon
            return new PwUuid(new[]
            {
                (byte)(iconId & 0xFF), (byte)(iconId & 0xFF), (byte)(iconId & 0xFF), (byte)(iconId & 0xFF),
                (byte)(iconId >> 8 & 0xFF), (byte)(iconId >> 8 & 0xFF), (byte)(iconId >> 8 & 0xFF), (byte)(iconId >> 8 & 0xFF),
                (byte)(iconId >> 16 & 0xFF), (byte)(iconId >> 16 & 0xFF), (byte)(iconId >> 16 & 0xFF), (byte)(iconId >> 16 & 0xFF),
                (byte)(iconId >> 24 & 0xFF), (byte)(iconId >> 24 & 0xFF), (byte)(iconId >> 24 & 0xFF), (byte)(iconId >> 24 & 0xFF)
            });
        }

        static void PrimeIconCache()
        {
            for (int i = 0; i < StandardIcons.Length; i++)
                IconCache<PwUuid>.AddIcon(StandardIconCacheKey(i), StandardIcons[i]);
            IconCache<PwUuid>.AddIcon(U("icon-1"), Convert.ToBase64String(CustomIcon1Png));
            IconCache<PwUuid>.AddIcon(U("icon-2"), Convert.ToBase64String(CustomIcon2Png));
        }

        // ------------------------------------------------------------------------------------
        // JSON text helpers
        // ------------------------------------------------------------------------------------

        static string Q(string s)
        {
            if (s == null) return "null";
            var sb = new StringBuilder("\"");
            foreach (char c in s)
            {
                switch (c)
                {
                    case '"': sb.Append("\\\""); break;
                    case '\\': sb.Append("\\\\"); break;
                    case '\n': sb.Append("\\n"); break;
                    case '\r': sb.Append("\\r"); break;
                    case '\t': sb.Append("\\t"); break;
                    default:
                        if (c < 0x20) sb.Append("\\u" + ((int)c).ToString("x4", CultureInfo.InvariantCulture));
                        else sb.Append(c);
                        break;
                }
            }
            sb.Append('"');
            return sb.ToString();
        }

        static string Request(string method, string paramsJson)
        {
            return "{\"method\":" + Q(method) + ",\"params\":" + paramsJson + ",\"id\":1}";
        }

        // ------------------------------------------------------------------------------------
        // Post-write state capture
        // ------------------------------------------------------------------------------------

        // The stored expiry time, in UTC with the fraction of a second KeePass holds, or null when the entry does not
        // expire (KeePass keeps a meaningless expiry time, set when the entry was created, on such an entry).
        static string ExpiryStateJson(PwEntry e)
        {
            if (!e.Expires) return "null";
            DateTime t = e.ExpiryTime.Kind == DateTimeKind.Local ? e.ExpiryTime.ToUniversalTime() : e.ExpiryTime;
            return Q(t.ToString("yyyy-MM-dd'T'HH:mm:ss.FFFFFFF'Z'", CultureInfo.InvariantCulture));
        }

        static string StateJson(PwEntry e)
        {
            var sb = new StringBuilder();
            sb.Append("{\"uuid\":" + Q(Hex(e.Uuid)));
            sb.Append(",\"expires\":" + (e.Expires ? "true" : "false"));
            sb.Append(",\"expiryTime\":" + ExpiryStateJson(e));
            sb.Append(",\"iconId\":" + ((int)e.IconId).ToString(CultureInfo.InvariantCulture));
            sb.Append(",\"customIconUuid\":" + (e.CustomIconUuid.Equals(PwUuid.Zero) ? "null" : Q(Hex(e.CustomIconUuid))));
            sb.Append(",\"historyCount\":" + e.History.UCount.ToString(CultureInfo.InvariantCulture));
            // Oldest first, so the newest backup (the entry as it was before the last change) is the last item
            sb.Append(",\"history\":[");
            for (uint i = 0; i < e.History.UCount; i++)
            {
                PwEntry h = e.History.GetAt(i);
                if (i > 0) sb.Append(',');
                sb.Append("{\"expires\":" + (h.Expires ? "true" : "false") + ",\"expiryTime\":" + ExpiryStateJson(h) + "}");
            }
            sb.Append("]");
            sb.Append(",\"strings\":{");
            bool first = true;
            foreach (var kv in e.Strings.OrderBy(kv => kv.Key, StringComparer.Ordinal))
            {
                if (!first) sb.Append(',');
                first = false;
                sb.Append(Q(kv.Key) + ":{\"value\":" + Q(kv.Value.ReadString()) + ",\"protected\":" + (kv.Value.IsProtected ? "true" : "false") + "}");
            }
            sb.Append("},\"customData\":{");
            first = true;
            foreach (var kv in e.CustomData.OrderBy(kv => kv.Key, StringComparer.Ordinal))
            {
                if (!first) sb.Append(',');
                first = false;
                sb.Append(Q(kv.Key) + ":" + Q(kv.Value));
            }
            sb.Append("}}");
            return sb.ToString();
        }

        static List<PwEntry> AllEntries(IEnumerable<PwDatabase> dbs)
        {
            var list = new List<PwEntry>();
            foreach (PwDatabase db in dbs)
                list.AddRange(db.RootGroup.GetEntries(true));
            return list;
        }

        // ------------------------------------------------------------------------------------
        // Normalisation of values KeePassRPC generates randomly (see index.json "normalisation")
        // ------------------------------------------------------------------------------------

        static readonly Regex GeneratedFieldUuid =
            new Regex("(\\\\?\"uuid\\\\?\":\\\\?\")([A-Za-z0-9+/]{22}==)", RegexOptions.CultureInvariant);

        static string[] Normalise(string[] parts, IEnumerable<string> explicitRandom, out List<string> randomValues)
        {
            // Collect candidate random values with their first position in the concatenated output
            var concat = string.Concat(parts);
            var candidates = new List<string>();
            foreach (Match m in GeneratedFieldUuid.Matches(concat))
            {
                string v = m.Groups[2].Value;
                if (!FixedFieldUuids.Contains(v) && !candidates.Contains(v)) candidates.Add(v);
            }
            foreach (string v in explicitRandom)
                if (v != null && concat.Contains(v) && !candidates.Contains(v)) candidates.Add(v);

            candidates = candidates.OrderBy(v => concat.IndexOf(v, StringComparison.Ordinal)).ToList();
            randomValues = candidates;
            var result = new string[parts.Length];
            for (int i = 0; i < parts.Length; i++)
            {
                string p = parts[i];
                for (int k = 0; k < candidates.Count; k++)
                    p = p.Replace(candidates[k], "<random-" + (k + 1).ToString(CultureInfo.InvariantCulture) + ">");
                result[i] = p;
            }
            return result;
        }

        // ------------------------------------------------------------------------------------
        // Cases
        // ------------------------------------------------------------------------------------

        sealed class Case
        {
            public string Id;           // file base name
            public string Method;
            public string Params;       // JSON array text
            public string[] Features;
            public string[] Vaults;     // open databases, first = active
            public string Note;
            public bool Write;          // capture stored state after the call
            public string Target;       // UpdateEntry target label (for state capture)
            public GeneratedCheck Generated; // success is random: record a summary of the result, never the value
            public string PriorMethod;  // passkey replay case: a request sent first, on the same process, that must succeed
            public string PriorParams;  //   (its reply is not recorded; the case's own reply must be the error)
            public bool Passkey;        // a passkey case: its state is the whole vault, and the passkey normalisation applies
        }

        // GeneratePasswordFromProfile returns a random password. The golden records only that the call succeeded and
        // what the password satisfies, which the harness checks itself and the Dart test checks again for its own result.
        sealed class GeneratedCheck
        {
            public int Length;
            public string Allowed;
            public string[] Required = new string[0];
            public int MaxRun;
            public bool ExcludeLookAlike;
            public bool NoRepeat;
        }

        static readonly string[] BaseFeatures = { "KPRPC_FEATURE_DTO_V2" };
        static readonly string[] Refs = { "KPRPC_FEATURE_DTO_V2", "KPRPC_FEATURE_ICON_REFERENCES" };
        static readonly string[] Matchers = { "KPRPC_FEATURE_DTO_V2", "KPRPC_FEATURE_ENTRY_CLIENT_MATCHERS" };
        static readonly string[] RefsMatchers = { "KPRPC_FEATURE_DTO_V2", "KPRPC_FEATURE_ICON_REFERENCES", "KPRPC_FEATURE_ENTRY_CLIENT_MATCHERS" };
        static readonly string[] RefsSet1 = { "KPRPC_FEATURE_DTO_V2", "KPRPC_FEATURE_ICON_REFERENCES", "KPRPC_FEATURE_ICON_SET_1" };

        const string PrExact = "https://app.example.com/signin?tenant=1";
        const string PrNoQuery = "https://app.example.com/signin";
        const string PrPath = "https://app.example.com/forgot";
        const string PrPort = "https://app.example.com:8443/signin";
        const string PrSub = "https://sub.app.example.com/signin";
        const string PrRegistrable = "https://other.example.com/";
        const string PrHttp = "http://www.example.com/login";
        const string PrIp = "http://192.168.1.10:8080/admin";
        const string PrIp2 = "http://192.168.1.11/";
        const string PrFile = "file:///home/user/doc.html";
        const string PrFileOther = "file:///home/user/other.html";
        const string PrData = "data:text/html;base64,PGh0bWw+";
        const string PrIdnUnicode = "https://bücher.example/";
        const string PrIdnPuny = "https://xn--bcher-kva.example/";
        const string PrRegexIn = "https://regex.example.com/login";
        const string PrRegexOut = "https://regex.example.com/logout";
        const string PrExclOk = "https://excluded.example.com/login";
        const string PrExclRegex = "https://excluded.example.com/admin";
        const string PrExclBlocked = "https://excluded.example.com/blocked";
        const string PrOrgExact = "https://login.example.org/home";
        const string PrOrgExactRoot = "https://login.example.org/";
        const string PrNetHost = "https://www.example.net/x";
        const string PrNetOther = "https://api.example.net/";
        const string PrDomainRoot = "https://www.example.com/";

        static string VaultFile(string vault)
        {
            return vault == "main" ? MainFile : vault == "leakstatus" ? LeakFile
                : vault == "passkeys" ? PasskeysFile : OverridesFile;
        }

        static string Arr(params string[] items)
        {
            return "[" + string.Join(",", items.Select(Q)) + "]";
        }

        static string UrlsParam(string[] urls, bool requireFull, string uuid, string db, string freeText, string username)
        {
            // FindEntries(unsanitisedUrls, requireFullUrlMatches, uuid, dbFileName, freeTextSearch, username)
            return "[" + Arr(urls) + "," + (requireFull ? "true" : "false") + "," + Q(uuid) + "," + Q(db) + "," + Q(freeText) + "," + Q(username) + "]";
        }

        static string FindParams(string[] urls, bool requireFull, string uuid = "", string db = "", string freeText = "", string username = "")
        {
            return UrlsParam(urls, requireFull, uuid, db, freeText, username);
        }

        static List<Case> BuildCases()
        {
            var cases = new List<Case>();
            string mainPath = MainLogicalPath;
            string ovPath = OverridesLogicalPath;

            // --- Database listing and icons -----------------------------------------------------
            foreach (bool full in new[] { false, true })
            {
                foreach (var refs in new[] { false, true })
                {
                    foreach (var vaults in new[] { new[] { "main" }, new[] { "main", "overrides" } })
                    {
                        string vtag = vaults.Length == 1 ? "main" : "main-and-overrides";
                        cases.Add(new Case
                        {
                            Id = "alldatabases-" + (full ? "full" : "light") + "-" + (refs ? "icon-refs" : "inline-icons") + "-" + vtag,
                            Method = "AllDatabases",
                            Params = "[" + (full ? "true" : "false") + "]",
                            Features = refs ? Refs : BaseFeatures,
                            Vaults = vaults,
                            Note = "Database2 tree; " + (full ? "fullDetails: child entries with fields" : "light: child light entries")
                        });
                    }
                }
            }
            foreach (var refs in new[] { false, true })
            {
                foreach (var vaults in new[] { new[] { "main" }, new[] { "main", "overrides" } })
                {
                    string vtag = vaults.Length == 1 ? "main" : "main-and-overrides";
                    cases.Add(new Case
                    {
                        Id = "alldatabasesandicons-light-" + (refs ? "icon-refs" : "no-icon-refs") + "-" + vtag,
                        Method = "AllDatabasesAndIcons",
                        Params = "[false]",
                        Features = refs ? Refs : BaseFeatures,
                        Vaults = vaults,
                        Note = refs ? "Databases with their icon collections" : "Expected error: ICON_REFERENCES feature is required"
                    });
                }
            }
            cases.Add(new Case { Id = "allicons-main-no-icon-refs", Method = "AllIcons", Params = "[" + Q(mainPath) + "]", Features = BaseFeatures, Vaults = new[] { "main" }, Note = "Expected error: ICON_REFERENCES feature is required" });
            cases.Add(new Case { Id = "allicons-main-icon-refs", Method = "AllIcons", Params = "[" + Q(mainPath) + "]", Features = Refs, Vaults = new[] { "main" }, Note = "Custom icons, database icon and the 69 standard icons (no ICON_SET_1 feature)" });
            cases.Add(new Case { Id = "allicons-main-icon-refs-icon-set-1", Method = "AllIcons", Params = "[" + Q(mainPath) + "]", Features = RefsSet1, Vaults = new[] { "main" }, Note = "With KPRPC_FEATURE_ICON_SET_1 the client already knows 0..67, so only index 68 is returned" });
            cases.Add(new Case { Id = "allicons-overrides-icon-refs", Method = "AllIcons", Params = "[" + Q(ovPath) + "]", Features = Refs, Vaults = new[] { "main", "overrides" }, Note = "Second open database selected by dbFileName" });
            cases.Add(new Case { Id = "allicons-unknown-db-icon-refs", Method = "AllIcons", Params = "[" + Q("/kprpc-fixtures/not-open.kdbx") + "]", Features = Refs, Vaults = new[] { "main" }, Note = "Unknown database: null result (S7)" });

            // --- FindEntries matrix (main vault) ------------------------------------------------
            var m = new[] { "main" };
            cases.Add(FindCase("find-01-exact-query-full", new[] { PrExact }, true, m, BaseFeatures, "Exact URL including query, requireFullUrlMatches=true"));
            cases.Add(FindCase("find-02-exact-query-partial", new[] { PrExact }, false, m, BaseFeatures, "Exact URL including query, requireFullUrlMatches=false"));
            cases.Add(FindCase("find-03-no-query-full", new[] { PrNoQuery }, true, m, BaseFeatures, "Same URL without query, full match required"));
            cases.Add(FindCase("find-04-no-query-partial", new[] { PrNoQuery }, false, m, BaseFeatures, "Same URL without query, partial match allowed"));
            cases.Add(FindCase("find-05-other-path-full", new[] { PrPath }, true, m, BaseFeatures, "Different path on the same host, full match required"));
            cases.Add(FindCase("find-06-other-path-partial", new[] { PrPath }, false, m, BaseFeatures, "Different path on the same host, partial match allowed"));
            cases.Add(FindCase("find-07-other-port-full", new[] { PrPort }, true, m, BaseFeatures, "Different port, full match required"));
            cases.Add(FindCase("find-08-other-port-partial", new[] { PrPort }, false, m, BaseFeatures, "Different port, partial match allowed"));
            cases.Add(FindCase("find-09-subdomain-partial", new[] { PrSub }, false, m, BaseFeatures, "Subdomain of a stored host, partial match allowed"));
            cases.Add(FindCase("find-10-subdomain-full", new[] { PrSub }, true, m, BaseFeatures, "Subdomain of a stored host, full match required"));
            cases.Add(FindCase("find-11-registrable-partial", new[] { PrRegistrable }, false, m, BaseFeatures, "Registrable domain only (other.example.com vs www.example.com), partial"));
            cases.Add(FindCase("find-12-registrable-full", new[] { PrRegistrable }, true, m, BaseFeatures, "Registrable domain only, full match required"));
            cases.Add(FindCase("find-13-ip-exact", new[] { PrIp }, false, m, BaseFeatures, "IPv4 literal URL equal to a stored one"));
            cases.Add(FindCase("find-14-ip-other", new[] { PrIp2 }, false, m, BaseFeatures, "Different IPv4 literal"));
            cases.Add(FindCase("find-15-file-url-exact", new[] { PrFile }, false, m, BaseFeatures, "file:// URL equal to a stored one"));
            cases.Add(FindCase("find-16-file-url-other", new[] { PrFileOther }, false, m, BaseFeatures, "Other file:// URL"));
            cases.Add(FindCase("find-17-data-url-dropped", new[] { PrData, PrExact }, false, m, BaseFeatures, "data: URL is dropped; the second URL still searches"));
            cases.Add(FindCase("find-18-idn-unicode", new[] { PrIdnUnicode }, false, m, BaseFeatures, "IDN host in Unicode form"));
            cases.Add(FindCase("find-19-idn-punycode", new[] { PrIdnPuny }, false, m, BaseFeatures, "IDN host in punycode form"));
            cases.Add(FindCase("find-20-regex-include-match", new[] { PrRegexIn }, false, m, BaseFeatures, "Matches RegExUrls on an entry whose URL is unrelated"));
            cases.Add(FindCase("find-21-regex-include-miss", new[] { PrRegexOut }, false, m, BaseFeatures, "Does not match the RegExUrls pattern"));
            cases.Add(FindCase("find-22-exclusion-allowed", new[] { PrExclOk }, false, m, BaseFeatures, "Entry matches and no block list applies"));
            cases.Add(FindCase("find-23-exclusion-regex", new[] { PrExclRegex }, false, m, BaseFeatures, "Matches by domain but RegExBlockedUrls removes it"));
            cases.Add(FindCase("find-24-exclusion-blocked-url", new[] { PrExclBlocked }, false, m, BaseFeatures, "Matches by domain but BlockedUrls (substring) removes it"));
            cases.Add(FindCase("find-25-username-filter-match", new[] { PrRegistrable }, false, m, BaseFeatures, "Username filter that matches Basic login's user", "alice"));
            cases.Add(FindCase("find-26-username-filter-miss", new[] { PrRegistrable }, false, m, BaseFeatures, "Username filter that matches nothing", "nobody"));
            cases.Add(FindCase("find-27-uuid-v2-all", new string[0], false, m, BaseFeatures, "Lookup by uniqueId of the v2 all-properties entry", uuid: EntryUuidByLabel["E-v2-all"]));
            cases.Add(FindCase("find-28-uuid-hidden", new string[0], false, m, BaseFeatures, "Lookup by uniqueId of a Hide-matcher entry returns nothing", uuid: EntryUuidByLabel["E-hidden"]));
            cases.Add(FindCase("find-29-freetext-username", new string[0], false, m, BaseFeatures, "Free text matching a username", freeText: "alice"));
            cases.Add(FindCase("find-30-freetext-hidden-title", new string[0], false, m, BaseFeatures, "Free text matching only a hidden entry's title returns nothing", freeText: "Hidden entry"));
            cases.Add(FindCase("find-31-client-matchers-exact", new[] { PrExact }, false, m, Matchers, "ENTRY_CLIENT_MATCHERS: matcherConfigs included on full details"));
            cases.Add(FindCase("find-32-refs-client-matchers-regisrable", new[] { PrRegistrable }, false, m, RefsMatchers, "ICON_REFERENCES + ENTRY_CLIENT_MATCHERS"));
            cases.Add(FindCase("find-33-icon-refs-path", new[] { PrPath }, false, m, Refs, "ICON_REFERENCES: icon index and refId instead of base64"));
            cases.Add(FindCase("find-34-freetext-client-matchers", new string[0], false, m, Matchers, "Free text with ENTRY_CLIENT_MATCHERS", freeText: "Basic"));
            cases.Add(FindCase("find-35-uuid-client-matchers", new string[0], false, m, Matchers, "UUID lookup with ENTRY_CLIENT_MATCHERS", uuid: EntryUuidByLabel["E-v2-all"]));
            cases.Add(FindCase("find-36-uuid-v1-only", new string[0], false, m, BaseFeatures, "UUID lookup of a v1-config entry (converted to v2 on read)", uuid: EntryUuidByLabel["E-v1"]));
            cases.Add(FindCase("find-37-uuid-no-config", new string[0], false, m, BaseFeatures, "UUID lookup of an entry with no Kee configuration", uuid: EntryUuidByLabel["E-basic"]));
            cases.Add(FindCase("find-38-uuid-expiring", new string[0], false, m, BaseFeatures, "UUID lookup of an expiring entry (expiryTime)", uuid: EntryUuidByLabel["E-expiring"]));
            cases.Add(FindCase("find-39-uuid-placeholders", new string[0], false, m, BaseFeatures, "UUID lookup of placeholder credentials: resolved vs raw values", uuid: EntryUuidByLabel["E-placeholder"]));
            cases.Add(FindCase("find-40-uuid-multipage", new string[0], false, m, BaseFeatures, "UUID lookup of a multi-page entry", uuid: EntryUuidByLabel["E-multipage"]));
            cases.Add(FindCase("find-41-two-urls-regex-and-exact", new[] { PrRegexIn, PrExact }, false, m, BaseFeatures, "Two URLs: regex match and exact match together"));
            cases.Add(FindCase("find-42-http-vs-https", new[] { PrHttp }, false, m, BaseFeatures, "Protocol is ignored: http URL against https entry"));
            cases.Add(FindCase("find-43-uuid-of-custom-icon", new string[0], false, m, Refs, "UUID lookup of entry with a custom icon, icon refs", uuid: EntryUuidByLabel["E-custom-icon"]));
            cases.Add(FindCase("find-44-recycle-bin-uuid", new string[0], false, m, BaseFeatures, "UUID lookup of an entry in the recycle bin still returns it (lookup does not filter the bin)", uuid: EntryUuidByLabel["E-recycle"]));
            cases.Add(FindCase("find-45-recycle-bin-url", new[] { "https://trash.example.com/" }, false, m, BaseFeatures, "URL match on an entry in the recycle bin is excluded"));
            cases.Add(FindCase("find-47-freetext-no-url", new string[0], false, m, BaseFeatures, "Free text finds an entry with no URL (urlRequired applies to child lists, not to free-text search)", freeText: "nourl-user"));
            cases.Add(FindCase("find-46-domain-root-full", new[] { PrDomainRoot }, true, m, BaseFeatures, "Exact URL of a plain entry, full match"));

            // --- FindEntries matrix (overrides vault, and both databases) -----------------------
            var ov = new[] { "overrides" };
            cases.Add(FindCase("find-ov-01-exact-override-subpath", new[] { PrOrgExact }, false, ov, BaseFeatures, "Domain overridden to Exact: other path does not match"));
            cases.Add(FindCase("find-ov-02-exact-override-root", new[] { PrOrgExactRoot }, false, ov, BaseFeatures, "Domain overridden to Exact: identical URL matches"));
            cases.Add(FindCase("find-ov-03-hostname-override-same-host", new[] { PrNetHost }, false, ov, BaseFeatures, "Domain overridden to Hostname: same host other path matches partially"));
            cases.Add(FindCase("find-ov-04-hostname-override-other-host", new[] { PrNetOther }, false, ov, BaseFeatures, "Domain overridden to Hostname: other subdomain does not match"));
            cases.Add(FindCase("find-ov-05-uuid-placeholder-enabled", new string[0], false, ov, BaseFeatures, "UUID lookup of placeholder entry (database default Enabled)", uuid: EntryUuidByLabel["O-ph"]));
            cases.Add(FindCase("find-ov-06-uuid-placeholder-field-disabled", new string[0], false, ov, BaseFeatures, "UUID lookup of entry whose username field is Disabled", uuid: EntryUuidByLabel["O-v2-disabled"]));
            cases.Add(FindCase("find-ov-07-freetext-username", new string[0], false, ov, BaseFeatures, "Free text by username", freeText: "org-user"));
            cases.Add(FindCase("find-ov-08-domain-default-root", new[] { PrDomainRoot }, true, ov, BaseFeatures, "Not overridden domain, full match"));
            cases.Add(FindCase("find-ov-09-domain-default-subpath", new[] { PrDomainRoot + "x" }, false, ov, BaseFeatures, "Not overridden domain, other path, partial"));
            cases.Add(FindCase("find-both-01-urls-all-open", new[] { PrDomainRoot }, false, new[] { "main", "overrides" }, BaseFeatures, "Both databases open, no dbFileName: results from both"));
            cases.Add(FindCase("find-both-02-urls-db-selected", new[] { PrDomainRoot }, false, new[] { "main", "overrides" }, BaseFeatures, "Both open, dbFileName selects the overrides vault", db: ovPath));

            // --- Password leak status (HIBP Offline Check status field), leakstatus vault -----------
            var lk = new[] { "leakstatus" };
            cases.Add(FindCase("find-48-uuid-leak-pwned-count", new string[0], false, lk, BaseFeatures, "UUID lookup: status 'Pwned (password count: 42)' gives passwordLeaked true and passwordLeakCount 42", uuid: EntryUuidByLabel["L-pwned-count"]));
            cases.Add(FindCase("find-49-uuid-leak-pwned", new string[0], false, lk, BaseFeatures, "UUID lookup: status 'Pwned' gives passwordLeaked true and no count", uuid: EntryUuidByLabel["L-pwned"]));
            cases.Add(FindCase("find-50-uuid-leak-secure", new string[0], false, lk, BaseFeatures, "UUID lookup: status 'Secure' gives passwordLeaked false", uuid: EntryUuidByLabel["L-secure"]));
            cases.Add(FindCase("find-51-uuid-leak-excluded", new string[0], false, lk, BaseFeatures, "UUID lookup: status 'Excluded' is not a status the DTO reports: neither member", uuid: EntryUuidByLabel["L-excluded"]));
            cases.Add(FindCase("find-52-uuid-leak-absent", new string[0], false, lk, BaseFeatures, "UUID lookup: no status field: neither member", uuid: EntryUuidByLabel["L-absent"]));
            cases.Add(FindCase("find-53-uuid-leak-pwned-other-case", new string[0], false, lk, BaseFeatures, "UUID lookup: status 'PWNED (password count: 7)' (case-insensitive)", uuid: EntryUuidByLabel["L-pwned-upper"]));
            cases.Add(FindCase("find-54-uuid-leak-text-after-pwned", new string[0], false, lk, BaseFeatures, "UUID lookup: status 'Pwnedxyz' is not a pwned status", uuid: EntryUuidByLabel["L-pwned-garbage"]));
            cases.Add(FindCase("find-55-uuid-leak-count-too-large", new string[0], false, lk, BaseFeatures, "UUID lookup: status with a count that does not fit in an int: passwordLeaked true, no count", uuid: EntryUuidByLabel["L-pwned-huge"]));
            cases.Add(FindCase("find-56-uuid-leak-unrecognised-suffix", new string[0], false, lk, BaseFeatures, "UUID lookup: status 'Pwned (seen often)': passwordLeaked true, no count", uuid: EntryUuidByLabel["L-pwned-odd-suffix"]));
            cases.Add(new Case { Id = "alldatabases-light-inline-icons-leakstatus", Method = "AllDatabases", Params = "[false]", Features = BaseFeatures, Vaults = lk, Note = "Light entries carry passwordLeaked and passwordLeakCount too" });
            cases.Add(new Case { Id = "alldatabases-full-inline-icons-leakstatus", Method = "AllDatabases", Params = "[true]", Features = BaseFeatures, Vaults = lk, Note = "Full entries in a listing carry passwordLeaked and passwordLeakCount too" });

            // --- AddEntry -----------------------------------------------------------------------
            cases.Add(new Case
            {
                Id = "addentry-01-level2-fields-behaviour-icon-index",
                Method = "AddEntry",
                Params = "[" + AddEntryJson("Added: fields, behaviour, auth, icon index",
                    "https://added.example.com/login", "\"behaviour\":\"AlwaysAutoFill\",\"authenticationMethods\":[\"password\"],\"icon\":{\"index\":\"7\"}", FieldsJson("add1")) +
                    "," + Q(GroupUuidByLabel["g-level2"]) + ",\"\"]",
                Features = BaseFeatures,
                Vaults = m,
                Write = true,
                Note = "New entry in Level 2 with fields, behaviour, authenticationMethods and icon index 7"
            });
            cases.Add(new Case
            {
                Id = "addentry-02-no-parent-standard-icon-base64",
                Method = "AddEntry",
                Params = "[" + AddEntryJson("Added: no parent, standard icon by base64",
                    "https://noparent.example.com/", "\"icon\":{\"base64\":\"STD9\"}", "") + ",null,\"\"]",
                Features = BaseFeatures,
                Vaults = m,
                Write = true,
                Note = "No parentUuid: root group. Icon given as the standard icon's base64 (matches STD9 index 9). No behaviour/authMethods: left at defaults"
            });
            cases.Add(new Case
            {
                Id = "addentry-03-level1-custom-icon-base64",
                Method = "AddEntry",
                Params = "[" + AddEntryJson("Added: custom icon by base64",
                    "https://customicon.example.com/", "\"icon\":{\"base64\":" + Q(Convert.ToBase64String(CustomIcon3Png)) + "}", "") + "," + Q(GroupUuidByLabel["g-level2"]) + ",\"\"]",
                Features = BaseFeatures,
                Vaults = m,
                Write = true,
                Note = "Incoming PNG is converted and added as a new custom icon with a random uuid"
            });
            cases.Add(new Case
            {
                Id = "addentry-04-icon-refs-custom-refid",
                Method = "AddEntry",
                Params = "[" + AddEntryJson("Added: custom icon by refId",
                    "https://refid.example.com/", "\"icon\":{\"refId\":" + Q(Hex(U("icon-1"))) + "}", "") + "," + Q(GroupUuidByLabel["g-plain"]) + ",\"\"]",
                Features = Refs,
                Vaults = m,
                Write = true,
                Note = "ICON_REFERENCES: icon refId of fixture custom icon 1 (no new icon is created)"
            });
            cases.Add(new Case
            {
                Id = "addentry-05-null-uuids-and-top-level-hide-matcher",
                Method = "AddEntry",
                Params = "[" + AddEntryJson("Added: null field uuid and null matcherConfigs",
                    "https://nulluuid.example.com/", "\"matcherConfigs\":[{\"matcherType\":\"Hide\"}]", NullUuidFieldsJson()) + "," + Q(GroupUuidByLabel["g-level2"]) + ",\"\"]",
                Features = BaseFeatures,
                Vaults = m,
                Write = true,
                Note = "Field uuid null (generated), fieldMatcherConfigs null, and a top-level Hide matcher (not persisted: setPwEntryFromEntry2 ignores Entry2.MatcherConfigs)"
            });
            cases.Add(new Case
            {
                Id = "addentry-06-other-database-by-filename",
                Method = "AddEntry",
                Params = "[" + AddEntryJson("Added to the overrides vault",
                    "https://ovadded.example.com/", "\"icon\":{\"index\":\"12\"}", FieldsJson("add6")) + ",null," + Q(ovPath) + "]",
                Features = BaseFeatures,
                Vaults = new[] { "main", "overrides" },
                Write = true,
                Note = "Both open, active is main; dbFileName selects overrides; no parent so it goes to that database's root"
            });

            // Expiry write (EntryExpiry.ParseDtoValue / ApplyToEntry): absent or null = unchanged, "" = clear, ISO 8601 UTC = set,
            // anything else is an ArgumentException raised before anything is created.
            cases.Add(AddExpiryCase("addentry-07-expiry-set", "Added: expiry set", "https://expiry-set.example.com/", "\"expiryTime\":\"2031-05-06T07:08:09Z\"",
                "expiryTime is an ISO 8601 UTC time: the new entry expires then (Expires true)"));
            cases.Add(AddExpiryCase("addentry-08-expiry-empty", "Added: expiry empty", "https://expiry-empty.example.com/", "\"expiryTime\":\"\"",
                "expiryTime is the empty string: clear, so the new entry does not expire"));
            cases.Add(AddExpiryCase("addentry-09-expiry-absent", "Added: no expiryTime member", "https://expiry-absent.example.com/", "",
                "No expiryTime member: unchanged, so the new entry does not expire"));
            cases.Add(AddExpiryCase("addentry-10-expiry-malformed", "Added: expiry malformed", "https://expiry-bad.example.com/", "\"expiryTime\":\"tomorrow\"",
                "Malformed expiryTime: ArgumentException error reply and no entry is added"));
            cases.Add(AddExpiryCase("addentry-11-expiry-offset", "Added: expiry with offset", "https://expiry-offset.example.com/", "\"expiryTime\":\"2031-05-06T07:08:09+01:00\"",
                "expiryTime with a UTC offset instead of Z is malformed: error reply and no entry is added"));
            cases.Add(AddExpiryCase("addentry-12-expiry-null", "Added: expiry null", "https://expiry-null.example.com/", "\"expiryTime\":null",
                "expiryTime null is the same as absent: the new entry does not expire"));

            // --- UpdateEntry ------------------------------------------------------------------
            string newUrls = "\"urls\":[\"https://new.example.com/x\",\"https://alt.example.com/login\"]";
            for (int mode = 1; mode <= 5; mode++)
            {
                cases.Add(new Case
                {
                    Id = "updateentry-0" + mode + "-urlmerge-" + mode,
                    Method = "UpdateEntry",
                    Params = "[" + UpdateEntryJson("Updated v2 all-properties", newUrls, FieldsJson("upd" + mode)) + "," +
                             Q(EntryUuidByLabel["E-v2-all"]) + "," + mode + ",\"" + mainPath + "\"]",
                    Features = BaseFeatures,
                    Vaults = m,
                    Write = true,
                    Target = "E-v2-all",
                    Note = "urlMergeMode " + mode + " (destination primary app.example.com/signin?tenant=1, alts alt.example.com/login and alt2.example.com:444)"
                });
            }
            cases.Add(new Case
            {
                Id = "updateentry-06-placeholder-kept",
                Method = "UpdateEntry",
                Params = "[" + UpdateEntryJson("Same username and password as the resolved placeholders", "\"urls\":[\"https://ph.example.com/\"]",
                    "{\"uuid\":" + Q(FU("ph-user")) + ",\"name\":\"Login\",\"valuePath\":\"UserName\",\"value\":\"alice\",\"page\":1,\"type\":\"Text\",\"placeholderHandling\":\"Enabled\"}," +
                    "{\"uuid\":" + Q(FU("ph-pass")) + ",\"name\":\"Password\",\"valuePath\":\"Password\",\"value\":\"alice-pass-1\",\"page\":1,\"type\":\"Password\"}") + "," +
                    Q(EntryUuidByLabel["E-placeholder"]) + ",4,\"" + mainPath + "\"]",
                Features = BaseFeatures,
                Vaults = m,
                Write = true,
                Target = "E-placeholder",
                Note = "Incoming username and password equal the resolved text of the stored {REF:...} placeholders: raw placeholders and their protection are kept"
            });
            cases.Add(new Case
            {
                Id = "updateentry-07-placeholder-replaced",
                Method = "UpdateEntry",
                Params = "[" + UpdateEntryJson("New username and password", "\"urls\":[\"https://ph.example.com/\"]",
                    "{\"uuid\":" + Q(FU("ph-user")) + ",\"name\":\"Login\",\"valuePath\":\"UserName\",\"value\":\"newuser\",\"page\":1,\"type\":\"Text\",\"placeholderHandling\":\"Enabled\"}," +
                    "{\"uuid\":" + Q(FU("ph-pass")) + ",\"name\":\"Password\",\"valuePath\":\"Password\",\"value\":\"new-pass\",\"page\":1,\"type\":\"Password\"}") + "," +
                    Q(EntryUuidByLabel["E-placeholder"]) + ",4,\"" + mainPath + "\"]",
                Features = BaseFeatures,
                Vaults = m,
                Write = true,
                Target = "E-placeholder",
                Note = "Genuinely new username and password replace the placeholders"
            });
            cases.Add(new Case
            {
                Id = "updateentry-08-changed-fields",
                Method = "UpdateEntry",
                Params = "[" + UpdateEntryJson("Changed fields", "\"urls\":[\"https://app.example.com/signin?tenant=1\"]",
                    "{\"uuid\":" + Q(FU("chg-user")) + ",\"name\":\"Login\",\"valuePath\":\"UserName\",\"value\":\"app-user\",\"page\":1,\"type\":\"Text\",\"placeholderHandling\":\"Default\"," +
                    "\"matcherConfigs\":[{\"matcherType\":\"Custom\",\"customMatcher\":{\"ids\":[\"new-user-id\"],\"names\":[\"newuser\"],\"types\":[\"text\"]}}]}," +
                    "{\"uuid\":" + Q(FU("chg-acct")) + ",\"name\":\"Account number\",\"valuePath\":\".\",\"value\":\"ACC-999\",\"page\":1,\"type\":\"Text\"}") + "," +
                    Q(EntryUuidByLabel["E-v2-all"]) + ",4,\"" + mainPath + "\"]",
                Features = BaseFeatures,
                Vaults = m,
                Write = true,
                Target = "E-v2-all",
                Note = "Two fields only: username matcher ids changed, all other fields removed (MergeEntries replaces the field list)"
            });
            cases.Add(new Case
            {
                Id = "updateentry-09-v1-migration",
                Method = "UpdateEntry",
                Params = "[" + UpdateEntryJson("Migrated from v1", "\"urls\":[\"https://v1.example.com/login\"]", FieldsJson("v1mig")) + "," +
                         Q(EntryUuidByLabel["E-v1"]) + ",4,\"" + mainPath + "\"]",
                Features = BaseFeatures,
                Vaults = m,
                Write = true,
                Target = "E-v1",
                Note = "Entry with only a v1 KPRPC JSON string: the write creates a v2 KPRPC JSON custom data and leaves the v1 string in place"
            });
            cases.Add(new Case
            {
                Id = "updateentry-10-icon-change",
                Method = "UpdateEntry",
                Params = "[" + UpdateEntryJson("Standard icon change", "\"urls\":[\"https://icon.example.com/\"]", "", "\"icon\":{\"index\":\"12\"}") + "," +
                         Q(EntryUuidByLabel["E-icon7"]) + ",4,\"" + mainPath + "\"]",
                Features = BaseFeatures,
                Vaults = m,
                Write = true,
                Target = "E-icon7",
                Note = "Icon index 7 changed to index 12"
            });
            // The entry "Expiring entry" expires at 2030-01-02T03:04:05Z. MergeEntries takes the history backup before the expiry
            // is applied, so the newest history item keeps that expiry.
            cases.Add(UpdateExpiryCase("updateentry-11-expiry-absent", "",
                "No expiryTime member: the expiry is unchanged"));
            cases.Add(UpdateExpiryCase("updateentry-12-expiry-cleared", "\"expiryTime\":\"\"",
                "expiryTime is the empty string: the entry no longer expires"));
            cases.Add(UpdateExpiryCase("updateentry-13-expiry-changed", "\"expiryTime\":\"2032-07-08T09:10:11Z\"",
                "expiryTime is a new ISO 8601 UTC time: the entry expires then"));
            cases.Add(UpdateExpiryCase("updateentry-14-expiry-fraction", "\"expiryTime\":\"2032-07-08T09:10:11.1234567Z\"",
                "expiryTime with a fraction of a second is accepted (up to seven digits); the reply shows whole seconds"));
            cases.Add(UpdateExpiryCase("updateentry-15-expiry-malformed", "\"expiryTime\":\"2032-07-08 09:10:11\"",
                "Malformed expiryTime: ArgumentException error reply and the entry is not changed (no history item)"));
            cases.Add(UpdateExpiryCase("updateentry-16-expiry-null", "\"expiryTime\":null",
                "expiryTime null is the same as absent: the expiry is unchanged"));

            // A request with no usable icon leaves the stored icon alone (setPwEntryFromEntry2 reports whether an icon was
            // applied; UpdateEntry then gives MergeEntries the stored icon to copy). Entries whose icon is not the default.
            cases.Add(new Case
            {
                Id = "updateentry-17-icon-absent-standard-kept",
                Method = "UpdateEntry",
                Params = "[" + UpdateEntryJson("Standard icon entry, no icon sent", "\"urls\":[\"https://icon.example.com/\"]", "") + "," +
                         Q(EntryUuidByLabel["E-icon7"]) + ",4,\"" + mainPath + "\"]",
                Features = BaseFeatures,
                Vaults = m,
                Write = true,
                Target = "E-icon7",
                Note = "No icon member: the entry keeps its standard icon 7 (it is not reset to the default)"
            });
            cases.Add(new Case
            {
                Id = "updateentry-18-icon-absent-custom-kept",
                Method = "UpdateEntry",
                Params = "[" + UpdateEntryJson("Custom icon entry, no icon sent", "\"urls\":[\"https://icons.example.com/\"]", "") + "," +
                         Q(EntryUuidByLabel["E-custom-icon"]) + ",4,\"" + mainPath + "\"]",
                Features = Refs,
                Vaults = m,
                Write = true,
                Target = "E-custom-icon",
                Note = "ICON_REFERENCES, no icon member: the entry keeps its custom icon 1"
            });
            cases.Add(new Case
            {
                Id = "updateentry-19-icon-explicit-default",
                Method = "UpdateEntry",
                Params = "[" + UpdateEntryJson("Standard icon reset to the default", "\"urls\":[\"https://icon.example.com/\"]", "", "\"icon\":{\"index\":\"0\"}") + "," +
                         Q(EntryUuidByLabel["E-icon7"]) + ",4,\"" + mainPath + "\"]",
                Features = BaseFeatures,
                Vaults = m,
                Write = true,
                Target = "E-icon7",
                Note = "An explicit icon index 0 does reset the icon (the way a client asks for the default icon)"
            });

            // --- GeneratePasswordFromProfile ---------------------------------------------------
            // Errors are ArgumentExceptions raised while the profile is validated, so they are deterministic. The one
            // successful case is random; the harness records a summary instead (see RedactGenerated).
            const string genAz = "abcdefghijklmnopqrstuvwxyz";
            const string genUp = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";
            const string genDigits = "0123456789";
            cases.Add(GenerateCase("genprofile-01-null-profile", "null", "A null profile is an ArgumentException"));
            cases.Add(GenerateCase("genprofile-02-length-zero", GenProfile(0, genAz), "Length 0 is below the minimum of 1"));
            cases.Add(GenerateCase("genprofile-03-length-too-long", GenProfile(257, genAz), "Length 257 is above the maximum of 256"));
            cases.Add(GenerateCase("genprofile-04-length-negative", GenProfile(-5, genAz), "A negative length is out of range"));
            cases.Add(GenerateCase("genprofile-05-allowed-empty", GenProfile(8, ""), "Empty allowedChars"));
            cases.Add(GenerateCase("genprofile-06-allowed-control-char", GenProfile(8, "abc\u0007def"), "A control character in allowedChars"));
            cases.Add(GenerateCase("genprofile-07-allowed-outside-bmp", GenProfile(8, "abc\U0001F600def"), "A character outside the Basic Multilingual Plane in allowedChars"));
            cases.Add(GenerateCase("genprofile-08-lookalike-leaves-nothing", GenProfile(8, "O0Il1|", excludeLookAlike: true), "allowedChars made only of look-alike characters with excludeLookAlike set"));
            cases.Add(GenerateCase("genprofile-09-required-set-empty-string", GenProfile(8, genAz, new[] { "" }), "A requiredCharSets entry that is the empty string"));
            cases.Add(GenerateCase("genprofile-10-required-set-not-allowed", GenProfile(8, genAz, new[] { genDigits }), "A requiredCharSets entry with no allowed characters"));
            cases.Add(GenerateCase("genprofile-11-required-set-lookalike-only", GenProfile(8, genAz + "0", new[] { "0" }, excludeLookAlike: true), "A requiredCharSets entry that is empty once look-alike characters are excluded"));
            cases.Add(GenerateCase("genprofile-12-more-required-sets-than-length", GenProfile(2, genAz + genUp + genDigits, new[] { genAz, genUp, genDigits }), "Three required sets and a length of two"));
            cases.Add(GenerateCase("genprofile-13-no-repeat-too-few-characters", GenProfile(5, "abc", noRepeat: true), "noRepeatingCharacters with a length greater than the number of distinct allowed characters"));
            cases.Add(GenerateCase("genprofile-14-no-repeat-shared-character", GenProfile(4, "abcd", new[] { "a", "a" }, noRepeat: true), "noRepeatingCharacters with two required sets that can only be satisfied by the same character"));
            cases.Add(GenerateCase("genprofile-15-max-repeats-negative", GenProfile(8, genAz, maxRun: -1), "A negative maxConsecutiveRepeats"));
            cases.Add(GenerateCase("genprofile-16-max-repeats-one-character", GenProfile(6, "a", maxRun: 2), "maxConsecutiveRepeats that a single allowed character cannot satisfy"));
            var generated = GenerateCase("genprofile-17-valid-profile", GenProfile(20, genUp + genAz + genDigits + "!@#", new[] { genUp, genDigits, "!@#" }, maxRun: 1, excludeLookAlike: true),
                "A valid profile: success, a 20 character password with one character from each required set, no run of identical characters and no look-alike characters (the value is not recorded)");
            generated.Generated = new GeneratedCheck
            {
                Length = 20,
                Allowed = (genUp + genAz + genDigits + "!@#"),
                Required = new[] { genUp, genDigits, "!@#" },
                MaxRun = 1,
                ExcludeLookAlike = true
            };
            cases.Add(generated);
            return cases;
        }

        static Case GenerateCase(string id, string profileJson, string note)
        {
            return new Case
            {
                Id = id,
                Method = "GeneratePasswordFromProfile",
                Params = "[" + profileJson + "," + Q("https://generated.example.com/") + "]",
                Features = BaseFeatures,
                Vaults = new[] { "main" },
                Note = note
            };
        }

        static string GenProfile(int length, string allowed, string[] required = null, int maxRun = 0, bool excludeLookAlike = false, bool noRepeat = false)
        {
            return "{\"length\":" + length.ToString(CultureInfo.InvariantCulture) + ",\"allowedChars\":" + Q(allowed) +
                   (required != null ? ",\"requiredCharSets\":" + Arr(required) : "") +
                   ",\"maxConsecutiveRepeats\":" + maxRun.ToString(CultureInfo.InvariantCulture) +
                   ",\"excludeLookAlike\":" + (excludeLookAlike ? "true" : "false") +
                   ",\"noRepeatingCharacters\":" + (noRepeat ? "true" : "false") + "}";
        }

        static Case AddExpiryCase(string id, string title, string url, string expiryMember, string note)
        {
            return new Case
            {
                Id = id,
                Method = "AddEntry",
                Params = "[" + AddEntryJson(title, url, expiryMember, "") + "," + Q(GroupUuidByLabel["g-level2"]) + ",\"\"]",
                Features = BaseFeatures,
                Vaults = new[] { "main" },
                Write = true,
                Note = note
            };
        }

        static Case UpdateExpiryCase(string id, string expiryMember, string note)
        {
            return new Case
            {
                Id = id,
                Method = "UpdateEntry",
                Params = "[" + UpdateEntryJson("Expiring entry", "\"urls\":[\"https://expires.example.com/\"]", "", expiryMember) + "," +
                         Q(EntryUuidByLabel["E-expiring"]) + ",4,\"" + MainLogicalPath + "\"]",
                Features = BaseFeatures,
                Vaults = new[] { "main" },
                Write = true,
                Target = "E-expiring",
                Note = note
            };
        }

        static Case FindCase(string id, string[] urls, bool requireFull, string[] vaults, string[] features, string note,
            string username = "", string uuid = "", string db = "", string freeText = "")
        {
            return new Case
            {
                Id = id,
                Method = "FindEntries",
                Params = FindParams(urls, requireFull, uuid, db, freeText, username),
                Features = features,
                Vaults = vaults,
                Note = note
            };
        }

        static string FieldsJson(string tag)
        {
            return "{\"uuid\":" + Q(FU(tag + "-user")) + ",\"name\":\"Login\",\"valuePath\":\"UserName\",\"value\":\"added-user\",\"page\":1,\"type\":\"Text\"," +
                   "\"placeholderHandling\":\"Enabled\",\"matcherConfigs\":[{\"matcherType\":\"Custom\",\"weight\":2,\"actionOnMatch\":\"TotalMatch\"," +
                   "\"customMatcher\":{\"ids\":[\"login-id\"],\"names\":[\"login\"],\"types\":[\"text\"],\"labels\":[\"Login\"],\"matchLogic\":\"All\",\"minLength\":1,\"maxLength\":80}}]}," +
                   "{\"uuid\":" + Q(FU(tag + "-pass")) + ",\"name\":\"Password\",\"valuePath\":\"Password\",\"value\":\"added-pass\",\"page\":1,\"type\":\"Password\"," +
                   "\"placeholderHandling\":\"Disabled\"}," +
                   "{\"uuid\":" + Q(FU(tag + "-extra")) + ",\"name\":\"Extra\",\"valuePath\":\".\",\"value\":\"extra-value\",\"page\":2,\"type\":\"Otp\"," +
                   "\"placeholderHandling\":\"Enabled\",\"matcherConfigs\":[{\"matcherType\":\"Custom\",\"customMatcher\":{\"autocompleteValues\":[\"one-time-code\"]}}]}";
        }

        static string NullUuidFieldsJson()
        {
            return "{\"name\":\"Login\",\"valuePath\":\"UserName\",\"value\":\"nulluuid-user\",\"page\":1,\"type\":\"Text\"}," +
                   "{\"name\":\"Password\",\"valuePath\":\"Password\",\"value\":\"nulluuid-pass\",\"page\":1,\"type\":\"Password\",\"matcherConfigs\":null}";
        }

        static string AddEntryJson(string title, string url, string extra, string fields)
        {
            // fields may be empty (no fields member); extra is comma separated members (may be empty)
            var members = new List<string>();
            members.Add("\"title\":" + Q(title));
            members.Add("\"urls\":[" + Q(url) + "]");
            members.Add("\"realm\":null");
            if (!string.IsNullOrEmpty(extra)) members.Add(extra);
            if (!string.IsNullOrEmpty(fields)) members.Add("\"fields\":[" + fields + "]");
            return "{" + string.Join(",", members) + "}";
        }

        static string UpdateEntryJson(string title, string urlsMember, string fields, string extra = "")
        {
            var members = new List<string>();
            members.Add("\"title\":" + Q(title));
            members.Add(urlsMember);
            members.Add("\"realm\":null");
            if (!string.IsNullOrEmpty(extra)) members.Add(extra);
            if (!string.IsNullOrEmpty(fields)) members.Add("\"fields\":[" + fields + "]");
            return "{" + string.Join(",", members) + "}";
        }

        // ------------------------------------------------------------------------------------
        // Running cases
        // ------------------------------------------------------------------------------------

        sealed class Result
        {
            public Case Case;
            public string Golden;
            public string State;     // null for read cases
            public List<string> RandomValues;
            public List<string> StateNewEntries;
            public string Request;
            public string Summary;   // GeneratedCheck outcome as JSON text, otherwise null
        }

        static Result RunCase(Case c)
        {
            if (c.Passkey) return RunPasskeyCase(c);
            Session s = NewSession(c.Vaults);
            string request = Request(c.Method, c.Params);

            // Entries present before the call (for AddEntry capture)
            HarnessSeam.Deferred.Clear();
            var before = new HashSet<string>(AllEntries(s.Open.Values).Select(e => Hex(e.Uuid)));

            string response = Dispatch(s, c.Features, request);
            string summary = null;
            if (c.Generated != null) response = RedactGenerated(c, response, out summary);

            var explicitRandom = new List<string>();
            var parts = new List<string> { response };
            string statePart = null;
            var newEntryHexes = new List<string>();

            if (c.Write)
            {
                var stateEntries = new List<PwEntry>();
                if (c.Method == "AddEntry")
                {
                    foreach (PwEntry e in AllEntries(s.Open.Values))
                        if (!before.Contains(Hex(e.Uuid))) stateEntries.Add(e);
                }
                else
                {
                    PwEntry target = EntriesByLabelUuid(s.Open.Values, EntryUuidByLabel[c.Target]);
                    if (target != null) stateEntries.Add(target);
                }
                foreach (PwEntry e in stateEntries)
                {
                    newEntryHexes.Add(Hex(e.Uuid));
                    if (c.Method == "AddEntry") explicitRandom.Add(Hex(e.Uuid));
                }
                // The custom icon an AddEntry created (if any) is random too
                if (c.Method == "AddEntry")
                {
                    foreach (PwCustomIcon ci in s.Open.Values.SelectMany(d => d.CustomIcons))
                    {
                        if (ci.Uuid.Equals(U("icon-1")) || ci.Uuid.Equals(U("icon-2"))) continue;
                        explicitRandom.Add(Hex(ci.Uuid));
                    }
                }
                var stateStrings = stateEntries.Select(StateJson).ToArray();
                statePart = "[" + string.Join(",", stateStrings) + "]";
                parts.Add(statePart);
            }

            // Custom icons created by AddEntry appear in responses as refId or base64; their refId is hex
            List<string> randomValues;
            string[] norm = Normalise(parts.ToArray(), explicitRandom, out randomValues);

            var r = new Result
            {
                Case = c,
                Golden = norm[0],
                State = c.Write ? norm[1] : null,
                RandomValues = randomValues,
                Request = request,
                Summary = summary,
            };
            return r;
        }

        // ------------------------------------------------------------------------------------
        // Passkey cases
        // ------------------------------------------------------------------------------------

        // The attestation object's credential id and COSE public key are random (a new key pair and id). They are
        // replaced by zero bytes of the same length before the object is recorded, so the rest of it (the RP ID hash,
        // the flags, the sign count, the AAGUID, the lengths and the format) is compared byte for byte.
        // The COSE_Key of ES256 starts a5 01 02 03 26 20 01 21 58 20 and is 77 bytes long (x and y, 32 bytes each).
        static readonly byte[] CoseEs256Prefix = Hx("a5010203262001215820");
        const int CoseEs256Length = 77;

        static int IndexOfBytes(byte[] haystack, byte[] needle)
        {
            for (int i = 0; i + needle.Length <= haystack.Length; i++)
            {
                bool same = true;
                for (int k = 0; k < needle.Length && same; k++)
                    same = haystack[i + k] == needle[k];
                if (same) return i;
            }
            return -1;
        }

        static string NormaliseAttestation(string attestationB64, byte[] credentialId)
        {
            byte[] b = B64UrlDecode(attestationB64);
            int at = IndexOfBytes(b, credentialId);
            if (at < 0) throw new InvalidOperationException("the credential id is not in the attestation object");
            Array.Clear(b, at, credentialId.Length);
            int key = IndexOfBytes(b, CoseEs256Prefix);
            if (key < 0) throw new InvalidOperationException("the COSE key is not in the attestation object");
            Array.Clear(b, key, CoseEs256Length);
            return B64Url(b);
        }

        // The state of one passkey write: the entry as StateJson writes it, plus the group it is in (a passkey write can
        // move an entry, and the recycle bin is a group). A KEE_PASSKEY_SITE_UNKNOWN marker holds the time the write
        // happened, which is not repeatable, so its value is written as <time> (checked here to be an ISO 8601 UTC time).
        static readonly Regex SiteUnknownValue =
            new Regex(@"""KEE_PASSKEY_SITE_UNKNOWN"":\{""value"":""([^""]*)""", RegexOptions.CultureInvariant);
        static readonly Regex IsoUtc = new Regex(@"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$", RegexOptions.CultureInvariant);

        static string PasskeyStateJson(PwEntry e)
        {
            string s = StateJson(e);
            s = SiteUnknownValue.Replace(s, m =>
            {
                if (!IsoUtc.IsMatch(m.Groups[1].Value))
                    throw new InvalidOperationException("KEE_PASSKEY_SITE_UNKNOWN is not an ISO 8601 UTC time");
                return m.Value.Replace(m.Groups[1].Value, "<time>");
            });
            string group = e.ParentGroup == null ? "null" : Q(Hex(e.ParentGroup.Uuid));
            return s.Substring(0, s.Length - 1) + ",\"parentGroupUuid\":" + group + "}";
        }

        static Result RunPasskeyCase(Case c)
        {
            // The prior request runs in a session of its own, before the case's request, on the same replay cache
            if (c.PriorMethod != null)
            {
                Session prior = NewSession(c.Vaults);
                string priorReply = Dispatch(prior, c.Features, Request(c.PriorMethod, c.PriorParams));
                if (priorReply.Contains("\"error\""))
                    throw new InvalidOperationException(c.Id + ": the prior request failed: " + priorReply);
            }

            Session s = NewSession(c.Vaults);
            var before = new HashSet<string>(AllEntries(s.Open.Values).Select(e => Hex(e.Uuid)));
            string response = Dispatch(s, c.Features, Request(c.Method, c.Params));

            // A recorded outcome must be the one the case is for: a result, or the error code the case names. A setup
            // problem (for example a feature that is not offered) must stop the run, not become a golden.
            bool wantError = c.Id.Contains("-error-");
            if (response.Contains("\"error\"") != wantError)
                throw new InvalidOperationException(c.Id + ": expected " + (wantError ? "an error" : "a result") + ": " + response);
            string wantCode = c.Id == "passkey-14-error-bad-rpid" ? "PASSKEY_RPID_INVALID"
                : c.Id == "passkey-15-error-replayed-request-id" ? "PASSKEY_REPLAY"
                : c.Id == "passkey-16-error-unknown-credential" ? "PASSKEY_NOT_FOUND" : null;
            if (wantCode != null && !response.Contains(wantCode))
                throw new InvalidOperationException(c.Id + ": expected " + wantCode + ": " + response);

            var explicitRandom = new List<string>();
            if (c.Method == "CreatePasskey" && response.Contains("\"result\""))
            {
                var parsed = Jayrock.Json.Conversion.JsonConvert.Import(response) as Jayrock.Json.JsonObject;
                var result = (Jayrock.Json.JsonObject)parsed["result"];
                string credentialId = (string)result["credentialId"];
                string attestation = (string)result["attestationObject"];
                string entryUuid = (string)result["entryUuid"];
                response = response.Replace(attestation, NormaliseAttestation(attestation, B64UrlDecode(credentialId)));
                explicitRandom.Add(credentialId);
                // The uuid of a new entry is random; an existing entry's uuid is the one the request named (fixed)
                if (!before.Contains(entryUuid)) explicitRandom.Add(entryUuid);
                // The private key is new for every create, whether the entry is new or existing: its escaped text in the state
                PwEntry created = EntriesByLabelUuid(s.Open.Values, entryUuid);
                string pemJson = Q(created.Strings.ReadSafe("KPEX_PASSKEY_PRIVATE_KEY_PEM"));
                explicitRandom.Add(pemJson.Substring(1, pemJson.Length - 2));
            }

            string statePart = null;
            if (c.Write)
            {
                // The whole vault after the write: the entries that were there before, by uuid, then the new ones
                List<PwEntry> all = AllEntries(s.Open.Values);
                var existing = all.Where(e => before.Contains(Hex(e.Uuid))).OrderBy(e => Hex(e.Uuid), StringComparer.Ordinal);
                var added = all.Where(e => !before.Contains(Hex(e.Uuid)));
                statePart = "[" + string.Join(",", existing.Concat(added).Select(PasskeyStateJson)) + "]";
            }

            var parts = new List<string> { response };
            if (statePart != null) parts.Add(statePart);
            List<string> randomValues;
            string[] norm = Normalise(parts.ToArray(), explicitRandom, out randomValues);
            return new Result
            {
                Case = c,
                Golden = norm[0],
                State = statePart == null ? null : norm[1],
                RandomValues = randomValues,
                Request = Request(c.Method, c.Params),
                Summary = null
            };
        }

        // JSON object text from members written as "name":value
        static string Obj(params string[] members)
        {
            return "{" + string.Join(",", members) + "}";
        }

        static string Mem(string name, string jsonValue)
        {
            return Q(name) + ":" + jsonValue;
        }

        static string Str(string s)
        {
            return Q(s);
        }

        // A group or entry uuid of the passkeys vault (hex), as a JSON string
        static string UuidOf(string label)
        {
            return Q(GroupUuidByLabel.ContainsKey(label) ? GroupUuidByLabel[label] : EntryUuidByLabel[label]);
        }

        static readonly string PkChallenge = B64Url(Fill(0x40, 32));

        // GetPasskeyAssertion over the fixture passkey PK-fixed. With the vector's RP ID, origin and clientDataJSON the
        // signed data is the vector's signedData. The signature is RFC 6979 (deterministic), so the golden holds the
        // one KeePassRPC gives; it is not the vector's signatureDer, which node made with a random nonce. Its
        // verification with the vector's public key is checked by the Kee Vault 2 test.
        static string AssertionParams(int requestNumber, byte[] credentialId)
        {
            return "[" + Obj(
                Mem("requestId", Str(RequestId(requestNumber))),
                Mem("dbFileName", Str(PasskeysLogicalPath)),
                Mem("entryUuid", UuidOf("PK-fixed")),
                Mem("credentialId", Str(B64Url(credentialId))),
                Mem("rpId", Str("example.com")),
                Mem("origin", Str("https://login.example.com")),
                Mem("challenge", Str("FyxvmpMNFvzvTRzhJF_XqM93eyQY-DcC4Pq_bD4AetI")),
                Mem("clientDataJson", Str(ClientData("webauthn.get", "FyxvmpMNFvzvTRzhJF_XqM93eyQY-DcC4Pq_bD4AetI",
                    "https://login.example.com"))),
                Mem("uv", Str("preferred")),
                Mem("includeUserHandle", "true")) + "]";
        }

        static List<Case> BuildPasskeyCases()
        {
            var cases = new List<Case>();
            var vaults = new[] { "passkeys" };
            var features = new[] { "KPRPC_FEATURE_DTO_V2", "KPRPC_FEATURE_PASSKEYS" };
            string db = Str(PasskeysLogicalPath);
            string credA = B64Url(Fill(0xA0, 32));
            string credB = B64Url(Fill(0xB0, 32));
            string userHandle = B64Url(new byte[] { 1, 2, 3, 4 });
            string createOrigin = "https://create.example.com";

            Action<string, string, string, string, bool, string, string> add = (id, method, paramsJson, note, write, priorMethod, priorParams) =>
                cases.Add(new Case
                {
                    Id = id,
                    Method = method,
                    Params = paramsJson,
                    Features = features,
                    Vaults = vaults,
                    Write = write,
                    Passkey = true,
                    PriorMethod = priorMethod,
                    PriorParams = priorParams,
                    Note = note
                });

            add("passkey-01-capabilities", "GetPasskeyCapabilities", "[]",
                "GetPasskeyCapabilities: no parameters; user verification none, algorithms [-7]", false, null, null);
            add("passkey-02-find-rp-all", "FindPasskeys",
                "[" + Obj(Mem("rpId", Str("example.com")), Mem("origin", Str("https://example.com")), Mem("dbFileName", db)) + "]",
                "FindPasskeys with no credentialIds: every passkey for example.com in the vault (the site-unknown one is not listed); canCreate", false, null, null);
            add("passkey-03-find-credential-ids", "FindPasskeys",
                "[" + Obj(Mem("rpId", Str("example.com")), Mem("origin", Str("https://example.com")),
                    Mem("credentialIds", "[" + Str(credA) + "]"), Mem("dbFileName", Str(""))) + "]",
                "FindPasskeys with credentialIds: only the passkey with that credential id; dbFileName empty means every open database", false, null, null);
            add("passkey-04-find-rp-without-passkeys", "FindPasskeys",
                "[" + Obj(Mem("rpId", Str("nopasskey.example.org")), Mem("origin", Str("https://nopasskey.example.org")),
                    Mem("dbFileName", Str(""))) + "]",
                "FindPasskeys for an RP ID with no passkeys: an empty passkeys array and the database listed", false, null, null);

            add("passkey-05-create-new-entry", "CreatePasskey",
                "[" + Obj(Mem("requestId", Str(RequestId(5))), Mem("dbFileName", db),
                    Mem("parentGroupUuid", UuidOf("g-pk-passkeys")), Mem("rpId", Str("create.example.com")),
                    Mem("rpName", Str("Create Example")), Mem("userHandle", Str(B64Url(new byte[] { 21, 22, 23 }))),
                    Mem("userName", Str("new-user")), Mem("userDisplayName", Str("New User")),
                    Mem("origin", Str(createOrigin)), Mem("challenge", Str(PkChallenge)),
                    Mem("clientDataJson", Str(ClientData("webauthn.create", PkChallenge, createOrigin))),
                    Mem("excludeCredentialIds", "[]"), Mem("uv", Str("preferred"))) + "]",
                "CreatePasskey into a new entry in the Passkeys group; the random credential id, entry uuid, key and attestation key bytes are normalised",
                true, null, null);
            add("passkey-06-create-existing-entry", "CreatePasskey",
                "[" + Obj(Mem("requestId", Str(RequestId(6))), Mem("dbFileName", db),
                    Mem("existingEntryUuid", UuidOf("PK-E-plain")), Mem("rpId", Str("plain.example.com")),
                    Mem("rpName", Str("Plain")), Mem("userHandle", Str(userHandle)),
                    Mem("userName", Str("plain-user")), Mem("userDisplayName", Str("Plain User")),
                    Mem("origin", Str("https://plain.example.com")), Mem("challenge", Str(PkChallenge)),
                    Mem("clientDataJson", Str(ClientData("webauthn.create", PkChallenge, "https://plain.example.com"))),
                    Mem("uv", Str("preferred"))) + "]",
                "CreatePasskey into an existing entry without a passkey: the entry gets the passkey strings and the passkey method",
                true, null, null);
            add("passkey-07-create-no-group", "CreatePasskey",
                "[" + Obj(Mem("requestId", Str(RequestId(7))), Mem("dbFileName", db),
                    Mem("rpId", Str("nogroup.example.com")), Mem("rpName", Str("No Group")),
                    Mem("userHandle", Str(userHandle)), Mem("userName", Str("nogroup-user")),
                    Mem("userDisplayName", Str("No Group User")), Mem("origin", Str("https://nogroup.example.com")),
                    Mem("challenge", Str(PkChallenge)),
                    Mem("clientDataJson", Str(ClientData("webauthn.create", PkChallenge, "https://nogroup.example.com"))),
                    Mem("uv", Str("preferred"))) + "]",
                "CreatePasskey with no parentGroupUuid: KeePassRPC puts the entry in the root group (the Kee Vault 2 port uses its home group: documented difference, the state's parentGroupUuid is skipped there)",
                true, null, null);

            add("passkey-08-get-assertion-fixed-key", "GetPasskeyAssertion", AssertionParams(8, Fill(0xA0, 32)),
                "GetPasskeyAssertion over PK-fixed with the shared vector key: an RFC 6979 signature over the vector's signed data (verified with the vector key by the Dart test)",
                false, null, null);
            add("passkey-09-remove-passkey-mode", "RemovePasskey",
                "[" + Obj(Mem("requestId", Str(RequestId(9))), Mem("dbFileName", db), Mem("entryUuid", UuidOf("PK-fixed")),
                    Mem("credentialId", Str(credA)), Mem("mode", Str("passkey"))) + "]",
                "RemovePasskey mode passkey: the passkey strings go, the entry stays, the passkey method goes", true, null, null);
            add("passkey-10-remove-entry-mode", "RemovePasskey",
                "[" + Obj(Mem("requestId", Str(RequestId(10))), Mem("dbFileName", db), Mem("entryUuid", UuidOf("PK-fixed")),
                    Mem("credentialId", Str(credA)), Mem("mode", Str("entry"))) + "]",
                "RemovePasskey mode entry: the entry (whose methods are exactly passkey) moves to the recycle bin, with the removal marker",
                true, null, null);
            add("passkey-11-signal-unknown-credential", "SignalPasskeys",
                "[" + Obj(Mem("requestId", Str(RequestId(11))), Mem("rpId", Str("example.com")),
                    Mem("origin", Str("https://example.com")), Mem("kind", Str("unknownCredential")),
                    Mem("credentialId", Str(credA))) + "]",
                "SignalPasskeys unknownCredential: the site-unknown marker on the passkey with that id (the time is written as <time>)",
                true, null, null);
            add("passkey-12-signal-all-accepted", "SignalPasskeys",
                "[" + Obj(Mem("requestId", Str(RequestId(12))), Mem("rpId", Str("example.com")),
                    Mem("origin", Str("https://example.com")), Mem("kind", Str("allAcceptedCredentials")),
                    Mem("userHandle", Str(userHandle)), Mem("acceptedCredentialIds", "[" + Str(credB) + "]")) + "]",
                "SignalPasskeys allAcceptedCredentials: the user's passkeys the list leaves out are marked, the listed ones are unmarked",
                true, null, null);
            add("passkey-13-signal-current-user-details", "SignalPasskeys",
                "[" + Obj(Mem("requestId", Str(RequestId(13))), Mem("rpId", Str("example.com")),
                    Mem("origin", Str("https://example.com")), Mem("kind", Str("currentUserDetails")),
                    Mem("userHandle", Str(userHandle)), Mem("name", Str("Renamed User")),
                    Mem("displayName", Str("Renamed"))) + "]",
                "SignalPasskeys currentUserDetails: the user name of the passkeys with that user handle changes",
                true, null, null);

            add("passkey-14-error-bad-rpid", "FindPasskeys",
                "[" + Obj(Mem("rpId", Str("https://example.com")), Mem("origin", Str("https://example.com")),
                    Mem("dbFileName", db)) + "]",
                "An RP ID that is a URL, not a domain: PASSKEY_RPID_INVALID", false, null, null);
            add("passkey-15-error-replayed-request-id", "GetPasskeyAssertion", AssertionParams(15, Fill(0xA0, 32)),
                "The same requestId a second time (the first request, the prior, succeeds): PASSKEY_REPLAY",
                false, "GetPasskeyAssertion", AssertionParams(15, Fill(0xA0, 32)));
            add("passkey-16-error-unknown-credential", "GetPasskeyAssertion", AssertionParams(16, Fill(0xE0, 32)),
                "A credential id that the entry does not store: PASSKEY_NOT_FOUND", false, null, null);
            return cases;
        }

        // Replaces the generated password in a GeneratePasswordFromProfile response by a fixed text, after checking it
        // here against the rules of the request. Nothing about the password itself is kept except its length and which
        // rules it was checked against. Fails the run if the call did not succeed or the password breaks a rule.
        static string RedactGenerated(Case c, string response, out string summary)
        {
            var parsed = Jayrock.Json.Conversion.JsonConvert.Import(response) as Jayrock.Json.JsonObject;
            string password = parsed != null && parsed.Contains("result") ? parsed["result"] as string : null;
            if (password == null)
                throw new InvalidOperationException("Case " + c.Id + " did not return a password string");
            GeneratedCheck g = c.Generated;
            var rules = new List<string>();
            if (password.Length != g.Length) throw new InvalidOperationException("Case " + c.Id + ": wrong length");
            foreach (char ch in password)
                if (g.Allowed.IndexOf(ch) < 0) throw new InvalidOperationException("Case " + c.Id + ": character not allowed");
            rules.Add("allowedChars");
            if (g.Required.Length > 0)
            {
                foreach (string set in g.Required)
                    if (password.IndexOfAny(set.ToCharArray()) < 0)
                        throw new InvalidOperationException("Case " + c.Id + ": required set not represented");
                rules.Add("requiredCharSets");
            }
            if (g.MaxRun > 0)
            {
                int run = 0;
                for (int i = 0; i < password.Length; i++)
                {
                    run = i > 0 && password[i] == password[i - 1] ? run + 1 : 1;
                    if (run > g.MaxRun) throw new InvalidOperationException("Case " + c.Id + ": run too long");
                }
                rules.Add("maxConsecutiveRepeats");
            }
            if (g.ExcludeLookAlike)
            {
                if (password.IndexOfAny("O0Il1|".ToCharArray()) >= 0)
                    throw new InvalidOperationException("Case " + c.Id + ": look-alike character");
                rules.Add("excludeLookAlike");
            }
            if (g.NoRepeat)
            {
                if (password.Distinct().Count() != password.Length)
                    throw new InvalidOperationException("Case " + c.Id + ": repeated character");
                rules.Add("noRepeatingCharacters");
            }
            summary = "{\"type\":\"string\",\"length\":" + password.Length.ToString(CultureInfo.InvariantCulture) +
                ",\"satisfies\":" + JsonArrayOfStrings(rules) + "}";
            return "{\"id\":1,\"result\":\"<redacted: generated password>\"}";
        }

        static PwEntry EntriesByLabelUuid(IEnumerable<PwDatabase> dbs, string hex)
        {
            foreach (PwEntry e in AllEntries(dbs))
                if (Hex(e.Uuid) == hex) return e;
            return null;
        }

        // ------------------------------------------------------------------------------------
        // Output
        // ------------------------------------------------------------------------------------

        static void WriteText(string path, string text)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            File.WriteAllText(path, text, new UTF8Encoding(false));
        }

        static string Sha256Hex(byte[] bytes)
        {
            return BitConverter.ToString(SHA256.Create().ComputeHash(bytes)).Replace("-", "").ToLowerInvariant();
        }

        static void WriteFixtureReadme(string outDir, string[] formats)
        {
            var sb = new StringBuilder();
            sb.AppendLine("# KeePassRPC fixture vaults");
            sb.AppendLine();
            sb.AppendLine("Generated by `tool/kprpc_golden/run.sh` from `tool/kprpc_golden/Harness.cs`. Do not edit by hand.");
            sb.AppendLine();
            sb.AppendLine("- Master password: `" + Password + "` (constant `kprpcFixturePassword` in `test/kprpc/kprpc_fixtures.g.dart`).");
            sb.AppendLine("- Format: " + formats[0] + " (main), " + formats[1] + " (overrides), " + formats[2] + " (leakstatus) and " + formats[3] + " (passkeys), AES KDF with " + KdfRounds + " rounds (not Argon2), no key file.");
            sb.AppendLine("- Logical file paths used in the golden files: `" + MainLogicalPath + "`, `" + OverridesLogicalPath + "` and `" + LeakLogicalPath + "`.");
            sb.AppendLine("- Entry and group UUIDs are fixed: SHA-256 of the label `kprpc-fixture:<label>`, first 16 bytes, shown here in KeePass hex form.");
            sb.AppendLine("- The .kdbx bytes change on every regeneration (KeePassLib uses fresh random seeds and IVs). The logical content does not.");
            sb.AppendLine();
            sb.AppendLine("## Custom icons");
            sb.AppendLine();
            sb.AppendLine("| Name | UUID | Size | PNG SHA-256 |");
            sb.AppendLine("|---|---|---|---|");
            sb.AppendLine("| icon-1 | " + Hex(U("icon-1")) + " | 8x8 | " + Sha256Hex(CustomIcon1Png) + " |");
            sb.AppendLine("| icon-2 | " + Hex(U("icon-2")) + " | 16x16 | " + Sha256Hex(CustomIcon2Png) + " |");
            sb.AppendLine("| (incoming only, not stored) | - | 4x4 | " + Sha256Hex(CustomIcon3Png) + " |");
            sb.AppendLine();
            sb.AppendLine("Icon 1 is used by the entry \"Custom icon entry\"; icon 2 by the group \"Custom icons\". The recycle bin group is \"Recycle Bin\" (set as the database recycle bin).");
            sb.AppendLine();
            sb.AppendLine("## Entries");
            sb.AppendLine();
            sb.AppendLine("| Vault | Group | Title | UUID | What it tests |");
            sb.AppendLine("|---|---|---|---|---|");
            foreach (Row row in FixtureRows)
                sb.AppendLine("| " + row.Vault + " | " + row.Group + " | " + row.Title.Replace("|", "\\|") + " | `" + row.Uuid + "` | " + row.Description.Replace("|", "\\|") + " |");
            sb.AppendLine();
            sb.AppendLine("Groups (main vault): Root; Plain; Level 1 > Level 2 > Level 3; Legacy v1 configs; Kee v2 configs; Custom icons (group icon 2); IDN, IP and URL schemes; Recycle Bin (recycle bin).");
            sb.AppendLine();
            sb.AppendLine("## Database configuration");
            sb.AppendLine();
            sb.AppendLine("- main: `KeePassRPC.Config` = default (`Version` 3, `DefaultMatchAccuracy` Domain, no overrides, `DefaultPlaceholderHandling` Disabled).");
            sb.AppendLine("- overrides: `MatchedURLAccuracyOverrides` = { `example.org`: Exact, `example.net`: Hostname }, `DefaultPlaceholderHandling` = Enabled.");
            sb.AppendLine("- leakstatus: default configuration. Its entries carry the custom string field `" + HibpField + "` that the third-party HIBP Offline Check plugin writes (no entry in the other two vaults has it).");
            WriteText(Path.Combine(outDir, "fixtures", "README.md"), sb.ToString());
        }

        static string JsonArrayOfStrings(IEnumerable<string> items)
        {
            return "[" + string.Join(",", items.Select(Q)) + "]";
        }

        static void WriteIndex(string outDir, string[] formats, Result[] results, string keepassVersion, string rpcCommit, string rpcBranch, string pluginVersion, string monoVersion, string set)
        {
            var sb = new StringBuilder();
            sb.Append("{\n");
            sb.Append("  \"generator\": \"tool/kprpc_golden/run.sh (Harness.cs)\",\n");
            sb.Append("  \"set\": " + Q(set) + ",\n");
            sb.Append("  \"keepassrpc\": { \"branch\": " + Q(rpcBranch) + ", \"commit\": " + Q(rpcCommit) + ", \"pluginVersion\": " + Q(pluginVersion) + " },\n");
            sb.Append("  \"keepass\": " + Q(keepassVersion) + ",\n");
            sb.Append("  \"publicSuffixListSha256\": " + Q(_suffixListSha256) + ",\n");
            sb.Append("  \"runtime\": " + Q(monoVersion) + ",\n");
            sb.Append("  \"password\": " + Q(Password) + ",\n");
            sb.Append("  \"kdf\": { \"type\": \"AES\", \"rounds\": " + KdfRounds + " },\n");
            sb.Append("  \"fixtures\": [\n");
            sb.Append("    { \"file\": \"fixtures/" + MainFile + "\", \"vault\": \"main\", \"format\": " + Q(formats[0]) + ", \"logicalPath\": " + Q(MainLogicalPath) + ", \"name\": \"KeePassRPC fixture: main\" },\n");
            sb.Append("    { \"file\": \"fixtures/" + OverridesFile + "\", \"vault\": \"overrides\", \"format\": " + Q(formats[1]) + ", \"logicalPath\": " + Q(OverridesLogicalPath) + ", \"name\": \"KeePassRPC fixture: overrides\" },\n");
            sb.Append("    { \"file\": \"fixtures/" + LeakFile + "\", \"vault\": \"leakstatus\", \"format\": " + Q(formats[2]) + ", \"logicalPath\": " + Q(LeakLogicalPath) + ", \"name\": \"KeePassRPC fixture: leak status\" },\n");
            sb.Append("    { \"file\": \"fixtures/" + PasskeysFile + "\", \"vault\": \"passkeys\", \"format\": " + Q(formats[3]) + ", \"logicalPath\": " + Q(PasskeysLogicalPath) + ", \"name\": \"KeePassRPC fixture: passkeys\" }\n");
            sb.Append("  ],\n");
            sb.Append("  \"standardIconsBase64\": { \"count\": 69, \"values\": \"STD0 .. STD68 (placeholder strings passed as standardIconsBase64; the Dart side substitutes its own icon set)\" },\n");
            sb.Append("  \"normalisation\": {\n");
            sb.Append("    \"description\": \"KeePassRPC gives every field of a configuration that was converted from v1 (and every default field of a new configuration) a fresh random uuid (EntryConfigv1.ConvertToV2 with new GuidService()). Those values are replaced by <random-N> in the order they first appear in each golden (N restarts at 1 for every case). Entry and icon ids generated for AddEntry (uniqueID, new custom icon uuid) are replaced the same way. Every other byte is the exact server output.\",\n");
            sb.Append("    \"fixedFieldUuidsAreNotReplaced\": true\n");
            sb.Append("  },\n");
            sb.Append("  \"nondeterministic\": [\n");
            sb.Append("    \"Field uuids produced by KeePassRPC's own v1-to-v2 conversion (random; normalised)\",\n");
            sb.Append("    \"Entry uniqueID of entries created by AddEntry (random; normalised)\",\n");
            sb.Append("    \"Custom icon uuid created by AddEntry from a base64 PNG (random; normalised)\",\n");
            sb.Append("    \"Times (LastModificationTime etc.) written by Touch during UpdateEntry (not captured in the state)\",\n");
            sb.Append("    \"The password returned by GeneratePasswordFromProfile (random; redacted, see resultSummary)\"\n");
            sb.Append("  ],\n");
            sb.Append("  \"skipped\": [\n");
            sb.Append("    { \"method\": \"GetCurrentKFConfig\", \"reason\": \"Reads the KeePass MRU list and application configuration; not part of the DTO v2 contract and needs a real MainForm\" },\n");
            sb.Append("    { \"method\": \"GetApplicationMetadata\", \"reason\": \"Reports the runtime (mono version, .NET, KeePass version); environment dependent, not DTO\" },\n");
            sb.Append("    { \"method\": \"GetPasswordProfiles / GeneratePassword\", \"reason\": \"Reads KeePass Program.Config password profiles; not part of the DTO v2 contract\" },\n");
            sb.Append("    { \"case\": \"KeePassRPCService.FindEntries with an invalid KPRPC JSON or a broken regex\", \"reason\": \"Shows a MessageBox (GUI) instead of returning; not capturable headless\" },\n");
            sb.Append("    { \"case\": \"Write path KeePassRPCService.saveDB (disk save)\", \"reason\": \"Scheduled through MainWindow.BeginInvoke and recorded, not run (no GUI); the in-memory database is captured instead\" }\n");
            sb.Append("  ],\n");
            sb.Append("  \"harnessSetup\": [\n");
            sb.Append("    \"Fixture KDBX files are written by KeePassLib (SaveAs) and re-opened from disk for every request, so the goldens come from the same bytes as the committed .kdbx files.\",\n");
            sb.Append("    \"Build copy only: KeePassRPC's GUI marshalling calls (MainWindow.Invoke / BeginInvoke in KeePassRPCService*.cs, KeePassRPCClient.cs, IconConverter.cs) go through KeePassRPC.HarnessSeam (appended to Extensions.cs of the build copy by run.sh). BeginInvoke is recorded and not run; Invoke runs the delegate synchronously. The repo copy of KeePassRPC is never modified.\",\n");
            sb.Append("    \"KeePass.Program.Config.UI.ShowRefPPlhConfirmDialog is set to false in the harness process, so {REF:...P@I} placeholders resolve without the confirmation MessageBox.\",\n");
            sb.Append("    \"TLDRulesCache is initialised from the public suffix list named in publicSuffixListSha256 (cache file: expiry 2100-01-01 followed by the rules, as KeePassRPC writes it).\",\n");
            sb.Append("    \"GeneratePasswordFromProfile returns a random password, so a successful golden holds the fixed text <redacted: generated password> and the case has a resultSummary (length and the rules the harness checked the password against). The harness fails if the password breaks a rule. Validation errors are deterministic and recorded as they are.\",\n");
            sb.Append("    \"Requests use KeePassRPC's own KprpcJsonRpcDispatcher.Process(TextReader, TextWriter, authorised: true) with ClientMetadata.Features set per request; the response text is the golden.\"\n");
            sb.Append("  ],\n");
            if (set == "passkeys")
            {
                sb.Append("  \"passkeyNormalisation\": [\n");
                sb.Append("    \"CreatePasskey: the credential id and the new entry's uuid are random (<random-N>). So is the private key PEM in the state, which is a placeholder too. The attestation object has its credential id and its COSE_Key zeroed (same length), so the rest of it (RP ID hash, flags, sign count, AAGUID, lengths, format) is compared byte for byte\",\n");
                sb.Append("    \"KEE_PASSKEY_SITE_UNKNOWN in a state is the time of the write: written as <time> (checked to be ISO 8601 UTC)\",\n");
                sb.Append("    \"The state of a passkey write is the whole passkeys vault after the write: the entries that were there before, sorted by uuid, then the entries that were added. Each has parentGroupUuid\",\n");
                sb.Append("    \"GetPasskeyAssertion and GetPasskeyCapabilities are not normalised: the signing key is fixed and RFC 6979 signatures are deterministic\"\n");
                sb.Append("  ],\n");
            }
            sb.Append("  \"cases\": [\n");
            for (int i = 0; i < results.Length; i++)
            {
                Result r = results[i];
                Case c = r.Case;
                sb.Append("    {");
                sb.Append(" \"file\": " + Q("golden/" + c.Id + ".json"));
                if (r.State != null) sb.Append(", \"stateFile\": " + Q("golden/" + c.Id + ".state.json"));
                if (c.PriorMethod != null) sb.Append(", \"prior\": { \"method\": " + Q(c.PriorMethod) + ", \"params\": " + Q(c.PriorParams) + " }");
                sb.Append(", \"method\": " + Q(c.Method));
                sb.Append(", \"params\": " + Q(c.Params));
                sb.Append(", \"features\": " + JsonArrayOfStrings(c.Features));
                sb.Append(", \"vaults\": " + JsonArrayOfStrings(c.Vaults.Select(VaultFile)));
                sb.Append(", \"invocation\": " + Q("KprpcJsonRpcDispatcher.Process(JSON-RPC request text, authorised: true) -> KeePassRPCService." + c.Method));
                sb.Append(", \"randomPlaceholders\": " + (r.RandomValues != null ? r.RandomValues.Count : 0).ToString(CultureInfo.InvariantCulture));
                sb.Append(", \"note\": " + Q(c.Note));
                if (r.Summary != null) sb.Append(", \"resultSummary\": " + r.Summary);
                sb.Append(" }");
                sb.Append(i < results.Length - 1 ? ",\n" : "\n");
            }
            sb.Append("  ]\n");
            sb.Append("}\n");
            WriteText(Path.Combine(outDir, "index.json"), sb.ToString());
        }

        // ------------------------------------------------------------------------------------
        // Main
        // ------------------------------------------------------------------------------------

        static string _suffixListSha256;

        static void InitPublicSuffixRules(string suffixListPath)
        {
            string cacheFile = Path.Combine(_workDir, "publicSuffixDomainCache.txt");
            var lines = new List<string>();
            lines.Add(new DateTime(2100, 1, 1, 0, 0, 0, DateTimeKind.Utc).Ticks.ToString(CultureInfo.InvariantCulture));
            foreach (string line in File.ReadAllLines(suffixListPath, Encoding.UTF8))
            {
                // Same filter as TLDRulesCache's download path: comments and blank lines are skipped
                if (line.StartsWith("//", StringComparison.InvariantCultureIgnoreCase) || line.Trim().Length == 0)
                    continue;
                lines.Add(line);
            }
            File.WriteAllLines(cacheFile, lines, new UTF8Encoding(false));
            _suffixListSha256 = Sha256Hex(File.ReadAllBytes(suffixListPath));
            DomainPublicSuffix.TLDRulesCache.Init(cacheFile, "https://publicsuffix.org/list/public_suffix_list.dat");
        }

        static int Main(string[] args)
        {
            if (args.Length != 6 && args.Length != 7)
            {
                Console.Error.WriteLine("usage: Harness <outDir> <keepassDir> <keepassrpcBinDir> <keepassrpcCommit> <keepassrpcBranch> <publicSuffixList> [base|passkeys]");
                return 2;
            }
            string set = args.Length == 7 ? args[6] : "base";
            if (set != "base" && set != "passkeys")
            {
                Console.Error.WriteLine("unknown case set: " + set);
                return 2;
            }
            string outDir = Path.GetFullPath(args[0]);
            string keepassDir = Path.GetFullPath(args[1]);
            string rpcBin = Path.GetFullPath(args[2]);
            string rpcCommit = args[3];
            string rpcBranch = args[4];
            string suffixListPath = Path.GetFullPath(args[5]);

            _workDir = Path.Combine(Path.GetTempPath(), "kprpc-golden-" + Process.GetCurrentProcess().Id);
            _sessionRoot = Path.Combine(_workDir, "sessions");
            Directory.CreateDirectory(_sessionRoot);

            // The KeePass assembly is loaded from keepassDir (see run.sh), KeePassRPC from rpcBin
            _rpcAssembly = Assembly.LoadFrom(Path.Combine(rpcBin, "KeePassRPC.dll"));

            // Debug aid only (does not change any output): KPRPC_GOLDEN_TRACE=1 prints every first-chance exception
            // with its stack, because Jayrock turns exceptions into JSON-RPC error responses.
            if (Environment.GetEnvironmentVariable("KPRPC_GOLDEN_TRACE") == "1")
            {
                AppDomain.CurrentDomain.FirstChanceException += (sender, e) =>
                    Console.Error.WriteLine("[first-chance] " + e.Exception.GetType().FullName + ": " + e.Exception.Message + "\n" + e.Exception.StackTrace);
            }

            // KeePass asks the user to confirm each resolution of a {REF:...P@I} placeholder (SprEngine.ConfirmSpr shows a
            // MessageBox). There is no user in this process, so the prompt is switched off here. The golden outputs
            // are therefore the outcome of the user answering "yes". Nothing else in KeePass's configuration is touched.
            KeePass.Program.Config.UI.ShowRefPPlhConfirmDialog = false;

            // Public suffix rules: KeePassRPC calls TLDRulesCache.Init at startup; without it no registrable domain is
            // ever found. The cache file uses the same format KeePassRPC writes (expiry ticks, then the rules).
            InitPublicSuffixRules(suffixListPath);

            // Fixtures
            string savedMain, savedOv, savedLeak, savedPk;
            _mainBytes = BuildFixture(_workDir, "main", out savedMain);
            _overridesBytes = BuildFixture(_workDir, "overrides", out savedOv);
            _leakBytes = BuildFixture(_workDir, "leakstatus", out savedLeak);
            _passkeysBytes = BuildFixture(_workDir, "passkeys", out savedPk);
            string[] formats = { savedMain, savedOv, savedLeak, savedPk };

            Directory.CreateDirectory(Path.Combine(outDir, "fixtures"));
            File.WriteAllBytes(Path.Combine(outDir, "fixtures", MainFile), _mainBytes);
            File.WriteAllBytes(Path.Combine(outDir, "fixtures", OverridesFile), _overridesBytes);
            File.WriteAllBytes(Path.Combine(outDir, "fixtures", LeakFile), _leakBytes);
            File.WriteAllBytes(Path.Combine(outDir, "fixtures", PasskeysFile), _passkeysBytes);

            // Icons and KeePassRPC plugin object
            PrimeIconCache();
            _plugin = (KeePassRPCExt)FormatterServices.GetUninitializedObject(typeof(KeePassRPCExt));

            // Cases
            var cases = set == "passkeys" ? BuildPasskeyCases() : BuildCases();
            // Debug aid: KPRPC_GOLDEN_ONLY=<case id> runs just that case (never used for the real outputs)
            string only = Environment.GetEnvironmentVariable("KPRPC_GOLDEN_ONLY");
            if (!string.IsNullOrEmpty(only)) cases = cases.Where(c => c.Id == only).ToList();
            var results = new List<Result>();
            foreach (Case c in cases)
            {
                Result r = RunCase(c);
                results.Add(r);
                WriteText(Path.Combine(outDir, "golden", c.Id + ".json"), r.Golden);
                if (r.State != null)
                    WriteText(Path.Combine(outDir, "golden", c.Id + ".state.json"), r.State);
                Console.WriteLine("ok " + c.Id);
            }

            WriteFixtureReadme(outDir, formats);
            WriteIndex(outDir, formats, results.ToArray(), PwDefs.VersionString, rpcCommit, rpcBranch,
                KeePassRPCExt.PluginVersion.ToString(3),
                (Type.GetType("Mono.Runtime") != null ? "mono" : ".NET") + " " + Environment.Version, set);

            Console.WriteLine("cases: " + results.Count);
            return 0;
        }
    }
}
