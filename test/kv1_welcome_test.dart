// What a returning Kee Vault 1 user is shown at the web cut-over: the sign-in link derived from what KV1 left in
// localStorage, the once-only welcome, and the way web/landing_mode.js recognises the same user before the first paint.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/config/startup_link.dart';
import 'package:keevault/config/startup_link_handler.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/kv1_welcome_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/web/kv1_data.dart';
import 'package:keevault/web/kv1_welcome.dart';
import 'package:keevault/widgets/kv1_welcome.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'kv1_test_support.dart';

class _FakeUserRepo implements UserRepository {
  final List<String> signinsStarted = [];

  @override
  Future<User> startSignin(User user) async {
    signinsStarted.add(user.email!);
    return user;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRemoteRepo implements RemoteVaultRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoStorage implements VaultStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestAccountCubit extends AccountCubit {
  _TestAccountCubit(super.repo);
  void setState(AccountState state) => emit(state);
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

Kv1Data kv1Data(Map<String, String> localStorage) =>
    Kv1Data(localStorage: FakeKv1LocalStorage(localStorage), filesCache: FakeKv1FilesCache(present: false));

void main() {
  final originalCapabilities = PlatformCapabilities.current;
  tearDown(() => PlatformCapabilities.current = originalCapabilities);

  group('which KV1 traces count', () {
    test('KV1 settings, or any file list, and nothing else', () {
      expect(kv1Data({}).hasLocalTraces(), isFalse);
      expect(kv1Data({'kv.used': '1', 'flutter.user.current.email': 'x'}).hasLocalTraces(), isFalse);
      expect(kv1Data({kv1AppSettingsKey: kv1AppSettingsJson()}).hasLocalTraces(), isTrue);
      expect(kv1Data({'fileInfo$kv1TestUserId': kv1FileInfoJson()}).hasLocalTraces(), isTrue);
      expect(kv1Data({'fileInfo': '[]'}).hasLocalTraces(), isTrue);
      expect(kv1Data({'otherfileInfo': '[]', 'FileInfoX': '[]'}).hasLocalTraces(), isFalse);
    });

    test('the page script and the app use the same test', () {
      final js = File('web/landing_mode.js').readAsStringSync();
      expect(js, contains("'$kv1AppSettingsKey'"));
      expect(js, contains("'$kv1FileInfoKeyPrefix'"));
    });
  });

  group('kv1StartupLink', () {
    test('a remembered address goes straight to the password, as KV1 did', () {
      final link = kv1StartupLink(
        kv1Data({kv1AppSettingsKey: kv1AppSettingsJson(email: ' Someone@Example.com ')}),
        const Kv1WelcomeRecord(),
      )!;
      expect(link.destination, StartupDestination.signin);
      expect(link.prefillEmail, 'someone@example.com');
      expect(link.toString(), isNot(contains('someone')));
    });

    test('KV1 data without a remembered address just goes to sign in', () {
      for (final settings in [
        kv1AppSettingsJson(email: null),
        kv1AppSettingsJson(email: ''),
        kv1AppSettingsJson(email: 'not an email'),
      ]) {
        final link = kv1StartupLink(kv1Data({kv1AppSettingsKey: settings}), const Kv1WelcomeRecord())!;
        expect(link.destination, StartupDestination.signin);
        expect(link.prefillEmail, isNull);
      }
      final link = kv1StartupLink(kv1Data({'fileInfoX': kv1FileInfoJson()}), const Kv1WelcomeRecord())!;
      expect(link.destination, StartupDestination.signin);
      expect(link.prefillEmail, isNull);
    });

    test('nothing without KV1 data, and nothing once the welcome has run its course', () {
      expect(kv1StartupLink(kv1Data({}), const Kv1WelcomeRecord()), isNull);
      final data = kv1Data({kv1AppSettingsKey: kv1AppSettingsJson()});
      expect(kv1StartupLink(data, const Kv1WelcomeRecord(signInShown: true)), isNotNull);
      expect(kv1StartupLink(data, const Kv1WelcomeRecord(signInShown: true, unlockShown: true)), isNull);
    });

    test('where there is no browser nothing is found', () {
      expect(Kv1Data.browser().hasLocalTraces(), isFalse);
      expect(kv1StartupLink(Kv1Data.browser(), const Kv1WelcomeRecord()), isNull);
    });
  });

  group('the derived link, handled', () {
    late _FakeUserRepo repo;
    late _TestAccountCubit account;
    late StartupLinkHandler handler;
    final link = StartupLink(destination: StartupDestination.signin, prefillEmail: 'someone@example.com');

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
      repo = _FakeUserRepo();
      account = _TestAccountCubit(repo);
      handler = StartupLinkHandler(
        accountCubit: account,
        navigate: (path, {arguments}) async {},
        showMessage: (_) {},
        openAccountManagement: (user, destination) async {},
        requestLocalOnly: () async {},
        waitLimit: const Duration(milliseconds: 200),
      );
    });
    tearDown(() async {
      handler.dispose();
      await account.close();
    });

    test('starts the sign-in with the address, which ends at the password screen', () async {
      account.setState(AccountUnknown());
      await handler.handle(link);
      expect(repo.signinsStarted, ['someone@example.com']);
      expect(account.state, isA<AccountIdentified>());
    });

    test('is ignored when Kee Vault 2 has its own user', () async {
      account.setState(AccountChosen(User()..email = 'mine@example.com'));
      await handler.handle(link);
      expect(repo.signinsStarted, isEmpty);
      expect(account.state, isA<AccountChosen>());
      account.setState(AccountLocalOnly());
      await handler.handle(link);
      expect(account.state, isA<AccountLocalOnly>());
      expect(repo.signinsStarted, isEmpty);
    });

    test('without an address shows the sign-in form', () async {
      account.setState(const AccountUnknown());
      await handler.handle(const StartupLink(destination: StartupDestination.signin));
      expect(account.state, isA<AccountUnknown>().having((s) => s.preferSignIn, 'preferSignIn', true));
    });
  });

  group('Kv1WelcomeRecord', () {
    test('round trips, and anything unreadable means nothing has been shown', () {
      expect(Kv1WelcomeRecord.fromJson(const Kv1WelcomeRecord(signInShown: true).toJson()).signInShown, isTrue);
      expect(Kv1WelcomeRecord.fromJson(const Kv1WelcomeRecord(signInShown: true).toJson()).unlockShown, isFalse);
      for (final bad in [null, '', 'nope', '[]', '{"signIn": "yes"}', '5']) {
        final record = Kv1WelcomeRecord.fromJson(bad);
        expect(record.signInShown, isFalse, reason: '$bad');
        expect(record.unlockShown, isFalse, reason: '$bad');
      }
    });

    test('the record is KV2 storage, under a kv. key that KV1 does not use', () {
      expect(kv1WelcomeRecordKey, startsWith('kv.'));
      expect(kv1WelcomeRecordKey, isNot(kv1AppSettingsKey));
      expect(kv1WelcomeRecordKey.startsWith(kv1FileInfoKeyPrefix), isFalse);
    });
  });

  group('Kv1WelcomeCubit', () {
    final traces = {kv1AppSettingsKey: kv1AppSettingsJson()};

    test('has nothing to show to anyone without KV1 data, or off the web', () {
      expect(
        Kv1WelcomeCubit(data: kv1Data({}), store: Kv1MemoryWelcomeRecordStore(), enabled: true).state,
        const Kv1WelcomeState(signInPending: false, unlockPending: false),
      );
      expect(
        Kv1WelcomeCubit(data: kv1Data(traces), store: Kv1MemoryWelcomeRecordStore(), enabled: false).state,
        const Kv1WelcomeState(signInPending: false, unlockPending: false),
      );
    });

    test('shows the sign-in notice and the unlock message, each until it has been dismissed once', () {
      final store = Kv1MemoryWelcomeRecordStore();
      final cubit = Kv1WelcomeCubit(data: kv1Data(traces), store: store, enabled: true);
      expect(cubit.state, const Kv1WelcomeState(signInPending: true, unlockPending: true));
      cubit.signInShown();
      expect(cubit.state, const Kv1WelcomeState(signInPending: false, unlockPending: true));
      // a later start of the app
      final next = Kv1WelcomeCubit(data: kv1Data(traces), store: store, enabled: true);
      expect(next.state, const Kv1WelcomeState(signInPending: false, unlockPending: true));
      next.unlockShown();
      expect(next.state, const Kv1WelcomeState(signInPending: false, unlockPending: false));
      final last = Kv1WelcomeCubit(data: kv1Data(traces), store: store, enabled: true);
      expect(last.state, const Kv1WelcomeState(signInPending: false, unlockPending: false));
    });

    test('unlocking without ever dismissing the sign-in notice also finishes that', () {
      final cubit = Kv1WelcomeCubit(data: kv1Data(traces), store: Kv1MemoryWelcomeRecordStore(), enabled: true)
        ..unlockShown();
      expect(cubit.state.signInPending, isFalse);
    });

    test('KV1 data is never written or removed', () {
      final storage = FakeKv1LocalStorage(traces);
      final before = Map.of(storage.values);
      final cubit = Kv1WelcomeCubit(
        data: Kv1Data(localStorage: storage, filesCache: FakeKv1FilesCache()),
        store: Kv1MemoryWelcomeRecordStore(),
        enabled: true,
      );
      cubit
        ..signInShown()
        ..unlockShown();
      expect(storage.values, before);
      expect(storage.removed, isEmpty);
    });
  });

  group('widgets', () {
    setUp(() async {
      await CurrentStrings.load(const Locale('en'));
      SharedPreferences.setMockInitialValues({});
      await Settings.init(cacheProvider: SharePreferenceCache());
    });

    testWidgets('the sign-in notice is shown until dismissed, then not again', (tester) async {
      final store = Kv1MemoryWelcomeRecordStore();
      Future<Kv1WelcomeCubit> start() async {
        final cubit = Kv1WelcomeCubit(
          data: kv1Data({kv1AppSettingsKey: kv1AppSettingsJson()}),
          store: store,
          enabled: true,
        );
        await tester.pumpWidget(
          BlocProvider.value(
            value: cubit,
            child: MaterialApp(
              localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
              supportedLocales: S.supportedLocales,
              home: const Scaffold(body: Kv1WelcomeSignInNotice()),
            ),
          ),
        );
        return cubit;
      }

      await start();
      expect(find.text('Kee Vault has been updated'), findsOneWidget);
      expect(find.textContaining('same account, the same password'), findsOneWidget);
      expect(find.textContaining('extension'), findsOneWidget);
      await tester.tap(find.text('Got it'));
      await tester.pump();
      expect(find.text('Kee Vault has been updated'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await start();
      expect(find.text('Kee Vault has been updated'), findsNothing);
    });

    testWidgets('nobody else sees the sign-in notice', (tester) async {
      final cubit = Kv1WelcomeCubit(data: kv1Data({}), store: Kv1MemoryWelcomeRecordStore(), enabled: true);
      await tester.pumpWidget(
        BlocProvider.value(
          value: cubit,
          child: MaterialApp(
            localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: S.supportedLocales,
            home: const Scaffold(body: Kv1WelcomeSignInNotice()),
          ),
        ),
      );
      expect(find.text('Kee Vault has been updated'), findsNothing);
    });

    group('after the first unlock', () {
      late _TestVaultCubit vaultCubit;
      late KdbxFile file;

      VaultLoaded loaded() => VaultLoaded(
        LocalVaultFile(
          VaultFileVersions(
            current: file,
            remoteMergeTargetLocked: LockedVaultFile(Uint8List(0), DateTime.now(), file.credentials, null, null),
          ),
          DateTime.now(),
          DateTime.now(),
          file.body.rootGroup.uuid.uuid,
          null,
          null,
        ),
      );

      setUp(() {
        file = KdbxFormat(
          null,
          null,
        ).create(Credentials(ProtectedValue.fromString('pw')), 'welcome test', header: KdbxHeader.createV3());
        file.onSaved();
        vaultCubit = _TestVaultCubit(
          _FakeUserRepo(),
          QuickUnlocker(),
          _FakeRemoteRepo(),
          LocalVaultRepository(QuickUnlocker(), storage: _NoStorage()),
          EntryCubit(),
          () => false,
          GeneratorProfilesCubit(),
          AccountCubit(_FakeUserRepo()),
          AutocompleteCubit(),
        );
      });

      tearDown(() => vaultCubit.close());

      Future<void> pumpVault(WidgetTester tester, Kv1WelcomeCubit welcome, {double width = 1400}) async {
        PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MultiBlocProvider(
            providers: [
              BlocProvider<VaultCubit>.value(value: vaultCubit),
              BlocProvider<Kv1WelcomeCubit>.value(value: welcome),
            ],
            child: MaterialApp(
              localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
              supportedLocales: S.supportedLocales,
              home: const Kv1WelcomeListener(child: Scaffold(body: Text('vault'))),
            ),
          ),
        );
      }

      Kv1WelcomeCubit kv1User(Kv1WelcomeRecordStore store) =>
          Kv1WelcomeCubit(data: kv1Data({kv1AppSettingsKey: kv1AppSettingsJson()}), store: store, enabled: true);

      testWidgets('says what is the same and what has moved, once, without a link', (tester) async {
        final store = Kv1MemoryWelcomeRecordStore();
        final welcome = kv1User(store);
        await pumpVault(tester, welcome);
        await tester.pumpAndSettle();
        expect(find.text('Kee Vault has been updated'), findsNothing, reason: 'still locked');

        vaultCubit.setState(loaded());
        await tester.pumpAndSettle();
        expect(find.text('Kee Vault has been updated'), findsOneWidget);
        expect(find.textContaining('same account, the same password and the same vault'), findsOneWidget);
        expect(find.textContaining('Kee browser extension'), findsOneWidget);
        expect(find.textContaining('main menu, the button at the top left'), findsOneWidget);
        expect(find.byType(TextButton), findsNothing);
        expect(find.textContaining('http'), findsNothing);
        expect(welcome.state.unlockPending, isTrue, reason: 'until it is dismissed');

        await tester.tap(find.text('Got it'));
        await tester.pumpAndSettle();
        expect(find.text('Kee Vault has been updated'), findsNothing);
        expect(welcome.state.unlockPending, isFalse);
        expect(jsonDecode(store.read()!), {'signIn': true, 'unlock': true});

        // locking and unlocking again, or starting the app again, does not repeat it
        vaultCubit.setState(VaultInitial());
        vaultCubit.setState(loaded());
        await tester.pumpAndSettle();
        expect(find.text('Kee Vault has been updated'), findsNothing);
        await tester.pumpWidget(const SizedBox());
        await pumpVault(tester, kv1User(store));
        await tester.pumpAndSettle();
        expect(find.text('Kee Vault has been updated'), findsNothing);
      });

      testWidgets('phones are told where their menu is', (tester) async {
        final welcome = kv1User(Kv1MemoryWelcomeRecordStore());
        await pumpVault(tester, welcome, width: 400);
        vaultCubit.setState(loaded());
        await tester.pumpAndSettle();
        expect(find.textContaining('main menu, the button at the bottom left'), findsOneWidget);
      });

      testWidgets('is not shown to anyone who is not a KV1 user', (tester) async {
        final welcome = Kv1WelcomeCubit(data: kv1Data({}), store: Kv1MemoryWelcomeRecordStore(), enabled: true);
        await pumpVault(tester, welcome);
        vaultCubit.setState(loaded());
        await tester.pumpAndSettle();
        expect(find.text('Kee Vault has been updated'), findsNothing);
      });

      testWidgets('is shown if the vault was already unlocked when the screen appeared', (tester) async {
        vaultCubit.setState(loaded());
        await pumpVault(tester, kv1User(Kv1MemoryWelcomeRecordStore()));
        await tester.pumpAndSettle();
        expect(find.text('Kee Vault has been updated'), findsOneWidget);
      });
    });
  });

  group('web/landing_mode.js', () {
    // The script runs in the page head before the first paint, so it is exercised the way a browser does: with the
    // globals it uses, in a clean context. Needs node, as does the e2e suite.
    final node = Process.runSync('node', ['--version']);
    final script = File('web/landing_mode.js').readAsStringSync();

    /// Whether the page would be put in app mode (the first-visit page skipped)
    bool appMode({Map<String, String>? storage, String hash = '', bool storageThrows = false}) {
      const harness = r'''
        const vm = require('vm');
        const input = JSON.parse(process.argv[1]);
        const items = input.storage;
        const classes = new Set();
        const localStorage = input.throws
          ? { getItem() { throw new Error('blocked'); }, key() { throw new Error('blocked'); }, get length() { throw new Error('blocked'); } }
          : {
              getItem: (k) => (Object.prototype.hasOwnProperty.call(items, k) ? items[k] : null),
              key: (i) => Object.keys(items)[i] ?? null,
              get length() { return Object.keys(items).length; },
              setItem() { throw new Error('written'); },
              removeItem() { throw new Error('removed'); },
            };
        const sandbox = {
          window: { localStorage, location: { hash: input.hash } },
          document: { documentElement: { classList: { add: (c) => classes.add(c) } } },
        };
        vm.runInNewContext(process.argv[2], sandbox);
        console.log(JSON.stringify([...classes]));
      ''';
      final result = Process.runSync('node', [
        '-e',
        harness,
        jsonEncode({'storage': storage ?? {}, 'hash': hash, 'throws': storageThrows}),
        script,
      ]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return (jsonDecode((result.stdout as String).trim()) as List).contains('kv-app');
    }

    final skip = node.exitCode == 0 ? null : 'node is not available';

    test('a new visitor gets the first-visit page', () {
      expect(appMode(), isFalse);
      expect(appMode(storage: {'something': 'else', 'flutter.x': '1', 'kv.used': '0'}), isFalse);
    }, skip: skip);

    test('Kee Vault 2 returning visitors and links go straight to the app, as before', () {
      expect(appMode(storage: {'kv.used': '1'}), isTrue);
      expect(appMode(hash: '#dest=signin'), isTrue);
      expect(appMode(hash: '#pfEmail=a@example.com'), isTrue);
    }, skip: skip);

    test('so do Kee Vault 1 users: appSettings, or any fileInfo key', () {
      expect(appMode(storage: {kv1AppSettingsKey: kv1AppSettingsJson()}), isTrue);
      expect(appMode(storage: {kv1AppSettingsKey: ''}), isTrue);
      expect(appMode(storage: {'a': '1', 'fileInfo$kv1TestUserId': kv1FileInfoJson()}), isTrue);
      expect(appMode(storage: {'fileInfo': '[]'}), isTrue);
      expect(appMode(storage: {'xfileInfo': '[]', 'FileInfo': '[]', 'appsettings': '{}'}), isFalse);
    }, skip: skip);

    test('blocked storage shows the first-visit page and does not throw', () {
      expect(appMode(storageThrows: true), isFalse);
      expect(appMode(storageThrows: true, hash: '#dest=free'), isTrue);
    }, skip: skip);

    test('never writes or removes anything', () {
      // the harness's setItem and removeItem throw, which would exit non-zero if the script ever called them
      expect(script, isNot(contains('setItem')));
      expect(script, isNot(contains('removeItem')));
    });
  });
}
