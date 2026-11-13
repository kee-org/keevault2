import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_treeview/flutter_treeview.dart';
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
import 'package:keevault/widgets/group_move_tree.dart';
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
  late KdbxFile file;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    file = KdbxFormat(
      null,
      null,
    ).create(Credentials(ProtectedValue.fromString('pw')), 'move tree test', header: KdbxHeader.createV3());
    file.body.rootGroup.addGroup(KdbxGroup.create(ctx: file.ctx, parent: file.body.rootGroup, name: 'Alpha'));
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
  });

  /// The move tree is shown inside an OpenContainer, whose page Material defaults to white.
  Future<void> pumpMoveTree(WidgetTester tester, ThemeData theme) async {
    await tester.pumpWidget(
      BlocProvider<VaultCubit>.value(
        value: vaultCubit,
        child: MaterialApp(
          theme: theme,
          home: Material(
            color: Colors.white,
            child: GroupMoveTreeListWidget(
              initialSelectedUuid: file.body.rootGroup.uuid.uuid,
              title: 'Choose',
              nodes: [
                Node<String>(
                  key: file.body.rootGroup.uuid.uuid,
                  label: 'Root',
                  data: file.body.rootGroup.uuid.uuid,
                  expanded: true,
                  children: [Node<String>(key: 'alpha', label: 'Alpha', data: 'alpha')],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> hoverOver(WidgetTester tester, Finder target) async {
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(gesture.removePointer);
    await gesture.addPointer(location: Offset.zero);
    await gesture.moveTo(tester.getCenter(target));
    // Let the InkWell's hover highlight fade in
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  /// The Material the row's InkWell paints its hover highlight on
  RenderBox rowMaterial(WidgetTester tester, String label) =>
      tester.renderObject<RenderBox>(find.ancestor(of: find.text(label), matching: find.byType(Material)).first);

  testWidgets('hovering a row in the move tree paints the app theme hover colour, in dark mode too', (tester) async {
    final theme = ThemeData(brightness: Brightness.dark);
    await pumpMoveTree(tester, theme);

    expect(rowMaterial(tester, 'Alpha'), isNot(paints..rect(color: theme.hoverColor)));

    await hoverOver(tester, find.text('Alpha'));

    expect(rowMaterial(tester, 'Alpha'), paints..rect(color: theme.hoverColor));
    // Not the light grey the treeview package used to force whatever the theme
    expect(rowMaterial(tester, 'Alpha'), isNot(paints..rect(color: Colors.grey.shade100)));
  });

  for (final brightness in Brightness.values) {
    testWidgets('the selected row in the move tree uses the theme tonal selection colours ($brightness)', (
      tester,
    ) async {
      final theme = ThemeData(brightness: brightness);
      await pumpMoveTree(tester, theme);
      final scheme = theme.colorScheme;

      expect(
        find.ancestor(
          of: find.text('Root'),
          matching: find.byWidgetPredicate((w) => w is Container && w.color == scheme.secondaryContainer),
        ),
        findsOneWidget,
      );
      expect(tester.widget<Text>(find.text('Root')).style!.color, scheme.onSecondaryContainer);
      // The unselected row keeps the normal label colour
      expect(tester.widget<Text>(find.text('Alpha')).style!.color, isNot(scheme.onSecondaryContainer));
    });
  }
}
