import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiffy/jiffy.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/filter_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/kprpc/passkeys/kpex_fields.dart';
import 'package:keevault/kprpc/passkeys/passkey_removal.dart';
import 'package:keevault/model/entry.dart';
import 'package:keevault/model/search_options.dart';
import 'package:keevault/widgets/entry_passkey_section.dart';
import 'package:material_ui/material_ui.dart';

/// A fake private key. The marker lets the tests look for it in the widget tree and in searches, without it being a real
/// key. Nothing in these tests needs it to parse.
const _privateKeyMarker = 'PRIVATE-KEY-MARKER-7f3a';
const _privateKeyPem = '-----BEGIN PRIVATE KEY-----\n$_privateKeyMarker\n-----END PRIVATE KEY-----';

final _credentialId = Uint8List.fromList(List<int>.generate(16, (i) => i + 1));
final _userHandle = Uint8List.fromList([9, 8, 7, 6]);

KdbxFile _file() =>
    KdbxFormat().create(Credentials(ProtectedValue.fromString('pw')), 'passkey ui test', header: KdbxHeader.createV3());

/// Writes the file and reads it back, so the entries are clean (the first change to a clean entry is what creates a
/// history item, as it does in the app after a save and reopen).
Future<KdbxFile> _reopen(KdbxFile file) async {
  final bytes = await file.save();
  return KdbxFormat().read(bytes, Credentials(ProtectedValue.fromString('pw')));
}

/// An entry with a password, a custom field and a passkey. [authenticationMethods] is the Kee configuration's list.
KdbxEntry _passkeyEntry(
  KdbxFile file, {
  List<String>? authenticationMethods = const ['passkey', 'password'],
  bool withKpxcUserName = false,
}) {
  final entry = KdbxEntry.create(file, file.body.rootGroup);
  entry.setString(KdbxKeyCommon.TITLE, PlainValue('Example'));
  entry.setString(KdbxKeyCommon.USER_NAME, PlainValue('alice'));
  entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('a-password'));
  entry.setString(KdbxKeyCommon.URL, PlainValue('https://example.com'));
  entry.setString(KdbxKey('Custom'), PlainValue('custom value'));
  entry.times.creationTime.set(DateTime.utc(2025, 1, 2, 3, 4, 5));
  file.body.rootGroup.addEntry(entry);
  KpexFields.writeCredential(
    entry,
    credentialId: _credentialId,
    rpId: 'Sign.Passkey-Test.org',
    userName: 'passkey-user',
    userHandle: _userHandle,
    privateKeyPem: _privateKeyPem,
  );
  if (withKpxcUserName) {
    entry.setString(KdbxKey('KPXC_PASSKEY_USERNAME'), PlainValue('kpxc-user'));
  }
  entry.browserSettings = BrowserEntrySettings(matcherConfigs: [], authenticationMethods: authenticationMethods);
  return entry;
}

/// Every KPEX_PASSKEY* string of [entry] with its text and protection flag, for comparing before and after a save.
Map<String, (String, bool)> _kpexStrings(KdbxEntry entry) => {
  for (final e in entry.stringEntries)
    if (e.key.key.startsWith(KpexFields.prefix)) e.key.key: (e.value!.getText(), e.value is ProtectedValue),
};

/// Shows the passkey section the way the entry editor does: only when the entry has a passkey.
Widget _page(EntryCubit cubit) => MaterialApp(
  localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
  supportedLocales: S.supportedLocales,
  home: Scaffold(
    body: SingleChildScrollView(
      child: BlocProvider.value(
        value: cubit,
        child: BlocBuilder<EntryCubit, EntryState>(
          builder: (context, state) {
            final passkey = (state as EntryLoaded).entry.passkey;
            return passkey == null ? const SizedBox.shrink() : EntryPasskeySection(passkey: passkey);
          },
        ),
      ),
    ),
  ),
);

void main() {
  group('view model', () {
    test('a passkey entry has a summary: RP ID lower-cased, username and creation time, and no private key', () {
      final file = _file();
      final entry = _passkeyEntry(file);

      final vm = EditEntryViewModel.fromKdbxEntry(entry);
      final passkey = vm.passkey!;

      expect(passkey.rpId, 'sign.passkey-test.org');
      expect(passkey.userName, 'passkey-user');
      expect(passkey.created, DateTime.utc(2025, 1, 2, 3, 4, 5).toLocal());
      // The summary holds no key material
      expect(passkey.toString(), isNot(contains(_privateKeyMarker)));
    });

    test('the username follows KpexFields precedence: KPXC_PASSKEY_USERNAME wins over KPEX_PASSKEY_USERNAME', () {
      final file = _file();
      final entry = _passkeyEntry(file, withKpxcUserName: true);

      expect(EditEntryViewModel.fromKdbxEntry(entry).passkey!.userName, 'kpxc-user');
    });

    test('an entry without KPEX_PASSKEY strings has no passkey section', () {
      final file = _file();
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('Plain'));
      entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('pw'));
      file.body.rootGroup.addEntry(entry);

      expect(EditEntryViewModel.fromKdbxEntry(entry).passkey, isNull);
    });

    test('KPEX_PASSKEY strings are not in the custom field list, but other fields are', () {
      final file = _file();
      final entry = _passkeyEntry(file);

      final names = EditEntryViewModel.fromKdbxEntry(entry).fields.map((f) => f.fieldKey).toList();

      expect(names.where((n) => n != null && n.startsWith(KpexFields.prefix)), isEmpty);
      expect(names, contains('Custom'));
      expect(names, contains(KdbxKeyCommon.PASSWORD.key));
    });

    test('KeePassXC\'s KPXC_PASSKEY_USERNAME is treated as a passkey string too', () {
      final file = _file();
      final entry = _passkeyEntry(file)..setString(KdbxKey(KpexFields.kpxcUserName), PlainValue('xc-user'));

      final names = EditEntryViewModel.fromKdbxEntry(entry).fields.map((f) => f.fieldKey).toList();

      expect(names, isNot(contains(KpexFields.kpxcUserName)));
      expect(isPasskeyStringName(KpexFields.kpxcUserName), isTrue);
      expect(isPasskeyStringName('KPXC_OTHER'), isFalse);
    });

    test('editing and saving another field keeps every KPEX string byte-identical, with its protection flag', () async {
      final file = await _reopen(_file());
      final entry = _passkeyEntry(file);
      final reopened = await _reopen(file);
      final stored = reopened.body.rootGroup.entries[entry.uuid.uuid]!;
      final before = _kpexStrings(stored);
      expect(before.keys, containsAll([KpexFields.privateKeyPem, KpexFields.credentialId, KpexFields.relyingParty]));
      expect(before[KpexFields.privateKeyPem]!.$2, isTrue, reason: 'the private key is protected');

      final cubit = EntryCubit()..startEditing(stored);
      cubit.updateField(KdbxKey('Custom'), null, value: PlainValue('changed'));
      cubit.endEditing(stored);

      expect(_kpexStrings(stored), before);
      expect(stored.getString(KdbxKey('Custom'))!.getText(), 'changed');
    });

    test('Remove passkey deletes the KPEX strings, keeps history, and updates authenticationMethods', () async {
      final file = await _reopen(_file());
      final entry = _passkeyEntry(file);
      final reopened = await _reopen(file);
      final stored = reopened.body.rootGroup.entries[entry.uuid.uuid]!;
      final historyBefore = stored.history.length;

      final cubit = EntryCubit()..startEditing(stored);
      cubit.removePasskey();
      expect((cubit.state as EntryLoaded).entry.passkey, isNull);
      expect((cubit.state as EntryLoaded).entry.isDirty, isTrue);
      cubit.endEditing(stored);

      expect(_kpexStrings(stored), isEmpty);
      expect(stored.history.length, historyBefore + 1, reason: 'the change is a normal edit with a history item');
      expect(stored.getString(KdbxKeyCommon.TITLE)!.getText(), 'Example');
      expect(stored.getString(KdbxKeyCommon.PASSWORD)!.getText(), 'a-password');
      expect(stored.getString(KdbxKey('Custom'))!.getText(), 'custom value');
      expect(stored.browserSettings.authenticationMethods, ['password']);
    });

    test('Remove passkey keeps the other authentication methods and only drops passkey', () async {
      final file = await _reopen(_file());
      final entry = _passkeyEntry(file, authenticationMethods: ['passkey', 'otp', 'password']);
      final reopened = await _reopen(file);
      final stored = reopened.body.rootGroup.entries[entry.uuid.uuid]!;

      final cubit = EntryCubit()..startEditing(stored);
      cubit.removePasskey();
      cubit.endEditing(stored);

      expect(stored.browserSettings.authenticationMethods, ['otp', 'password']);
      expect(_kpexStrings(stored), isEmpty);
    });

    test('an ordinary edit of a passkey entry leaves authenticationMethods alone', () async {
      final file = await _reopen(_file());
      final entry = _passkeyEntry(file, authenticationMethods: ['passkey']);
      final reopened = await _reopen(file);
      final stored = reopened.body.rootGroup.entries[entry.uuid.uuid]!;

      final cubit = EntryCubit()..startEditing(stored);
      cubit.updateField(KdbxKey('Custom'), null, value: PlainValue('x'));
      cubit.endEditing(stored);

      expect(stored.browserSettings.authenticationMethods, ['passkey']);
    });
  });

  group('Remove passkey is the RemovePasskey change (section 3, the app action)', () {
    /// A saved passkey entry, reopened so that the next change makes a history item.
    Future<KdbxEntry> savedEntry(KdbxFile file) async {
      final entry = _passkeyEntry(file);
      final reopened = await _reopen(file);
      return reopened.body.rootGroup.entries[entry.uuid.uuid]!;
    }

    test('the app action writes the removal marker and scrubs the private key from the history', () async {
      final file = await _reopen(_file());
      final stored = await savedEntry(file);
      expect(isPasskeyRemoved(stored, _credentialId), isFalse);

      final cubit = EntryCubit()..startEditing(stored);
      cubit.removePasskey();
      cubit.endEditing(stored);

      expect(isPasskeyRemoved(stored, _credentialId), isTrue);
      expect(stored.getCustomData(kPasskeyRemovedMarkerKey), passkeyRemovalHash(_credentialId));
      expect(stored.stringEntries.any((e) => e.key.key == kPasskeyRemovedMarkerKey), isFalse);
      expect(stored.history, isNotEmpty);
      for (final item in stored.history) {
        expect(item.stringEntries.any((e) => isPasskeyPrivateStringName(e.key.key)), isFalse);
      }
    });

    test('the app action leaves the entry as RemovePasskey (removePasskeyFromEntry) does', () async {
      final fileA = await _reopen(_file());
      final viaApp = await savedEntry(fileA);
      final fileB = await _reopen(_file());
      final viaService = await savedEntry(fileB);

      final cubit = EntryCubit()..startEditing(viaApp);
      cubit.removePasskey();
      cubit.endEditing(viaApp);
      removePasskeyFromEntry(viaService);

      // The editor always writes a Notes string, even an empty one, so empty strings are left out of the comparison.
      // The editor also gives an entry with no Kee browser fields the default UserName and Password ones (as KeePassRPC
      // does, see defaultBrowserField) on any edit, so the field list of the browser settings is left out too.
      String withoutFormFields(String json) =>
          jsonEncode((jsonDecode(json) as Map<String, dynamic>)..remove('formFieldList'));
      Map<String, String> strings(KdbxEntry e) => {
        for (final kv in e.stringEntries)
          if ((kv.value?.getText() ?? '').isNotEmpty)
            kv.key.key: kv.key.key == 'KPRPC JSON' ? withoutFormFields(kv.value!.getText()) : kv.value!.getText(),
      };
      expect(strings(viaApp), strings(viaService));
      expect(viaApp.getCustomData(kPasskeyRemovedMarkerKey), viaService.getCustomData(kPasskeyRemovedMarkerKey));
      expect(viaApp.tags.get() ?? const <String>[], viaService.tags.get() ?? const <String>[]);
      expect(viaApp.browserSettings.authenticationMethods, viaService.browserSettings.authenticationMethods);
      expect(viaApp.history.length, viaService.history.length);
      for (var i = 0; i < viaApp.history.length; i++) {
        expect(strings(viaApp.history[i]), strings(viaService.history[i]), reason: 'history item $i');
      }
    });
  });

  group('search', () {
    test('an entry is not found by a value that is only in a KPEX string', () {
      final file = _file();
      final entry = _passkeyEntry(file, withKpxcUserName: true);
      final filter = FilterCubit()..start(file.body.rootGroup.uuid.uuid, true);
      // Protected values are searched too, so the private key is only excluded by the passkey rule
      filter.updateTextOptions(SearchOptions(otherProtected: true, history: true));

      // The private key (protected), the relying party, and the KPEX username
      for (final text in [_privateKeyMarker, 'sign.passkey-test', 'passkey-user']) {
        filter.changeText(text);
        expect(filter.entryMatches(entry), isFalse, reason: 'searched "$text"');
      }
      // Values in ordinary fields still match
      filter.changeText('custom value');
      expect(filter.entryMatches(entry), isTrue);
      filter.changeText('example');
      expect(filter.entryMatches(entry), isTrue, reason: 'the title');
    });

    test('a KPEX string is not searched in the history either', () async {
      final file = await _reopen(_file());
      final entry = _passkeyEntry(file);
      final reopened = await _reopen(file);
      final stored = reopened.body.rootGroup.entries[entry.uuid.uuid]!;
      final cubit = EntryCubit()..startEditing(stored);
      cubit.removePasskey();
      cubit.endEditing(stored);
      expect(stored.history, isNotEmpty, reason: 'the old passkey strings are in the history');

      final filter = FilterCubit()..start(reopened.body.rootGroup.uuid.uuid, true);
      filter.updateTextOptions(SearchOptions(otherProtected: true, history: true));
      filter.changeText(_privateKeyMarker);
      expect(filter.entryMatches(stored), isFalse);
    });
  });

  group('passkey section', () {
    testWidgets('shows the site, the username and the creation date, and never the private key', (tester) async {
      final file = _file();
      final entry = _passkeyEntry(file);
      final cubit = EntryCubit()..startEditing(entry);
      await tester.pumpWidget(_page(cubit));

      final str = S.of(tester.element(find.byType(Scaffold)));
      expect(find.text(str.passkeySectionTitle), findsOneWidget);
      expect(find.text('sign.passkey-test.org'), findsOneWidget);
      expect(find.text('passkey-user'), findsOneWidget);
      expect(find.text(str.detCreated), findsOneWidget);
      expect(
        find.text(Jiffy.parseFromDateTime(DateTime.utc(2025, 1, 2, 3, 4, 5).toLocal()).yMMMMEEEEd),
        findsOneWidget,
      );
      expect(find.text(str.passkeyRemove), findsOneWidget);

      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        expect(text.data ?? '', isNot(contains(_privateKeyMarker)));
      }
    });

    testWidgets('is absent for an entry without a passkey', (tester) async {
      final file = _file();
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('Plain'));
      file.body.rootGroup.addEntry(entry);
      final cubit = EntryCubit()..startEditing(entry);
      await tester.pumpWidget(_page(cubit));

      expect(find.text(S.of(tester.element(find.byType(Scaffold))).passkeySectionTitle), findsNothing);
    });

    testWidgets('Remove passkey asks first and does nothing when cancelled', (tester) async {
      final file = _file();
      final entry = _passkeyEntry(file);
      final cubit = EntryCubit()..startEditing(entry);
      await tester.pumpWidget(_page(cubit));
      final str = S.of(tester.element(find.byType(Scaffold)));

      await tester.tap(find.text(str.passkeyRemove));
      await tester.pumpAndSettle();
      expect(find.text(str.passkeyRemoveConfirmTitle), findsOneWidget);

      await tester.tap(find.text(str.alertCancel));
      await tester.pumpAndSettle();
      expect((cubit.state as EntryLoaded).entry.passkey, isNotNull);
      expect((cubit.state as EntryLoaded).entry.isDirty, isFalse);
    });

    testWidgets('Remove passkey, once confirmed, removes the section and marks the entry as changed', (tester) async {
      final file = _file();
      final entry = _passkeyEntry(file);
      final cubit = EntryCubit()..startEditing(entry);
      await tester.pumpWidget(_page(cubit));
      final str = S.of(tester.element(find.byType(Scaffold)));

      await tester.tap(find.text(str.passkeyRemove));
      await tester.pumpAndSettle();
      await tester.tap(find.text(str.passkeyRemoveAction));
      await tester.pumpAndSettle();

      expect((cubit.state as EntryLoaded).entry.passkey, isNull);
      expect((cubit.state as EntryLoaded).entry.isDirty, isTrue);
      expect(find.text(str.passkeySectionTitle), findsNothing);
    });
  });

  group('F6: the site-unknown marker (section 4)', () {
    /// A saved passkey entry with the site-unknown marker, as a SignalPasskeys call leaves it.
    KdbxEntry markedEntry(KdbxFile file) {
      final entry = _passkeyEntry(file);
      entry.setString(KdbxKey(kPasskeySiteUnknownKey), PlainValue('2026-12-07T10:00:00Z'));
      return entry;
    }

    test('F6: a marked passkey has siteUnknown in its summary, and the marker is not a custom field', () {
      final file = _file();
      final entry = markedEntry(file);

      final vm = EditEntryViewModel.fromKdbxEntry(entry);
      expect(vm.passkey!.siteUnknown, isTrue);
      expect(vm.fields.map((f) => f.fieldKey), isNot(contains(kPasskeySiteUnknownKey)));
    });

    test('F6: an unmarked passkey has siteUnknown false', () {
      expect(EditEntryViewModel.fromKdbxEntry(_passkeyEntry(_file())).passkey!.siteUnknown, isFalse);
    });

    test('F6: an ordinary edit keeps the marker; Restore removes it when the entry is saved', () async {
      final file = await _reopen(_file());
      final entry = markedEntry(file);
      final reopened = await _reopen(file);
      final stored = reopened.body.rootGroup.entries[entry.uuid.uuid]!;

      final edit = EntryCubit()..startEditing(stored);
      edit.updateField(KdbxKey('Custom'), null, value: PlainValue('changed'));
      edit.endEditing(stored);
      expect(stored.getString(KdbxKey(kPasskeySiteUnknownKey)), isNotNull, reason: 'an ordinary save keeps it');

      final cubit = EntryCubit()..startEditing(stored);
      cubit.restorePasskeySiteMarker();
      expect((cubit.state as EntryLoaded).entry.passkey!.siteUnknown, isFalse);
      expect((cubit.state as EntryLoaded).entry.isDirty, isTrue);
      expect(
        stored.getString(KdbxKey(kPasskeySiteUnknownKey)),
        isNotNull,
        reason: 'nothing is written before the save',
      );
      cubit.endEditing(stored);

      expect(stored.getString(KdbxKey(kPasskeySiteUnknownKey)), isNull);
      expect(_kpexStrings(stored), isNotEmpty, reason: 'the passkey itself stays');
    });

    testWidgets('F6: a marked passkey shows the notice and Restore beside Remove passkey', (tester) async {
      final file = _file();
      final cubit = EntryCubit()..startEditing(markedEntry(file));
      await tester.pumpWidget(_page(cubit));
      final str = S.of(tester.element(find.byType(Scaffold)));

      expect(find.text(str.passkeySiteUnknownNotice), findsOneWidget);
      expect(find.text(str.passkeySiteUnknownRestore), findsOneWidget);
      expect(find.text(str.passkeyRemove), findsOneWidget);
    });

    testWidgets('F6: Restore clears the notice and marks the entry as changed', (tester) async {
      final file = _file();
      final cubit = EntryCubit()..startEditing(markedEntry(file));
      await tester.pumpWidget(_page(cubit));
      final str = S.of(tester.element(find.byType(Scaffold)));

      await tester.tap(find.text(str.passkeySiteUnknownRestore));
      await tester.pumpAndSettle();

      expect(find.text(str.passkeySiteUnknownNotice), findsNothing);
      expect(find.text(str.passkeySiteUnknownRestore), findsNothing);
      expect(find.text(str.passkeyRemove), findsOneWidget, reason: 'Remove passkey is still there');
      expect((cubit.state as EntryLoaded).entry.passkey!.siteUnknown, isFalse);
      expect((cubit.state as EntryLoaded).entry.isDirty, isTrue);
    });

    testWidgets('F6: an unmarked passkey shows no notice and no Restore', (tester) async {
      final file = _file();
      final cubit = EntryCubit()..startEditing(_passkeyEntry(file));
      await tester.pumpWidget(_page(cubit));
      final str = S.of(tester.element(find.byType(Scaffold)));

      expect(find.text(str.passkeySiteUnknownNotice), findsNothing);
      expect(find.text(str.passkeySiteUnknownRestore), findsNothing);
      expect(find.text(str.passkeyRemove), findsOneWidget);
    });
  });
}
