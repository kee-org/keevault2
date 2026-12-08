// UNVERIFIED: written on Linux, not yet built on Windows

#ifndef RUNNER_OS_BIOMETRIC_H_
#define RUNNER_OS_BIOMETRIC_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>

#include <windows.h>

// The com.keevault.keevault/os_biometric method channel: quick unlock on Windows through Windows Hello
// (Windows.Security.Credentials.KeyCredentialManager). Dart side: lib/credentials/quick_unlock/windows_hello_releaser.dart.
//
// Methods (arguments are a map): isSupported, createCredential {name}, signChallenge {name, challenge},
// deleteCredential {name}. Errors: cancelled, not-enrolled, unavailable, busy, error, bad-args.
//
// Every WinRT call runs on its own worker thread (multi-threaded apartment), so the platform thread never blocks on
// a Hello prompt. Results come back to the platform thread through a window message (kWakeMessage), as in
// ssh_agent_pipes.cpp. While a Hello prompt is up, a helper thread brings the prompt's window to the front, because
// a process that is not in the foreground otherwise opens it behind other windows (the approach Bitwarden uses).
//
// Only one operation runs at a time: a second call while one is running gets 'busy'.
struct OsBiometricState;

class OsBiometricChannel {
 public:
  OsBiometricChannel(flutter::BinaryMessenger* messenger, HWND window);
  ~OsBiometricChannel();

  // Call from the window procedure for every message. Delivers finished
  // operations when the message is the one this class posts. The message is
  // always still handled by the caller.
  void OnWindowMessage(UINT message);

 private:
  void HandleCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                      result);

  std::shared_ptr<OsBiometricState> shared_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_OS_BIOMETRIC_H_
