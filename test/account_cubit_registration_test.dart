import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_backend/exceptions.dart';
import 'package:keevault/vault_backend/features.dart';
import 'package:keevault/vault_backend/tokens.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/vault_backend/user_service.dart';

class _FakeUserService implements UserService {
  Object? failWith;
  int refreshes = 0;
  void Function(User)? onRefresh;

  @override
  Future<Tokens> refresh(User user, bool notifyListeners) async {
    refreshes++;
    if (failWith != null) throw failWith!;
    onRefresh?.call(user);
    return user.tokens ?? Tokens();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRepository implements UserRepository {
  _FakeRepository(this.userService);
  @override
  final UserService userService;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestAccountCubit extends AccountCubit {
  _TestAccountCubit(super.repo);
  void setState(AccountState state) => emit(state);
}

void main() {
  late _FakeUserService userService;
  late _TestAccountCubit cubit;
  User user({int? validUntil, String? subscriptionId}) => User()
    ..email = 'a@example.com'
    ..subscriptionId = subscriptionId
    ..tokens = Tokens()
    ..features = Features(
      enabled: ['storage-kee'],
      validUntil: validUntil ?? DateTime.now().add(const Duration(days: 3)).millisecondsSinceEpoch,
      source: 'new',
    );

  setUp(() {
    userService = _FakeUserService();
    cubit = _TestAccountCubit(_FakeRepository(userService));
  });

  group('trialRegistrationSuccess', () {
    test('creates the initial vault then shows the welcome step', () async {
      final u = user();
      var created = false;
      await cubit.trialRegistrationSuccess(u, () async => created = true);
      expect(created, isTrue);
      expect(cubit.state, isA<AccountSubscribed>());
    });

    test('a failure to create the vault does not block registration', () async {
      await cubit.trialRegistrationSuccess(user(), () async => throw Exception('network'));
      expect(cubit.state, isA<AccountSubscribed>());
    });
  });

  group('refreshSubscriptionStatus', () {
    test('does nothing unless signed in', () async {
      cubit.setState(AccountUnknown());
      await cubit.refreshSubscriptionStatus();
      expect(userService.refreshes, 0);
    });

    test('does not interfere with a registration in progress', () async {
      cubit.setState(AccountSubscribed(user()));
      await cubit.refreshSubscriptionStatus();
      expect(userService.refreshes, 0);
    });

    test('an expired user whose subscription was renewed moves to authenticated', () async {
      final u = user(validUntil: DateTime.now().subtract(const Duration(days: 30)).millisecondsSinceEpoch);
      cubit.setState(AccountExpired(u, false));
      userService.onRefresh = (user) => user.features = Features(
        enabled: ['storage-kee'],
        validUntil: DateTime.now().add(const Duration(days: 300)).millisecondsSinceEpoch,
        source: 'cb',
      );
      await cubit.refreshSubscriptionStatus();
      expect(cubit.state, isA<AccountAuthenticated>());
      expect(cubit.state, isNot(isA<AccountExpired>()));
    });

    test('an unchanged, healthy subscription does not emit another state', () async {
      final u = user();
      cubit.setState(AccountAuthenticated(u));
      final states = <AccountState>[];
      final sub = cubit.stream.listen(states.add);
      await cubit.refreshSubscriptionStatus();
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(userService.refreshes, 1);
      expect(states, isEmpty);
    });

    test('being offline is silent', () async {
      cubit.setState(AccountExpired(user(), false));
      userService.failWith = KeeServerUnreachableException();
      await cubit.refreshSubscriptionStatus();
      expect(cubit.state, isA<AccountExpired>());
    });
  });
}
