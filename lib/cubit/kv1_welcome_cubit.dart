import 'package:bloc/bloc.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/web/kv1_data.dart';
import 'package:keevault/web/kv1_welcome.dart';
import 'package:meta/meta.dart';

part 'kv1_welcome_state.dart';

/// Tells a returning Kee Vault 1 user once that the app has been updated (web only, after the cut-over to Kee Vault 2 on
/// the same origin): on the sign-in screen, and again after their first unlock. Which of those are still to be shown is
/// kept in Kee Vault 2's own storage ([Kv1WelcomeRecordStore]). Kee Vault 1's data is only looked at, never changed.
///
/// A returning KV1 user is whoever [Kv1Data.hasLocalTraces] finds, the same test that web/landing_mode.js applies.
class Kv1WelcomeCubit extends Cubit<Kv1WelcomeState> {
  Kv1WelcomeCubit({required Kv1Data data, required Kv1WelcomeRecordStore store, bool? enabled})
    : _store = store,
      super(const Kv1WelcomeState(signInPending: false, unlockPending: false)) {
    if (enabled ?? PlatformCapabilities.current.supportsKv1DataRecovery) {
      if (data.hasLocalTraces()) {
        _detected = true;
        _record = Kv1WelcomeRecord.fromJson(store.read());
        _emitFromRecord();
      }
    }
  }

  final Kv1WelcomeRecordStore _store;
  bool _detected = false;
  Kv1WelcomeRecord _record = const Kv1WelcomeRecord();

  void _emitFromRecord() {
    emit(
      Kv1WelcomeState(
        signInPending: _detected && !_record.signInShown,
        unlockPending: _detected && !_record.unlockShown,
      ),
    );
  }

  void _update(Kv1WelcomeRecord record) {
    if (!_detected) return;
    _record = record;
    _store.write(record.toJson());
    _emitFromRecord();
  }

  /// The notice on the sign-in screen was dismissed, or the user signed in without needing it.
  void signInShown() {
    if (state.signInPending) _update(_record.copyWith(signInShown: true));
  }

  /// The message after the first unlock was dismissed. Nothing more is shown after this.
  void unlockShown() {
    if (state.unlockPending) _update(_record.copyWith(signInShown: true, unlockShown: true));
  }
}
