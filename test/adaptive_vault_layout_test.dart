import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/app_settings_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/autofill_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/filter_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/interaction_cubit.dart';
import 'package:keevault/cubit/kv1_welcome_cubit.dart';
import 'package:keevault/web/kv1_data.dart';
import 'package:keevault/web/kv1_welcome.dart';

import 'kv1_test_support.dart';

import 'package:keevault/cubit/sort_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/kee_clipboard.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/widgets/entry_list.dart';
import 'package:keevault/widgets/in_app_messenger.dart';
import 'package:keevault/widgets/layout/adaptive_vault_layout.dart';
import 'package:keevault/widgets/layout/entry_detail_pane.dart';
import 'package:keevault/widgets/layout/entry_selection.dart';
import 'package:keevault/widgets/layout/layout_class.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoStorage implements VaultStorage {
  @override
  Future<StoredBytes?> read(String key) async => null;
  @override
  Future<DateTime?> lastModified(String key) async => null;
  @override
  Future<DateTime> write(String key, Uint8List bytes) async => DateTime.now();
  @override
  Future<bool> exists(String key) async => false;
  @override
  Future<void> delete(String key) async {}
  @override
  Future<void> copy(String fromKey, String toKey) async {}
  @override
  Future<List<String>> list(String prefix) async => [];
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
  void setState(VaultState s) => emit(s);
}

class _FakeClipboard implements ClipboardBackend {
  final sensitive = <String>[];
  final plain = <String>[];
  String? content;

  @override
  Future<void> clear() async => content = '';
  @override
  Future<String?> readText() async => content;
  @override
  Future<void> writeText(String text) async {
    content = text;
    if (text.isNotEmpty) plain.add(text);
  }

  @override
  bool get expiresNatively => false;

  @override
  Future<bool?> clearIfUnchanged() async => null;

  @override
  Future<bool> writeSensitive(String text, {Duration? expireAfter}) async {
    content = text;
    sensitive.add(text);
    return false;
  }
}

void main() {
  late EntryCubit entryCubit;
  late _TestVaultCubit vaultCubit;
  late FilterCubit filterCubit;
  late KdbxFile file;
  late KdbxEntry alpha;
  late KdbxEntry beta;
  final navigatorKey = GlobalKey<NavigatorState>();

  KdbxEntry addEntry(String title, String username, String password, {String url = ''}) {
    final e = KdbxEntry.create(file, file.body.rootGroup)
      ..setString(KdbxKeyCommon.TITLE, PlainValue(title))
      ..setString(KdbxKeyCommon.USER_NAME, PlainValue(username))
      ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString(password))
      ..setString(KdbxKeyCommon.URL, PlainValue(url));
    file.body.rootGroup.addEntry(e);
    return e;
  }

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({'currentSortOrder': 'titleAsc'});
    await Settings.init(cacheProvider: SharePreferenceCache());
    entryCubit = EntryCubit();
    file = KdbxFormat(
      null,
      null,
    ).create(Credentials(ProtectedValue.fromString('pw')), 'layout test', header: KdbxHeader.createV3());
    alpha = addEntry('Alpha', 'alice', 'alpha-secret', url: 'https://alpha.example.com');
    beta = addEntry('Beta', 'bob', 'beta-secret');
    file.onSaved();
    vaultCubit = _TestVaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(),
      _FakeRemoteRepo(),
      LocalVaultRepository(QuickUnlocker(), storage: _NoStorage()),
      entryCubit,
      () => false,
      GeneratorProfilesCubit(),
      AccountCubit(_FakeUserRepo()),
      AutocompleteCubit(),
    );
    vaultCubit.setState(
      VaultLoaded(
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
      ),
    );
    filterCubit = FilterCubit()..start(file.body.rootGroup.uuid.uuid, true);
  });

  Future<void> pump(WidgetTester tester, double width, {bool macOS = false, Kv1WelcomeCubit? welcome}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final appSettings = AppSettingsCubit();
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<EntryCubit>.value(value: entryCubit),
          BlocProvider<VaultCubit>.value(value: vaultCubit),
          BlocProvider<FilterCubit>.value(value: filterCubit),
          BlocProvider(create: (_) => SortCubit()),
          BlocProvider(create: (_) => AutofillCubit()),
          BlocProvider(create: (_) => InteractionCubit()),
          BlocProvider(create: (_) => AutocompleteCubit()),
          BlocProvider(create: (_) => AccountCubit(_FakeUserRepo())),
          BlocProvider.value(value: appSettings),
          BlocProvider<Kv1WelcomeCubit>.value(
            value: welcome ?? Kv1WelcomeCubit(data: Kv1Data.browser(), store: Kv1MemoryWelcomeRecordStore()),
          ),
        ],
        child: InAppMessengerWidget(
          appSettingsState: appSettings.state,
          navigatorKey: navigatorKey,
          child: MaterialApp(
            navigatorKey: navigatorKey,
            localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: S.supportedLocales,
            home: AdaptiveVaultLayout(
              macOSMenu: macOS,
              compact: const Scaffold(key: ValueKey('compact scaffold'), body: Text('compact layout')),
              listPane: EntryListWidget(wide: true),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('layout classes', () {
    test('the breakpoints are 600 and 1200 dp', () {
      expect(LayoutClass.forWidth(0), LayoutClass.compact);
      expect(LayoutClass.forWidth(599.9), LayoutClass.compact);
      expect(LayoutClass.forWidth(600), LayoutClass.medium);
      expect(LayoutClass.forWidth(1199.9), LayoutClass.medium);
      expect(LayoutClass.forWidth(1200), LayoutClass.expanded);
    });
  });

  testWidgets('400 dp: the compact screen, untouched', (tester) async {
    await pump(tester, 400);
    expect(find.text('compact layout'), findsOneWidget);
    expect(find.text('Select an entry'), findsNothing);
  });

  testWidgets('Android and iOS keep the compact screen at any width (mobile is unchanged)', (tester) async {
    final original = PlatformCapabilities.current;
    addTearDown(() => PlatformCapabilities.current = original);
    for (final caps in [
      PlatformCapabilities.forPlatform(isAndroid: true, iapGooglePlay: true),
      PlatformCapabilities.forPlatform(isIOS: true, iapAppleAppStore: true),
    ]) {
      PlatformCapabilities.current = caps;
      for (final width in [400.0, 800.0, 1400.0]) {
        await pump(tester, width);
        expect(find.text('compact layout'), findsOneWidget, reason: 'width $width');
        expect(find.text('Select an entry'), findsNothing);
      }
    }
  });

  testWidgets('800 dp: list and detail panes, filters in a drawer', (tester) async {
    await pump(tester, 800);
    expect(find.text('compact layout'), findsNothing);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);
    expect(find.text('Select an entry'), findsOneWidget);
    expect(find.bySemanticsLabel('Filters'), findsNothing);
    expect(find.byIcon(Icons.filter_alt), findsOneWidget);
    // the pane widths follow the spec: list ~360 dp
    expect(tester.getSize(find.byType(EntryListWidget)).width, 360);
  });

  testWidgets('1400 dp: filters, list and detail panes; the filters pane can be hidden', (tester) async {
    await pump(tester, 1400);
    expect(find.text('Select an entry'), findsOneWidget);
    expect(find.text('GROUP'), findsOneWidget); // the filters' tab bar
    expect(tester.getSize(find.byType(EntryListWidget)).width, 400);
    await tester.tap(find.byTooltip('Hide filters'));
    await tester.pumpAndSettle();
    expect(find.text('GROUP'), findsNothing);
    expect(find.byTooltip('Show filters'), findsOneWidget);
  });

  group('toolbar', () {
    testWidgets('the lock button locks the vault', (tester) async {
      await pump(tester, 1400);
      await tester.tap(find.byTooltip('Lock'));
      await tester.pumpAndSettle();
      expect(vaultCubit.state, isA<VaultLocalFileCredentialsRequired>());
    });

    testWidgets('the save button only exists while there is something to save', (tester) async {
      await pump(tester, 1400);
      expect(find.text('SAVE'), findsNothing);
      await tester.tap(find.text('Alpha'));
      await tester.pumpAndSettle();
      expect(find.text('SAVE'), findsNothing);
      entryCubit.updateField(KdbxKeyCommon.TITLE, null, value: PlainValue('Alpha edited'));
      await tester.pumpAndSettle();
      expect(find.text('SAVE'), findsOneWidget);
    });

    testWidgets('the entry pane drops the label of its confirm button when it is too narrow for it', (tester) async {
      await pump(tester, 1400);
      await tester.tap(find.text('Alpha'));
      await tester.pumpAndSettle();
      entryCubit.updateField(KdbxKeyCommon.TITLE, null, value: PlainValue('Alpha edited'));
      await tester.pumpAndSettle();
      expect(find.text('CONFIRM CHANGES'), findsOneWidget);
      // The toolbar of the pane must not overflow when the window is just over the wide breakpoint. The test font is
      // wider than the real one, so only the toolbar's own overflow is of interest here.
      final toolbarOverflows = <String>[];
      final original = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.toString().contains('_ToolbarSlot.trailing')) toolbarOverflows.add(details.exceptionAsString());
      };
      final labels = <double, bool>{};
      final rights = <double, double>{};
      try {
        for (final width in [1000.0, 700.0, 645.0, 600.0]) {
          tester.view.physicalSize = Size(width, 900);
          await tester.pumpAndSettle();
          labels[width] = find.text('CONFIRM CHANGES').evaluate().isNotEmpty;
          final button = find.byTooltip('Confirm changes');
          rights[width] = button.evaluate().isEmpty ? double.nan : tester.getRect(button).right;
        }
        tester.view.physicalSize = const Size(1400, 900);
        await tester.pumpAndSettle();
      } finally {
        FlutterError.onError = original;
      }
      expect(toolbarOverflows, isEmpty);
      // The pane is 1000 - 361 = 639 dp wide there, and under 480 dp from an 841 dp window downwards
      expect(labels, {1000.0: true, 700.0: false, 645.0: false, 600.0: false});
      for (final width in [700.0, 645.0, 600.0]) {
        expect(rights[width], lessThanOrEqualTo(width), reason: 'width $width');
      }
      expect(find.text('CONFIRM CHANGES'), findsOneWidget);
    });

    testWidgets('the menu and filters buttons are at the top left and the menu slides in from the side', (
      tester,
    ) async {
      await pump(tester, 1400);
      final menu = tester.getTopLeft(find.byTooltip('Main menu'));
      final filters = tester.getTopLeft(find.byTooltip('Hide filters'));
      expect(menu.dx, lessThan(filters.dx));
      expect(menu.dy, lessThan(56));
      expect(find.byTooltip('More actions'), findsNothing);
      await tester.tap(find.byTooltip('Main menu'));
      await tester.pumpAndSettle();
      // a Material 3 modal side sheet: full height at the left edge, titled, with a close button
      expect(find.text('Main menu'), findsOneWidget);
      expect(find.text('Help'), findsOneWidget);
      final sheet = tester.getRect(find.ancestor(of: find.text('Main menu'), matching: find.byType(Material)).first);
      expect(sheet.left, 0);
      expect(sheet.top, 0);
      expect(sheet.height, 900);
      expect(sheet.width, 360);
      // the vault screen's toolbar already has Save and Lock
      expect(find.text('LOCK'), findsNothing);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Main menu'), findsNothing);
    });

    testWidgets('the search field and its sort button head the entry list', (tester) async {
      await pump(tester, 1400);
      final list = tester.getRect(find.byType(EntryListWidget));
      final search = tester.getRect(find.byType(TextField));
      final sort = tester.getRect(find.byTooltip('Sort entries'));
      expect(search.left, greaterThanOrEqualTo(list.left));
      expect(search.right, lessThanOrEqualTo(sort.left));
      expect(sort.right, lessThanOrEqualTo(list.right));
      expect(sort.center.dy, closeTo(search.center.dy, 2));
    });

    testWidgets('new entry is a labelled floating action button', (tester) async {
      await pump(tester, 1400);
      expect(find.widgetWithText(FloatingActionButton, 'Entry'), findsOneWidget);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(entryCubit.state, isA<EntryLoaded>());
    });

    testWidgets('at medium widths the filters button opens the filters from the side', (tester) async {
      await pump(tester, 800);
      await tester.tap(find.byTooltip('Reveal search options and other filters'));
      await tester.pumpAndSettle();
      expect(find.text('GROUP'), findsOneWidget);
      expect(find.text('Filters'), findsOneWidget);
      expect(tester.getTopLeft(find.text('GROUP')).dx, lessThan(360));
    });
  });

  group('filter description', () {
    testWidgets('with the filters pane on screen it only appears while the list is filtered', (tester) async {
      await pump(tester, 1400);
      expect(find.text('Showing all entries'), findsNothing);
      filterCubit.changeText('alp');
      await tester.pumpAndSettle();
      expect(find.text('Filtered by text'), findsOneWidget);
      final search = tester.getRect(find.byType(TextField));
      final description = tester.getRect(find.text('Filtered by text'));
      expect(description.top, greaterThanOrEqualTo(search.bottom));
      expect(description.bottom, lessThanOrEqualTo(tester.getRect(find.text('Alpha')).top));
    });

    testWidgets('with the filters pane hidden it is always shown, and tapping it shows the pane', (tester) async {
      await pump(tester, 1400);
      await tester.tap(find.byTooltip('Hide filters'));
      await tester.pumpAndSettle();
      expect(find.text('Showing all entries'), findsOneWidget);
      await tester.tap(find.text('Showing all entries'));
      await tester.pumpAndSettle();
      expect(find.text('GROUP'), findsOneWidget);
      expect(find.text('Showing all entries'), findsNothing);
    });

    testWidgets('at medium widths it is always shown, and tapping it opens the filters from the side', (tester) async {
      await pump(tester, 800);
      expect(find.text('Showing all entries'), findsOneWidget);
      filterCubit.changeText('alp');
      await tester.pumpAndSettle();
      expect(find.text('Filtered by text'), findsOneWidget);
      await tester.tap(find.text('Filtered by text'));
      await tester.pumpAndSettle();
      expect(find.text('GROUP'), findsOneWidget);
    });
  });

  group('introduction', () {
    Kv1WelcomeCubit kv1User() => Kv1WelcomeCubit(
      data: Kv1Data(
        localStorage: FakeKv1LocalStorage({kv1AppSettingsKey: kv1AppSettingsJson()}),
        filesCache: FakeKv1FilesCache(),
      ),
      store: Kv1MemoryWelcomeRecordStore(),
      enabled: true,
    );

    testWidgets('a returning Kee Vault 1 user sees the welcome first, then the usual introduction', (tester) async {
      final welcome = kv1User();
      expect(welcome.state.unlockPending, isTrue);
      await pump(tester, 1400, welcome: welcome);
      // held back while the welcome is waiting to be shown (it is a dialog over the vault screen)
      expect(find.text('Your password entries'), findsNothing);
      expect(find.text('Search and sort your entries'), findsNothing);
      welcome.unlockShown();
      await tester.pumpAndSettle();
      expect(find.text('Your password entries'), findsOneWidget);
      expect(find.text('Search and sort your entries'), findsOneWidget);
      expect(find.text('Filter by group, label, colour and text'), findsOneWidget);
      // dismissing it records it in the same way as for anyone else
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(find.text('Your password entries'), findsNothing);
      expect(Settings.getValue<bool>('introShownVaultSummary'), isTrue);
    });

    testWidgets('the welcome never marks the introduction as seen', (tester) async {
      final welcome = kv1User();
      await pump(tester, 1400, welcome: welcome);
      welcome.signInShown();
      welcome.unlockShown();
      expect(Settings.getValue<bool>('introShownVaultSummary') ?? false, isFalse);
    });

    testWidgets('also without a filters pane, the toolbar hint waits for the welcome', (tester) async {
      final welcome = kv1User();
      await pump(tester, 800, welcome: welcome);
      expect(find.text('Show the filters to filter by group, label, colour and text'), findsNothing);
      welcome.unlockShown();
      await tester.pumpAndSettle();
      expect(find.text('Show the filters to filter by group, label, colour and text'), findsOneWidget);
    });

    testWidgets('points at the filters, the search and sort controls and the entries, and can be dismissed', (
      tester,
    ) async {
      await pump(tester, 1400);
      expect(find.text('Filter by group, label, colour and text'), findsOneWidget);
      expect(find.text('Search and sort your entries'), findsOneWidget);
      expect(find.text('Your password entries'), findsOneWidget);
      // the phone screen's banner is not used here
      expect(find.text('Sort your entries'), findsNothing);
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(find.text('Search and sort your entries'), findsNothing);
      expect(find.text('Filter by group, label, colour and text'), findsNothing);
    });

    testWidgets('without a filters pane, the hint about the filters sits next to their button', (tester) async {
      await pump(tester, 800);
      expect(find.text('Show the filters to filter by group, label, colour and text'), findsOneWidget);
      expect(find.text('Filter by group, label, colour and text'), findsNothing);
      final hint = tester.getRect(find.text('Show the filters to filter by group, label, colour and text'));
      final button = tester.getRect(find.byTooltip('Reveal search options and other filters'));
      expect(hint.left, greaterThan(button.right));
      expect(hint.center.dy, closeTo(button.center.dy, 12));
    });
  });

  testWidgets('tapping a row selects it in the detail pane without a new route', (tester) async {
    await pump(tester, 1000);
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    expect(find.text('Select an entry'), findsNothing);
    expect((entryCubit.state as EntryLoaded).entry.uuid, alpha.uuid);
    expect(find.byType(EditableText), findsWidgets);
    expect(find.text('alpha-secret'), findsNothing); // protected value is not shown in clear
    expect(navigatorKey.currentState!.canPop(), isFalse);
  });

  testWidgets('selecting another row commits the edited entry first', (tester) async {
    await pump(tester, 1000);
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    entryCubit.updateField(KdbxKeyCommon.TITLE, null, value: PlainValue('Alpha edited'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beta'));
    await tester.pumpAndSettle();
    expect(alpha.getString(KdbxKeyCommon.TITLE)!.getText(), 'Alpha edited');
    expect((entryCubit.state as EntryLoaded).entry.uuid, beta.uuid);
  });

  group('another vault', () {
    late KdbxFile other;
    late KdbxEntry gamma;

    setUp(() {
      other = KdbxFormat(
        null,
        null,
      ).create(Credentials(ProtectedValue.fromString('other')), 'another account', header: KdbxHeader.createV3());
      gamma = KdbxEntry.create(other, other.body.rootGroup)
        ..setString(KdbxKeyCommon.TITLE, PlainValue('Gamma'))
        ..setString(KdbxKeyCommon.USER_NAME, PlainValue('gemma'));
      other.body.rootGroup.addEntry(gamma);
      other.onSaved();
    });

    Finder inPane(Finder f) => find.descendant(of: find.byType(EntryDetailPane), matching: f);

    void openOther() => vaultCubit.setState(
      VaultLoaded(
        LocalVaultFile(
          VaultFileVersions(
            current: other,
            remoteMergeTargetLocked: LockedVaultFile(Uint8List(0), DateTime.now(), other.credentials, null, null),
          ),
          DateTime.now(),
          DateTime.now(),
          other.body.rootGroup.uuid.uuid,
          null,
          null,
        ),
      ),
    );

    testWidgets('after locking and signing out, the next account\'s vault does not show the entry that was open', (
      tester,
    ) async {
      await pump(tester, 1400);
      await tester.tap(find.text('Alpha'));
      await tester.pumpAndSettle();
      expect(inPane(find.text('alice')), findsOneWidget);
      entryCubit.updateField(KdbxKeyCommon.USER_NAME, null, value: PlainValue('alice edited'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Lock'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard changes'));
      await tester.pumpAndSettle();
      expect(vaultCubit.state, isA<VaultLocalFileCredentialsRequired>());
      expect(entryCubit.state, isA<EntryInitial>());

      openOther();
      filterCubit.start(other.body.rootGroup.uuid.uuid, true);
      await tester.pumpAndSettle();
      expect(find.text('Gamma'), findsOneWidget);
      expect(find.text('Select an entry'), findsOneWidget);
      expect(find.text('Alpha'), findsNothing);
      expect(find.text('alice'), findsNothing);
      expect(inPane(find.byType(EditableText)), findsNothing);
      expect(alpha.getString(KdbxKeyCommon.USER_NAME)!.getText(), 'alice');
    });

    testWidgets('the detail pane never shows an entry that belongs to a vault other than the open one', (tester) async {
      await pump(tester, 1400);
      entryCubit.startEditing(gamma);
      await tester.pumpAndSettle();
      expect(find.text('Select an entry'), findsOneWidget);
      expect(find.text('gemma'), findsNothing);
      expect(inPane(find.byType(EditableText)), findsNothing);
    });

    testWidgets('nor a new entry that was started in another vault', (tester) async {
      await pump(tester, 1400);
      entryCubit.startCreating(other);
      await tester.pumpAndSettle();
      expect(find.text('Select an entry'), findsOneWidget);
      expect(inPane(find.byType(EditableText)), findsNothing);
    });
  });

  testWidgets('an open entry shows what a save merged into it from another device', (tester) async {
    await pump(tester, 1400);
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    final pane = find.byType(EntryDetailPane);
    expect(find.descendant(of: pane, matching: find.text('alice')), findsOneWidget);

    // The copy of the vault with changes from another device ("Save needed"), which the save continues with
    final pending = (await tester.runAsync(
      () async => KdbxFormat(null, null).read(await file.save(), Credentials(ProtectedValue.fromString('pw'))),
    ))!;
    pending.body.rootGroup.getAllEntries()[alpha.uuid.uuid]!
      ..setString(KdbxKeyCommon.USER_NAME, PlainValue('alice-remote'))
      ..times.lastModificationTime.set(DateTime.now().toUtc().add(const Duration(minutes: 1)));
    vaultCubit.setState(
      VaultLoaded(
        LocalVaultFile(
          VaultFileVersions(
            current: file,
            pending: pending,
            remoteMergeTargetLocked: LockedVaultFile(Uint8List(0), DateTime.now(), file.credentials, null, null),
          ),
          DateTime.now(),
          DateTime.now(),
          file.body.rootGroup.uuid.uuid,
          null,
          null,
        ),
      ),
    );
    file.body.rootGroup.addEntry(KdbxEntry.create(file, file.body.rootGroup));
    await tester.runAsync(() => vaultCubit.save(null, skipRemote: true));
    await tester.pumpAndSettle();

    expect(vaultCubit.currentVaultFile!.files.current, same(pending));
    expect(find.descendant(of: pane, matching: find.text('alice-remote')), findsOneWidget);
    expect(find.descendant(of: pane, matching: find.text('alice')), findsNothing);
    expect((entryCubit.state as EntryLoaded).entry.group.file, same(pending));
  });

  testWidgets('a selection that no longer matches the filter stays shown until another is chosen', (tester) async {
    await pump(tester, 1000);
    await tester.tap(find.text('Beta'));
    await tester.pumpAndSettle();
    filterCubit.changeText('alpha');
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(EntryListWidget), matching: find.text('Beta')), findsNothing); // gone...
    expect((entryCubit.state as EntryLoaded).entry.uuid, beta.uuid); // ...but still selected
    expect(find.text('Select an entry'), findsNothing);
  });

  group('keyboard', () {
    Future<void> press(WidgetTester tester, LogicalKeyboardKey key, {bool shift = false}) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    testWidgets('Ctrl+N starts a new entry, Esc backs out of it', (tester) async {
      await pump(tester, 1000);
      await press(tester, LogicalKeyboardKey.keyN);
      expect(entryCubit.state, isA<EntryLoaded>());
      expect((entryCubit.state as EntryLoaded).entry.uuid, isNull);
      // A new entry counts as having changes, so backing out asks what to do with it
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text(CurrentStrings.current.keep_your_changes_question), findsOneWidget);
      await tester.tap(find.text(CurrentStrings.current.discard.toUpperCase()));
      await tester.pumpAndSettle();
      expect(entryCubit.state, isA<EntryInitial>());
      expect(file.body.rootGroup.entries.length, 2);
      expect(find.text('Select an entry'), findsOneWidget);
    });

    testWidgets('Up and Down move through the visible entries', (tester) async {
      await pump(tester, 1000);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect((entryCubit.state as EntryLoaded).entry.uuid, alpha.uuid);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect((entryCubit.state as EntryLoaded).entry.uuid, beta.uuid);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect((entryCubit.state as EntryLoaded).entry.uuid, beta.uuid);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect((entryCubit.state as EntryLoaded).entry.uuid, alpha.uuid);
    });

    testWidgets('Delete asks for confirmation and then removes the open entry', (tester) async {
      await pump(tester, 1000);
      await tester.tap(find.text('Beta'));
      await tester.pumpAndSettle();
      // focus is in the list, not in a text field
      final focus = FocusManager.instance.primaryFocus;
      if (focus != null && focus is! FocusScopeNode) focus.unfocus();
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expect(find.text(CurrentStrings.current.confirmDeleteEntry), findsOneWidget);
      await tester.tap(find.text(CurrentStrings.current.alertCancel).hitTestable());
      await tester.pumpAndSettle();
      expect(file.body.rootGroup.entries.length, 2);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      await tester.tap(find.text(CurrentStrings.current.delete).last);
      await tester.pumpAndSettle();
      expect(entryCubit.state, isA<EntryInitial>());
      expect(file.body.rootGroup.entries.values.any((e) => e.uuid == beta.uuid), isFalse);
    });

    Future<void> pressDeleteOn(WidgetTester tester, String title) async {
      await pump(tester, 1000);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      final focus = FocusManager.instance.primaryFocus;
      if (focus != null && focus is! FocusScopeNode) focus.unfocus();
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
    }

    testWidgets('Delete moves to the bin and says so while the bin is enabled', (tester) async {
      await pressDeleteOn(tester, 'Beta');
      expect(find.text(CurrentStrings.current.confirmDeleteEntry), findsOneWidget);
      expect(find.text(CurrentStrings.current.confirmDeleteEntryPermanently), findsNothing);
      await tester.tap(find.text(CurrentStrings.current.delete).last);
      await tester.pumpAndSettle();
      expect(file.recycleBin!.entries.values.map((e) => e.uuid), [beta.uuid]);
    });

    testWidgets('Delete says permanently and removes for good while the bin is disabled', (tester) async {
      file.body.meta.recycleBinEnabled.set(false);
      await pressDeleteOn(tester, 'Beta');
      expect(find.text(CurrentStrings.current.confirmDeleteEntryPermanently), findsOneWidget);
      expect(find.text(CurrentStrings.current.confirmDeleteEntry), findsNothing);
      await tester.tap(find.text(CurrentStrings.current.delete).last);
      await tester.pumpAndSettle();
      expect(file.body.rootGroup.entries.values.any((e) => e.uuid == beta.uuid), isFalse);
      expect(file.recycleBin, isNull, reason: 'no bin is created just to hold the deleted entry');
    });

    testWidgets('Delete of an entry already in the bin is permanent whatever the setting', (tester) async {
      await pump(tester, 1000);
      file.deleteEntry(beta); // into the bin, which is enabled
      expect(file.recycleBin!.entries.length, 1);
      vaultCubit.reemitLoadedState();
      // The bin is not part of the entry list, so ask the selection directly
      final context = tester.element(find.byType(Scaffold).first);
      unawaited(EntrySelection(context).delete(beta));
      await tester.pumpAndSettle();
      expect(find.text(CurrentStrings.current.confirmDeleteEntryPermanently), findsOneWidget);
      await tester.tap(find.text(CurrentStrings.current.delete).last);
      await tester.pumpAndSettle();
      expect(file.recycleBin!.entries, isEmpty);
    });

    testWidgets('Ctrl+C copies the password of the open entry, Ctrl+B the username', (tester) async {
      final backend = _FakeClipboard();
      KeeClipboard.backend = backend;
      addTearDown(() => KeeClipboard.backend = PlatformClipboardBackend());
      await pump(tester, 1000);
      await tester.tap(find.text('Alpha'));
      await tester.pumpAndSettle();
      final focus = FocusManager.instance.primaryFocus;
      if (focus != null && focus is! FocusScopeNode) focus.unfocus();
      await press(tester, LogicalKeyboardKey.keyC);
      expect(backend.sensitive, ['alpha-secret']);
      await press(tester, LogicalKeyboardKey.keyB);
      expect(backend.plain, ['alice']);
      await KeeClipboard.clearIfOurs(); // cancels the 60 second auto-clear timer
    });

    testWidgets('Ctrl+C with nothing open is left alone', (tester) async {
      await pump(tester, 1000);
      await press(tester, LogicalKeyboardKey.keyC);
      expect(entryCubit.state, isA<EntryInitial>());
    });

    testWidgets('Ctrl+F focuses the search field', (tester) async {
      await pump(tester, 1000);
      await press(tester, LogicalKeyboardKey.keyF);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'vault search');
    });
  });

  testWidgets('right-clicking a row offers the common actions', (tester) async {
    await pump(tester, 1000);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Alpha')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    for (final label in ['Copy username', 'Copy password', 'Copy URL', 'Open in browser', 'Edit', 'Delete']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect((entryCubit.state as EntryLoaded).entry.uuid, alpha.uuid);
  });

  testWidgets('the macOS menu bar is only built for macOS', (tester) async {
    await pump(tester, 1000);
    expect(find.byType(PlatformMenuBar), findsNothing);
    await pump(tester, 1000, macOS: true);
    expect(find.byType(PlatformMenuBar), findsOneWidget);
  });
}
