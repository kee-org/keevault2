import 'app_store_io.dart' if (dart.library.js_interop) 'app_store_web.dart' as impl;
import 'vault_benchmark.dart';

/// The app's own vault storage for this platform (lib/storage), for the `flutter test` entry point. Files go to a
/// temporary directory on the VM.
Future<BenchStore> createAppStore() => impl.createAppStore();
