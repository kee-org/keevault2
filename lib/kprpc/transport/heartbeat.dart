/// The heartbeat that drives the extension pings (plan K2 step 2): a broadcast stream that ticks every
/// [kprpcHeartbeatInterval] while it has a listener. On the web it is a dedicated Worker, which browsers do not throttle
/// in hidden tabs; elsewhere a timer.
library;

import 'heartbeat_stub.dart' if (dart.library.js_interop) 'heartbeat_web.dart' as impl;

export 'heartbeat_timer.dart' show kprpcHeartbeatInterval;

/// A broadcast stream of heartbeat ticks. Subscribe while the session is connected and cancel to stop.
Stream<void> createHeartbeat() => impl.createHeartbeat();
