import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:logger/logger.dart';
import 'package:logging/logging.dart' as logging;

import 'kee_log_printer.dart';
import 'log_buffer.dart';

/// Android's logcat cuts a single `print` at roughly 1 KB, which loses the end of a long message and most of a stack
/// trace. Splitting into one `print` per line (and wrapping very long lines) keeps every part of the record visible.
@visibleForTesting
Iterable<String> splitForConsole(String record, {int maxLineLength = 800}) sync* {
  for (final line in record.split('\n')) {
    if (line.length <= maxLineLength) {
      yield line;
      continue;
    }
    for (var i = 0; i < line.length; i += maxLineLength) {
      yield line.substring(i, i + maxLineLength < line.length ? i + maxLineLength : line.length);
    }
  }
}

class KeeVaultLogOutput extends LogOutput {
  @override
  void output(OutputEvent event) {
    // Avoid printing to console in production (UI console / share feature can be used instead)
    assert(() {
      for (final line in event.lines.expand(splitForConsole)) {
        // ignore: avoid_print
        print(line);
      }
      return true;
    }());
  }
}

Logger getLogger() {
  // Maybe output to a file in future? Need to work out where to safely log it,
  // and refactor log startup to be async and ensure writing from multiple
  // isolates doesn't corrupt the log file or crash.
  final lg = Logger(
    printer: KeeLogPrinter(printTime: true, colors: false),
    output: KeeVaultLogOutput(),
    filter: ProductionFilter(),
  );
  LogBuffer.init(bufferSize: 10000);
  return lg;
}

final l = getLogger();

void recordLibraryLogs() {
  logging.Logger.root.level = logging.Level.FINEST;
  logging.Logger.root.onRecord.listen((record) {
    final message = '${record.loggerName}: ${record.message}';
    if (record.level == logging.Level.SHOUT) {
      l.f(message);
    } else if (record.level == logging.Level.SEVERE) {
      l.e(message);
    } else if (record.level == logging.Level.WARNING) {
      l.w(message);
    } else if (record.level == logging.Level.CONFIG || record.level == logging.Level.INFO) {
      l.i(message);
    } else if (record.level == logging.Level.FINE) {
      l.d(message);
    } else {
      l.t(message);
    }
  });
}
