import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/web/returning_visitor_flag.dart';

void main() {
  test('an account email or a free vault to come back to makes a returning visitor', () {
    expect(returningVisitorFor(AccountChosen(User()..email = 'a@example.com')), isTrue);
    expect(returningVisitorFor(AccountAuthenticated(User()..email = 'a@example.com')), isTrue);
    expect(returningVisitorFor(AccountLocalOnly()), isTrue);
  });

  test('nobody known (first visit, or the account was forgotten) shows the first-visit page next time', () {
    expect(returningVisitorFor(const AccountUnknown()), isFalse);
    expect(returningVisitorFor(const AccountUnknown(preferSignIn: true)), isFalse);
  });

  test('passing states leave the flag as it is', () {
    expect(returningVisitorFor(AccountInitial()), isNull);
    expect(returningVisitorFor(AccountLocalOnlyRequested()), isNull);
  });
}
