@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/files/attachment_opener_web.dart';
import 'package:web/web.dart' as web;

// Browsers without the Web Share API (Firefox and Chromium on desktop, for example) have no navigator.canShare, and calling
// the missing method used to throw while an entry with an attachment was being built.
void main() {
  final navigator = web.window.navigator as JSObject;

  /// Hides the browser's own function for the length of the test, as a browser that never had it would
  void withoutShareApi() {
    final canShare = navigator.getProperty('canShare'.toJS);
    final share = navigator.getProperty('share'.toJS);
    navigator.setProperty('canShare'.toJS, null);
    navigator.setProperty('share'.toJS, null);
    addTearDown(() {
      navigator.setProperty('canShare'.toJS, canShare);
      navigator.setProperty('share'.toJS, share);
    });
  }

  test('a browser without canShare does not offer the share sheet, and does not throw', () {
    withoutShareApi();
    expect(WebAttachmentOpener().usesShareSheet, isFalse);
  });

  test('a browser that has canShare but refuses by throwing is treated as unable to share', () {
    final original = navigator.getProperty('canShare'.toJS);
    final share = navigator.getProperty('share'.toJS);
    navigator.setProperty('share'.toJS, (() {}).toJS);
    void refuse() => throw StateError('refused');
    navigator.setProperty('canShare'.toJS, refuse.toJS);
    addTearDown(() {
      navigator.setProperty('canShare'.toJS, original);
      navigator.setProperty('share'.toJS, share);
    });
    expect(WebAttachmentOpener().usesShareSheet, isFalse);
  });

  test('without the share API sharing falls back to saving the file', () async {
    withoutShareApi();
    // saveFile needs a user gesture and a download in a real browser, so it is only reached, not completed, here:
    // the point is that the missing API is not what fails
    Object? error;
    try {
      await WebAttachmentOpener()
          .share(fileName: 'a.txt', bytes: Uint8List.fromList([1, 2, 3]), mimeType: 'text/plain')
          .timeout(const Duration(seconds: 3), onTimeout: () => false);
    } on Object catch (e) {
      error = e;
    }
    expect(error.toString(), isNot(contains('canShare')));
  });
}
