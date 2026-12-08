import 'dart:typed_data';

import 'package:keevault/credentials/quick_unlock/key_releaser.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_backend.dart';

/// A KeyReleaser for tests: returns [secret] for every release and counts the calls.
class FakeKeyReleaser implements KeyReleaser {
  QuickUnlockProbe probeResult = const QuickUnlockProbe.available();
  Uint8List secret = Uint8List.fromList(List<int>.filled(32, 7));
  QuickUnlockException? throwOnRelease;
  QuickUnlockException? throwOnEnrol;

  int enrolCount = 0;
  int releaseCount = 0;
  final List<Map<String, Object?>> forgotten = [];

  @override
  String get kind => 'fake';

  @override
  Future<QuickUnlockProbe> probe() async => probeResult;

  @override
  Future<ReleasedEnrolment> enrol() async {
    final error = throwOnEnrol;
    if (error != null) throw error;
    enrolCount++;
    return ReleasedEnrolment(slotParams: {'credentialId': 'fake-$enrolCount'}, secret: Uint8List.fromList(secret));
  }

  @override
  Future<Uint8List> release(Map<String, Object?> slotParams) async {
    releaseCount++;
    final error = throwOnRelease;
    if (error != null) throw error;
    return Uint8List.fromList(secret);
  }

  @override
  Future<void> forget(Map<String, Object?> slotParams) async {
    forgotten.add(slotParams);
  }
}
