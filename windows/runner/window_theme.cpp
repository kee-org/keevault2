#include "window_theme.h"

#include <flutter/standard_method_codec.h>

#include <string>

namespace {
constexpr char kChannelName[] = "com.keevault.keevault/window_theme";
}  // namespace

WindowThemeChannel::WindowThemeChannel(flutter::BinaryMessenger* messenger,
                                       Win32Window* window) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, kChannelName, &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [window](const flutter::MethodCall<flutter::EncodableValue>& call,
               std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                   result) {
        if (call.method_name() != "setMode") {
          result->NotImplemented();
          return;
        }
        const auto* mode = std::get_if<std::string>(call.arguments());
        if (mode == nullptr) {
          result->Error("INVALID_ARGUMENT", "Expected system, light or dark");
          return;
        }
        if (*mode == "dark") {
          window->SetThemeMode(Win32Window::ThemeMode::kDark);
        } else if (*mode == "light") {
          window->SetThemeMode(Win32Window::ThemeMode::kLight);
        } else if (*mode == "system") {
          window->SetThemeMode(Win32Window::ThemeMode::kSystem);
        } else {
          result->Error("INVALID_ARGUMENT", "Expected system, light or dark");
          return;
        }
        result->Success();
      });
}

WindowThemeChannel::~WindowThemeChannel() {
  // The handler holds a pointer to the window, which is about to go away
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
  }
}
