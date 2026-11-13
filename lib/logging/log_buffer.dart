import 'dart:collection';

import 'package:logger/logger.dart';

/// Keeps the most recent log output for the in-app log console and the share/export feature.
///
/// This is separate from the console screen (`log_console.dart`) so that the logger, which every part of the app uses,
/// does not depend on that screen and the web build can load the screen lazily.
class LogBuffer {
  LogBuffer._();

  static final ListQueue<OutputEvent> events = ListQueue();
  static int size = 20;
  static bool initialized = false;

  static void init({int bufferSize = 20}) {
    if (initialized) return;

    size = bufferSize;
    initialized = true;

    Logger.addOutputListener((event) {
      if (events.length == bufferSize) {
        events.removeFirst();
      }
      events.add(event);
    });
  }
}
