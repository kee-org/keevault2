import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/vault_file.dart';

import 'repair_fixtures.dart';

/// A repaired entry must not look like a change when the app merges the vault with its own copy: every copy of the
/// vault is repaired when it is read, so the copy that the merge starts from and the copy from the server are both
/// repaired, and the merge must see them as the same entry (kdbx.dart's repairBrowserSettings gives a repair the
/// original time plus one second, so the same repair gives the same time wherever it runs).
void main() {
  test('merging a repaired vault with a repaired copy of the same bytes changes nothing and adds no history', () async {
    final file = newVault(header: aesHeader());
    final entry = addEntry(file, json: brokenJson, userName: 'alice', password: 'secret');
    final bytes = await file.save();
    final credentials = Credentials(ProtectedValue.fromString('test password'));
    final locked = LockedVaultFile(bytes, DateTime.fromMillisecondsSinceEpoch(0), credentials, null, null);

    // Read a minute apart, as two devices would: a repair that used the time it ran would then differ between the copies.
    final local = await withClock(Clock.fixed(DateTime.utc(2030, 1, 1, 10)), () => LocalVaultFile.unlock(locked));
    final remote = await withClock(Clock.fixed(DateTime.utc(2030, 1, 1, 10, 1)), () => RemoteVaultFile.unlock(locked));

    // As LocalVaultRepository.merge does: the merge target is read from the stored bytes, then the remote copy merges in.
    final firstKdbx = (await local.files.remoteMergeTarget)!;
    final context = await firstKdbx.mergeInSlices(remote.kdbx);

    final merged = firstKdbx.body.rootGroup.entries.values.singleWhere((e) => e.uuid == entry.uuid);
    expect((merged.browserSettings.fields ?? []).map((f) => f.valuePath), ['UserName', 'Password']);
    expect(merged.history, isEmpty, reason: 'a repair is not an edit: no history entry');
    expect(
      context.changes.where((c) => c.object is KdbxObject && (c.object as KdbxObject).uuid == entry.uuid),
      isEmpty,
      reason: 'the repaired copies are the same, so the merge reports no change for the entry',
    );
  });
}
