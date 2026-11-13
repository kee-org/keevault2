#include "os_lock.h"

#include <flutter/standard_method_codec.h>

#include <wtsapi32.h>

namespace {
constexpr char kChannelName[] = "com.keevault.keevault/os_lock";
}  // namespace

OsLockChannel::OsLockChannel(flutter::BinaryMessenger* messenger, HWND window)
    : window_(window) {
  // WM_WTSSESSION_CHANGE is only sent to windows that have asked for it
  registered_ = WTSRegisterSessionNotification(window_, NOTIFY_FOR_THIS_SESSION);

  channel_ = std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
      messenger, kChannelName, &flutter::StandardMethodCodec::GetInstance());
  auto handler = std::make_unique<flutter::StreamHandlerFunctions<
      flutter::EncodableValue>>(
      [this](const flutter::EncodableValue* arguments,
             std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&&
                 events)
          -> std::unique_ptr<flutter::StreamHandlerError<
              flutter::EncodableValue>> {
        sink_ = std::move(events);
        return nullptr;
      },
      [this](const flutter::EncodableValue* arguments)
          -> std::unique_ptr<flutter::StreamHandlerError<
              flutter::EncodableValue>> {
        sink_ = nullptr;
        return nullptr;
      });
  channel_->SetStreamHandler(std::move(handler));
}

OsLockChannel::~OsLockChannel() {
  if (registered_) {
    WTSUnRegisterSessionNotification(window_);
  }
  if (channel_) {
    channel_->SetStreamHandler(nullptr);
  }
}

void OsLockChannel::OnWindowMessage(UINT message, WPARAM wparam) {
  if (message == WM_WTSSESSION_CHANGE && wparam == WTS_SESSION_LOCK && sink_) {
    sink_->Success(flutter::EncodableValue(true));
  }
}
