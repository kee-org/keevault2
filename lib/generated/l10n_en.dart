// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'l10n.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class SEn extends S {
  SEn([String locale = 'en']) : super(locale);

  @override
  String get loading => 'Loading';

  @override
  String get downloading => 'Downloading';

  @override
  String get opening => 'Opening';

  @override
  String get merging => 'Merging';

  @override
  String get identifying => 'Identifying';

  @override
  String get authenticating => 'Authenticating';

  @override
  String welcome_message(Object email) {
    return 'Welcome $email';
  }

  @override
  String get enter_your_email_address => 'Enter your email address';

  @override
  String get enter_your_account_password => 'Enter your account password';

  @override
  String get email => 'Email';

  @override
  String get password => 'Password';

  @override
  String get this_field_required => 'This field is required';

  @override
  String get unlock => 'Unlock';

  @override
  String get save => 'Save';

  @override
  String get saveVault => 'Save Vault';

  @override
  String get lock => 'Lock';

  @override
  String get otp => 'OTP';

  @override
  String get showing_all_entries => 'Showing all entries';

  @override
  String unexpected_error(Object error) {
    return 'Unexpected error. Sorry! Please let us know, then close and restart the app. Details: $error';
  }

  @override
  String get unlock_with_biometrics => 'Use biometrics';

  @override
  String get keep_your_changes_question => 'Do you want to keep your changes?';

  @override
  String get discard => 'Discard';

  @override
  String get keep => 'Keep';

  @override
  String get color => 'Colour';

  @override
  String get sortTitle => 'Title';

  @override
  String get sortTitleReversed => 'Title - reversed';

  @override
  String get sortModified => 'Recently updated';

  @override
  String get sortModifiedReversed => 'Least recently updated';

  @override
  String get sortCreated => 'Newest';

  @override
  String get sortCreatedReversed => 'Oldest';

  @override
  String get manageAccountDetail => 'Manage your Kee Vault account';

  @override
  String get manageAccount => 'Manage account';

  @override
  String get emailValidationFail => 'Not a valid email address. Please try again.';

  @override
  String get biometricSignIn => 'Enable Quick sign-in (biometrics)';

  @override
  String enableAutofillRequired(Object appName) {
    return 'You must change your device\'s Autofill provider to $appName.';
  }

  @override
  String get autofillEnabled => 'Kee Vault is correctly set as your device\'s Autofill provider.';

  @override
  String get autofillRequiresQU => ' You need to add a Passcode, FaceId or TouchId to your device too!';

  @override
  String get enableAutofill => 'Enable Autofill';

  @override
  String enableAutofillIosInstructions(Object appName) {
    return '1. Please switch to your device\'s Settings app and load the \"Passwords\" section.\n\n2. Click on \"AutoFill passwords\".\n\n3. Ensure the switch at the top is enabled.\n\n4. Deselect Keychain (or other selected items) and then select \"$appName\".\n\nThen switch back to this Kee Vault App and click \"OK\" to confirm that you are finished.\n\nFinally, double check that the status information in the Kee Vault Settings page now says that AutoFill is enabled.\n\nApologies that we can\'t make this easier - Apple won\'t allow us to help you in this situation.';
  }

  @override
  String get manageAccountSettingsDetail =>
      'Edit your subscription, payment details or email contact preferences from the Kee Vault Account website.';

  @override
  String get deviceAutoFill => 'Device AutoFill';

  @override
  String get quickSignIn => 'Quick sign-in';

  @override
  String quickSignInExplainer(Object pinName) {
    return 'Use device biometrics or $pinName for faster sign-in';
  }

  @override
  String get integrationSettings => 'Integration settings';

  @override
  String get integrationSettingsExplainer =>
      'These settings help you to refine when this entry is autofilled into other apps and websites. Some settings apply only to when you use Kee on a desktop computer and others only to specific mobile platforms (such as Android).';

  @override
  String get additionalUrlsToMatch => 'Additional URLs to match';

  @override
  String get androidAppIdsToMatch => 'Android app technical names to match';

  @override
  String get showEntryInBrowsersAndApps =>
      'Offer this entry for autofill in the Kee browser extension on desktop, and in apps and browsers on mobile';

  @override
  String get browserExtensionBehaviour => 'Browser extension autofill and autosubmit';

  @override
  String get overrideBehaviour => 'Override behaviour';

  @override
  String get behaviourDefault => 'No';

  @override
  String get behaviourAutofillAndAutosubmit => 'Autofill and autosubmit';

  @override
  String get behaviourAutofillNeverAutosubmit => 'Autofill but never autosubmit';

  @override
  String get behaviourNeverAutosubmit => 'Never autosubmit';

  @override
  String get behaviourNeverAutofill => 'Never autofill';

  @override
  String get behaviourAlwaysAutofill => 'Autofill, with the usual autosubmit';

  @override
  String get minURLMatchAccuracyExactWarning =>
      'If you select Exact (for use on desktop web browsers) we\'ll use Hostname matching on mobile instead because Android and iOS do not permit Exact matching.';

  @override
  String get add => 'Add';

  @override
  String get minimumMatchAccuracyDomainExplainer => 'The URL only needs to be part of the same domain to match.';

  @override
  String get minimumMatchAccuracyHostnameExplainer =>
      'The URL must match the hostname (domain and subdomains) and port.';

  @override
  String get minimumMatchAccuracyExactExplainer => 'The URL must match exactly including full path and query string.';

  @override
  String get setDefault => 'Set as default';

  @override
  String get additionalCharacters => 'Additional characters';

  @override
  String get preset => 'Preset';

  @override
  String get managePresets => 'Manage presets';

  @override
  String get managePasswordPresets => 'Manage password presets';

  @override
  String get move => 'Move';

  @override
  String get newGroup => 'New Group';

  @override
  String get longPressGroupExplanation =>
      'Long-press on a group to rename, move or delete it, or to create a new subgroup.';

  @override
  String get rightClickGroupExplanation =>
      'Right-click on a group to rename, move or delete it, or to create a new subgroup.';

  @override
  String get restore => 'Restore';

  @override
  String get groupNameRenameExplanation => 'Enter the new name for the group';

  @override
  String get groupNameNewExplanation => 'Enter the name for the new group';

  @override
  String get deleteGroupConfirm => 'Delete the group and all entries within it?';

  @override
  String get permanentlyDeleteGroupConfirm =>
      'Permanently delete the group and all entries within it? This cannot be undone.';

  @override
  String chooseNewParentGroupForGroup(Object name) {
    return 'Select the new parent for the \"$name\" group';
  }

  @override
  String get chooseNewParentGroupForEntry => 'Select the group for this entry';

  @override
  String get chooseRestoreGroup => 'Select the group in which to restore this item';

  @override
  String get labelsExplanation => 'Labels allow you to categorise your entries.';

  @override
  String get labelsExplanation2 => 'Unlike Groups, each entry can be assigned more than one label.';

  @override
  String get labelAssignmentExplanation => 'Add new or existing labels to entries by editing the entry.';

  @override
  String get labelFilteringHint => 'Select labels above to display only entries with a matching label.';

  @override
  String get label => 'Label';

  @override
  String get labels => 'Labels';

  @override
  String get colorsExplanation =>
      'Colours allow you to categorise your entries in a more simplistic and visual way than Groups or Labels.';

  @override
  String get colorFilteringHint => 'Select colours above to display only entries with a matching colour.';

  @override
  String get textFilteringHint => 'These options change how Search uses your text input to find entries.';

  @override
  String get searchSearchIn => 'Search in these entry fields:';

  @override
  String get searchOtherStandard => 'Other standard fields';

  @override
  String get searchOtherSecure => 'Other protected fields';

  @override
  String get notes => 'Notes';

  @override
  String get website => 'Website';

  @override
  String get searchHistory => 'Include entry history';

  @override
  String get colors => 'Colours';

  @override
  String filteredByCriteria(Object criteria) {
    return 'Filtered by $criteria';
  }

  @override
  String get chooseAnIcon => 'Choose an icon';

  @override
  String get generateSinglePassword => 'Generate single password';

  @override
  String get vaultStatusActionNeeded => 'Action needed';

  @override
  String get vaultStatusUploading => 'Uploading';

  @override
  String get vaultStatusSaving => 'Saving';

  @override
  String get vaultStatusRefreshing => 'Refreshing';

  @override
  String vaultSavingProgress(Object percent) {
    return 'Saving: $percent%';
  }

  @override
  String vaultOpeningProgress(Object percent) {
    return 'Opening: $percent%';
  }

  @override
  String vaultMergingProgress(Object percent) {
    return 'Merging: $percent%';
  }

  @override
  String vaultImportingProgress(Object percent) {
    return 'Importing: $percent%';
  }

  @override
  String get vaultStatusError => 'Error';

  @override
  String get vaultStatusSaveNeeded => 'Save needed';

  @override
  String get vaultStatusLoaded => 'Loaded';

  @override
  String get vaultStatusUnknownState => 'Unknown state';

  @override
  String get vaultStatusDescSyncPasswordNeeded =>
      'Kee Vault needs your password again before it can synchronise with your other devices. Changes are kept on this device until then.';

  @override
  String get vaultStatusDescMerging => 'Merging your changes from your other devices';

  @override
  String get vaultStatusDescUploading => 'Uploading your changes';

  @override
  String get vaultStatusDescSaving => 'Saving your changes';

  @override
  String get vaultStatusDescRefreshing => 'Checking for changes from your other devices';

  @override
  String get vaultStatusDescSaveNeeded =>
      'There are changes from your other devices that have not been combined with the changes on this device yet. Save to combine them.';

  @override
  String get vaultSyncFailed =>
      'Kee Vault could not finish saving or synchronising your vault. Nothing has been lost: your changes are still open on this device.';

  @override
  String get vaultSaveFailedLocally =>
      'Kee Vault could not save your changes on this device. They are still open, so try again. If this keeps happening, check that your device (or browser) has free storage space.';

  @override
  String get vaultUploadFailed =>
      'Your changes are saved on this device but could not be uploaded. Kee Vault will try again automatically, or you can try now.';

  @override
  String get syncPasswordBanner =>
      'Kee Vault needs your password again to synchronise with your other devices. You can keep using your vault: changes are kept on this device until then.';

  @override
  String get syncPasswordBannerAction => 'Enter password';

  @override
  String get syncPasswordDialogExplanation =>
      'Your session has expired or your password was changed on another device. Enter your current Kee Vault password to synchronise.';

  @override
  String get syncPasswordNotAccepted => 'That password was not accepted. Check it and try again.';

  @override
  String get syncPasswordSubmit => 'Synchronise';

  @override
  String get reenterYourPassword => 'Please re-enter your password';

  @override
  String get vaultStatusDescLoaded => 'Your Vault is loaded and ready for use.';

  @override
  String get vaultStatusDescUnknown =>
      'If this situation does not automatically resolve itself within a minute, please check the Console Log in the Help section, report the problem and restart the app.';

  @override
  String get unlockRequired => 'Unlock your Vault';

  @override
  String unlockRequiredForAccount(Object email) {
    return 'Unlock your Vault ($email)';
  }

  @override
  String get tryAgain => 'Try again';

  @override
  String get notSignedIn => 'Not signed in';

  @override
  String get filterTooltipClosed => 'Reveal search options and other filters';

  @override
  String get filterTooltipOpen => 'Show matching entries';

  @override
  String get newProfile => 'New profile';

  @override
  String get localOnlyAgree1 => 'You need to agree to the ';

  @override
  String get localOnlyAgree2 => 'Terms of Service and Privacy Statement';

  @override
  String get localOnlyAgree3 =>
      '. We\'ll remember this until you uninstall the app or clear the app data. You MUST avoid clearing stored App data or you will also delete the passwords, usernames and other data you store in the app!';

  @override
  String get localOnlyAgree4 => 'I understand and agree to the above';

  @override
  String get creating => 'Creating';

  @override
  String get freeUserTermsPopup1 =>
      'By using this app for free without an associated Kee Vault account, you are bound by the same terms and privacy policy as a user with an Account.';

  @override
  String get freeUserTermsPopup2 =>
      'However, some terms will obviously not be relevant to you immediately. To save time, you could skip these sections of the Terms of Service: B - Account Terms, E - Payment, F - Free Trial and G - Cancellation and Termination, although you might wish to review them anyway if you think that you may sign up for an Account one day in the future.';

  @override
  String get freeUserTermsPopup3 => 'You can view the documents here:';

  @override
  String get freeUserTermsPopup4 =>
      'You will be given a further opportunity to review these documents if you later create a Kee Vault account.';

  @override
  String get chooseAPassword => 'Please choose a password';

  @override
  String get localOnlyIntro =>
      'Kee Vault supports one free user on your device. The passwords you store into your Vault will be held securely on only this device so you should ensure that you do not delete the App\'s Data and that you take regular backups.';

  @override
  String get noEntriesCreateNewInstruction =>
      'You have no password entries yet. Create one using the + button below. If you have passwords already stored in the standard KDBX (KeePass) format you can import them.';

  @override
  String get importUnlockRequired => 'Enter your other password. This may be the old password you used on this device.';

  @override
  String get importedFree1 =>
      'Thanks for signing in to a Kee Vault account. You already had a locally stored Vault on this device.';

  @override
  String get importedFree2 =>
      'We have automatically imported your local passwords to a new Group in your Kee Vault account. You may wish to rename the group or manually remove/edit the entries to resolve any duplication. You can read more about this and find more detailed instructions in ';

  @override
  String get thisCommunityForumTopic => 'this community forum topic';

  @override
  String get importedManual =>
      'We have imported your passwords to a new Group in your Kee Vault. You may wish to rename the group or manually remove/edit the entries to resolve any duplication. You can read more about this and find more detailed instructions in ';

  @override
  String get importComplete => 'Import completed';

  @override
  String get importedContinueToVault => 'Continue to your Vault';

  @override
  String get export => 'Export';

  @override
  String get importExport => 'Import / Export';

  @override
  String get importKdbx => '.kdbx file (Kee Vault, KeePass, etc.)';

  @override
  String get willTrySamePasswordFirst =>
      'We\'ll try using the same password you have used to open your current Kee Vault. If that doesn\'t work, you can type in the correct password in a moment.';

  @override
  String get keeVaultFormatExplainer =>
      'Kee Vault uses a standard format to securely store your passwords. You are free to export your passwords in this format to create a backup of your data. You can also import additional passwords to your vault from this screen.';

  @override
  String get exportUsesCurrentPassword =>
      'Exports are encrypted and can be unlocked using the same password you use to open your Kee Vault.';

  @override
  String get rememberExportsDoNotUpdate =>
      'Remember that Exports do not automatically update. The information stored within and the password required to unlock it does not change after you create the export.';

  @override
  String get rememberFilterGroup => 'Remember chosen filter group';

  @override
  String get show => 'Show';

  @override
  String get hide => 'Hide';

  @override
  String get resetEntryToThis => 'Reset entry to this state';

  @override
  String get entryHistory => 'Entry history';

  @override
  String get entryHistoryExplainer =>
      'Old versions of this entry are listed below. If you need to revert to an older version, we will automatically add your latest saved version to this list.';

  @override
  String get revertUnsavedWarning =>
      'Your unsaved changes will be permanently lost if you change to this older version now. Do you want to discard your changes?';

  @override
  String get entryAttachmentSizeWarning =>
      'Medium-sized file attachments like this one are allowed. However, including more than a small number of them in your Vault will significantly slow down common tasks such as signing-in to your Vault and saving changes. Try to keep your attachments below 20KB';

  @override
  String get entryAttachmentSizeError =>
      'Large-sized file attachments like this one are not allowed because including them in your Vault will significantly slow down common tasks such as signing-in to your Vault and saving changes. Keep your attachments to a maximum of 250KB';

  @override
  String get addAttachment => 'Add small attachment';

  @override
  String sizeBytes(Object count) {
    return '$count bytes';
  }

  @override
  String get deleteAttachment => 'Delete attachment';

  @override
  String get share => 'Share';

  @override
  String attachmentConfirmDelete(Object name) {
    return 'Are you sure you want to delete $name';
  }

  @override
  String get delete => 'Delete';

  @override
  String get permissionError => 'Permission error';

  @override
  String permissionDeniedPermanentlyError(Object action) {
    return 'Sorry, we can\'t $action unless you grant us permission. Please grant the permission in your settings and then try again.';
  }

  @override
  String cancelExportOrImport(Object action) {
    return 'Cancel $action';
  }

  @override
  String get openSettings => 'Open settings';

  @override
  String permissionDeniedError(Object action) {
    return 'Sorry, we can\'t $action unless you grant us permission. Please try again.';
  }

  @override
  String get exportError => 'Export error';

  @override
  String get importError => 'Import error';

  @override
  String get exportErrorDetails =>
      'Sorry, we were unable to export to this location. Please check that you have enabled the necessary permissions for Kee Vault to access the file. If you still have problems please report it on the community forum along with full details of your device so that we can investigate whether we can add support for your particular device in future.';

  @override
  String get importErrorDetails =>
      'Sorry, we were unable to import this file. Please check that it is a valid KDBX file and that you have enabled the necessary permissions for Kee Vault to access the file. If you still have problems please report it on the community forum along with full details of your device so that we can investigate whether we can add support for your particular device in future.';

  @override
  String get importErrorKdbx =>
      'Sorry, we were unable to import this KDBX file. You probably need to save it in a different way. More details: ';

  @override
  String get exportDirtyFileWarning =>
      'We export the latest saved version of your Kee Vault. You may want to save your current changes before exporting.';

  @override
  String get exportAnyway => 'Export anyway';

  @override
  String get incorrectFile => 'Incorrect file';

  @override
  String get selectKdbxFile => 'Please select a KDBX file.';

  @override
  String get otpManualError => 'Invalid TOTP code';

  @override
  String get otpManualErrorBody => 'You did not enter a valid TOTP base32 code. Please try again.';

  @override
  String get otpManualTitle => 'Time-based One Time Password';

  @override
  String get otpCodeLabel => 'TOTP code (base32 format)';

  @override
  String get permissionSettingsOpenError =>
      'Sorry, your device did not allow us to open the settings for this app. Please use your device settings app to find and change the permissions settings for Kee Vault and then return here to try again.';

  @override
  String get addField => 'Add field';

  @override
  String get addTOTPSecret => 'Add TOTP / 2FA secret';

  @override
  String get exported => 'Exported';

  @override
  String get visitTheForum => 'Visit the forum';

  @override
  String enterNumberBetweenXAndY(Object x, Object y) {
    return 'Enter a number between $x and $y';
  }

  @override
  String get requireFullPasswordEvery => 'Require full password every (days)';

  @override
  String get automaticallySignInFor => 'Automatically sign-in for (seconds)';

  @override
  String get confirmItsYou => 'To access your passwords please confirm it\'s you';

  @override
  String get rememberVaultPassword => 'Remember your Vault password?';

  @override
  String biometricsStoreDescription(Object PINname) {
    return 'Access Kee Vault faster by protecting your password with biometrics or your device $PINname';
  }

  @override
  String get hexadecimal => 'Hexadecimal';

  @override
  String get openLogConsole => 'Share/view logs';

  @override
  String get autofilling => 'Autofilling';

  @override
  String get permissionReasonAttachFile => 'attach a file';

  @override
  String get permissionReasonScanBarcodes => 'quickly scan QR codes (barcodes)';

  @override
  String get attachmentError => 'Attachment error';

  @override
  String get attachmentErrorDetails =>
      'Sorry, we were unable to attach this file. Please check that you have enabled the necessary permissions for Kee Vault to access the file. If you still have problems please report it on the community forum along with full details of your device so that we can investigate whether we can add support for your particular device in future.';

  @override
  String get errorCorruptField =>
      ' : A field in this entry is corrupt. Please check the \'Help > Console log\' for details.';

  @override
  String get gotIt => 'Got it';

  @override
  String get yourPasswordEntries => 'Your password entries';

  @override
  String get introSortYourEntries => '\nSort your entries';

  @override
  String get introFilter => '\nFilter by group, label, colour and text';

  @override
  String get viewEntries => 'View Entries';

  @override
  String get createSecurePassword => 'Create secure password';

  @override
  String get renamingField => 'Renaming field';

  @override
  String get renameFieldEnterNewName => 'Enter the new name for the field';

  @override
  String get copySecret => 'Copy Secret';

  @override
  String get entryIntegrationHintNewUrl => 'New URL (include https://)';

  @override
  String get entryIntegrationHintNewId => 'New ID (e.g. com.example... )';

  @override
  String get protectedClickToReveal => 'Protected field. Click to reveal.';

  @override
  String get showProtectedField => 'Show protected field';

  @override
  String get renamingPreset => 'Renaming preset';

  @override
  String get enterNewPresetName => 'Enter the new name for the preset';

  @override
  String get presetNameReserved => 'This name is used by a built-in preset. Please choose a different name.';

  @override
  String get search => 'Search';

  @override
  String get name => 'name';

  @override
  String get title => 'title';

  @override
  String get user => 'user';

  @override
  String get userEmail => 'User/Email';

  @override
  String get group => 'group';

  @override
  String get saveChanges => 'Confirm changes';

  @override
  String get discardChanges => 'Discard changes';

  @override
  String get help => 'Help';

  @override
  String get settings => 'Settings';

  @override
  String get menuTrash => 'Bin';

  @override
  String get menuSetGeneral => 'General';

  @override
  String get menuEmptyTrash => 'Empty Bin';

  @override
  String get menuEmptyTrashAlert => 'Empty Bin?';

  @override
  String get menuEmptyTrashAlertBody => 'You will not be able to get the entries back';

  @override
  String get alertYes => 'Yes';

  @override
  String get alertNo => 'No';

  @override
  String get alertOk => 'OK';

  @override
  String get alertCancel => 'Cancel';

  @override
  String get alertCopy => 'Copy';

  @override
  String get alertClose => 'Close';

  @override
  String get footerTitleGen => 'Generate';

  @override
  String get genLen => 'Length';

  @override
  String get genPresetPronounceable => 'Pronounceable';

  @override
  String get genPresetMed => 'Medium security';

  @override
  String get genPresetHigh => 'High security';

  @override
  String get genPresetVeryHigh => 'Very high security';

  @override
  String get genPresetPin4 => '4-digit PIN';

  @override
  String get genPresetMac => 'MAC address';

  @override
  String get tagRename => 'Rename';

  @override
  String get genPsTitle => 'Generator Presets';

  @override
  String get genPsDelete => 'Delete preset';

  @override
  String get genPsDefault => 'Selected by default';

  @override
  String get genPsUpper => 'Uppercase latin letters';

  @override
  String get genPsLower => 'Lowercase latin letters';

  @override
  String get genPsDigits => 'Digits';

  @override
  String get genPsSpecial => 'Special symbols';

  @override
  String get genPsBrackets => 'Brackets';

  @override
  String get genPsHigh => 'High ASCII characters';

  @override
  String get genPsAmbiguous => 'Ambiguous symbols';

  @override
  String get searchCase => 'Match case';

  @override
  String get searchRegex => 'RegEx';

  @override
  String get openUrl => 'URL';

  @override
  String get openError => 'Error';

  @override
  String get detHistoryRevert => 'Revert to state';

  @override
  String get detHistoryRevertAlert => 'Revert to this history state?';

  @override
  String get detSetIcon => 'Change icon';

  @override
  String get detDelEntry => 'Delete';

  @override
  String get detDelEntryPerm => 'Delete permanently';

  @override
  String get detGroup => 'Group';

  @override
  String get detCreated => 'Created';

  @override
  String get detUpdated => 'Updated';

  @override
  String get detExpires => 'Expires at';

  @override
  String get detExpiresNever => 'Never';

  @override
  String get detExpiresClear => 'Clear expiry date';

  @override
  String get detUuid => 'UUID';

  @override
  String get copyXml => 'Copy XML';

  @override
  String developerModeTapsRemaining(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Tap $count more times to enter developer mode',
      one: 'Tap 1 more time to enter developer mode',
    );
    return '$_temp0';
  }

  @override
  String get developerModeEnabled => 'Developer mode enabled';

  @override
  String get detNetField => 'New Field';

  @override
  String get detFieldCopied => 'Copied';

  @override
  String get otpExplainer1 =>
      '\"One Time Passwords\" (OTP) are a feature some websites offer to improve security. It is a type of Two/Multi Factor Authentication (2FA/MFA).';

  @override
  String get detSetupOtpManualButton => 'Enter code manually';

  @override
  String get detOtpQrError => 'QR code scan error';

  @override
  String get detOtpQrErrorBody =>
      'Sorry, we could not read the QR code, please try once again or contact the app authors with error details.';

  @override
  String get detOtpQrWrong => 'Wrong QR code';

  @override
  String get detOtpQrWrongBody =>
      'Your QR code was successfully scanned but it doesn\'t contain one-time password data.';

  @override
  String get appCannotLock => 'You have unsaved changes that will be lost. Continue?';

  @override
  String get setGenTheme => 'Theme';

  @override
  String get setGenThemeLt => 'Light';

  @override
  String get setGenThemeDk => 'Dark';

  @override
  String get setGenTitlebarStyleDefault => 'Default';

  @override
  String get setGenShowSubgroups => 'Show entries from all subgroups';

  @override
  String get setFilePassNotMatch => 'Passwords don\'t match, please type them again';

  @override
  String get signin => 'Sign in';

  @override
  String get signout => 'Sign out';

  @override
  String get newUser => 'New User';

  @override
  String get existingUser => 'Existing User';

  @override
  String get register => 'Register';

  @override
  String get createVault => 'Create my Vault';

  @override
  String get back => 'Back';

  @override
  String get registrationBlurb1 =>
      'Choose a secure password to protect your Kee Vault. There are no \"requirements\" so just make it as strong as you can. Only you will know this password - it never leaves your device. It can not be reset so you must not forget it, but you can change it when you\'re signed in to Kee Vault.';

  @override
  String get newPassword => 'New password';

  @override
  String get newPasswordRepeat => 'New password (please repeat)';

  @override
  String get passwordRepeat => 'Password (please repeat)';

  @override
  String get changeEmailPrefs => 'Change email preferences';

  @override
  String get changeCancelSubscription => 'Change or Cancel Subscription';

  @override
  String get subscriptionCancellationNotes =>
      'Cancellation notes: If you cancel your subscription, once your current subscription term ends, we will delete your account in a way that protects your data at all times. After some time, your Kee Vault data will be permanently deleted so you must make sure that you have exported the latest copy of your data before you cancel your subscription. To continue using the app as a free user, you must first export your data to a KDBX file, then uninstall and reinstall the app. You can then import the exported KDBX file once you start using the app again as a free user. We recommend you plan carefully to minimise your risk of data loss.';

  @override
  String get accountDeletionNotes =>
      'You don\'t need to delete your account. If you want to cancel your subscription, just do that using the information above. We\'ll then automatically delete your account, but if you really want to take additional steps to request the deletion of your account, we have created a way for you to do this on our website, which you can access by using the button below.';

  @override
  String get deleteAccount => 'Delete Account';

  @override
  String get yourSubscription => 'Your Subscription';

  @override
  String get settingsNotSignedInError =>
      'You are not signed in so we cannot proceed. Try returning to the app home page or kill and re-open the app if you are having trouble reaching the sign-in screen again.';

  @override
  String get serverMITMWarning =>
      'Sign in failed because the response we received from the server indicates that it may be compromised. The most likely explanation is that someone near you or at your internet service provider is attempting to interfere with the secure connection and connect you to a malicious server (A Miscreant In The Middle attack). Find a different internet connection immediately, shut down the Kee Vault app and try again. If it keeps happening, your local device may be compromised. The security of your Kee Vault remains intact so you need not panic. More information about the error is available at https://forum.kee.pm/';

  @override
  String get import => 'Import';

  @override
  String get importOtherInstructions1 => 'Kee Vault can import directly from the password managers listed below.';

  @override
  String get importOtherInstructions4 =>
      'Your app isn\'t listed? Export a CSV file and use the CSV option, or use KeePass to convert it to KDBX.';

  @override
  String get domain => 'Domain';

  @override
  String get exact => 'Exact';

  @override
  String get hostname => 'Hostname';

  @override
  String get minURLMatchAccuracy => 'Minimum accuracy for a URL match';

  @override
  String get text => 'Text';

  @override
  String get fieldName => 'Field name';

  @override
  String get enabled => 'Enabled';

  @override
  String get disabled => 'Disabled';

  @override
  String get protectField => 'Protect field';

  @override
  String get unprotectField => 'Unprotect field';

  @override
  String get apply => 'Apply';

  @override
  String get saveExplainerAlertTitle => 'Saving...';

  @override
  String get createNewEntry => 'Create new entry';

  @override
  String get autofillSaveHeaderTrusted =>
      'Check the new entry below, then tap Save to add it to your vault. It has not been saved yet.';

  @override
  String get autofillSaveHeaderUntrusted =>
      'This entry has not been saved. Kee Vault could not verify the app or website that asked to save it, so it has not been linked to this entry. Only tap Save if you are sure it is genuine.';

  @override
  String get autofillSaveHeaderPartlyTrusted =>
      'This entry has not been saved. Kee Vault could not fully verify the app or website that asked to save it, so only the parts that could be verified have been linked to this entry. Only tap Save if you are sure it is genuine.';

  @override
  String get autofillSaveSameValueNotice =>
      'Android reported the same value for the username and password. Check both before saving.';

  @override
  String get autofillSaveEntryQuestion => 'Do you want to save this new entry?';

  @override
  String get offerToSave => 'Offer to save passwords';

  @override
  String get subscriptionExpired => 'Subscription expired';

  @override
  String get subscriptionExpiredDetails =>
      'Your subscription or trial period has ended. Provide up to date payment details and re-enable your subscription on the Kee Vault Account Management web site.';

  @override
  String get subscriptionExpiredIapDetails =>
      'Your subscription or trial period has ended. Please restart your subscription to continue.';

  @override
  String get subscriptionExpiredNoAction =>
      'Your subscription or trial period has ended. Please contact us to discuss options for renewal.';

  @override
  String get restartSubscription => 'Restart subscription';

  @override
  String get subscriptionExpiredTrialAvailable =>
      'Welcome back to Kee Vault. You can enable a new 30 day free trial to see what has improved since you first created your Kee Vault account.';

  @override
  String get startFreeTrial => 'Start free trial';

  @override
  String get startNewTrialError =>
      'Sorry, we weren\'t able to restart your trial now. Please try again later and ask for help on the community forum if the problem continues.';

  @override
  String get startNewTrialSuccess => 'All done!';

  @override
  String get privacySummaryExplainer =>
      'We take pride in how we protect your privacy and security, particularly in comparison to other password management services, so we highlight the most important information right here.';

  @override
  String get registrationBlurb2 =>
      'Your email address is securely sent to a Kee Vault server (a computer on the internet) and immediately encrypted so that no-one can view it, even if the Kee Vault account database is illegally accessed. Our advanced personal data protection solution means that even when you next sign in to Kee Vault, your email address is not transmitted.';

  @override
  String get registrationBlurb3 =>
      'We will share your email address only with 3rd parties that are essential to the operation of the Kee Vault service. For example, for payment processing. We demand the highest level of security and privacy from these recipients of your personal data.';

  @override
  String get registrationBlurb4old =>
      'The Kee Vault servers are connected to the internet so various internet infrastructure companies may be in a position to view your email address. As explained above, we will encrypt it during transfer and storage, and follow all other best practice to minimise this risk.';

  @override
  String get registrationBlurb4 =>
      'Potentially personally identifiable information is only kept for as long as is needed for us to deliver the service to you and meet our legal obligations. For example, the server logs IP addresses as part of protecting your account from unauthorised access attempts.';

  @override
  String get registrationBlurb5 =>
      'To improve Kee Vault for you, we may record anonymous usage data across our apps, keevault.pm and our associated websites. This never includes personally identifiable information (or passwords!) and is never shared.';

  @override
  String get registrationBlurb7 =>
      'The security of your information depends upon the security of the devices that you use to access Kee Vault. This is no different to every other online or offline app but we want to re-iterate that point here: any software or service that claims to protect you from a security breach on a local device is misleading you - it is your responsibility to keep your local device secure.';

  @override
  String get registrationEmailUsage1 =>
      'We and/or our essential 3rd party partners will send you emails that relate to critical service or security issues as necessary. We\'ll send a handful of introductory emails with usage instructions and tips which are legitimately in your interest but you can unsubscribe any time from the emails themselves. Receiving marketing emails is optional. We recommend opting in to evaluate whether the frequency and content of emails is suitable for you because it\'s easy to unsubscribe at any time.';

  @override
  String get occasionalNotifications =>
      'Please send me occasional emails including new feature announcements and tips/advice on how to stay secure and get the most out of your Kee Vault account.';

  @override
  String get registrationPrivacyOverview1 =>
      'The information above is intended as simple guide to what we think are the most critical privacy and security concerns relating to your use of the Kee Vault service but they are not a substitute for our full Terms of Service and Privacy Statement. Also note that your Subscription (payment) agreement may be with a 3rd party and they will show you those additional terms and conditions at the appropriate point of your subscription sign-up.';

  @override
  String get bannerMsg1TitleA => 'Want to hear about new features?';

  @override
  String get bannerMsg1TitleB =>
      'Want to hear about new features and how to register for automatic backups and access from your other devices?';

  @override
  String get prcRegistrationPrivacy1 =>
      'The same privacy policy applies as when you started using the app. In brief, we\'ll protect (encrypt) your email address when we store it and will never share it or use it for anything you haven\'t agreed to. You can unsubscribe easily from each email we send to you.';

  @override
  String get prcRegistrationPrivacy2 => 'You can review the full policy here:';

  @override
  String get prcRegistrationSignUpButton => 'Sign up to receive emails';

  @override
  String get bannerReminderDelayRemindMe => 'Remind me...';

  @override
  String get bannerReminderDelay3days => 'in 3 days';

  @override
  String get bannerReminderDelay3weeks => 'in 3 weeks';

  @override
  String get bannerReminderDelay3months => 'in 3 months';

  @override
  String get bannerReminderDelayNever => 'never';

  @override
  String get privacyStatement => 'Privacy Statement';

  @override
  String get alertYesPlease => 'Yes please';

  @override
  String get prcRegistrationError =>
      'Sorry, we weren\'t able to register your email address now. Please check that you have a good network connection and try again or ask for help on the community forum if the problem continues.';

  @override
  String get prcRegistrationSuccess =>
      'Success! Please check your emails soon to confirm that you want to receive updates from us.';

  @override
  String get makeMoreChangesOrSave1 =>
      'Entry updated. Don\'t forget to Save your Vault when you have finished creating and changing entries.';

  @override
  String get makeMoreChangesOrSave2 =>
      'You don\'t need to save after every change you make but make sure you save before closing the app or locking your Vault.';

  @override
  String get makeMoreChangesOrSave3 =>
      'Beware that some devices will randomly delete unsaved data if you switch to using a different app for a little while.';

  @override
  String get bannerMsgSaving1 =>
      'Your Vault is being saved when this lock icon is flashing at the bottom of the screen.';

  @override
  String get bannerMsgSaving2 =>
      'Our high security protection is applied to your Vault every time you save it. This can take a little bit of time, and a slow internet connection can make it take longer too.';

  @override
  String get bannerMsgAutofillDisabled =>
      'For easier sign-in to your apps and websites, you need to change your device\'s Autofill provider to Kee Vault.';

  @override
  String get everyoneElseCanUseForFree => 'Everyone else is welcome to use the app for free without an account.';

  @override
  String get existingUsersSignInBelow =>
      'If you already have a Kee Vault account on the https://keevault.pm \"Web App\" you can sign-in below.';

  @override
  String get welcomeToKeeVault => 'Welcome to Kee Vault';

  @override
  String get vaultTooLarge =>
      'Your Kee Vault is too large to save and sync to other devices. Delete some large file attachments, empty the bin, etc. and then try again.';

  @override
  String get forgotPasswordOrCheckAccount => 'Forgot your password or unsure if you have a Kee Vault account?';

  @override
  String get resetPasswordInstructions =>
      'If you have forgotten your password, you can reset your account to a new, empty Vault. We will email a link to the address of your account to confirm that it is you.';

  @override
  String get startAccountReset => 'Start account reset';

  @override
  String prcSignupOrAccountStatusCheck(Object email) {
    return 'You can click the button below to agree to receive occasional marketing emails from us and allow us to check the status of any Kee Vault account associated with $email';
  }

  @override
  String get agreeAndCheckAccountStatus => 'Agree and check account status';

  @override
  String get bigTechAntiCompetitionStatement =>
      'The \"Big Tech\" companies prohibit us from directly linking to the account registration page on our website.';

  @override
  String get changePassword => 'Change Password';

  @override
  String get changePasswordDetail => 'Change the password you use to sign in to Kee Vault';

  @override
  String get enterOldPassword => 'First, enter your current password.';

  @override
  String get currentPassword => 'Current Password';

  @override
  String get currentPasswordNotCorrect => 'Current password is not correct';

  @override
  String get passwordChanged => 'Password changed. Use it when you next unlock Kee Vault.';

  @override
  String get viewDocumentation => 'View documentation';

  @override
  String get biometricsMaybeExpired => 'Please enter your password';

  @override
  String biometricsErrorExplanation(Object PINname) {
    return 'Your biometrics/$PINname access needs refreshing so please enter your Kee Vault password above. This is usually because it has been quite a while since you last entered your full password. You can adjust this amount of time in the Settings once you\'re signed in but to help protect you against data loss, you can\'t avoid entering your password forever.';
  }

  @override
  String get createNewPasswordApplyExplanation => 'Replace your old password with the new secure one shown above.';

  @override
  String get createNewPasswordCopyExplanation =>
      'Copy the new secure password shown above to your device\'s copy/paste clipboard.';

  @override
  String get createNewPasswordConfigurationExplanation =>
      'Create a different password by choosing a preset and/or adjusting the settings below.';

  @override
  String get passwordStrength => 'Password strength';

  @override
  String get urlOpenFailed => 'Your device stopped us opening that resource';

  @override
  String get subscriptionAssociatingDescription =>
      'Nearly there. Your subscription is being processed and we are setting up your account. This usually takes a few seconds but can take longer at busy times. We\'ll keep trying for a minute so don\'t close the app or lock your phone before then.';

  @override
  String get emailVerification => 'Email verification';

  @override
  String verificationRequest(Object email) {
    return 'Please verify your email address. When you registered we sent you a verification link to $email. Please now follow the instructions in that email. If you can\'t find it, you can request that we send a new one.';
  }

  @override
  String get resendVerification => 'Resend the verification link';

  @override
  String get signInAgainWhenVerified =>
      'When your email address is successfully verified you can click the button below to continue your sign-in.';

  @override
  String get expiredWhileSignedIn =>
      'Your subscription has just expired. Please click \"Sign out\" from the main menu below, then sign-in and follow the instructions. Your data is still available at the moment so don\'t panic.';

  @override
  String get openInBrowser => 'Open in browser';

  @override
  String get continueSigningIn => 'Continue signing in';

  @override
  String get noLongerHaveAccessToUnverifiedEmail => 'No longer have access to your email address?';

  @override
  String get changeEmail => 'Change email address';

  @override
  String get changeEmailInfo1 =>
      'Your email address has a crucial role in the advanced security protections Kee Vault offers. Changing it securely is a far more complex task than for most of the places you might wish to change it. We are happy to finally offer this feature to you but please read the information carefully and don\'t proceed when you are in a rush.';

  @override
  String get changeEmailInfo2 => 'Your new email address will:';

  @override
  String get changeEmailInfo2a => 'become your new sign-in ID';

  @override
  String get changeEmailInfo2b => 'need to be verified to confirm it belongs to you';

  @override
  String get changeEmailInfo3 => 'We recommend that you:';

  @override
  String get changeEmailInfo3a =>
      '1) Click the Cancel button below, sign in to Kee Vault again, Export your Vault to a KDBX file and store it somewhere safe as a backup.';

  @override
  String get changeEmailInfo3b =>
      '2) Double check you enter the correct email address - you will need to type it exactly to sign in to your account in a moment.';

  @override
  String get changeEmailInfo3c =>
      '3) Copy/paste what you have entered in the email address box and store somewhere like a note on your phone.';

  @override
  String get changeEmailInfo4 =>
      'If you make a mistake, you should be able to regain access to your Vault but in some cases you may need to create a new Kee Vault subscription and import from your previously exported KDBX file - this can result in additional hassle and costs since your old subscription would not be refundable.';

  @override
  String get changeEmailInfo5 =>
      'Your password will remain the same throughout the process. If you want to change that too, we first recommend signing in on multiple devices using your new email address and waiting at least an hour.';

  @override
  String get changeEmailConfirmCheckbox => 'I have read the above warnings, mitigated the risks and wish to continue';

  @override
  String get currentEmailAddress => 'Current email address';

  @override
  String get newEmailAddress => 'New email address';

  @override
  String get emailChanged => 'Email address changed';

  @override
  String get changePasswordWarning =>
      'You may lose data if you are signed in on any other devices now. Please cancel (press back) and then sign out of all other devices, including the Kee Vault 1 web app. Then wait a minute and start this process again.';

  @override
  String get autofillFillInto => 'Filling into';

  @override
  String get autofillUnknownTarget => 'Unknown app or website';

  @override
  String get autofillChipVerified => 'Verified';

  @override
  String get autofillChipVerifiedAppHint =>
      'Android told us directly which app is asking for your details, so this can\'t be faked by what the app displays on screen.';

  @override
  String get autofillChipVerifiedSiteHint =>
      'Android or a browser we recognise has confirmed that this website address is genuine, so it can\'t be faked by what the page displays.';

  @override
  String get autofillChipNotVerified => 'Not verified';

  @override
  String get autofillChipNotAppsSite => 'Not the app\'s site';

  @override
  String get autofillChipUnrecognisedBrowser => 'Unrecognised browser';

  @override
  String autofillInApp(Object appId) {
    return 'in $appId';
  }

  @override
  String get autofillListedFirstHint => 'Matches are listed first. Tap any entry to fill it.';

  @override
  String get autofillDialogHeader => 'Tap below to sign in using Kee Vault';

  @override
  String get autofillWillLinkSite => 'We\'ll link your choice to this site for next time.';

  @override
  String get autofillWillLinkApp => 'We\'ll link your choice to this app for next time.';

  @override
  String get autofillWillLinkAppAndSite => 'We\'ll link your choice to this app and site for next time.';

  @override
  String get autofillReplyRefused =>
      'Nothing was filled because the app or website changed while you were choosing. Go back and try again.';

  @override
  String get autofillWontLink => 'We won\'t link your choice to this target because we can\'t verify it.';

  @override
  String autofillAlsoLinkDomain(Object domain) {
    return 'Also link $domain';
  }

  @override
  String get autofillCancel => 'Cancel AutoFill';

  @override
  String get autofillHelpTitle => 'How to choose an entry';

  @override
  String get autofillHelpMatching => 'Tap anywhere on a matching entry to fill it.';

  @override
  String get autofillHelpOther =>
      'You can also pick an entry that doesn\'t match, but check carefully that it is the right one first.';

  @override
  String get autofillHelpTools => 'Use the search, filter and sort options as usual to find the entry you need.';

  @override
  String get autofillHelpDismiss => 'Got it';

  @override
  String autofillMatchesHeader(Object target, Object count) {
    return 'Matching entries for $target ($count)';
  }

  @override
  String autofillNoMatches(Object target) {
    return 'No entries are linked to $target yet.';
  }

  @override
  String get autofillMatchesHiddenBySearch => 'Your filter is hiding the entries that match this app or site.';

  @override
  String get autofillOtherEntries => 'Other entries';

  @override
  String autofillOtherEntriesLinkedHint(Object target) {
    return 'Not linked to $target yet.';
  }

  @override
  String autofillOtherEntriesCautionHint(Object target) {
    return 'Not linked to $target. Check carefully before choosing one.';
  }

  @override
  String get autofillBadgeAppAndSiteMatch => 'App and site match';

  @override
  String get autofillBadgeAppMatch => 'App match';

  @override
  String get autofillBadgeExactMatch => 'Exact match';

  @override
  String get autofillBadgeDomainMatch => 'Domain match';

  @override
  String get autofillBadgeUnverified => 'Unverified';

  @override
  String autofillBadgeTooltipAppAndSite(Object appId, Object host) {
    return 'Linked to $appId and saved for $host';
  }

  @override
  String autofillBadgeTooltipApp(Object appId) {
    return 'Linked to $appId';
  }

  @override
  String autofillBadgeTooltipAlsoSavedForUnowned(Object host) {
    return 'Also saved for $host, which this app doesn\'t own.';
  }

  @override
  String autofillBadgeTooltipExact(Object host) {
    return 'Saved for $host';
  }

  @override
  String autofillBadgeTooltipDomain(Object host) {
    return 'Saved for $host, a different address on the same domain';
  }

  @override
  String autofillBadgeTooltipUnverifiedSite(Object host) {
    return 'Saved for $host, but we couldn\'t verify the app asking for it';
  }

  @override
  String autofillBadgeTooltipUnverifiedApp(Object appId) {
    return 'Linked to $appId, but we couldn\'t reliably identify this app';
  }

  @override
  String autofillWarningDomainNotOwnedByApp(Object domain) {
    return 'This app is showing a page from $domain, which Android could not confirm it owns. That\'s normal for apps that use a separate sign-in service, but it is also how a fake app would look. Entries linked to this app are marked as matches. Entries linked only to $domain are marked Unverified.';
  }

  @override
  String autofillWarningUnrecognisedBrowser(Object domain) {
    return 'This browser isn\'t one we recognise, so we can\'t confirm the page really is $domain. Check the app before filling.';
  }

  @override
  String get autofillWarningAppIdFromTitle =>
      'Android didn\'t tell us which app this is. The ID shown is a best guess from the window title, which the app controls. Check the app is genuine before filling.';

  @override
  String get autofillWarningWebContentNotVerifiable =>
      'This app shows web content that this version of Android cannot verify. Only entries linked to the app are shown as matches.';

  @override
  String get autofillWarningNoIdentity => 'Android did not tell us which app or website is asking.';

  @override
  String get autofillConfirmUnverifiedTitle => 'Fill into an unidentified target?';

  @override
  String get autofillConfirmUnverifiedBody =>
      'We can\'t tell which app or website will receive your details. Only continue if you are sure you want to share this entry with whatever is asking for it.';

  @override
  String get autofillChipReportedByApp => 'Reported by app';

  @override
  String get autofillChipReportedByAppHint =>
      'Android didn\'t tell us which app this is, so this is the ID the app reported about itself. Any app can report any ID.';

  @override
  String get autofillChipBestGuess => 'Best guess';

  @override
  String get autofillChipBestGuessHint =>
      'Android didn\'t tell us which app this is, so this ID is a best guess from the window title, which the app controls.';

  @override
  String get autofillChipLinkSettingOnly => 'Link setting only';

  @override
  String get autofillChipLinkSettingOnlyHint =>
      'You let this app open links for this website, but Android hasn\'t confirmed that the app owns it.';

  @override
  String get autofillChipCantCheck => 'Can\'t check';

  @override
  String get autofillChipWontBeFilled => 'Won\'t be filled';

  @override
  String autofillClaimsToBeApp(Object appId) {
    return 'in an app that says it is $appId';
  }

  @override
  String autofillAlsoOnPage(Object domains) {
    return 'On a page that also shows $domains (these won\'t be filled)';
  }

  @override
  String autofillAlsoOnPageMore(Object domains, Object count) {
    return 'On a page that also shows $domains and $count more (these won\'t be filled)';
  }

  @override
  String autofillWebContentFrom(Object domains) {
    return 'Web content from $domains';
  }

  @override
  String get autofillWebContentUnidentified => 'Web content from an unidentified website';

  @override
  String autofillEmbeddedSiteHint(Object focused, Object other) {
    return 'Your details will go to $focused, not $other. Entries saved only for $other aren\'t matched.';
  }

  @override
  String autofillWarningAppIdSelfReported(Object appId) {
    return 'This app reported its own ID ($appId) because Android didn\'t supply one. A fake app could report any ID, so check it is genuine before filling.';
  }

  @override
  String autofillWarningDomainUserSelectedOnly(Object domain) {
    return 'You allowed this app to open $domain links, but Android hasn\'t confirmed the app owns $domain. Any app can ask you to change that setting, so it isn\'t proof the page is genuine.';
  }

  @override
  String autofillWarningDomainUncheckable(Object domain) {
    return 'Android didn\'t tell us which app is showing $domain, so we can\'t confirm the page is genuine.';
  }

  @override
  String get autofillWarningFocusedDomainUnknownApp =>
      'This app also shows web content. Only the app\'s own fields will be filled, not the web pages.';

  @override
  String get autofillWarningFocusedDomainUnknown =>
      'We can\'t tell which website you are filling in, so fields on these web pages won\'t be filled.';

  @override
  String get autofillWarningWebContentNotVerifiableBrowser =>
      'This version of Android can\'t tell us which website this browser is showing, so no entries are shown as matches. Check the address bar before filling.';

  @override
  String autofillSaveWarningDomainNotOwnedByApp(Object domain) {
    return 'This app is showing a page from $domain, which Android could not confirm it owns. That\'s normal for apps that use a separate sign-in service, but it is also how a fake app would look. The new entry will be linked to this app but not to $domain.';
  }

  @override
  String autofillSaveWarningUnrecognisedBrowser(Object domain) {
    return 'This browser isn\'t one we recognise, so we can\'t confirm the page really is $domain. The new entry won\'t be linked to $domain.';
  }

  @override
  String autofillSaveWarningDomainUserSelectedOnly(Object domain) {
    return 'You allowed this app to open $domain links, but Android hasn\'t confirmed the app owns $domain. Any app can ask you to change that setting, so the new entry won\'t be linked to $domain.';
  }

  @override
  String autofillSaveWarningDomainUncheckable(Object domain) {
    return 'Android didn\'t tell us which app is showing $domain, so we can\'t confirm the page is genuine. The new entry won\'t be linked to $domain.';
  }

  @override
  String autofillSaveWarningAppIdSelfReported(Object appId) {
    return 'This app reported its own ID ($appId) because Android didn\'t supply one. A fake app could report any ID, so the new entry won\'t be linked to it.';
  }

  @override
  String get autofillSaveWarningAppIdFromTitle =>
      'Android didn\'t tell us which app this is. We could only guess from the window title, which the app controls, so the new entry won\'t be linked to any app.';

  @override
  String get autofillSaveWarningWebContentNotVerifiable =>
      'This app shows web content that this version of Android cannot verify, so the new entry won\'t be linked to any website.';

  @override
  String get autofillSaveWarningWebContentNotVerifiableBrowser =>
      'This version of Android can\'t tell us which website this browser is showing, so the new entry won\'t be linked to any website.';

  @override
  String get autofillSaveWarningFocusedDomainUnknownApp =>
      'This app also shows web content. The new entry will be linked to the app only, not to any of the websites.';

  @override
  String get autofillSaveWarningFocusedDomainUnknown =>
      'We can\'t tell which website these details were entered on, so the new entry won\'t be linked to any website.';

  @override
  String get autofillSaveWarningNoIdentity =>
      'Android did not tell us which app or website is asking to save these details, so the new entry won\'t be linked to either.';

  @override
  String get autofillConfirmUnverifiedTargetTitle => 'Fill into an unverified app or website?';

  @override
  String autofillConfirmUnverifiedTargetBody(Object target) {
    return 'We couldn\'t verify that $target is genuine. Only continue if you are sure you want to share this entry with it.';
  }

  @override
  String autofillConfirmUnverifiedSiteMatchBody(Object host, Object appId) {
    return 'This entry is saved for $host, but Android couldn\'t confirm that $appId owns that website. A fake app could show a copy of the site to collect your details. Only continue if you trust this app.';
  }

  @override
  String autofillBadgeTooltipUnverifiedSiteUserSelected(Object host) {
    return 'Saved for $host. You let this app open $host links, but Android hasn\'t confirmed it owns that site.';
  }

  @override
  String autofillBadgeTooltipSelfReportedApp(Object appId) {
    return 'Linked to $appId, but that ID was reported by the app itself so it could be fake';
  }

  @override
  String get downloadStarted => 'Download started';

  @override
  String get openWithDefaultApp => 'Open with default app';

  @override
  String get openWithDefaultAppError =>
      'Sorry, we could not find an app to open this file with. Use Export to save it instead.';

  @override
  String get otpPasteExplainer =>
      'Paste the secret key (base32 text) or the full otpauth:// link that the website shows. If you only have a QR code, import it from an image file such as a screenshot.';

  @override
  String get otpImportQrFromImage => 'Import QR code from image...';

  @override
  String get otpPasteQrFromClipboard => 'Paste QR code image';

  @override
  String get otpQrImageNotFound =>
      'We could not find a QR code in that image. Try a clearer or larger image that contains only the QR code.';

  @override
  String get localOnlyAgree3Desktop =>
      '. We\'ll remember this until you uninstall the app or delete its data folder. You MUST avoid deleting that data or you will also delete the passwords, usernames and other data you store in the app!';

  @override
  String get localOnlyAgree3Web =>
      '. We\'ll remember this until you clear the data that this website has stored in your browser. Your browser may also delete it on its own, for example in a private window or after a long time without a visit. You MUST avoid clearing site data or you will also delete the passwords, usernames and other data you store in the app!';

  @override
  String get localOnlyIntroDesktop =>
      'Kee Vault supports one free user on your computer. The passwords you store into your Vault will be held securely on only this computer so you should ensure that you do not delete the app\'s data and that you take regular backups.';

  @override
  String get localOnlyIntroWeb =>
      'Kee Vault supports one free user in this browser. The passwords you store into your Vault will be held securely in only this browser, so you should ensure that you do not clear this website\'s data and that you take regular backups by exporting your Vault.';

  @override
  String get needsInternetConnection =>
      'This needs an internet connection. Please check your connection and try again.';

  @override
  String get accountManagementNotAvailableOnDev => 'Not available on dev';

  @override
  String get accountManagementPopupBlocked =>
      'Your browser blocked the new tab. Please allow pop-ups for this site and try again.';

  @override
  String get vaultLockedUnavailable => 'Unlock your vault to use this.';

  @override
  String get accountManagementFailed =>
      'Sorry, we could not open the account management site. Please try again in a moment, or sign out and in again if the problem continues.';

  @override
  String get refreshSubscriptionStatus => 'Refresh subscription status';

  @override
  String get addPaymentDetails => 'Add payment details';

  @override
  String get reactivateSubscription => 'Reactivate subscription';

  @override
  String get trialRegistrationPricing =>
      'The Kee Vault service does cost us money to run so after a free trial we request a small yearly contribution. You can add your payment details at any time during the trial.';

  @override
  String trialRegistrationWelcome(Object date) {
    return 'Welcome! Your free trial currently ends on $date. Add your payment details any time before then to keep using Kee Vault.';
  }

  @override
  String get subscriptionStatusRefreshed => 'Subscription status updated';

  @override
  String get autoLockSettingsGroup => 'Auto-lock';

  @override
  String get autoLockIdle => 'Lock after being idle for';

  @override
  String get autoLockNever => 'Never';

  @override
  String autoLockMinutes(num minutes) {
    String _temp0 = intl.Intl.pluralLogic(minutes, locale: localeName, other: '$minutes minutes', one: '1 minute');
    return '$_temp0';
  }

  @override
  String autoLockHours(num hours) {
    String _temp0 = intl.Intl.pluralLogic(hours, locale: localeName, other: '$hours hours', one: '1 hour');
    return '$_temp0';
  }

  @override
  String get autoLockOnOsLock => 'Lock when the computer is locked';

  @override
  String get autoLockOnHide => 'Lock when the window or tab is hidden';

  @override
  String get clipboardSettingsGroup => 'Clipboard';

  @override
  String get clipboardClearAfter => 'Clear copied passwords after';

  @override
  String get clipboardClearDescription =>
      'Copied passwords and codes are removed from the clipboard after this time, if they are still there when it ends.';

  @override
  String get clipboardClearNever => 'Never';

  @override
  String clipboardClearSeconds(num seconds) {
    String _temp0 = intl.Intl.pluralLogic(seconds, locale: localeName, other: '$seconds seconds', one: '1 second');
    return '$_temp0';
  }

  @override
  String clipboardClearMinutes(num minutes) {
    String _temp0 = intl.Intl.pluralLogic(minutes, locale: localeName, other: '$minutes minutes', one: '1 minute');
    return '$_temp0';
  }

  @override
  String get autoLockSaveFailed => 'Kee Vault could not save your changes so it has not locked. Please save manually.';

  @override
  String get savedDuringLockLabel => 'Saved during lock';

  @override
  String get importMayTakeAWhile => 'Opening your file. This may take a while.';

  @override
  String get accResetForgotPassword => 'Forgot password';

  @override
  String get accResetOhNo => 'Oh no!';

  @override
  String get accResetDesc1 =>
      'Unlike most online services, Kee Vault never knows your master password and can never access anything within your Vault so a forgotten password means the data inside your Vault is gone forever.';

  @override
  String get accResetDesc2 =>
      'There are no \"back doors\" we can open for you, no matter how much beer and cake you offer us!';

  @override
  String get accResetDesc3 =>
      'Maybe sleep on it and see if you can remember it later. If that doesn\'t help you can reset your account to a new and empty vault to get started again.';

  @override
  String get accResetDesc5 => 'To start the reset process, enter your email address below.';

  @override
  String get accResetDesc6 =>
      'An email will be sent to the address entered above providing the owner of the email account with instructions for the next step in the reset process.';

  @override
  String get accResetIUnderstand => 'I understand that this operation will delete everything within my Kee Vault';

  @override
  String get accResetSendEmail => 'Send Reset email';

  @override
  String get accResetStarted => 'Reset Started';

  @override
  String get accResetCheckEmails => 'Please check your emails to continue.';

  @override
  String get accResetVaultReset => 'Vault Reset';

  @override
  String accResetTimeLimit(Object minutes) {
    return 'You have $minutes minutes to complete this final step.';
  }

  @override
  String get accResetChooseNewPassword => 'Choose a new secure (but memorable!) password and enter it twice below.';

  @override
  String get accResetIKnow =>
      'I know that all passwords and information stored in my Kee Vault will be permanently deleted now.';

  @override
  String get accResetResetMyVault => 'Reset my Kee Vault';

  @override
  String get accResetLinkExpired => 'Link expired';

  @override
  String get accResetLinkExpiredDetails =>
      'Sorry, the reset link you followed has expired so you will need to start the reset process again. Next time please complete the process within one hour.';

  @override
  String get accResetNeedsSubscription =>
      'We have reset your account but your subscription needs to be re-enabled before your new Vault can be created. Sign in again to continue.';

  @override
  String get accResetFinished =>
      'Your account has been reset. Sign in with your new password to open your new, empty Vault.';

  @override
  String get accResetFailed =>
      'Something went wrong and your account has not been reset. Please try again in a moment, and check your emails for confirmation if applicable. If it keeps happening ask on the community forum: https://forum.kee.pm';

  @override
  String get startupLinkVerificationSuccess => 'Thanks! Email verification was successful';

  @override
  String get startupLinkVerificationFailure =>
      'Email verification did not work. Please ensure the link you click on or copy/paste is not cut off and does not contain extra characters after the end.';

  @override
  String get startupLinkDemoUnavailable => 'The demo Vault is not available in this version yet.';

  @override
  String get startupLinkPleaseSignIn => 'Please sign in to continue.';

  @override
  String get selectAnEntry => 'Select an entry';

  @override
  String get selectAnEntryHint => 'Choose an entry from the list to view or edit it, or create a new one.';

  @override
  String get copyUsername => 'Copy username';

  @override
  String get copyPassword => 'Copy password';

  @override
  String get copyUrl => 'Copy URL';

  @override
  String get copyTotp => 'Copy one-time password';

  @override
  String get editEntry => 'Edit';

  @override
  String get entryCopied => 'Copied';

  @override
  String get nothingToCopy => 'There is nothing to copy';

  @override
  String get confirmDeleteEntry => 'Delete this entry? It will be moved to the bin.';

  @override
  String get confirmDeleteEntryPermanently => 'Permanently delete this entry? This cannot be undone.';

  @override
  String get showFilters => 'Show filters';

  @override
  String get hideFilters => 'Hide filters';

  @override
  String get entryListPane => 'Entries';

  @override
  String get entryDetailPane => 'Entry details';

  @override
  String get filtersPane => 'Filters';

  @override
  String get menuEntry => 'Entry';

  @override
  String get menuVault => 'Vault';

  @override
  String get updateReadyBanner => 'An update is ready. Restart Kee Vault to apply it.';

  @override
  String get updateRestart => 'Restart';

  @override
  String get updateNotApplied =>
      'Your vault could not be saved and locked, so the update was not applied. Please save your changes and try again.';

  @override
  String get accountChangeSaveFirst => 'You have unsaved changes. Please save your vault first, then try again.';

  @override
  String get accountChangeWaitForSync =>
      'Please wait a moment until background vault updates have completed, then try again.';

  @override
  String get offlineIndicator => 'Offline. Changes are saved on this device and will sync when you reconnect.';

  @override
  String get otherTabTitle => 'Kee Vault is open in another tab';

  @override
  String get otherTabBody =>
      'Only one tab can work with your vault at a time, so that changes made in different tabs cannot overwrite each other.';

  @override
  String get useHereInstead => 'Use here instead';

  @override
  String get screenLoadFailed => 'This screen could not be loaded.';

  @override
  String get webStorageGroup => 'Storage in this browser';

  @override
  String get webStoragePersistent =>
      'Protected. Your browser has agreed not to delete this site\'s data automatically.';

  @override
  String get webStoragePartlyProtectedFree =>
      'Partly protected. Your browser has agreed not to delete this site\'s data automatically, but it can still be lost, for example if you clear site data or lose this device. Export a backup regularly.';

  @override
  String get webStorageNotPersistent =>
      'Not protected. Your browser may delete this site\'s data without asking, for example when it is short of space.';

  @override
  String get webStorageUnknown => 'Checking whether your browser protects this site\'s data.';

  @override
  String freeVaultLastBackup(Object date) {
    return 'Last backup: $date';
  }

  @override
  String get freeVaultNeverBackedUp => 'You have not exported a backup of this vault yet.';

  @override
  String get freeVaultExportBackup => 'Export backup';

  @override
  String get freeVaultBackupReminder =>
      'Your free vault exists only in this browser. Export a backup now, or create a Kee Vault account to keep a protected copy online.';

  @override
  String get freeVaultBackupReminderUnprotected =>
      'Your free vault exists only in this browser, and the browser has not promised to keep it. Export a backup now, or create a Kee Vault account to keep a protected copy online.';

  @override
  String get freeVaultBackupNow => 'Export backup now';

  @override
  String get freeVaultRemindTomorrow => 'Remind me tomorrow';

  @override
  String get webFreeVaultWarningTitle => 'Please read: this vault lives only in this browser';

  @override
  String get webFreeVaultWarning1 => 'The vault will exist only in this browser on this device.';

  @override
  String get webFreeVaultWarning2 =>
      'Your browser may delete it, for example if you clear site data, use a private window, or (in Safari) do not visit for seven days.';

  @override
  String get webFreeVaultWarning3 => 'Kee Vault cannot recover a vault that has been deleted.';

  @override
  String get webFreeVaultWarning4 => 'Create a Kee Vault account, or export a backup regularly, to stay safe.';

  @override
  String get webFreeVaultPersistenceDenied =>
      'Your browser refused to protect this vault from automatic deletion, so the risk is higher than usual.';

  @override
  String get webFreeVaultPersistenceGranted =>
      'Your browser has agreed not to delete this site\'s data automatically. You can still lose the vault by clearing site data.';

  @override
  String get webFreeVaultAck => 'I understand that this vault could be lost';

  @override
  String get quitAnywayTitle => 'Your changes could not be saved';

  @override
  String get quitAnywayContent =>
      'Kee Vault could not save your latest changes to this computer. Quit anyway (discard changes)?';

  @override
  String get quitAnywayConfirm => 'Quit and discard';

  @override
  String get quitAnywayKeepOpen => 'Keep open';

  @override
  String get menuWindow => 'Window';

  @override
  String get mainMenu => 'Main menu';

  @override
  String get sortEntries => 'Sort entries';

  @override
  String get newEntryShort => 'Entry';

  @override
  String get introWideFilters => 'Filter by group, label, colour and text';

  @override
  String get introWideFiltersHidden => 'Show the filters to filter by group, label, colour and text';

  @override
  String get introWideSearchSort => 'Search and sort your entries';

  @override
  String get introWideEntries => 'Your password entries';

  @override
  String get importFromAnotherApp => 'Import from another app';

  @override
  String get importFromAnotherAppSubtitle =>
      'Passwords exported from another password manager, browser or spreadsheet.';

  @override
  String get importFormatCsv => 'CSV file';

  @override
  String get importFormatCsvSubtitle => 'Any app or spreadsheet';

  @override
  String get importFormat1Password => '1Password';

  @override
  String get importFormat1PasswordSubtitle => '.1pux or .csv';

  @override
  String get importFormatBitwarden => 'Bitwarden';

  @override
  String get importFormatBitwardenSubtitle => '.json or .csv';

  @override
  String get importFormatDashlane => 'Dashlane';

  @override
  String get importFormatDashlaneSubtitle => '.zip or .csv';

  @override
  String get importFormatLastPass => 'LastPass';

  @override
  String get importFormatLastPassSubtitle => '.csv';

  @override
  String get importFormatChrome => 'Google Password Manager / Chrome';

  @override
  String get importFormatChromeSubtitle => 'Also Edge, Brave and other Chromium browsers (.csv)';

  @override
  String get importFormatFirefox => 'Firefox';

  @override
  String get importFormatFirefoxSubtitle => '.csv from desktop Firefox';

  @override
  String get importFormatApple => 'Apple Passwords';

  @override
  String get importFormatAppleSubtitle => '.csv';

  @override
  String get importChooseFile => 'Choose file';

  @override
  String get importChooseDifferentFile => 'Choose a different file';

  @override
  String get importReading => 'Reading file…';

  @override
  String get importing => 'Importing…';

  @override
  String get importNothingToImport => 'Nothing to import';

  @override
  String importPreviewSummary(num count, num groups) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count entries', one: '1 entry');
    String _temp1 = intl.Intl.pluralLogic(groups, locale: localeName, other: '$groups groups', one: '1 group');
    return '$_temp0 in $_temp1';
  }

  @override
  String importFirstTitles(num count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'First $count entries', one: 'First entry');
    return '$_temp0';
  }

  @override
  String importConfirm(num count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count entries', one: '1 entry');
    return 'Import $_temp0';
  }

  @override
  String importSkippedSummary(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items will not be imported',
      one: '1 item will not be imported',
    );
    return '$_temp0';
  }

  @override
  String get importWarnings => 'Warnings';

  @override
  String importKindLogin(num count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count logins', one: '1 login');
    return '$_temp0';
  }

  @override
  String importKindNote(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count secure notes',
      one: '1 secure note',
    );
    return '$_temp0';
  }

  @override
  String importKindCard(num count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count cards', one: '1 card');
    return '$_temp0';
  }

  @override
  String importKindIdentity(num count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count identities', one: '1 identity');
    return '$_temp0';
  }

  @override
  String importKindBankAccount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count bank accounts',
      one: '1 bank account',
    );
    return '$_temp0';
  }

  @override
  String importKindDocument(num count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count documents', one: '1 document');
    return '$_temp0';
  }

  @override
  String importKindSshKey(num count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count SSH keys', one: '1 SSH key');
    return '$_temp0';
  }

  @override
  String importKindWifi(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Wi-Fi networks',
      one: '1 Wi-Fi network',
    );
    return '$_temp0';
  }

  @override
  String importKindOther(num count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count other items', one: '1 other item');
    return '$_temp0';
  }

  @override
  String get importPasswordLabel => 'File password';

  @override
  String get importPasswordPrompt =>
      'This file is protected with a password. Enter the password you chose when you exported it.';

  @override
  String get importWrongPassword => 'That password is not correct. Try again.';

  @override
  String importLooksLike(Object format) {
    return 'This looks like a $format export.';
  }

  @override
  String importAsFormat(Object format) {
    return 'Import as $format';
  }

  @override
  String get importPlaintextWarning =>
      'This file contains your passwords without any protection. Delete it (and empty the bin) once the import has finished.';

  @override
  String get importDeleteExportReminder =>
      'The file you exported contains your passwords without any protection. Delete it, and empty the bin, now that the import has finished.';

  @override
  String get importCsvColumnsIntro =>
      'The first line of the file must be a header line naming the columns below. Only the first four columns are required.';

  @override
  String get importCsvTableColumn => 'Column';

  @override
  String get importCsvTableRequired => 'Required';

  @override
  String get importCsvTableBecomes => 'Becomes';

  @override
  String get importCsvTableAlternatives => 'Also accepted';

  @override
  String get importCsvYes => 'Yes';

  @override
  String get importCsvNo => 'No';

  @override
  String get importCsvDescTitle => 'The name of the entry';

  @override
  String get importCsvDescUserName => 'The user name or login';

  @override
  String get importCsvDescPassword => 'The password';

  @override
  String get importCsvDescUrl => 'The web address the entry is for';

  @override
  String get importCsvDescNotes => 'Free text, stored as the entry\'s notes';

  @override
  String get importCsvDescGroup => 'The group the entry goes in (a single level)';

  @override
  String get importCsvDescTags => 'Tags, separated by commas';

  @override
  String get importCsvDescOther => 'Any other column becomes a custom field with that name';

  @override
  String get importCsvRules =>
      'The first line must be the header line.\nColumn order does not matter, and header names are not case-sensitive.\nCommas, semicolons or tabs are accepted as separators.\nA value that contains a comma, a double quote or a line break must be in double quotes, and a double quote inside it is written as two double quotes (\"\").\nUTF-8 is preferred.';

  @override
  String get importCsvExampleTitle => 'Example';

  @override
  String get importCsvSpreadsheetTip => 'Most spreadsheet apps can save in this format: choose CSV UTF-8.';

  @override
  String get importLastPassInstructions1 => 'Sign in to the LastPass web vault in a desktop browser.';

  @override
  String get importLastPassInstructions2 =>
      'Open Advanced Options (the More Options menu), then choose Advanced, then Export.';

  @override
  String get importLastPassInstructions3 =>
      'Choose the option to export as a CSV file, enter your master password if asked, and save the file.';

  @override
  String get importLastPassInstructions4 => 'Choose the saved file below.';

  @override
  String get import1PasswordInstructions1 => 'In 1Password 8 on your computer, choose File, then Export.';

  @override
  String get import1PasswordInstructions2 =>
      'Choose the account and vault to export, then choose the format: 1PUX or CSV. 1PUX keeps more of your data, including attachments. CSV does not.';

  @override
  String get import1PasswordInstructions3 =>
      'Confirm with your account password or biometrics if asked, then save the file.';

  @override
  String get import1PasswordInstructions4 => 'Choose the saved file below.';

  @override
  String get importBitwardenInstructions1 => 'Sign in to the Bitwarden web vault in a desktop browser.';

  @override
  String get importBitwardenInstructions2 => 'Choose Tools, then Export vault.';

  @override
  String get importBitwardenInstructions3 =>
      'Choose the file format: .json, .csv, or encrypted .json. For encrypted .json, choose Password protected. Account restricted exports cannot be imported here.';

  @override
  String get importBitwardenInstructions4 => 'Enter your master password to confirm, then save the file.';

  @override
  String get importBitwardenInstructions5 => 'Choose the saved file below.';

  @override
  String get importDashlaneInstructions1 => 'In the Dashlane app, open Settings, then choose Export data.';

  @override
  String get importDashlaneInstructions2 =>
      'Choose Export as CSV. This saves a .zip file. Do not use the encrypted .dash option, which Kee Vault cannot read.';

  @override
  String get importDashlaneInstructions3 => 'Confirm with your master password if asked, then save the file.';

  @override
  String get importDashlaneInstructions4 => 'Choose the saved file below.';

  @override
  String get importChromeInstructions1 =>
      'In Chrome, open Google Password Manager at chrome://password-manager/settings, or at passwords.google.com.';

  @override
  String get importChromeInstructions2 =>
      'Choose Export passwords and confirm with your device or Google account if asked.';

  @override
  String get importChromeInstructions3 => 'Save the CSV file, then choose it below.';

  @override
  String get importChromeInstructions4 => 'Edge, Brave, Opera, Vivaldi and Arc produce the same kind of file.';

  @override
  String get importFirefoxInstructions1 => 'On a computer, open Firefox and go to about:logins.';

  @override
  String get importFirefoxInstructions2 => 'Choose the More options (...) menu, then Export Logins.';

  @override
  String get importFirefoxInstructions3 => 'Confirm with your computer password if asked, then save the CSV file.';

  @override
  String get importFirefoxInstructions4 =>
      'Firefox on Android and iOS cannot export passwords. If your passwords are only there, sync them to desktop Firefox first, then export on the computer.';

  @override
  String get importAppleInstructions1 => 'On a Mac, open the Passwords app.';

  @override
  String get importAppleInstructions2 => 'Choose File, then Export All Passwords.';

  @override
  String get importAppleInstructions3 =>
      'Confirm with your Mac login password or Touch ID if asked, then save the CSV file.';

  @override
  String get importAppleInstructions4 => 'Choose the saved file below.';

  @override
  String importErrorMissingColumns(Object columns) {
    return 'The first line of this file has no column for $columns. Check that the file has a header line naming these columns, then try again.';
  }

  @override
  String get importErrorNoRows => 'There are no rows to import in this file.';

  @override
  String get importErrorNotZip =>
      'This file should be a zip archive, but it could not be opened. Check that it was not damaged or changed when it was downloaded or copied.';

  @override
  String get importErrorUnrecognised =>
      'Kee Vault does not recognise this file. Check that you chose the export from the app you expected, or import it as a CSV file.';

  @override
  String get importErrorBitwardenAccountRestricted =>
      'This export is locked to your Bitwarden account. Export again choosing \"Password protected\" or unencrypted JSON.';

  @override
  String get importErrorDashlaneEncrypted =>
      'This is Dashlane\'s encrypted archive. Export a CSV zip from Dashlane instead.';

  @override
  String get importErrorTooLarge =>
      'This file is too large to import. Kee Vault can import files up to 100 MB, or zip archives that unpack to 200 MB or less.';

  @override
  String importErrorUnterminatedQuote(Object row) {
    return 'A quoted value that starts on row $row is never closed. Check the double quotes on that row and the rows after it.';
  }

  @override
  String get importErrorUnsupportedEncoding =>
      'This file uses a text encoding that Kee Vault cannot read. Save it again as CSV UTF-8.';

  @override
  String get importErrorGeneric =>
      'Sorry, this file could not be imported. Check that it is an export from the app you chose. If it keeps happening, ask on the community forum.';

  @override
  String get importIssueNotUtf8 =>
      'This file is not UTF-8 encoded, so it was read as Windows text. Check passwords and names that contain accented or non-English characters.';

  @override
  String importIssueRowTooShort(Object row) {
    return 'Row $row has fewer values than the header line. The missing values were left empty.';
  }

  @override
  String importIssueRowTooLong(Object row) {
    return 'Row $row has more values than the header line. The extra values were ignored.';
  }

  @override
  String get importIssueOtpNotRecognised =>
      'Some one-time codes were not recognised. They were kept unchanged in a field named TOTP (not recognised).';

  @override
  String get importIssueUrlNotRecognised =>
      'Some values in the URL column were not web addresses, so they were not imported as links.';

  @override
  String get importIssueHtmlEntitiesDecoded =>
      'Some values contained HTML codes such as &amp;. They were converted back to the characters they stand for.';

  @override
  String get importIssueSkippedEmptyRow => 'Empty rows were skipped.';

  @override
  String get importIssueSkippedFirefoxAccount =>
      'Firefox Account sync records were not imported. They are not saved passwords.';

  @override
  String get importIssueSkippedTrashed => 'Items in the trash or bin were not imported.';

  @override
  String get importIssueSkippedPasskey => 'Passkeys were not imported.';

  @override
  String get importIssueSkippedUnsupported => 'Items of a type that Kee Vault cannot import were skipped.';

  @override
  String get importIssuePasskeyKeptKeeCanUse =>
      'Passkeys were kept in their entries as KeePassXC-style attributes. Kee can use ES256 passkeys through the browser extension.';

  @override
  String get importIssueSteamOtp =>
      'Some Steam codes could not be converted to one-time codes, so they were kept as a custom field.';

  @override
  String get importIssueIosAppDropped =>
      'iOS app links were not imported, because Kee Vault only matches Android apps.';

  @override
  String get importIssueFormFillProfiles => 'Form-fill profiles (saved addresses and names) were not imported.';

  @override
  String get importIssueLargeAttachments =>
      'The attachments add more than 10 MB to your vault, which may slow down syncing.';

  @override
  String get importIssueControlCharsRemoved => 'Some invisible control characters were removed from values.';

  @override
  String get importIssueOther => 'Some values in this file could not be imported exactly as they are.';

  @override
  String importGroupName(Object source, Object dateTime) {
    return 'Imported from $source $dateTime';
  }

  @override
  String get keeBrowserExtensionGroup => 'Kee browser extension';

  @override
  String get keeStatusStarting => 'Starting the connection to Kee.';

  @override
  String get keeStatusInactive => 'Another Kee Vault tab is connected to Kee. Kee Vault uses Kee in one tab at a time.';

  @override
  String get keeStatusWaiting => 'Looking for Kee in this browser.';

  @override
  String get keeStatusNotDetected =>
      'Kee was not found in this browser, or it is an older version that cannot connect to Kee Vault. Install or update Kee from one of these links, then reload this page and keep it open.';

  @override
  String get keeStatusNeedsUpdate =>
      'This version of Kee is too old to connect to Kee Vault. Update Kee from one of these links, then reload this page.';

  @override
  String get keeStatusEnabling => 'Connecting to Kee.';

  @override
  String get keeStatusConnected => 'Connected to Kee.';

  @override
  String get keeInstallChromium => 'Chrome, Edge, Brave and other Chromium browsers';

  @override
  String get keeInstallFirefox => 'Firefox';

  @override
  String get keeTutorial => 'Tutorial';

  @override
  String get keeKeepOpenAdvice =>
      'Keep Kee Vault open in a pinned tab or as an installed app. In Chrome you can also add this site to \'Always keep these sites active\'.';

  @override
  String get keeEnableTitle => 'Connect Kee to Kee Vault';

  @override
  String get keeEnableDescription => 'Let the Kee browser extension connect to Kee Vault on this computer.';

  @override
  String get keePortTitle => 'Port';

  @override
  String get keePortDescription => 'Kee must use the same port. The default is 12546.';

  @override
  String get keePortInvalid => 'Enter a port number from 1024 to 65535.';

  @override
  String get keePasskeysTitle => 'Allow the Kee browser extension to use passkeys stored in this vault';

  @override
  String get keePasskeysDescription =>
      'Kee can create and sign in with passkeys kept in this vault. Turn this off to stop Kee using them.';

  @override
  String get keeServerStatusOff => 'Off. Kee cannot connect to Kee Vault.';

  @override
  String keeServerStatusRunning(Object port, Object count) {
    return 'Listening on port $port. Connected Kee clients: $count.';
  }

  @override
  String keeServerStatusPortConflict(Object port) {
    return 'Port $port is used by another program, probably KeePass with KeePassRPC. Close that program, or choose another port.';
  }

  @override
  String get keeServerStatusFailed => 'Kee Vault could not start the connection for Kee.';

  @override
  String get keePairedClientsTitle => 'Paired Kee clients';

  @override
  String get keePairedClientsNone => 'No Kee client is paired with Kee Vault.';

  @override
  String keePairedClientExpiry(Object date) {
    return 'Expires $date';
  }

  @override
  String get keeRevoke => 'Revoke';

  @override
  String keeRevokeConfirm(Object client) {
    return 'Revoke ‘$client’? Kee will have to be connected again before it can use Kee Vault.';
  }

  @override
  String get keeNoSecureStorage =>
      'Your system has no secure storage for Kee\'s connection keys, so Kee must be connected again each time Kee Vault starts.';

  @override
  String get keeIconConnected => 'Connected to Kee';

  @override
  String get keeIconWaiting => 'Waiting for Kee';

  @override
  String get keeIconNotDetected => 'Kee was not found in this browser, or needs to be updated';

  @override
  String get keeIconNeedsUpdate => 'Kee needs to be updated';

  @override
  String get keeIconFailed => 'Kee cannot connect to Kee Vault. Open Settings for details.';

  @override
  String get keeUnlockBanner => 'Kee wants to fill in a form. Unlock Kee Vault to continue.';

  @override
  String get keePairingTitle => 'Connect Kee';

  @override
  String get keePairingExplanation =>
      'Enter this code in Kee to connect it to Kee Vault. Only do this if you just asked Kee to connect.';

  @override
  String get keePairingUnnamedClient => 'A program that did not give a valid name. Be careful.';

  @override
  String get keePairingNoDescription => 'The program did not describe itself. Be careful.';

  @override
  String keeProblemInvalidRegex(Object title) {
    return 'Kee could not use the URL settings of ‘$title’: a regular expression is not valid.';
  }

  @override
  String keeProblemInvalidConfiguration(Object title) {
    return 'Kee could not read the Kee settings of ‘$title’, so it used the defaults.';
  }

  @override
  String get keePortConflictTitle => 'Kee cannot connect';

  @override
  String keePortConflictBody(Object port) {
    return 'Kee Vault cannot listen for Kee on port $port because another program, probably KeePass with KeePassRPC, is using it. Close that program, or choose another port in Settings (Kee must then use the same port).';
  }

  @override
  String get keeOpenSettings => 'Open Settings';

  @override
  String get keeServerFailed => 'Kee Vault could not start the connection for Kee.';

  @override
  String get supportMessagesTitle => 'Private message to the Kee Vault team';

  @override
  String get supportMessagesHelpIntro =>
      'If you need to contact the Kee Vault team about something that can\'t be discussed in public, you can send us a private message.';

  @override
  String get supportMessagesOpen => 'Private messages';

  @override
  String get supportGateTitle => 'Before you send a private message';

  @override
  String get supportGateForum =>
      'The community forum is the right place for help, bug reports, feedback and feature requests. Many questions are already answered there and everyone benefits from the answers.';

  @override
  String get supportGateSubscription =>
      'You don\'t need to contact us to change or cancel your subscription. You can do that yourself in Settings → Change or Cancel Subscription.';

  @override
  String get supportGatePrivate =>
      'Only send a private message if your issue involves information that you can\'t share in public. We may not be able to reply to every message.';

  @override
  String get supportGateManageSubscription => 'Manage subscription';

  @override
  String get supportGateContinue => 'Continue to private messages';

  @override
  String get supportYourDetails => 'Your details';

  @override
  String get supportFirstName => 'First name';

  @override
  String get supportLastName => 'Last name';

  @override
  String get supportEnableEmails => 'Email me when you reply';

  @override
  String get supportSaveDetails => 'Update details';

  @override
  String get supportMessages => 'Messages';

  @override
  String get supportMessagesExplainer =>
      'You can send the Kee Vault team a secure private message here. We may not be able to respond to all messages but will try to do so for anything that we decide could not reasonably be addressed on the community forum. If we reply you will see the message here, and receive an email notification if you have enabled it.';

  @override
  String get supportNoMessagesYet => 'You haven\'t sent us any messages yet.';

  @override
  String get supportNewMessage => 'New message';

  @override
  String get supportSendMessage => 'Send message';

  @override
  String get supportSenderMe => 'Me';

  @override
  String get supportSenderTeam => 'Kee Vault Support';

  @override
  String get supportMessageUnavailable =>
      'There\'s a message here but we can\'t display it right now. Please use the community forum for assistance.';

  @override
  String get supportCommsError =>
      'Something went wrong. Please try again in a moment, check your emails for confirmation if applicable, or ask for help on the community forum.';

  @override
  String get supportLoadError =>
      'Sorry, we couldn\'t load your messages. Please try again later or use the community forum.';

  @override
  String get supportAccountCreatedTitle => 'Message sent';

  @override
  String get supportDetailsSaved => 'Your details have been saved.';

  @override
  String get kv1RecoveryInProgress => 'Recovering changes from the previous version of Kee Vault...';

  @override
  String get kv1RecoveredChanges => 'Recovered changes from the previous version of Kee Vault';

  @override
  String get kv1RecoveryPasswordRequired =>
      'Some changes you made in the previous version of Kee Vault were never uploaded. Your password has changed since then, so enter the password you used at the time to recover them.';

  @override
  String get kv1RecoveryEnterOldPassword => 'Enter old password';

  @override
  String get kv1RecoveryWrongPassword => 'That password did not open the saved changes. Please try again.';

  @override
  String get kv1RecoveryRecover => 'Recover';

  @override
  String get kv1RecoveryDownloadFile => 'Download file';

  @override
  String get kv1RecoverySkip => 'Skip';

  @override
  String get kv1RecoveryUnmergeable =>
      'Some changes you made in the previous version of Kee Vault were never uploaded and could not be merged into your vault. You can download them as a file and open it with any KeePass compatible app, using the password you had at the time.';

  @override
  String get kv1WelcomeTitle => 'Kee Vault has been updated';

  @override
  String get kv1WelcomeSameAccount =>
      'It is the same account, the same password and the same vault, and the Kee browser extension works as before.';

  @override
  String get kv1WelcomeMenuWide =>
      'Settings, import and export, the password generator, help and sign out are now in the main menu, the button at the top left.';

  @override
  String get kv1WelcomeMenuCompact =>
      'Settings, import and export, the password generator, help and sign out are now in the main menu, the button at the bottom left.';

  @override
  String vaultSettingsTitle(Object name) {
    return '$name settings';
  }

  @override
  String get vaultSettingsSubtitle => 'Settings saved inside this vault, shared by all your devices';

  @override
  String get vaultSettingsSectionVault => 'Vault';

  @override
  String get vaultSettingsName => 'Name';

  @override
  String get vaultSettingsDefaultUserName => 'Default username or email';

  @override
  String get vaultSettingsDefaultUserNameHelper => 'Pre-filled into the username of new entries';

  @override
  String get vaultSettingsSectionHistory => 'Deleted items and history';

  @override
  String get vaultSettingsUseBin => 'Use the bin';

  @override
  String get vaultSettingsBinOffNote => 'Deleted entries and groups are removed permanently';

  @override
  String get vaultSettingsHistoryMaxItems => 'Maximum history items per entry';

  @override
  String get vaultSettingsHistoryMaxSize => 'Maximum history size per entry (KB)';

  @override
  String get vaultSettingsSectionMatching => 'Matching websites and apps';

  @override
  String get defaultForNewEntries => 'Default for new entries';

  @override
  String get vaultSettingsOverrides => 'Overrides for web pages on certain domains';

  @override
  String get vaultSettingsOverridesExplainer =>
      'Pages on these domains use the minimum accuracy chosen here instead of the one set on each entry.';

  @override
  String get vaultSettingsOverridesEmpty => 'No overrides';

  @override
  String get vaultSettingsAddOverrideDomain => 'Domain or web address';

  @override
  String get vaultSettingsOverrideInvalidDomain =>
      'Enter a website address that has a registrable domain, such as example.com';

  @override
  String vaultSettingsOverrideDuplicate(Object domain) {
    return '$domain is already in the list';
  }

  @override
  String vaultSettingsRemoveOverride(Object domain) {
    return 'Remove override for $domain';
  }

  @override
  String get vaultSettingsSectionPlaceholders => 'Placeholders';

  @override
  String get vaultSettingsPlaceholdersSwitch =>
      'Enable placeholder resolution for all fields of all entries by default (NOT recommended)';

  @override
  String get vaultSettingsPlaceholdersWarning =>
      'Enabling placeholder support in the browser extension can increase the risk of information from your vault or computer being collected by malicious or compromised websites.';

  @override
  String get vaultSettingsPlaceholdersMoreInfo => 'More information';

  @override
  String get vaultSettingsSectionBoost => 'Password security boost';

  @override
  String get vaultSettingsBoostExplanation =>
      'If an attacker obtains your encrypted vault data, such as through any offline copy you choose to make, there is a risk that they will be able to access your passwords by rapidly trying billions of possible master passwords. All vaults contain built-in protection against this risk but the level of this protection can be adjusted with this setting. Higher boosts will make opening and saving your vault take longer, especially on low-powered devices like smart phones.';

  @override
  String get vaultSettingsBoostAutoExplanation =>
      'Kee Vault adjusts the setting automatically when you create or change your master password, based upon how secure the password is. To ensure that in the unlikely event of a large-scale automated attack upon multiple vaults the attackers can not gain information to make their task easier, the security boost setting has been partially determined by random chance. For this reason, changes to the strength of your master password will not always result in a corresponding change to this setting.';

  @override
  String get vaultSettingsBoostLevel => 'Security boost';

  @override
  String get vaultSettingsBoostVeryHigh => 'Very high';

  @override
  String get vaultSettingsBoostHigh => 'High';

  @override
  String get vaultSettingsBoostMedium => 'Medium';

  @override
  String get vaultSettingsBoostLow => 'Low';

  @override
  String get vaultSettingsBoostVeryLow => 'Very low';

  @override
  String get vaultSettingsBoostCustom => 'Custom';

  @override
  String vaultSettingsBoostParams(num iterations, Object memory, Object parallelism) {
    String _temp0 = intl.Intl.pluralLogic(
      iterations,
      locale: localeName,
      other: '$iterations iterations',
      one: '1 iteration',
    );
    return 'Argon2: $_temp0, $memory MiB of memory, parallelism $parallelism';
  }

  @override
  String get vaultSettingsBoostIterations => 'Iterations';

  @override
  String get vaultSettingsBoostMemory => 'Memory (MiB)';

  @override
  String get vaultSettingsBoostParallelism => 'Parallelism';

  @override
  String get vaultSettingsBoostCustomWarning =>
      'These values are stronger than the Very high level. Opening and saving your vault will be slow, and may fail on some devices.';

  @override
  String vaultSettingsBoostAes(Object rounds) {
    return 'This vault uses the older AES key derivation function ($rounds rounds). Choose a level below to switch to Argon2, which protects your passwords better. All your devices and the Kee browser extension work with it.';
  }

  @override
  String get vaultSettingsBoostAesUnknownRounds =>
      'This vault uses the older AES key derivation function. Choose a level below to switch to Argon2, which protects your passwords better. All your devices and the Kee browser extension work with it.';

  @override
  String get vaultSettingsBoostOther => 'This vault uses a key derivation function that cannot be changed here.';

  @override
  String get vaultSettingsBoostKeepAes => 'Not changed (AES)';

  @override
  String get vaultSettingsSectionRelated => 'Related';

  @override
  String get vaultSettingsUnsavedTitle => 'Save your changes?';

  @override
  String get vaultSettingsUnsavedBody => 'You have changed settings of this vault but have not saved them.';

  @override
  String get vaultSettingsSaved => 'Vault settings saved';

  @override
  String vaultSettingsSaveFailed(Object error) {
    return 'The settings could not be saved. Details: $error';
  }

  @override
  String get vaultSettingsBusy =>
      'Please wait a moment until the vault has finished saving or syncing, then try again.';

  @override
  String get vaultSettingsDisabledNoVault => 'Open your vault to change its settings';

  @override
  String get vaultSettingsSectionGenerator => 'Password generator';

  @override
  String get vaultSettingsBackupGeneratedPasswords => 'Backup generated passwords';

  @override
  String get vaultSettingsBackupGeneratedPasswordsExplainer =>
      'When you use a new password, by copying it from the password generator or with the Kee browser extension, a copy is kept in the \"Generated password backups\" group in case you can\'t save the entry it was for. The backups are hidden from Kee and from autofill. Passwords generated while you edit an entry are not backed up.';

  @override
  String get generatedPasswordBackupFailed =>
      'The password was copied but its backup could not be saved in your vault yet.';

  @override
  String get sshAgentGroup => 'SSH agent';

  @override
  String get sshAgentEnableTitle => 'Serve SSH keys from Kee Vault';

  @override
  String get sshAgentEnableDescription =>
      'Kee Vault answers SSH clients with the keys in the unlocked vault. Private keys are only kept in memory while the vault is unlocked.';

  @override
  String get sshAgentStatusStarting => 'Starting the SSH agent.';

  @override
  String get sshAgentStatusOff => 'The SSH agent is off.';

  @override
  String get sshAgentStatusUnsupported => 'The SSH agent is not available on this platform.';

  @override
  String sshAgentStatusRunning(Object path) {
    return 'Listening on $path.';
  }

  @override
  String sshAgentStatusConflict(Object path) {
    return 'Another SSH agent is already using $path. Kee Vault left it alone. Choose another socket path below.';
  }

  @override
  String get sshAgentStatusPathTooLong => 'The socket path is too long for this system. Choose a shorter one below.';

  @override
  String get sshAgentStatusNotASocket =>
      'Another file is at the socket path. Kee Vault left it alone. Choose another path below.';

  @override
  String get sshAgentStatusFailed => 'The SSH agent could not start.';

  @override
  String get sshAgentSocketPathTitle => 'Socket path';

  @override
  String get sshAgentSocketPathHelper => 'Leave empty for the default path. Otherwise enter an absolute path.';

  @override
  String get sshAgentSocketPathInvalid => 'Enter an absolute path, or leave it empty.';

  @override
  String get sshAgentSocketPathLabel => 'Socket';

  @override
  String get sshAgentCopyPath => 'Copy the socket path';

  @override
  String get sshAgentSnippetsTitle => 'Point SSH at Kee Vault';

  @override
  String get sshAgentSnippetsIntro =>
      'Copy one of these into your SSH configuration or shell startup file. Each one uses the socket path above.';

  @override
  String get sshAgentSnippetAllHostsTitle => 'All hosts (~/.ssh/config)';

  @override
  String get sshAgentSnippetAllHostsIntro => 'Makes every SSH connection use Kee Vault.';

  @override
  String get sshAgentSnippetHostTitle => 'One host (~/.ssh/config)';

  @override
  String get sshAgentSnippetHostIntro =>
      'Replace example.com with the host name. Use this to limit Kee Vault to some hosts.';

  @override
  String get sshAgentSnippetShellTitle => 'Git and other programs (shell startup file)';

  @override
  String get sshAgentSnippetShellIntro =>
      'Git signing ignores IdentityAgent and needs SSH_AUTH_SOCK. Add this line to your shell startup file.';

  @override
  String get sshAgentCopySnippet => 'Copy';

  @override
  String get sshAgentCopied => 'Copied.';

  @override
  String get sshAgentListWhileLockedTitle => 'Listing keys while the vault is locked';

  @override
  String get sshAgentListEmpty => 'Answer with no keys';

  @override
  String get sshAgentListPromptUnlock => 'Ask to unlock first';

  @override
  String get sshAgentApprovalTitle => 'Approving key use by default';

  @override
  String get sshAgentApprovalEachDevice => 'Each device decides (set in that device\'s settings)';

  @override
  String get sshAgentApprovalAskEveryTime => 'Ask every time';

  @override
  String get sshAgentApprovalRemember => 'Ask once, remember until the vault locks';

  @override
  String get sshAgentApprovalNever => 'Never ask';

  @override
  String get sshAgentApprovalNeverWarning =>
      'Never ask lets every program that can reach the socket use your keys without a prompt. Access is then only restricted by file permissions. Forwarded and unrecognised requests still ask.';

  @override
  String get sshAgentCloseHidesTitle => 'Closing the window keeps the agent running';

  @override
  String get sshAgentCloseHidesDescription =>
      'Closing the window saves, locks the vault, clears the clipboard and hides Kee Vault, so the agent stays available. Turn this off to quit instead.';

  @override
  String get sshAgentVaultSection => 'SSH agent';

  @override
  String get sshAgentAlwaysConfirmTitle => 'Require confirmation for every SSH key use';

  @override
  String get sshAgentAlwaysConfirmExplainer =>
      'Every use of a key asks first, whatever the key\'s own approval setting says.';

  @override
  String get sshAgentDefaultApprovalTitle => 'Default SSH approval';

  @override
  String get sshAgentDefaultApprovalExplainer =>
      'Used for keys whose entry does not choose an approval mode. Applies to every device that opens this vault.';

  @override
  String get sshAgentApprovalDialogTitle => 'Use an SSH key?';

  @override
  String sshAgentApprovalEntry(Object title) {
    return 'Entry: $title';
  }

  @override
  String sshAgentApprovalGroup(Object group) {
    return 'Group: $group';
  }

  @override
  String sshAgentApprovalKey(Object keyType, Object fingerprint) {
    return 'Key: $keyType, fingerprint $fingerprint';
  }

  @override
  String sshAgentApprovalProgram(Object program) {
    return 'Program: $program';
  }

  @override
  String sshAgentApprovalProgramWithPid(Object program, Object pid) {
    return 'Program: $program (process $pid)';
  }

  @override
  String get sshAgentApprovalUnknownProgram => 'Unknown program. Kee Vault cannot tell which program is asking.';

  @override
  String get sshAgentApprovalUnverified =>
      'Unverified: the system did not confirm which program this is, so the name is only a hint.';

  @override
  String sshAgentApprovalParents(Object chain) {
    return 'Started by: $chain';
  }

  @override
  String sshAgentApprovalUserAuth(Object user) {
    return 'SSH login as user $user.';
  }

  @override
  String sshAgentApprovalToHost(Object fingerprint) {
    return 'To host $fingerprint.';
  }

  @override
  String sshAgentApprovalForwarded(Object fingerprint) {
    return 'Forwarded via host $fingerprint. Only allow this if you trust that host.';
  }

  @override
  String get sshAgentApprovalForwardedUnknownHost =>
      'Forwarded through another host. Only allow this if you trust that host.';

  @override
  String sshAgentApprovalSignNamespace(Object namespace) {
    return 'Sign data in namespace $namespace.';
  }

  @override
  String get sshAgentApprovalNamespaceGit => 'Namespace git: a Git commit, tag or other object is being signed.';

  @override
  String get sshAgentApprovalNamespaceFile => 'Namespace file: ssh-keygen is signing a file.';

  @override
  String get sshAgentApprovalOtherPayload =>
      'This is neither a login nor a signature the agent recognises. Only allow it if you know what it is for.';

  @override
  String get sshAgentApprovalDeny => 'Deny';

  @override
  String get sshAgentApprovalAllowOnce => 'Allow once';

  @override
  String get sshAgentApprovalAllowRemember => 'Allow until the vault locks';

  @override
  String get sshAgentUnlockBanner => 'An SSH client wants to use a key. Unlock Kee Vault.';

  @override
  String get sshAgentUnlockAction => 'Unlock';

  @override
  String sshAgentConflictBody(Object path) {
    return 'Another SSH agent or program is already using $path. Kee Vault did not change it. Close that agent, or choose another socket path in Settings.';
  }

  @override
  String sshAgentKeyNeedsPassphrase(Object title) {
    return 'The SSH key in \"$title\" is protected by a passphrase. Put the passphrase in the entry\'s Password field.';
  }

  @override
  String sshAgentKeyWrongPassphrase(Object title) {
    return 'The passphrase in the Password field of \"$title\" does not open its SSH key. Correct it to use the key.';
  }

  @override
  String get sshAgentEntryTitle => 'SSH key';

  @override
  String get sshAgentEntryExplainer =>
      'Kee Vault can use a private key stored in this entry\'s attachments as an SSH key, as KeeAgent and KeePassXC do. The key stays in the vault and is only used while the vault is unlocked.';

  @override
  String get sshAgentEntryNoKey => 'This entry does not hold an SSH key.';

  @override
  String get sshAgentEntryUnreadable =>
      'The KeeAgent settings attachment of this entry cannot be read. Choosing a key replaces it.';

  @override
  String get sshAgentEntryUseKey => 'Use an SSH key with this entry';

  @override
  String get sshAgentEntryChooseTitle => 'Choose the SSH key';

  @override
  String get sshAgentEntryChooseExisting => 'An attachment of this entry';

  @override
  String get sshAgentEntryUseAttachment => 'Use this attachment';

  @override
  String get sshAgentEntryAttachKeyFile => 'Attach a key file';

  @override
  String get sshAgentEntryNoCandidates => 'No attachment of this entry holds a private key. Attach a key file instead.';

  @override
  String get sshAgentEntryKeyAttachment => 'Key attachment';

  @override
  String get sshAgentEntryKeyMissing => 'The attachment this key uses is not in this entry. Choose another.';

  @override
  String get sshAgentEntryReading => 'Reading the key.';

  @override
  String get sshAgentEntryType => 'Type';

  @override
  String get sshAgentEntryFingerprint => 'Fingerprint (SHA-256)';

  @override
  String get sshAgentEntryComment => 'Comment';

  @override
  String get sshAgentEntryUsesPassword => 'Uses this entry\'s password as the passphrase.';

  @override
  String get sshAgentEntryNeedsPassphrase =>
      'The key is encrypted. Put its passphrase in this entry\'s Password field to use it.';

  @override
  String get sshAgentEntryWrongPassphrase => 'The passphrase in this entry\'s Password field does not open this key.';

  @override
  String sshAgentEntryUnsupportedType(Object type) {
    return 'Kee Vault cannot use this kind of key ($type).';
  }

  @override
  String get sshAgentEntryUnsupportedFormat => 'This key file format is not supported.';

  @override
  String get sshAgentEntryInvalidKey => 'This attachment is not a readable SSH private key.';

  @override
  String get sshAgentEntryAllowUse => 'Allow the SSH agent to use this key';

  @override
  String get sshAgentEntryOfferAutomatically => 'Offer automatically';

  @override
  String get sshAgentEntryOfferAutomaticallyHint => 'Offer the key to the agent when the vault opens.';

  @override
  String get sshAgentEntryAlwaysAsk => 'Always ask before use';

  @override
  String get sshAgentEntryUseFor => 'Use for';

  @override
  String get sshAgentEntryUseForAuth => 'SSH logins';

  @override
  String get sshAgentEntryUseForSign => 'Signing (git and ssh-keygen -Y)';

  @override
  String get sshAgentEntryUseForBoth => 'SSH logins and signing';

  @override
  String get sshAgentEntryAllowForwarded => 'Allow forwarded use';

  @override
  String sshAgentEntryConstraints(Object count) {
    return '$count destination constraints apply. Edit them in KeeAgent: KeePassXC drops them when it edits the entry.';
  }

  @override
  String get sshAgentEntryCopyPublicKey => 'Copy public key';

  @override
  String get sshAgentEntryStopUsing => 'Stop using as SSH key';

  @override
  String get sshAgentEntryGenerate => 'Generate a new key';

  @override
  String get sshAgentEntryImportKey => 'Import a key file';

  @override
  String get sshAgentEntrySavePublicKey => 'Save public key';

  @override
  String get sshAgentEntryExportPrivateKey => 'Export private key';

  @override
  String get sshAgentEntryExportUnencrypted => 'Export without a passphrase';

  @override
  String get sshAgentKeyGenerateTitle => 'Generate a new SSH key';

  @override
  String get sshAgentKeyTypeLabel => 'Key type';

  @override
  String get sshAgentKeyTypeEd25519 => 'Ed25519 (recommended)';

  @override
  String get sshAgentKeyTypeRsa3072 => 'RSA 3072';

  @override
  String get sshAgentKeyTypeRsa4096 => 'RSA 4096';

  @override
  String get sshAgentKeyTypeEcdsaP256 => 'ECDSA P-256';

  @override
  String get sshAgentKeyRsaSlow => 'RSA keys take a few seconds to generate.';

  @override
  String get sshAgentKeyCommentLabel => 'Comment';

  @override
  String get sshAgentKeyProtectTitle => 'Protect the key with this entry\'s Password';

  @override
  String get sshAgentKeyProtectHint =>
      'The private key is stored encrypted with the Password field. Programs ask for that password when they first use the key.';

  @override
  String get sshAgentKeyUnprotectedWarning =>
      'Without a passphrase, anyone who gets the key file can use the key. Keep this off unless you have a reason to need it.';

  @override
  String get sshAgentKeyGenerating => 'Generating the key. This can take a few seconds.';

  @override
  String get sshAgentKeyGenerateAction => 'Generate';

  @override
  String get sshAgentKeyGenerateFailed => 'The key could not be generated. Try again.';

  @override
  String get sshAgentKeyPasswordEmptyTitle => 'The Password field is empty';

  @override
  String get sshAgentKeyPasswordEmptyBody =>
      'The key is protected with this entry\'s Password field, and that field is empty. Generate a password for it now, or store the key without a passphrase.';

  @override
  String get sshAgentKeyGeneratePassword => 'Generate a password';

  @override
  String get sshAgentKeyStoreUnencrypted => 'Store without a passphrase';

  @override
  String get sshAgentKeyPassphraseTitle => 'Passphrase';

  @override
  String get sshAgentKeyPassphraseBody => 'This key is protected by a passphrase. Enter it to read the key.';

  @override
  String get sshAgentKeyPassphraseWrong => 'That passphrase does not open this key. Try again.';

  @override
  String get sshAgentKeyPassphraseLabel => 'Passphrase';

  @override
  String get sshAgentImportConvertTitle => 'Import this key';

  @override
  String get sshAgentImportConvertBody =>
      'This key is not in OpenSSH format. KeePassXC, Strongbox and KeeAgent read OpenSSH keys, so Kee Vault can save an OpenSSH copy too.';

  @override
  String get sshAgentImportConvertOption => 'Convert to OpenSSH for use in KeePassXC, Strongbox and KeeAgent';

  @override
  String get sshAgentImportConvertHint =>
      'The OpenSSH copy is protected with this entry\'s Password. If the Password field is empty you can generate one or store it without a passphrase.';

  @override
  String get sshAgentImportKeepOriginal => 'Keep the original file';

  @override
  String get sshAgentImportAction => 'Import';

  @override
  String sshAgentImportUnsupportedType(Object type) {
    return 'This kind of key is not supported. Kee Vault cannot use a $type key.';
  }

  @override
  String get sshAgentImportInvalid => 'This file is not a private key that Kee Vault can read.';

  @override
  String get sshAgentImportFailed => 'The key could not be imported.';

  @override
  String get sshAgentExportPassphraseTitle => 'Export private key';

  @override
  String get sshAgentExportPassphraseBody =>
      'The exported file is protected with this passphrase. Enter it twice to be sure.';

  @override
  String get sshAgentExportPassphraseLabel => 'Passphrase';

  @override
  String get sshAgentExportRepeatLabel => 'Repeat passphrase';

  @override
  String get sshAgentExportMismatch => 'The two passphrases do not match.';

  @override
  String get sshAgentExportEmpty => 'Enter a passphrase. To export without one, use Export without a passphrase.';

  @override
  String get sshAgentExportUnencryptedTitle => 'Export without a passphrase?';

  @override
  String get sshAgentExportUnencryptedBody =>
      'The private key will be saved as plain text. Anyone who gets the file can use the key to log in to your servers. Keep it somewhere safe and delete it when you no longer need it.';

  @override
  String get sshAgentExportUnencryptedAction => 'Export without a passphrase';

  @override
  String get sshAgentExportFailed => 'The key could not be exported.';

  @override
  String get sshAgentPageantPipeTitle => 'Serve PuTTY\'s Pageant pipe';

  @override
  String get sshAgentPageantPipeDescription =>
      'PuTTY, plink and psftp 0.75 or later use Kee Vault when this is on. Restarts the agent.';

  @override
  String get sshAgentPageantWindowTitle => 'Serve the Pageant window (older PuTTY, WinSCP)';

  @override
  String get sshAgentPageantWindowDescription =>
      'Older PuTTY versions and tools such as WinSCP use the Pageant window. Restarts the agent.';

  @override
  String get sshAgentWebNote => 'The SSH agent needs the Kee Vault desktop app';

  @override
  String get importIssueSshKeyNotConverted =>
      'An SSH key could not be converted for use with SSH agents; it is kept in the entry\'s fields.';

  @override
  String get trayOpen => 'Open Kee Vault';

  @override
  String get trayLock => 'Lock';

  @override
  String get trayQuit => 'Quit';

  @override
  String get sshAgentTrayTooltip => 'Kee Vault: the SSH agent is running';

  @override
  String get sshAgentTrayHiddenTitle => 'Kee Vault is still running';

  @override
  String get sshAgentTrayHiddenBody =>
      'Kee Vault is still running in the tray so the SSH agent keeps working. Use Quit in the tray menu to exit.';

  @override
  String get sshAgentTrayDontShowAgain => 'Don\'t show again';

  @override
  String get sshAgentTrayNotSaved =>
      'Kee Vault could not save the vault, so it stays open. Your changes have not been discarded. Fix the problem and try again.';

  @override
  String get sshAgentNotifyUseSettingTitle => 'Notify when a vault key is used';

  @override
  String get sshAgentNotifyUseSettingDescription =>
      'Show a notification each time a signature is made with a key from this vault, even when it was approved without asking. At most one per key and program every 10 seconds. Approval requests always show.';

  @override
  String get sshAgentEntryAllowForwardedHint =>
      'Lets a host you connected to through agent forwarding (ssh -A) use this key through Kee Vault. Each such request still asks you, and is refused unless this is on.';

  @override
  String get sshAgentEntryAdvanced => 'Advanced';

  @override
  String get sshAgentEntryAllowOther => 'Allow other signing requests (not logins or SSH signatures)';

  @override
  String get sshAgentEntryAllowOtherWarning =>
      'Dangerous. Other requests are neither SSH logins nor SSHSIG signatures, so Kee Vault cannot tell what they are for. Turn this on only for a program you trust, and only for this key.';

  @override
  String get sshAgentEntryConstraintsTitle => 'Destination constraints (read only)';

  @override
  String get sshAgentEntryConstraintToUser => 'To user';

  @override
  String get sshAgentEntryConstraintToHost => 'To host';

  @override
  String get sshAgentEntryConstraintToHostKey => 'To host key';

  @override
  String get sshAgentEntryConstraintFromHost => 'From host';

  @override
  String get sshAgentEntryConstraintFromHostKey => 'From host key';

  @override
  String get sshAgentEntryHostKeyUnreadable => 'not a readable host key (this constraint never matches)';

  @override
  String sshAgentEntryHostKeyCa(Object fingerprint) {
    return '$fingerprint (CA)';
  }

  @override
  String get sshAgentNotifyUseSummary => 'Kee Vault used an SSH key';

  @override
  String sshAgentNotifyUseBody(Object title, Object program) {
    return 'Key: $title\nProgram: $program';
  }

  @override
  String get sshAgentNotifyApprovalSummary => 'Allow SSH key use?';

  @override
  String sshAgentNotifyApprovalBody(Object title, Object program, Object kind) {
    return 'Key: $title\nProgram: $program\n$kind';
  }

  @override
  String sshAgentNotifyForwarded(Object fingerprint) {
    return 'Forwarded via host $fingerprint. Only allow this if you trust that host.';
  }

  @override
  String get sshAgentNotifyForwardedUnknown =>
      'Forwarded through another host. Only allow this if you trust that host.';

  @override
  String get sshAgentNotifyUnknownProgram => 'an unknown program';

  @override
  String sshAgentNotifyUnverifiedProgram(Object program) {
    return '$program (unverified)';
  }

  @override
  String sshAgentNotifyKindUserAuth(Object user) {
    return 'SSH login as user $user';
  }

  @override
  String get sshAgentNotifyKindUserAuthNoUser => 'SSH login';

  @override
  String sshAgentNotifyKindSshSig(Object namespace) {
    return 'Signature in namespace $namespace';
  }

  @override
  String get sshAgentNotifyKindOther => 'Other request. Only allow it if you know what it is for.';

  @override
  String get sshAgentNotifyApprove => 'Approve once';

  @override
  String get sshAgentNotifyDeny => 'Deny';

  @override
  String get sshAgentNotifyRememberNote => 'Allow until the vault locks is only offered in Kee Vault.';

  @override
  String get sshAgentHostsTitle => 'Host names for this key';

  @override
  String get sshAgentHostsIntro =>
      'The names you use in ssh for this key, such as github.com or *.example.com. They go into the ~/.ssh/config block.';

  @override
  String get sshAgentHostsHint => 'Host name';

  @override
  String get sshAgentHostsAdd => 'Add';

  @override
  String get sshAgentHostsRemove => 'Remove host name';

  @override
  String get sshAgentHostsEmpty => 'No host names yet.';

  @override
  String get sshAgentHostsInvalid =>
      'A host name cannot be empty or contain spaces, quotes, backslashes, commas, equals signs or #.';

  @override
  String get sshAgentHelperConfigButton => 'Show ~/.ssh/config block';

  @override
  String get sshAgentHelperConfigTitle => '~/.ssh/config block';

  @override
  String get sshAgentHelperConfigIntro =>
      'Add this block to ~/.ssh/config. ssh then offers only this key, and only to these hosts.';

  @override
  String sshAgentHelperConfigSaveFirst(Object path) {
    return 'First save the public key as $path with Save public key above. ssh reads the IdentityFile from that path.';
  }

  @override
  String get sshAgentHelperConfigNoHosts => 'Add at least one host name first.';

  @override
  String get sshAgentHelperConfigNoAgent =>
      'The SSH agent is not running on this device, so this block has no IdentityAgent line. Turn the agent on in Settings to add it.';

  @override
  String get sshAgentHelperConfigWebNote =>
      'The SSH agent runs only in the desktop app, so this block has no IdentityAgent line.';

  @override
  String get sshAgentHelperConfigCopy => 'Copy block';

  @override
  String get sshAgentGitButton => 'Configure Git signing';

  @override
  String get sshAgentGitTitle => 'Git signing with this key';

  @override
  String get sshAgentGitIntro =>
      'Git signs commits and tags over SSH. It checks signatures with the allowed signers file, and reads the agent through SSH_AUTH_SOCK, so set that for new sessions in the agent settings.';

  @override
  String get sshAgentGitEmail => 'Email for the allowed signers file';

  @override
  String get sshAgentGitEmailInvalid => 'Enter an email address with no spaces or quotes.';

  @override
  String sshAgentGitKeyFile(Object path) {
    return 'Public key file: $path. Save it there with Save public key first.';
  }

  @override
  String get sshAgentGitAllowedSignersTitle => 'Allowed signers line';

  @override
  String get sshAgentGitSaveSigners => 'Save allowed signers file';

  @override
  String sshAgentGitSignersPath(Object path) {
    return 'Allowed signers file: $path';
  }

  @override
  String get sshAgentGitCommandsTitle => 'Commands';

  @override
  String get sshAgentGitAlsoSign => 'Sign every commit (commit.gpgsign)';

  @override
  String get sshAgentGitAlsoSignHint => 'Off by default. Without it, sign a commit with git commit -S.';

  @override
  String get sshAgentGitCopyAll => 'Copy commands';

  @override
  String get sshAgentGitCopy => 'Copy command';

  @override
  String get sshAgentGitRun => 'Run these commands';

  @override
  String get sshAgentGitRunConfirmTitle => 'Run these git commands?';

  @override
  String get sshAgentGitRunConfirmBody =>
      'Kee Vault runs each command below with git. They change your global Git configuration. Undo removes the keys this run sets.';

  @override
  String get sshAgentGitRunAction => 'Run';

  @override
  String get sshAgentGitUndo => 'Undo';

  @override
  String sshAgentGitResultCode(Object code) {
    return 'Exit code $code';
  }

  @override
  String get sshAgentGitNotStarted => 'git could not be started. Is it installed and on the PATH?';

  @override
  String get sshAgentGitWindowsNote =>
      'On Windows, Git uses the OpenSSH programs in System32, which talk to the vault agent pipe.';

  @override
  String get sshAgentHelperSystemdTitle => 'Set SSH_AUTH_SOCK for new sessions';

  @override
  String get sshAgentHelperSystemdIntro =>
      'Writes a systemd user environment file, so new graphical logins start with SSH_AUTH_SOCK set. Log out and back in to apply it.';

  @override
  String sshAgentHelperSystemdActive(Object path) {
    return 'Kee Vault has set SSH_AUTH_SOCK in $path.';
  }

  @override
  String get sshAgentHelperRemove => 'Remove';

  @override
  String get sshAgentHelperWriteTitle => 'Write this file?';

  @override
  String sshAgentHelperWriteBody(Object path, Object content) {
    return 'Kee Vault will write this file:\n\n$path\n\n$content';
  }

  @override
  String get sshAgentHelperWriteAction => 'Write file';

  @override
  String get sshAgentHelperRemoveTitle => 'Remove this file?';

  @override
  String sshAgentHelperRemoveBody(Object path) {
    return 'Kee Vault removes only this file, and only because it wrote it:\n\n$path';
  }

  @override
  String get sshAgentHelperRemoved => 'Removed.';

  @override
  String get sshAgentHelperWritten => 'Written. Log out and back in for it to apply.';

  @override
  String get sshAgentHelperNotOurs => 'A file with this name was not written by Kee Vault, so it was left alone.';

  @override
  String get sshAgentHelperFailed => 'Kee Vault could not do that. Run these commands yourself instead.';

  @override
  String get sshAgentHelperRunInstead => 'Run these commands in a terminal:';

  @override
  String get sshAgentHelperMacSessionTitle => 'Set SSH_AUTH_SOCK for this login session';

  @override
  String get sshAgentHelperMacSessionIntro =>
      'Runs launchctl setenv for this login. Apps started from now on get the variable. It is lost at logout.';

  @override
  String get sshAgentHelperMacSet => 'Set for this login session';

  @override
  String get sshAgentHelperMacUndo => 'Undo';

  @override
  String get sshAgentHelperMacAgentTitle => 'Set it at every login (LaunchAgent)';

  @override
  String sshAgentHelperMacAgentIntro(Object path) {
    return 'Writes $path, which runs the same command at every login.';
  }

  @override
  String get sshAgentHelperMacAgentInstall => 'Install LaunchAgent';

  @override
  String sshAgentHelperMacAgentActive(Object path) {
    return 'Kee Vault has installed the LaunchAgent at $path.';
  }

  @override
  String get sshAgentHelperMacUnverified => 'Not verified on macOS yet.';

  @override
  String get sshAgentHelperWindowsTitle => 'Set SSH_AUTH_SOCK on Windows';

  @override
  String get sshAgentHelperWindowsIntro =>
      'Kee Vault does not change the environment on Windows. Run this command in a terminal to set it for your user account:';

  @override
  String get sshAgentHelperSetDone => 'Set for this login session. Apps started from now on get it.';

  @override
  String get passkeySectionTitle => 'Passkey';

  @override
  String get passkeyExplainer =>
      'This entry holds a passkey that Kee can use to sign in to the site below through the browser extension. The private key is never shown.';

  @override
  String get passkeyRelyingParty => 'Site (RP ID)';

  @override
  String get passkeyUserName => 'Username';

  @override
  String get passkeyNotSet => 'Not set';

  @override
  String get passkeyRemove => 'Remove passkey';

  @override
  String get passkeyRemoveConfirmTitle => 'Remove this passkey?';

  @override
  String get passkeyRemoveConfirmBody =>
      'The site will no longer accept this passkey to sign in. The passkey is removed from this entry when you save. The entry\'s history and its other fields are kept.';

  @override
  String get passkeyRemoveAction => 'Remove';

  @override
  String get passkeySiteUnknownNotice => 'The site says this passkey no longer exists';

  @override
  String get passkeySiteUnknownRestore => 'Restore';

  @override
  String get fieldNameReserved =>
      'Names that start with KPEX_PASSKEY are reserved for passkey data. Choose another name.';

  @override
  String get quickUnlockCredentialName => 'Kee Vault quick unlock (this device)';

  @override
  String get quickUnlockButtonDevice => 'Unlock with your device';

  @override
  String get quickUnlockButtonWindowsHello => 'Unlock with Windows Hello';

  @override
  String get quickUnlockButtonSystem => 'Unlock with system authentication';

  @override
  String quickUnlockExplainerWeb(Object host) {
    return 'Unlock Kee Vault in this browser with your device\'s screen lock (fingerprint, face or PIN) instead of typing your password. Your browser or device may call this a passkey for $host. It is not one of the passkeys stored in your vault, and it works only in this browser on this device.';
  }

  @override
  String get quickUnlockExplainerWindows =>
      'Unlock Kee Vault with Windows Hello (face, fingerprint or PIN) instead of typing your password. Windows asks twice when you turn this on.';

  @override
  String get quickUnlockExplainerLinux =>
      'Unlock Kee Vault with your login password, or your fingerprint where your system is set up for it, until you quit Kee Vault. You\'ll need your Kee Vault password each time it starts. While Kee Vault runs, it keeps what it needs in memory that other programs can\'t normally read, and never saves it to your disk or keyring.';

  @override
  String get quickUnlockTurnOn => 'Turn on';

  @override
  String get quickUnlockTurnOff => 'Turn off';

  @override
  String get quickUnlockIsOn => 'Quick sign-in is on for this device.';

  @override
  String get quickUnlockIsOff => 'Quick sign-in is off for this device.';

  @override
  String get quickUnlockNeedsOpenVault => 'Unlock your vault first to turn on quick sign-in.';

  @override
  String get quickUnlockReasonNoAuthenticatorWeb => 'This browser or device has no screen lock that Kee Vault can use.';

  @override
  String get quickUnlockReasonNoAuthenticatorWindows =>
      'Set up Windows Hello (Settings, Accounts, Sign-in options) to use quick sign-in.';

  @override
  String get quickUnlockReasonNoPrf =>
      'This browser can\'t protect Kee Vault\'s key with your screen lock. Try another browser.';

  @override
  String quickUnlockReasonPrfFailed(Object name) {
    return 'Your device created a credential but it can\'t protect Kee Vault\'s key. Try another browser. You can delete the credential named \"$name\" in your browser\'s or system\'s passkey settings.';
  }

  @override
  String get quickUnlockReasonNoPolicy =>
      'Your system needs a small polkit policy installed before Kee Vault can ask it to confirm it\'s you.';

  @override
  String get quickUnlockInstallPolicy => 'Install policy';

  @override
  String get quickUnlockPolicyInstallFailed => 'The policy was not installed.';

  @override
  String quickUnlockReasonFlatpak(Object path) {
    return 'Kee Vault is running in a Flatpak sandbox, so the polkit policy must be installed on the host system. As an administrator, save the policy as $path, then come back here.';
  }

  @override
  String get quickUnlockCopyPolicy => 'Copy policy';

  @override
  String get quickUnlockPolicyCopied => 'Policy copied';

  @override
  String get quickUnlockReasonUnprotectedMemory =>
      'Kee Vault could not protect its memory from other programs, so quick sign-in is not safe to use here.';

  @override
  String get quickUnlockPasswordAfterStart =>
      'You can use quick sign-in again once you have entered your Kee Vault password. You need it each time Kee Vault starts.';

  @override
  String quickUnlockReasonPolicyPermissive(Object action) {
    return 'Your system approves this check without asking you, so quick sign-in would not protect your vault. The person who manages this computer can remove the polkit rule for $action.';
  }

  @override
  String get quickUnlockRecordUntrusted =>
      'Quick sign-in could not be updated, so it may stop working. This can happen when your password changed on another device, when a different account set up quick sign-in here, or when its saved data on this device was altered. Turn quick sign-in off and on again.';

  @override
  String get quickUnlockReasonNotActiveTab => 'Kee Vault is in use in another tab.';

  @override
  String get quickUnlockReasonError => 'Quick sign-in is not available right now.';

  @override
  String get quickUnlockEnrolCancelled => 'Quick sign-in was not turned on.';

  @override
  String get quickUnlockUnlockFailed =>
      'Quick sign-in didn\'t work this time. Enter your password. If this keeps happening, turn quick sign-in off and on again in Settings.';

  @override
  String get deviceApprovalRequestButton => 'Approve from your phone';

  @override
  String get deviceApprovalOpenPhone =>
      'On your phone, open Kee Vault and choose Settings, then \"Approve a sign-in\".';

  @override
  String get deviceApprovalTypeCode => 'Type this code into Kee Vault on your phone:';

  @override
  String get deviceApprovalDenied => 'The sign-in was denied on your phone.';

  @override
  String get deviceApprovalExpired => 'The request expired. Try again.';

  @override
  String get deviceApprovalFailed => 'The sign-in could not be approved. Enter your password instead.';

  @override
  String get deviceApprovalUnavailable =>
      'Approving from your phone isn\'t available right now. Enter your password instead.';

  @override
  String get deviceApprovalApproveTitle => 'Approve a sign-in';

  @override
  String get deviceApprovalApproveSubtitle => 'Unlock Kee Vault on another device without typing your password';

  @override
  String get deviceApprovalNoRequests => 'No other device is asking to sign in.';

  @override
  String get deviceApprovalWaitingForCode => 'Waiting for the other device…';

  @override
  String get deviceApprovalEnterCode => 'Code shown on the other device';

  @override
  String get deviceApprovalApprove => 'Approve';

  @override
  String get deviceApprovalDeny => 'Deny';

  @override
  String get deviceApprovalWrongCode => 'That code doesn\'t match. Check the other device and try again.';

  @override
  String get deviceApprovalApproved => 'Approved. The other device is unlocking.';

  @override
  String get deviceApprovalNoVault => 'Unlock your vault on this phone first.';

  @override
  String get deviceApprovalRefresh => 'Refresh';
}
