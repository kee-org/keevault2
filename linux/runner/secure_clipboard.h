#ifndef RUNNER_SECURE_CLIPBOARD_H_
#define RUNNER_SECURE_CLIPBOARD_H_

#include <flutter_linux/flutter_linux.h>

// Registers the com.keevault.keevault/secure_clipboard method channel. Its
// "copySensitive" method puts text on the clipboard with the
// x-kde-passwordManagerHint=secret hint so that clipboard managers (such as
// KDE's Klipper) do not record it. The Dart side clears the clipboard later.
void secure_clipboard_register(FlBinaryMessenger* messenger);

#endif  // RUNNER_SECURE_CLIPBOARD_H_
