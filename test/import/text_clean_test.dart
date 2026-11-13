import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/mapping/text_clean.dart';

void main() {
  group('decodeHtmlEntities', () {
    test('decodes the named entities LastPass uses', () {
      expect(decodeHtmlEntities('Shop &amp; Save'), 'Shop & Save');
      expect(decodeHtmlEntities('&lt;b&gt;'), '<b>');
      expect(decodeHtmlEntities('say &quot;hi&quot;'), 'say "hi"');
      expect(decodeHtmlEntities('it&apos;s'), "it's");
    });

    test('decodes decimal and hex numeric references', () {
      expect(decodeHtmlEntities('&#39;'), "'");
      expect(decodeHtmlEntities('&#x27;'), "'");
      expect(decodeHtmlEntities('&#X41;&#66;'), 'AB');
      expect(decodeHtmlEntities('&#x1F600;'), '😀');
    });

    test('decodes one pass only', () {
      expect(decodeHtmlEntities('&amp;lt;'), '&lt;');
      expect(decodeHtmlEntities('&amp;amp;'), '&amp;');
    });

    test('leaves unknown and invalid references alone', () {
      expect(decodeHtmlEntities('&nbsp;'), '&nbsp;');
      expect(decodeHtmlEntities('&AMP;'), '&AMP;');
      expect(decodeHtmlEntities('&#xZZ;'), '&#xZZ;');
      expect(decodeHtmlEntities('&#1114112;'), '&#1114112;');
      expect(decodeHtmlEntities('&#55296;'), '&#55296;');
      expect(decodeHtmlEntities('&#99999999999999999999999;'), '&#99999999999999999999999;');
    });

    test('a lone ampersand stays', () {
      expect(decodeHtmlEntities('Tom & Jerry'), 'Tom & Jerry');
      expect(decodeHtmlEntities('&'), '&');
    });

    test('mixed text', () {
      expect(decodeHtmlEntities('Tom &amp; Jerry &lt;3 &#39;quoted&#39;'), "Tom & Jerry <3 'quoted'");
    });

    test('plain text is returned unchanged', () {
      const s = 'no entities here';
      expect(identical(decodeHtmlEntities(s), s), isTrue);
    });
  });

  group('hasHtmlEntities', () {
    test('true only when decoding changes the text', () {
      expect(hasHtmlEntities('Shop &amp; Save'), isTrue);
      expect(hasHtmlEntities('&amp;lt;'), isTrue);
      expect(hasHtmlEntities('&nbsp;'), isFalse);
      expect(hasHtmlEntities('Tom & Jerry'), isFalse);
      expect(hasHtmlEntities(''), isFalse);
    });
  });
}
