#ifndef RUNNER_PORTAL_RELAY_H_
#define RUNNER_PORTAL_RELAY_H_

#include <flutter_linux/flutter_linux.h>

// Starts lib/kv_portal_relay (see portal_relay_main.cc) and makes GLib's shared session bus connection go through it, so
// that the portal answers this process although it is protected. Call before anything uses the session bus and before
// other threads exist. If the relay cannot be started, the app runs without it: file dialogs then report an error, and
// the desktop's dark mode, text size and clock format are not picked up. The protection is never lifted for them.
void portal_relay_start();

// Registers the com.keevault.keevault/portal_relay method channel. Its "address" method returns the relay's D-Bus
// address for the Dart code's own connections (lib/desktop/portal_relay.dart), or null when no relay is running.
void portal_relay_register(FlBinaryMessenger* messenger);

#endif  // RUNNER_PORTAL_RELAY_H_
