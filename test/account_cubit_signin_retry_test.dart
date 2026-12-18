// A wrong account password can be followed by the right one without reloading the app. The server accepts each authId
// from loginStart once only (kee-backend AuthenticationService.loginFinish revokes it when the proof is wrong), and the
// key must come from the password just entered, not from an earlier attempt.
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_backend/account_verification_status.dart';
import 'package:keevault/vault_backend/exceptions.dart';
import 'package:keevault/vault_backend/features.dart';
import 'package:keevault/vault_backend/login_parameters.dart';
import 'package:keevault/vault_backend/remote_service.dart';
import 'package:keevault/vault_backend/subscription_service.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/vault_backend/user_service.dart';
import 'package:keevault/vault_backend/utils.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:srp/client.dart';
import 'package:srp/types.dart';

const _email = 'someone@example.com';

/// The server's rules for loginStart and loginFinish, with the SRP proof reduced to comparing the pass key
class _Server implements UserService {
  _Server(this.rightPassKey);
  final String rightPassKey;
  int _nextAuthId = 0;
  final _spent = <String>{};
  final starts = <String>[];
  final finishes = <String>[];

  @override
  Future<User> loginStart(User user) async {
    final authId = 'auth${_nextAuthId++}';
    starts.add(authId);
    user.salt = 'c2FsdA==';
    user.loginParameters = LoginParameters(
      clientEphemeral: Ephemeral(public: 'p', secret: 's'),
      B: 'Qg==',
      authId: authId,
      nonce: '',
    );
    return user;
  }

  @override
  Future<void> loginFinish(User user, {List<int>? hashedMasterKey, required bool notifyListeners}) async {
    final parameters = user.loginParameters!;
    parameters.used = true;
    final accepted = _spent.add(parameters.authId) && user.passKey == rightPassKey;
    finishes.add('${parameters.authId} ${accepted ? 'accepted' : 'refused'}');
    if (!accepted) throw KeeLoginRequiredException();
    user
      ..id = 'user-id'
      ..verificationStatus = AccountVerificationStatus.success
      ..features = Features(
        enabled: const [],
        validUntil: DateTime.now().add(const Duration(days: 30)).millisecondsSinceEpoch,
        source: 'test',
      );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoSubscriptions implements SubscriptionService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repository extends UserRepository {
  _Repository(UserService users) : super(users, _NoSubscriptions(), QuickUnlocker());

  @override
  Future<QUStatus> setQuickUnlockUser(User user, {bool force = false}) async => QUStatus.unknown;
}

/// Refuses every request as the server refuses a wrong proof
class _RefusingIdentityService implements RemoteService {
  int posts = 0;

  @override
  Future<Response<T>> postRequest<T>(String path, Object obj, [String? token, TokenRefreshFunction? tokenRefresh]) {
    posts++;
    throw KeeLoginRequiredException();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Server server;
  late AccountCubit cubit;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    server = _Server(await derivePassKey(_email, ProtectedValue.fromString('right').hash));
    cubit = AccountCubit(_Repository(server));
    await cubit.startSignin(_email);
  });

  tearDown(() => cubit.close());

  group('on the account password screen (finishSignin)', () {
    test('the right password signs in after a wrong one', () async {
      await cubit.finishSignin('wrong');
      expect(cubit.state, isA<AccountIdentified>());
      expect((cubit.state as AccountIdentified).causedByInteraction, isTrue);

      await cubit.finishSignin('right');
      expect(cubit.state, isA<AccountAuthenticated>());
      expect(server.starts, ['auth0', 'auth1'], reason: 'a new authId for the second attempt');
      expect(server.finishes, ['auth0 refused', 'auth1 accepted']);
    });

    test('the right password first time needs no new loginStart', () async {
      await cubit.finishSignin('right');
      expect(cubit.state, isA<AccountAuthenticated>());
      expect(server.starts, ['auth0']);
      expect(server.finishes, ['auth0 accepted']);
    });

    test('several wrong passwords, then the right one', () async {
      await cubit.finishSignin('wrong');
      await cubit.finishSignin('also wrong');
      await cubit.finishSignin('right');
      expect(cubit.state, isA<AccountAuthenticated>());
      expect(server.finishes, ['auth0 refused', 'auth1 refused', 'auth2 accepted']);
    });
  });

  test('on the vault download screen (fullSignin) the right password signs in after a wrong one', () async {
    // fullSignin starts its own sign in, whatever the state it starts from
    await cubit.fullSignin('wrong');
    expect(cubit.state, isA<AccountIdentified>());
    await cubit.fullSignin('right');
    expect(cubit.state, isA<AccountAuthenticated>());
    expect(server.finishes.last, endsWith('accepted'));
  });

  test('UserService.loginFinish marks the login parameters used once it has sent them', () async {
    final identity = _RefusingIdentityService();
    final users = UserService(null, null, identityService: identity);
    final user = User()
      ..email = _email
      ..emailHashed = 'aGFzaA=='
      ..salt = 'c2FsdA=='
      ..loginParameters = LoginParameters(
        clientEphemeral: generateEphemeral(),
        B: hex2base64(generateEphemeral().public),
        authId: 'auth0',
        nonce: '',
      );
    await user.attachKey(ProtectedValue.fromString('wrong').hash);
    expect(user.loginParameters!.used, isFalse);
    await expectLater(users.loginFinish(user, notifyListeners: false), throwsA(isA<KeeLoginRequiredException>()));
    expect(identity.posts, 1);
    expect(user.loginParameters!.used, isTrue);
  });
}
