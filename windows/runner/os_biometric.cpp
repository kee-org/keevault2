// UNVERIFIED: written on Linux, not yet built on Windows

#include "os_biometric.h"

#include <flutter/standard_method_codec.h>

#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Security.Credentials.h>
#include <winrt/Windows.Security.Cryptography.h>
#include <winrt/Windows.Storage.Streams.h>

#include <atomic>
#include <cstdint>
#include <cstdio>
#include <deque>
#include <map>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

using winrt::Windows::Security::Credentials::KeyCredential;
using winrt::Windows::Security::Credentials::KeyCredentialCreationOption;
using winrt::Windows::Security::Credentials::KeyCredentialManager;
using winrt::Windows::Security::Credentials::KeyCredentialOperationResult;
using winrt::Windows::Security::Credentials::KeyCredentialRetrievalResult;
using winrt::Windows::Security::Credentials::KeyCredentialStatus;
using winrt::Windows::Security::Cryptography::CryptographicBuffer;
using winrt::Windows::Storage::Streams::IBuffer;

namespace {

constexpr char kChannelName[] = "com.keevault.keevault/os_biometric";
// The top-level window that Windows Hello shows for its prompts.
constexpr wchar_t kPromptWindowClass[] = L"Credential Dialog Xaml Host";
constexpr DWORD kFocusIntervalMs = 500;
// Our own message, posted to the runner window when an operation finishes.
constexpr UINT kWakeMessage = WM_APP + 0x5E6;

// The result of one operation. Built on a worker thread, delivered on the platform thread.
struct Outcome {
  bool ok = false;
  flutter::EncodableValue value;
  std::string code;     // error code when !ok
  std::string message;  // never contains key material, signatures or challenges
};

struct Completion {
  int64_t id = 0;
  Outcome outcome;
};

Outcome Ok(flutter::EncodableValue value) {
  Outcome outcome;
  outcome.ok = true;
  outcome.value = std::move(value);
  return outcome;
}

Outcome Failure(const std::string& code, const std::string& message) {
  Outcome outcome;
  outcome.code = code;
  outcome.message = message;
  return outcome;
}

// Maps a KeyCredentialStatus to the channel's error codes. Success is not handled here.
Outcome FromStatus(KeyCredentialStatus status) {
  switch (status) {
    case KeyCredentialStatus::UserCanceled:
    case KeyCredentialStatus::UserPrefersPassword:
      return Failure("cancelled", "The Windows Hello prompt was cancelled.");
    case KeyCredentialStatus::NotFound:
      return Failure("not-enrolled", "The Windows Hello credential was not found.");
    case KeyCredentialStatus::UnknownError:
      return Failure("unavailable", "Windows Hello is not available.");
    default:
      return Failure("error", "Windows Hello status " +
                                  std::to_string(static_cast<int>(status)));
  }
}

std::string HResultText(winrt::hresult code) {
  char text[16];
  std::snprintf(text, sizeof(text), "0x%08X", static_cast<unsigned int>(code));
  return std::string("hresult ") + text;
}

// Brings the Hello prompt to the front while it is up, until [stop] is signalled. A process that is not in the
// foreground opens the prompt behind other windows, so it only flashes in the taskbar. AttachThreadInput to the
// foreground window's thread lets SetForegroundWindow succeed (the approach Bitwarden uses).
void KeepPromptInFront(HANDLE stop) {
  while (WaitForSingleObject(stop, kFocusIntervalMs) == WAIT_TIMEOUT) {
    HWND prompt = FindWindowW(kPromptWindowClass, nullptr);
    if (prompt == nullptr || GetForegroundWindow() == prompt) {
      continue;
    }
    HWND foreground = GetForegroundWindow();
    DWORD foreground_thread = foreground != nullptr
                                  ? GetWindowThreadProcessId(foreground, nullptr)
                                  : 0;
    DWORD this_thread = GetCurrentThreadId();
    bool attached = false;
    if (foreground_thread != 0 && foreground_thread != this_thread) {
      attached = AttachThreadInput(this_thread, foreground_thread, TRUE) != FALSE;
    }
    SetForegroundWindow(prompt);
    BringWindowToTop(prompt);
    if (attached) {
      AttachThreadInput(this_thread, foreground_thread, FALSE);
    }
  }
}

// Keeps the prompt in front for the lifetime of the guard. The destructor stops and joins the helper thread, so it
// stops as soon as the operation it covers has completed (a helper left running made a second prompt hang).
class PromptFocusGuard {
 public:
  PromptFocusGuard() {
    stop_ = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    if (stop_ != nullptr) {
      HANDLE stop = stop_;
      thread_ = std::thread([stop]() { KeepPromptInFront(stop); });
    }
  }

  ~PromptFocusGuard() {
    if (thread_.joinable()) {
      SetEvent(stop_);
      thread_.join();
    }
    if (stop_ != nullptr) {
      CloseHandle(stop_);
    }
  }

  PromptFocusGuard(const PromptFocusGuard&) = delete;
  PromptFocusGuard& operator=(const PromptFocusGuard&) = delete;

 private:
  HANDLE stop_ = nullptr;
  std::thread thread_;
};

// Runs on a worker thread in a multi-threaded apartment. Blocks in .get(), which is why it never runs on the
// platform thread.
Outcome RunOperation(const std::string& method, const std::string& name,
                     const std::vector<uint8_t>& challenge) {
  try {
    const winrt::hstring key_name = winrt::to_hstring(name);

    if (method == "isSupported") {
      const bool supported = KeyCredentialManager::IsSupportedAsync().get();
      // False (not an error) when Hello is not set up: the Dart side reports it as "no authenticator".
      return Ok(flutter::EncodableValue(supported));
    }

    if (method == "createCredential") {
      PromptFocusGuard focus;
      const KeyCredentialRetrievalResult created =
          KeyCredentialManager::RequestCreateAsync(
              key_name, KeyCredentialCreationOption::ReplaceExisting)
              .get();
      if (created.Status() != KeyCredentialStatus::Success) {
        return FromStatus(created.Status());
      }
      return Ok(flutter::EncodableValue(true));
    }

    if (method == "signChallenge") {
      // OpenAsync does not prompt. The prompt comes from RequestSignAsync.
      const KeyCredentialRetrievalResult opened =
          KeyCredentialManager::OpenAsync(key_name).get();
      if (opened.Status() != KeyCredentialStatus::Success) {
        return FromStatus(opened.Status());
      }
      const KeyCredential credential = opened.Credential();
      const IBuffer data = CryptographicBuffer::CreateFromByteArray(challenge);
      KeyCredentialOperationResult signed_result = nullptr;
      {
        PromptFocusGuard focus;
        signed_result = credential.RequestSignAsync(data).get();
      }
      if (signed_result.Status() != KeyCredentialStatus::Success) {
        return FromStatus(signed_result.Status());
      }
      winrt::com_array<uint8_t> bytes;
      CryptographicBuffer::CopyToByteArray(signed_result.Result(), bytes);
      return Ok(flutter::EncodableValue(std::vector<uint8_t>(bytes.begin(), bytes.end())));
    }

    if (method == "deleteCredential") {
      // NotFound is fine: the goal is that no credential is left.
      auto deleted = KeyCredentialManager::DeleteAsync(key_name);
      deleted.get();
      return Ok(flutter::EncodableValue(true));
    }

    return Failure("error", "unknown method");
  } catch (const winrt::hresult_error& error) {
    return Failure("error", HResultText(error.code()));
  } catch (...) {
    return Failure("error", "exception");
  }
}

bool GetString(const flutter::EncodableMap& map, const char* key, std::string* out) {
  auto found = map.find(flutter::EncodableValue(key));
  if (found == map.end()) {
    return false;
  }
  if (const auto* value = std::get_if<std::string>(&found->second)) {
    *out = *value;
    return true;
  }
  return false;
}

bool GetBytes(const flutter::EncodableMap& map, const char* key, std::vector<uint8_t>* out) {
  auto found = map.find(flutter::EncodableValue(key));
  if (found == map.end()) {
    return false;
  }
  if (const auto* value = std::get_if<std::vector<uint8_t>>(&found->second)) {
    *out = *value;
    return true;
  }
  return false;
}

}  // namespace

// Shared with the worker threads. A worker holds a shared_ptr, so the state outlives the channel, and it checks
// `alive` before it queues a result.
struct OsBiometricState {
  HWND window = nullptr;
  // Set while an operation runs. Only one at a time.
  std::atomic<bool> busy{false};

  // Guarded by mu.
  std::mutex mu;
  bool alive = true;
  int64_t next_id = 1;
  // Results still owed to Dart, by request id. Only the platform thread touches them.
  std::map<int64_t, std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>> replies;
  std::deque<Completion> completions;
};

OsBiometricChannel::OsBiometricChannel(flutter::BinaryMessenger* messenger, HWND window)
    : shared_(std::make_shared<OsBiometricState>()) {
  shared_->window = window;
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, kChannelName, &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) { HandleCall(call, std::move(result)); });
}

OsBiometricChannel::~OsBiometricChannel() {
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
  }
  std::lock_guard<std::mutex> lock(shared_->mu);
  shared_->alive = false;
  shared_->replies.clear();
  shared_->completions.clear();
}

void OsBiometricChannel::OnWindowMessage(UINT message) {
  if (message != kWakeMessage || !channel_) {
    return;
  }
  for (;;) {
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result;
    Outcome outcome;
    {
      std::lock_guard<std::mutex> lock(shared_->mu);
      if (shared_->completions.empty()) {
        return;
      }
      Completion completion = std::move(shared_->completions.front());
      shared_->completions.pop_front();
      auto found = shared_->replies.find(completion.id);
      if (found == shared_->replies.end()) {
        continue;
      }
      result = std::move(found->second);
      shared_->replies.erase(found);
      outcome = std::move(completion.outcome);
    }
    if (outcome.ok) {
      result->Success(outcome.value);
    } else {
      result->Error(outcome.code, outcome.message);
    }
  }
}

void OsBiometricChannel::HandleCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
  const std::string& method = call.method_name();

  const bool is_known = method == "isSupported" || method == "createCredential" ||
                        method == "signChallenge" || method == "deleteCredential";
  if (!is_known) {
    result->NotImplemented();
    return;
  }

  std::string name;
  std::vector<uint8_t> challenge;
  if (method != "isSupported") {
    if (args == nullptr || !GetString(*args, "name", &name) || name.empty()) {
      result->Error("bad-args", "name is required");
      return;
    }
  }
  if (method == "signChallenge" && (!GetBytes(*args, "challenge", &challenge) || challenge.empty())) {
    result->Error("bad-args", "challenge is required");
    return;
  }

  if (shared_->busy.exchange(true)) {
    result->Error("busy", "Another Windows Hello operation is running.");
    return;
  }

  int64_t id = 0;
  {
    std::lock_guard<std::mutex> lock(shared_->mu);
    id = shared_->next_id++;
    shared_->replies[id] = std::move(result);
  }

  std::shared_ptr<OsBiometricState> state = shared_;
  std::thread([state, id, method, name, challenge]() {
    Outcome outcome;
    try {
      winrt::init_apartment(winrt::apartment_type::multi_threaded);
      outcome = RunOperation(method, name, challenge);
      winrt::uninit_apartment();
    } catch (...) {
      outcome = Failure("error", "apartment");
    }
    state->busy = false;

    std::lock_guard<std::mutex> lock(state->mu);
    if (!state->alive) {
      return;
    }
    state->completions.push_back(Completion{id, std::move(outcome)});
    PostMessageW(state->window, kWakeMessage, 0, 0);
  }).detach();
}
