import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/logging/logger.dart';

void main() {
  test('every line of a multi-line record is output separately, in order', () {
    expect(splitForConsole('[F] message | STACK: \n#0   a\n#1   b').toList(), ['[F] message | STACK: ', '#0   a', '#1   b']);
  });

  test('a very long line is wrapped so no printed piece can be cut off by logcat', () {
    final long = 'x' * 1900;
    final pieces = splitForConsole('head\n$long\ntail').toList();
    expect(pieces.first, 'head');
    expect(pieces.last, 'tail');
    expect(pieces.skip(1).take(3).map((p) => p.length), [800, 800, 300]);
    expect(pieces.skip(1).take(3).join(), long);
  });
}
