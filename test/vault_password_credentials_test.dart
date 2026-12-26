// A password that was not accepted is offered again, hidden and selected, so a typo can be fixed.
import 'dart:async';

import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_backends.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/widgets/vault_password_credentials.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'credentials/quick_unlock/fake_quick_unlock_backend.dart';

void main() {
  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
  });

  Future<List<String>> pump(WidgetTester tester, {String? failedPassword, Future<void> Function()? check}) async {
    final submitted = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: VaultPasswordCredentialsWidget(
            reason: 'Unlock',
            onSubmit: (p) async {
              submitted.add(p);
              await check?.call();
            },
            showError: failedPassword != null,
            quStatus: QUStatus.unavailable,
            failedPassword: failedPassword,
          ),
        ),
      ),
    );
    await tester.pump();
    return submitted;
  }

  EditableText field(WidgetTester tester) => tester.widget<EditableText>(find.byType(EditableText));

  testWidgets('starts empty when no attempt failed', (tester) async {
    await pump(tester);
    expect(field(tester).controller.text, isEmpty);
  });

  testWidgets('offers the failed password again, hidden and all selected', (tester) async {
    await pump(tester, failedPassword: 'correct horse batery');
    final editable = field(tester);
    expect(editable.controller.text, 'correct horse batery');
    expect(editable.obscureText, isTrue);
    expect(editable.controller.selection, const TextSelection(baseOffset: 0, extentOffset: 20));
    expect(editable.focusNode.hasFocus, isTrue);
  });

  testWidgets('the failed password can be corrected and submitted', (tester) async {
    final submitted = await pump(tester, failedPassword: 'pasword');
    final controller = field(tester).controller;
    controller.value = const TextEditingValue(text: 'password', selection: TextSelection.collapsed(offset: 8));
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(submitted, ['password']);
  });

  testWidgets('typing replaces the failed password', (tester) async {
    final submitted = await pump(tester, failedPassword: 'pasword');
    await tester.enterText(find.byType(TextFormField), 'something else');
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(submitted, ['something else']);
  });

  testWidgets('a field kept between attempts offers a newly failed password but leaves typing alone', (tester) async {
    // Usually a progress indicator replaces the screen between attempts; here the same field is kept
    await pump(tester);
    await pump(tester, failedPassword: 'pasword');
    expect(field(tester).controller.text, 'pasword');
    expect(field(tester).controller.selection, const TextSelection(baseOffset: 0, extentOffset: 7));
    await tester.enterText(find.byType(TextFormField), 'passw');
    // The same failed password again, or one that is now forgotten: what is being typed stays
    await pump(tester, failedPassword: 'pasword');
    expect(field(tester).controller.text, 'passw');
    await pump(tester);
    expect(field(tester).controller.text, 'passw');
  });

  testWidgets('the error clears once the password is edited, but not when only the cursor moves', (tester) async {
    await pump(tester, failedPassword: 'pasword');
    final error = find.text(CurrentStrings.current.tryAgain);
    expect(error, findsOneWidget);
    field(tester).controller.selection = const TextSelection.collapsed(offset: 3);
    await tester.pumpAndSettle();
    expect(error, findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'password');
    await tester.pumpAndSettle();
    expect(error, findsNothing);
    // Another failure in the same field shows it again
    await pump(tester, failedPassword: 'password');
    await tester.pumpAndSettle();
    expect(error, findsOneWidget);
  });

  testWidgets('the required error clears once something is typed', (tester) async {
    await pump(tester);
    final error = find.text(CurrentStrings.current.this_field_required);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(error, findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'p');
    await tester.pumpAndSettle();
    expect(error, findsNothing);
  });

  testWidgets('more submits while a password is being checked are ignored', (tester) async {
    var checking = Completer<void>();
    final submitted = await pump(tester, check: () => checking.future);
    await tester.enterText(find.byType(TextFormField), 'password');
    // The keyboard's action, then taps on Unlock before the screen is rebuilt (the action ends the text input, so it
    // cannot be repeated here)
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.tap(find.byType(FilledButton));
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    // And after it is rebuilt, with the button disabled
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(submitted, ['password']);

    // Once that check is done (the password was wrong and the screen kept), it can be submitted again
    checking.complete();
    checking = Completer<void>();
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNotNull);
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(submitted, ['password', 'password']);
    checking.complete();
  });

  group('nothing stored for quick unlock', () {
    Future<void> pumpWith(WidgetTester tester, String kind) async {
      QuickUnlockBackends.instance = FakeQuickUnlockBackend(
        needsEnrolment: true,
        readNeedsUserAction: true,
        kind: kind,
      );
      addTearDown(() => QuickUnlockBackends.instance = null);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: S.supportedLocales,
          home: Scaffold(
            body: VaultPasswordCredentialsWidget(
              reason: 'Unlock',
              onSubmit: (_) async {},
              forceBiometric: () async => false,
              showError: true,
              quStatus: QUStatus.mapAvailable,
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('on Linux is how every start begins, so it is not an error', (tester) async {
      await pumpWith(tester, 'polkit-session');
      expect(find.text(CurrentStrings.current.quickUnlockPasswordAfterStart), findsOneWidget);
      expect(find.text(CurrentStrings.current.biometricsMaybeExpired), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
    });

    testWidgets('elsewhere means that it expired', (tester) async {
      await pumpWith(tester, 'windows-hello');
      expect(find.text(CurrentStrings.current.quickUnlockPasswordAfterStart), findsNothing);
      expect(find.text(CurrentStrings.current.biometricsMaybeExpired), findsOneWidget);
    });
  });

  test('PasswordAttempt offers its value only after a failure, until forgotten', () {
    final attempt = PasswordAttempt();
    expect(attempt.retryValue(failed: true), isNull);
    attempt.remember('pasword');
    expect(attempt.retryValue(failed: false), isNull);
    expect(attempt.retryValue(failed: true), 'pasword');
    attempt.forget();
    expect(attempt.retryValue(failed: true), isNull);
  });
}
