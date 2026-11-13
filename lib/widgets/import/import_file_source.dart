import 'package:file_picker/file_picker.dart';
import 'package:keevault/import/input/import_input.dart';

/// Lets the user pick a file to import. Replace [instance] in tests to supply bytes without a picker.
abstract class ImportFileSource {
  static ImportFileSource instance = FilePickerImportFileSource();

  /// Returns the picked file, or null when the user cancelled.
  ///
  /// [allowedExtensions] is advisory. Files are validated by content, and pickers on Android and iOS ignore
  /// extensions, so the real picker always accepts any file.
  Future<ImportInput?> pick({List<String>? allowedExtensions});
}

class FilePickerImportFileSource implements ImportFileSource {
  @override
  Future<ImportInput?> pick({List<String>? allowedExtensions}) async {
    final result = await FilePicker.pickFile(
      type: FileType.any,
      //TODO:f: restrict to the format's extensions on desktop and web when file picker supports it well enough
    );
    if (result == null) return null;
    try {
      final bytes = await result.readAsBytes();
      return ImportInput(result.name, bytes);
    } finally {
      // Android and iOS pickers copy the file into the app cache. Remove the copy once it has been read.
      await FilePicker.clearTemporaryFiles();
    }
  }
}
