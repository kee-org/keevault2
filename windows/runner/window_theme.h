#ifndef RUNNER_WINDOW_THEME_H_
#define RUNNER_WINDOW_THEME_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>

#include "win32_window.h"

// The com.keevault.keevault/window_theme method channel (spec 10.4). The Dart code calls "setMode" with "system",
// "light" or "dark" whenever the app's theme setting changes, and the title bar follows it.
class WindowThemeChannel {
 public:
  WindowThemeChannel(flutter::BinaryMessenger* messenger, Win32Window* window);
  ~WindowThemeChannel();

 private:
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_WINDOW_THEME_H_
