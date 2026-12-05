import 'dart:async';
import 'dart:collection';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// A message to ourselves is a new task, as a timer is, but browsers delay timers that keep scheduling each other by at
/// least 4 ms each: a quarter of a slice of work, lost every time
final _channel = () {
  final channel = web.MessageChannel();
  channel.port1.onmessage = ((web.MessageEvent _) {
    if (_waiting.isNotEmpty) _waiting.removeFirst().complete();
  }).toJS;
  return channel;
}();

final _waiting = Queue<Completer<void>>();

Future<void> yieldToEventLoop() {
  final completer = Completer<void>();
  _waiting.add(completer);
  _channel.port2.postMessage(null);
  return completer.future;
}
