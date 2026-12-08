import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/device_approval/device_approval_approver.dart';
import 'package:keevault/device_approval/device_approval_crypto.dart';
import 'package:keevault/device_approval/device_approval_payload.dart';
import 'package:keevault/device_approval/device_approval_relay.dart';
import 'package:keevault/device_approval/device_approval_relays.dart';
import 'package:keevault/device_approval/device_approval_requester.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_backend/tokens.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/widgets/device_approval/device_approval_approve_screen.dart';
import 'package:keevault/widgets/device_approval/device_approval_request_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../device_approval/fake_device_approval_relay.dart';

class _FakeUserRepo implements UserRepository {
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

/// A vault cubit whose approver payload is fixed, so the approve screen can be tested without an open vault.
class _PayloadVaultCubit extends VaultCubit {
  _PayloadVaultCubit(this.payload)
    : super(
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

  final DeviceApprovalPayload? payload;

  @override
  Future<DeviceApprovalPayload?> deviceApprovalPayload(User user) async => payload;
}

const _emailHashed = 'email-hash-1';
const _token = 'identity-token-1';
const _poll = Duration(milliseconds: 1);

DeviceApprovalPayload _payload() => const DeviceApprovalPayload(
  userId: 'user-1',
  emailHashed: _emailHashed,
  kdbxBase64Hash: 'a2RieA==',
  kdbxKdfCacheKey: 'kdf-key',
  kdbxKdfResultBase64: 'cmVzdWx0',
  userPassKey: 'pass-key',
);

/// A code that is certainly not the right one.
String _wrongCode(String code) => code == '000000' ? '000001' : '000000';

void main() {
  late FakeDeviceApprovalRelay relay;
  late DeviceApprovalRelay? savedRelay;

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    savedRelay = DeviceApprovalRelays.instance;
    relay = FakeDeviceApprovalRelay(clock: DateTime.now, accountByToken: {_token: _emailHashed});
    DeviceApprovalRelays.instance = relay;
  });

  tearDown(() {
    DeviceApprovalRelays.instance = savedRelay!;
  });

  /// Lets real time and fake time pass until [finder] shows (or [condition] holds).
  Future<void> until(WidgetTester tester, bool Function() condition, {String what = 'condition'}) async {
    for (var i = 0; i < 2000 && !condition(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1)));
      await tester.pump(const Duration(milliseconds: 2));
    }
    expect(condition(), isTrue, reason: 'timed out waiting for $what');
  }

  bool shown(Finder finder) => finder.evaluate().isNotEmpty;

  /// Lets the polls that are still scheduled run to their end, so that no timer is left pending when the test ends.
  Future<void> drain(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1)));
      await tester.pump(const Duration(milliseconds: 5));
    }
  }

  Finder codeText(String code) =>
      find.byWidgetPredicate((widget) => widget is SelectableText && widget.data == formatApprovalCode(code));

  group('DeviceApprovalRequestDialog', () {
    late DeviceApprovalPayload? popped;
    var closed = false;

    Future<void> openDialog(WidgetTester tester) async {
      popped = null;
      closed = false;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: S.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    popped = await showDialog<DeviceApprovalPayload>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => const DeviceApprovalRequestDialog(
                        emailHashed: _emailHashed,
                        expectedUserId: 'user-1',
                        pollInterval: _poll,
                      ),
                    );
                    closed = true;
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
    }

    testWidgets('shows the waiting text, then the code, and pops with the payload once the phone approves', (
      tester,
    ) async {
      await openDialog(tester);
      final str = CurrentStrings.current;
      await until(tester, () => shown(find.text(str.deviceApprovalOpenPhone)), what: 'the waiting text');
      await until(tester, () => relay.requestIds.isNotEmpty, what: 'the request');

      final phone = DeviceApprovalApprover(relay, pollInterval: _poll);
      final pending = await tester.runAsync(() => phone.pending(_token));
      final handshake = await tester.runAsync(() => phone.accept(accessToken: _token, request: pending!.single));
      String? code;
      unawaited(handshake!.code.then((value) => code = value, onError: (Object _) {}));

      await until(tester, () => code != null && shown(codeText(code!)), what: 'the code');
      expect(shown(find.text(str.deviceApprovalTypeCode)), isTrue);

      await tester.runAsync(() => handshake.confirm(typedCode: code!, payload: _payload()));
      await until(tester, () => closed, what: 'the dialog to close');
      expect(popped?.userId, 'user-1');
      expect(popped?.userPassKey, 'pass-key');
      await drain(tester);
    });

    testWidgets('a denied sign-in shows the denied text and Close pops with nothing', (tester) async {
      await openDialog(tester);
      final str = CurrentStrings.current;
      await until(tester, () => relay.requestIds.isNotEmpty, what: 'the request');

      final phone = DeviceApprovalApprover(relay, pollInterval: _poll);
      final pending = await tester.runAsync(() => phone.pending(_token));
      final handshake = await tester.runAsync(() => phone.accept(accessToken: _token, request: pending!.single));
      await tester.runAsync(() => handshake!.deny());

      await until(tester, () => shown(find.text(str.deviceApprovalDenied)), what: 'the denied text');
      expect(shown(find.text(str.alertCancel)), isFalse);
      await tester.tap(find.text(str.alertClose));
      await until(tester, () => closed, what: 'the dialog to close');
      expect(popped, isNull);
      await drain(tester);
    });

    testWidgets('Cancel pops with nothing and tells the relay', (tester) async {
      await openDialog(tester);
      final str = CurrentStrings.current;
      await until(tester, () => shown(find.text(str.deviceApprovalOpenPhone)), what: 'the waiting text');
      await until(tester, () => relay.requestIds.isNotEmpty, what: 'the request');

      await tester.tap(find.text(str.alertCancel));
      await until(tester, () => closed, what: 'the dialog to close');
      await until(tester, () => relay.cancelledRequestIds.isNotEmpty, what: 'the cancel to reach the relay');
      expect(popped, isNull);
      expect(relay.cancelledRequestIds, relay.requestIds);
      await drain(tester);
    });
  });

  group('DeviceApprovalApproveScreen', () {
    late DeviceApprovalRequester requester;

    Future<void> pumpScreen(WidgetTester tester, DeviceApprovalPayload? payload) async {
      final user = User()
        ..id = 'user-1'
        ..emailHashed = _emailHashed
        ..tokens = (Tokens()..identity = _token);
      await tester.pumpWidget(
        BlocProvider<VaultCubit>.value(
          value: _PayloadVaultCubit(payload),
          child: MaterialApp(
            localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: S.supportedLocales,
            home: DeviceApprovalApproveScreen(user: user, pollInterval: _poll),
          ),
        ),
      );
      await tester.pump();
    }

    setUp(() {
      requester = DeviceApprovalRequester(relay, pollInterval: _poll);
    });

    testWidgets('lists a pending request, accepts it, and approves with the typed code', (tester) async {
      final str = CurrentStrings.current;
      final session = (await tester.runAsync(
        () =>
            requester.start(emailHashed: _emailHashed, expectedUserId: 'user-1', deviceDescription: 'Kee Vault on web'),
      ))!;

      await pumpScreen(tester, _payload());
      await until(tester, () => shown(find.text('Kee Vault on web')), what: 'the request in the list');

      await tester.tap(find.text('Kee Vault on web'));
      await tester.pump();
      await until(tester, () => shown(find.byType(TextField)), what: 'the code field');
      expect(shown(find.text(str.deviceApprovalWaitingForCode)), isFalse);

      // The other device shows the code; the test reads it from the session.
      final code = (await tester.runAsync(() => session.code))!;
      await tester.enterText(find.byType(TextField), _wrongCode(code));
      await tester.tap(find.widgetWithText(FilledButton, str.deviceApprovalApprove));
      await until(tester, () => shown(find.text(str.deviceApprovalWrongCode)), what: 'the wrong code text');
      expect(shown(find.byType(TextField)), isTrue);

      await tester.enterText(find.byType(TextField), code);
      await tester.tap(find.widgetWithText(FilledButton, str.deviceApprovalApprove));
      await until(tester, () => shown(find.text(str.deviceApprovalApproved)), what: 'the approved text');

      final payload = (await tester.runAsync(() => session.result))!;
      expect(payload.userId, 'user-1');
      expect(payload.userPassKey, 'pass-key');
      await drain(tester);
    });

    testWidgets('an empty list says no other device is asking', (tester) async {
      await pumpScreen(tester, _payload());
      await until(
        tester,
        () => shown(find.text(CurrentStrings.current.deviceApprovalNoRequests)),
        what: 'the empty text',
      );
      expect(shown(find.text(CurrentStrings.current.deviceApprovalRefresh)), isTrue);
    });
  });
}
