import 'package:web/web.dart' as web;

import '../logging/logger.dart';
import 'kv1_welcome.dart';

Kv1WelcomeRecordStore createKv1WelcomeRecordStore() => _BrowserWelcomeRecordStore();

class _BrowserWelcomeRecordStore implements Kv1WelcomeRecordStore {
  @override
  String? read() {
    try {
      return web.window.localStorage.getItem(kv1WelcomeRecordKey);
    } catch (e) {
      l.d('Could not read the Kee Vault 1 welcome record: $e');
      return null;
    }
  }

  @override
  void write(String json) {
    try {
      web.window.localStorage.setItem(kv1WelcomeRecordKey, json);
    } catch (e) {
      // Without the record the welcome may be shown again, which is harmless
      l.w('Could not store the Kee Vault 1 welcome record: $e');
    }
  }
}
