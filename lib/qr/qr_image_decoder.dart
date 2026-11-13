import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';

/// Largest side that we try to decode at. Bigger photos (for example from a phone camera) are shrunk because the extra
/// resolution does not help a QR decoder and the pure Dart code gets slow.
const _maxSide = 1600;

/// Finds a QR code in an image file (PNG, JPEG, GIF, WebP, BMP, ...) and returns its text, or null if the image cannot
/// be read or contains no readable QR code. Pure Dart so it works on every platform.
String? decodeQrFromImageBytes(Uint8List bytes) {
  img.Image? image;
  try {
    image = img.decodeImage(bytes);
  } catch (_) {
    return null;
  }
  if (image == null) return null;
  if (image.width > _maxSide || image.height > _maxSide) {
    image = img.copyResize(
      image,
      width: image.width >= image.height ? _maxSide : null,
      height: image.height > image.width ? _maxSide : null,
      interpolation: img.Interpolation.average,
    );
  }
  final rgba = image.convert(numChannels: 4, format: img.Format.uint8);
  final pixels = Int32List(rgba.width * rgba.height);
  var i = 0;
  for (final p in rgba) {
    // A transparent pixel has no colour of its own, which would otherwise read as black
    final a = p.a.toInt();
    final r = a == 0 ? 255 : p.r.toInt();
    final g = a == 0 ? 255 : p.g.toInt();
    final b = a == 0 ? 255 : p.b.toInt();
    pixels[i++] = (0xff << 24) | (r << 16) | (g << 8) | b;
  }
  final source = RGBLuminanceSource(rgba.width, rgba.height, pixels);
  final reader = QRCodeReader();
  // A QR code photographed or screen-captured with an inverted palette is rare but cheap to try after the normal read.
  for (final bitmap in [BinaryBitmap(HybridBinarizer(source)), BinaryBitmap(GlobalHistogramBinarizer(source))]) {
    for (final hints in [DecodeHints(), DecodeHints()..put(DecodeHintType.tryHarder)]) {
      try {
        return reader.decode(bitmap, hints: hints).text;
      } on ReaderException {
        // try the next strategy
      }
    }
  }
  return null;
}
