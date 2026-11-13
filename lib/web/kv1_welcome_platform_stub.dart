import 'kv1_welcome.dart';

/// Where there is no browser, there is no Kee Vault 1 to welcome anyone from. Nothing is kept.
Kv1WelcomeRecordStore createKv1WelcomeRecordStore() => Kv1MemoryWelcomeRecordStore();
