import 'heartbeat_timer.dart';

/// Native platforms have no hidden-tab throttling to work around, so a timer is enough.
Stream<void> createHeartbeat() => timerHeartbeat();
