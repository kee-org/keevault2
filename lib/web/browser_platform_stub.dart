import 'dart:async';

/// Browser services that have no meaning elsewhere. The stubs behave as "nothing to report" so that shared code can call
/// them on every platform.

/// Fires with the new state whenever the browser goes online or offline
Stream<bool> get browserOnlineChanges => const Stream<bool>.empty();

/// Asks the browser to make this site's storage persistent. Null where there is no such concept.
Future<bool?> requestPersistentStorage() async => null;

/// Whether the browser has promised not to delete this site's storage. Null where there is no such concept.
Future<bool?> isStoragePersistent() async => null;

/// Runs [action] while holding a cross-tab exclusive lock called [name]
Future<T> withExclusiveLock<T>(String name, Future<T> Function() action) => action();

/// Whether this browser has the Web Locks API
bool get hasWebLocks => false;
