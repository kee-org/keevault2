part of 'import_cubit.dart';

@immutable
abstract class ImportState {}

/// Nothing picked yet, or the file was dropped.
class ImportIdle extends ImportState {}

/// A file is being read and parsed.
class ImportReading extends ImportState {}

/// The file is encrypted. [wrongPassword] is true after a password was tried and rejected.
class ImportNeedsPassword extends ImportState {
  final bool wrongPassword;

  ImportNeedsPassword({this.wrongPassword = false});
}

/// The file was parsed. [lookalike] is another format whose detection matched this file while [format] did not.
class ImportPreviewReady extends ImportState {
  final ImportFormatId format;
  final String fileName;
  final ImportBatch batch;
  final ImportFormatId? lookalike;

  ImportPreviewReady({required this.format, required this.fileName, required this.batch, this.lookalike});
}

/// The items are being added to the vault.
class ImportInProgress extends ImportState {}

/// Reading or importing failed. [code] is an [ImportErrorCodes] value or [genericCode]. [lookalike] is another format
/// whose detection matched this file, when the failure may be the wrong format's fault.
class ImportFailed extends ImportState {
  static const genericCode = 'generic';

  final String code;
  final String? detail;
  final ImportFormatId format;
  final ImportFormatId? lookalike;

  ImportFailed({required this.code, this.detail, required this.format, this.lookalike});
}
