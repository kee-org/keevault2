// UNVERIFIED: written on Linux, not yet built on Windows

#ifndef RUNNER_PAGEANT_WINDOW_H_
#define RUNNER_PAGEANT_WINDOW_H_

#include <windows.h>

#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <vector>

// Sends one SSH agent frame (4-byte length prefix included) to Dart and returns Dart's reply frame. Returns a FAILURE
// frame (00 00 00 01 05) when Dart does not answer within 60 s or the connection is closed. Called on the Pageant
// window's own thread, which is the only thread that waits.
using PageantAsk = std::function<std::vector<uint8_t>(const std::vector<uint8_t>& frame)>;

// The user name as PuTTY builds it (windows/utils/get_username.c): GetUserNameExA(NameUserPrincipal), truncated at the
// first '@', falling back to GetUserNameA. Returns false when neither works.
bool PageantUserName(std::string* user);

// The Pageant named pipe, \\.\pipe\pageant.<user>.<sha256 hex>, computed as PuTTY does (windows/utils/
// agent_named_pipe_name.c and capi_obfuscate_string in windows/utils/cryptoapi.c). Returns false with [error] set when
// the user name or the hash cannot be computed.
bool PageantPipeName(std::wstring* name, DWORD* error);

// The Pageant WM_COPYDATA window: a hidden top-level window with class and title "Pageant", served on its own thread
// with its own message loop. Requests come as WM_COPYDATA with dwData 0x804e50ba and the name of a file mapping
// (windows/pageant.c, wm_copydata_WndProc and answer_filemapping_message).
class PageantWindow {
 public:
  // Creates the window and registers it under Local\pageant-mutex.<user>. [status] is set to started, inUse (a Pageant
  // window or the mutex is already taken) or failed:<win32 error>. Returns null unless the status is started. Waits at
  // most a few seconds for the window thread to report.
  static std::unique_ptr<PageantWindow> Start(PageantAsk ask, std::string* status);

  // Asks the window to close. Returns at once; the thread ends on its own.
  void Stop();

  ~PageantWindow();

  PageantWindow(const PageantWindow&) = delete;
  PageantWindow& operator=(const PageantWindow&) = delete;

 private:
  PageantWindow() = default;

  // Defined in pageant_window.cpp.
  std::shared_ptr<struct PageantShared> shared_;
};

#endif  // RUNNER_PAGEANT_WINDOW_H_
