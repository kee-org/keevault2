import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/mapping/notes_kv.dart';

/// `key=value` strings, because [MapEntry] has no value equality.
List<String> _pairs(NoteKv n) => [for (final e in n.pairs) '${e.key}=${e.value}'];

void main() {
  // The strings below are copied from the extra column of test/fixtures/import/lastpass/lastpass_export.csv.
  const creditCard =
      'NoteType:Credit Card\n'
      'Language:en-US\n'
      'Name on Card:Alice Example\n'
      'Type:Visa\n'
      'Number:4111111111111111\n'
      'Security Code:123\n'
      'Start Date:January,2023\n'
      'Expiration Date:December,2027\n'
      'Notes:Card notes line one\n'
      'Card notes line two';

  const server =
      'NoteType:Server\n'
      'Language:en-US\n'
      'Hostname:server.example.com\n'
      'Username:root\n'
      'Password:server-root-pw\n'
      'Notes:';

  const plainNote = 'Wifi password is in the cupboard\nSecond line of the note';

  group('parseNoteKv', () {
    test('a LastPass Credit Card block gives the type, pairs in order and the notes tail', () {
      final n = parseNoteKv(creditCard);

      expect(n.noteType, 'Credit Card');
      expect(n.pairs.map((e) => e.key).toList(), [
        'Name on Card',
        'Type',
        'Number',
        'Security Code',
        'Start Date',
        'Expiration Date',
      ]);
      expect(n.pairs.map((e) => e.value).toList(), [
        'Alice Example',
        'Visa',
        '4111111111111111',
        '123',
        'January,2023',
        'December,2027',
      ]);
      expect(n.notes, 'Card notes line one\nCard notes line two');
    });

    test('a LastPass Server block drops Language and gives empty notes for an empty Notes: line', () {
      final n = parseNoteKv(server);

      expect(n.noteType, 'Server');
      expect(_pairs(n), ['Hostname=server.example.com', 'Username=root', 'Password=server-root-pw']);
      expect(n.notes, '');
    });

    test('a note without NoteType is returned whole as notes', () {
      final n = parseNoteKv(plainNote);

      expect(n.noteType, isNull);
      expect(n.pairs, isEmpty);
      expect(n.notes, plainNote);
    });

    test('an empty note has no type and no notes', () {
      final n = parseNoteKv('');
      expect(n.noteType, isNull);
      expect(n.notes, '');
    });

    test('a multi-line Notes: tail keeps colons, blank lines and later lines verbatim', () {
      const text =
          'NoteType:Bank Account\n'
          'Bank:Example\n'
          'Notes:First line: with a colon\n'
          'second line\n'
          '\n'
          'fourth line';
      final n = parseNoteKv(text);

      expect(_pairs(n), ['Bank=Example']);
      expect(n.notes, 'First line: with a colon\nsecond line\n\nfourth line');
    });

    test('values may contain colons and are split on the first colon only', () {
      const text =
          'NoteType:Server\n'
          'Hostname:server.example.com:2222\n'
          'Time:10:30:00\n'
          'Url:https://example.com/a:b\n';
      final n = parseNoteKv(text);

      expect(_pairs(n), ['Hostname=server.example.com:2222', 'Time=10:30:00', 'Url=https://example.com/a:b']);
    });

    test('CRLF line endings are normalised', () {
      final n = parseNoteKv('NoteType:Server\r\nHostname:a.example.com\r\nNotes:x\r\ny');

      expect(_pairs(n), ['Hostname=a.example.com']);
      expect(n.notes, 'x\ny');
    });

    test('a line without a colon continues the previous value', () {
      const text =
          'NoteType:Wi-Fi Password\n'
          'Key:line one\n'
          'continued line\n'
          'Other:value';
      final n = parseNoteKv(text);

      expect(_pairs(n), ['Key=line one\ncontinued line', 'Other=value']);
    });

    test('a line without a colon and no previous pair is ignored', () {
      final n = parseNoteKv('NoteType:Server\nno colon here\nA:1');

      expect(_pairs(n), ['A=1']);
    });

    test('a line without a colon after Language is dropped rather than attached to it', () {
      final n = parseNoteKv('NoteType:Server\nLanguage:en-US\norphan line\nA:1');

      expect(_pairs(n), ['A=1']);
    });

    test('empty values are kept for the caller to filter', () {
      final n = parseNoteKv('NoteType:Server\nUsername:\nHostname:h.example.com');

      expect(_pairs(n), ['Username=', 'Hostname=h.example.com']);
    });

    test('a NoteType line only gives the type and nothing else', () {
      final n = parseNoteKv('NoteType:SSH Key');

      expect(n.noteType, 'SSH Key');
      expect(n.pairs, isEmpty);
      expect(n.notes, '');
    });
  });
}
