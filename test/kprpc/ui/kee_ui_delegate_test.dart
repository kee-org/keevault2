import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/app.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/config/router.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/app_settings_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/autofill_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/filter_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/interaction_cubit.dart';
import 'package:keevault/cubit/sort_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/kprpc/service/vault_port.dart';
import 'package:keevault/kprpc/session/secure_session.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/widgets/entry.dart';
import 'package:keevault/widgets/in_app_messenger.dart';
import 'package:keevault/desktop/window_controller.dart';
import 'package:keevault/widgets/kee/kee_ui_delegate.dart';
import 'package:keevault/widgets/password_generator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matomo_tracker/matomo_tracker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app/kprpc_app_test_support.dart';
import '../session/session_support.dart';

// The Kee user interface: the banner, the entry and group navigation, the problem messages, the generator, the pairing
// dialog and the port conflict. The vault is a real KDBX file in memory, as the other widget tests use.

void main() {
  late PlatformCapabilities original;
  late AppTestHarness h;
  late KdbxFile file;
  late KdbxGroup root;
  late KdbxEntry alpha;
  late KdbxEntry beta;
  late FilterCubit filter;
  late AppSettingsCubit appSettings;
  final navigatorKey = GlobalKey<NavigatorState>();

  KdbxEntry addEntry(String title) {
    final entry = KdbxEntry.create(file, root)
      ..setString(KdbxKeyCommon.TITLE, PlainValue(title))
      ..setString(KdbxKeyCommon.USER_NAME, PlainValue('user'))
      ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('secret'));
    root.addEntry(entry);
    return entry;
  }

  void loadVault() {
    h.vault.setState(
      VaultLoaded(
        LocalVaultFile(
          VaultFileVersions(
            current: file,
            remoteMergeTargetLocked: LockedVaultFile(Uint8List(0), DateTime.now(), file.credentials, null, null),
          ),
          DateTime.now(),
          DateTime.now(),
          root.uuid.uuid,
          null,
          null,
        ),
      ),
    );
  }

  // The route handlers report to Matomo. Opted out so that nothing is ever sent.
  setUpAll(() async {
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

  setUp(() async {
    h = await AppTestHarness.create();
    original = PlatformCapabilities.current;
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
    file = KdbxFormat(
      null,
      null,
    ).create(Credentials(ProtectedValue.fromString('pw')), 'kee test', header: KdbxHeader.createV3());
    root = file.body.rootGroup;
    alpha = addEntry('Alpha');
    beta = addEntry('Beta');
    file.onSaved();
    filter = FilterCubit()..start(root.uuid.uuid, true);
    appSettings = AppSettingsCubit();
    AppConfig.navigatorKey = navigatorKey;
    final router = AppConfig.router = KeeVaultRouter();
    Routes.configureRoutes(router);
  });

  tearDown(() {
    PlatformCapabilities.current = original;
    h.dispose();
  });

  Future<void> pumpApp(WidgetTester tester, {double width = 1200}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<VaultCubit>.value(value: h.vault),
          BlocProvider<EntryCubit>.value(value: h.entry),
          BlocProvider<FilterCubit>.value(value: filter),
          BlocProvider<AccountCubit>.value(value: h.account),
          BlocProvider<GeneratorProfilesCubit>.value(value: h.generator),
          BlocProvider(create: (_) => SortCubit()),
          BlocProvider(create: (_) => AutofillCubit()),
          BlocProvider(create: (_) => InteractionCubit()),
          BlocProvider(create: (_) => AutocompleteCubit()),
          BlocProvider.value(value: appSettings),
        ],
        child: InAppMessengerWidget(
          appSettingsState: appSettings.state,
          navigatorKey: navigatorKey,
          child: MaterialApp(
            navigatorKey: navigatorKey,
            localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: S.supportedLocales,
            home: const Scaffold(body: Text('vault home')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  KeeUiDelegate delegate() => KeeUiDelegate(navigatorKey: navigatorKey);

  group('the unlock banner', () {
    testWidgets('shows while the vault is locked, and goes when it is unlocked', (tester) async {
      await pumpApp(tester);
      delegate().requestUnlock();
      await tester.pumpAndSettle();
      expect(find.text('Kee wants to fill in a form. Unlock Kee Vault to continue.'), findsOneWidget);

      loadVault();
      await tester.pumpAndSettle();
      expect(find.text('Kee wants to fill in a form. Unlock Kee Vault to continue.'), findsNothing);
    });

    testWidgets('the banner can be dismissed', (tester) async {
      await pumpApp(tester);
      delegate().requestUnlock();
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Kee wants to fill in a form. Unlock Kee Vault to continue.'), findsNothing);
    });

    testWidgets('no banner when the vault is already open', (tester) async {
      await pumpApp(tester);
      loadVault();
      await tester.pumpAndSettle();
      delegate().requestUnlock();
      await tester.pumpAndSettle();
      expect(find.text('Kee wants to fill in a form. Unlock Kee Vault to continue.'), findsNothing);
    });
  });

  group('the entry problem messages', () {
    testWidgets('the entry is named once per entry per session', (tester) async {
      await pumpApp(tester);
      loadVault();
      await tester.pumpAndSettle();
      final kee = delegate();
      final message = 'Kee could not use the URL settings of ‘Alpha’: a regular expression is not valid.';

      kee.notifyEntryProblem(alpha.uuid.uuid, KprpcEntryProblem.invalidRegex);
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);

      // The snack bar goes after its duration; a second report for the same entry shows nothing.
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      kee.notifyEntryProblem(alpha.uuid.uuid, KprpcEntryProblem.invalidRegex);
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);

      // Another entry is named too.
      kee.notifyEntryProblem(beta.uuid.uuid, KprpcEntryProblem.invalidConfiguration);
      await tester.pumpAndSettle();
      expect(find.text('Kee could not read the Kee settings of ‘Beta’, so it used the defaults.'), findsOneWidget);
    });

    testWidgets('an entry that is not in the vault shows nothing', (tester) async {
      await pumpApp(tester);
      loadVault();
      await tester.pumpAndSettle();
      delegate().notifyEntryProblem('00000000000000000000000000000000', KprpcEntryProblem.invalidRegex);
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('the desktop window', () {
    testWidgets('is brought forward when Kee needs the user, and not on the web', (tester) async {
      await pumpApp(tester);
      final window = _FocusCountingWindow();
      final kee = KeeUiDelegate(navigatorKey: navigatorKey, window: window);
      kee.focusApp();
      kee.requestUnlock();
      await tester.pumpAndSettle();
      expect(window.focuses, 2);

      // The pairing dialog needs the window too, so the code can be typed into Kee.
      final c = srpCase('srp-1');
      final pairingSession = SessionHarness(
        random: ScriptedRandom([
          c['password']['pw4'] as String,
          c['s']['randomBytes'] as String,
          c['b']['randomBytes'] as String,
        ]),
      );
      addTearDown(() => pairingSession.session.transportClosed());
      await pairingSession.receive(c['wire']['identifyToServer'] as String);
      unawaited(kee.showPairing(pairingSession.pairings.single));
      await tester.pumpAndSettle();
      expect(window.focuses, 3);
      pairingSession.session.transportClosed();
      await tester.pumpAndSettle();
    });
  });

  testWidgets('the generator opens with its copy button', (tester) async {
    await pumpApp(tester);
    delegate().showGenerator();
    await tester.pumpAndSettle();
    expect(find.byType(PasswordGeneratorWidget), findsOneWidget);
    expect(find.text('COPY'), findsOneWidget);
  });

  testWidgets('a port conflict names the port and offers Settings', (tester) async {
    loadVault();
    await pumpApp(tester);
    delegate().reportPortConflict(12546);
    await tester.pumpAndSettle();
    expect(find.text('Kee cannot connect'), findsOneWidget);
    expect(
      find.textContaining('Kee Vault cannot listen for Kee on port 12546 because another program'),
      findsOneWidget,
    );
    expect(find.text('Open Settings'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Kee cannot connect'), findsNothing);
  });

  testWidgets('a port conflict while the vault is locked does not offer Settings', (tester) async {
    await pumpApp(tester);
    h.vault.lock();
    await tester.pumpAndSettle();
    delegate().reportPortConflict(12546);
    await tester.pumpAndSettle();
    expect(find.text('Kee cannot connect'), findsOneWidget);
    expect(find.text('Open Settings'), findsNothing);
  });

  testWidgets('a server failure is reported in a snack bar', (tester) async {
    await pumpApp(tester);
    delegate().reportServerFailure();
    await tester.pumpAndSettle();
    expect(find.text('Kee Vault could not start the connection for Kee.'), findsOneWidget);
  });

  group('the pairing dialog', () {
    late SessionHarness session;
    late KprpcPairingRequest request;

    Future<void> startPairing({String? identify}) async {
      final c = srpCase('srp-1');
      session = SessionHarness(
        random: ScriptedRandom([
          c['password']['pw4'] as String,
          c['s']['randomBytes'] as String,
          c['b']['randomBytes'] as String,
        ]),
      );
      // Ends the pairing (and its two minute timeout) whatever the test did.
      addTearDown(() => session.session.transportClosed());
      await session.receive(identify ?? c['wire']['identifyToServer'] as String);
      request = session.pairings.single;
    }

    /// The vector's identify with another name and description (null removes the field).
    String identifyWith({String? name, String? description}) {
      final message = wireJson(srpCase('srp-1')['wire']['identifyToServer'] as String);
      message.remove('clientDisplayName');
      message.remove('clientDisplayDescription');
      if (name != null) message['clientDisplayName'] = name;
      if (description != null) message['clientDisplayDescription'] = description;
      return jsonEncode(message);
    }

    const noName = 'A program that did not give a valid name. Be careful.';
    const noDescription = 'The program did not describe itself. Be careful.';

    testWidgets('shows the client, the code and the explanation, even while the vault is locked', (tester) async {
      await pumpApp(tester);
      await startPairing();
      unawaited(delegate().showPairing(request));
      await tester.pumpAndSettle();

      expect(find.text('Connect Kee'), findsOneWidget);
      expect(find.text(request.clientDisplayName), findsOneWidget);
      expect(find.text(request.pairingCode), findsOneWidget);
      expect(
        find.text('Enter this code in Kee to connect it to Kee Vault. Only do this if you just asked Kee to connect.'),
        findsOneWidget,
      );
      // The pairing ends here, which closes the dialog (and stops the two minute timeout).
      session.session.transportClosed();
      await tester.pumpAndSettle();
      expect(find.text(request.pairingCode), findsNothing);
    });

    testWidgets('shows neither caution when the name and the description are both present', (tester) async {
      await pumpApp(tester);
      await startPairing();
      unawaited(delegate().showPairing(request));
      await tester.pumpAndSettle();

      expect(find.text('Kee'), findsOneWidget);
      expect(find.textContaining('A browser addon'), findsOneWidget);
      expect(find.text(noName), findsNothing);
      expect(find.text(noDescription), findsNothing);
      session.session.transportClosed();
      await tester.pumpAndSettle();
    });

    testWidgets('shows a caution in place of an empty name, in the error colour', (tester) async {
      await pumpApp(tester);
      await startPairing(
        identify: identifyWith(name: '<<>>\u202E', description: 'A real description'),
      );
      expect(request.clientDisplayName, '');
      unawaited(delegate().showPairing(request));
      await tester.pumpAndSettle();

      expect(find.text(noName), findsOneWidget);
      expect(find.text('A real description'), findsOneWidget);
      expect(find.text(noDescription), findsNothing);
      final text = tester.widget<Text>(find.text(noName));
      final context = tester.element(find.text(noName));
      expect(text.style?.color, Theme.of(context).colorScheme.error);
      session.session.transportClosed();
      await tester.pumpAndSettle();
    });

    testWidgets('shows a caution in place of an empty description, in the error colour', (tester) async {
      await pumpApp(tester);
      await startPairing(identify: identifyWith(name: 'Kee'));
      expect(request.clientDisplayDescription, '');
      unawaited(delegate().showPairing(request));
      await tester.pumpAndSettle();

      expect(find.text(noDescription), findsOneWidget);
      expect(find.text('Kee'), findsOneWidget);
      expect(find.text(noName), findsNothing);
      final text = tester.widget<Text>(find.text(noDescription));
      final context = tester.element(find.text(noDescription));
      expect(text.style?.color, Theme.of(context).colorScheme.error);
      session.session.transportClosed();
      await tester.pumpAndSettle();
    });

    testWidgets('Cancel cancels the pairing and the dialog closes', (tester) async {
      await pumpApp(tester);
      await startPairing();
      var returned = false;
      unawaited(delegate().showPairing(request).then((_) => returned = true));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      // The session ends the pairing once it has been cancelled, which closes the dialog.
      expect(request.cancelRequested, isTrue);
      expect(request.isFinished, isTrue);
      expect(find.text(request.pairingCode), findsNothing);
      expect(returned, isTrue);
    });

    testWidgets('the dialog closes by itself when the pairing ends, without a tap', (tester) async {
      await pumpApp(tester);
      await startPairing();
      unawaited(delegate().showPairing(request));
      await tester.pumpAndSettle();
      expect(find.text(request.pairingCode), findsOneWidget);

      session.session.transportClosed();
      await tester.pumpAndSettle();
      expect(find.text(request.pairingCode), findsNothing);
    });

    testWidgets('a pairing that has already ended is not shown', (tester) async {
      await pumpApp(tester);
      await startPairing();
      session.session.transportClosed();
      await tester.pumpAndSettle();
      await delegate().showPairing(request);
      await tester.pumpAndSettle();
      expect(find.text(request.pairingCode), findsNothing);
    });
  });

  group('opening entries and groups', () {
    testWidgets('a group selects its filter, as tapping it in the group tree does', (tester) async {
      await pumpApp(tester);
      loadVault();
      final work = KdbxGroup.create(ctx: file.ctx, parent: root, name: 'Work');
      root.addGroup(work);
      await tester.pumpAndSettle();

      delegate().openGroup(work);
      await tester.pumpAndSettle();
      final state = filter.state as FilterActive;
      expect(state.groupUuid, work.uuid.uuid);
    });

    testWidgets('in the wide layout an entry is selected for the detail pane', (tester) async {
      await pumpApp(tester, width: 1200);
      loadVault();
      await tester.pumpAndSettle();

      delegate().openEntry(beta);
      await tester.pumpAndSettle();
      final state = h.entry.state;
      expect(state, isA<EntryLoaded>());
      expect((state as EntryLoaded).entry.uuid?.uuid, beta.uuid.uuid);
    });

    testWidgets('in the compact layout an entry opens the full screen editor, and closing it returns', (tester) async {
      await pumpApp(tester, width: 400);
      loadVault();
      await tester.pumpAndSettle();

      delegate().openEntry(alpha);
      await tester.pumpAndSettle();
      expect(find.byType(EntryWidget), findsOneWidget);
      expect(h.entry.state, isA<EntryLoaded>());

      // Closing without changes ends the editing.
      Navigator.of(tester.element(find.byType(EntryWidget))).pop(false);
      await tester.pumpAndSettle();
      expect(find.byType(EntryWidget), findsNothing);
      expect(h.entry.state, isA<EntryInitial>());
    });
  });
}

/// Counts the requests to bring the window forward. Nothing else of the window is used by the delegate.
class _FocusCountingWindow implements DesktopWindow {
  int focuses = 0;

  @override
  Future<void> focus() async => focuses++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
