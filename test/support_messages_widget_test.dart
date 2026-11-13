import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/vault_backend/messages_service.dart';
import 'package:keevault/vault_backend/remote_service.dart';
import 'package:keevault/vault_backend/tokens.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/widgets/support_messages.dart';
import 'package:material_ui/material_ui.dart';

/// Records calls and returns configurable results instead of talking to the backend.
class _FakeMessagesService extends MessagesService {
  _FakeMessagesService()
    : super(Stage.dev, (u, n) async => Tokens(), service: RemoteService.withDio('messages', Dio()));

  SupportConversation? listResult;
  Object? listError;
  int listCalls = 0;

  bool createResult = true;
  final List<({SupportUser supportUser, String body})> createCalls = [];

  bool addResult = true;
  final List<({Map<String, dynamic>? changes, String? body})> addCalls = [];

  @override
  Future<SupportConversation> list(User user) async {
    listCalls++;
    if (listError != null) throw listError!;
    return listResult!;
  }

  @override
  Future<bool> create(User user, SupportUser supportUser, String body) async {
    createCalls.add((supportUser: supportUser, body: body));
    return createResult;
  }

  @override
  Future<bool> add(User user, {Map<String, dynamic>? changes, String? body}) async {
    addCalls.add((changes: changes, body: body));
    return addResult;
  }
}

Future<void> _pumpView(WidgetTester tester, _FakeMessagesService fake, User user) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(
        body: SupportMessagesView(service: fake, user: user),
      ),
    ),
  );
  // Lets the fake list future complete. Not pumpAndSettle here: a spinner that is still showing never settles.
  await tester.pump();
  await tester.pump();
}

/// Fields in the view are, in order: first name, last name, new message.
Finder _field(int index) => find.byType(TextField).at(index);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
}

void main() {
  final user = User()..email = 'user@example.com';

  testWidgets('without a support account, sending creates one with anonymous names', (tester) async {
    final fake = _FakeMessagesService()..listResult = SupportConversation(user: null, messages: []);

    await _pumpView(tester, fake, user);

    expect(find.text('Update details'), findsNothing);
    expect(find.text("You haven't sent us any messages yet."), findsOneWidget);

    await tester.enterText(_field(2), 'Hello support');
    await tester.pump();
    await _tap(tester, find.widgetWithText(FilledButton, 'Send message'));
    await tester.pump();
    await tester.pump();

    expect(fake.createCalls, hasLength(1));
    expect(fake.createCalls.single.supportUser.firstname, 'Anonymous');
    expect(fake.createCalls.single.supportUser.lastname, 'Anonymous');
    expect(fake.createCalls.single.supportUser.useEmail, isTrue);
    expect(fake.createCalls.single.body, 'Hello support');
    expect(fake.addCalls, isEmpty);

    // The account is created, so the user is told and the field is cleared
    expect(find.text('Message sent'), findsOneWidget);
    await _tap(tester, find.widgetWithText(TextButton, 'OK'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_field(2)).controller!.text, '');
  });

  testWidgets('with a support account, both messages are listed and only changed details are saved', (tester) async {
    final fake = _FakeMessagesService()
      ..listResult = SupportConversation(
        user: SupportUser(firstname: 'Ann', lastname: 'Lee', useEmail: false),
        messages: [
          SupportMessage(at: '2024-05-01T10:00:00Z', from: 'me', body: 'First question'),
          SupportMessage(at: '2024-05-02T10:00:00Z', from: 'support', body: 'Our answer'),
        ],
      );

    await _pumpView(tester, fake, user);

    expect(find.text('Me'), findsOneWidget);
    expect(find.text('Kee Vault Support'), findsOneWidget);
    expect(find.text('Update details'), findsOneWidget);
    expect(tester.widget<TextField>(_field(0)).controller!.text, 'Ann');

    await tester.enterText(_field(0), 'Anne');
    await tester.pump();
    await _tap(tester, find.widgetWithText(OutlinedButton, 'Update details'));
    await tester.pump();
    await tester.pump();

    expect(fake.addCalls, hasLength(1));
    expect(fake.addCalls.single.changes, {'firstname': 'Anne'});
    expect(fake.addCalls.single.body, isNull);
    expect(find.text('Your details have been saved.'), findsOneWidget);

    // The reload happens after the backend has had a moment to index the change
    await tester.pump(const Duration(milliseconds: 300));
    expect(fake.listCalls, 2);
  });

  testWidgets('sending with a support account adds the message body', (tester) async {
    final fake = _FakeMessagesService()
      ..listResult = SupportConversation(
        user: SupportUser(firstname: 'Ann', lastname: 'Lee', useEmail: true),
        messages: [],
      );

    await _pumpView(tester, fake, user);

    await tester.enterText(_field(2), 'Hello team');
    await tester.pump();
    await _tap(tester, find.widgetWithText(FilledButton, 'Send message'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(fake.createCalls, isEmpty);
    expect(fake.addCalls, hasLength(1));
    expect(fake.addCalls.single.body, 'Hello team');
    expect(fake.addCalls.single.changes, isNull);
    expect(tester.widget<TextField>(_field(2)).controller!.text, '');
  });

  testWidgets('a message body with markup is shown as unavailable', (tester) async {
    final fake = _FakeMessagesService()
      ..listResult = SupportConversation(
        user: SupportUser(firstname: 'Ann', lastname: 'Lee', useEmail: false),
        messages: [SupportMessage(at: '2024-05-03T10:00:00Z', from: 'support', body: '<b>x</b>')],
      );

    await _pumpView(tester, fake, user);

    expect(
      find.text(
        "There's a message here but we can't display it right now. Please use the community forum for assistance.",
      ),
      findsOneWidget,
    );
    expect(find.textContaining('<b>'), findsNothing);
  });

  testWidgets('a failed list shows the load error', (tester) async {
    final fake = _FakeMessagesService()..listError = Exception('offline');

    await _pumpView(tester, fake, user);

    expect(
      find.text("Sorry, we couldn't load your messages. Please try again later or use the community forum."),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.refresh), findsOneWidget);
  });
}
