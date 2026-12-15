import Flutter
import UIKit
import UniformTypeIdentifiers

/// The `com.keevault.keevault/secure_clipboard` channel used by `KeeClipboard` (lib/kee_clipboard.dart).
///
/// A copied secret is kept on this device (not Universal Clipboard) and, if the user chose a delay, iOS removes it
/// itself when that time ends, even while Kee Vault is suspended. Nothing here ever reads the pasteboard's contents,
/// which would show the "pasted from" banner: whether it still holds our secret is told by its change count.
final class SecureClipboardChannel {
    private static let channelName = "com.keevault.keevault/secure_clipboard"

    /// The pasteboard's change count just after our last sensitive copy, or nil if there is nothing of ours to clear.
    private var ourChangeCount: Int?
    private var channel: FlutterMethodChannel?

    func register(messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: SecureClipboardChannel.channelName, binaryMessenger: messenger)
        channel.setMethodCallHandler { [weak self] call, result in
            guard let self = self else {
                result(FlutterMethodNotImplemented)
                return
            }
            switch call.method {
            case "copySensitive":
                guard let args = call.arguments as? [String: Any], let text = args["text"] as? String else {
                    result(FlutterError(code: "INVALID_ARGUMENT", message: "Text cannot be null", details: nil))
                    return
                }
                let seconds = (args["expireAfterSeconds"] as? NSNumber)?.intValue ?? 0
                self.copySensitive(text, expireAfterSeconds: seconds)
                // iOS shows no confirmation of its own when something is copied
                result(false)
            case "clearIfUnchanged":
                result(self.clearIfUnchanged())
            case "clear":
                UIPasteboard.general.items = []
                self.ourChangeCount = nil
                result(nil)
            default:
                result(FlutterMethodNotImplemented)
            }
        }
        self.channel = channel
    }

    private func copySensitive(_ text: String, expireAfterSeconds: Int) {
        var options: [UIPasteboard.OptionsKey: Any] = [.localOnly: true]
        if expireAfterSeconds > 0 {
            options[.expirationDate] = Date().addingTimeInterval(TimeInterval(expireAfterSeconds))
        }
        let pasteboard = UIPasteboard.general
        pasteboard.setItems([[UTType.utf8PlainText.identifier: text]], options: options)
        ourChangeCount = pasteboard.changeCount
    }

    /// Clears the pasteboard only if nothing has been copied since our secret. If iOS has already removed it as
    /// expired, emptying the pasteboard again does no harm. Returns whether it cleared.
    private func clearIfUnchanged() -> Bool {
        guard let expected = ourChangeCount else { return false }
        ourChangeCount = nil
        let pasteboard = UIPasteboard.general
        guard pasteboard.changeCount == expected else { return false }
        pasteboard.items = []
        return true
    }
}
