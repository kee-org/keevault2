/// A file-level problem that stops the import. [code] is a stable key the UI maps to a localised message.
/// [detail] is structural only (for example, column names or a row number), never a secret.
class ImportFormatException implements Exception {
  final String code;
  final String? detail;

  const ImportFormatException(this.code, {this.detail});

  @override
  String toString() => detail == null ? 'ImportFormatException($code)' : 'ImportFormatException($code: $detail)';
}

/// Stable error codes for [ImportFormatException].
abstract final class ImportErrorCodes {
  /// detail = comma separated column names
  static const missingColumns = 'missingColumns';
  static const noRows = 'noRows';
  static const notZip = 'notZip';
  static const unrecognised = 'unrecognised';
  static const bitwardenAccountRestricted = 'bitwardenAccountRestricted';
  static const wrongPassword = 'wrongPassword';
  static const tooLarge = 'tooLarge';
  static const dashlaneEncrypted = 'dashlaneEncrypted';

  /// detail = row number as a string
  static const unterminatedQuote = 'unterminatedQuote';
  static const unsupportedEncoding = 'unsupportedEncoding';
}

/// The file is encrypted and needs a password before it can be parsed.
class ImportPasswordRequired implements Exception {
  const ImportPasswordRequired();

  @override
  String toString() => 'ImportPasswordRequired';
}

/// The password given for an encrypted file is wrong.
class ImportWrongPassword implements Exception {
  const ImportWrongPassword();

  @override
  String toString() => 'ImportWrongPassword';
}
