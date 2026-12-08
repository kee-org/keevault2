import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/theme.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/widgets/bottom.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeUserRepo implements UserRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRemoteRepo implements RemoteVaultRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestVaultCubit extends VaultCubit {
  _TestVaultCubit(EntryCubit entry)
    : super(
        _FakeUserRepo(),
        QuickUnlocker(),
        _FakeRemoteRepo(),
        LocalVaultRepository(QuickUnlocker()),
        entry,
        () => false,
        GeneratorProfilesCubit(),
        AccountCubit(_FakeUserRepo()),
        AutocompleteCubit(),
      );

  void setState(VaultState s) => emit(s);
}

/// A vault with a change that has not been saved, so the Save Vault button shows
LocalVaultFile _dirtyVault() {
  final file = KdbxFormat(
    null,
    null,
  ).create(Credentials(ProtectedValue.fromString('pw')), 'bottom bar test', header: KdbxHeader.createV3());
  file.onSaved();
  file.body.rootGroup.addEntry(KdbxEntry.create(file, file.body.rootGroup));
  return LocalVaultFile(
    VaultFileVersions(
      current: file,
      remoteMergeTargetLocked: LockedVaultFile(Uint8List(0), DateTime.now(), file.credentials, null, null),
    ),
    DateTime.now(),
    DateTime.now(),
    file.body.rootGroup.uuid.uuid,
    null,
    null,
  );
}

void main() {
  // The default test font draws every glyph a full em wide, which says nothing about whether a label fits
  setUpAll(() async {
    final loader = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      loader.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Roboto-$weight.ttf').readAsBytesSync())));
    }
    await loader.load();
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
  });

  // The app's own theme matters: it makes the bar much shorter than Material's default
  final themes = {'light': AppTheme.buildLight(fontFamily: 'Roboto'), 'dark': AppTheme.buildDark(fontFamily: 'Roboto')};

  for (final MapEntry(key: themeName, value: theme) in themes.entries) {
    for (final width in [360.0, 412.0]) {
      for (final statusIcon in [false, true]) {
        final name = '$themeName, ${width.toInt()}dp wide, ${statusIcon ? 'with' : 'without'} status icon';
        testWidgets('Save Vault is full size in the bottom bar: $name', (tester) async {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final entryCubit = EntryCubit();
          final vaultCubit = _TestVaultCubit(entryCubit);
          final vault = _dirtyVault();
          vaultCubit.setState(statusIcon ? VaultBackgroundError(vault, 'error', false) : VaultLoaded(vault));

          await tester.pumpWidget(
            MultiBlocProvider(
              providers: [
                BlocProvider<EntryCubit>.value(value: entryCubit),
                BlocProvider<VaultCubit>.value(value: vaultCubit),
              ],
              child: MaterialApp(
                theme: theme,
                localizationsDelegates: S.localizationsDelegates,
                supportedLocales: S.supportedLocales,
                home: Scaffold(
                  bottomNavigationBar: BottomBarWidget(() {}, fabLabel: 'Entry'),
                  floatingActionButton: FloatingActionButton.extended(
                    onPressed: () {},
                    icon: const Icon(Icons.add),
                    label: const Text('Entry'),
                  ),
                  floatingActionButtonLocation: FloatingActionButtonLocation.endDocked,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byIcon(Icons.sync_problem), statusIcon ? findsOneWidget : findsNothing);
          final label = find.text('SAVE VAULT');
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: label, matching: find.byType(RichText)),
          );
          // On screen size, so that any scaling applied by an ancestor counts
          final scale = tester.getRect(label).height / tester.getSize(label).height;
          expect(paragraph.text.style!.fontSize! * scale, greaterThanOrEqualTo(14));
          expect(paragraph.didExceedMaxLines, isFalse, reason: 'label must not be cut short');
          expect(tester.getSize(label).height, lessThan(24), reason: 'label must be on one line');
          final button = tester.getRect(find.byType(FilledButton));
          expect(button.height, greaterThanOrEqualTo(32));
          expect(button.right, lessThanOrEqualTo(tester.getRect(find.byType(FloatingActionButton)).left));
        });
      }
    }
  }
}
