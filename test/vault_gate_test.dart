import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/widgets/vault_gate.dart';
import 'package:material_ui/material_ui.dart';

import 'kprpc/app/kprpc_app_test_support.dart';

void main() {
  late AppTestHarness h;

  setUp(() async => h = await AppTestHarness.create());
  tearDown(() => h.dispose());

  Future<void> pump(WidgetTester tester, Widget gate) async {
    await tester.pumpWidget(
      BlocProvider<VaultCubit>.value(
        value: h.vault,
        child: MaterialApp(
          localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: S.supportedLocales,
          home: gate,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  const secret = Text('private page');
  const refusal = 'Unlock your vault to use this.';

  group('unlocked', () {
    testWidgets('shows the page only while the vault is open', (tester) async {
      h.vault.setState(VaultLoaded(h.vaultFor(h.newFile())));
      await pump(tester, const VaultGate.unlocked(child: secret));
      expect(find.text('private page'), findsOneWidget);

      h.vault.lock();
      await tester.pumpAndSettle();
      expect(find.text('private page'), findsNothing);
      expect(find.text(refusal), findsOneWidget);
    });

    testWidgets('refuses before any vault is open', (tester) async {
      h.vault.setState(const VaultInitial());
      await pump(tester, const VaultGate.unlocked(child: secret));
      expect(find.text(refusal), findsOneWidget);
    });
  });

  group('not locked', () {
    testWidgets('shows the page when there is no vault yet (a new or expired subscription)', (tester) async {
      h.vault.setState(const VaultInitial());
      await pump(tester, const VaultGate.notLocked(child: secret));
      expect(find.text('private page'), findsOneWidget);
    });

    for (final (name, state) in <(String, VaultState)>[
      ('the lock screen', const VaultLocalFileCredentialsRequired('locked', false)),
      ('a download password prompt', const VaultDownloadCredentialsRequired('no message', false)),
    ]) {
      testWidgets('refuses at $name', (tester) async {
        h.vault.setState(state);
        await pump(tester, const VaultGate.notLocked(child: secret));
        expect(find.text('private page'), findsNothing);
        expect(find.text(refusal), findsOneWidget);
      });
    }
  });
}
