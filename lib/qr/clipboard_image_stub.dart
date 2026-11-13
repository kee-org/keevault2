import 'dart:typed_data';

/// Flutter cannot read images from the desktop or mobile clipboards without a plugin, so only the browser can.
bool get canReadClipboardImage => false;

Future<Uint8List?> readClipboardImage() async => null;
