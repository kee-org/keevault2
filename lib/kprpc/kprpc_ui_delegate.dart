/// What the Kee connection needs from the user interface (plan section 6, K2 and K4). The controller and the service
/// call these; the UI implements them. The UI is built in a later task, so the app uses [KprpcNoopUiDelegate] for now.
library;

import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/service/vault_port.dart';
import 'package:keevault/kprpc/session/secure_session.dart';

abstract interface class KprpcUiDelegate {
  /// Brings the window or tab forward and shows the "Kee wants to fill, unlock Kee Vault" banner. Called when the
  /// extension asks for an entry while the vault is locked. On the web the controller also sends the extension a focus
  /// request, so this does not have to.
  void requestUnlock();

  /// Brings the window or tab forward.
  void focusApp();

  /// Opens [entry] in the editor (or selects it, in the wide layout). The entry belongs to the open vault.
  void openEntry(KdbxEntry entry);

  /// Opens [group] in the group editor or filter. The group belongs to the open vault.
  void openGroup(KdbxGroup group);

  /// Shows a problem with the entry with [entryUuid] (32 upper-case hex characters). The service reports each problem
  /// once per entry per session, so the UI does not have to.
  void notifyEntryProblem(String entryUuid, KprpcEntryProblem problem);

  /// Opens the password generator (the extension's `showgenerator` request).
  void showGenerator();

  /// Shows the desktop pairing dialog with the code for [request]. The returned future completes when the dialog is
  /// closed. The dialog must also close when [KprpcPairingRequest.done] completes, for any reason.
  Future<void> showPairing(KprpcPairingRequest request);

  /// The loopback port is used by another program, for example KeePass with KeePassRPC. [port] is the port that was
  /// asked for.
  void reportPortConflict(int port);

  /// The desktop server could not start for a reason other than a port conflict. Nothing about the cause is user data.
  void reportServerFailure();
}

/// A [KprpcUiDelegate] that does nothing. Pairing requests are cancelled at once, because no dialog can show the code,
/// so the extension gets a prompt refusal instead of waiting for the ten-minute pairing timeout.
final class KprpcNoopUiDelegate implements KprpcUiDelegate {
  const KprpcNoopUiDelegate();

  @override
  void requestUnlock() {}

  @override
  void focusApp() {}

  @override
  void openEntry(KdbxEntry entry) {}

  @override
  void openGroup(KdbxGroup group) {}

  @override
  void notifyEntryProblem(String entryUuid, KprpcEntryProblem problem) {}

  @override
  void showGenerator() {}

  @override
  Future<void> showPairing(KprpcPairingRequest request) {
    request.cancel();
    return request.done;
  }

  @override
  void reportPortConflict(int port) {}

  @override
  void reportServerFailure() {}
}
