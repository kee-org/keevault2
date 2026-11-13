import 'package:barcode_scan2/barcode_scan2.dart' as barcode;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart' show Permission;

import '../generated/l10n.dart';
import '../permissions.dart';
import 'camera_scanner.dart';

Future<bool?> ensureCameraPermission(BuildContext context) async {
  final str = S.of(context);
  final result = await tryToGetPermission(
    context,
    Permission.camera,
    'Camera',
    str.permissionReasonScanBarcodes,
    str.detSetupOtpManualButton,
  );
  switch (result) {
    case PermissionResult.pending:
      return null;
    case PermissionResult.approved:
      return true;
    case PermissionResult.rejected:
      return false;
  }
}

Future<CameraScanResult> scanBarcode() async {
  try {
    final result = await barcode.BarcodeScanner.scan();
    if (result.type == barcode.ResultType.Barcode) {
      return CameraScanResult(CameraScanStatus.scanned, result.rawContent);
    }
    if (result.type == barcode.ResultType.Cancelled) {
      return const CameraScanResult(CameraScanStatus.cancelled);
    }
    return const CameraScanResult(CameraScanStatus.error);
  } on PlatformException catch (e) {
    if (e.code == barcode.BarcodeScanner.cameraAccessDenied) throw CameraAccessDeniedException();
    rethrow;
  }
}
