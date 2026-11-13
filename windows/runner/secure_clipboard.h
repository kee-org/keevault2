#ifndef RUNNER_SECURE_CLIPBOARD_H_
#define RUNNER_SECURE_CLIPBOARD_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>

#include <windows.h>

// The com.keevault.keevault/secure_clipboard method channel. Its
// "copySensitive" method places text on the clipboard flagged so that Windows
// does not keep it in clipboard history, sync it to other devices, or let
// clipboard monitors process it. The Dart side clears the clipboard later.
class SecureClipboardChannel {
 public:
  SecureClipboardChannel(flutter::BinaryMessenger* messenger, HWND owner);
  ~SecureClipboardChannel();

 private:
  bool CopySensitive(const std::string& utf8_text);

  HWND owner_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_SECURE_CLIPBOARD_H_
