import 'dart:async';
import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/argon2_params.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/extension_methods.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/kdf/argon2_factory.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/vault_settings/vault_settings.dart';
import 'package:keevault/widgets/vault_settings.dart';
import 'package:matomo_tracker/matomo_tracker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:public_suffix/public_suffix.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The vault settings screen. VaultSettingsForm is tested on its own (it takes the starting settings and a save callback);
// VaultSettingsWidget, which connects it to the open vault, is tested with a real cubit.

final _credentials = Credentials(ProtectedValue.fromString('pw'));

VaultSettings _settings({
  String name = 'Test vault',
  bool showPlaceholderOption = false,
  bool placeholdersEnabled = false,
  VaultKdfSettings? kdf,
  Map<String, MatchAccuracy> overrides = const {},
}) {
  final file = KdbxFormat().create(_credentials, name);
  file.body.meta.historyMaxSize.set(1024 * 1024);
  final browser = file.body.meta.browserSettings;
  file.body.meta.browserSettings = browser.copyWith(
    displayGlobalPlaceholderOption: showPlaceholderOption,
    defaultPlaceholderHandling: placeholdersEnabled ? 'Enabled' : 'Disabled',
  );
  final read = VaultSettings.read(file);
  return read.copyWith(kdf: kdf ?? read.kdf, matchedUrlAccuracyOverrides: overrides);
}

class _Saves {
  final saved = <({VaultSettings draft, VaultSettings initial})>[];
  Completer<bool>? hold;
  bool result = true;

  Future<bool> call(VaultSettings draft, VaultSettings initial) async {
    saved.add((draft: draft, initial: initial));
    if (hold != null) return await hold!.future;
    return result;
  }
}

class _FakeUserRepo implements UserRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRemoteRepo implements RemoteVaultRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
  void setState(VaultState s) => emit(s);
}

class _FakeArgon2 extends Argon2 {
  const _FakeArgon2();

  @override
  bool get isFfi => false;
  @override
  bool get isImplemented => true;

  @override
  Uint8List argon2(Argon2Arguments args) => Uint8List(args.length);

  @override
  Future<Uint8List> argon2Async(Argon2Arguments args) async => argon2(args);
}

Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  DefaultSuffixRules.initFromString(await rootBundle.loadString('assets/public_suffix_list.dat'));

  setUpAll(() async {
    argon2ForTesting = const _FakeArgon2();
    // The screen reports its views to Matomo. Opted out so that nothing is ever sent.
    SharedPreferences.setMockInitialValues({});
    await MatomoTracker.instance.initialize(
      siteId: '1',
      url: 'https://matomo.invalid/js/',
      optOut: true,
      pingInterval: null,
      userAgent: 'test',
      packageInfo: PackageInfo(appName: 'test', packageName: 'test', version: '1', buildNumber: '1'),
    );
  });
  tearDownAll(() => argon2ForTesting = null);

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
  });

  void size(WidgetTester tester, {double width = 800, double height = 4000}) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Widget app(Widget home, {List<BlocProvider> providers = const []}) {
    final materialApp = MaterialApp(
      localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: S.supportedLocales,
      home: home,
    );
    if (providers.isEmpty) return materialApp;
    return MultiBlocProvider(providers: providers, child: materialApp);
  }

  VaultSettingsForm form(
    VaultSettings initial,
    _Saves saves, {
    bool customBoostOffered = false,
    bool busy = false,
    bool related = false,
  }) => VaultSettingsForm(
    initial: initial,
    customBoostOffered: customBoostOffered,
    busy: busy,
    onSave: saves.call,
    onOpenImportExport: related ? () {} : null,
    onChangePassword: related ? () {} : null,
  );

  Future<void> pumpForm(WidgetTester tester, Widget form) async {
    await tester.pumpWidget(app(form));
    await tester.pump();
  }

  Finder saveButton() => find.widgetWithText(FilledButton, 'SAVE');
  bool saveEnabled(WidgetTester tester) => tester.widget<FilledButton>(saveButton()).onPressed != null;
  Finder byKey(String key) => find.byKey(ValueKey(key));
  // Pumps after each entry: moving the keyboard to another field right after an edit that rebuilds the form can lose it
  Future<void> enter(WidgetTester tester, String key, String text) async {
    await tester.enterText(byKey(key), text);
    await tester.pump();
  }

  group('the form', () {
    testWidgets('the title is the vault name followed by settings', (tester) async {
      size(tester);
      await pumpForm(tester, form(_settings(name: 'Family vault'), _Saves()));
      expect(find.text('Family vault settings'), findsOneWidget);
    });

    for (final width in [400.0, 1400.0]) {
      testWidgets(
        'Save is always visible, in a ${width < 800 ? 'compact' : 'wide'} window, and disabled until a change',
        (tester) async {
          size(tester, width: width);
          await pumpForm(tester, form(_settings(), _Saves()));
          expect(saveButton(), findsOneWidget);
          expect(saveEnabled(tester), isFalse);

          await tester.tap(byKey('vault-settings-bin'));
          await tester.pump();
          expect(saveButton(), findsOneWidget);
          expect(saveEnabled(tester), isTrue);
        },
      );
    }

    testWidgets('Save is disabled again when the change is undone, and when a value is invalid', (tester) async {
      size(tester);
      await pumpForm(tester, form(_settings(), _Saves()));

      await tester.tap(byKey('vault-settings-bin'));
      await tester.pump();
      expect(saveEnabled(tester), isTrue);
      await tester.tap(byKey('vault-settings-bin'));
      await tester.pump();
      expect(saveEnabled(tester), isFalse);

      // A blank name
      await tester.enterText(byKey('vault-settings-name'), '   ');
      await tester.pump();
      expect(saveEnabled(tester), isFalse);
      expect(find.text('This field is required'), findsOneWidget);
      await tester.enterText(byKey('vault-settings-name'), 'Renamed');
      await tester.pump();
      expect(saveEnabled(tester), isTrue);

      // History limits
      await tester.enterText(byKey('vault-settings-history-items'), '0');
      await tester.pump();
      expect(saveEnabled(tester), isFalse);
      expect(find.text('Enter a number between 1 and 999'), findsOneWidget);
      await tester.enterText(byKey('vault-settings-history-items'), '1000');
      await tester.pump();
      expect(saveEnabled(tester), isFalse);
      await tester.enterText(byKey('vault-settings-history-items'), '999');
      await tester.pump();
      expect(saveEnabled(tester), isTrue);

      await tester.enterText(byKey('vault-settings-history-size'), '2049');
      await tester.pump();
      expect(saveEnabled(tester), isFalse);
      expect(find.text('Enter a number between 1 and 2048'), findsOneWidget);
      await tester.enterText(byKey('vault-settings-history-size'), '');
      await tester.pump();
      expect(saveEnabled(tester), isFalse);
      await tester.enterText(byKey('vault-settings-history-size'), '2048');
      await tester.pump();
      expect(saveEnabled(tester), isTrue);
    });

    testWidgets('Save is disabled while the vault is busy', (tester) async {
      size(tester);
      final saves = _Saves();
      final initial = _settings();
      await pumpForm(tester, form(initial, saves));
      await tester.tap(byKey('vault-settings-bin'));
      await tester.pump();
      expect(saveEnabled(tester), isTrue);

      await tester.pumpWidget(app(form(initial, saves, busy: true)));
      await tester.pump();
      expect(saveButton(), findsOneWidget);
      expect(saveEnabled(tester), isFalse);
    });

    testWidgets('turning the bin off says that deleted items are removed permanently', (tester) async {
      size(tester);
      await pumpForm(tester, form(_settings(), _Saves()));
      expect(find.text('Deleted entries and groups are removed permanently'), findsNothing);
      await tester.tap(byKey('vault-settings-bin'));
      await tester.pump();
      expect(find.text('Deleted entries and groups are removed permanently'), findsOneWidget);
    });

    testWidgets('Backup generated passwords is off by default, explained, and can be turned on and saved', (
      tester,
    ) async {
      size(tester);
      final saves = _Saves();
      await pumpForm(tester, form(_settings(), saves));
      final toggle = byKey('vault-settings-backup-generated-passwords');
      await tester.scrollUntilVisible(toggle, 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Password generator'), findsOneWidget);
      expect(find.text('Backup generated passwords'), findsOneWidget);
      expect(find.textContaining('"Generated password backups" group'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect(saveEnabled(tester), isFalse);

      await tester.tap(toggle);
      await tester.pump();
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      expect(saveEnabled(tester), isTrue);
      await tester.tap(saveButton());
      await tester.pump();
      expect(saves.saved.single.draft.backupGeneratedPasswords, isTrue);
      expect(saves.saved.single.draft.copyWith(backupGeneratedPasswords: false), saves.saved.single.initial);
    });

    testWidgets('Save passes the trimmed draft and the starting settings, shows progress, and then rests', (
      tester,
    ) async {
      size(tester);
      final saves = _Saves()..hold = Completer<bool>();
      final initial = _settings();
      await pumpForm(tester, form(initial, saves));

      await tester.enterText(byKey('vault-settings-name'), '  New name ');
      await tester.enterText(byKey('vault-settings-default-username'), 'me@example.com');
      await tester.pump();
      await tester.tap(saveButton());
      await tester.pump();

      expect(saves.saved, hasLength(1));
      expect(saves.saved.single.draft.name, 'New name');
      expect(saves.saved.single.draft.defaultUserName, 'me@example.com');
      expect(saves.saved.single.initial, initial);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(saveEnabled(tester), isFalse, reason: 'no second save while one is running');

      saves.hold!.complete(true);
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(saveEnabled(tester), isFalse, reason: 'nothing left to save');
      expect(find.text('New name settings'), findsOneWidget);

      // A later change is compared with what was saved
      await tester.tap(byKey('vault-settings-bin'));
      await tester.pump();
      expect(saveEnabled(tester), isTrue);
      saves.hold = null;
      await tester.tap(saveButton());
      await tester.pump();
      expect(saves.saved.last.initial.name, 'New name');
      expect(saves.saved.last.draft.recycleBinEnabled, isFalse);
    });

    testWidgets('a save that fails leaves the draft and Save enabled', (tester) async {
      size(tester);
      final saves = _Saves()..result = false;
      await pumpForm(tester, form(_settings(), saves));
      await tester.tap(byKey('vault-settings-bin'));
      await tester.pump();
      await tester.tap(saveButton());
      await tester.pump();
      expect(saves.saved, hasLength(1));
      expect(saveEnabled(tester), isTrue);
    });

    group('domain overrides', () {
      Future<void> add(WidgetTester tester, String text) async {
        await tester.enterText(byKey('vault-settings-new-override'), text);
        await tester.tap(byKey('vault-settings-add-override'));
        await tester.pump();
      }

      testWidgets('are always shown, empty to begin with', (tester) async {
        size(tester);
        await pumpForm(tester, form(_settings(), _Saves()));
        expect(find.text('Overrides for web pages on certain domains'), findsOneWidget);
        expect(find.text('No overrides'), findsOneWidget);
      });

      testWidgets('an address with no registrable domain is rejected and nothing is added', (tester) async {
        size(tester);
        await pumpForm(tester, form(_settings(), _Saves()));
        for (final bad in ['localhost', 'co.uk', '192.168.0.1', 'two words.com', '', 'me@example.com']) {
          await add(tester, bad);
          expect(
            find.text('Enter a website address that has a registrable domain, such as example.com'),
            findsOneWidget,
            reason: bad,
          );
          expect(find.text('No overrides'), findsOneWidget, reason: bad);
        }
        expect(saveEnabled(tester), isFalse);
      });

      testWidgets('a valid address is normalised to its registrable domain and enables Save', (tester) async {
        size(tester);
        final saves = _Saves();
        await pumpForm(tester, form(_settings(), saves));
        await add(tester, 'https://Login.Example.co.uk/path?x=1');
        expect(find.text('example.co.uk'), findsOneWidget);
        expect(find.text('No overrides'), findsNothing);
        expect(find.text('Enter a website address that has a registrable domain, such as example.com'), findsNothing);
        expect(saveEnabled(tester), isTrue);

        await tester.tap(saveButton());
        await tester.pump();
        expect(saves.saved.single.draft.matchedUrlAccuracyOverrides, {'example.co.uk': MatchAccuracy.Domain});
      });

      testWidgets('a duplicate is rejected, even when typed differently', (tester) async {
        size(tester);
        await pumpForm(tester, form(_settings(overrides: {'bank.com': MatchAccuracy.Exact}), _Saves()));
        await add(tester, 'www.BANK.com');
        expect(find.text('bank.com is already in the list'), findsOneWidget);
        expect(find.text('bank.com'), findsOneWidget);
      });

      testWidgets('the method can be changed and an override deleted', (tester) async {
        size(tester);
        final saves = _Saves();
        await pumpForm(tester, form(_settings(overrides: {'bank.com': MatchAccuracy.Exact}), saves));

        // Change the method of the only override
        await tester.tap(
          find.descendant(
            of: byKey('vault-settings-override-bank.com'),
            matching: find.byType(DropdownButton<MatchAccuracy>),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hostname').last);
        await tester.pumpAndSettle();
        expect(saveEnabled(tester), isTrue);
        await tester.tap(saveButton());
        await tester.pump();
        expect(saves.saved.single.draft.matchedUrlAccuracyOverrides, {'bank.com': MatchAccuracy.Hostname});

        // Delete it
        await tester.tap(find.byTooltip('Remove override for bank.com'));
        await tester.pump();
        expect(find.text('No overrides'), findsOneWidget);
        await tester.tap(saveButton());
        await tester.pump();
        expect(saves.saved.last.draft.matchedUrlAccuracyOverrides, isEmpty);
      });

      testWidgets('an override set back to the saved list is not a change', (tester) async {
        size(tester);
        await pumpForm(tester, form(_settings(overrides: {'bank.com': MatchAccuracy.Exact}), _Saves()));
        await tester.tap(find.byTooltip('Remove override for bank.com'));
        await tester.pump();
        expect(saveEnabled(tester), isTrue);
        await add(tester, 'bank.com');
        // Added back with the default accuracy for new entries, which is not what was saved
        expect(saveEnabled(tester), isTrue);
      });
    });

    testWidgets('the default match accuracy is chosen from three explained options', (tester) async {
      size(tester);
      final saves = _Saves();
      await pumpForm(tester, form(_settings(), saves));
      expect(find.text('The URL only needs to be part of the same domain to match.'), findsOneWidget);
      expect(find.text('The URL must match the hostname (domain and subdomains) and port.'), findsOneWidget);
      expect(find.text('The URL must match exactly including full path and query string.'), findsOneWidget);
      expect(find.textContaining('we\'ll use Hostname matching on mobile'), findsNothing);

      await tester.tap(byKey('vault-settings-accuracy-Exact'));
      await tester.pump();
      expect(find.textContaining('we\'ll use Hostname matching on mobile'), findsOneWidget);
      await tester.tap(saveButton());
      await tester.pump();
      expect(saves.saved.single.draft.defaultMatchAccuracy, MatchAccuracy.Exact);
    });

    group('placeholders', () {
      testWidgets('are not offered unless the file asks for it or they are on', (tester) async {
        size(tester);
        await pumpForm(tester, form(_settings(), _Saves()));
        expect(byKey('vault-settings-placeholders'), findsNothing);
        expect(find.text('Placeholders'), findsNothing);
      });

      testWidgets('are offered, with the warning only while on, when the file asks for it', (tester) async {
        size(tester);
        final saves = _Saves();
        await pumpForm(tester, form(_settings(showPlaceholderOption: true), saves));
        expect(byKey('vault-settings-placeholders'), findsOneWidget);
        expect(find.text('More information'), findsNothing);

        await tester.tap(byKey('vault-settings-placeholders'));
        await tester.pump();
        expect(find.textContaining('malicious or compromised websites'), findsOneWidget);
        expect(find.text('More information'), findsOneWidget);
        await tester.tap(saveButton());
        await tester.pump();
        expect(saves.saved.single.draft.placeholdersEnabled, isTrue);
      });

      testWidgets('that are already on are offered, so they can be turned off', (tester) async {
        size(tester);
        await pumpForm(tester, form(_settings(placeholdersEnabled: true), _Saves()));
        expect(byKey('vault-settings-placeholders'), findsOneWidget);
        expect(tester.widget<SwitchListTile>(byKey('vault-settings-placeholders')).value, isTrue);
        expect(find.text('More information'), findsOneWidget);
      });
    });

    group('password security boost', () {
      Future<void> openBoostMenu(WidgetTester tester) async {
        await tester.tap(byKey('vault-settings-boost'));
        await tester.pumpAndSettle();
      }

      testWidgets('shows the current preset and offers the five presets', (tester) async {
        size(tester);
        await pumpForm(tester, form(_settings(kdf: VaultKdfSettings.preset(Argon2BoostLevel.medium)), _Saves()));
        expect(find.descendant(of: byKey('vault-settings-boost'), matching: find.text('Medium')), findsOneWidget);
        expect(find.textContaining('Argon2: 1 iteration, 25 MiB of memory, parallelism 4'), findsOneWidget);
        await openBoostMenu(tester);
        for (final label in ['Very high', 'High', 'Medium', 'Low', 'Very low']) {
          expect(find.text(label), findsWidgets, reason: label);
        }
        expect(find.text('Custom'), findsNothing);
      });

      testWidgets('choosing a preset changes the draft and Save passes it on', (tester) async {
        size(tester);
        final saves = _Saves();
        await pumpForm(tester, form(_settings(kdf: VaultKdfSettings.preset(Argon2BoostLevel.medium)), saves));
        await openBoostMenu(tester);
        await tester.tap(find.text('Very high').last);
        await tester.pumpAndSettle();
        expect(saveEnabled(tester), isTrue);
        await tester.tap(saveButton());
        await tester.pump();
        expect(saves.saved.single.draft.kdf, VaultKdfSettings.preset(Argon2BoostLevel.veryHigh));
      });

      testWidgets('Custom is not offered when the stage does not allow it and the vault is not custom', (tester) async {
        size(tester);
        await pumpForm(
          tester,
          form(_settings(kdf: VaultKdfSettings.preset(Argon2BoostLevel.low)), _Saves(), customBoostOffered: false),
        );
        await openBoostMenu(tester);
        expect(find.text('Custom'), findsNothing);
      });

      testWidgets('Custom is offered when allowed, with validated fields', (tester) async {
        size(tester);
        final saves = _Saves();
        await pumpForm(
          tester,
          form(_settings(kdf: VaultKdfSettings.preset(Argon2BoostLevel.low)), saves, customBoostOffered: true),
        );
        expect(byKey('vault-settings-kdf-iterations'), findsNothing);
        await openBoostMenu(tester);
        await tester.tap(find.text('Custom').last);
        await tester.pumpAndSettle();

        // Started from what the vault has now
        expect(byKey('vault-settings-kdf-iterations'), findsOneWidget);
        expect(tester.widget<TextField>(byKey('vault-settings-kdf-iterations')).controller!.text, '1');
        expect(tester.widget<TextField>(byKey('vault-settings-kdf-memory')).controller!.text, '10');
        expect(tester.widget<TextField>(byKey('vault-settings-kdf-parallelism')).controller!.text, '4');
        expect(saveEnabled(tester), isFalse, reason: 'same values as the current preset');

        await enter(tester, 'vault-settings-kdf-memory', '76');
        expect(find.text('Enter a number between 1 and 75'), findsOneWidget);
        expect(saveEnabled(tester), isFalse);
        await enter(tester, 'vault-settings-kdf-memory', '30');
        await enter(tester, 'vault-settings-kdf-iterations', '0');
        expect(find.text('Enter a number between 1 and 100'), findsOneWidget);
        expect(saveEnabled(tester), isFalse);
        await enter(tester, 'vault-settings-kdf-iterations', '3');
        await enter(tester, 'vault-settings-kdf-parallelism', '9');
        expect(find.text('Enter a number between 1 and 8'), findsOneWidget);
        expect(saveEnabled(tester), isFalse);
        await enter(tester, 'vault-settings-kdf-parallelism', '2');
        expect(saveEnabled(tester), isTrue);

        await tester.tap(saveButton());
        await tester.pump();
        expect(saves.saved.single.draft.kdf, VaultKdfSettings.customMiB(iterations: 3, memoryMiB: 30, parallelism: 2));
      });

      testWidgets('warns when the custom cost is above the Very high level', (tester) async {
        size(tester);
        await pumpForm(
          tester,
          form(_settings(kdf: VaultKdfSettings.preset(Argon2BoostLevel.veryHigh)), _Saves(), customBoostOffered: true),
        );
        await openBoostMenu(tester);
        await tester.tap(find.text('Custom').last);
        await tester.pumpAndSettle();
        expect(find.textContaining('stronger than the Very high level'), findsNothing);
        await enter(tester, 'vault-settings-kdf-iterations', '3');
        expect(find.textContaining('stronger than the Very high level'), findsOneWidget);
        await enter(tester, 'vault-settings-kdf-iterations', '2');
        expect(find.textContaining('stronger than the Very high level'), findsNothing);
      });

      testWidgets('a vault that already has custom values shows them and keeps Custom as a choice', (tester) async {
        size(tester);
        final custom = VaultKdfSettings.customMiB(iterations: 3, memoryMiB: 20, parallelism: 2);
        final initial = _settings(kdf: custom);
        await pumpForm(
          tester,
          form(
            initial,
            _Saves(),
            customBoostOffered: VaultKdfSettings.customBoostOffered(currentIsCustom: true, stage: 'prod'),
          ),
        );
        expect(find.descendant(of: byKey('vault-settings-boost'), matching: find.text('Custom')), findsOneWidget);
        expect(tester.widget<TextField>(byKey('vault-settings-kdf-memory')).controller!.text, '20');
        expect(saveEnabled(tester), isFalse);
      });

      testWidgets('an AES vault is described, can be left alone, and can be switched to a preset', (tester) async {
        size(tester);
        final saves = _Saves();
        await pumpForm(tester, form(_settings(kdf: const VaultKdfSettings.aes(rounds: 6000)), saves));
        expect(find.textContaining('older AES key derivation function (6000 rounds)'), findsOneWidget);
        expect(
          find.descendant(of: byKey('vault-settings-boost'), matching: find.text('Not changed (AES)')),
          findsOneWidget,
        );
        expect(saveEnabled(tester), isFalse);

        await openBoostMenu(tester);
        await tester.tap(find.text('High').last);
        await tester.pumpAndSettle();
        expect(saveEnabled(tester), isTrue);
        await tester.tap(saveButton());
        await tester.pump();
        expect(saves.saved.single.draft.kdf, VaultKdfSettings.preset(Argon2BoostLevel.high));
      });

      testWidgets('another kind of key derivation is only described', (tester) async {
        size(tester);
        await pumpForm(tester, form(_settings(kdf: const VaultKdfSettings.other()), _Saves()));
        expect(find.textContaining('cannot be changed here'), findsOneWidget);
        expect(byKey('vault-settings-boost'), findsNothing);
        expect(saveEnabled(tester), isFalse);
      });
    });

    group('related links', () {
      testWidgets('are shown when available', (tester) async {
        size(tester);
        await pumpForm(tester, form(_settings(), _Saves(), related: true));
        expect(find.text('Import / Export'), findsOneWidget);
        expect(find.text('Change Password'), findsOneWidget);
      });

      testWidgets('are not shown when not available', (tester) async {
        size(tester);
        await pumpForm(tester, form(_settings(), _Saves()));
        expect(find.text('Import / Export'), findsNothing);
        expect(find.text('Change Password'), findsNothing);
        expect(find.text('Related'), findsNothing);
      });
    });

    group('going back with unsaved changes', () {
      Future<void> openPushed(WidgetTester tester, VaultSettingsForm screen) async {
        await tester.pumpWidget(
          app(
            Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
      }

      testWidgets('without changes goes straight back', (tester) async {
        size(tester);
        await openPushed(tester, form(_settings(), _Saves()));
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('open'), findsOneWidget);
        expect(find.text('Save your changes?'), findsNothing);
      });

      testWidgets('asks, and Cancel stays', (tester) async {
        size(tester);
        await openPushed(tester, form(_settings(), _Saves()));
        await tester.tap(byKey('vault-settings-bin'));
        await tester.pump();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Save your changes?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Save your changes?'), findsNothing);
        expect(find.text('open'), findsNothing);
        expect(saveButton(), findsOneWidget);
      });

      testWidgets('Discard goes back without saving', (tester) async {
        size(tester);
        final saves = _Saves();
        await openPushed(tester, form(_settings(), saves));
        await tester.tap(byKey('vault-settings-bin'));
        await tester.pump();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        expect(find.text('open'), findsOneWidget);
        expect(saves.saved, isEmpty);
      });

      testWidgets('Save saves and goes back', (tester) async {
        size(tester);
        final saves = _Saves();
        await openPushed(tester, form(_settings(), saves));
        await tester.tap(byKey('vault-settings-bin'));
        await tester.pump();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)));
        await tester.pumpAndSettle();
        expect(saves.saved, hasLength(1));
        expect(find.text('open'), findsOneWidget);
      });

      testWidgets('Save in the prompt is disabled while the draft is invalid', (tester) async {
        size(tester);
        await openPushed(tester, form(_settings(), _Saves()));
        await tester.enterText(byKey('vault-settings-name'), '');
        await tester.pump();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        final saveInPrompt = find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton));
        expect(tester.widget<FilledButton>(saveInPrompt).onPressed, isNull);
      });
    });
  });

  group('connected to the open vault', () {
    late _MemoryStorage storage;
    late _TestVaultCubit cubit;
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

    setUp(() {
      storage = _MemoryStorage();
      file = KdbxFormat(
        null,
        const _FakeArgon2(),
      ).create(_credentials, 'Connected vault', header: KdbxHeader.createV4());
      file.body.meta.historyMaxSize.set(1024 * 1024);
      cubit = _TestVaultCubit(
        _FakeUserRepo(),
        QuickUnlocker(),
        _FakeRemoteRepo(),
        LocalVaultRepository(QuickUnlocker(), storage: storage),
        EntryCubit(),
        () => false,
        GeneratorProfilesCubit(),
        AccountCubit(_FakeUserRepo()),
        AutocompleteCubit(),
      );
      file.onSaved();
      cubit.setState(VaultLoaded(vaultFor(file)));
    });

    tearDown(() async => await cubit.close());

    Future<void> openScreen(WidgetTester tester) async {
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const VaultSettingsWidget())),
                child: const Text('open'),
              ),
            ),
          ),
          providers: [
            BlocProvider<VaultCubit>.value(value: cubit),
            BlocProvider<AccountCubit>.value(value: AccountCubit(_FakeUserRepo())),
          ],
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('the title uses the name of the open vault', (tester) async {
      size(tester);
      await openScreen(tester);
      expect(find.text('Connected vault settings'), findsOneWidget);
      expect(saveButton(), findsOneWidget);
      expect(saveEnabled(tester), isFalse);
    });

    testWidgets('Save writes the vault, tells the user, and the screen stays open', (tester) async {
      size(tester);
      await openScreen(tester);
      await tester.enterText(byKey('vault-settings-name'), 'Renamed vault');
      await tester.pump();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      expect(find.text('Vault settings saved'), findsOneWidget);
      expect(find.text('Renamed vault settings'), findsOneWidget);
      expect(saveEnabled(tester), isFalse);
      expect(file.displayName, 'Renamed vault');
      expect(storage.files, isNotEmpty);
    });

    testWidgets('Save is disabled while the vault is syncing and works again afterwards', (tester) async {
      size(tester);
      await openScreen(tester);
      await tester.tap(byKey('vault-settings-bin'));
      await tester.pump();
      expect(saveEnabled(tester), isTrue);

      cubit.setState(VaultRefreshing(vaultFor(file)));
      await tester.pump();
      expect(saveButton(), findsOneWidget);
      expect(saveEnabled(tester), isFalse);

      cubit.setState(VaultLoaded(vaultFor(file)));
      await tester.pump();
      expect(saveEnabled(tester), isTrue);
    });

    testWidgets('the screen closes when the vault is locked', (tester) async {
      size(tester);
      await openScreen(tester);
      expect(find.text('Connected vault settings'), findsOneWidget);
      // Even with unsaved changes: there is nothing left to save them into
      await tester.tap(byKey('vault-settings-bin'));
      await tester.pump();

      cubit.setState(const VaultLocalFileCredentialsRequired('locked', false));
      await tester.pumpAndSettle();
      expect(find.text('Connected vault settings'), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });
  });
}
