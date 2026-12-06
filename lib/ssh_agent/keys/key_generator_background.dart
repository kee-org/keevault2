// Runs [generateSshKey] off the UI isolate where the platform allows it. Native platforms use an isolate
// (key_generator_background_io.dart); the web has no isolates for this, so the stub runs the generator on the event loop.
export 'key_generator_background_stub.dart' if (dart.library.io) 'key_generator_background_io.dart';
