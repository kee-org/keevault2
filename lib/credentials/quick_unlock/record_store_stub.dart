import 'record_store.dart';

/// Used where neither dart:io nor the browser is available. Never reached in the app.
QuickUnlockRecordStore createQuickUnlockRecordStore() =>
    throw UnsupportedError('Quick unlock record storage is not available on this platform');
