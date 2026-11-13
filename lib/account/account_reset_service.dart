import 'package:kdbx/kdbx.dart';

import '../logging/logger.dart';
import '../vault_backend/jwt.dart';
import '../vault_backend/user.dart';
import '../vault_backend/user_service.dart';

enum AccountResetOutcome {
  /// The account has a new password and an empty Vault
  success,

  /// The password was reset but the new Vault could not be stored, usually because the subscription has lapsed
  resetWithoutVault,

  /// The link is no longer valid or the request failed
  failed,
}

/// The two steps of resetting a forgotten password, which the server only allows to be done by someone who can read
/// the account's email. Ported from the Kee Vault 1 web app (`Account.resetStart` and `Account.resetFinish`).
class AccountResetService {
  AccountResetService(this._userService);

  final UserService _userService;

  /// Asks the server to email the reset link. True if the request was accepted.
  Future<bool> start(String email) => _userService.resetStart(email);

  /// Minutes left to use the link, as claimed by the link itself
  int remainingMinutes(String authToken) => ResetToken.allegedRemainingMinutes(authToken);

  /// Sets [password] as the account's new password and then creates the new, empty Vault with [createVault], which is
  /// given the signed-in user. The old Vault is not recoverable.
  Future<AccountResetOutcome> finish({
    required String email,
    required String authToken,
    required String password,
    required Future<void> Function(User user) createVault,
  }) async {
    final hashedMasterKey = ProtectedValue.fromString(password).hash;
    final user = await _userService.resetFinish(email, authToken, hashedMasterKey);
    if (user == null) return AccountResetOutcome.failed;
    if (user.tokens?.storage == null) return AccountResetOutcome.resetWithoutVault;
    try {
      await createVault(user);
    } catch (e) {
      l.w('The account was reset but the new Vault could not be created: $e');
      return AccountResetOutcome.resetWithoutVault;
    }
    return AccountResetOutcome.success;
  }
}
