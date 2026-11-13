import 'package:web/web.dart' as web;

import '../logging/logger.dart';
import 'returning_visitor_flag.dart' show returningVisitorKey;

void setReturningVisitor(bool returning) {
  try {
    if (returning) {
      web.window.localStorage.setItem(returningVisitorKey, '1');
    } else {
      web.window.localStorage.removeItem(returningVisitorKey);
    }
  } catch (e) {
    // Storage can be blocked; the page then shows the first-visit content each time, which still works
    l.d('Could not record the returning visitor flag: $e');
  }
}
