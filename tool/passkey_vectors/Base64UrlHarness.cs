// Reference harness for test/kprpc/passkeys/base64url_mono_table.dart. It runs KeePassRPC's Passkeys/Base64Url.cs
// unchanged. Build and run from a KeePassRPC checkout (the file is compiled from there, not copied):
//
//   mcs -out:harness.exe Harness.cs /path/to/keepassrpc/KeePassRPC/Passkeys/Base64Url.cs
//   mono harness.exe inputs.txt > out.tsv
//
// inputs.txt has one base64 line per case (the base64 of the case's UTF-8 bytes). Each output line is
// "<input>\t<DecodeStrict hex or NULL>\t<DecodeLenient hex or NULL>".
using System;
using System.IO;
using System.Text;
using KeePassRPC.Passkeys;

class Base64UrlHarness
{
    static string Hex(byte[] bytes)
    {
        if (bytes == null)
            return "NULL";
        var sb = new StringBuilder();
        foreach (var b in bytes)
            sb.Append(b.ToString("x2"));
        return sb.ToString();
    }

    static void Main(string[] args)
    {
        foreach (var line in File.ReadAllLines(args[0]))
        {
            string input = Encoding.UTF8.GetString(Convert.FromBase64String(line));
            Console.WriteLine(line + "\t" + Hex(Base64Url.DecodeStrict(input)) + "\t" + Hex(Base64Url.DecodeLenient(input)));
        }
    }
}
