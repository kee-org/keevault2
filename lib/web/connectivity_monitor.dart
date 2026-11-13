import 'package:flutter/foundation.dart';

import 'browser_online.dart';
import 'browser_platform.dart';

/// Whether sync is currently impossible, as far as we can tell: the browser says it is offline, or the last request to
/// the service failed to connect. Used to tell the user that their changes are saved on this device and will be synced
/// when the connection returns (spec 8.6.4).
class ConnectivityMonitor extends ChangeNotifier {
  ConnectivityMonitor._({bool? initiallyOnline}) : _browserOffline = initiallyOnline == false;

  static final ConnectivityMonitor instance = ConnectivityMonitor._(initiallyOnline: browserIsOnline);

  @visibleForTesting
  factory ConnectivityMonitor.forTesting({bool? initiallyOnline}) =>
      ConnectivityMonitor._(initiallyOnline: initiallyOnline);

  bool _browserOffline;
  bool _lastRequestFailed = false;

  bool get isOffline => _browserOffline || _lastRequestFailed;

  /// Listens for the browser's online and offline events. [onBackOnline] runs when the connection returns.
  void start({void Function()? onBackOnline}) {
    browserOnlineChanges.listen((online) {
      _browserOffline = !online;
      if (online) _lastRequestFailed = false;
      notifyListeners();
      if (online) onBackOnline?.call();
    });
  }

  /// A request could not reach the service
  void noteTransportFailure() {
    if (_lastRequestFailed) return;
    _lastRequestFailed = true;
    notifyListeners();
  }

  /// A request to the service worked
  void noteSuccess() {
    if (!_lastRequestFailed) return;
    _lastRequestFailed = false;
    notifyListeners();
  }

  @visibleForTesting
  void setBrowserOffline(bool offline) {
    _browserOffline = offline;
    notifyListeners();
  }
}
