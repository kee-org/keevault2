import 'package:keevault/kprpc/session/paired_key_store.dart';

/// A [PairedKeyStore] that waits for the real store the first time it is used. The server binds without waiting for the
/// store to open (the OS secret store can take a long time to answer), and a client whose key lookup comes first waits
/// here until the store is ready. [open] is called on each use and must return the same future every time.
final class DeferredPairedKeyStore implements PairedKeyStore {
  DeferredPairedKeyStore(this._open);

  final Future<PairedKeyStore> Function() _open;

  @override
  Future<PairedKey?> read(String username) async => (await _open()).read(username);

  @override
  Future<void> write(PairedKey key) async => (await _open()).write(key);

  @override
  Future<void> delete(String username) async => (await _open()).delete(username);

  @override
  Future<List<PairedKey>> list() async => (await _open()).list();
}
