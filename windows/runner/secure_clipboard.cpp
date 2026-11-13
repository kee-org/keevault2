#include "secure_clipboard.h"

#include <flutter/standard_method_codec.h>

#include <cstring>
#include <string>

namespace {

constexpr char kChannelName[] = "com.keevault.keevault/secure_clipboard";

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) {
    return std::wstring();
  }
  int length = MultiByteToWideChar(CP_UTF8, 0, utf8.data(),
                                   static_cast<int>(utf8.size()), nullptr, 0);
  if (length <= 0) {
    return std::wstring();
  }
  std::wstring wide(static_cast<size_t>(length), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                      &wide[0], length);
  return wide;
}

// Allocates global memory holding a copy of |data| for SetClipboardData.
HGLOBAL AllocateGlobal(const void* data, size_t size) {
  HGLOBAL handle = GlobalAlloc(GMEM_MOVEABLE, size);
  if (handle == nullptr) {
    return nullptr;
  }
  void* target = GlobalLock(handle);
  if (target == nullptr) {
    GlobalFree(handle);
    return nullptr;
  }
  memcpy(target, data, size);
  GlobalUnlock(handle);
  return handle;
}

// On success the system owns the memory. On failure it stays ours.
bool SetClipboardBytes(UINT format, const void* data, size_t size) {
  HGLOBAL handle = AllocateGlobal(data, size);
  if (handle == nullptr) {
    return false;
  }
  if (SetClipboardData(format, handle) == nullptr) {
    GlobalFree(handle);
    return false;
  }
  return true;
}

bool OpenClipboardWithRetry(HWND owner) {
  // Clipboard managers and remote desktop tools can hold the clipboard open
  // for a few milliseconds after a change.
  for (int attempt = 0; attempt < 10; ++attempt) {
    if (OpenClipboard(owner)) {
      return true;
    }
    Sleep(10);
  }
  return false;
}

}  // namespace

SecureClipboardChannel::SecureClipboardChannel(
    flutter::BinaryMessenger* messenger, HWND owner)
    : owner_(owner) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, kChannelName, &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() != "copySensitive") {
          result->NotImplemented();
          return;
        }
        const auto* arguments =
            std::get_if<flutter::EncodableMap>(call.arguments());
        const std::string* text = nullptr;
        if (arguments != nullptr) {
          auto found = arguments->find(flutter::EncodableValue("text"));
          if (found != arguments->end()) {
            text = std::get_if<std::string>(&found->second);
          }
        }
        if (text == nullptr) {
          result->Error("INVALID_ARGUMENT", "Text cannot be null");
          return;
        }
        if (!CopySensitive(*text)) {
          result->Error("CLIPBOARD_FAILED", "Could not write to the clipboard");
          return;
        }
        // false: Windows did not tell the user about the copy so the app should
        result->Success(flutter::EncodableValue(false));
      });
}

SecureClipboardChannel::~SecureClipboardChannel() {
  // The handler captures |this|; make sure the engine can no longer call it
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
  }
}

bool SecureClipboardChannel::CopySensitive(const std::string& utf8_text) {
  const std::wstring wide = Utf8ToWide(utf8_text);
  if (!OpenClipboardWithRetry(owner_)) {
    return false;
  }
  bool ok = false;
  if (EmptyClipboard()) {
    ok = SetClipboardBytes(CF_UNICODETEXT, wide.c_str(),
                           (wide.size() + 1) * sizeof(wchar_t));
    if (ok) {
      // Documented formats that ask Windows not to process, record or sync the
      // content. Failure to set them must not stop the copy.
      const DWORD kExclude = 1;
      const DWORD kNotAllowed = 0;
      SetClipboardBytes(
          RegisterClipboardFormatW(
              L"ExcludeClipboardContentFromMonitorProcessing"),
          &kExclude, sizeof(kExclude));
      SetClipboardBytes(RegisterClipboardFormatW(L"CanIncludeInClipboardHistory"),
                        &kNotAllowed, sizeof(kNotAllowed));
      SetClipboardBytes(RegisterClipboardFormatW(L"CanUploadToCloudClipboard"),
                        &kNotAllowed, sizeof(kNotAllowed));
    }
  }
  CloseClipboard();
  return ok;
}
