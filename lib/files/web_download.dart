import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Starts a browser download of [data]. Works offline because the bytes never leave the page. [clickDownload] exists so
/// that tests can observe the download without the browser saving a file.
void downloadBytes(
  Uint8List data,
  String fileName,
  String mimeType, {
  void Function(String url, String fileName)? clickDownload,
}) {
  final blob = web.Blob([data.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  if (clickDownload != null) {
    clickDownload(url, fileName);
  } else {
    final anchor = web.document.createElement('a') as web.HTMLAnchorElement
      ..href = url
      ..download = fileName
      ..style.display = 'none';
    web.document.body!.append(anchor);
    anchor.click();
    anchor.remove();
  }
  // Some browsers read the URL asynchronously after the click so it is not revoked straight away.
  Timer(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
}
