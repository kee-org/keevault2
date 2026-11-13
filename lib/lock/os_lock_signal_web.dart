/// Browsers cannot tell a page that the OS was locked (the Idle Detection API is Chromium-only and needs a permission)
Stream<void> osLockSignal() => const Stream<void>.empty();
