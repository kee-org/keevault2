// UNVERIFIED: written on Linux, not yet built on Windows

#include "pageant_window.h"

#include <aclapi.h>
#include <bcrypt.h>
#include <dpapi.h>
#include <secext.h>
#include <array>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <future>
#include <mutex>
#include <string>
#include <system_error>
#include <thread>
#include <vector>

// Rules and names below follow PuTTY 0.83 (sources at https://sources.debian.org/src/putty/0.83-3/):
//   windows/pageant.c           AGENT_COPYDATA_ID, IPCWINTITLE / IPCCLASSNAME, wm_copydata_WndProc,
//                               answer_filemapping_message, the "Local\pageant-mutex" use in WinMain.
//   windows/utils/get_username.c    user name: GetUserNameExA(NameUserPrincipal), '@' truncation, GetUserName fallback.
//   windows/utils/agent_named_pipe_name.c  "\\.\pipe\pageant.%s.%s" (user, obfuscated "Pageant").
//   windows/utils/cryptoapi.c   capi_obfuscate_string: padded length, CryptProtectMemory(CROSS_PROCESS) with its result
//                               ignored, SHA-256 over put_string (uint32 BE length + data), lowercase hex.
//   windows/utils/agent_mutex_name.c  "Local\\pageant-mutex.%s" with the same user name.

namespace {

// AGENT_COPYDATA_ID in windows/pageant.c.
constexpr DWORD kAgentCopyDataId = 0x804e50ba;
// The largest message Pageant accepts (AGENT_MAX_MSGLEN, 256 KiB, the same cap as the pipes).
constexpr uint32_t kMaxMessageBytes = 256 * 1024;
constexpr DWORD kReplyTimeoutMs = 60 * 1000;
constexpr DWORD kMutexWaitMs = 3000;
constexpr auto kStartWait = std::chrono::seconds(10);

const wchar_t kWindowClass[] = L"Pageant";  // IPCCLASSNAME
const wchar_t kWindowTitle[] = L"Pageant";  // IPCWINTITLE
const char kPageantWord[] = "Pageant";

const BYTE kFailureFrame[] = {0x00, 0x00, 0x00, 0x01, 0x05};

uint32_t ReadBe32(const BYTE* p) {
  return (static_cast<uint32_t>(p[0]) << 24) | (static_cast<uint32_t>(p[1]) << 16) |
         (static_cast<uint32_t>(p[2]) << 8) | static_cast<uint32_t>(p[3]);
}

void WriteBe32(BYTE* p, uint32_t value) {
  p[0] = static_cast<BYTE>(value >> 24);
  p[1] = static_cast<BYTE>(value >> 16);
  p[2] = static_cast<BYTE>(value >> 8);
  p[3] = static_cast<BYTE>(value);
}

std::wstring WidenAnsi(const std::string& text) {
  if (text.empty()) {
    return std::wstring();
  }
  int length = MultiByteToWideChar(CP_ACP, 0, text.c_str(), static_cast<int>(text.size()), nullptr, 0);
  if (length <= 0) {
    return std::wstring();
  }
  std::wstring wide(static_cast<size_t>(length), L'\0');
  MultiByteToWideChar(CP_ACP, 0, text.c_str(), static_cast<int>(text.size()), &wide[0], length);
  return wide;
}

// Copies the user SID (TokenUser) or the default owner SID (TokenOwner) of [token] into [sid].
bool CopySidFromToken(HANDLE token, TOKEN_INFORMATION_CLASS info_class, std::vector<BYTE>* sid) {
  DWORD needed = 0;
  GetTokenInformation(token, info_class, nullptr, 0, &needed);
  if (needed == 0) {
    return false;
  }
  std::vector<BYTE> buffer(needed);
  if (!GetTokenInformation(token, info_class, buffer.data(), needed, &needed)) {
    return false;
  }
  PSID source = nullptr;
  if (info_class == TokenUser) {
    source = reinterpret_cast<const TOKEN_USER*>(buffer.data())->User.Sid;
  } else {
    source = reinterpret_cast<const TOKEN_OWNER*>(buffer.data())->Owner;
  }
  if (source == nullptr) {
    return false;
  }
  DWORD length = GetLengthSid(source);
  const BYTE* bytes = reinterpret_cast<const BYTE*>(source);
  sid->assign(bytes, bytes + length);
  return true;
}

// The user SID and the default owner SID of this process. PuTTY accepts a mapping owned by either (pageant.c,
// answer_filemapping_message: "!EqualSid(mapsid, expectedsid) && !EqualSid(mapsid, expectedsid_bc)").
bool CurrentSids(std::vector<BYTE>* user, std::vector<BYTE>* owner, DWORD* error) {
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) {
    *error = GetLastError();
    return false;
  }
  bool ok = CopySidFromToken(token, TokenUser, user) && CopySidFromToken(token, TokenOwner, owner);
  if (!ok) {
    *error = GetLastError();
  }
  CloseHandle(token);
  return ok;
}

// PuTTY get_username(): the principal name without its realm, else the local name.
bool UserNameFromWindows(std::string* user) {
  ULONG size = 0;
  GetUserNameExA(NameUserPrincipal, nullptr, &size);
  if (size > 0) {
    std::vector<char> buffer(size);
    ULONG length = size;
    if (GetUserNameExA(NameUserPrincipal, buffer.data(), &length)) {
      std::string principal(buffer.data());
      size_t at = principal.find('@');
      if (at != std::string::npos) {
        principal.resize(at);
      }
      if (!principal.empty()) {
        *user = principal;
        return true;
      }
    }
  }
  // PuTTY's fallback uses a fixed 256-byte buffer (get_username.c).
  std::vector<char> local(257, '\0');
  DWORD local_size = 256;
  if (GetUserNameA(local.data(), &local_size) && local[0] != '\0') {
    *user = local.data();
    return true;
  }
  return false;
}

// capi_obfuscate_string("Pageant") from windows/utils/cryptoapi.c, as lowercase hex.
bool ObfuscatedPageantHex(std::string* hex) {
  // cryptlen = strlen + 1, rounded up to CRYPTPROTECTMEMORY_BLOCK_SIZE (16): 16 bytes for "Pageant".
  size_t cryptlen = strlen(kPageantWord) + 1;
  cryptlen += CRYPTPROTECTMEMORY_BLOCK_SIZE - 1;
  cryptlen /= CRYPTPROTECTMEMORY_BLOCK_SIZE;
  cryptlen *= CRYPTPROTECTMEMORY_BLOCK_SIZE;

  std::vector<BYTE> data(cryptlen, 0);
  memcpy(data.data(), kPageantWord, strlen(kPageantWord));

  // PuTTY calls CryptProtectMemory(CROSS_PROCESS) when it is available and does not check the result.
  CryptProtectMemory(data.data(), static_cast<DWORD>(data.size()), CRYPTPROTECTMEMORY_CROSS_PROCESS);

  // put_string(h, cryptdata, cryptlen): uint32 big-endian length (the padded length), then the data.
  std::vector<BYTE> input(4 + data.size());
  WriteBe32(input.data(), static_cast<uint32_t>(cryptlen));
  memcpy(input.data() + 4, data.data(), data.size());

  BCRYPT_ALG_HANDLE algorithm = nullptr;
  NTSTATUS status = BCryptOpenAlgorithmProvider(&algorithm, BCRYPT_SHA256_ALGORITHM, nullptr, 0);
  if (!BCRYPT_SUCCESS(status)) {
    return false;
  }
  BCRYPT_HASH_HANDLE hash = nullptr;
  bool ok = BCRYPT_SUCCESS(BCryptCreateHash(algorithm, &hash, nullptr, 0, nullptr, 0, 0));
  std::array<BYTE, 32> digest = {};
  if (ok) {
    ok = BCRYPT_SUCCESS(BCryptHashData(hash, input.data(), static_cast<ULONG>(input.size()), 0)) &&
         BCRYPT_SUCCESS(BCryptFinishHash(hash, digest.data(), static_cast<ULONG>(digest.size()), 0));
  }
  if (hash != nullptr) {
    BCryptDestroyHash(hash);
  }
  BCryptCloseAlgorithmProvider(algorithm, 0);
  if (!ok) {
    return false;
  }

  char text[65];
  for (size_t i = 0; i < digest.size(); i++) {
    sprintf_s(text + 2 * i, sizeof(text) - 2 * i, "%02x", digest[i]);
  }
  *hex = std::string(text, 64);
  return true;
}

// Whether the mapping's owner is our user SID or the default owner SID (see CurrentSids).
bool OwnerAllowed(HANDLE mapping, const std::vector<BYTE>& user, const std::vector<BYTE>& owner) {
  PSID mapping_owner = nullptr;
  PSECURITY_DESCRIPTOR descriptor = nullptr;
  DWORD result = GetSecurityInfo(mapping, SE_KERNEL_OBJECT, OWNER_SECURITY_INFORMATION, &mapping_owner, nullptr,
                                 nullptr, nullptr, &descriptor);
  bool allowed = false;
  if (result == ERROR_SUCCESS && mapping_owner != nullptr) {
    PSID user_sid = reinterpret_cast<PSID>(const_cast<BYTE*>(user.data()));
    PSID owner_sid = reinterpret_cast<PSID>(const_cast<BYTE*>(owner.data()));
    allowed = EqualSid(mapping_owner, user_sid) != FALSE || EqualSid(mapping_owner, owner_sid) != FALSE;
  }
  if (descriptor != nullptr) {
    LocalFree(descriptor);
  }
  return allowed;
}

}  // namespace

bool PageantUserName(std::string* user) { return UserNameFromWindows(user); }

bool PageantPipeName(std::wstring* name, DWORD* error) {
  std::string user;
  if (!UserNameFromWindows(&user)) {
    *error = GetLastError();
    return false;
  }
  std::string hex;
  if (!ObfuscatedPageantHex(&hex)) {
    *error = GetLastError();
    return false;
  }
  // "\\.\pipe\pageant.%s.%s" from agent_named_pipe_name.c.
  *name = L"\\\\.\\pipe\\pageant." + WidenAnsi(user) + L"." + WidenAnsi(hex);
  return true;
}

struct PageantShared {
  // Set once, before the thread starts.
  PageantAsk ask;
  std::vector<BYTE> user_sid;
  std::vector<BYTE> owner_sid;

  // Guarded by mu. The window while the message loop runs.
  std::mutex mu;
  HWND hwnd = nullptr;
};

namespace {

// Answers one mapping request (answer_filemapping_message). Returns true when a reply was written into the mapping.
bool ServeMapping(PageantShared* shared, BYTE* view, size_t size) {
  if (size < 5) {
    return false;  // "mapping smaller than smallest possible request"
  }
  uint32_t length = ReadBe32(view);
  std::vector<BYTE> reply;
  if (length == 0 || length > size - 4 || length > kMaxMessageBytes) {
    // PuTTY writes a one-byte FAILURE when the message does not fit the mapping.
    reply.assign(kFailureFrame, kFailureFrame + sizeof(kFailureFrame));
  } else {
    // The mapping holds a complete SSH agent frame: the length prefix is the same one Dart's decoder expects.
    std::vector<uint8_t> frame(view, view + 4 + length);
    std::vector<uint8_t> answer = shared->ask(frame);
    if (answer.size() < 4 || answer.size() > size || ReadBe32(answer.data()) != answer.size() - 4) {
      reply.assign(kFailureFrame, kFailureFrame + sizeof(kFailureFrame));
    } else {
      reply.assign(answer.begin(), answer.end());
    }
  }
  memcpy(view, reply.data(), reply.size());
  return true;
}

// Opens the mapping named in a WM_COPYDATA, checks its owner, serves it and closes it.
bool AnswerMapping(PageantShared* shared, const std::string& name) {
  HANDLE mapping = OpenFileMappingA(FILE_MAP_ALL_ACCESS, FALSE, name.c_str());
  if (mapping == nullptr) {
    return false;
  }
  bool served = false;
  if (OwnerAllowed(mapping, shared->user_sid, shared->owner_sid)) {
    void* view = MapViewOfFile(mapping, FILE_MAP_WRITE, 0, 0, 0);
    if (view != nullptr) {
      MEMORY_BASIC_INFORMATION info = {};
      if (VirtualQuery(view, &info, sizeof(info)) == sizeof(info)) {
        served = ServeMapping(shared, static_cast<BYTE*>(view), info.RegionSize);
      }
      UnmapViewOfFile(view);
    }
  }
  CloseHandle(mapping);
  return served;
}

// wm_copydata_WndProc: dwData must be AGENT_COPYDATA_ID and lpData a NUL-terminated mapping name.
// Returns 1 only when the reply has been written into the mapping.
LRESULT HandleCopyData(PageantShared* shared, const COPYDATASTRUCT* data) {
  if (data->dwData != kAgentCopyDataId) {
    return 0;  // "not our message"
  }
  if (data->lpData == nullptr || data->cbData == 0) {
    return 0;
  }
  const char* name = static_cast<const char*>(data->lpData);
  if (name[data->cbData - 1] != '\0') {
    return 0;
  }
  return AnswerMapping(shared, std::string(name)) ? 1 : 0;
}

LRESULT CALLBACK PageantWndProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == WM_NCCREATE) {
    const CREATESTRUCTW* create = reinterpret_cast<const CREATESTRUCTW*>(lparam);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(create->lpCreateParams));
  }
  if (message == WM_COPYDATA) {
    auto* shared = reinterpret_cast<PageantShared*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    if (shared != nullptr) {
      return HandleCopyData(shared, reinterpret_cast<const COPYDATASTRUCT*>(lparam));
    }
    return 0;
  }
  if (message == WM_DESTROY) {
    PostQuitMessage(0);
  }
  return DefWindowProcW(hwnd, message, wparam, lparam);
}

// The window thread: takes the mutex, refuses if a Pageant window exists, creates the window, reports, then runs the
// message loop until WM_QUIT. The shared state stays alive while the thread runs.
void RunPageantThread(std::shared_ptr<PageantShared> shared, std::promise<std::string> status) {
  std::string user;
  if (!UserNameFromWindows(&user)) {
    status.set_value("failed:" + std::to_string(GetLastError()));
    return;
  }
  std::wstring mutex_name = L"Local\\pageant-mutex." + WidenAnsi(user);
  HANDLE mutex = CreateMutexW(nullptr, FALSE, mutex_name.c_str());
  if (mutex == nullptr) {
    status.set_value("failed:" + std::to_string(GetLastError()));
    return;
  }
  DWORD waited = WaitForSingleObject(mutex, kMutexWaitMs);
  if (waited != WAIT_OBJECT_0 && waited != WAIT_ABANDONED) {
    CloseHandle(mutex);
    status.set_value("inUse");
    return;
  }

  // PuTTY's agent_exists(): a Pageant window with the IPC class and title already exists.
  if (FindWindowW(kWindowClass, kWindowTitle) != nullptr) {
    ReleaseMutex(mutex);
    CloseHandle(mutex);
    status.set_value("inUse");
    return;
  }

  WNDCLASSEXW window_class = {};
  window_class.cbSize = sizeof(window_class);
  window_class.lpfnWndProc = PageantWndProc;
  window_class.hInstance = GetModuleHandleW(nullptr);
  window_class.lpszClassName = kWindowClass;
  if (RegisterClassExW(&window_class) == 0 && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
    ReleaseMutex(mutex);
    CloseHandle(mutex);
    status.set_value("failed:" + std::to_string(GetLastError()));
    return;
  }

  // Hidden: no WS_VISIBLE style and never shown.
  HWND hwnd = CreateWindowExW(0, kWindowClass, kWindowTitle, 0, 0, 0, 0, 0, nullptr, nullptr,
                              GetModuleHandleW(nullptr), shared.get());
  DWORD create_error = hwnd == nullptr ? GetLastError() : 0;
  ReleaseMutex(mutex);
  CloseHandle(mutex);
  if (hwnd == nullptr) {
    status.set_value("failed:" + std::to_string(create_error));
    return;
  }
  {
    std::lock_guard<std::mutex> lock(shared->mu);
    shared->hwnd = hwnd;
  }
  status.set_value("started");

  MSG message = {};
  while (GetMessageW(&message, nullptr, 0, 0) > 0) {
    TranslateMessage(&message);
    DispatchMessageW(&message);
  }
  {
    std::lock_guard<std::mutex> lock(shared->mu);
    shared->hwnd = nullptr;
  }
}

}  // namespace

std::unique_ptr<PageantWindow> PageantWindow::Start(PageantAsk ask, std::string* status) {
  auto shared = std::make_shared<PageantShared>();
  shared->ask = std::move(ask);
  DWORD error = 0;
  if (!CurrentSids(&shared->user_sid, &shared->owner_sid, &error)) {
    *status = "failed:" + std::to_string(error);
    return nullptr;
  }

  std::promise<std::string> promise;
  std::future<std::string> reported = promise.get_future();
  try {
    std::thread([shared, promise = std::move(promise)]() mutable { RunPageantThread(shared, std::move(promise)); })
        .detach();
  } catch (const std::system_error&) {
    *status = "failed:" + std::to_string(GetLastError());
    return nullptr;
  }
  if (reported.wait_for(kStartWait) != std::future_status::ready) {
    *status = "failed:" + std::to_string(WAIT_TIMEOUT);
    return nullptr;
  }
  *status = reported.get();
  if (*status != "started") {
    return nullptr;
  }

  std::unique_ptr<PageantWindow> window(new PageantWindow());
  window->shared_ = shared;
  return window;
}

void PageantWindow::Stop() {
  if (shared_ == nullptr) {
    return;
  }
  std::lock_guard<std::mutex> lock(shared_->mu);
  if (shared_->hwnd != nullptr) {
    // Default WM_CLOSE handling destroys the window, and WM_DESTROY ends the loop. A request still being answered
    // finishes first, because the window procedure runs to its end before the queued close.
    PostMessageW(shared_->hwnd, WM_CLOSE, 0, 0);
  }
}

PageantWindow::~PageantWindow() { Stop(); }
