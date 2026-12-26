import 'package:keevault/credentials/quick_unlock/quick_unlock_backend.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_record_auth.dart';

/// An in-memory [QuickUnlockBackend] for QuickUnlocker tests. Counts calls so tests can check when a read happens.
class FakeQuickUnlockBackend implements QuickUnlockBackend {
  FakeQuickUnlockBackend({
    this.needsEnrolment = false,
    this.readNeedsUserAction = false,
    this.probeResult = const QuickUnlockProbe.available(),
    this.enrolled = true,
    this.kind = 'fake',
  });

  @override
  String kind;
  @override
  bool needsEnrolment;
  @override
  bool readNeedsUserAction;
  QuickUnlockProbe probeResult;
  bool enrolled;
  String? stored;
  Map<String, int> expiries = {};

  /// When set, the next [read] returns null with this reason as [lastReadFailure].
  String? failNextReadWith;

  /// The expiries passed to the last [write].
  Map<String, int>? lastWrittenExpiries;

  /// The proof passed to the last [write].
  QuickUnlockRecordAuth? lastWrittenAuth;

  /// When set, [write] stores nothing.
  @override
  String? lastWriteFailure;

  String? _lastReadFailure;

  int readCount = 0;
  int writeCount = 0;
  int lockCount = 0;
  int deleteCount = 0;

  @override
  Future<QuickUnlockProbe> probe() async => probeResult;

  @override
  Future<bool> isEnrolled() async => enrolled;

  @override
  Future<void> enrol() async {
    enrolled = true;
  }

  @override
  Future<String?> read() async {
    readCount++;
    _lastReadFailure = null;
    final failure = failNextReadWith;
    if (failure != null) {
      failNextReadWith = null;
      _lastReadFailure = failure;
      return null;
    }
    return stored;
  }

  @override
  String? get lastReadFailure => _lastReadFailure;

  @override
  Future<bool> write(String contents, QuickUnlockUserExpiries userExpiries, {QuickUnlockRecordAuth? auth}) async {
    writeCount++;
    lastWrittenAuth = auth;
    if (lastWriteFailure != null) return false;
    stored = contents;
    lastWrittenExpiries = Map.of(userExpiries);
    expiries = Map.of(userExpiries);
    return true;
  }

  @override
  Future<int?> storedExpiryFor(String userId) async => expiries[userId];

  @override
  Future<bool> delete() async {
    deleteCount++;
    stored = null;
    expiries = {};
    return true;
  }

  @override
  void lock() {
    lockCount++;
  }
}
