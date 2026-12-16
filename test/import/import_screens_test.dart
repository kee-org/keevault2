import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/input/import_input.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/widgets/import/import_file_source.dart';
import 'package:keevault/widgets/import/import_format_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Returns the file it is given, as if the user had picked it.
class _FakeSource implements ImportFileSource {
  ImportInput? next;

  @override
  Future<ImportInput?> pick({List<String>? allowedExtensions}) async => next;
}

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

/// A real [VaultCubit] whose state the test can set. Importing uses the real [VaultCubit.importExternal].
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

  void show(VaultState state) => emit(state);
}

ImportInput _fixture(String path) {
  final name = path.split('/').last;
  return ImportInput(name, File('test/fixtures/import/$path').readAsBytesSync());
}

/// Lets the isolate that parses the file finish. A fake-async test cannot see its result otherwise.
Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 300 && finder.evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
}

/// Scrolls [finder] into view, then taps it. The narrow layout is taller than the test view.
Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
}

/// Every entry title in [group] and below it.
Iterable<String> _titlesIn(KdbxGroup group) sync* {
  for (final entry in group.entries.values) {
    yield entry.getString(KdbxKeyCommon.TITLE)!.getText();
  }
  for (final child in group.groups.values) {
    yield* _titlesIn(child);
  }
}

/// Lets the screen go away, for example when the route is popped.
Future<void> _waitGone(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 300 && finder.evaluate().isNotEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
}

void main() {
  late _FakeSource source;
  late ImportFileSource originalSource;
  late _TestVaultCubit vault;
  late EntryCubit entry;
  late KdbxFile file;
  final originalCapabilities = PlatformCapabilities.current;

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
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    originalSource = ImportFileSource.instance;
    source = _FakeSource();
    ImportFileSource.instance = source;
    // AES-KDF so the test needs no native Argon2 library
    file = KdbxFormat(
      null,
      null,
    ).create(Credentials(ProtectedValue.fromString('pw')), 'import screens test', header: KdbxHeader.createV3());
    entry = EntryCubit();
    vault = _TestVaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(),
      _FakeRemoteRepo(),
      LocalVaultRepository(QuickUnlocker(), storage: _MemoryStorage()),
      entry,
      () => false,
      GeneratorProfilesCubit(),
      AccountCubit(_FakeUserRepo()),
      AutocompleteCubit(),
    );
    vault.show(VaultLoaded(vaultFor(file)));
  });

  tearDown(() async {
    ImportFileSource.instance = originalSource;
    PlatformCapabilities.current = originalCapabilities;
    await vault.close();
    await entry.close();
  });

  /// Opens the screen for [format] the way the app does, by pushing it over a root page.
  Future<void> openScreen(WidgetTester tester, ImportFormatId format, {required bool wide}) async {
    tester.view.physicalSize = wide ? const Size(1200, 2400) : const Size(400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    PlatformCapabilities.current = wide
        ? PlatformCapabilities.forPlatform(isWeb: true)
        : PlatformCapabilities.forPlatform(isAndroid: true, iapGooglePlay: true);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: S.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => MultiBlocProvider(
                      providers: [
                        BlocProvider<VaultCubit>.value(value: vault),
                        BlocProvider<EntryCubit>.value(value: entry),
                      ],
                      child: ImportFormatScreen(format: format),
                    ),
                  ),
                ),
                child: const Text('open import'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open import'));
    await tester.pumpAndSettle();
  }

  Future<void> pickFile(WidgetTester tester, String path) async {
    source.next = _fixture(path);
    await _tap(tester, find.text(CurrentStrings.current.importChooseFile));
    await tester.pump();
  }

  for (final wide in [false, true]) {
    group(wide ? 'wide window' : 'narrow window', () {
      testWidgets('the CSV screen explains the columns and warns that the file is not protected', (tester) async {
        await openScreen(tester, ImportFormatId.csv, wide: wide);
        final s = CurrentStrings.current;
        expect(find.text(s.importFormatCsv), findsOneWidget);
        expect(find.text(s.importCsvColumnsIntro), findsOneWidget);
        expect(find.text(s.importCsvDescUserName), findsOneWidget);
        expect(find.text('User Name'), findsOneWidget);
        expect(find.text(s.importPlaintextWarning), findsOneWidget);
        expect(find.text(s.importChooseFile), findsOneWidget);
      });

      testWidgets('a CSV file shows its entries, groups and titles, and never a password', (tester) async {
        await openScreen(tester, ImportFormatId.csv, wide: wide);
        await pickFile(tester, 'generic_csv/basic.csv');
        await _waitFor(tester, find.text(CurrentStrings.current.importPreviewSummary(4, 3)));
        final s = CurrentStrings.current;
        expect(find.text(s.importPreviewSummary(4, 3)), findsOneWidget);
        expect(find.text('Example Bank'), findsOneWidget);
        expect(find.text('Router admin'), findsOneWidget);
        expect(find.text('No group entry'), findsOneWidget);
        expect(find.text(s.importConfirm(4)), findsOneWidget);
        for (final secret in ['Correct-Horse-1', 'Mail-Pa55word!', 'router-secret', 'bobs-password']) {
          expect(find.textContaining(secret), findsNothing, reason: 'the preview shows a password');
        }
      });

      testWidgets('a file missing a required column names the column in the error', (tester) async {
        await openScreen(tester, ImportFormatId.csv, wide: wide);
        await pickFile(tester, 'generic_csv/missing_required_column.csv');
        final s = CurrentStrings.current;
        await _waitFor(tester, find.text(s.importErrorMissingColumns('UserName')));
        expect(find.text(s.importErrorMissingColumns('UserName')), findsOneWidget);
        expect(find.text(s.importConfirm(1)), findsNothing);
        // The instructions stay visible above the error
        expect(find.text(s.importCsvColumnsIntro), findsOneWidget);
      });

      testWidgets('a header-only file has nothing to import and no import button', (tester) async {
        await openScreen(tester, ImportFormatId.csv, wide: wide);
        await pickFile(tester, 'generic_csv/header_only.csv');
        final s = CurrentStrings.current;
        await _waitFor(tester, find.text(s.importNothingToImport));
        expect(find.text(s.importNothingToImport), findsOneWidget);
        // No import button appears, only Choose a different file
        expect(find.text(s.importChooseDifferentFile), findsOneWidget);
        expect(find.textContaining('Import '), findsNothing);
      });

      testWidgets('importing adds the entries as one new group and leaves the screen for the completion page', (
        tester,
      ) async {
        await openScreen(tester, ImportFormatId.csv, wide: wide);
        await pickFile(tester, 'generic_csv/basic.csv');
        final s = CurrentStrings.current;
        await _waitFor(tester, find.text(s.importConfirm(4)));
        await _tap(tester, find.text(s.importConfirm(4)));
        await tester.pump();
        // The screen pops back to the first route, where the completion page is shown
        await _waitGone(tester, find.text(s.importConfirm(4)));
        expect(find.text(s.importConfirm(4)), findsNothing);
        expect(find.text('open import'), findsOneWidget);

        final root = file.body.rootGroup;
        final imported = root.groups.values.where((g) => g.name.get()!.startsWith('Imported from'));
        expect(imported, hasLength(1));
        expect(
          _titlesIn(imported.single),
          unorderedEquals(['Example Bank', 'Example Mail', 'Router admin', 'No group entry']),
        );
        expect(vault.state, isA<VaultImported>());
      });

      testWidgets('the import and file buttons are disabled when the vault is not loaded', (tester) async {
        await openScreen(tester, ImportFormatId.csv, wide: wide);
        await pickFile(tester, 'generic_csv/basic.csv');
        final s = CurrentStrings.current;
        await _waitFor(tester, find.text(s.importConfirm(4)));
        expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, s.importConfirm(4))).onPressed, isNotNull);

        vault.show(const VaultOpening());
        await tester.pump();
        expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, s.importConfirm(4))).onPressed, isNull);
        expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, s.importChooseFile)).onPressed, isNull);
      });
    });
  }

  testWidgets('with no loaded vault the file cannot be chosen at all', (tester) async {
    vault.show(const VaultOpening());
    await openScreen(tester, ImportFormatId.csv, wide: false);
    final button = tester.widget<FilledButton>(find.widgetWithText(FilledButton, CurrentStrings.current.importChooseFile));
    expect(button.onPressed, isNull);
  });

  testWidgets('a LastPass file on the Chrome screen offers LastPass, and switching shows the LastPass preview', (
    tester,
  ) async {
    await openScreen(tester, ImportFormatId.chrome, wide: false);
    await pickFile(tester, 'lastpass/lastpass_export.csv');
    final s = CurrentStrings.current;
    await _waitFor(tester, find.text(s.importLooksLike(s.importFormatLastPass)));
    expect(find.text(s.importLooksLike(s.importFormatLastPass)), findsOneWidget);
    await _tap(tester, find.text(s.importAsFormat(s.importFormatLastPass)));
    await _waitFor(tester, find.text(s.importFormatLastPass));
    expect(find.text(s.importLooksLike(s.importFormatLastPass)), findsNothing);
    expect(find.text(s.importFormatLastPass), findsWidgets);
    expect(find.text(s.importLastPassInstructions1), findsOneWidget);
    expect(find.text(s.importChromeInstructions1), findsNothing);
  });

  // The LastPass parse fails on a Chrome file (it lacks LastPass's required columns). The banner still appears
  // because the cubit reports the lookalike for a failed parse too.
  testWidgets('a Chrome file on the LastPass screen offers Chrome, and switching shows the Chrome preview', (
    tester,
  ) async {
    await openScreen(tester, ImportFormatId.lastpass, wide: false);
    await pickFile(tester, 'chrome/chrome_passwords.csv');
    final s = CurrentStrings.current;
    await _waitFor(tester, find.text(s.importLooksLike(s.importFormatChrome)));
    expect(find.text(s.importLooksLike(s.importFormatChrome)), findsOneWidget);
    // The instructions for the chosen format stay visible above the banner
    expect(find.text(s.importLastPassInstructions1), findsOneWidget);

    await _tap(tester, find.text(s.importAsFormat(s.importFormatChrome)));
    await _waitFor(tester, find.text(s.importPreviewSummary(6, 0)));
    expect(find.text(s.importPreviewSummary(6, 0)), findsOneWidget);
    expect(find.text(s.importLooksLike(s.importFormatChrome)), findsNothing);
    expect(find.text(s.importChromeInstructions1), findsOneWidget);
    expect(find.text(s.importLastPassInstructions1), findsNothing);
  });

  testWidgets('a password-protected Bitwarden file asks for the password and then previews', (tester) async {
    await openScreen(tester, ImportFormatId.bitwarden, wide: false);
    await pickFile(tester, 'bitwarden/bitwarden_encrypted_pbkdf2.json');
    final s = CurrentStrings.current;
    await _waitFor(tester, find.text(s.importPasswordPrompt));
    expect(find.text(s.importPasswordPrompt), findsOneWidget);
    expect(find.text(s.importWrongPassword), findsNothing);

    await tester.enterText(find.byType(TextField), 'wrong-password');
    await _tap(tester, find.text(s.unlock));
    await _waitFor(tester, find.text(s.importWrongPassword));
    expect(find.text(s.importWrongPassword), findsOneWidget);
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.controller.text, 'wrong-password');
    expect(field.controller.selection, const TextSelection(baseOffset: 0, extentOffset: 14));
    await tester.enterText(find.byType(TextField), 'f');
    await tester.pumpAndSettle();
    expect(find.text(s.importWrongPassword), findsNothing);

    await tester.enterText(find.byType(TextField), 'fixture-password');
    await _tap(tester, find.text(s.unlock));
    await _waitFor(tester, find.text(s.importChooseDifferentFile));
    expect(find.text(s.importPasswordPrompt), findsNothing);
    expect(find.text(s.importWrongPassword), findsNothing);
  });
}
