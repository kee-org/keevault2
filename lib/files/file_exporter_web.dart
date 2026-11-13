import 'dart:typed_data';

import 'file_exporter.dart';
import 'web_download.dart';

FileExporter createFileExporter() => WebFileExporter();

class WebFileExporter implements FileExporter {
  WebFileExporter({this.clickDownload});

  final void Function(String url, String fileName)? clickDownload;

  @override
  bool get isDownload => true;

  @override
  Future<String?> saveFile({
    required String fileName,
    required Uint8List data,
    String mimeType = 'application/octet-stream',
  }) async {
    downloadBytes(data, fileName, mimeType, clickDownload: clickDownload);
    return fileName;
  }
}
