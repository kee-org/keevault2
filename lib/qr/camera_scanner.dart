import 'package:flutter/widgets.dart';

import 'camera_scanner_io.dart' if (dart.library.js_interop) 'camera_scanner_web.dart' as impl;

enum CameraScanStatus { scanned, error, cancelled }

class CameraScanResult {
  const CameraScanResult(this.status, [this.rawContent = '']);
  final CameraScanStatus status;
  final String rawContent;
}

/// Scans a barcode with the device camera. Only for platforms where `supportsCameraScan` is true. The wrapper exists
/// so that the camera plugin is never part of a web build.
class CameraScanner {
  /// Asks for camera permission, with the app's own explanation if the user has to change settings. Returns false if
  /// the user cannot or will not grant it, or null if they were sent to settings and should try again later.
  static Future<bool?> ensurePermission(BuildContext context) => impl.ensureCameraPermission(context);

  /// Throws [CameraAccessDeniedException] if the OS reports that the camera permission is missing.
  static Future<CameraScanResult> scan() => impl.scanBarcode();
}

class CameraAccessDeniedException implements Exception {}
