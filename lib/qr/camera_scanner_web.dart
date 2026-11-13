import 'package:flutter/widgets.dart';

import 'camera_scanner.dart';

Future<bool?> ensureCameraPermission(BuildContext context) async => false;

Future<CameraScanResult> scanBarcode() async => const CameraScanResult(CameraScanStatus.cancelled);
