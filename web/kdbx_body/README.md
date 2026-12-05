# KDBX body worker

`kdbx_body_worker.js` (written for Kee Vault, no third-party code) is a Web Worker that does the byte work of saving
and opening a KDBX 4 vault away from the UI thread: gzip with the browser's `CompressionStream` and
`DecompressionStream`, AES-256-CBC with WebCrypto, and the HMAC-SHA256 block stream that protects the encrypted data.
Building and reading the XML stays in the app, which does it in slices so that the UI keeps drawing
(`KdbxProgress` in kdbx.dart).

The Dart side is `lib/vault_body/vault_body_transformer_web.dart`, a `KdbxBodyTransformer` for kdbx.dart. It does the
work in Dart itself (`DartKdbxBodyTransformer`) for ChaCha20 vaults (WebCrypto has no ChaCha20), when the worker cannot
start, and for anything the worker fails to do other than an HMAC that does not match, so the worker is only ever
faster, never a new way to fail. A block whose HMAC does not match is reported as `KdbxCorruptedFileException`, as the
Dart code reports it.

Like every file of the build it is precached by the service worker, so opening and saving work offline.
`tool/e2e_web/kdbx_body_worker_test.js` checks it against vectors that kdbx.dart's own code wrote
(`tool/e2e_web/fixtures/kdbx_body_vectors.json`, made by `dart run tool/e2e_web/make_kdbx_body_vectors.dart`), and the
`large vault` check of `tool/e2e_web/run.js` uses it through the app.
