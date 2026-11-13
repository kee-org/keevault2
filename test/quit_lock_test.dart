import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/desktop/quit_lock.dart';

void main() {
  const fast = Duration(milliseconds: 1);

  test('succeeds only when the auto-lock path reports success', () async {
    expect(await lockForQuit(autoLock: () async => true, state: () => QuitVaultState.idle), isTrue);
  });

  test('without a user interface it does not claim that anything was kept, and does not try to lock', () async {
    var calls = 0;
    final result = await lockForQuit(
      autoLock: () async {
        calls++;
        return true;
      },
      state: () => QuitVaultState.noUi,
    );
    expect(result, isFalse);
    expect(calls, 0);
  });

  test('the interface disappearing while locking is a failure, not a success', () async {
    var state = QuitVaultState.idle;
    final result = await lockForQuit(
      autoLock: () async {
        state = QuitVaultState.noUi;
        return false;
      },
      state: () => state,
    );
    expect(result, isFalse);
  });

  test('a failed save that is not busy is reported at once', () async {
    var calls = 0;
    final result = await lockForQuit(
      autoLock: () async {
        calls++;
        return false;
      },
      state: () => QuitVaultState.idle,
    );
    expect(result, isFalse);
    expect(calls, 1);
  });

  test('a save under way is waited for and then succeeds', () async {
    var calls = 0;
    final result = await lockForQuit(
      autoLock: () async => ++calls == 3,
      state: () => QuitVaultState.busy,
      retryDelay: fast,
    );
    expect(result, isTrue);
    expect(calls, 3);
  });

  test('a save that never finishes gives up after the allowed attempts', () async {
    var calls = 0;
    final result = await lockForQuit(
      autoLock: () async {
        calls++;
        return false;
      },
      state: () => QuitVaultState.busy,
      attempts: 4,
      retryDelay: fast,
    );
    expect(result, isFalse);
    expect(calls, 4);
  });
}
