import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/import_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/import/formats/chrome_csv.dart';
import 'package:keevault/import/formats/generic_csv.dart';
import 'package:keevault/import/formats/lastpass_csv.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/import_input.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/widgets/import/import_file_source.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Returns the bytes it was given, or null, as if the user picked a file or cancelled.
class _FakeSource implements ImportFileSource {
  ImportInput? next;
  int picks = 0;

  @override
  Future<ImportInput?> pick({List<String>? allowedExtensions}) async {
    picks++;
    return next;
  }
}

/// Encrypted like Bitwarden's password-protected export: needs a password, rejects a wrong one.
class _FakeEncryptedFormat extends ImportFormat {
  @override
  ImportFormatId get id => ImportFormatId.bitwarden;

  @override
  List<String> get fileExtensions => const ['json'];

  @override
  ImportDetection detect(ImportInput input) => ImportDetection.no;

  @override
  bool needsPassword(ImportInput input) => true;

  @override
  Future<ImportBatch> parse(ImportInput input, {String? password}) async {
    if (password == null) throw const ImportPasswordRequired();
    if (password != 'right') throw const ImportWrongPassword();
    return ImportBatch(
      ImportFormatId.bitwarden,
      items: [ImportedItem(title: 'Decrypted', password: 'secret')],
    );
  }
}

/// A plain format with a fixed detection result and a one-item batch.
class _FakeFormat extends ImportFormat {
  final ImportFormatId _id;
  final ImportDetection _detection;

  _FakeFormat(this._id, this._detection);

  @override
  ImportFormatId get id => _id;

  @override
  List<String> get fileExtensions => const ['txt'];

  @override
  ImportDetection detect(ImportInput input) => _detection;

  @override
  Future<ImportBatch> parse(ImportInput input, {String? password}) async {
    return ImportBatch(_id, items: [ImportedItem(title: _id.key)]);
  }
}

ImportInput _fixture(String name) {
  final bytes = File('test/fixtures/import/generic_csv/$name').readAsBytesSync();
  return ImportInput(name, bytes);
}

/// A fixture under test/fixtures/import, for example `chrome/chrome_passwords.csv`.
ImportInput _importFixture(String path) {
  final name = path.split('/').last;
  return ImportInput(name, File('test/fixtures/import/$path').readAsBytesSync());
}

ImportInput _bytes(String name, String text) => ImportInput(name, Uint8List.fromList(text.codeUnits));

class _MemoryStorage implements VaultStorage {
  final Map<String, StoredBytes> files = {};

  @override
  Future<StoredBytes?> read(String key) async => files[key];
  @override
  Future<DateTime?> lastModified(String key) async => files[key]?.lastModified;
  @override
  Future<DateTime> write(String key, Uint8List bytes) async {
    final modified = DateTime.now();
    files[key] = StoredBytes(Uint8List.fromList(bytes), modified);
    return modified;
  }

  @override
  Future<bool> exists(String key) async => files.containsKey(key);
  @override
  Future<void> delete(String key) async => files.remove(key);
  @override
  Future<void> copy(String fromKey, String toKey) async => files[toKey] = files[fromKey]!;
  @override
  Future<List<String>> list(String prefix) async => files.keys.where((k) => k.startsWith(prefix)).toList();
}

class _FakeUserRepo implements UserRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRemoteRepo implements RemoteVaultRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestVaultCubit extends VaultCubit {
  _TestVaultCubit(
    super.userRepo,
    super.qu,
    super.remote,
    super.local,
    super.entry,
    super.isAutofilling,
    super.gen,
    super.account,
    super.autocomplete,
  );
}

void main() {
  late _FakeSource source;

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    // The app loads date symbols through the material localisations; Jiffy (used for the group name) needs them.
    await GlobalMaterialLocalizations.delegate.load(const Locale('en'));
    source = _FakeSource();
  });

  group('reading files', () {
    test('idle, then reading, then a preview for basic.csv', () async {
      final cubit = ImportCubit(ImportFormatId.csv, source: source, formats: [GenericCsvFormat()]);
      addTearDown(cubit.close);
      expect(cubit.state, isA<ImportIdle>());
      source.next = _fixture('basic.csv');

      final states = expectLater(
        cubit.stream,
        emitsInOrder([
          isA<ImportReading>(),
          isA<ImportPreviewReady>()
              .having((s) => s.format, 'format', ImportFormatId.csv)
              .having((s) => s.fileName, 'fileName', 'basic.csv')
              .having((s) => s.batch.items, 'items', hasLength(4))
              .having((s) => s.lookalike, 'lookalike', isNull),
        ]),
      );
      await cubit.pickFile();
      await states;
    });

    test('a cancelled picker leaves the state alone', () async {
      final cubit = ImportCubit(ImportFormatId.csv, source: source, formats: [GenericCsvFormat()]);
      addTearDown(cubit.close);
      source.next = null;
      await cubit.pickFile();
      expect(source.picks, 1);
      expect(cubit.state, isA<ImportIdle>());
    });

    test('a missing required column fails with the column name in the detail', () async {
      final cubit = ImportCubit(ImportFormatId.csv, source: source, formats: [GenericCsvFormat()]);
      addTearDown(cubit.close);
      await cubit.loadInput(_fixture('missing_required_column.csv'));
      expect(
        cubit.state,
        isA<ImportFailed>()
            .having((s) => s.code, 'code', ImportErrorCodes.missingColumns)
            .having((s) => s.detail, 'detail', contains('UserName'))
            .having((s) => s.format, 'format', ImportFormatId.csv),
      );
    });

    test('a header-only file is a preview with no items', () async {
      final cubit = ImportCubit(ImportFormatId.csv, source: source, formats: [GenericCsvFormat()]);
      addTearDown(cubit.close);
      await cubit.loadInput(_fixture('header_only.csv'));
      expect(cubit.state, isA<ImportPreviewReady>().having((s) => s.batch.items, 'items', isEmpty));
    });

    test('a file over the size limit fails before parsing', () async {
      final cubit = ImportCubit(ImportFormatId.csv, source: source, formats: [GenericCsvFormat()]);
      addTearDown(cubit.close);
      // Limits are checked against the real constant, so use the code path a too-large file would take.
      final big = ImportInput('big.csv', Uint8List(maxImportInputBytes + 1));
      await cubit.loadInput(big);
      expect(cubit.state, isA<ImportFailed>().having((s) => s.code, 'code', ImportErrorCodes.tooLarge));
    });
  });

  group('password', () {
    test('a wrong password is rejected inline, then the right one shows the preview', () async {
      final cubit = ImportCubit(ImportFormatId.bitwarden, source: source, formats: [_FakeEncryptedFormat()]);
      addTearDown(cubit.close);

      final states = expectLater(
        cubit.stream,
        emitsInOrder([
          isA<ImportReading>(),
          isA<ImportNeedsPassword>().having((s) => s.wrongPassword, 'wrong', isFalse),
          isA<ImportReading>(),
          isA<ImportNeedsPassword>().having((s) => s.wrongPassword, 'wrong', isTrue),
          isA<ImportReading>(),
          isA<ImportPreviewReady>().having((s) => s.batch.items.single.title, 'title', 'Decrypted'),
        ]),
      );
      await cubit.loadInput(_bytes('export.json', '{}'));
      await cubit.submitPassword('wrong');
      await cubit.submitPassword('right');
      await states;
    });
  });

  group('lookalike', () {
    test('another format whose detection says yes is offered when the chosen one says no', () async {
      final cubit = ImportCubit(
        ImportFormatId.lastpass,
        source: source,
        formats: [
          _FakeFormat(ImportFormatId.lastpass, ImportDetection.no),
          _FakeFormat(ImportFormatId.chrome, ImportDetection.yes),
        ],
      );
      addTearDown(cubit.close);
      await cubit.loadInput(_bytes('passwords.csv', 'anything'));
      expect(
        cubit.state,
        isA<ImportPreviewReady>()
            .having((s) => s.format, 'format', ImportFormatId.lastpass)
            .having((s) => s.lookalike, 'lookalike', ImportFormatId.chrome),
      );
    });

    test('a failed parse still offers the format the file looks like', () async {
      final cubit = ImportCubit(
        ImportFormatId.lastpass,
        source: source,
        formats: [LastPassCsvFormat(), ChromeCsvFormat()],
      );
      addTearDown(cubit.close);
      // A Chrome export has no LastPass columns, so the LastPass parse fails.
      await cubit.loadInput(_importFixture('chrome/chrome_passwords.csv'));
      expect(
        cubit.state,
        isA<ImportFailed>()
            .having((s) => s.code, 'code', ImportErrorCodes.missingColumns)
            .having((s) => s.format, 'format', ImportFormatId.lastpass)
            .having((s) => s.lookalike, 'lookalike', ImportFormatId.chrome),
      );
    });

    test('a failure that is about the file itself has no lookalike', () async {
      final cubit = ImportCubit(
        ImportFormatId.lastpass,
        source: source,
        formats: [LastPassCsvFormat(), ChromeCsvFormat()],
      );
      addTearDown(cubit.close);
      // The quoted field on the second line is never closed. No other format can read that.
      await cubit.loadInput(_bytes('passwords.csv', 'name,url,username,password,note\n"open,a,b,c,d\n'));
      expect(
        cubit.state,
        isA<ImportFailed>()
            .having((s) => s.code, 'code', ImportErrorCodes.unterminatedQuote)
            .having((s) => s.lookalike, 'lookalike', isNull),
      );
    });

    test('a missing column on a file no other format claims has no lookalike', () async {
      final cubit = ImportCubit(ImportFormatId.csv, source: source, formats: [GenericCsvFormat(), ChromeCsvFormat()]);
      addTearDown(cubit.close);
      await cubit.loadInput(_fixture('missing_required_column.csv'));
      expect(
        cubit.state,
        isA<ImportFailed>()
            .having((s) => s.code, 'code', ImportErrorCodes.missingColumns)
            .having((s) => s.lookalike, 'lookalike', isNull),
      );
    });

    test('a header-only Chrome file on the Chrome format is a preview with no lookalike', () async {
      final cubit = ImportCubit(
        ImportFormatId.chrome,
        source: source,
        formats: [ChromeCsvFormat(), LastPassCsvFormat()],
      );
      addTearDown(cubit.close);
      await cubit.loadInput(_bytes('passwords.csv', 'name,url,username,password,note\n'));
      expect(
        cubit.state,
        isA<ImportPreviewReady>()
            .having((s) => s.batch.items, 'items', isEmpty)
            .having((s) => s.lookalike, 'lookalike', isNull),
      );
    });
  });

  group('switchFormat, reset', () {
    test('switching re-reads the retained file with the other format', () async {
      final cubit = ImportCubit(
        ImportFormatId.csv,
        source: source,
        formats: [GenericCsvFormat(), _FakeFormat(ImportFormatId.lastpass, ImportDetection.no)],
      );
      addTearDown(cubit.close);
      await cubit.loadInput(_fixture('basic.csv'));
      expect(cubit.state, isA<ImportPreviewReady>().having((s) => s.batch.items, 'items', hasLength(4)));

      await cubit.switchFormat(ImportFormatId.lastpass);
      expect(cubit.format, ImportFormatId.lastpass);
      expect(
        cubit.state,
        isA<ImportPreviewReady>()
            .having((s) => s.format, 'format', ImportFormatId.lastpass)
            .having((s) => s.batch.items.single.title, 'title', 'lastpass'),
      );
    });

    test('an unregistered format id is a StateError', () {
      expect(
        () => ImportCubit(ImportFormatId.apple, source: source, formats: [GenericCsvFormat()]),
        throwsA(isA<StateError>()),
      );
    });

    test('reset drops the preview and returns to idle', () async {
      final cubit = ImportCubit(ImportFormatId.csv, source: source, formats: [GenericCsvFormat()]);
      addTearDown(cubit.close);
      await cubit.loadInput(_fixture('basic.csv'));
      cubit.reset();
      expect(cubit.state, isA<ImportIdle>());
      // Nothing is left to switch to, so this does not re-read anything.
      await cubit.switchFormat(ImportFormatId.csv);
      expect(cubit.state, isA<ImportIdle>());
    });
  });

  group('confirm', () {
    late KdbxFile file;

    LocalVaultFile vaultFor(KdbxFile f) => LocalVaultFile(
      VaultFileVersions(
        current: f,
        remoteMergeTargetLocked: LockedVaultFile(Uint8List(0), DateTime.now(), f.credentials, null, null),
      ),
      DateTime.now(),
      DateTime.now(),
      f.body.rootGroup.uuid.uuid,
      null,
      null,
    );

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await Settings.init(cacheProvider: SharePreferenceCache());
      // AES-KDF so the test needs no native Argon2 library
      file = KdbxFormat(
        null,
        null,
      ).create(Credentials(ProtectedValue.fromString('pw')), 'import cubit test', header: KdbxHeader.createV3());
      file.body.rootGroup.addEntry(
        KdbxEntry.create(file, file.body.rootGroup)..setString(KdbxKeyCommon.TITLE, PlainValue('before')),
      );
      file.onSaved();
    });

    test('imports the preview into a new group, emits VaultImported, and forgets the batch', () async {
      final vaultCubit = _TestVaultCubit(
        _FakeUserRepo(),
        QuickUnlocker(),
        _FakeRemoteRepo(),
        LocalVaultRepository(QuickUnlocker(), storage: _MemoryStorage()),
        EntryCubit(),
        () => false,
        GeneratorProfilesCubit(),
        AccountCubit(_FakeUserRepo()),
        AutocompleteCubit(),
      );
      addTearDown(vaultCubit.close);
      final destination = vaultFor(file);
      final cubit = ImportCubit(ImportFormatId.csv, source: source, formats: [GenericCsvFormat()]);
      addTearDown(cubit.close);
      await cubit.loadInput(_fixture('basic.csv'));

      final vaultStates = expectLater(
        vaultCubit.stream,
        emitsInOrder([
          isA<VaultImporting>(),
          isA<VaultImported>().having((s) => s.fromPlaintext, 'fromPlaintext', isTrue),
        ]),
      );
      await cubit.confirm(
        vaultCubit: vaultCubit,
        destination: destination,
        sourceName: 'CSV file',
        now: DateTime(2026, 11, 5, 14, 3),
      );
      await vaultStates;

      expect(cubit.state, isA<ImportInProgress>());
      final groups = file.body.rootGroup.groups.values.where(
        (g) => g.name.get() == 'Imported from CSV file 5 Nov 2026 14:03',
      );
      expect(groups, hasLength(1));
      final titles = _allTitles(groups.single);
      expect(titles, containsAll(['Example Bank', 'Example Mail', 'Router admin', 'No group entry']));

      // The batch was dropped, so a second confirm does nothing.
      await cubit.confirm(vaultCubit: vaultCubit, destination: destination, sourceName: 'CSV file');
      expect(cubit.state, isA<ImportInProgress>());
    });
  });
}

List<String> _allTitles(KdbxGroup group) {
  final titles = <String>[];
  for (final entry in group.entries.values) {
    titles.add(entry.getString(KdbxKeyCommon.TITLE)!.getText());
  }
  for (final child in group.groups.values) {
    titles.addAll(_allTitles(child));
  }
  return titles;
}
