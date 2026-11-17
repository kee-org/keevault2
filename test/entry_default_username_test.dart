import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/autofill_save_draft.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/kdbx_builder.dart';
import 'package:keevault/model/entry.dart';

KdbxFile _newVault({String? defaultUserName}) {
  final file = KdbxFormat(
    null,
    null,
  ).create(Credentials(ProtectedValue.fromString('pw')), 'default user', header: KdbxHeader.createV3());
  if (defaultUserName != null) file.body.meta.defaultUserName.set(defaultUserName);
  return file;
}

String _username(EditEntryViewModel vm) =>
    (vm.fields.firstWhere((f) => f.key == KdbxKeyCommon.USER_NAME).value as PlainValue).getText();

AutofillSaveDraft _draft(String username) => AutofillSaveDraft(
  title: 'Example',
  username: username,
  password: ProtectedValue.fromString('secret'),
  url: 'https://example.com',
  androidPackageName: null,
  trusted: true,
  sameValue: false,
);

void main() {
  group('default username of a new entry', () {
    test('is pre-filled from the vault settings', () {
      final file = _newVault(defaultUserName: 'me@example.com');
      expect(_username(EditEntryViewModel.create(file.body.rootGroup)), 'me@example.com');
    });

    test('is blank when the vault has none', () {
      expect(_username(EditEntryViewModel.create(_newVault().body.rootGroup)), '');
      expect(_username(EditEntryViewModel.create(_newVault(defaultUserName: '').body.rootGroup)), '');
    });

    test('is used when the entry is created through the cubit and committed', () {
      final file = _newVault(defaultUserName: 'me@example.com');
      final cubit = EntryCubit()..startCreating(file);
      final entry = cubit.endCreating(file)!;
      expect(entry.getString(KdbxKeyCommon.USER_NAME)?.getText(), 'me@example.com');
    });
  });

  group('Android autofill save', () {
    test('keeps the captured username', () {
      final file = _newVault(defaultUserName: 'me@example.com');
      final cubit = EntryCubit()..startCreatingFromAutofill(file, _draft('captured'));
      expect(_username((cubit.state as EntryLoaded).entry), 'captured');
    });

    test('falls back to the default username when none was captured', () {
      final file = _newVault(defaultUserName: 'me@example.com');
      final cubit = EntryCubit()..startCreatingFromAutofill(file, _draft(''));
      expect(_username((cubit.state as EntryLoaded).entry), 'me@example.com');
    });

    test('has a blank username when none was captured and there is no default', () {
      final cubit = EntryCubit()..startCreatingFromAutofill(_newVault(), _draft(''));
      expect(_username((cubit.state as EntryLoaded).entry), '');
    });
  });

  test('imported entries do not get the destination default username', () {
    final destination = _newVault(defaultUserName: 'me@example.com');
    final batch = ImportBatch(ImportFormatId.csv)..items.add(ImportedItem(title: 'No user', urls: []));
    final built = ImportBatchToKdbx.build(
      batch,
      destinationMeta: destination.body.meta,
      sourceName: 'CSV',
      sourceTag: 'CSV',
    );
    final entry = built.file.body.rootGroup.entries.values.single;
    expect(entry.getString(KdbxKeyCommon.USER_NAME)?.getText() ?? '', isEmpty);
  });
}
