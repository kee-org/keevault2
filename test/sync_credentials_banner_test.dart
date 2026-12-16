import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/widgets/sync_credentials_banner.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() async => CurrentStrings.load(const Locale('en')));

  late List<String> attempts;
  late bool Function(String) accepts;
  late Completer<void>? holdAttempt;

  setUp(() {
    attempts = [];
    accepts = (p) => p == 'right';
    holdAttempt = null;
  });

  Future<void> pumpOpener(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => unawaited(
              showDialog<void>(
                context: context,
                builder: (_) => SyncPasswordDialog(
                  attempt: (password) async {
                    attempts.add(password);
                    await holdAttempt?.future;
                    return accepts(password);
                  },
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester, String password) async {
    await tester.enterText(find.byType(TextField), password);
    await tester.tap(find.text(CurrentStrings.current.syncPasswordSubmit));
    await tester.pumpAndSettle();
  }

  testWidgets('a password that is not accepted keeps the dialog open and says so', (tester) async {
    await pumpOpener(tester);
    await submit(tester, 'wrong');
    expect(attempts, ['wrong']);
    expect(find.byType(SyncPasswordDialog), findsOneWidget);
    expect(find.text(CurrentStrings.current.syncPasswordNotAccepted), findsOneWidget);
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.controller.text, 'wrong');
    expect(field.controller.selection, const TextSelection(baseOffset: 0, extentOffset: 5));
    expect(field.focusNode.hasFocus, isTrue);
    await submit(tester, 'right');
    expect(attempts, ['wrong', 'right']);
    expect(find.byType(SyncPasswordDialog), findsNothing);
  });

  testWidgets('the error clears once the password is edited', (tester) async {
    await pumpOpener(tester);
    await submit(tester, 'wrong');
    final error = find.text(CurrentStrings.current.syncPasswordNotAccepted);
    expect(error, findsOneWidget);
    await tester.enterText(find.byType(TextField), 'r');
    await tester.pumpAndSettle();
    expect(error, findsNothing);
    await submit(tester, 'wrong again');
    expect(error, findsOneWidget);
  });

  testWidgets('cancel closes without trying anything', (tester) async {
    await pumpOpener(tester);
    await tester.tap(find.text(CurrentStrings.current.alertCancel));
    await tester.pumpAndSettle();
    expect(find.byType(SyncPasswordDialog), findsNothing);
    expect(attempts, isEmpty);
  });

  testWidgets('an empty password is not tried, and one try runs at a time', (tester) async {
    await pumpOpener(tester);
    await submit(tester, '');
    expect(attempts, isEmpty);
    holdAttempt = Completer();
    await tester.enterText(find.byType(TextField), 'right');
    await tester.tap(find.text(CurrentStrings.current.syncPasswordSubmit));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(attempts, ['right']);
    holdAttempt!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(SyncPasswordDialog), findsNothing);
  });
}
