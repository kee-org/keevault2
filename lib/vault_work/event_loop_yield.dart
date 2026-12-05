import 'event_loop_yield_io.dart' if (dart.library.js_interop) 'event_loop_yield_web.dart' as impl;

/// Lets the event loop run (draw a frame, handle input) and then continues as soon as it can
Future<void> yieldToEventLoop() => impl.yieldToEventLoop();
