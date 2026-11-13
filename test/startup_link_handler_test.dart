import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/account/account_management_launcher.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/config/startup_link.dart';
import 'package:keevault/config/startup_link_handler.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_backend/tokens.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeUserRepo implements UserRepository {
  final List<String> signinsStarted = [];
  @override
  Future<User> startSignin(User user) async {
    signinsStarted.add(user.email!);
    return user;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestAccountCubit extends AccountCubit {
  _TestAccountCubit(super.repo);
  void setState(AccountState state) => emit(state);
}

void main() {
  late _FakeUserRepo repo;
  late _TestAccountCubit cubit;
  late List<(String, Object?)> navigations;
  late List<StartupLinkMessage> messages;
  late List<(User, AccountManagementDestination)> portalOpens;
  late StartupLinkHandler handler;
  late PlatformCapabilities original;
  late int localOnlyRequests;

  User signedIn() => User()
    ..email = 'a@example.com'
    ..tokens = (Tokens()..identity = 'identity.token');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    original = PlatformCapabilities.current;
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
    repo = _FakeUserRepo();
    cubit = _TestAccountCubit(repo);
    navigations = [];
    messages = [];
    portalOpens = [];
    localOnlyRequests = 0;
    handler = StartupLinkHandler(
      accountCubit: cubit,
      navigate: (path, {arguments}) async => navigations.add((path, arguments)),
      showMessage: messages.add,
      openAccountManagement: (user, dest) async => portalOpens.add((user, dest)),
      requestLocalOnly: () async => localOnlyRequests++,
      waitLimit: const Duration(milliseconds: 200),
      signInLimit: const Duration(seconds: 1),
    );
  });
  tearDown(() {
    handler.dispose();
    PlatformCapabilities.current = original;
  });

  StartupLink link(String s) => StartupLink.parse(s)!;

  test('resetPassword opens the reset form with the address filled in', () async {
    cubit.setState(AccountUnknown());
    await handler.handle(link('#dest=resetPassword,pfEmail=a@example.com'));
    expect(navigations, [(Routes.accountReset, 'a@example.com')]);
  });

  test('resetPasswordConfirm opens the final step with the token and address', () async {
    await handler.handle(link('#dest=resetPasswordConfirm,resetAuthToken=tok.en.x,resetEmail=a@example.com'));
    expect(navigations.single.$1, Routes.accountResetConfirm);
    final args = navigations.single.$2 as AccountResetConfirmArguments;
    expect(args.email, 'a@example.com');
    expect(args.authToken, 'tok.en.x');
  });

  test('a truncated confirm link restarts the process instead of failing', () async {
    await handler.handle(link('#dest=resetPasswordConfirm,resetEmail=a@example.com'));
    expect(navigations, [(Routes.accountReset, 'a@example.com')]);
  });

  test('register opens registration with the address, once nobody is signed in', () async {
    cubit.setState(AccountUnknown());
    await handler.handle(link('#dest=register,pfEmail=a@example.com'));
    expect(navigations.single, (Routes.createAccount, 'a@example.com'));
  });

  test('register does nothing when someone is already signed in', () async {
    cubit.setState(AccountAuthenticated(signedIn()));
    await handler.handle(link('#dest=register,pfEmail=a@example.com'));
    expect(navigations, isEmpty);
  });

  test('signin starts the sign-in with the address filled in', () async {
    cubit.setState(AccountUnknown());
    await handler.handle(link('#pfEmail=a@example.com,dest=signin'));
    expect(repo.signinsStarted, ['a@example.com']);
  });

  test('signin without an address shows the sign-in form instead of registration', () async {
    cubit.setState(const AccountUnknown());
    await handler.handle(link('#dest=signin'));
    expect(cubit.state, isA<AccountUnknown>().having((s) => s.preferSignIn, 'preferSignIn', true));
    expect(repo.signinsStarted, isEmpty);
  });

  test('signin without an address leaves a known account alone', () async {
    final state = AccountAuthenticated(signedIn());
    cubit.setState(state);
    await handler.handle(link('#dest=signin'));
    expect(cubit.state, same(state));
  });

  test('free starts using Kee Vault without an account, once nobody is signed in', () async {
    cubit.setState(const AccountUnknown());
    await handler.handle(link('#dest=free'));
    expect(localOnlyRequests, 1);
  });

  test('free does nothing for a signed-in user or a free user', () async {
    cubit.setState(AccountAuthenticated(signedIn()));
    await handler.handle(link('#dest=free'));
    cubit.setState(AccountLocalOnly());
    await handler.handle(link('#dest=free'));
    expect(localOnlyRequests, 0);
  });

  test('waits for the stored account to be looked up before deciding', () async {
    // still AccountInitial
    final future = handler.handle(link('#pfEmail=a@example.com,dest=signin'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    cubit.setState(AccountUnknown());
    await future;
    expect(repo.signinsStarted, ['a@example.com']);
  });

  test('gives up quietly if the account is never looked up', () async {
    await handler.handle(link('#pfEmail=a@example.com,dest=signin'));
    expect(repo.signinsStarted, isEmpty);
  });

  test('manageAccount opens the portal straight away for a signed-in user', () async {
    final user = signedIn();
    cubit.setState(AccountAuthenticated(user));
    await handler.handle(link('#pfEmail=a@example.com,dest=manageAccount'));
    expect(portalOpens, [(user, AccountManagementDestination.manageAccount)]);
    expect(messages, isEmpty);
  });

  test('managePayment passes its own destination', () async {
    cubit.setState(AccountAuthenticated(signedIn()));
    await handler.handle(link('#dest=managePayment'));
    expect(portalOpens.single.$2, AccountManagementDestination.managePayment);
  });

  test('manageAccount for a user who is not signed in asks them to, and carries on after sign-in', () async {
    cubit.setState(AccountUnknown());
    await handler.handle(link('#pfEmail=a@example.com,dest=manageAccount'));
    expect(messages, [StartupLinkMessage.pleaseSignIn]);
    expect(repo.signinsStarted, ['a@example.com']);
    expect(portalOpens, isEmpty);
    final user = signedIn();
    cubit.setState(AccountAuthenticated(user));
    await Future<void>.delayed(Duration.zero);
    expect(portalOpens, [(user, AccountManagementDestination.manageAccount)]);
    // and only once
    cubit.setState(AccountAuthenticated(user));
    await Future<void>.delayed(Duration.zero);
    expect(portalOpens, hasLength(1));
  });

  test('an offline sign-in (no tokens) does not open the portal', () async {
    cubit.setState(AccountUnknown());
    await handler.handle(link('#dest=manageAccount'));
    cubit.setState(AccountAuthenticated(User()..email = 'a@example.com'));
    await Future<void>.delayed(Duration.zero);
    expect(portalOpens, isEmpty);
  });

  test('the wait for sign-in ends after the limit', () async {
    cubit.setState(AccountUnknown());
    await handler.handle(link('#dest=manageAccount'));
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    cubit.setState(AccountAuthenticated(signedIn()));
    await Future<void>.delayed(Duration.zero);
    expect(portalOpens, isEmpty);
  });

  test('demo and verification results show a message', () async {
    await handler.handle(link('#dest=demo'));
    await handler.handle(link('#dest=verificationSuccess'));
    await handler.handle(link('#dest=verificationFailure'));
    expect(messages, [
      StartupLinkMessage.demoUnavailable,
      StartupLinkMessage.verificationSuccess,
      StartupLinkMessage.verificationFailure,
    ]);
  });

  test('registration links are ignored where registration is not offered', () async {
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isAndroid: true);
    cubit.setState(AccountUnknown());
    await handler.handle(link('#dest=register,pfEmail=a@example.com'));
    expect(navigations, isEmpty);
  });
}
