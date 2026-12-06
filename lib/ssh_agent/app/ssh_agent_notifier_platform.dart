// The platform split of the SSH agent's notifier. Import this file; it picks the io or the stub implementation.
export 'ssh_agent_notifier_stub.dart' if (dart.library.io) 'ssh_agent_notifier_io.dart';
