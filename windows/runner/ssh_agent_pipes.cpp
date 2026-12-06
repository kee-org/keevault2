// UNVERIFIED: written on Linux, not yet built on Windows

#include "ssh_agent_pipes.h"

#include <flutter/standard_method_codec.h>

#include <winsvc.h>
#include <sddl.h>

#include "pageant_window.h"

#include <cstdint>
#include <deque>
#include <map>
#include <mutex>
#include <string>
#include <system_error>
#include <thread>
#include <vector>

namespace {

constexpr char kChannelName[] = "com.keevault.keevault/ssh_agent";
constexpr wchar_t kPrivatePrefix[] = L"\\\\.\\pipe\\keevault.";
constexpr wchar_t kOpensshPipeName[] = L"\\\\.\\pipe\\openssh-ssh-agent";
constexpr wchar_t kOpensshServiceName[] = L"ssh-agent";
constexpr DWORD kPipeBufferBytes = 64 * 1024;
constexpr DWORD kMaxBodyBytes = 256 * 1024;
constexpr ULONGLONG kReplyTimeoutMs = 60 * 1000;
constexpr DWORD kWriteTimeoutMs = 60 * 1000;
// Our own message, posted to the runner window when events are queued.
constexpr UINT kWakeMessage = WM_APP + 0x5E4;

const BYTE kFailureFrame[] = {0x00, 0x00, 0x00, 0x01, 0x05};

HANDLE NoHandle() { return INVALID_HANDLE_VALUE; }

std::string ToUtf8(const std::wstring& wide) {
  if (wide.empty()) {
    return std::string();
  }
  int length = WideCharToMultiByte(CP_UTF8, 0, wide.c_str(),
                                   static_cast<int>(wide.size()), nullptr, 0,
                                   nullptr, nullptr);
  if (length <= 0) {
    return std::string();
  }
  std::string utf8(static_cast<size_t>(length), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.c_str(), static_cast<int>(wide.size()),
                      &utf8[0], length, nullptr, nullptr);
  return utf8;
}

// The user name as the file names use it: [A-Za-z0-9._-], every other UTF-16 unit
// becomes '_'. Dart (sshAgentSanitiseWindowsUser) does the same.
std::wstring SanitiseUser(const std::wstring& user) {
  if (user.empty()) {
    return L"_";
  }
  std::wstring out;
  out.reserve(user.size());
  for (wchar_t c : user) {
    bool ok = (c >= L'0' && c <= L'9') || (c >= L'A' && c <= L'Z') ||
              (c >= L'a' && c <= L'z') || c == L'.' || c == L'_' || c == L'-';
    out.push_back(ok ? c : L'_');
  }
  return out;
}

bool IsSafeSuffix(const std::string& suffix) {
  for (char c : suffix) {
    bool ok = (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') ||
              (c >= 'a' && c <= 'z') || c == '.' || c == '_' || c == '-';
    if (!ok) {
      return false;
    }
  }
  return true;
}

bool CurrentUserName(std::wstring* out) {
  DWORD size = 0;
  GetUserNameW(nullptr, &size);  // fails with ERROR_INSUFFICIENT_BUFFER and sets size
  if (size == 0) {
    return false;
  }
  std::vector<wchar_t> buffer(size);
  if (!GetUserNameW(buffer.data(), &size)) {
    return false;
  }
  out->assign(buffer.data());
  return true;
}

// Copies the TokenUser SID of [token] into [sid]. Returns false on failure.
bool TokenUserSid(HANDLE token, std::vector<BYTE>* sid) {
  DWORD needed = 0;
  GetTokenInformation(token, TokenUser, nullptr, 0, &needed);
  if (needed == 0) {
    return false;
  }
  std::vector<BYTE> buffer(needed);
  if (!GetTokenInformation(token, TokenUser, buffer.data(), needed, &needed)) {
    return false;
  }
  const TOKEN_USER* user = reinterpret_cast<const TOKEN_USER*>(buffer.data());
  DWORD length = GetLengthSid(user->User.Sid);
  const BYTE* bytes = reinterpret_cast<const BYTE*>(user->User.Sid);
  sid->assign(bytes, bytes + length);
  return true;
}

// The current process user's SID, as bytes and as the S-1-... string form.
bool CurrentUserSid(std::vector<BYTE>* sid, std::wstring* sid_string) {
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) {
    return false;
  }
  bool ok = TokenUserSid(token, sid);
  CloseHandle(token);
  if (!ok) {
    return false;
  }
  LPWSTR text = nullptr;
  if (!ConvertSidToStringSidW(reinterpret_cast<PSID>(sid->data()), &text)) {
    return false;
  }
  sid_string->assign(text);
  LocalFree(text);
  return true;
}

// A protected DACL that grants GENERIC_ALL to the one SID and nothing else.
// Nothing is granted to SYSTEM or Administrators, so they cannot create instances.
PSECURITY_DESCRIPTOR MakePipeSecurity(const std::wstring& sid_string) {
  std::wstring sddl = L"D:P(A;;GA;;;" + sid_string + L")";
  PSECURITY_DESCRIPTOR descriptor = nullptr;
  if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(
          sddl.c_str(), SDDL_REVISION_1, &descriptor, nullptr)) {
    return nullptr;
  }
  return descriptor;
}

// One pipe instance. [first] adds FILE_FLAG_FIRST_PIPE_INSTANCE, so a squatter
// that already owns the name makes the call fail.
HANDLE CreatePipeInstance(const std::wstring& name, bool first,
                          PSECURITY_DESCRIPTOR descriptor, DWORD* error) {
  SECURITY_ATTRIBUTES attributes = {};
  attributes.nLength = sizeof(attributes);
  attributes.lpSecurityDescriptor = descriptor;
  attributes.bInheritHandle = FALSE;

  DWORD open_mode = PIPE_ACCESS_DUPLEX | FILE_FLAG_OVERLAPPED;
  if (first) {
    open_mode |= FILE_FLAG_FIRST_PIPE_INSTANCE;
  }
  DWORD pipe_mode = PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT |
                    PIPE_REJECT_REMOTE_CLIENTS;
  HANDLE pipe = CreateNamedPipeW(name.c_str(), open_mode, pipe_mode,
                                 PIPE_UNLIMITED_INSTANCES, kPipeBufferBytes,
                                 kPipeBufferBytes, 0, &attributes);
  if (pipe == INVALID_HANDLE_VALUE) {
    *error = GetLastError();
  }
  return pipe;
}

// "inUse" when another program holds the name (an access-denied or busy
// error, which is what a first-instance conflict gives), otherwise the error.
std::string StatusForError(DWORD error) {
  if (error == ERROR_ACCESS_DENIED || error == ERROR_PIPE_BUSY) {
    return "inUse";
  }
  return "failed:" + std::to_string(error);
}

// The Windows ssh-agent service: query only, so no administrator rights.
std::string OpensshServiceState() {
  SC_HANDLE manager = OpenSCManagerW(nullptr, nullptr, SC_MANAGER_CONNECT);
  if (manager == nullptr) {
    return "unknown";
  }
  SC_HANDLE service =
      OpenServiceW(manager, kOpensshServiceName, SERVICE_QUERY_STATUS);
  if (service == nullptr) {
    DWORD error = GetLastError();
    CloseServiceHandle(manager);
    return error == ERROR_SERVICE_DOES_NOT_EXIST ? "absent" : "unknown";
  }
  SERVICE_STATUS status = {};
  bool ok = QueryServiceStatus(service, &status) != FALSE;
  CloseServiceHandle(service);
  CloseServiceHandle(manager);
  if (!ok) {
    return "unknown";
  }
  switch (status.dwCurrentState) {
    case SERVICE_RUNNING:
      return "running";
    case SERVICE_STOPPED:
      return "stopped";
    default:
      return "unknown";
  }
}

// Everything one start() creates. Shared by the accept threads of that start,
// so the security descriptor and the stop event outlive a stop() that races
// with them.
struct Run {
  HANDLE stop = nullptr;
  PSECURITY_DESCRIPTOR descriptor = nullptr;
  std::vector<BYTE> sid;
  // The Pageant WM_COPYDATA window, when it was started with this run. Stopped by StopPipes.
  std::unique_ptr<PageantWindow> pageant;

  ~Run() {
    if (stop != nullptr) {
      CloseHandle(stop);
    }
    if (descriptor != nullptr) {
      LocalFree(descriptor);
    }
  }
};

// One client connection and its worker thread.
struct Connection {
  int64_t id = 0;
  HANDLE pipe = INVALID_HANDLE_VALUE;
  HANDLE process = nullptr;  // kept from connect to the end, so the pid cannot be reused under us
  int64_t pid = 0;
  std::string exe;
  int64_t start_time = 0;

  HANDLE read_event = nullptr;
  HANDLE write_event = nullptr;
  HANDLE wake_event = nullptr;

  // Worker thread only.
  OVERLAPPED read_ov = {};
  OVERLAPPED write_ov = {};
  bool read_pending = false;
  bool in_header = true;
  size_t need = 4;
  size_t filled = 0;
  std::vector<BYTE> buffer = std::vector<BYTE>(4, 0);

  // Guarded by mu. Shared with the platform thread (send, close).
  std::mutex mu;
  bool closed = false;
  bool closing = false;
  std::deque<std::vector<BYTE>> outgoing;
  // One deadline per frame sent to Dart that Dart has not answered yet.
  std::deque<ULONGLONG> deadlines;
  // Frames already answered with FAILURE; Dart's late replies to them are dropped.
  int abandoned = 0;

  // A Pageant window request (AskWindow): no pipe. The window thread waits on window_event for Dart's reply.
  bool is_window = false;
  HANDLE window_event = nullptr;  // manual reset; set by SendReply and by RequestClose
  bool window_has_reply = false;  // guarded by mu
  std::vector<BYTE> window_reply;  // guarded by mu

  ~Connection() {
    if (process != nullptr) {
      CloseHandle(process);
    }
    if (window_event != nullptr) {
      CloseHandle(window_event);
    }
    if (read_event != nullptr) {
      CloseHandle(read_event);
    }
    if (write_event != nullptr) {
      CloseHandle(write_event);
    }
    if (wake_event != nullptr) {
      CloseHandle(wake_event);
    }
  }
};

struct PendingEvent {
  std::string method;
  flutter::EncodableMap args;
};

}  // namespace

struct SshAgentPipesState {
  HWND window = nullptr;

  // Events waiting for the platform thread. Filled by any thread.
  std::mutex events_mu;
  std::deque<PendingEvent> events;

  // Guarded by mu: the current run, the last start() reply, the connections.
  std::mutex mu;
  std::shared_ptr<Run> run;
  flutter::EncodableMap last_start;
  int64_t next_id = 1;
  std::map<int64_t, std::shared_ptr<Connection>> connections;
};

namespace {

// Queues an event for Dart and wakes the platform thread. Never blocks on Dart.
void PostEvent(const std::shared_ptr<SshAgentPipesState>& state,
               const char* method, flutter::EncodableMap args) {
  {
    std::lock_guard<std::mutex> lock(state->events_mu);
    state->events.push_back(PendingEvent{method, std::move(args)});
  }
  PostMessageW(state->window, kWakeMessage, 0, 0);
}

bool SidMatchesUser(const Run& run, HANDLE token) {
  std::vector<BYTE> sid;
  if (!TokenUserSid(token, &sid) || sid.size() != run.sid.size()) {
    return false;
  }
  return EqualSid(reinterpret_cast<PSID>(const_cast<BYTE*>(run.sid.data())),
                  reinterpret_cast<PSID>(sid.data())) != FALSE;
}

// Identifies the client of [pipe] and checks its user. Fills in the connection's
// pid, exe and start time and keeps its process handle. Returns false when the
// client cannot be identified or belongs to another user. The caller then
// disconnects without telling Dart.
bool Authorise(const Run& run, HANDLE pipe, Connection* connection) {
  if (run.sid.empty()) {
    return false;
  }
  DWORD pid = 0;
  if (!GetNamedPipeClientProcessId(pipe, &pid) || pid == 0) {
    return false;
  }
  // Open the process at once, and keep the handle.
  HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (process == nullptr) {
    return false;
  }
  connection->process = process;
  // The pid must still be the client of this pipe after the open (no reuse in between).
  DWORD again = 0;
  if (!GetNamedPipeClientProcessId(pipe, &again) || again != pid) {
    return false;
  }
  HANDLE token = nullptr;
  if (!OpenProcessToken(process, TOKEN_QUERY, &token)) {
    return false;
  }
  bool match = SidMatchesUser(run, token);
  CloseHandle(token);
  if (!match) {
    return false;
  }
  connection->pid = static_cast<int64_t>(pid);

  std::vector<wchar_t> path(32768);
  DWORD size = static_cast<DWORD>(path.size());
  if (QueryFullProcessImageNameW(process, 0, path.data(), &size)) {
    connection->exe = ToUtf8(std::wstring(path.data(), size));
  }

  FILETIME created = {};
  FILETIME exited = {};
  FILETIME kernel = {};
  FILETIME user = {};
  if (GetProcessTimes(process, &created, &exited, &kernel, &user)) {
    ULARGE_INTEGER time = {};
    time.LowPart = created.dwLowDateTime;
    time.HighPart = created.dwHighDateTime;
    connection->start_time = static_cast<int64_t>(time.QuadPart);
  }
  return true;
}

// Feeds received bytes into the frame buffer. A complete frame (prefix included)
// goes to Dart. Returns false when the client must be disconnected (a length
// above the cap). A zero length is passed on: Dart's decoder refuses it.
bool Feed(const std::shared_ptr<SshAgentPipesState>& state, Connection* c,
          size_t bytes) {
  c->filled += bytes;
  while (c->filled == c->need) {
    if (c->in_header) {
      uint32_t length = (static_cast<uint32_t>(c->buffer[0]) << 24) |
                        (static_cast<uint32_t>(c->buffer[1]) << 16) |
                        (static_cast<uint32_t>(c->buffer[2]) << 8) |
                        static_cast<uint32_t>(c->buffer[3]);
      if (length > kMaxBodyBytes) {
        return false;
      }
      c->need = 4 + static_cast<size_t>(length);
      c->buffer.resize(c->need, 0);
      c->in_header = false;
    } else {
      std::vector<uint8_t> frame = std::move(c->buffer);
      {
        std::lock_guard<std::mutex> lock(c->mu);
        c->deadlines.push_back(GetTickCount64() + kReplyTimeoutMs);
      }
      flutter::EncodableMap args{
          {flutter::EncodableValue("connection"),
           flutter::EncodableValue(c->id)},
          {flutter::EncodableValue("bytes"), flutter::EncodableValue(frame)},
      };
      PostEvent(state, "data", std::move(args));
      c->buffer.assign(4, 0);
      c->need = 4;
      c->filled = 0;
      c->in_header = true;
    }
  }
  return true;
}

// Starts one overlapped read. A read that completes at once is fed right away.
bool BeginRead(const std::shared_ptr<SshAgentPipesState>& state, Connection* c) {
  DWORD want = static_cast<DWORD>(c->need - c->filled);
  c->read_ov = OVERLAPPED{};
  c->read_ov.hEvent = c->read_event;
  ResetEvent(c->read_event);
  DWORD got = 0;
  if (ReadFile(c->pipe, c->buffer.data() + c->filled, want, &got,
               &c->read_ov)) {
    return Feed(state, c, got);
  }
  if (GetLastError() != ERROR_IO_PENDING) {
    return false;
  }
  c->read_pending = true;
  return true;
}

// Writes all of [data], waiting at most kWriteTimeoutMs for the client to read.
bool WriteAll(Connection* c, const std::vector<BYTE>& data) {
  size_t offset = 0;
  while (offset < data.size()) {
    c->write_ov = OVERLAPPED{};
    c->write_ov.hEvent = c->write_event;
    ResetEvent(c->write_event);
    DWORD wrote = 0;
    if (!WriteFile(c->pipe, data.data() + offset,
                   static_cast<DWORD>(data.size() - offset), &wrote,
                   &c->write_ov)) {
      if (GetLastError() != ERROR_IO_PENDING) {
        return false;
      }
      if (WaitForSingleObject(c->write_event, kWriteTimeoutMs) != WAIT_OBJECT_0) {
        CancelIoEx(c->pipe, &c->write_ov);
        DWORD ignored = 0;
        GetOverlappedResult(c->pipe, &c->write_ov, &ignored, TRUE);
        return false;
      }
      if (!GetOverlappedResult(c->pipe, &c->write_ov, &wrote, FALSE)) {
        return false;
      }
    }
    if (wrote == 0) {
      return false;
    }
    offset += wrote;
  }
  return true;
}

// Writes whatever Dart's replies and the timeouts queued. Returns false when the
// connection is closing or a write failed.
bool FlushWrites(Connection* c) {
  std::deque<std::vector<BYTE>> batch;
  {
    std::lock_guard<std::mutex> lock(c->mu);
    if (c->closing) {
      return false;
    }
    batch.swap(c->outgoing);
  }
  for (const std::vector<BYTE>& frame : batch) {
    if (!WriteAll(c, frame)) {
      return false;
    }
  }
  return true;
}

// Answers with FAILURE every request whose reply is overdue, and remembers that
// Dart's reply to it must be dropped. Requests are answered in order, so the
// overdue one is always the oldest.
void ExpireReplies(Connection* c) {
  std::lock_guard<std::mutex> lock(c->mu);
  ULONGLONG now = GetTickCount64();
  while (!c->deadlines.empty() && c->deadlines.front() <= now) {
    c->deadlines.pop_front();
    c->abandoned++;
    c->outgoing.push_back(std::vector<BYTE>(kFailureFrame,
                                            kFailureFrame + sizeof(kFailureFrame)));
  }
}

// Milliseconds until the oldest reply is due, or INFINITE.
DWORD NextWait(Connection* c) {
  std::lock_guard<std::mutex> lock(c->mu);
  if (c->deadlines.empty()) {
    return INFINITE;
  }
  ULONGLONG now = GetTickCount64();
  ULONGLONG due = c->deadlines.front();
  if (due <= now) {
    return 0;
  }
  ULONGLONG left = due - now;
  return left > kReplyTimeoutMs ? static_cast<DWORD>(kReplyTimeoutMs)
                                : static_cast<DWORD>(left);
}

// Closes the connection's pipe handle and tells Dart it is gone. Runs on the worker
// thread once the loop has ended.
void Cleanup(const std::shared_ptr<SshAgentPipesState>& state,
             const std::shared_ptr<Connection>& c) {
  {
    std::lock_guard<std::mutex> lock(c->mu);
    c->closing = true;
    if (!c->closed) {
      CancelIoEx(c->pipe, nullptr);
    }
  }
  if (c->read_pending) {
    DWORD ignored = 0;
    GetOverlappedResult(c->pipe, &c->read_ov, &ignored, TRUE);
    c->read_pending = false;
  }
  {
    std::lock_guard<std::mutex> lock(c->mu);
    if (!c->closed) {
      DisconnectNamedPipe(c->pipe);
      CloseHandle(c->pipe);
      c->closed = true;
    }
    c->outgoing.clear();
  }
  {
    std::lock_guard<std::mutex> lock(state->mu);
    state->connections.erase(c->id);
  }
  flutter::EncodableMap args{
      {flutter::EncodableValue("connection"), flutter::EncodableValue(c->id)},
  };
  PostEvent(state, "disconnected", std::move(args));
}

// The worker of one connection: reads frames, writes replies, times out replies.
void RunConnection(std::shared_ptr<SshAgentPipesState> state,
                   std::shared_ptr<Connection> c) {
  while (true) {
    bool closing = false;
    {
      std::lock_guard<std::mutex> lock(c->mu);
      closing = c->closing;
    }
    if (closing) {
      break;
    }
    if (!c->read_pending) {
      if (!BeginRead(state, c.get())) {
        break;
      }
      continue;
    }
    HANDLE events[2] = {c->read_event, c->wake_event};
    DWORD waited = WaitForMultipleObjects(2, events, FALSE, NextWait(c.get()));
    if (waited == WAIT_OBJECT_0) {
      DWORD got = 0;
      c->read_pending = false;
      if (!GetOverlappedResult(c->pipe, &c->read_ov, &got, FALSE)) {
        break;  // the client went away
      }
      if (!Feed(state, c.get(), got)) {
        break;
      }
    } else if (waited != WAIT_OBJECT_0 + 1 && waited != WAIT_TIMEOUT) {
      break;
    }
    ExpireReplies(c.get());
    if (!FlushWrites(c.get())) {
      break;
    }
  }
  Cleanup(state, c);
}

// Asks a worker to stop. It wakes up, cancels its I/O and cleans up itself.
void RequestClose(Connection* c) {
  {
    std::lock_guard<std::mutex> lock(c->mu);
    c->closing = true;
    if (!c->is_window && !c->closed) {
      CancelIoEx(c->pipe, nullptr);
    }
  }
  if (c->is_window) {
    // A window request has no worker: its waiting thread wakes up and answers FAILURE.
    SetEvent(c->window_event);
  } else {
    SetEvent(c->wake_event);
  }
}

// One Pageant WM_COPYDATA request, called on the Pageant window thread. It is a pseudo-connection: Dart sees
// connected (pid 0, no exe, so the peer is not verified) and data, and the reply comes back through SendReply. The
// thread blocks here for at most 60 s, which is why the window has its own thread. Returns the reply frame, or the
// FAILURE frame when Dart does not answer or the connection is closed.
std::vector<uint8_t> AskWindow(const std::shared_ptr<SshAgentPipesState>& state,
                               const std::vector<uint8_t>& frame) {
  const std::vector<uint8_t> failure(kFailureFrame, kFailureFrame + sizeof(kFailureFrame));
  auto c = std::make_shared<Connection>();
  c->is_window = true;
  c->window_event = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  if (c->window_event == nullptr) {
    return failure;
  }
  {
    std::lock_guard<std::mutex> lock(state->mu);
    c->id = state->next_id++;
    state->connections[c->id] = c;
  }

  // Peer facts: Pageant's mapping carries no pid or exe. PuTTY puts the requesting thread id in the mapping name
  // ("PageantRequest%08x"), which is only a hint and is not passed on.
  flutter::EncodableMap connected{
      {flutter::EncodableValue("connection"), flutter::EncodableValue(c->id)},
      {flutter::EncodableValue("pid"), flutter::EncodableValue(static_cast<int64_t>(0))},
      {flutter::EncodableValue("exe"), flutter::EncodableValue()},
      {flutter::EncodableValue("startTime"), flutter::EncodableValue(static_cast<int64_t>(0))},
      {flutter::EncodableValue("sidMatches"), flutter::EncodableValue(true)},
      {flutter::EncodableValue("transport"), flutter::EncodableValue("pageantWindow")},
  };
  PostEvent(state, "connected", std::move(connected));
  flutter::EncodableMap data{
      {flutter::EncodableValue("connection"), flutter::EncodableValue(c->id)},
      {flutter::EncodableValue("bytes"), flutter::EncodableValue(frame)},
  };
  PostEvent(state, "data", std::move(data));

  WaitForSingleObject(c->window_event, static_cast<DWORD>(kReplyTimeoutMs));
  std::vector<uint8_t> reply = failure;
  {
    std::lock_guard<std::mutex> lock(c->mu);
    if (c->window_has_reply) {
      reply.assign(c->window_reply.begin(), c->window_reply.end());
    }
    c->closing = true;
  }
  {
    std::lock_guard<std::mutex> lock(state->mu);
    state->connections.erase(c->id);
  }
  flutter::EncodableMap gone{
      {flutter::EncodableValue("connection"), flutter::EncodableValue(c->id)},
  };
  PostEvent(state, "disconnected", std::move(gone));
  return reply;
}

// Takes a connected pipe from an accept thread: checks the client, registers it
// and starts its worker. Anything that fails disconnects the client silently.
void StartClient(const std::shared_ptr<SshAgentPipesState>& state,
                 const std::shared_ptr<Run>& run, HANDLE pipe) {
  auto c = std::make_shared<Connection>();
  c->pipe = pipe;
  if (!Authorise(*run, pipe, c.get())) {
    DisconnectNamedPipe(pipe);
    CloseHandle(pipe);
    c->pipe = INVALID_HANDLE_VALUE;
    return;
  }
  c->read_event = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  c->write_event = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  c->wake_event = CreateEventW(nullptr, FALSE, FALSE, nullptr);
  if (c->read_event == nullptr || c->write_event == nullptr ||
      c->wake_event == nullptr) {
    DisconnectNamedPipe(pipe);
    CloseHandle(pipe);
    c->pipe = INVALID_HANDLE_VALUE;
    return;
  }

  bool registered = false;
  {
    std::lock_guard<std::mutex> lock(state->mu);
    // A stop() since the accept thread took this client: refuse it.
    if (state->run == run) {
      c->id = state->next_id++;
      state->connections[c->id] = c;
      registered = true;
    }
  }
  if (!registered) {
    DisconnectNamedPipe(pipe);
    CloseHandle(pipe);
    c->pipe = INVALID_HANDLE_VALUE;
    return;
  }

  flutter::EncodableMap args{
      {flutter::EncodableValue("connection"), flutter::EncodableValue(c->id)},
      {flutter::EncodableValue("pid"), flutter::EncodableValue(c->pid)},
      {flutter::EncodableValue("exe"),
       c->exe.empty() ? flutter::EncodableValue() : flutter::EncodableValue(c->exe)},
      {flutter::EncodableValue("startTime"),
       flutter::EncodableValue(c->start_time)},
      // Only ever true here: a client with another SID was disconnected above.
      {flutter::EncodableValue("sidMatches"), flutter::EncodableValue(true)},
  };
  PostEvent(state, "connected", std::move(args));

  try {
    std::thread([state, c]() { RunConnection(state, c); }).detach();
  } catch (const std::system_error&) {
    // No worker will close the pipe, so clean up here.
    Cleanup(state, c);
  }
}

// Closes a failed instance, creating its replacement FIRST. While no client is
// connected, our listening instance is the only thing that keeps the pipe name
// ours: closing it before the next one exists would let another process create
// the name, and our later (non-first) instances would then join its pipe.
HANDLE ReplaceInstance(const std::wstring& name, const std::shared_ptr<Run>& run,
                       HANDLE failed) {
  DWORD error = 0;
  HANDLE replacement = CreatePipeInstance(name, false, run->descriptor, &error);
  CloseHandle(failed);
  return replacement;
}

// The accept thread of one pipe name. It keeps one instance listening, and
// creates the next one before it hands a connected instance to StartClient.
void AcceptLoop(std::shared_ptr<SshAgentPipesState> state,
                std::shared_ptr<Run> run, std::wstring name, HANDLE instance) {
  HANDLE connect_event = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  if (connect_event == nullptr) {
    if (instance != NoHandle()) {
      CloseHandle(instance);
    }
    return;
  }
  while (WaitForSingleObject(run->stop, 0) != WAIT_OBJECT_0) {
    if (instance == NoHandle()) {
      DWORD error = 0;
      instance = CreatePipeInstance(name, false, run->descriptor, &error);
      if (instance == NoHandle()) {
        WaitForSingleObject(run->stop, 200);
        continue;
      }
    }

    ResetEvent(connect_event);
    OVERLAPPED overlapped = {};
    overlapped.hEvent = connect_event;
    if (!ConnectNamedPipe(instance, &overlapped)) {
      DWORD error = GetLastError();
      if (error == ERROR_IO_PENDING) {
        HANDLE waits[2] = {connect_event, run->stop};
        if (WaitForMultipleObjects(2, waits, FALSE, INFINITE) != WAIT_OBJECT_0) {
          // Stopped while waiting: cancel the connect and close below.
          CancelIoEx(instance, &overlapped);
          DWORD ignored = 0;
          GetOverlappedResult(instance, &overlapped, &ignored, TRUE);
          break;
        }
        DWORD ignored = 0;
        if (!GetOverlappedResult(instance, &overlapped, &ignored, FALSE)) {
          instance = ReplaceInstance(name, run, instance);
          continue;
        }
      } else if (error != ERROR_PIPE_CONNECTED) {
        instance = ReplaceInstance(name, run, instance);
        WaitForSingleObject(run->stop, 200);
        continue;
      }
    }

    // A client is connected. Keep the next instance listening first.
    DWORD error = 0;
    HANDLE next = CreatePipeInstance(name, false, run->descriptor, &error);
    HANDLE connected = instance;
    instance = next;
    StartClient(state, run, connected);
  }
  if (instance != NoHandle()) {
    CloseHandle(instance);
  }
  CloseHandle(connect_event);
}

flutter::EncodableMap MakeStartReply(const std::string& private_status,
                                     const std::string& openssh_status,
                                     const std::string& service,
                                     const std::string& private_path,
                                     const std::string& pageant_pipe_status,
                                     const std::string& pageant_window_status) {
  return flutter::EncodableMap{
      {flutter::EncodableValue("private"), flutter::EncodableValue(private_status)},
      {flutter::EncodableValue("openssh"), flutter::EncodableValue(openssh_status)},
      {flutter::EncodableValue("opensshService"), flutter::EncodableValue(service)},
      {flutter::EncodableValue("privatePath"), flutter::EncodableValue(private_path)},
      {flutter::EncodableValue("pageantPipe"), flutter::EncodableValue(pageant_pipe_status)},
      {flutter::EncodableValue("pageantWindow"), flutter::EncodableValue(pageant_window_status)},
  };
}

// Starts the pipes and the Pageant window asked for. Returns the reply map for Dart. If the private pipe cannot start,
// nothing is left running. The Pageant statuses are informational: they never fail the start.
flutter::EncodableMap StartPipes(const std::shared_ptr<SshAgentPipesState>& state,
                                 bool want_private, bool want_openssh,
                                 bool want_pageant_pipe, bool want_pageant_window,
                                 const std::string& suffix) {
  std::lock_guard<std::mutex> lock(state->mu);
  if (state->run != nullptr) {
    return state->last_start;
  }

  std::wstring user;
  std::vector<BYTE> sid;
  std::wstring sid_string;
  std::wstring private_name;
  std::string service = OpensshServiceState();

  // Every requested endpoint reports the same error when the start fails before it is tried.
  auto early = [&](const std::string& error) {
    flutter::EncodableMap reply = MakeStartReply(
        want_private ? error : "notRequested",
        want_openssh ? error : "notRequested", service, "",
        want_pageant_pipe ? error : "notRequested",
        want_pageant_window ? error : "notRequested");
    state->last_start = reply;
    return reply;
  };

  if (!IsSafeSuffix(suffix)) {
    return early("failed:87");
  }
  if (!CurrentUserName(&user) || !CurrentUserSid(&sid, &sid_string)) {
    return early("failed:" + std::to_string(GetLastError()));
  }
  std::wstring suffix_w(suffix.begin(), suffix.end());
  private_name = std::wstring(kPrivatePrefix) + SanitiseUser(user) +
                 L".ssh-agent" + suffix_w;

  auto run = std::make_shared<Run>();
  run->sid = sid;
  run->stop = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  run->descriptor = MakePipeSecurity(sid_string);
  if (run->stop == nullptr || run->descriptor == nullptr) {
    return early("failed:" + std::to_string(GetLastError()));
  }

  std::string private_status = "notRequested";
  std::string openssh_status = "notRequested";
  std::string pageant_pipe_status = "notRequested";
  std::string pageant_window_status = "notRequested";
  HANDLE private_pipe = NoHandle();
  HANDLE openssh_pipe = NoHandle();
  HANDLE pageant_pipe = NoHandle();
  std::wstring pageant_pipe_name;
  DWORD error = 0;
  if (want_private) {
    private_pipe =
        CreatePipeInstance(private_name, true, run->descriptor, &error);
    private_status = private_pipe == NoHandle() ? StatusForError(error) : "started";
  }
  if (want_openssh) {
    openssh_pipe =
        CreatePipeInstance(kOpensshPipeName, true, run->descriptor, &error);
    openssh_status = openssh_pipe == NoHandle() ? StatusForError(error) : "started";
  }
  if (want_pageant_pipe) {
    // PuTTY's name (windows/utils/agent_named_pipe_name.c). A running PuTTY Pageant holds it, so the first-instance
    // create fails and the status is inUse.
    DWORD name_error = 0;
    if (PageantPipeName(&pageant_pipe_name, &name_error)) {
      pageant_pipe =
          CreatePipeInstance(pageant_pipe_name, true, run->descriptor, &error);
      pageant_pipe_status = pageant_pipe == NoHandle() ? StatusForError(error) : "started";
    } else {
      pageant_pipe_status = "failed:" + std::to_string(name_error);
    }
  }

  if (want_private && private_status != "started") {
    // The private pipe is the one Dart needs. Leave nothing half-started.
    if (openssh_pipe != NoHandle()) {
      CloseHandle(openssh_pipe);
    }
    if (pageant_pipe != NoHandle()) {
      CloseHandle(pageant_pipe);
      pageant_pipe_status = "notRequested";
    }
    flutter::EncodableMap reply = MakeStartReply(private_status, openssh_status,
                                                 service, ToUtf8(private_name),
                                                 pageant_pipe_status, pageant_window_status);
    state->last_start = reply;
    return reply;
  }

  // The window is started last, once the pipes are known to work, so a failure here leaves nothing behind. It runs its
  // own thread and reports through a promise; it does not touch the shared state until a request arrives.
  std::unique_ptr<PageantWindow> pageant_window;
  if (want_pageant_window) {
    pageant_window = PageantWindow::Start(
        [state](const std::vector<uint8_t>& frame) { return AskWindow(state, frame); },
        &pageant_window_status);
  }

  run->pageant = std::move(pageant_window);

  if (private_pipe != NoHandle()) {
    std::thread([state, run, private_name, private_pipe]() {
      AcceptLoop(state, run, private_name, private_pipe);
    }).detach();
  }
  if (openssh_pipe != NoHandle()) {
    std::thread([state, run, openssh_pipe]() {
      AcceptLoop(state, run, kOpensshPipeName, openssh_pipe);
    }).detach();
  }
  if (pageant_pipe != NoHandle()) {
    std::thread([state, run, pageant_pipe_name, pageant_pipe]() {
      AcceptLoop(state, run, pageant_pipe_name, pageant_pipe);
    }).detach();
  }

  if (private_pipe != NoHandle() || openssh_pipe != NoHandle() ||
      pageant_pipe != NoHandle() || run->pageant != nullptr) {
    state->run = run;
  }
  flutter::EncodableMap reply = MakeStartReply(private_status, openssh_status,
                                               service, ToUtf8(private_name),
                                               pageant_pipe_status, pageant_window_status);
  state->last_start = reply;
  return reply;
}

// Stops listening and asks every connection to close. Returns at once: the
// threads finish on their own.
void StopPipes(const std::shared_ptr<SshAgentPipesState>& state) {
  std::shared_ptr<Run> run;
  std::vector<std::shared_ptr<Connection>> connections;
  {
    std::lock_guard<std::mutex> lock(state->mu);
    run = std::move(state->run);
    state->run.reset();
    state->last_start = flutter::EncodableMap();
    for (const auto& entry : state->connections) {
      connections.push_back(entry.second);
    }
  }
  if (run != nullptr) {
    if (run->pageant != nullptr) {
      run->pageant->Stop();  // returns at once; its thread ends on its own
    }
    SetEvent(run->stop);
  }
  for (const auto& connection : connections) {
    RequestClose(connection.get());
  }
}

// The Dart reply to a frame. Dropped when the request already timed out, and
// when no request is waiting.
void SendReply(const std::shared_ptr<SshAgentPipesState>& state, int64_t id,
               std::vector<uint8_t> frame) {
  std::shared_ptr<Connection> c;
  {
    std::lock_guard<std::mutex> lock(state->mu);
    auto found = state->connections.find(id);
    if (found != state->connections.end()) {
      c = found->second;
    }
  }
  if (c == nullptr) {
    return;  // already gone
  }
  if (c->is_window) {
    {
      std::lock_guard<std::mutex> lock(c->mu);
      if (c->closing || c->window_has_reply) {
        return;
      }
      c->window_has_reply = true;
      c->window_reply.assign(frame.begin(), frame.end());
    }
    SetEvent(c->window_event);
    return;
  }
  {
    std::lock_guard<std::mutex> lock(c->mu);
    if (c->closing) {
      return;
    }
    if (c->abandoned > 0) {
      c->abandoned--;
      return;
    }
    if (c->deadlines.empty()) {
      return;
    }
    c->deadlines.pop_front();
    c->outgoing.push_back(std::vector<BYTE>(frame.begin(), frame.end()));
  }
  SetEvent(c->wake_event);
}

// Closes one connection from Dart. A connection that is already gone is fine.
void CloseFromDart(const std::shared_ptr<SshAgentPipesState>& state, int64_t id) {
  std::shared_ptr<Connection> c;
  {
    std::lock_guard<std::mutex> lock(state->mu);
    auto found = state->connections.find(id);
    if (found != state->connections.end()) {
      c = found->second;
    }
  }
  if (c != nullptr) {
    RequestClose(c.get());
  }
}

bool GetInt(const flutter::EncodableMap& map, const char* key, int64_t* out) {
  auto found = map.find(flutter::EncodableValue(key));
  if (found == map.end()) {
    return false;
  }
  if (const auto* value = std::get_if<int32_t>(&found->second)) {
    *out = *value;
    return true;
  }
  if (const auto* value = std::get_if<int64_t>(&found->second)) {
    *out = *value;
    return true;
  }
  return false;
}

bool GetBool(const flutter::EncodableMap& map, const char* key, bool* out) {
  auto found = map.find(flutter::EncodableValue(key));
  if (found == map.end()) {
    return false;
  }
  if (const auto* value = std::get_if<bool>(&found->second)) {
    *out = *value;
    return true;
  }
  return false;
}

bool GetString(const flutter::EncodableMap& map, const char* key,
               std::string* out) {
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

bool GetBytes(const flutter::EncodableMap& map, const char* key,
              std::vector<uint8_t>* out) {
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

SshAgentPipes::SshAgentPipes(flutter::BinaryMessenger* messenger, HWND window)
    : shared_(std::make_shared<SshAgentPipesState>()) {
  shared_->window = window;
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, kChannelName, &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) { HandleCall(call, std::move(result)); });
}

SshAgentPipes::~SshAgentPipes() {
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
  }
  StopPipes(shared_);
}

void SshAgentPipes::OnWindowMessage(UINT message) {
  if (message != kWakeMessage || !channel_) {
    return;
  }
  std::deque<PendingEvent> batch;
  {
    std::lock_guard<std::mutex> lock(shared_->events_mu);
    batch.swap(shared_->events);
  }
  for (PendingEvent& event : batch) {
    channel_->InvokeMethod(
        event.method,
        std::make_unique<flutter::EncodableValue>(std::move(event.args)));
  }
}

void SshAgentPipes::HandleCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
  const std::string& method = call.method_name();

  if (method == "start") {
    bool private_pipe = false;
    bool openssh_pipe = false;
    std::string suffix;
    if (args == nullptr ||
        !GetBool(*args, "privatePipe", &private_pipe) ||
        !GetBool(*args, "opensshPipe", &openssh_pipe) ||
        !GetString(*args, "suffix", &suffix)) {
      result->Error("INVALID_ARGUMENT", "start needs privatePipe, opensshPipe and suffix");
      return;
    }
    // Optional, off unless Dart asks (the settings default to off).
    bool pageant_pipe = false;
    bool pageant_window = false;
    GetBool(*args, "pageantPipe", &pageant_pipe);
    GetBool(*args, "pageantWindow", &pageant_window);
    result->Success(flutter::EncodableValue(
        StartPipes(shared_, private_pipe, openssh_pipe, pageant_pipe, pageant_window, suffix)));
    return;
  }
  if (method == "stop") {
    StopPipes(shared_);
    result->Success(flutter::EncodableValue());
    return;
  }
  if (method == "send") {
    int64_t id = 0;
    std::vector<uint8_t> bytes;
    if (args == nullptr || !GetInt(*args, "connection", &id) ||
        !GetBytes(*args, "bytes", &bytes)) {
      result->Error("INVALID_ARGUMENT", "send needs connection and bytes");
      return;
    }
    SendReply(shared_, id, std::move(bytes));
    result->Success(flutter::EncodableValue());
    return;
  }
  if (method == "close") {
    int64_t id = 0;
    if (args == nullptr || !GetInt(*args, "connection", &id)) {
      result->Error("INVALID_ARGUMENT", "close needs connection");
      return;
    }
    CloseFromDart(shared_, id);
    result->Success(flutter::EncodableValue());
    return;
  }
  result->NotImplemented();
}
