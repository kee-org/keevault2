/// Turns a customer support message body into plain text with tappable links.
///
/// The support platform sends bodies that may contain a few HTML tags (`div`, `br`) and entities. The app
/// never renders HTML: the body is decoded to text, and anything with other markup is reported as
/// unavailable so the UI can point the user at the forum instead.
library;

/// Converts a `<br>`, `<br/>` or `<br />` tag (any case) to a newline.
final _brPattern = RegExp(r'<br(\s*/)?>', caseSensitive: false);

/// Removes `<div>` and `</div>` (any case), as Kee Vault 1 did.
final _divPattern = RegExp(r'</?div>', caseSensitive: false);

/// Named entities, or a numeric `&#NNN;` / `&#xHH;` reference. Matched in one pass so that `&amp;lt;` becomes
/// `&lt;` and not `<`.
final _entityPattern = RegExp(r'&(?:(amp|lt|gt|quot|apos|nbsp)|#([0-9]+)|#[xX]([0-9a-fA-F]+));');

/// Same as Kee Vault 1's pattern. Only http and https links are recognised.
final _urlPattern = RegExp(r'\bhttps?://[-A-Z0-9+&@#/%?=~_|!:,.;]*[-A-Z0-9+&@#/%=~_|]', caseSensitive: false);

const _namedEntities = <String, String>{'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' '};

/// A piece of a message body: either plain text or a link.
sealed class MessageSegment {
  const MessageSegment(this.text);

  final String text;
}

/// Plain text, shown as is.
class TextSegment extends MessageSegment {
  const TextSegment(super.text);
}

/// An http or https URL, shown as a tappable link.
class LinkSegment extends MessageSegment {
  const LinkSegment(super.text);

  Uri get uri => Uri.parse(text);
}

/// A support message body ready for display.
class FormattedMessageBody {
  const FormattedMessageBody._(this.segments, this.unavailable);

  /// Parses [raw] into segments. Empty when [unavailable].
  final List<MessageSegment> segments;

  /// True when the body contained markup other than div and br, so the UI shows a "can't display, use the
  /// forum" text instead.
  final bool unavailable;

  String get plainText => segments.map((segment) => segment.text).join();

  factory FormattedMessageBody.parse(String raw) {
    var text = raw.replaceAll(_divPattern, '').replaceAll(_brPattern, '\n');
    if (text.contains('<') || text.contains('>')) {
      return const FormattedMessageBody._([], true);
    }
    text = _decodeEntities(text).trimRight();
    return FormattedMessageBody._(_splitLinks(text), false);
  }
}

String _decodeEntities(String text) => text.replaceAllMapped(_entityPattern, (match) {
  final name = match.group(1);
  if (name != null) {
    return _namedEntities[name]!;
  }
  final decimal = match.group(2);
  final codePoint = decimal != null ? int.tryParse(decimal) : int.tryParse(match.group(3)!, radix: 16);
  if (codePoint == null || !_isValidCodePoint(codePoint)) {
    return match.group(0)!;
  }
  return String.fromCharCodes([codePoint]);
});

bool _isValidCodePoint(int codePoint) =>
    codePoint > 0 && codePoint <= 0x10FFFF && !(codePoint >= 0xD800 && codePoint <= 0xDFFF);

List<MessageSegment> _splitLinks(String text) {
  final segments = <MessageSegment>[];
  var last = 0;
  for (final match in _urlPattern.allMatches(text)) {
    if (match.start > last) {
      segments.add(TextSegment(text.substring(last, match.start)));
    }
    segments.add(LinkSegment(match.group(0)!));
    last = match.end;
  }
  if (last < text.length) {
    segments.add(TextSegment(text.substring(last)));
  }
  return segments;
}
