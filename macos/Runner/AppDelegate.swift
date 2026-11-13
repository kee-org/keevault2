import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  // Cmd+Q, Quit in the menu or Dock, and logout, restart and shutdown all arrive here. They must go through the Dart close handling
  // (see AppLifecycle), which answers asynchronously: `.terminateLater` now, `NSApp.reply(toApplicationShouldTerminate:)` later.
  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if let lifecycle = AppLifecycle.shared {
      return lifecycle.shouldTerminate()
    }
    return super.applicationShouldTerminate(sender)
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
