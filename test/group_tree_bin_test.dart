import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/cubit/filter_cubit.dart';
import 'package:keevault/extension_methods.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/widgets/group_tree.dart';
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

void main() {
  late _TestVaultCubit vaultCubit;
  late FilterCubit filterCubit;
  late KdbxFile file;
  late KdbxGroup alpha;

  /// [binEnabled] false disables the bin setting, and [withBin] creates the bin group with one group in it.
  Future<void> setUpVault({required bool binEnabled, bool withBin = false}) async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    file = KdbxFormat(
      null,
      null,
    ).create(Credentials(ProtectedValue.fromString('pw')), 'Database name', header: KdbxHeader.createV3());
    alpha = KdbxGroup.create(ctx: file.ctx, parent: file.body.rootGroup, name: 'Alpha');
    file.body.rootGroup.addGroup(alpha);
    if (withBin) {
      final bin = file.getRecycleBinOrCreate();
      bin.addGroup(KdbxGroup.create(ctx: file.ctx, parent: bin, name: 'Binned'));
    }
    if (!binEnabled) file.body.meta.recycleBinEnabled.set(false);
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
  }

  Future<void> pumpTree(WidgetTester tester) async {
    tester.view.physicalSize = const Size(600, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<VaultCubit>.value(value: vaultCubit),
          BlocProvider<FilterCubit>.value(value: filterCubit),
        ],
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          home: const Scaffold(body: GroupTreeWidget(treeMode: GroupTreeMode.all)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> longPress(WidgetTester tester, String label) async {
    await tester.longPress(find.text(label));
    await tester.pumpAndSettle();
  }

  group('isDeletedPermanently', () {
    test('is false for an item outside the bin while the bin is enabled', () async {
      await setUpVault(binEnabled: true, withBin: true);
      expect(alpha.isDeletedPermanently, isFalse);
    });

    test('is true for an item in the bin, whatever the setting', () async {
      for (final enabled in [true, false]) {
        await setUpVault(binEnabled: enabled, withBin: true);
        expect(file.recycleBin!.groups.values.single.isDeletedPermanently, isTrue, reason: 'bin enabled: $enabled');
      }
    });

    test('is true for everything while the bin is disabled', () async {
      await setUpVault(binEnabled: false);
      expect(alpha.isDeletedPermanently, isTrue);
      final entry = KdbxEntry.create(file, alpha);
      alpha.addEntry(entry);
      expect(entry.isDeletedPermanently, isTrue);
    });

    test('treats a vault that never set the option as enabled', () async {
      await setUpVault(binEnabled: true);
      expect(file.body.meta.recycleBinEnabled.get(), isNull);
      expect(alpha.isDeletedPermanently, isFalse);
    });
  });

  testWidgets('the vault name comes from the database name, not the root group', (tester) async {
    await setUpVault(binEnabled: true);
    file.body.meta.databaseName.set('Renamed vault');
    file.body.rootGroup.name.set('Old group name');
    await pumpTree(tester);
    expect(find.text('Renamed vault'), findsOneWidget);
    expect(find.text('Old group name'), findsNothing);
  });

  testWidgets('deleting a group says it goes to the bin while the bin is enabled', (tester) async {
    await setUpVault(binEnabled: true);
    await pumpTree(tester);
    await longPress(tester, 'Alpha');
    await tester.tap(find.text(CurrentStrings.current.detDelEntry.toUpperCase()));
    await tester.pumpAndSettle();
    expect(find.text(CurrentStrings.current.deleteGroupConfirm), findsOneWidget);
    expect(find.text(CurrentStrings.current.permanentlyDeleteGroupConfirm), findsNothing);
    await tester.tap(find.text(CurrentStrings.current.detDelEntry));
    await tester.pumpAndSettle();
    expect(file.recycleBin!.groups.values, [alpha]);
  });

  testWidgets('deleting a group says permanently while the bin is disabled, and removes it for good', (tester) async {
    await setUpVault(binEnabled: false);
    await pumpTree(tester);
    await longPress(tester, 'Alpha');
    await tester.tap(find.text(CurrentStrings.current.detDelEntry.toUpperCase()));
    await tester.pumpAndSettle();
    expect(find.text(CurrentStrings.current.permanentlyDeleteGroupConfirm), findsOneWidget);
    expect(find.text(CurrentStrings.current.deleteGroupConfirm), findsNothing);
    await tester.tap(find.text(CurrentStrings.current.detDelEntryPerm));
    await tester.pumpAndSettle();
    expect(file.body.rootGroup.groups, isEmpty);
    expect(file.recycleBin, isNull);
  });

  testWidgets('an existing bin is still shown and can be emptied while the bin is disabled', (tester) async {
    await setUpVault(binEnabled: false, withBin: true);
    await pumpTree(tester);
    final binName = file.recycleBin!.name.get()!;
    expect(find.text(binName), findsOneWidget);
    await longPress(tester, binName);
    await tester.tap(find.text(CurrentStrings.current.menuEmptyTrash.toUpperCase()));
    await tester.pumpAndSettle();
    expect(find.text(CurrentStrings.current.menuEmptyTrashAlertBody), findsOneWidget);
    await tester.tap(find.text(CurrentStrings.current.detDelEntryPerm));
    await tester.pumpAndSettle();
    expect(file.recycleBin!.groups, isEmpty);
  });
}
