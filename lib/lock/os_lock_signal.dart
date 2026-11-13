import 'os_lock_signal_io.dart' if (dart.library.js_interop) 'os_lock_signal_web.dart' as impl;

/// Emits an event whenever the operating system locks the session or screen. Empty where the OS cannot tell us.
Stream<void> osLockSignal() => impl.osLockSignal();
