import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';

import '../config/platform.dart';
import 'file_exporter.dart';

FileExporter createFileExporter() => IoFileExporter();

class IoFileExporter implements FileExporter {
  @override
  bool get isDownload => false;

  @override
  Future<String?> saveFile({
    required String fileName,
    required Uint8List data,
    String mimeType = 'application/octet-stream',
  }) async {
    if (KeeVaultPlatform.isMobile) {
      return await FlutterFileDialog.saveFile(
        params: SaveFileDialogParams(data: data, fileName: fileName),
      );
    }
    // On the desktop platforms file_picker writes the bytes to the chosen location itself.
    final uri = await FilePicker.saveFile(fileName: fileName, bytes: data, mimeType: mimeType);
    if (uri == null) return null;
    return uri.scheme == 'file' ? uri.toFilePath() : uri.toString();
  }
}
