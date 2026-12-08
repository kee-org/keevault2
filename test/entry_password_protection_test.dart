import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/entry_cubit.dart';

/// A password typed into an entry that had none is stored protected, and stays protected in the file.
void main() {
  test('a missing password is created protected, typed values keep that, and the file keeps it protected', () async {
    final file = KdbxFormat(
      null,
      null,
    ).create(Credentials(ProtectedValue.fromString('pw')), 'protection', header: KdbxHeader.createV3());
    final entry = KdbxEntry.create(file, file.body.rootGroup)
      ..setString(KdbxKeyCommon.TITLE, PlainValue('No password yet'));
    file.body.rootGroup.addEntry(entry);
    expect(entry.getString(KdbxKeyCommon.PASSWORD), isNull);

    final cubit = EntryCubit()..startEditing(entry);
    final passwordField = (cubit.state as EntryLoaded).entry.fields.firstWhere((f) => f.key == KdbxKeyCommon.PASSWORD);
    expect(passwordField.value, isA<ProtectedValue>(), reason: 'the field starts protected');

    // Typed as entry_field.dart does: a protected field keeps its values protected
    final typed = passwordField.value is ProtectedValue
        ? ProtectedValue.fromString('typed secret')
        : PlainValue('typed secret');
    cubit.updateField(KdbxKeyCommon.PASSWORD, null, value: typed);
    cubit.endEditing(entry);

    expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
    expect(entry.getString(KdbxKeyCommon.PASSWORD)?.getText(), 'typed secret');

    final bytes = await file.save();
    final reopened = await KdbxFormat(null, null).read(bytes, Credentials(ProtectedValue.fromString('pw')));
    final stored = reopened.body.rootGroup.entries.values.single.getString(KdbxKeyCommon.PASSWORD);
    expect(stored, isA<ProtectedValue>(), reason: 'still protected after a save and read');
    expect(stored?.getText(), 'typed secret');
  });
}
