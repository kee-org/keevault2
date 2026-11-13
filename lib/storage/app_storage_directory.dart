import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../config/platform.dart';

/// The directory that holds vault files on platforms that have a file system. On iOS this is the App Group directory
/// shared with the AutoFill extension, which only the native side can tell us about.
Future<Directory> getAppStorageDirectory() async {
  if (KeeVaultPlatform.isIOS) {
    const autoFillMethodChannel = MethodChannel('com.keevault.keevault/autofill');
    final path = await autoFillMethodChannel.invokeMethod<String>('getAppGroupDirectory');
    return Directory(path!);
  }
  return await getApplicationSupportDirectory();
}
