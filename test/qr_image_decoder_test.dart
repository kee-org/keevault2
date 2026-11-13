import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:keevault/otpauth.dart';
import 'package:keevault/qr/qr_image_decoder.dart';
import 'package:zxing2/qrcode.dart';

const _uri =
    'otpauth://totp/Example:alice@example.com?secret=JBSWY3DPEHPK3PXP&issuer=Example&algorithm=SHA256&digits=8';

/// Renders [content] as a QR code image with [module] pixels per module and a quiet zone of 4 modules.
img.Image _qrImage(String content, {int module = 6, bool transparentBackground = false}) {
  final code = Encoder.encode(content, ErrorCorrectionLevel.m);
  final matrix = code.matrix!;
  final size = (matrix.width + 8) * module;
  final image = img.Image(width: size, height: size, numChannels: 4);
  img.fill(image, color: transparentBackground ? img.ColorRgba8(0, 0, 0, 0) : img.ColorRgba8(255, 255, 255, 255));
  for (var y = 0; y < matrix.height; y++) {
    for (var x = 0; x < matrix.width; x++) {
      if (matrix.get(x, y) == 1) {
        img.fillRect(
          image,
          x1: (x + 4) * module,
          y1: (y + 4) * module,
          x2: (x + 5) * module - 1,
          y2: (y + 5) * module - 1,
          color: img.ColorRgba8(0, 0, 0, 255),
        );
      }
    }
  }
  return image;
}

void main() {
  test('decodes a PNG QR code and the result is a valid otpauth URI', () {
    final text = decodeQrFromImageBytes(img.encodePng(_qrImage(_uri)));
    expect(text, _uri);
    final auth = OtpAuth.fromUri(Uri.parse(text!));
    expect(auth.digits, 8);
    expect(auth.period, 30);
  });

  test('decodes JPEG and BMP and GIF versions', () {
    final image = _qrImage(_uri, module: 8);
    expect(decodeQrFromImageBytes(img.encodeJpg(image, quality: 85)), _uri);
    expect(decodeQrFromImageBytes(img.encodeBmp(image)), _uri);
    expect(decodeQrFromImageBytes(img.encodeGif(image)), _uri);
  });

  test('decodes a QR code on a transparent background (for example a screenshot of an overlay)', () {
    expect(decodeQrFromImageBytes(img.encodePng(_qrImage(_uri, transparentBackground: true))), _uri);
  });

  test('decodes a plain base32 secret too', () {
    expect(decodeQrFromImageBytes(img.encodePng(_qrImage('JBSWY3DPEHPK3PXP'))), 'JBSWY3DPEHPK3PXP');
  });

  test('large images are shrunk first and still decode', () {
    final big = _qrImage(_uri, module: 40);
    expect(big.width, greaterThan(1600));
    expect(decodeQrFromImageBytes(img.encodePng(big)), _uri);
  });

  test('an image without a QR code gives null', () {
    final blank = img.Image(width: 300, height: 300);
    img.fill(blank, color: img.ColorRgb8(200, 30, 30));
    expect(decodeQrFromImageBytes(img.encodePng(blank)), isNull);
  });

  test('data that is not an image gives null rather than throwing', () {
    expect(decodeQrFromImageBytes(Uint8List.fromList([1, 2, 3, 4, 5])), isNull);
    expect(decodeQrFromImageBytes(Uint8List(0)), isNull);
  });
}
