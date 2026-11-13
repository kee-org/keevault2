import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/support/message_body.dart';

void main() {
  group('FormattedMessageBody.parse', () {
    test('plain text is one text segment', () {
      final body = FormattedMessageBody.parse('Hello there');
      expect(body.unavailable, isFalse);
      expect(body.segments.length, 1);
      expect(body.segments.single, isA<TextSegment>());
      expect(body.plainText, 'Hello there');
    });

    test('br variants become newlines', () {
      expect(FormattedMessageBody.parse('a<br>b').plainText, 'a\nb');
      expect(FormattedMessageBody.parse('a<br/>b').plainText, 'a\nb');
      expect(FormattedMessageBody.parse('a<br />b').plainText, 'a\nb');
      expect(FormattedMessageBody.parse('a<BR>b').plainText, 'a\nb');
    });

    test('div tags are removed without adding newlines', () {
      final body = FormattedMessageBody.parse('<div>one</div><div>two</div>');
      expect(body.unavailable, isFalse);
      expect(body.plainText, 'onetwo');
      expect(FormattedMessageBody.parse('<DIV>x</DIV>').plainText, 'x');
    });

    test('other tags make the body unavailable', () {
      for (final raw in ['<b>bold</b>', '<script>alert(1)</script>', '<a href="https://x.com">x</a>', 'a > b']) {
        final body = FormattedMessageBody.parse(raw);
        expect(body.unavailable, isTrue, reason: raw);
        expect(body.segments, isEmpty, reason: raw);
        expect(body.plainText, '', reason: raw);
      }
    });

    test('a stray less-than sign makes the body unavailable', () {
      expect(FormattedMessageBody.parse('1 < 2').unavailable, isTrue);
    });

    test('entities that decode to angle brackets stay visible text', () {
      final body = FormattedMessageBody.parse('&lt;script&gt;');
      expect(body.unavailable, isFalse);
      expect(body.plainText, '<script>');
    });

    test('named entities are decoded', () {
      expect(
        FormattedMessageBody.parse('&amp; &quot;q&quot; &#39;s&#39; &apos;a&apos;').plainText,
        '& "q" \'s\' \'a\'',
      );
      expect(FormattedMessageBody.parse('a&nbsp;b').plainText, 'a b');
    });

    test('amp is decoded in a single pass', () {
      expect(FormattedMessageBody.parse('&amp;lt;').plainText, '&lt;');
      expect(FormattedMessageBody.parse('&amp;amp;').plainText, '&amp;');
    });

    test('numeric entities are decoded in decimal and hex', () {
      expect(FormattedMessageBody.parse('&#x41;').plainText, 'A');
      expect(FormattedMessageBody.parse('&#65;').plainText, 'A');
      expect(FormattedMessageBody.parse('&#X41;').plainText, 'A');
      expect(FormattedMessageBody.parse('&#x1F600;').plainText, '\u{1F600}');
    });

    test('invalid numeric entities are left as they are', () {
      expect(FormattedMessageBody.parse('&#0;').plainText, '&#0;');
      expect(FormattedMessageBody.parse('&#xD800;').plainText, '&#xD800;');
      expect(FormattedMessageBody.parse('&#x110000;').plainText, '&#x110000;');
    });

    test('trailing whitespace and newlines are trimmed', () {
      expect(FormattedMessageBody.parse('text<br><br>  \n').plainText, 'text');
      expect(FormattedMessageBody.parse('  leading kept  ').plainText, '  leading kept');
    });

    test('empty string has no segments and is not unavailable', () {
      final body = FormattedMessageBody.parse('');
      expect(body.unavailable, isFalse);
      expect(body.segments, isEmpty);
      expect(body.plainText, '');
    });

    test('URL in the middle is split out as a link', () {
      final body = FormattedMessageBody.parse('See https://kee.pm/docs for more');
      expect(body.segments.length, 3);
      expect(body.segments[0].text, 'See ');
      expect(body.segments[1], isA<LinkSegment>());
      expect(body.segments[1].text, 'https://kee.pm/docs');
      expect((body.segments[1] as LinkSegment).uri, Uri.parse('https://kee.pm/docs'));
      expect(body.segments[2].text, ' for more');
      expect(body.plainText, 'See https://kee.pm/docs for more');
    });

    test('URL at the start has no leading empty segment', () {
      final body = FormattedMessageBody.parse('http://a.com/x is here');
      expect(body.segments.first, isA<LinkSegment>());
      expect(body.segments.first.text, 'http://a.com/x');
      expect(body.segments.length, 2);
    });

    test('URL at the end has no trailing empty segment', () {
      final body = FormattedMessageBody.parse('go to https://a.com/x');
      expect(body.segments.length, 2);
      expect(body.segments.last, isA<LinkSegment>());
    });

    test('trailing punctuation is not part of the link', () {
      final period = FormattedMessageBody.parse('Visit https://a.com/x.');
      expect(period.segments.last, isA<TextSegment>());
      expect(period.segments.last.text, '.');
      expect(period.segments[1].text, 'https://a.com/x');

      final comma = FormattedMessageBody.parse('https://a.com/x, and more');
      expect(comma.segments.first.text, 'https://a.com/x');
      expect(comma.segments[1].text, ', and more');
    });

    test('multiple URLs are each a link', () {
      final body = FormattedMessageBody.parse('a https://one.com and HTTP://two.com/y?q=1&amp;r=2 b');
      final links = body.segments.whereType<LinkSegment>().map((s) => s.text).toList();
      expect(links, ['https://one.com', 'HTTP://two.com/y?q=1&r=2']);
    });

    test('ftp URLs are not linked', () {
      final body = FormattedMessageBody.parse('ftp://files.example.com/x');
      expect(body.segments.whereType<LinkSegment>(), isEmpty);
      expect(body.plainText, 'ftp://files.example.com/x');
    });

    test('adjacent text is kept in one segment', () {
      final body = FormattedMessageBody.parse('one<br>two three');
      expect(body.segments.length, 1);
      expect(body.plainText, 'one\ntwo three');
    });
  });
}
