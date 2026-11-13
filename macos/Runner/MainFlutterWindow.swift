import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  // Kept alive for the life of the window because the channels only exist while referenced.
  private var secureClipboard: SecureClipboard?
  private var osLockEvents: OsLockEvents?
  private var appLifecycle: AppLifecycle?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    secureClipboard = SecureClipboard(messenger: flutterViewController.engine.binaryMessenger)
    osLockEvents = OsLockEvents(messenger: flutterViewController.engine.binaryMessenger)
    appLifecycle = AppLifecycle(messenger: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}

// MARK: - Platform channels used by the Dart code
// These live in this file (rather than separate files) so the Xcode project does not need new file references.

/// The com.keevault.keevault/secure_clipboard method channel. "copySensitive" places text on the pasteboard marked as
/// concealed (http://nspasteboard.org) so that clipboard managers and Universal Clipboard ignore it. The Dart side
/// clears the clipboard later.
final class SecureClipboard {
  static let channelName = "com.keevault.keevault/secure_clipboard"
  static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: SecureClipboard.channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "copySensitive" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let arguments = call.arguments as? [String: Any], let text = arguments["text"] as? String else {
        result(FlutterError(code: "INVALID_ARGUMENT", message: "Text cannot be null", details: nil))
        return
      }
      let pasteboard = NSPasteboard.general
      // Declare both types up front (this also clears the previous contents) so that the marker is certainly part of the item
      pasteboard.declareTypes([.string, SecureClipboard.concealedType], owner: nil)
      let wroteText = pasteboard.setString(text, forType: .string)
      // The marker's content does not matter, only that the type is present.
      pasteboard.setData(Data(), forType: SecureClipboard.concealedType)
      if wroteText {
        // false: macOS did not tell the user about the copy so the app should
        result(false)
      } else {
        result(FlutterError(code: "CLIPBOARD_FAILED", message: "Could not write to the pasteboard", details: nil))
      }
    }
  }
}

/// The com.keevault.keevault/os_lock event channel. Sends an event whenever the screen is locked, or this user's session stops
/// being the active one (fast user switching), so that the app can lock the vault too. Unlocking sends nothing: there is
/// nothing to undo.
///
/// The observers use `.deliverImmediately`. AppKit suspends an application's distributed notification centre while the
/// application is not active, and the default behaviour then holds the notification back until the application is active
/// again, which is long after the screen locked (the vault is almost always in the background at that moment).
final class OsLockEvents: NSObject, FlutterStreamHandler {
  static let channelName = "com.keevault.keevault/os_lock"
  private let channel: FlutterEventChannel
  private var sink: FlutterEventSink?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterEventChannel(name: OsLockEvents.channelName, binaryMessenger: messenger)
    super.init()
    channel.setStreamHandler(self)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    stopObserving()  // a second listener replaces the first instead of doubling the events
    sink = events
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(screenLocked), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil,
      suspensionBehavior: .deliverImmediately)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(screenLocked), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    stopObserving()
    sink = nil
    return nil
  }

  @objc private func screenLocked(_ notification: Notification) {
    // Both notification centres call on the main thread, which is where Flutter wants its events
    sink?(true)
  }

  private func stopObserving() {
    DistributedNotificationCenter.default().removeObserver(self)
    NSWorkspace.shared.notificationCenter.removeObserver(self)
  }

  deinit {
    stopObserving()
  }
}

/// The com.keevault.keevault/app_lifecycle method channel. Quitting from the menu (Cmd+Q), the Dock, or at logout, restart or
/// shutdown is a request to terminate the application, which does not close any window, so the Dart code's close handling (save,
/// lock, clear the clipboard, ask "Quit anyway?" if saving fails) would be skipped. So `applicationShouldTerminate` asks this
/// class, which answers `.terminateLater`, sends `quitRequested` to Dart and, when Dart answers true or false, calls
/// `NSApp.reply(toApplicationShouldTerminate:)` with that answer. Cancelling outright instead would abort the user's whole
/// logout ("Kee Vault cancelled logout").
///
/// Protocol (Dart to native): `ready` once the Dart side can handle a request; `quit` ends the application at once after the
/// window's close button was handled in Dart (the window close path, which does not come through `applicationShouldTerminate`
/// first). Native to Dart: `quitRequested`, answered with a bool (true: quit now, false: stay open).
///
/// A reply is sent exactly once per request, whatever happens: the answer from Dart, a channel error or an unexpected
/// answer (all treated as "stay open"), or the safety timeout. Until Dart has said `ready` termination is allowed straight away.
final class AppLifecycle {
  static let channelName = "com.keevault.keevault/app_lifecycle"
  /// If Dart has not answered after this long, reply "stay open" so that logout is never held up forever by a dialog nobody
  /// sees, and log it. A late "true" from Dart afterwards (the user finally chose "Quit and discard") still ends the application.
  static let answerTimeout: TimeInterval = 30
  static var shared: AppLifecycle?

  private let channel: FlutterMethodChannel
  private(set) var dartReady = false
  private(set) var terminationApproved = false
  private var replyPending = false
  private var timeout: DispatchWorkItem?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: AppLifecycle.channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "ready":
        self?.dartReady = true
        result(nil)
      case "quit":
        self?.terminationApproved = true
        result(nil)
        NSApp.terminate(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    AppLifecycle.shared = self
  }

  /// Called from `applicationShouldTerminate`.
  func shouldTerminate() -> NSApplication.TerminateReply {
    if !dartReady || terminationApproved { return .terminateNow }
    // Already asking (a second Cmd+Q, or logout while the dialog is open): the reply for the first request will be sent once.
    if replyPending { return .terminateLater }
    replyPending = true
    let work = DispatchWorkItem { [weak self] in
      NSLog("Kee Vault: no answer from the Dart quit handling after \(AppLifecycle.answerTimeout) s; staying open")
      self?.reply(false)
    }
    timeout = work
    DispatchQueue.main.asyncAfter(deadline: .now() + AppLifecycle.answerTimeout, execute: work)
    channel.invokeMethod("quitRequested", arguments: nil) { [weak self] answer in
      guard let self = self else { return }
      // Only a real `true` quits; an error, "not implemented" or anything else means stay open
      let allow = (answer as? Bool) == true
      if self.replyPending {
        self.reply(allow)
      } else if allow {
        // The timeout already said no, then the user chose to quit after all
        self.terminationApproved = true
        NSApp.terminate(nil)
      }
    }
    return .terminateLater
  }

  private func reply(_ allow: Bool) {
    guard replyPending else { return }
    replyPending = false
    timeout?.cancel()
    timeout = nil
    if allow { terminationApproved = true }
    NSApp.reply(toApplicationShouldTerminate: allow)
  }
}
