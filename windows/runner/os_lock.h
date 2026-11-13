#ifndef RUNNER_OS_LOCK_H_
#define RUNNER_OS_LOCK_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>
#include <flutter/event_sink.h>

#include <memory>

#include <windows.h>

// The com.keevault.keevault/os_lock event channel. Sends an event whenever the
// user's session is locked (Win+L, lock screen, switching user) so that the app
// can lock the vault too.
class OsLockChannel {
 public:
  OsLockChannel(flutter::BinaryMessenger* messenger, HWND window);
  ~OsLockChannel();

  // Call from the window procedure for every message. Returns nothing: the
  // message is always still handled by the caller.
  void OnWindowMessage(UINT message, WPARAM wparam);

 private:
  HWND window_;
  bool registered_ = false;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> sink_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_OS_LOCK_H_
