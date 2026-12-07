import 'package:keevault/generated/l10n.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';

/// One row of the "Import from another app" card: a format with its display strings.
class ImportSource {
  final ImportFormatId id;
  final String Function(S) name;
  final String Function(S) subtitle;

  const ImportSource(this.id, this.name, this.subtitle);
}

/// The import types shown on the Import / Export screen, in display order.
final List<ImportSource> importSources = [
  ImportSource(ImportFormatId.csv, (s) => s.importFormatCsv, (s) => s.importFormatCsvSubtitle),
  ImportSource(ImportFormatId.onepassword, (s) => s.importFormat1Password, (s) => s.importFormat1PasswordSubtitle),
  ImportSource(ImportFormatId.bitwarden, (s) => s.importFormatBitwarden, (s) => s.importFormatBitwardenSubtitle),
  ImportSource(ImportFormatId.dashlane, (s) => s.importFormatDashlane, (s) => s.importFormatDashlaneSubtitle),
  ImportSource(ImportFormatId.lastpass, (s) => s.importFormatLastPass, (s) => s.importFormatLastPassSubtitle),
  ImportSource(ImportFormatId.chrome, (s) => s.importFormatChrome, (s) => s.importFormatChromeSubtitle),
  ImportSource(ImportFormatId.firefox, (s) => s.importFormatFirefox, (s) => s.importFormatFirefoxSubtitle),
  ImportSource(ImportFormatId.apple, (s) => s.importFormatApple, (s) => s.importFormatAppleSubtitle),
];

/// The name of a format as shown to the user.
String importFormatDisplayName(S s, ImportFormatId id) {
  return switch (id) {
    ImportFormatId.csv => s.importFormatCsv,
    ImportFormatId.onepassword => s.importFormat1Password,
    ImportFormatId.bitwarden => s.importFormatBitwarden,
    ImportFormatId.dashlane => s.importFormatDashlane,
    ImportFormatId.lastpass => s.importFormatLastPass,
    ImportFormatId.chrome => s.importFormatChrome,
    ImportFormatId.firefox => s.importFormatFirefox,
    ImportFormatId.apple => s.importFormatApple,
  };
}

/// A per-row or per-item warning, as a sentence for the preview. Unknown codes get a generic sentence.
String importIssueMessage(S s, ImportIssue issue) {
  final row = issue.row;
  switch (issue.code) {
    case ImportIssueCodes.notUtf8:
      return s.importIssueNotUtf8;
    case ImportIssueCodes.rowTooShort:
      return row == null ? s.importIssueOther : s.importIssueRowTooShort(row);
    case ImportIssueCodes.rowTooLong:
      return row == null ? s.importIssueOther : s.importIssueRowTooLong(row);
    case ImportIssueCodes.otpNotRecognised:
      return s.importIssueOtpNotRecognised;
    case ImportIssueCodes.urlNotRecognised:
      return s.importIssueUrlNotRecognised;
    case ImportIssueCodes.htmlEntitiesDecoded:
      return s.importIssueHtmlEntitiesDecoded;
    case ImportIssueCodes.skippedEmptyRow:
      return s.importIssueSkippedEmptyRow;
    case ImportIssueCodes.skippedFirefoxAccount:
      return s.importIssueSkippedFirefoxAccount;
    case ImportIssueCodes.skippedTrashed:
      return s.importIssueSkippedTrashed;
    case ImportIssueCodes.skippedPasskey:
      return s.importIssueSkippedPasskey;
    case ImportIssueCodes.skippedUnsupported:
      return s.importIssueSkippedUnsupported;
    case ImportIssueCodes.passkeyKept:
      return s.importIssuePasskeyKeptKeeCanUse;
    case ImportIssueCodes.steamOtp:
      return s.importIssueSteamOtp;
    case ImportIssueCodes.iosAppDropped:
      return s.importIssueIosAppDropped;
    case ImportIssueCodes.formFillProfiles:
      return s.importIssueFormFillProfiles;
    case ImportIssueCodes.largeAttachments:
      return s.importIssueLargeAttachments;
    case ImportIssueCodes.controlCharsRemoved:
      return s.importIssueControlCharsRemoved;
    case ImportIssueCodes.sshKeyNotConverted:
      return s.importIssueSshKeyNotConverted;
    default:
      return s.importIssueOther;
  }
}

/// A fatal problem with a file, as a sentence. Unknown codes get [S.importErrorGeneric].
String importErrorMessage(S s, ImportFormatException e) {
  final detail = e.detail;
  switch (e.code) {
    case ImportErrorCodes.missingColumns:
      return s.importErrorMissingColumns(detail ?? '');
    case ImportErrorCodes.noRows:
      return s.importErrorNoRows;
    case ImportErrorCodes.notZip:
      return s.importErrorNotZip;
    case ImportErrorCodes.unrecognised:
      return s.importErrorUnrecognised;
    case ImportErrorCodes.bitwardenAccountRestricted:
      return s.importErrorBitwardenAccountRestricted;
    case ImportErrorCodes.wrongPassword:
      return s.importWrongPassword;
    case ImportErrorCodes.tooLarge:
      return s.importErrorTooLarge;
    case ImportErrorCodes.dashlaneEncrypted:
      return s.importErrorDashlaneEncrypted;
    case ImportErrorCodes.unterminatedQuote:
      final row = int.tryParse(detail ?? '');
      return row == null ? s.importErrorGeneric : s.importErrorUnterminatedQuote(row);
    case ImportErrorCodes.unsupportedEncoding:
      return s.importErrorUnsupportedEncoding;
    default:
      return s.importErrorGeneric;
  }
}
