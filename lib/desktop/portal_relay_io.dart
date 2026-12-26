// file_picker asks xdg-desktop-portal for its dialogs, and the portal refuses a process that hides itself as Kee Vault does
// on Linux (linux/runner/process_hardening.cc). The runner starts a small relay that the portal accepts
// (linux/runner/portal_relay_main.cc); here file_picker is given a D-Bus connection that goes through it.
//
// Only file dialogs use it. Everything that needs the user's or a program's identity (polkit) keeps its own connection.

import 'package:dbus/dbus.dart';
import 'package:file_picker_linux/file_picker_linux.dart';
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/services.dart';

import '../config/platform.dart';
import '../logging/logger.dart';

const _channel = MethodChannel('com.keevault.keevault/portal_relay');

Future<void> usePortalRelay() async {
  if (!KeeVaultPlatform.isLinux) return;
  try {
    final address = await _channel.invokeMethod<String>('address');
    // Debug builds are not protected and have no relay, so they keep file_picker's own connection.
    if (address == null) return;
    FilePickerPlatform.instance = filePickerThrough(address);
  } on Exception catch (e) {
    l.w('The portal relay could not be used for file dialogs (${e.runtimeType})');
  }
}

/// A file picker whose D-Bus connection is made to [address] when it is first used.
FilePickerPlatform filePickerThrough(String address) => FilePickerLinux(client: DBusClient(DBusAddress(address)));
