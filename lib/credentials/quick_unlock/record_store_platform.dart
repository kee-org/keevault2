// The record store for this platform: IndexedDB on the web, a file on desktop (see record_store.dart).

import 'record_store.dart';
import 'record_store_stub.dart'
    if (dart.library.js_interop) 'record_store_web.dart'
    if (dart.library.io) 'record_store_io.dart'
    as impl;

QuickUnlockRecordStore createQuickUnlockRecordStore() => impl.createQuickUnlockRecordStore();
