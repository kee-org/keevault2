import '../cubit/account_cubit.dart';
import 'returning_visitor_flag_stub.dart' if (dart.library.js_interop) 'returning_visitor_flag_web.dart' as impl;

/// The localStorage key that web/landing_mode.js reads before the page is first painted. While it is '1' the page skips
/// the first-visit content (web/index.html) and starts the app straight away.
const returningVisitorKey = 'kv.used';

/// Whether the next visit should start the app straight away: yes once there is an account email or a free vault on this
/// device to come back to, no again when they are forgotten. Other states (signing in, choosing) leave it as it is.
bool? returningVisitorFor(AccountState state) {
  if (state is AccountChosen || state is AccountLocalOnly) return true;
  if (state is AccountUnknown) return false;
  return null;
}

/// Records [state] for the next visit (web only; does nothing elsewhere)
void recordReturningVisitor(AccountState state) {
  final returning = returningVisitorFor(state);
  if (returning != null) impl.setReturningVisitor(returning);
}
