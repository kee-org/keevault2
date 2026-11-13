#!/usr/bin/env node
// Generates test/kprpc/placeholder_resolver_vectors.g.dart by running the real
// kdbx-placeholders (main.ts) on a fixed fixture, so that the Dart PlaceholderResolver
// can be checked against it.
//
// Usage:
//   node tool/kprpc_placeholders/generate_vectors.js [path/to/kdbx-placeholders]
// The default checkout is $KDBX_PLACEHOLDERS_DIR.
//
// The checkout is only read. main.ts is transpiled into a temp directory and run there,
// with that checkout's node_modules symlinked in, so nothing is installed or written there.
//
// Only cases where kdbx-placeholders gives a defined answer are emitted. Cases where it
// deliberately differs from PlaceholderResolver (unknown URL kinds, missing {S:} fields,
// cycles, invalid URLs, the nested-context rule) are covered by hand-written Dart tests.

const fs = require('fs');
const os = require('os');
const path = require('path');

const srcDir = path.resolve(process.argv[2] || process.env.KDBX_PLACEHOLDERS_DIR);
const repoRoot = path.resolve(__dirname, '..', '..');
const outFile = path.join(repoRoot, 'test', 'kprpc', 'placeholder_resolver_vectors.g.dart');

const ts = require(path.join(srcDir, 'node_modules', 'typescript'));
const kdbxweb = require(path.join(srcDir, 'node_modules', 'kdbxweb'));
const { Kdbx, Credentials, ProtectedValue, KdbxUuid } = kdbxweb;

const workDir = fs.mkdtempSync(path.join(os.tmpdir(), 'kdbx-placeholders-vectors-'));
fs.symlinkSync(path.join(srcDir, 'node_modules'), path.join(workDir, 'node_modules'), 'dir');
const transpiled = ts.transpileModule(fs.readFileSync(path.join(srcDir, 'main.ts'), 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2019, esModuleInterop: true },
});
fs.writeFileSync(path.join(workDir, 'main.js'), transpiled.outputText);
const { KdbxPlaceholders } = require(path.join(workDir, 'main.js'));

// Fixture, in the database's root group order. Password is protected, everything else is plain.
const UUID_A = '0F1E2D3C4B5A69788796A5B4C3D2E1F0';
const fixture = [
  {
    uuid: 'A1B2C3D4E5F60718293A4B5C6D7E8F90',
    fields: {
      Title: 'Sample Title',
      UserName: 'UserX',
      URL: 'http://keepass.info/',
      Notes: 'Some notes',
      Password: 'Some password',
      emailAddress: 'something@keepass.info',
    },
  },
  {
    uuid: UUID_A,
    fields: {
      Title: 'Sample Title2',
      UserName: 'UserX2',
      URL: 'http://keepass.info/2',
      Notes: 'Some notes2',
      Password: 'Some password2',
      emailAddress: 'something2@keepass.info',
    },
  },
  {
    uuid: '5E6F7A8B9C0D1E2F3A4B5C6D7E8F9A0B',
    fields: {
      Title: 'Sample Title3',
      UserName: 'UserX3',
      URL: 'http://keepass.info:1234/3',
      Notes: 'Some notes3',
      Password: 'Some password3',
      emailAddress: 'something3@keepass.info',
    },
  },
  {
    uuid: '9A8B7C6D5E4F30211FEDCBA098765432',
    fields: {
      Title: 'Sample Title4',
      UserName: `{REF:U@I:${UUID_A}}`,
      URL: 'https://urluser:urlpass@keepass.info/4?s=1',
      Notes: 'Some notes4',
      Password: `{REF:P@I:${UUID_A}}`,
      emailAddress: 'something4@keepass.info',
    },
  },
  {
    uuid: '11223344556677889900AABBCCDDEEFF',
    fields: {
      Title: 'Url Edge',
      UserName: 'edge',
      URL: 'HTTP://Example.COM:80/a b/%7Efoo?x=1 2#frag',
      Notes: '',
      Password: 'p@ss:word',
      emailAddress: '',
    },
  },
  {
    uuid: '22334455667788990011AABBCCDDEEFF',
    fields: {
      Title: 'Ipv6 Edge',
      UserName: 'v6',
      URL: 'https://[::1]:8443/',
      Notes: 'line one\nline two',
      Password: 'x',
      emailAddress: 'v6@example.com',
    },
  },
  {
    uuid: '33445566778899001122AABBCCDDEEFF',
    fields: {
      Title: 'Ftp Edge',
      UserName: 'ftpuser',
      URL: 'ftp://me@ftp.example.com',
      Notes: 'n',
      Password: 'y',
      emailAddress: 'f@example.com',
    },
  },
  {
    uuid: '44556677889900112233AABBCCDDEEFF',
    fields: {
      Title: 'Empty Url',
      UserName: 'eu',
      URL: '',
      Notes: 'nn',
      Password: 'zz',
      emailAddress: 'e@example.com',
    },
  },
];

const db = Kdbx.create(new Credentials(ProtectedValue.fromString('password')), 'vectors');
db.createDefaultGroup();
for (const spec of fixture) {
  const entry = db.createEntry(db.getDefaultGroup());
  entry.uuid = new KdbxUuid(Buffer.from(spec.uuid, 'hex').toString('base64'));
  entry.fields = new Map(
    Object.entries(spec.fields).map(([k, v]) => [k, k === 'Password' ? ProtectedValue.fromString(v) : v]),
  );
}
const entries = [...db.getDefaultGroup().entries];
const entriesIterator = function* () {
  yield* db.getDefaultGroup().entries;
};

const resolver = new KdbxPlaceholders();

// Each case is [text, entry index]. Every text here is one kdbx-placeholders resolves
// without throwing and without the cases listed in the header comment.
const cases = [
  ['{TITLE}', 0],
  ['{title}', 0],
  ['{UserName}', 0],
  ['{URL}', 0],
  ['{noTes}', 0],
  ['{PASSWORD}', 0],
  ['{S:EmailAddress}', 0],
  ['{S:emailAddress}', 0],
  ['{sdaads}', 0],
  ['{nothing}', 0],
  ['something', 0],
  [' {TITLE} {nothing} ', 0],
  [' {TITLE} {TITLE} ', 0],
  ['{{TITLE}}', 0],
  ['{}', 0],
  ['{ }', 0],
  ['a}b{c', 0],
  ['{', 0],
  ['x{y', 0],
  ['{TITLE', 0],
  ['{USERNAME} {PASSWORD}', 3],
  ['{REF:T@I:' + UUID_A.toUpperCase() + '}', 0],
  ['{REF:T@I:' + UUID_A.toLowerCase() + '}', 0],
  ['{REF:T@I:' + UUID_A.replace(/([a-f])/, (a, x) => x.toUpperCase()) + '}', 0],
  ['{REF:U@I:' + UUID_A + '}', 0],
  ['{REF:A@I:' + UUID_A + '}', 0],
  ['{REF:N@I:' + UUID_A + '}', 0],
  ['{REF:I@I:' + UUID_A + '}', 0],
  ['{REF:P@I:' + UUID_A + '}', 0],
  ['{REF:P@I:' + UUID_A + '}', 3],
  ['{REF:T@I:33333333333333}', 0],
  ['{REF:T@I:' + UUID_A + '}{REF:U@I:' + UUID_A + '}', 0],
  ['{REF:I@T:Sample Title2}', 0],
  ['{REF:I@T:Sample Title}', 0],
  ['{REF:I@U:UserX2}', 0],
  ['{REF:I@A:keepass.info/2}', 0],
  ['{REF:I@N:Some notes2}', 0],
  ['{REF:I@O:something2@keepass.info}', 0],
  ['{REF:I@Z:2}', 0],
  ['{REF:Z@I:' + UUID_A + '}', 0],
  ['{REF:P@T:Nobody Has This Title}', 0],
  ['{URL:RMVSCM}', 3],
  ['{URL:SCM}', 3],
  ['{URL:HOST}', 3],
  ['{URL:PORT}', 2],
  ['{URL:PORT}', 3],
  ['{URL:PATH}', 3],
  ['{URL:QUERY}', 3],
  ['{URL:USERINFO}', 3],
  ['{URL:USERNAME}', 3],
  ['{URL:PASSWORD}', 3],
  ['{URL:RMVSCM}', 4],
  ['{URL:SCM}', 4],
  ['{URL:HOST}', 4],
  ['{URL:PORT}', 4],
  ['{URL:PATH}', 4],
  ['{URL:QUERY}', 4],
  ['{URL:USERINFO}', 4],
  ['{URL:USERNAME}', 4],
  ['{URL:PASSWORD}', 4],
  ['{URL:HOST}', 5],
  ['{URL:PORT}', 5],
  ['{URL:PATH}', 5],
  ['{URL:PORT}', 6],
  ['{URL:HOST}', 6],
  ['{URL:USERINFO}', 6],
  ['{URL:PATH}', 6],
  ['{URL:RMVSCM}', 6],
  ['{URL:PORT}', 7],
  ['{URL:HOST}', 7],
  ['{URL:RMVSCM}', 7],
  ['{URL:USERINFO}', 7],
  ['{URL:SCM}', 7],
  ['{NOTES}', 5],
  ['{TITLE}|{USERNAME}|{URL}', 1],
  ['{REF:U@T:Sample Title2}', 3],
];

const vectors = cases.map(([text, index]) => {
  const expected = resolver.processAllReferences(3, text, entries[index], entriesIterator);
  return { text, entry: index, expected: String(expected) };
});

// Dart single-quoted string literal.
function dart(value) {
  const escaped = value
    .replace(/\\/g, '\\\\')
    .replace(/'/g, "\\'")
    .replace(/\$/g, '\\$')
    .replace(/\n/g, '\\n')
    .replace(/\r/g, '\\r');
  return `'${escaped}'`;
}

const lines = [];
lines.push('// GENERATED by tool/kprpc_placeholders/generate_vectors.js. Do not edit by hand.');
lines.push(`// Expected values are kdbx-placeholders ${require(path.join(srcDir, 'package.json')).version} (main.ts) output.`);
lines.push('');
lines.push('/// The fixture database, in root group order. Each entry has a `uuid` (32 hex characters)');
lines.push('/// and `fields` (field name to value; `Password` is protected in the vault).');
lines.push('const List<Map<String, Object>> placeholderVectorEntries = <Map<String, Object>>[');
for (const spec of fixture) {
  const fieldPairs = Object.entries(spec.fields).map(([k, v]) => `${dart(k)}: ${dart(v)}`);
  lines.push(`  <String, Object>{'uuid': ${dart(spec.uuid)}, 'fields': <String, String>{${fieldPairs.join(', ')}}},`);
}
lines.push('];');
lines.push('');
lines.push('/// Each vector: the placeholder text, the index into [placeholderVectorEntries] and the expected result.');
lines.push('const List<Map<String, Object>> placeholderVectors = <Map<String, Object>>[');
for (const v of vectors) {
  lines.push(`  <String, Object>{'text': ${dart(v.text)}, 'entry': ${v.entry}, 'expected': ${dart(v.expected)}},`);
}
lines.push('];');
lines.push('');

fs.writeFileSync(outFile, lines.join('\n'));
fs.rmSync(workDir, { recursive: true, force: true });
console.log(`Wrote ${vectors.length} vectors to ${outFile}`);
