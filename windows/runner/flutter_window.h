#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "os_biometric.h"
#include "os_lock.h"
#include "ssh_agent_pipes.h"
#include "secure_clipboard.h"
#include "win32_window.h"
#include "window_theme.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Native implementations of the platform channels that the Dart code uses.
  std::unique_ptr<SecureClipboardChannel> secure_clipboard_;
  std::unique_ptr<OsLockChannel> os_lock_;
  std::unique_ptr<OsBiometricChannel> os_biometric_;
  std::unique_ptr<WindowThemeChannel> window_theme_;
  std::unique_ptr<SshAgentPipes> ssh_agent_pipes_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
