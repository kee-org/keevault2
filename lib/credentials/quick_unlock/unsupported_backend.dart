// The backend for platforms where quick unlock is not offered (web for now, Windows and Linux until WrappedBlobBackend
// is wired in). Nothing is ever stored and nothing is ever read, so no plaintext can reach the browser's storage.

import 'quick_unlock_backend.dart';
import 'quick_unlock_record_auth.dart';

class UnsupportedQuickUnlockBackend implements QuickUnlockBackend {
  @override
  String get kind => 'unsupported';

  @override
  bool get needsEnrolment => false;

  @override
  bool get readNeedsUserAction => false;

  @override
  Future<QuickUnlockProbe> probe() async => const QuickUnlockProbe.unsupported();

  @override
  Future<bool> isEnrolled() async => false;

  @override
  Future<void> enrol() async {
    throw const QuickUnlockException(QuickUnlockReason.platform, 'not supported on this platform');
  }

  @override
  Future<String?> read() async => null;

  @override
  String? get lastReadFailure => null;

  @override
  String? get lastWriteFailure => null;

  @override
  Future<bool> write(String contents, QuickUnlockUserExpiries userExpiries, {QuickUnlockRecordAuth? auth}) async =>
      false;

  @override
  Future<int?> storedExpiryFor(String userId) async => null;

  @override
  Future<bool> delete() async => true;

  @override
  void lock() {}
}
