import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/files/attachment_opener.dart';

void main() {
  group('safeTemporaryFileName', () {
    test('ordinary names are unchanged', () {
      expect(safeTemporaryFileName('report.pdf'), 'report.pdf');
      expect(safeTemporaryFileName('my file (1).txt'), 'my file (1).txt');
      expect(safeTemporaryFileName('ünïcode.txt'), 'ünïcode.txt');
    });

    test('directory components are discarded', () {
      expect(safeTemporaryFileName('../../etc/passwd'), 'passwd');
      expect(safeTemporaryFileName(r'..\..\Windows\win.ini'), 'win.ini');
      expect(safeTemporaryFileName('/abs/path/file.txt'), 'file.txt');
    });

    test('characters that are invalid on Windows are replaced', () {
      expect(safeTemporaryFileName('a<b>c:d"e|f?g*h.txt'), 'a_b_c_d_e_f_g_h.txt');
      expect(safeTemporaryFileName('tab\there\n.txt'), 'tab_here_.txt');
    });

    test('empty, dot-only and reserved names get a safe replacement', () {
      expect(safeTemporaryFileName(''), 'attachment');
      expect(safeTemporaryFileName('..'), 'attachment');
      expect(safeTemporaryFileName('...  '), 'attachment');
      expect(safeTemporaryFileName('CON'), 'attachment_CON');
      expect(safeTemporaryFileName('nul.txt'), 'attachment_nul.txt');
      expect(safeTemporaryFileName('.hidden'), 'hidden');
    });

    test('very long names are shortened but keep the extension', () {
      final result = safeTemporaryFileName('${'a' * 500}.txt');
      expect(result.length, 120);
      expect(result.endsWith('.txt'), isTrue);
    });
  });
}
