import 'dart:async';

/// How often the session pings the extension (Kee Vault 1 used 5 s, `kprpc.ts` `setInterval(ping, 1000 * 5)`).
const Duration kprpcHeartbeatInterval = Duration(seconds: 5);

/// A broadcast heartbeat from a plain [Timer.periodic], started while somebody listens.
Stream<void> timerHeartbeat({Duration interval = kprpcHeartbeatInterval}) {
  Timer? timer;
  late final StreamController<void> controller;
  controller = StreamController<void>.broadcast(
    onListen: () => timer = Timer.periodic(interval, (_) => controller.add(null)),
    onCancel: () {
      timer?.cancel();
      timer = null;
    },
  );
  return controller.stream;
}
