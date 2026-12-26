// File dialogs for the protected Linux app: see portal_relay_io.dart. Does nothing on other platforms.

import 'portal_relay_stub.dart' if (dart.library.io) 'portal_relay_io.dart' as impl;

/// Makes file dialogs work while the process is protected. Call once, before the first file dialog can open.
Future<void> usePortalRelay() => impl.usePortalRelay();
