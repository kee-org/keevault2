import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'l10n_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of S
/// returned by `S.of(context)`.
///
/// Applications need to include `S.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/l10n.dart';
///
/// return MaterialApp(
///   localizationsDelegates: S.localizationsDelegates,
///   supportedLocales: S.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the S.supportedLocales
/// property.
abstract class S {
  S(String locale) : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static S of(BuildContext context) {
    return Localizations.of<S>(context, S)!;
  }

  static const LocalizationsDelegate<S> delegate = _SDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    delegate,
    ...GlobalMaterialLocalizations.delegates,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// No description provided for @loading.
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get loading;

  /// No description provided for @downloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get downloading;

  /// No description provided for @opening.
  ///
  /// In en, this message translates to:
  /// **'Opening'**
  String get opening;

  /// No description provided for @merging.
  ///
  /// In en, this message translates to:
  /// **'Merging'**
  String get merging;

  /// No description provided for @identifying.
  ///
  /// In en, this message translates to:
  /// **'Identifying'**
  String get identifying;

  /// No description provided for @authenticating.
  ///
  /// In en, this message translates to:
  /// **'Authenticating'**
  String get authenticating;

  /// No description provided for @welcome_message.
  ///
  /// In en, this message translates to:
  /// **'Welcome {email}'**
  String welcome_message(Object email);

  /// No description provided for @enter_your_email_address.
  ///
  /// In en, this message translates to:
  /// **'Enter your email address'**
  String get enter_your_email_address;

  /// No description provided for @enter_your_account_password.
  ///
  /// In en, this message translates to:
  /// **'Enter your account password'**
  String get enter_your_account_password;

  /// No description provided for @email.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get email;

  /// No description provided for @password.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get password;

  /// No description provided for @this_field_required.
  ///
  /// In en, this message translates to:
  /// **'This field is required'**
  String get this_field_required;

  /// No description provided for @unlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get unlock;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @saveVault.
  ///
  /// In en, this message translates to:
  /// **'Save Vault'**
  String get saveVault;

  /// No description provided for @lock.
  ///
  /// In en, this message translates to:
  /// **'Lock'**
  String get lock;

  /// No description provided for @otp.
  ///
  /// In en, this message translates to:
  /// **'OTP'**
  String get otp;

  /// No description provided for @showing_all_entries.
  ///
  /// In en, this message translates to:
  /// **'Showing all entries'**
  String get showing_all_entries;

  /// No description provided for @unexpected_error.
  ///
  /// In en, this message translates to:
  /// **'Unexpected error. Sorry! Please let us know, then close and restart the app. Details: {error}'**
  String unexpected_error(Object error);

  /// No description provided for @unlock_with_biometrics.
  ///
  /// In en, this message translates to:
  /// **'Use biometrics'**
  String get unlock_with_biometrics;

  /// No description provided for @keep_your_changes_question.
  ///
  /// In en, this message translates to:
  /// **'Do you want to keep your changes?'**
  String get keep_your_changes_question;

  /// No description provided for @discard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get discard;

  /// No description provided for @keep.
  ///
  /// In en, this message translates to:
  /// **'Keep'**
  String get keep;

  /// No description provided for @color.
  ///
  /// In en, this message translates to:
  /// **'Colour'**
  String get color;

  /// No description provided for @sortTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get sortTitle;

  /// No description provided for @sortTitleReversed.
  ///
  /// In en, this message translates to:
  /// **'Title - reversed'**
  String get sortTitleReversed;

  /// No description provided for @sortModified.
  ///
  /// In en, this message translates to:
  /// **'Recently updated'**
  String get sortModified;

  /// No description provided for @sortModifiedReversed.
  ///
  /// In en, this message translates to:
  /// **'Least recently updated'**
  String get sortModifiedReversed;

  /// No description provided for @sortCreated.
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get sortCreated;

  /// No description provided for @sortCreatedReversed.
  ///
  /// In en, this message translates to:
  /// **'Oldest'**
  String get sortCreatedReversed;

  /// No description provided for @manageAccountDetail.
  ///
  /// In en, this message translates to:
  /// **'Manage your Kee Vault account'**
  String get manageAccountDetail;

  /// No description provided for @manageAccount.
  ///
  /// In en, this message translates to:
  /// **'Manage account'**
  String get manageAccount;

  /// No description provided for @emailValidationFail.
  ///
  /// In en, this message translates to:
  /// **'Not a valid email address. Please try again.'**
  String get emailValidationFail;

  /// No description provided for @biometricSignIn.
  ///
  /// In en, this message translates to:
  /// **'Enable Quick sign-in (biometrics)'**
  String get biometricSignIn;

  /// No description provided for @enableAutofillRequired.
  ///
  /// In en, this message translates to:
  /// **'You must change your device\'s Autofill provider to {appName}.'**
  String enableAutofillRequired(Object appName);

  /// No description provided for @autofillEnabled.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault is correctly set as your device\'s Autofill provider.'**
  String get autofillEnabled;

  /// No description provided for @autofillRequiresQU.
  ///
  /// In en, this message translates to:
  /// **' You need to add a Passcode, FaceId or TouchId to your device too!'**
  String get autofillRequiresQU;

  /// No description provided for @enableAutofill.
  ///
  /// In en, this message translates to:
  /// **'Enable Autofill'**
  String get enableAutofill;

  /// No description provided for @enableAutofillIosInstructions.
  ///
  /// In en, this message translates to:
  /// **'1. Please switch to your device\'s Settings app and load the \"Passwords\" section.\n\n2. Click on \"AutoFill passwords\".\n\n3. Ensure the switch at the top is enabled.\n\n4. Deselect Keychain (or other selected items) and then select \"{appName}\".\n\nThen switch back to this Kee Vault App and click \"OK\" to confirm that you are finished.\n\nFinally, double check that the status information in the Kee Vault Settings page now says that AutoFill is enabled.\n\nApologies that we can\'t make this easier - Apple won\'t allow us to help you in this situation.'**
  String enableAutofillIosInstructions(Object appName);

  /// No description provided for @manageAccountSettingsDetail.
  ///
  /// In en, this message translates to:
  /// **'Edit your subscription, payment details or email contact preferences from the Kee Vault Account website.'**
  String get manageAccountSettingsDetail;

  /// No description provided for @deviceAutoFill.
  ///
  /// In en, this message translates to:
  /// **'Device AutoFill'**
  String get deviceAutoFill;

  /// No description provided for @quickSignIn.
  ///
  /// In en, this message translates to:
  /// **'Quick sign-in'**
  String get quickSignIn;

  /// No description provided for @quickSignInExplainer.
  ///
  /// In en, this message translates to:
  /// **'Use device biometrics or {pinName} for faster sign-in'**
  String quickSignInExplainer(Object pinName);

  /// No description provided for @integrationSettings.
  ///
  /// In en, this message translates to:
  /// **'Integration settings'**
  String get integrationSettings;

  /// No description provided for @integrationSettingsExplainer.
  ///
  /// In en, this message translates to:
  /// **'These settings help you to refine when this entry is autofilled into other apps and websites. Some settings apply only to when you use Kee on a desktop computer and others only to specific mobile platforms (such as Android).'**
  String get integrationSettingsExplainer;

  /// No description provided for @additionalUrlsToMatch.
  ///
  /// In en, this message translates to:
  /// **'Additional URLs to match'**
  String get additionalUrlsToMatch;

  /// No description provided for @androidAppIdsToMatch.
  ///
  /// In en, this message translates to:
  /// **'Android app technical names to match'**
  String get androidAppIdsToMatch;

  /// No description provided for @showEntryInBrowsersAndApps.
  ///
  /// In en, this message translates to:
  /// **'Offer this entry for autofill in the Kee browser extension on desktop, and in apps and browsers on mobile'**
  String get showEntryInBrowsersAndApps;

  /// No description provided for @browserExtensionBehaviour.
  ///
  /// In en, this message translates to:
  /// **'Browser extension autofill and autosubmit'**
  String get browserExtensionBehaviour;

  /// No description provided for @overrideBehaviour.
  ///
  /// In en, this message translates to:
  /// **'Override behaviour'**
  String get overrideBehaviour;

  /// No description provided for @behaviourDefault.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get behaviourDefault;

  /// No description provided for @behaviourAutofillAndAutosubmit.
  ///
  /// In en, this message translates to:
  /// **'Autofill and autosubmit'**
  String get behaviourAutofillAndAutosubmit;

  /// No description provided for @behaviourAutofillNeverAutosubmit.
  ///
  /// In en, this message translates to:
  /// **'Autofill but never autosubmit'**
  String get behaviourAutofillNeverAutosubmit;

  /// No description provided for @behaviourNeverAutosubmit.
  ///
  /// In en, this message translates to:
  /// **'Never autosubmit'**
  String get behaviourNeverAutosubmit;

  /// No description provided for @behaviourNeverAutofill.
  ///
  /// In en, this message translates to:
  /// **'Never autofill'**
  String get behaviourNeverAutofill;

  /// No description provided for @behaviourAlwaysAutofill.
  ///
  /// In en, this message translates to:
  /// **'Autofill, with the usual autosubmit'**
  String get behaviourAlwaysAutofill;

  /// No description provided for @minURLMatchAccuracyExactWarning.
  ///
  /// In en, this message translates to:
  /// **'If you select Exact (for use on desktop web browsers) we\'ll use Hostname matching on mobile instead because Android and iOS do not permit Exact matching.'**
  String get minURLMatchAccuracyExactWarning;

  /// No description provided for @add.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get add;

  /// No description provided for @minimumMatchAccuracyDomainExplainer.
  ///
  /// In en, this message translates to:
  /// **'The URL only needs to be part of the same domain to match.'**
  String get minimumMatchAccuracyDomainExplainer;

  /// No description provided for @minimumMatchAccuracyHostnameExplainer.
  ///
  /// In en, this message translates to:
  /// **'The URL must match the hostname (domain and subdomains) and port.'**
  String get minimumMatchAccuracyHostnameExplainer;

  /// No description provided for @minimumMatchAccuracyExactExplainer.
  ///
  /// In en, this message translates to:
  /// **'The URL must match exactly including full path and query string.'**
  String get minimumMatchAccuracyExactExplainer;

  /// No description provided for @setDefault.
  ///
  /// In en, this message translates to:
  /// **'Set as default'**
  String get setDefault;

  /// No description provided for @additionalCharacters.
  ///
  /// In en, this message translates to:
  /// **'Additional characters'**
  String get additionalCharacters;

  /// No description provided for @preset.
  ///
  /// In en, this message translates to:
  /// **'Preset'**
  String get preset;

  /// No description provided for @managePresets.
  ///
  /// In en, this message translates to:
  /// **'Manage presets'**
  String get managePresets;

  /// No description provided for @managePasswordPresets.
  ///
  /// In en, this message translates to:
  /// **'Manage password presets'**
  String get managePasswordPresets;

  /// No description provided for @move.
  ///
  /// In en, this message translates to:
  /// **'Move'**
  String get move;

  /// No description provided for @newGroup.
  ///
  /// In en, this message translates to:
  /// **'New Group'**
  String get newGroup;

  /// No description provided for @longPressGroupExplanation.
  ///
  /// In en, this message translates to:
  /// **'Long-press on a group to rename, move or delete it, or to create a new subgroup.'**
  String get longPressGroupExplanation;

  /// No description provided for @rightClickGroupExplanation.
  ///
  /// In en, this message translates to:
  /// **'Right-click on a group to rename, move or delete it, or to create a new subgroup.'**
  String get rightClickGroupExplanation;

  /// No description provided for @restore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get restore;

  /// No description provided for @groupNameRenameExplanation.
  ///
  /// In en, this message translates to:
  /// **'Enter the new name for the group'**
  String get groupNameRenameExplanation;

  /// No description provided for @groupNameNewExplanation.
  ///
  /// In en, this message translates to:
  /// **'Enter the name for the new group'**
  String get groupNameNewExplanation;

  /// No description provided for @deleteGroupConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete the group and all entries within it?'**
  String get deleteGroupConfirm;

  /// No description provided for @permanentlyDeleteGroupConfirm.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete the group and all entries within it? This cannot be undone.'**
  String get permanentlyDeleteGroupConfirm;

  /// No description provided for @chooseNewParentGroupForGroup.
  ///
  /// In en, this message translates to:
  /// **'Select the new parent for the \"{name}\" group'**
  String chooseNewParentGroupForGroup(Object name);

  /// No description provided for @chooseNewParentGroupForEntry.
  ///
  /// In en, this message translates to:
  /// **'Select the group for this entry'**
  String get chooseNewParentGroupForEntry;

  /// No description provided for @chooseRestoreGroup.
  ///
  /// In en, this message translates to:
  /// **'Select the group in which to restore this item'**
  String get chooseRestoreGroup;

  /// No description provided for @labelsExplanation.
  ///
  /// In en, this message translates to:
  /// **'Labels allow you to categorise your entries.'**
  String get labelsExplanation;

  /// No description provided for @labelsExplanation2.
  ///
  /// In en, this message translates to:
  /// **'Unlike Groups, each entry can be assigned more than one label.'**
  String get labelsExplanation2;

  /// No description provided for @labelAssignmentExplanation.
  ///
  /// In en, this message translates to:
  /// **'Add new or existing labels to entries by editing the entry.'**
  String get labelAssignmentExplanation;

  /// No description provided for @labelFilteringHint.
  ///
  /// In en, this message translates to:
  /// **'Select labels above to display only entries with a matching label.'**
  String get labelFilteringHint;

  /// No description provided for @label.
  ///
  /// In en, this message translates to:
  /// **'Label'**
  String get label;

  /// No description provided for @labels.
  ///
  /// In en, this message translates to:
  /// **'Labels'**
  String get labels;

  /// No description provided for @colorsExplanation.
  ///
  /// In en, this message translates to:
  /// **'Colours allow you to categorise your entries in a more simplistic and visual way than Groups or Labels.'**
  String get colorsExplanation;

  /// No description provided for @colorFilteringHint.
  ///
  /// In en, this message translates to:
  /// **'Select colours above to display only entries with a matching colour.'**
  String get colorFilteringHint;

  /// No description provided for @textFilteringHint.
  ///
  /// In en, this message translates to:
  /// **'These options change how Search uses your text input to find entries.'**
  String get textFilteringHint;

  /// No description provided for @searchSearchIn.
  ///
  /// In en, this message translates to:
  /// **'Search in these entry fields:'**
  String get searchSearchIn;

  /// No description provided for @searchOtherStandard.
  ///
  /// In en, this message translates to:
  /// **'Other standard fields'**
  String get searchOtherStandard;

  /// No description provided for @searchOtherSecure.
  ///
  /// In en, this message translates to:
  /// **'Other protected fields'**
  String get searchOtherSecure;

  /// No description provided for @notes.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get notes;

  /// No description provided for @website.
  ///
  /// In en, this message translates to:
  /// **'Website'**
  String get website;

  /// No description provided for @searchHistory.
  ///
  /// In en, this message translates to:
  /// **'Include entry history'**
  String get searchHistory;

  /// No description provided for @colors.
  ///
  /// In en, this message translates to:
  /// **'Colours'**
  String get colors;

  /// No description provided for @filteredByCriteria.
  ///
  /// In en, this message translates to:
  /// **'Filtered by {criteria}'**
  String filteredByCriteria(Object criteria);

  /// No description provided for @chooseAnIcon.
  ///
  /// In en, this message translates to:
  /// **'Choose an icon'**
  String get chooseAnIcon;

  /// No description provided for @generateSinglePassword.
  ///
  /// In en, this message translates to:
  /// **'Generate single password'**
  String get generateSinglePassword;

  /// No description provided for @vaultStatusActionNeeded.
  ///
  /// In en, this message translates to:
  /// **'Action needed'**
  String get vaultStatusActionNeeded;

  /// No description provided for @vaultStatusUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading'**
  String get vaultStatusUploading;

  /// No description provided for @vaultStatusSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving'**
  String get vaultStatusSaving;

  /// No description provided for @vaultStatusRefreshing.
  ///
  /// In en, this message translates to:
  /// **'Refreshing'**
  String get vaultStatusRefreshing;

  /// No description provided for @vaultSavingProgress.
  ///
  /// In en, this message translates to:
  /// **'Saving: {percent}%'**
  String vaultSavingProgress(Object percent);

  /// No description provided for @vaultOpeningProgress.
  ///
  /// In en, this message translates to:
  /// **'Opening: {percent}%'**
  String vaultOpeningProgress(Object percent);

  /// No description provided for @vaultMergingProgress.
  ///
  /// In en, this message translates to:
  /// **'Merging: {percent}%'**
  String vaultMergingProgress(Object percent);

  /// No description provided for @vaultImportingProgress.
  ///
  /// In en, this message translates to:
  /// **'Importing: {percent}%'**
  String vaultImportingProgress(Object percent);

  /// No description provided for @vaultStatusError.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get vaultStatusError;

  /// No description provided for @vaultStatusSaveNeeded.
  ///
  /// In en, this message translates to:
  /// **'Save needed'**
  String get vaultStatusSaveNeeded;

  /// No description provided for @vaultStatusLoaded.
  ///
  /// In en, this message translates to:
  /// **'Loaded'**
  String get vaultStatusLoaded;

  /// No description provided for @vaultStatusUnknownState.
  ///
  /// In en, this message translates to:
  /// **'Unknown state'**
  String get vaultStatusUnknownState;

  /// No description provided for @vaultStatusDescSyncPasswordNeeded.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault needs your password again before it can synchronise with your other devices. Changes are kept on this device until then.'**
  String get vaultStatusDescSyncPasswordNeeded;

  /// No description provided for @vaultStatusDescMerging.
  ///
  /// In en, this message translates to:
  /// **'Merging your changes from your other devices'**
  String get vaultStatusDescMerging;

  /// No description provided for @vaultStatusDescUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading your changes'**
  String get vaultStatusDescUploading;

  /// No description provided for @vaultStatusDescSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving your changes'**
  String get vaultStatusDescSaving;

  /// No description provided for @vaultStatusDescRefreshing.
  ///
  /// In en, this message translates to:
  /// **'Checking for changes from your other devices'**
  String get vaultStatusDescRefreshing;

  /// No description provided for @vaultStatusDescSaveNeeded.
  ///
  /// In en, this message translates to:
  /// **'There are changes from your other devices that have not been combined with the changes on this device yet. Save to combine them.'**
  String get vaultStatusDescSaveNeeded;

  /// No description provided for @vaultSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault could not finish saving or synchronising your vault. Nothing has been lost: your changes are still open on this device.'**
  String get vaultSyncFailed;

  /// No description provided for @vaultSaveFailedLocally.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault could not save your changes on this device. They are still open, so try again. If this keeps happening, check that your device (or browser) has free storage space.'**
  String get vaultSaveFailedLocally;

  /// No description provided for @vaultUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Your changes are saved on this device but could not be uploaded. Kee Vault will try again automatically, or you can try now.'**
  String get vaultUploadFailed;

  /// No description provided for @syncPasswordBanner.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault needs your password again to synchronise with your other devices. You can keep using your vault: changes are kept on this device until then.'**
  String get syncPasswordBanner;

  /// No description provided for @syncPasswordBannerAction.
  ///
  /// In en, this message translates to:
  /// **'Enter password'**
  String get syncPasswordBannerAction;

  /// No description provided for @syncPasswordDialogExplanation.
  ///
  /// In en, this message translates to:
  /// **'Your session has expired or your password was changed on another device. Enter your current Kee Vault password to synchronise.'**
  String get syncPasswordDialogExplanation;

  /// No description provided for @syncPasswordNotAccepted.
  ///
  /// In en, this message translates to:
  /// **'That password was not accepted. Check it and try again.'**
  String get syncPasswordNotAccepted;

  /// No description provided for @syncPasswordSubmit.
  ///
  /// In en, this message translates to:
  /// **'Synchronise'**
  String get syncPasswordSubmit;

  /// No description provided for @reenterYourPassword.
  ///
  /// In en, this message translates to:
  /// **'Please re-enter your password'**
  String get reenterYourPassword;

  /// No description provided for @vaultStatusDescLoaded.
  ///
  /// In en, this message translates to:
  /// **'Your Vault is loaded and ready for use.'**
  String get vaultStatusDescLoaded;

  /// No description provided for @vaultStatusDescUnknown.
  ///
  /// In en, this message translates to:
  /// **'If this situation does not automatically resolve itself within a minute, please check the Console Log in the Help section, report the problem and restart the app.'**
  String get vaultStatusDescUnknown;

  /// No description provided for @unlockRequired.
  ///
  /// In en, this message translates to:
  /// **'Unlock your Vault'**
  String get unlockRequired;

  /// No description provided for @unlockRequiredForAccount.
  ///
  /// In en, this message translates to:
  /// **'Unlock your Vault ({email})'**
  String unlockRequiredForAccount(Object email);

  /// No description provided for @tryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get tryAgain;

  /// No description provided for @notSignedIn.
  ///
  /// In en, this message translates to:
  /// **'Not signed in'**
  String get notSignedIn;

  /// No description provided for @filterTooltipClosed.
  ///
  /// In en, this message translates to:
  /// **'Reveal search options and other filters'**
  String get filterTooltipClosed;

  /// No description provided for @filterTooltipOpen.
  ///
  /// In en, this message translates to:
  /// **'Show matching entries'**
  String get filterTooltipOpen;

  /// No description provided for @newProfile.
  ///
  /// In en, this message translates to:
  /// **'New profile'**
  String get newProfile;

  /// No description provided for @localOnlyAgree1.
  ///
  /// In en, this message translates to:
  /// **'You need to agree to the '**
  String get localOnlyAgree1;

  /// No description provided for @localOnlyAgree2.
  ///
  /// In en, this message translates to:
  /// **'Terms of Service and Privacy Statement'**
  String get localOnlyAgree2;

  /// No description provided for @localOnlyAgree3.
  ///
  /// In en, this message translates to:
  /// **'. We\'ll remember this until you uninstall the app or clear the app data. You MUST avoid clearing stored App data or you will also delete the passwords, usernames and other data you store in the app!'**
  String get localOnlyAgree3;

  /// No description provided for @localOnlyAgree4.
  ///
  /// In en, this message translates to:
  /// **'I understand and agree to the above'**
  String get localOnlyAgree4;

  /// No description provided for @creating.
  ///
  /// In en, this message translates to:
  /// **'Creating'**
  String get creating;

  /// No description provided for @freeUserTermsPopup1.
  ///
  /// In en, this message translates to:
  /// **'By using this app for free without an associated Kee Vault account, you are bound by the same terms and privacy policy as a user with an Account.'**
  String get freeUserTermsPopup1;

  /// No description provided for @freeUserTermsPopup2.
  ///
  /// In en, this message translates to:
  /// **'However, some terms will obviously not be relevant to you immediately. To save time, you could skip these sections of the Terms of Service: B - Account Terms, E - Payment, F - Free Trial and G - Cancellation and Termination, although you might wish to review them anyway if you think that you may sign up for an Account one day in the future.'**
  String get freeUserTermsPopup2;

  /// No description provided for @freeUserTermsPopup3.
  ///
  /// In en, this message translates to:
  /// **'You can view the documents here:'**
  String get freeUserTermsPopup3;

  /// No description provided for @freeUserTermsPopup4.
  ///
  /// In en, this message translates to:
  /// **'You will be given a further opportunity to review these documents if you later create a Kee Vault account.'**
  String get freeUserTermsPopup4;

  /// No description provided for @chooseAPassword.
  ///
  /// In en, this message translates to:
  /// **'Please choose a password'**
  String get chooseAPassword;

  /// No description provided for @localOnlyIntro.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault supports one free user on your device. The passwords you store into your Vault will be held securely on only this device so you should ensure that you do not delete the App\'s Data and that you take regular backups.'**
  String get localOnlyIntro;

  /// No description provided for @noEntriesCreateNewInstruction.
  ///
  /// In en, this message translates to:
  /// **'You have no password entries yet. Create one using the + button below. If you have passwords already stored in the standard KDBX (KeePass) format you can import them.'**
  String get noEntriesCreateNewInstruction;

  /// No description provided for @importUnlockRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your other password. This may be the old password you used on this device.'**
  String get importUnlockRequired;

  /// No description provided for @importedFree1.
  ///
  /// In en, this message translates to:
  /// **'Thanks for signing in to a Kee Vault account. You already had a locally stored Vault on this device.'**
  String get importedFree1;

  /// No description provided for @importedFree2.
  ///
  /// In en, this message translates to:
  /// **'We have automatically imported your local passwords to a new Group in your Kee Vault account. You may wish to rename the group or manually remove/edit the entries to resolve any duplication. You can read more about this and find more detailed instructions in '**
  String get importedFree2;

  /// No description provided for @thisCommunityForumTopic.
  ///
  /// In en, this message translates to:
  /// **'this community forum topic'**
  String get thisCommunityForumTopic;

  /// No description provided for @importedManual.
  ///
  /// In en, this message translates to:
  /// **'We have imported your passwords to a new Group in your Kee Vault. You may wish to rename the group or manually remove/edit the entries to resolve any duplication. You can read more about this and find more detailed instructions in '**
  String get importedManual;

  /// No description provided for @importComplete.
  ///
  /// In en, this message translates to:
  /// **'Import completed'**
  String get importComplete;

  /// No description provided for @importedContinueToVault.
  ///
  /// In en, this message translates to:
  /// **'Continue to your Vault'**
  String get importedContinueToVault;

  /// No description provided for @export.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get export;

  /// No description provided for @importExport.
  ///
  /// In en, this message translates to:
  /// **'Import / Export'**
  String get importExport;

  /// No description provided for @importKdbx.
  ///
  /// In en, this message translates to:
  /// **'.kdbx file (Kee Vault, KeePass, etc.)'**
  String get importKdbx;

  /// No description provided for @willTrySamePasswordFirst.
  ///
  /// In en, this message translates to:
  /// **'We\'ll try using the same password you have used to open your current Kee Vault. If that doesn\'t work, you can type in the correct password in a moment.'**
  String get willTrySamePasswordFirst;

  /// No description provided for @keeVaultFormatExplainer.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault uses a standard format to securely store your passwords. You are free to export your passwords in this format to create a backup of your data. You can also import additional passwords to your vault from this screen.'**
  String get keeVaultFormatExplainer;

  /// No description provided for @exportUsesCurrentPassword.
  ///
  /// In en, this message translates to:
  /// **'Exports are encrypted and can be unlocked using the same password you use to open your Kee Vault.'**
  String get exportUsesCurrentPassword;

  /// No description provided for @rememberExportsDoNotUpdate.
  ///
  /// In en, this message translates to:
  /// **'Remember that Exports do not automatically update. The information stored within and the password required to unlock it does not change after you create the export.'**
  String get rememberExportsDoNotUpdate;

  /// No description provided for @rememberFilterGroup.
  ///
  /// In en, this message translates to:
  /// **'Remember chosen filter group'**
  String get rememberFilterGroup;

  /// No description provided for @show.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get show;

  /// No description provided for @hide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get hide;

  /// No description provided for @resetEntryToThis.
  ///
  /// In en, this message translates to:
  /// **'Reset entry to this state'**
  String get resetEntryToThis;

  /// No description provided for @entryHistory.
  ///
  /// In en, this message translates to:
  /// **'Entry history'**
  String get entryHistory;

  /// No description provided for @entryHistoryExplainer.
  ///
  /// In en, this message translates to:
  /// **'Old versions of this entry are listed below. If you need to revert to an older version, we will automatically add your latest saved version to this list.'**
  String get entryHistoryExplainer;

  /// No description provided for @revertUnsavedWarning.
  ///
  /// In en, this message translates to:
  /// **'Your unsaved changes will be permanently lost if you change to this older version now. Do you want to discard your changes?'**
  String get revertUnsavedWarning;

  /// No description provided for @entryAttachmentSizeWarning.
  ///
  /// In en, this message translates to:
  /// **'Medium-sized file attachments like this one are allowed. However, including more than a small number of them in your Vault will significantly slow down common tasks such as signing-in to your Vault and saving changes. Try to keep your attachments below 20KB'**
  String get entryAttachmentSizeWarning;

  /// No description provided for @entryAttachmentSizeError.
  ///
  /// In en, this message translates to:
  /// **'Large-sized file attachments like this one are not allowed because including them in your Vault will significantly slow down common tasks such as signing-in to your Vault and saving changes. Keep your attachments to a maximum of 250KB'**
  String get entryAttachmentSizeError;

  /// No description provided for @addAttachment.
  ///
  /// In en, this message translates to:
  /// **'Add small attachment'**
  String get addAttachment;

  /// No description provided for @sizeBytes.
  ///
  /// In en, this message translates to:
  /// **'{count} bytes'**
  String sizeBytes(Object count);

  /// No description provided for @deleteAttachment.
  ///
  /// In en, this message translates to:
  /// **'Delete attachment'**
  String get deleteAttachment;

  /// No description provided for @share.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get share;

  /// No description provided for @attachmentConfirmDelete.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete {name}'**
  String attachmentConfirmDelete(Object name);

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @permissionError.
  ///
  /// In en, this message translates to:
  /// **'Permission error'**
  String get permissionError;

  /// No description provided for @permissionDeniedPermanentlyError.
  ///
  /// In en, this message translates to:
  /// **'Sorry, we can\'t {action} unless you grant us permission. Please grant the permission in your settings and then try again.'**
  String permissionDeniedPermanentlyError(Object action);

  /// No description provided for @cancelExportOrImport.
  ///
  /// In en, this message translates to:
  /// **'Cancel {action}'**
  String cancelExportOrImport(Object action);

  /// No description provided for @openSettings.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get openSettings;

  /// No description provided for @permissionDeniedError.
  ///
  /// In en, this message translates to:
  /// **'Sorry, we can\'t {action} unless you grant us permission. Please try again.'**
  String permissionDeniedError(Object action);

  /// No description provided for @exportError.
  ///
  /// In en, this message translates to:
  /// **'Export error'**
  String get exportError;

  /// No description provided for @importError.
  ///
  /// In en, this message translates to:
  /// **'Import error'**
  String get importError;

  /// No description provided for @exportErrorDetails.
  ///
  /// In en, this message translates to:
  /// **'Sorry, we were unable to export to this location. Please check that you have enabled the necessary permissions for Kee Vault to access the file. If you still have problems please report it on the community forum along with full details of your device so that we can investigate whether we can add support for your particular device in future.'**
  String get exportErrorDetails;

  /// No description provided for @importErrorDetails.
  ///
  /// In en, this message translates to:
  /// **'Sorry, we were unable to import this file. Please check that it is a valid KDBX file and that you have enabled the necessary permissions for Kee Vault to access the file. If you still have problems please report it on the community forum along with full details of your device so that we can investigate whether we can add support for your particular device in future.'**
  String get importErrorDetails;

  /// No description provided for @importErrorKdbx.
  ///
  /// In en, this message translates to:
  /// **'Sorry, we were unable to import this KDBX file. You probably need to save it in a different way. More details: '**
  String get importErrorKdbx;

  /// No description provided for @exportDirtyFileWarning.
  ///
  /// In en, this message translates to:
  /// **'We export the latest saved version of your Kee Vault. You may want to save your current changes before exporting.'**
  String get exportDirtyFileWarning;

  /// No description provided for @exportAnyway.
  ///
  /// In en, this message translates to:
  /// **'Export anyway'**
  String get exportAnyway;

  /// No description provided for @incorrectFile.
  ///
  /// In en, this message translates to:
  /// **'Incorrect file'**
  String get incorrectFile;

  /// No description provided for @selectKdbxFile.
  ///
  /// In en, this message translates to:
  /// **'Please select a KDBX file.'**
  String get selectKdbxFile;

  /// No description provided for @otpManualError.
  ///
  /// In en, this message translates to:
  /// **'Invalid TOTP code'**
  String get otpManualError;

  /// No description provided for @otpManualErrorBody.
  ///
  /// In en, this message translates to:
  /// **'You did not enter a valid TOTP base32 code. Please try again.'**
  String get otpManualErrorBody;

  /// No description provided for @otpManualTitle.
  ///
  /// In en, this message translates to:
  /// **'Time-based One Time Password'**
  String get otpManualTitle;

  /// No description provided for @otpCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'TOTP code (base32 format)'**
  String get otpCodeLabel;

  /// No description provided for @permissionSettingsOpenError.
  ///
  /// In en, this message translates to:
  /// **'Sorry, your device did not allow us to open the settings for this app. Please use your device settings app to find and change the permissions settings for Kee Vault and then return here to try again.'**
  String get permissionSettingsOpenError;

  /// No description provided for @addField.
  ///
  /// In en, this message translates to:
  /// **'Add field'**
  String get addField;

  /// No description provided for @addTOTPSecret.
  ///
  /// In en, this message translates to:
  /// **'Add TOTP / 2FA secret'**
  String get addTOTPSecret;

  /// No description provided for @exported.
  ///
  /// In en, this message translates to:
  /// **'Exported'**
  String get exported;

  /// No description provided for @visitTheForum.
  ///
  /// In en, this message translates to:
  /// **'Visit the forum'**
  String get visitTheForum;

  /// No description provided for @enterNumberBetweenXAndY.
  ///
  /// In en, this message translates to:
  /// **'Enter a number between {x} and {y}'**
  String enterNumberBetweenXAndY(Object x, Object y);

  /// No description provided for @requireFullPasswordEvery.
  ///
  /// In en, this message translates to:
  /// **'Require full password every (days)'**
  String get requireFullPasswordEvery;

  /// No description provided for @automaticallySignInFor.
  ///
  /// In en, this message translates to:
  /// **'Automatically sign-in for (seconds)'**
  String get automaticallySignInFor;

  /// No description provided for @confirmItsYou.
  ///
  /// In en, this message translates to:
  /// **'To access your passwords please confirm it\'s you'**
  String get confirmItsYou;

  /// No description provided for @rememberVaultPassword.
  ///
  /// In en, this message translates to:
  /// **'Remember your Vault password?'**
  String get rememberVaultPassword;

  /// No description provided for @biometricsStoreDescription.
  ///
  /// In en, this message translates to:
  /// **'Access Kee Vault faster by protecting your password with biometrics or your device {PINname}'**
  String biometricsStoreDescription(Object PINname);

  /// No description provided for @hexadecimal.
  ///
  /// In en, this message translates to:
  /// **'Hexadecimal'**
  String get hexadecimal;

  /// No description provided for @openLogConsole.
  ///
  /// In en, this message translates to:
  /// **'Share/view logs'**
  String get openLogConsole;

  /// No description provided for @autofilling.
  ///
  /// In en, this message translates to:
  /// **'Autofilling'**
  String get autofilling;

  /// No description provided for @permissionReasonAttachFile.
  ///
  /// In en, this message translates to:
  /// **'attach a file'**
  String get permissionReasonAttachFile;

  /// No description provided for @permissionReasonScanBarcodes.
  ///
  /// In en, this message translates to:
  /// **'quickly scan QR codes (barcodes)'**
  String get permissionReasonScanBarcodes;

  /// No description provided for @attachmentError.
  ///
  /// In en, this message translates to:
  /// **'Attachment error'**
  String get attachmentError;

  /// No description provided for @attachmentErrorDetails.
  ///
  /// In en, this message translates to:
  /// **'Sorry, we were unable to attach this file. Please check that you have enabled the necessary permissions for Kee Vault to access the file. If you still have problems please report it on the community forum along with full details of your device so that we can investigate whether we can add support for your particular device in future.'**
  String get attachmentErrorDetails;

  /// No description provided for @errorCorruptField.
  ///
  /// In en, this message translates to:
  /// **' : A field in this entry is corrupt. Please check the \'Help > Console log\' for details.'**
  String get errorCorruptField;

  /// No description provided for @gotIt.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get gotIt;

  /// No description provided for @yourPasswordEntries.
  ///
  /// In en, this message translates to:
  /// **'Your password entries'**
  String get yourPasswordEntries;

  /// No description provided for @introSortYourEntries.
  ///
  /// In en, this message translates to:
  /// **'\nSort your entries'**
  String get introSortYourEntries;

  /// No description provided for @introFilter.
  ///
  /// In en, this message translates to:
  /// **'\nFilter by group, label, colour and text'**
  String get introFilter;

  /// No description provided for @viewEntries.
  ///
  /// In en, this message translates to:
  /// **'View Entries'**
  String get viewEntries;

  /// No description provided for @createSecurePassword.
  ///
  /// In en, this message translates to:
  /// **'Create secure password'**
  String get createSecurePassword;

  /// No description provided for @renamingField.
  ///
  /// In en, this message translates to:
  /// **'Renaming field'**
  String get renamingField;

  /// No description provided for @renameFieldEnterNewName.
  ///
  /// In en, this message translates to:
  /// **'Enter the new name for the field'**
  String get renameFieldEnterNewName;

  /// No description provided for @copySecret.
  ///
  /// In en, this message translates to:
  /// **'Copy Secret'**
  String get copySecret;

  /// No description provided for @entryIntegrationHintNewUrl.
  ///
  /// In en, this message translates to:
  /// **'New URL (include https://)'**
  String get entryIntegrationHintNewUrl;

  /// No description provided for @entryIntegrationHintNewId.
  ///
  /// In en, this message translates to:
  /// **'New ID (e.g. com.example... )'**
  String get entryIntegrationHintNewId;

  /// No description provided for @protectedClickToReveal.
  ///
  /// In en, this message translates to:
  /// **'Protected field. Click to reveal.'**
  String get protectedClickToReveal;

  /// No description provided for @showProtectedField.
  ///
  /// In en, this message translates to:
  /// **'Show protected field'**
  String get showProtectedField;

  /// No description provided for @renamingPreset.
  ///
  /// In en, this message translates to:
  /// **'Renaming preset'**
  String get renamingPreset;

  /// No description provided for @enterNewPresetName.
  ///
  /// In en, this message translates to:
  /// **'Enter the new name for the preset'**
  String get enterNewPresetName;

  /// No description provided for @presetNameReserved.
  ///
  /// In en, this message translates to:
  /// **'This name is used by a built-in preset. Please choose a different name.'**
  String get presetNameReserved;

  /// No description provided for @search.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get search;

  /// No description provided for @name.
  ///
  /// In en, this message translates to:
  /// **'name'**
  String get name;

  /// No description provided for @title.
  ///
  /// In en, this message translates to:
  /// **'title'**
  String get title;

  /// No description provided for @user.
  ///
  /// In en, this message translates to:
  /// **'user'**
  String get user;

  /// No description provided for @userEmail.
  ///
  /// In en, this message translates to:
  /// **'User/Email'**
  String get userEmail;

  /// No description provided for @group.
  ///
  /// In en, this message translates to:
  /// **'group'**
  String get group;

  /// No description provided for @saveChanges.
  ///
  /// In en, this message translates to:
  /// **'Confirm changes'**
  String get saveChanges;

  /// No description provided for @discardChanges.
  ///
  /// In en, this message translates to:
  /// **'Discard changes'**
  String get discardChanges;

  /// No description provided for @help.
  ///
  /// In en, this message translates to:
  /// **'Help'**
  String get help;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @menuTrash.
  ///
  /// In en, this message translates to:
  /// **'Bin'**
  String get menuTrash;

  /// No description provided for @menuSetGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get menuSetGeneral;

  /// No description provided for @menuEmptyTrash.
  ///
  /// In en, this message translates to:
  /// **'Empty Bin'**
  String get menuEmptyTrash;

  /// No description provided for @menuEmptyTrashAlert.
  ///
  /// In en, this message translates to:
  /// **'Empty Bin?'**
  String get menuEmptyTrashAlert;

  /// No description provided for @menuEmptyTrashAlertBody.
  ///
  /// In en, this message translates to:
  /// **'You will not be able to get the entries back'**
  String get menuEmptyTrashAlertBody;

  /// No description provided for @alertYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get alertYes;

  /// No description provided for @alertNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get alertNo;

  /// No description provided for @alertOk.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get alertOk;

  /// No description provided for @alertCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get alertCancel;

  /// No description provided for @alertCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get alertCopy;

  /// No description provided for @alertClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get alertClose;

  /// No description provided for @footerTitleGen.
  ///
  /// In en, this message translates to:
  /// **'Generate'**
  String get footerTitleGen;

  /// No description provided for @genLen.
  ///
  /// In en, this message translates to:
  /// **'Length'**
  String get genLen;

  /// No description provided for @genPresetPronounceable.
  ///
  /// In en, this message translates to:
  /// **'Pronounceable'**
  String get genPresetPronounceable;

  /// No description provided for @genPresetMed.
  ///
  /// In en, this message translates to:
  /// **'Medium security'**
  String get genPresetMed;

  /// No description provided for @genPresetHigh.
  ///
  /// In en, this message translates to:
  /// **'High security'**
  String get genPresetHigh;

  /// No description provided for @genPresetVeryHigh.
  ///
  /// In en, this message translates to:
  /// **'Very high security'**
  String get genPresetVeryHigh;

  /// No description provided for @genPresetPin4.
  ///
  /// In en, this message translates to:
  /// **'4-digit PIN'**
  String get genPresetPin4;

  /// No description provided for @genPresetMac.
  ///
  /// In en, this message translates to:
  /// **'MAC address'**
  String get genPresetMac;

  /// No description provided for @tagRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get tagRename;

  /// No description provided for @genPsTitle.
  ///
  /// In en, this message translates to:
  /// **'Generator Presets'**
  String get genPsTitle;

  /// No description provided for @genPsDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete preset'**
  String get genPsDelete;

  /// No description provided for @genPsDefault.
  ///
  /// In en, this message translates to:
  /// **'Selected by default'**
  String get genPsDefault;

  /// No description provided for @genPsUpper.
  ///
  /// In en, this message translates to:
  /// **'Uppercase latin letters'**
  String get genPsUpper;

  /// No description provided for @genPsLower.
  ///
  /// In en, this message translates to:
  /// **'Lowercase latin letters'**
  String get genPsLower;

  /// No description provided for @genPsDigits.
  ///
  /// In en, this message translates to:
  /// **'Digits'**
  String get genPsDigits;

  /// No description provided for @genPsSpecial.
  ///
  /// In en, this message translates to:
  /// **'Special symbols'**
  String get genPsSpecial;

  /// No description provided for @genPsBrackets.
  ///
  /// In en, this message translates to:
  /// **'Brackets'**
  String get genPsBrackets;

  /// No description provided for @genPsHigh.
  ///
  /// In en, this message translates to:
  /// **'High ASCII characters'**
  String get genPsHigh;

  /// No description provided for @genPsAmbiguous.
  ///
  /// In en, this message translates to:
  /// **'Ambiguous symbols'**
  String get genPsAmbiguous;

  /// No description provided for @searchCase.
  ///
  /// In en, this message translates to:
  /// **'Match case'**
  String get searchCase;

  /// No description provided for @searchRegex.
  ///
  /// In en, this message translates to:
  /// **'RegEx'**
  String get searchRegex;

  /// No description provided for @openUrl.
  ///
  /// In en, this message translates to:
  /// **'URL'**
  String get openUrl;

  /// No description provided for @openError.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get openError;

  /// No description provided for @detHistoryRevert.
  ///
  /// In en, this message translates to:
  /// **'Revert to state'**
  String get detHistoryRevert;

  /// No description provided for @detHistoryRevertAlert.
  ///
  /// In en, this message translates to:
  /// **'Revert to this history state?'**
  String get detHistoryRevertAlert;

  /// No description provided for @detSetIcon.
  ///
  /// In en, this message translates to:
  /// **'Change icon'**
  String get detSetIcon;

  /// No description provided for @detDelEntry.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get detDelEntry;

  /// No description provided for @detDelEntryPerm.
  ///
  /// In en, this message translates to:
  /// **'Delete permanently'**
  String get detDelEntryPerm;

  /// No description provided for @detGroup.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get detGroup;

  /// No description provided for @detCreated.
  ///
  /// In en, this message translates to:
  /// **'Created'**
  String get detCreated;

  /// No description provided for @detUpdated.
  ///
  /// In en, this message translates to:
  /// **'Updated'**
  String get detUpdated;

  /// No description provided for @detExpires.
  ///
  /// In en, this message translates to:
  /// **'Expires at'**
  String get detExpires;

  /// No description provided for @detExpiresNever.
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get detExpiresNever;

  /// No description provided for @detExpiresClear.
  ///
  /// In en, this message translates to:
  /// **'Clear expiry date'**
  String get detExpiresClear;

  /// No description provided for @detUuid.
  ///
  /// In en, this message translates to:
  /// **'UUID'**
  String get detUuid;

  /// No description provided for @copyXml.
  ///
  /// In en, this message translates to:
  /// **'Copy XML'**
  String get copyXml;

  /// No description provided for @developerModeTapsRemaining.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Tap 1 more time to enter developer mode} other{Tap {count} more times to enter developer mode}}'**
  String developerModeTapsRemaining(num count);

  /// No description provided for @developerModeEnabled.
  ///
  /// In en, this message translates to:
  /// **'Developer mode enabled'**
  String get developerModeEnabled;

  /// No description provided for @detNetField.
  ///
  /// In en, this message translates to:
  /// **'New Field'**
  String get detNetField;

  /// No description provided for @detFieldCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get detFieldCopied;

  /// No description provided for @otpExplainer1.
  ///
  /// In en, this message translates to:
  /// **'\"One Time Passwords\" (OTP) are a feature some websites offer to improve security. It is a type of Two/Multi Factor Authentication (2FA/MFA).'**
  String get otpExplainer1;

  /// No description provided for @detSetupOtpManualButton.
  ///
  /// In en, this message translates to:
  /// **'Enter code manually'**
  String get detSetupOtpManualButton;

  /// No description provided for @detOtpQrError.
  ///
  /// In en, this message translates to:
  /// **'QR code scan error'**
  String get detOtpQrError;

  /// No description provided for @detOtpQrErrorBody.
  ///
  /// In en, this message translates to:
  /// **'Sorry, we could not read the QR code, please try once again or contact the app authors with error details.'**
  String get detOtpQrErrorBody;

  /// No description provided for @detOtpQrWrong.
  ///
  /// In en, this message translates to:
  /// **'Wrong QR code'**
  String get detOtpQrWrong;

  /// No description provided for @detOtpQrWrongBody.
  ///
  /// In en, this message translates to:
  /// **'Your QR code was successfully scanned but it doesn\'t contain one-time password data.'**
  String get detOtpQrWrongBody;

  /// No description provided for @appCannotLock.
  ///
  /// In en, this message translates to:
  /// **'You have unsaved changes that will be lost. Continue?'**
  String get appCannotLock;

  /// No description provided for @setGenTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get setGenTheme;

  /// No description provided for @setGenThemeLt.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get setGenThemeLt;

  /// No description provided for @setGenThemeDk.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get setGenThemeDk;

  /// No description provided for @setGenTitlebarStyleDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get setGenTitlebarStyleDefault;

  /// No description provided for @setGenShowSubgroups.
  ///
  /// In en, this message translates to:
  /// **'Show entries from all subgroups'**
  String get setGenShowSubgroups;

  /// No description provided for @setFilePassNotMatch.
  ///
  /// In en, this message translates to:
  /// **'Passwords don\'t match, please type them again'**
  String get setFilePassNotMatch;

  /// No description provided for @signin.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signin;

  /// No description provided for @signout.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signout;

  /// No description provided for @newUser.
  ///
  /// In en, this message translates to:
  /// **'New User'**
  String get newUser;

  /// No description provided for @existingUser.
  ///
  /// In en, this message translates to:
  /// **'Existing User'**
  String get existingUser;

  /// No description provided for @register.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get register;

  /// No description provided for @createVault.
  ///
  /// In en, this message translates to:
  /// **'Create my Vault'**
  String get createVault;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @registrationBlurb1.
  ///
  /// In en, this message translates to:
  /// **'Choose a secure password to protect your Kee Vault. There are no \"requirements\" so just make it as strong as you can. Only you will know this password - it never leaves your device. It can not be reset so you must not forget it, but you can change it when you\'re signed in to Kee Vault.'**
  String get registrationBlurb1;

  /// No description provided for @newPassword.
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get newPassword;

  /// No description provided for @newPasswordRepeat.
  ///
  /// In en, this message translates to:
  /// **'New password (please repeat)'**
  String get newPasswordRepeat;

  /// No description provided for @passwordRepeat.
  ///
  /// In en, this message translates to:
  /// **'Password (please repeat)'**
  String get passwordRepeat;

  /// No description provided for @changeEmailPrefs.
  ///
  /// In en, this message translates to:
  /// **'Change email preferences'**
  String get changeEmailPrefs;

  /// No description provided for @changeCancelSubscription.
  ///
  /// In en, this message translates to:
  /// **'Change or Cancel Subscription'**
  String get changeCancelSubscription;

  /// No description provided for @subscriptionCancellationNotes.
  ///
  /// In en, this message translates to:
  /// **'Cancellation notes: If you cancel your subscription, once your current subscription term ends, we will delete your account in a way that protects your data at all times. After some time, your Kee Vault data will be permanently deleted so you must make sure that you have exported the latest copy of your data before you cancel your subscription. To continue using the app as a free user, you must first export your data to a KDBX file, then uninstall and reinstall the app. You can then import the exported KDBX file once you start using the app again as a free user. We recommend you plan carefully to minimise your risk of data loss.'**
  String get subscriptionCancellationNotes;

  /// No description provided for @accountDeletionNotes.
  ///
  /// In en, this message translates to:
  /// **'You don\'t need to delete your account. If you want to cancel your subscription, just do that using the information above. We\'ll then automatically delete your account, but if you really want to take additional steps to request the deletion of your account, we have created a way for you to do this on our website, which you can access by using the button below.'**
  String get accountDeletionNotes;

  /// No description provided for @deleteAccount.
  ///
  /// In en, this message translates to:
  /// **'Delete Account'**
  String get deleteAccount;

  /// No description provided for @yourSubscription.
  ///
  /// In en, this message translates to:
  /// **'Your Subscription'**
  String get yourSubscription;

  /// No description provided for @settingsNotSignedInError.
  ///
  /// In en, this message translates to:
  /// **'You are not signed in so we cannot proceed. Try returning to the app home page or kill and re-open the app if you are having trouble reaching the sign-in screen again.'**
  String get settingsNotSignedInError;

  /// No description provided for @serverMITMWarning.
  ///
  /// In en, this message translates to:
  /// **'Sign in failed because the response we received from the server indicates that it may be compromised. The most likely explanation is that someone near you or at your internet service provider is attempting to interfere with the secure connection and connect you to a malicious server (A Miscreant In The Middle attack). Find a different internet connection immediately, shut down the Kee Vault app and try again. If it keeps happening, your local device may be compromised. The security of your Kee Vault remains intact so you need not panic. More information about the error is available at https://forum.kee.pm/'**
  String get serverMITMWarning;

  /// No description provided for @import.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get import;

  /// No description provided for @importOtherInstructions1.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault can import directly from the password managers listed below.'**
  String get importOtherInstructions1;

  /// No description provided for @importOtherInstructions4.
  ///
  /// In en, this message translates to:
  /// **'Your app isn\'t listed? Export a CSV file and use the CSV option, or use KeePass to convert it to KDBX.'**
  String get importOtherInstructions4;

  /// No description provided for @domain.
  ///
  /// In en, this message translates to:
  /// **'Domain'**
  String get domain;

  /// No description provided for @exact.
  ///
  /// In en, this message translates to:
  /// **'Exact'**
  String get exact;

  /// No description provided for @hostname.
  ///
  /// In en, this message translates to:
  /// **'Hostname'**
  String get hostname;

  /// No description provided for @minURLMatchAccuracy.
  ///
  /// In en, this message translates to:
  /// **'Minimum accuracy for a URL match'**
  String get minURLMatchAccuracy;

  /// No description provided for @text.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get text;

  /// No description provided for @fieldName.
  ///
  /// In en, this message translates to:
  /// **'Field name'**
  String get fieldName;

  /// No description provided for @enabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get enabled;

  /// No description provided for @disabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get disabled;

  /// No description provided for @protectField.
  ///
  /// In en, this message translates to:
  /// **'Protect field'**
  String get protectField;

  /// No description provided for @unprotectField.
  ///
  /// In en, this message translates to:
  /// **'Unprotect field'**
  String get unprotectField;

  /// No description provided for @apply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get apply;

  /// No description provided for @saveExplainerAlertTitle.
  ///
  /// In en, this message translates to:
  /// **'Saving...'**
  String get saveExplainerAlertTitle;

  /// No description provided for @createNewEntry.
  ///
  /// In en, this message translates to:
  /// **'Create new entry'**
  String get createNewEntry;

  /// No description provided for @autofillSaveHeaderTrusted.
  ///
  /// In en, this message translates to:
  /// **'Check the new entry below, then tap Save to add it to your vault. It has not been saved yet.'**
  String get autofillSaveHeaderTrusted;

  /// No description provided for @autofillSaveHeaderUntrusted.
  ///
  /// In en, this message translates to:
  /// **'This entry has not been saved. Kee Vault could not verify the app or website that asked to save it, so it has not been linked to this entry. Only tap Save if you are sure it is genuine.'**
  String get autofillSaveHeaderUntrusted;

  /// No description provided for @autofillSaveHeaderPartlyTrusted.
  ///
  /// In en, this message translates to:
  /// **'This entry has not been saved. Kee Vault could not fully verify the app or website that asked to save it, so only the parts that could be verified have been linked to this entry. Only tap Save if you are sure it is genuine.'**
  String get autofillSaveHeaderPartlyTrusted;

  /// No description provided for @autofillSaveSameValueNotice.
  ///
  /// In en, this message translates to:
  /// **'Android reported the same value for the username and password. Check both before saving.'**
  String get autofillSaveSameValueNotice;

  /// No description provided for @autofillSaveEntryQuestion.
  ///
  /// In en, this message translates to:
  /// **'Do you want to save this new entry?'**
  String get autofillSaveEntryQuestion;

  /// No description provided for @offerToSave.
  ///
  /// In en, this message translates to:
  /// **'Offer to save passwords'**
  String get offerToSave;

  /// No description provided for @subscriptionExpired.
  ///
  /// In en, this message translates to:
  /// **'Subscription expired'**
  String get subscriptionExpired;

  /// No description provided for @subscriptionExpiredDetails.
  ///
  /// In en, this message translates to:
  /// **'Your subscription or trial period has ended. Provide up to date payment details and re-enable your subscription on the Kee Vault Account Management web site.'**
  String get subscriptionExpiredDetails;

  /// No description provided for @subscriptionExpiredIapDetails.
  ///
  /// In en, this message translates to:
  /// **'Your subscription or trial period has ended. Please restart your subscription to continue.'**
  String get subscriptionExpiredIapDetails;

  /// No description provided for @subscriptionExpiredNoAction.
  ///
  /// In en, this message translates to:
  /// **'Your subscription or trial period has ended. Please contact us to discuss options for renewal.'**
  String get subscriptionExpiredNoAction;

  /// No description provided for @restartSubscription.
  ///
  /// In en, this message translates to:
  /// **'Restart subscription'**
  String get restartSubscription;

  /// No description provided for @subscriptionExpiredTrialAvailable.
  ///
  /// In en, this message translates to:
  /// **'Welcome back to Kee Vault. You can enable a new 30 day free trial to see what has improved since you first created your Kee Vault account.'**
  String get subscriptionExpiredTrialAvailable;

  /// No description provided for @startFreeTrial.
  ///
  /// In en, this message translates to:
  /// **'Start free trial'**
  String get startFreeTrial;

  /// No description provided for @startNewTrialError.
  ///
  /// In en, this message translates to:
  /// **'Sorry, we weren\'t able to restart your trial now. Please try again later and ask for help on the community forum if the problem continues.'**
  String get startNewTrialError;

  /// No description provided for @startNewTrialSuccess.
  ///
  /// In en, this message translates to:
  /// **'All done!'**
  String get startNewTrialSuccess;

  /// No description provided for @privacySummaryExplainer.
  ///
  /// In en, this message translates to:
  /// **'We take pride in how we protect your privacy and security, particularly in comparison to other password management services, so we highlight the most important information right here.'**
  String get privacySummaryExplainer;

  /// No description provided for @registrationBlurb2.
  ///
  /// In en, this message translates to:
  /// **'Your email address is securely sent to a Kee Vault server (a computer on the internet) and immediately encrypted so that no-one can view it, even if the Kee Vault account database is illegally accessed. Our advanced personal data protection solution means that even when you next sign in to Kee Vault, your email address is not transmitted.'**
  String get registrationBlurb2;

  /// No description provided for @registrationBlurb3.
  ///
  /// In en, this message translates to:
  /// **'We will share your email address only with 3rd parties that are essential to the operation of the Kee Vault service. For example, for payment processing. We demand the highest level of security and privacy from these recipients of your personal data.'**
  String get registrationBlurb3;

  /// No description provided for @registrationBlurb4old.
  ///
  /// In en, this message translates to:
  /// **'The Kee Vault servers are connected to the internet so various internet infrastructure companies may be in a position to view your email address. As explained above, we will encrypt it during transfer and storage, and follow all other best practice to minimise this risk.'**
  String get registrationBlurb4old;

  /// No description provided for @registrationBlurb4.
  ///
  /// In en, this message translates to:
  /// **'Potentially personally identifiable information is only kept for as long as is needed for us to deliver the service to you and meet our legal obligations. For example, the server logs IP addresses as part of protecting your account from unauthorised access attempts.'**
  String get registrationBlurb4;

  /// No description provided for @registrationBlurb5.
  ///
  /// In en, this message translates to:
  /// **'To improve Kee Vault for you, we may record anonymous usage data across our apps, keevault.pm and our associated websites. This never includes personally identifiable information (or passwords!) and is never shared.'**
  String get registrationBlurb5;

  /// No description provided for @registrationBlurb7.
  ///
  /// In en, this message translates to:
  /// **'The security of your information depends upon the security of the devices that you use to access Kee Vault. This is no different to every other online or offline app but we want to re-iterate that point here: any software or service that claims to protect you from a security breach on a local device is misleading you - it is your responsibility to keep your local device secure.'**
  String get registrationBlurb7;

  /// No description provided for @registrationEmailUsage1.
  ///
  /// In en, this message translates to:
  /// **'We and/or our essential 3rd party partners will send you emails that relate to critical service or security issues as necessary. We\'ll send a handful of introductory emails with usage instructions and tips which are legitimately in your interest but you can unsubscribe any time from the emails themselves. Receiving marketing emails is optional. We recommend opting in to evaluate whether the frequency and content of emails is suitable for you because it\'s easy to unsubscribe at any time.'**
  String get registrationEmailUsage1;

  /// No description provided for @occasionalNotifications.
  ///
  /// In en, this message translates to:
  /// **'Please send me occasional emails including new feature announcements and tips/advice on how to stay secure and get the most out of your Kee Vault account.'**
  String get occasionalNotifications;

  /// No description provided for @registrationPrivacyOverview1.
  ///
  /// In en, this message translates to:
  /// **'The information above is intended as simple guide to what we think are the most critical privacy and security concerns relating to your use of the Kee Vault service but they are not a substitute for our full Terms of Service and Privacy Statement. Also note that your Subscription (payment) agreement may be with a 3rd party and they will show you those additional terms and conditions at the appropriate point of your subscription sign-up.'**
  String get registrationPrivacyOverview1;

  /// No description provided for @bannerMsg1TitleA.
  ///
  /// In en, this message translates to:
  /// **'Want to hear about new features?'**
  String get bannerMsg1TitleA;

  /// No description provided for @bannerMsg1TitleB.
  ///
  /// In en, this message translates to:
  /// **'Want to hear about new features and how to register for automatic backups and access from your other devices?'**
  String get bannerMsg1TitleB;

  /// No description provided for @prcRegistrationPrivacy1.
  ///
  /// In en, this message translates to:
  /// **'The same privacy policy applies as when you started using the app. In brief, we\'ll protect (encrypt) your email address when we store it and will never share it or use it for anything you haven\'t agreed to. You can unsubscribe easily from each email we send to you.'**
  String get prcRegistrationPrivacy1;

  /// No description provided for @prcRegistrationPrivacy2.
  ///
  /// In en, this message translates to:
  /// **'You can review the full policy here:'**
  String get prcRegistrationPrivacy2;

  /// No description provided for @prcRegistrationSignUpButton.
  ///
  /// In en, this message translates to:
  /// **'Sign up to receive emails'**
  String get prcRegistrationSignUpButton;

  /// No description provided for @bannerReminderDelayRemindMe.
  ///
  /// In en, this message translates to:
  /// **'Remind me...'**
  String get bannerReminderDelayRemindMe;

  /// No description provided for @bannerReminderDelay3days.
  ///
  /// In en, this message translates to:
  /// **'in 3 days'**
  String get bannerReminderDelay3days;

  /// No description provided for @bannerReminderDelay3weeks.
  ///
  /// In en, this message translates to:
  /// **'in 3 weeks'**
  String get bannerReminderDelay3weeks;

  /// No description provided for @bannerReminderDelay3months.
  ///
  /// In en, this message translates to:
  /// **'in 3 months'**
  String get bannerReminderDelay3months;

  /// No description provided for @bannerReminderDelayNever.
  ///
  /// In en, this message translates to:
  /// **'never'**
  String get bannerReminderDelayNever;

  /// No description provided for @privacyStatement.
  ///
  /// In en, this message translates to:
  /// **'Privacy Statement'**
  String get privacyStatement;

  /// No description provided for @alertYesPlease.
  ///
  /// In en, this message translates to:
  /// **'Yes please'**
  String get alertYesPlease;

  /// No description provided for @prcRegistrationError.
  ///
  /// In en, this message translates to:
  /// **'Sorry, we weren\'t able to register your email address now. Please check that you have a good network connection and try again or ask for help on the community forum if the problem continues.'**
  String get prcRegistrationError;

  /// No description provided for @prcRegistrationSuccess.
  ///
  /// In en, this message translates to:
  /// **'Success! Please check your emails soon to confirm that you want to receive updates from us.'**
  String get prcRegistrationSuccess;

  /// No description provided for @makeMoreChangesOrSave1.
  ///
  /// In en, this message translates to:
  /// **'Entry updated. Don\'t forget to Save your Vault when you have finished creating and changing entries.'**
  String get makeMoreChangesOrSave1;

  /// No description provided for @makeMoreChangesOrSave2.
  ///
  /// In en, this message translates to:
  /// **'You don\'t need to save after every change you make but make sure you save before closing the app or locking your Vault.'**
  String get makeMoreChangesOrSave2;

  /// No description provided for @makeMoreChangesOrSave3.
  ///
  /// In en, this message translates to:
  /// **'Beware that some devices will randomly delete unsaved data if you switch to using a different app for a little while.'**
  String get makeMoreChangesOrSave3;

  /// No description provided for @bannerMsgSaving1.
  ///
  /// In en, this message translates to:
  /// **'Your Vault is being saved when this lock icon is flashing at the bottom of the screen.'**
  String get bannerMsgSaving1;

  /// No description provided for @bannerMsgSaving2.
  ///
  /// In en, this message translates to:
  /// **'Our high security protection is applied to your Vault every time you save it. This can take a little bit of time, and a slow internet connection can make it take longer too.'**
  String get bannerMsgSaving2;

  /// No description provided for @bannerMsgAutofillDisabled.
  ///
  /// In en, this message translates to:
  /// **'For easier sign-in to your apps and websites, you need to change your device\'s Autofill provider to Kee Vault.'**
  String get bannerMsgAutofillDisabled;

  /// No description provided for @everyoneElseCanUseForFree.
  ///
  /// In en, this message translates to:
  /// **'Everyone else is welcome to use the app for free without an account.'**
  String get everyoneElseCanUseForFree;

  /// No description provided for @existingUsersSignInBelow.
  ///
  /// In en, this message translates to:
  /// **'If you already have a Kee Vault account on the https://keevault.pm \"Web App\" you can sign-in below.'**
  String get existingUsersSignInBelow;

  /// No description provided for @welcomeToKeeVault.
  ///
  /// In en, this message translates to:
  /// **'Welcome to Kee Vault'**
  String get welcomeToKeeVault;

  /// No description provided for @vaultTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Your Kee Vault is too large to save and sync to other devices. Delete some large file attachments, empty the bin, etc. and then try again.'**
  String get vaultTooLarge;

  /// No description provided for @forgotPasswordOrCheckAccount.
  ///
  /// In en, this message translates to:
  /// **'Forgot your password or unsure if you have a Kee Vault account?'**
  String get forgotPasswordOrCheckAccount;

  /// No description provided for @resetPasswordInstructions.
  ///
  /// In en, this message translates to:
  /// **'If you have forgotten your password, you can reset your account to a new, empty Vault. We will email a link to the address of your account to confirm that it is you.'**
  String get resetPasswordInstructions;

  /// No description provided for @startAccountReset.
  ///
  /// In en, this message translates to:
  /// **'Start account reset'**
  String get startAccountReset;

  /// No description provided for @prcSignupOrAccountStatusCheck.
  ///
  /// In en, this message translates to:
  /// **'You can click the button below to agree to receive occasional marketing emails from us and allow us to check the status of any Kee Vault account associated with {email}'**
  String prcSignupOrAccountStatusCheck(Object email);

  /// No description provided for @agreeAndCheckAccountStatus.
  ///
  /// In en, this message translates to:
  /// **'Agree and check account status'**
  String get agreeAndCheckAccountStatus;

  /// No description provided for @bigTechAntiCompetitionStatement.
  ///
  /// In en, this message translates to:
  /// **'The \"Big Tech\" companies prohibit us from directly linking to the account registration page on our website.'**
  String get bigTechAntiCompetitionStatement;

  /// No description provided for @changePassword.
  ///
  /// In en, this message translates to:
  /// **'Change Password'**
  String get changePassword;

  /// No description provided for @changePasswordDetail.
  ///
  /// In en, this message translates to:
  /// **'Change the password you use to sign in to Kee Vault'**
  String get changePasswordDetail;

  /// No description provided for @enterOldPassword.
  ///
  /// In en, this message translates to:
  /// **'First, enter your current password.'**
  String get enterOldPassword;

  /// No description provided for @currentPassword.
  ///
  /// In en, this message translates to:
  /// **'Current Password'**
  String get currentPassword;

  /// No description provided for @currentPasswordNotCorrect.
  ///
  /// In en, this message translates to:
  /// **'Current password is not correct'**
  String get currentPasswordNotCorrect;

  /// No description provided for @passwordChanged.
  ///
  /// In en, this message translates to:
  /// **'Password changed. Use it when you next unlock Kee Vault.'**
  String get passwordChanged;

  /// No description provided for @viewDocumentation.
  ///
  /// In en, this message translates to:
  /// **'View documentation'**
  String get viewDocumentation;

  /// No description provided for @biometricsMaybeExpired.
  ///
  /// In en, this message translates to:
  /// **'Please enter your password'**
  String get biometricsMaybeExpired;

  /// No description provided for @biometricsErrorExplanation.
  ///
  /// In en, this message translates to:
  /// **'Your biometrics/{PINname} access needs refreshing so please enter your Kee Vault password above. This is usually because it has been quite a while since you last entered your full password. You can adjust this amount of time in the Settings once you\'re signed in but to help protect you against data loss, you can\'t avoid entering your password forever.'**
  String biometricsErrorExplanation(Object PINname);

  /// No description provided for @createNewPasswordApplyExplanation.
  ///
  /// In en, this message translates to:
  /// **'Replace your old password with the new secure one shown above.'**
  String get createNewPasswordApplyExplanation;

  /// No description provided for @createNewPasswordCopyExplanation.
  ///
  /// In en, this message translates to:
  /// **'Copy the new secure password shown above to your device\'s copy/paste clipboard.'**
  String get createNewPasswordCopyExplanation;

  /// No description provided for @createNewPasswordConfigurationExplanation.
  ///
  /// In en, this message translates to:
  /// **'Create a different password by choosing a preset and/or adjusting the settings below.'**
  String get createNewPasswordConfigurationExplanation;

  /// No description provided for @passwordStrength.
  ///
  /// In en, this message translates to:
  /// **'Password strength'**
  String get passwordStrength;

  /// No description provided for @urlOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Your device stopped us opening that resource'**
  String get urlOpenFailed;

  /// No description provided for @subscriptionAssociatingDescription.
  ///
  /// In en, this message translates to:
  /// **'Nearly there. Your subscription is being processed and we are setting up your account. This usually takes a few seconds but can take longer at busy times. We\'ll keep trying for a minute so don\'t close the app or lock your phone before then.'**
  String get subscriptionAssociatingDescription;

  /// No description provided for @emailVerification.
  ///
  /// In en, this message translates to:
  /// **'Email verification'**
  String get emailVerification;

  /// No description provided for @verificationRequest.
  ///
  /// In en, this message translates to:
  /// **'Please verify your email address. When you registered we sent you a verification link to {email}. Please now follow the instructions in that email. If you can\'t find it, you can request that we send a new one.'**
  String verificationRequest(Object email);

  /// No description provided for @resendVerification.
  ///
  /// In en, this message translates to:
  /// **'Resend the verification link'**
  String get resendVerification;

  /// No description provided for @signInAgainWhenVerified.
  ///
  /// In en, this message translates to:
  /// **'When your email address is successfully verified you can click the button below to continue your sign-in.'**
  String get signInAgainWhenVerified;

  /// No description provided for @expiredWhileSignedIn.
  ///
  /// In en, this message translates to:
  /// **'Your subscription has just expired. Please click \"Sign out\" from the main menu below, then sign-in and follow the instructions. Your data is still available at the moment so don\'t panic.'**
  String get expiredWhileSignedIn;

  /// No description provided for @openInBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open in browser'**
  String get openInBrowser;

  /// No description provided for @continueSigningIn.
  ///
  /// In en, this message translates to:
  /// **'Continue signing in'**
  String get continueSigningIn;

  /// No description provided for @noLongerHaveAccessToUnverifiedEmail.
  ///
  /// In en, this message translates to:
  /// **'No longer have access to your email address?'**
  String get noLongerHaveAccessToUnverifiedEmail;

  /// No description provided for @changeEmail.
  ///
  /// In en, this message translates to:
  /// **'Change email address'**
  String get changeEmail;

  /// No description provided for @changeEmailInfo1.
  ///
  /// In en, this message translates to:
  /// **'Your email address has a crucial role in the advanced security protections Kee Vault offers. Changing it securely is a far more complex task than for most of the places you might wish to change it. We are happy to finally offer this feature to you but please read the information carefully and don\'t proceed when you are in a rush.'**
  String get changeEmailInfo1;

  /// No description provided for @changeEmailInfo2.
  ///
  /// In en, this message translates to:
  /// **'Your new email address will:'**
  String get changeEmailInfo2;

  /// No description provided for @changeEmailInfo2a.
  ///
  /// In en, this message translates to:
  /// **'become your new sign-in ID'**
  String get changeEmailInfo2a;

  /// No description provided for @changeEmailInfo2b.
  ///
  /// In en, this message translates to:
  /// **'need to be verified to confirm it belongs to you'**
  String get changeEmailInfo2b;

  /// No description provided for @changeEmailInfo3.
  ///
  /// In en, this message translates to:
  /// **'We recommend that you:'**
  String get changeEmailInfo3;

  /// No description provided for @changeEmailInfo3a.
  ///
  /// In en, this message translates to:
  /// **'1) Click the Cancel button below, sign in to Kee Vault again, Export your Vault to a KDBX file and store it somewhere safe as a backup.'**
  String get changeEmailInfo3a;

  /// No description provided for @changeEmailInfo3b.
  ///
  /// In en, this message translates to:
  /// **'2) Double check you enter the correct email address - you will need to type it exactly to sign in to your account in a moment.'**
  String get changeEmailInfo3b;

  /// No description provided for @changeEmailInfo3c.
  ///
  /// In en, this message translates to:
  /// **'3) Copy/paste what you have entered in the email address box and store somewhere like a note on your phone.'**
  String get changeEmailInfo3c;

  /// No description provided for @changeEmailInfo4.
  ///
  /// In en, this message translates to:
  /// **'If you make a mistake, you should be able to regain access to your Vault but in some cases you may need to create a new Kee Vault subscription and import from your previously exported KDBX file - this can result in additional hassle and costs since your old subscription would not be refundable.'**
  String get changeEmailInfo4;

  /// No description provided for @changeEmailInfo5.
  ///
  /// In en, this message translates to:
  /// **'Your password will remain the same throughout the process. If you want to change that too, we first recommend signing in on multiple devices using your new email address and waiting at least an hour.'**
  String get changeEmailInfo5;

  /// No description provided for @changeEmailConfirmCheckbox.
  ///
  /// In en, this message translates to:
  /// **'I have read the above warnings, mitigated the risks and wish to continue'**
  String get changeEmailConfirmCheckbox;

  /// No description provided for @currentEmailAddress.
  ///
  /// In en, this message translates to:
  /// **'Current email address'**
  String get currentEmailAddress;

  /// No description provided for @newEmailAddress.
  ///
  /// In en, this message translates to:
  /// **'New email address'**
  String get newEmailAddress;

  /// No description provided for @emailChanged.
  ///
  /// In en, this message translates to:
  /// **'Email address changed'**
  String get emailChanged;

  /// No description provided for @changePasswordWarning.
  ///
  /// In en, this message translates to:
  /// **'You may lose data if you are signed in on any other devices now. Please cancel (press back) and then sign out of all other devices, including the Kee Vault 1 web app. Then wait a minute and start this process again.'**
  String get changePasswordWarning;

  /// No description provided for @autofillFillInto.
  ///
  /// In en, this message translates to:
  /// **'Filling into'**
  String get autofillFillInto;

  /// No description provided for @autofillUnknownTarget.
  ///
  /// In en, this message translates to:
  /// **'Unknown app or website'**
  String get autofillUnknownTarget;

  /// No description provided for @autofillChipVerified.
  ///
  /// In en, this message translates to:
  /// **'Verified'**
  String get autofillChipVerified;

  /// No description provided for @autofillChipVerifiedAppHint.
  ///
  /// In en, this message translates to:
  /// **'Android told us directly which app is asking for your details, so this can\'t be faked by what the app displays on screen.'**
  String get autofillChipVerifiedAppHint;

  /// No description provided for @autofillChipVerifiedSiteHint.
  ///
  /// In en, this message translates to:
  /// **'Android or a browser we recognise has confirmed that this website address is genuine, so it can\'t be faked by what the page displays.'**
  String get autofillChipVerifiedSiteHint;

  /// No description provided for @autofillChipNotVerified.
  ///
  /// In en, this message translates to:
  /// **'Not verified'**
  String get autofillChipNotVerified;

  /// No description provided for @autofillChipNotAppsSite.
  ///
  /// In en, this message translates to:
  /// **'Not the app\'s site'**
  String get autofillChipNotAppsSite;

  /// No description provided for @autofillChipUnrecognisedBrowser.
  ///
  /// In en, this message translates to:
  /// **'Unrecognised browser'**
  String get autofillChipUnrecognisedBrowser;

  /// No description provided for @autofillInApp.
  ///
  /// In en, this message translates to:
  /// **'in {appId}'**
  String autofillInApp(Object appId);

  /// No description provided for @autofillListedFirstHint.
  ///
  /// In en, this message translates to:
  /// **'Matches are listed first. Tap any entry to fill it.'**
  String get autofillListedFirstHint;

  /// No description provided for @autofillDialogHeader.
  ///
  /// In en, this message translates to:
  /// **'Tap below to sign in using Kee Vault'**
  String get autofillDialogHeader;

  /// No description provided for @autofillWillLinkSite.
  ///
  /// In en, this message translates to:
  /// **'We\'ll link your choice to this site for next time.'**
  String get autofillWillLinkSite;

  /// No description provided for @autofillWillLinkApp.
  ///
  /// In en, this message translates to:
  /// **'We\'ll link your choice to this app for next time.'**
  String get autofillWillLinkApp;

  /// No description provided for @autofillWillLinkAppAndSite.
  ///
  /// In en, this message translates to:
  /// **'We\'ll link your choice to this app and site for next time.'**
  String get autofillWillLinkAppAndSite;

  /// No description provided for @autofillReplyRefused.
  ///
  /// In en, this message translates to:
  /// **'Nothing was filled because the app or website changed while you were choosing. Go back and try again.'**
  String get autofillReplyRefused;

  /// No description provided for @autofillWontLink.
  ///
  /// In en, this message translates to:
  /// **'We won\'t link your choice to this target because we can\'t verify it.'**
  String get autofillWontLink;

  /// No description provided for @autofillAlsoLinkDomain.
  ///
  /// In en, this message translates to:
  /// **'Also link {domain}'**
  String autofillAlsoLinkDomain(Object domain);

  /// No description provided for @autofillCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel AutoFill'**
  String get autofillCancel;

  /// No description provided for @autofillHelpTitle.
  ///
  /// In en, this message translates to:
  /// **'How to choose an entry'**
  String get autofillHelpTitle;

  /// No description provided for @autofillHelpMatching.
  ///
  /// In en, this message translates to:
  /// **'Tap anywhere on a matching entry to fill it.'**
  String get autofillHelpMatching;

  /// No description provided for @autofillHelpOther.
  ///
  /// In en, this message translates to:
  /// **'You can also pick an entry that doesn\'t match, but check carefully that it is the right one first.'**
  String get autofillHelpOther;

  /// No description provided for @autofillHelpTools.
  ///
  /// In en, this message translates to:
  /// **'Use the search, filter and sort options as usual to find the entry you need.'**
  String get autofillHelpTools;

  /// No description provided for @autofillHelpDismiss.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get autofillHelpDismiss;

  /// No description provided for @autofillMatchesHeader.
  ///
  /// In en, this message translates to:
  /// **'Matching entries for {target} ({count})'**
  String autofillMatchesHeader(Object target, Object count);

  /// No description provided for @autofillNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No entries are linked to {target} yet.'**
  String autofillNoMatches(Object target);

  /// No description provided for @autofillMatchesHiddenBySearch.
  ///
  /// In en, this message translates to:
  /// **'Your filter is hiding the entries that match this app or site.'**
  String get autofillMatchesHiddenBySearch;

  /// No description provided for @autofillOtherEntries.
  ///
  /// In en, this message translates to:
  /// **'Other entries'**
  String get autofillOtherEntries;

  /// No description provided for @autofillOtherEntriesLinkedHint.
  ///
  /// In en, this message translates to:
  /// **'Not linked to {target} yet.'**
  String autofillOtherEntriesLinkedHint(Object target);

  /// No description provided for @autofillOtherEntriesCautionHint.
  ///
  /// In en, this message translates to:
  /// **'Not linked to {target}. Check carefully before choosing one.'**
  String autofillOtherEntriesCautionHint(Object target);

  /// No description provided for @autofillBadgeAppAndSiteMatch.
  ///
  /// In en, this message translates to:
  /// **'App and site match'**
  String get autofillBadgeAppAndSiteMatch;

  /// No description provided for @autofillBadgeAppMatch.
  ///
  /// In en, this message translates to:
  /// **'App match'**
  String get autofillBadgeAppMatch;

  /// No description provided for @autofillBadgeExactMatch.
  ///
  /// In en, this message translates to:
  /// **'Exact match'**
  String get autofillBadgeExactMatch;

  /// No description provided for @autofillBadgeDomainMatch.
  ///
  /// In en, this message translates to:
  /// **'Domain match'**
  String get autofillBadgeDomainMatch;

  /// No description provided for @autofillBadgeUnverified.
  ///
  /// In en, this message translates to:
  /// **'Unverified'**
  String get autofillBadgeUnverified;

  /// No description provided for @autofillBadgeTooltipAppAndSite.
  ///
  /// In en, this message translates to:
  /// **'Linked to {appId} and saved for {host}'**
  String autofillBadgeTooltipAppAndSite(Object appId, Object host);

  /// No description provided for @autofillBadgeTooltipApp.
  ///
  /// In en, this message translates to:
  /// **'Linked to {appId}'**
  String autofillBadgeTooltipApp(Object appId);

  /// No description provided for @autofillBadgeTooltipAlsoSavedForUnowned.
  ///
  /// In en, this message translates to:
  /// **'Also saved for {host}, which this app doesn\'t own.'**
  String autofillBadgeTooltipAlsoSavedForUnowned(Object host);

  /// No description provided for @autofillBadgeTooltipExact.
  ///
  /// In en, this message translates to:
  /// **'Saved for {host}'**
  String autofillBadgeTooltipExact(Object host);

  /// No description provided for @autofillBadgeTooltipDomain.
  ///
  /// In en, this message translates to:
  /// **'Saved for {host}, a different address on the same domain'**
  String autofillBadgeTooltipDomain(Object host);

  /// No description provided for @autofillBadgeTooltipUnverifiedSite.
  ///
  /// In en, this message translates to:
  /// **'Saved for {host}, but we couldn\'t verify the app asking for it'**
  String autofillBadgeTooltipUnverifiedSite(Object host);

  /// No description provided for @autofillBadgeTooltipUnverifiedApp.
  ///
  /// In en, this message translates to:
  /// **'Linked to {appId}, but we couldn\'t reliably identify this app'**
  String autofillBadgeTooltipUnverifiedApp(Object appId);

  /// No description provided for @autofillWarningDomainNotOwnedByApp.
  ///
  /// In en, this message translates to:
  /// **'This app is showing a page from {domain}, which Android could not confirm it owns. That\'s normal for apps that use a separate sign-in service, but it is also how a fake app would look. Entries linked to this app are marked as matches. Entries linked only to {domain} are marked Unverified.'**
  String autofillWarningDomainNotOwnedByApp(Object domain);

  /// No description provided for @autofillWarningUnrecognisedBrowser.
  ///
  /// In en, this message translates to:
  /// **'This browser isn\'t one we recognise, so we can\'t confirm the page really is {domain}. Check the app before filling.'**
  String autofillWarningUnrecognisedBrowser(Object domain);

  /// No description provided for @autofillWarningAppIdFromTitle.
  ///
  /// In en, this message translates to:
  /// **'Android didn\'t tell us which app this is. The ID shown is a best guess from the window title, which the app controls. Check the app is genuine before filling.'**
  String get autofillWarningAppIdFromTitle;

  /// No description provided for @autofillWarningWebContentNotVerifiable.
  ///
  /// In en, this message translates to:
  /// **'This app shows web content that this version of Android cannot verify. Only entries linked to the app are shown as matches.'**
  String get autofillWarningWebContentNotVerifiable;

  /// No description provided for @autofillWarningNoIdentity.
  ///
  /// In en, this message translates to:
  /// **'Android did not tell us which app or website is asking.'**
  String get autofillWarningNoIdentity;

  /// No description provided for @autofillConfirmUnverifiedTitle.
  ///
  /// In en, this message translates to:
  /// **'Fill into an unidentified target?'**
  String get autofillConfirmUnverifiedTitle;

  /// No description provided for @autofillConfirmUnverifiedBody.
  ///
  /// In en, this message translates to:
  /// **'We can\'t tell which app or website will receive your details. Only continue if you are sure you want to share this entry with whatever is asking for it.'**
  String get autofillConfirmUnverifiedBody;

  /// No description provided for @autofillChipReportedByApp.
  ///
  /// In en, this message translates to:
  /// **'Reported by app'**
  String get autofillChipReportedByApp;

  /// No description provided for @autofillChipReportedByAppHint.
  ///
  /// In en, this message translates to:
  /// **'Android didn\'t tell us which app this is, so this is the ID the app reported about itself. Any app can report any ID.'**
  String get autofillChipReportedByAppHint;

  /// No description provided for @autofillChipBestGuess.
  ///
  /// In en, this message translates to:
  /// **'Best guess'**
  String get autofillChipBestGuess;

  /// No description provided for @autofillChipBestGuessHint.
  ///
  /// In en, this message translates to:
  /// **'Android didn\'t tell us which app this is, so this ID is a best guess from the window title, which the app controls.'**
  String get autofillChipBestGuessHint;

  /// No description provided for @autofillChipLinkSettingOnly.
  ///
  /// In en, this message translates to:
  /// **'Link setting only'**
  String get autofillChipLinkSettingOnly;

  /// No description provided for @autofillChipLinkSettingOnlyHint.
  ///
  /// In en, this message translates to:
  /// **'You let this app open links for this website, but Android hasn\'t confirmed that the app owns it.'**
  String get autofillChipLinkSettingOnlyHint;

  /// No description provided for @autofillChipCantCheck.
  ///
  /// In en, this message translates to:
  /// **'Can\'t check'**
  String get autofillChipCantCheck;

  /// No description provided for @autofillChipWontBeFilled.
  ///
  /// In en, this message translates to:
  /// **'Won\'t be filled'**
  String get autofillChipWontBeFilled;

  /// No description provided for @autofillClaimsToBeApp.
  ///
  /// In en, this message translates to:
  /// **'in an app that says it is {appId}'**
  String autofillClaimsToBeApp(Object appId);

  /// No description provided for @autofillAlsoOnPage.
  ///
  /// In en, this message translates to:
  /// **'On a page that also shows {domains} (these won\'t be filled)'**
  String autofillAlsoOnPage(Object domains);

  /// No description provided for @autofillAlsoOnPageMore.
  ///
  /// In en, this message translates to:
  /// **'On a page that also shows {domains} and {count} more (these won\'t be filled)'**
  String autofillAlsoOnPageMore(Object domains, Object count);

  /// No description provided for @autofillWebContentFrom.
  ///
  /// In en, this message translates to:
  /// **'Web content from {domains}'**
  String autofillWebContentFrom(Object domains);

  /// No description provided for @autofillWebContentUnidentified.
  ///
  /// In en, this message translates to:
  /// **'Web content from an unidentified website'**
  String get autofillWebContentUnidentified;

  /// No description provided for @autofillEmbeddedSiteHint.
  ///
  /// In en, this message translates to:
  /// **'Your details will go to {focused}, not {other}. Entries saved only for {other} aren\'t matched.'**
  String autofillEmbeddedSiteHint(Object focused, Object other);

  /// No description provided for @autofillWarningAppIdSelfReported.
  ///
  /// In en, this message translates to:
  /// **'This app reported its own ID ({appId}) because Android didn\'t supply one. A fake app could report any ID, so check it is genuine before filling.'**
  String autofillWarningAppIdSelfReported(Object appId);

  /// No description provided for @autofillWarningDomainUserSelectedOnly.
  ///
  /// In en, this message translates to:
  /// **'You allowed this app to open {domain} links, but Android hasn\'t confirmed the app owns {domain}. Any app can ask you to change that setting, so it isn\'t proof the page is genuine.'**
  String autofillWarningDomainUserSelectedOnly(Object domain);

  /// No description provided for @autofillWarningDomainUncheckable.
  ///
  /// In en, this message translates to:
  /// **'Android didn\'t tell us which app is showing {domain}, so we can\'t confirm the page is genuine.'**
  String autofillWarningDomainUncheckable(Object domain);

  /// No description provided for @autofillWarningFocusedDomainUnknownApp.
  ///
  /// In en, this message translates to:
  /// **'This app also shows web content. Only the app\'s own fields will be filled, not the web pages.'**
  String get autofillWarningFocusedDomainUnknownApp;

  /// No description provided for @autofillWarningFocusedDomainUnknown.
  ///
  /// In en, this message translates to:
  /// **'We can\'t tell which website you are filling in, so fields on these web pages won\'t be filled.'**
  String get autofillWarningFocusedDomainUnknown;

  /// No description provided for @autofillWarningWebContentNotVerifiableBrowser.
  ///
  /// In en, this message translates to:
  /// **'This version of Android can\'t tell us which website this browser is showing, so no entries are shown as matches. Check the address bar before filling.'**
  String get autofillWarningWebContentNotVerifiableBrowser;

  /// No description provided for @autofillSaveWarningDomainNotOwnedByApp.
  ///
  /// In en, this message translates to:
  /// **'This app is showing a page from {domain}, which Android could not confirm it owns. That\'s normal for apps that use a separate sign-in service, but it is also how a fake app would look. The new entry will be linked to this app but not to {domain}.'**
  String autofillSaveWarningDomainNotOwnedByApp(Object domain);

  /// No description provided for @autofillSaveWarningUnrecognisedBrowser.
  ///
  /// In en, this message translates to:
  /// **'This browser isn\'t one we recognise, so we can\'t confirm the page really is {domain}. The new entry won\'t be linked to {domain}.'**
  String autofillSaveWarningUnrecognisedBrowser(Object domain);

  /// No description provided for @autofillSaveWarningDomainUserSelectedOnly.
  ///
  /// In en, this message translates to:
  /// **'You allowed this app to open {domain} links, but Android hasn\'t confirmed the app owns {domain}. Any app can ask you to change that setting, so the new entry won\'t be linked to {domain}.'**
  String autofillSaveWarningDomainUserSelectedOnly(Object domain);

  /// No description provided for @autofillSaveWarningDomainUncheckable.
  ///
  /// In en, this message translates to:
  /// **'Android didn\'t tell us which app is showing {domain}, so we can\'t confirm the page is genuine. The new entry won\'t be linked to {domain}.'**
  String autofillSaveWarningDomainUncheckable(Object domain);

  /// No description provided for @autofillSaveWarningAppIdSelfReported.
  ///
  /// In en, this message translates to:
  /// **'This app reported its own ID ({appId}) because Android didn\'t supply one. A fake app could report any ID, so the new entry won\'t be linked to it.'**
  String autofillSaveWarningAppIdSelfReported(Object appId);

  /// No description provided for @autofillSaveWarningAppIdFromTitle.
  ///
  /// In en, this message translates to:
  /// **'Android didn\'t tell us which app this is. We could only guess from the window title, which the app controls, so the new entry won\'t be linked to any app.'**
  String get autofillSaveWarningAppIdFromTitle;

  /// No description provided for @autofillSaveWarningWebContentNotVerifiable.
  ///
  /// In en, this message translates to:
  /// **'This app shows web content that this version of Android cannot verify, so the new entry won\'t be linked to any website.'**
  String get autofillSaveWarningWebContentNotVerifiable;

  /// No description provided for @autofillSaveWarningWebContentNotVerifiableBrowser.
  ///
  /// In en, this message translates to:
  /// **'This version of Android can\'t tell us which website this browser is showing, so the new entry won\'t be linked to any website.'**
  String get autofillSaveWarningWebContentNotVerifiableBrowser;

  /// No description provided for @autofillSaveWarningFocusedDomainUnknownApp.
  ///
  /// In en, this message translates to:
  /// **'This app also shows web content. The new entry will be linked to the app only, not to any of the websites.'**
  String get autofillSaveWarningFocusedDomainUnknownApp;

  /// No description provided for @autofillSaveWarningFocusedDomainUnknown.
  ///
  /// In en, this message translates to:
  /// **'We can\'t tell which website these details were entered on, so the new entry won\'t be linked to any website.'**
  String get autofillSaveWarningFocusedDomainUnknown;

  /// No description provided for @autofillSaveWarningNoIdentity.
  ///
  /// In en, this message translates to:
  /// **'Android did not tell us which app or website is asking to save these details, so the new entry won\'t be linked to either.'**
  String get autofillSaveWarningNoIdentity;

  /// No description provided for @autofillConfirmUnverifiedTargetTitle.
  ///
  /// In en, this message translates to:
  /// **'Fill into an unverified app or website?'**
  String get autofillConfirmUnverifiedTargetTitle;

  /// No description provided for @autofillConfirmUnverifiedTargetBody.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t verify that {target} is genuine. Only continue if you are sure you want to share this entry with it.'**
  String autofillConfirmUnverifiedTargetBody(Object target);

  /// No description provided for @autofillConfirmUnverifiedSiteMatchBody.
  ///
  /// In en, this message translates to:
  /// **'This entry is saved for {host}, but Android couldn\'t confirm that {appId} owns that website. A fake app could show a copy of the site to collect your details. Only continue if you trust this app.'**
  String autofillConfirmUnverifiedSiteMatchBody(Object host, Object appId);

  /// No description provided for @autofillBadgeTooltipUnverifiedSiteUserSelected.
  ///
  /// In en, this message translates to:
  /// **'Saved for {host}. You let this app open {host} links, but Android hasn\'t confirmed it owns that site.'**
  String autofillBadgeTooltipUnverifiedSiteUserSelected(Object host);

  /// No description provided for @autofillBadgeTooltipSelfReportedApp.
  ///
  /// In en, this message translates to:
  /// **'Linked to {appId}, but that ID was reported by the app itself so it could be fake'**
  String autofillBadgeTooltipSelfReportedApp(Object appId);

  /// No description provided for @downloadStarted.
  ///
  /// In en, this message translates to:
  /// **'Download started'**
  String get downloadStarted;

  /// No description provided for @openWithDefaultApp.
  ///
  /// In en, this message translates to:
  /// **'Open with default app'**
  String get openWithDefaultApp;

  /// No description provided for @openWithDefaultAppError.
  ///
  /// In en, this message translates to:
  /// **'Sorry, we could not find an app to open this file with. Use Export to save it instead.'**
  String get openWithDefaultAppError;

  /// No description provided for @otpPasteExplainer.
  ///
  /// In en, this message translates to:
  /// **'Paste the secret key (base32 text) or the full otpauth:// link that the website shows. If you only have a QR code, import it from an image file such as a screenshot.'**
  String get otpPasteExplainer;

  /// No description provided for @otpImportQrFromImage.
  ///
  /// In en, this message translates to:
  /// **'Import QR code from image...'**
  String get otpImportQrFromImage;

  /// No description provided for @otpPasteQrFromClipboard.
  ///
  /// In en, this message translates to:
  /// **'Paste QR code image'**
  String get otpPasteQrFromClipboard;

  /// No description provided for @otpQrImageNotFound.
  ///
  /// In en, this message translates to:
  /// **'We could not find a QR code in that image. Try a clearer or larger image that contains only the QR code.'**
  String get otpQrImageNotFound;

  /// No description provided for @localOnlyAgree3Desktop.
  ///
  /// In en, this message translates to:
  /// **'. We\'ll remember this until you uninstall the app or delete its data folder. You MUST avoid deleting that data or you will also delete the passwords, usernames and other data you store in the app!'**
  String get localOnlyAgree3Desktop;

  /// No description provided for @localOnlyAgree3Web.
  ///
  /// In en, this message translates to:
  /// **'. We\'ll remember this until you clear the data that this website has stored in your browser. Your browser may also delete it on its own, for example in a private window or after a long time without a visit. You MUST avoid clearing site data or you will also delete the passwords, usernames and other data you store in the app!'**
  String get localOnlyAgree3Web;

  /// No description provided for @localOnlyIntroDesktop.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault supports one free user on your computer. The passwords you store into your Vault will be held securely on only this computer so you should ensure that you do not delete the app\'s data and that you take regular backups.'**
  String get localOnlyIntroDesktop;

  /// No description provided for @localOnlyIntroWeb.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault supports one free user in this browser. The passwords you store into your Vault will be held securely in only this browser, so you should ensure that you do not clear this website\'s data and that you take regular backups by exporting your Vault.'**
  String get localOnlyIntroWeb;

  /// No description provided for @needsInternetConnection.
  ///
  /// In en, this message translates to:
  /// **'This needs an internet connection. Please check your connection and try again.'**
  String get needsInternetConnection;

  /// No description provided for @accountManagementNotAvailableOnDev.
  ///
  /// In en, this message translates to:
  /// **'Not available on dev'**
  String get accountManagementNotAvailableOnDev;

  /// No description provided for @accountManagementPopupBlocked.
  ///
  /// In en, this message translates to:
  /// **'Your browser blocked the new tab. Please allow pop-ups for this site and try again.'**
  String get accountManagementPopupBlocked;

  /// No description provided for @vaultLockedUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unlock your vault to use this.'**
  String get vaultLockedUnavailable;

  /// No description provided for @accountManagementFailed.
  ///
  /// In en, this message translates to:
  /// **'Sorry, we could not open the account management site. Please try again in a moment, or sign out and in again if the problem continues.'**
  String get accountManagementFailed;

  /// No description provided for @refreshSubscriptionStatus.
  ///
  /// In en, this message translates to:
  /// **'Refresh subscription status'**
  String get refreshSubscriptionStatus;

  /// No description provided for @addPaymentDetails.
  ///
  /// In en, this message translates to:
  /// **'Add payment details'**
  String get addPaymentDetails;

  /// No description provided for @reactivateSubscription.
  ///
  /// In en, this message translates to:
  /// **'Reactivate subscription'**
  String get reactivateSubscription;

  /// No description provided for @trialRegistrationPricing.
  ///
  /// In en, this message translates to:
  /// **'The Kee Vault service does cost us money to run so after a free trial we request a small yearly contribution. You can add your payment details at any time during the trial.'**
  String get trialRegistrationPricing;

  /// No description provided for @trialRegistrationWelcome.
  ///
  /// In en, this message translates to:
  /// **'Welcome! Your free trial currently ends on {date}. Add your payment details any time before then to keep using Kee Vault.'**
  String trialRegistrationWelcome(Object date);

  /// No description provided for @subscriptionStatusRefreshed.
  ///
  /// In en, this message translates to:
  /// **'Subscription status updated'**
  String get subscriptionStatusRefreshed;

  /// No description provided for @autoLockSettingsGroup.
  ///
  /// In en, this message translates to:
  /// **'Auto-lock'**
  String get autoLockSettingsGroup;

  /// No description provided for @autoLockIdle.
  ///
  /// In en, this message translates to:
  /// **'Lock after being idle for'**
  String get autoLockIdle;

  /// No description provided for @autoLockNever.
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get autoLockNever;

  /// No description provided for @autoLockMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes, plural, =1{1 minute} other{{minutes} minutes}}'**
  String autoLockMinutes(num minutes);

  /// No description provided for @autoLockHours.
  ///
  /// In en, this message translates to:
  /// **'{hours, plural, =1{1 hour} other{{hours} hours}}'**
  String autoLockHours(num hours);

  /// No description provided for @autoLockOnOsLock.
  ///
  /// In en, this message translates to:
  /// **'Lock when the computer is locked'**
  String get autoLockOnOsLock;

  /// No description provided for @autoLockOnHide.
  ///
  /// In en, this message translates to:
  /// **'Lock when the window or tab is hidden'**
  String get autoLockOnHide;

  /// No description provided for @clipboardSettingsGroup.
  ///
  /// In en, this message translates to:
  /// **'Clipboard'**
  String get clipboardSettingsGroup;

  /// No description provided for @clipboardClearAfter.
  ///
  /// In en, this message translates to:
  /// **'Clear copied passwords after'**
  String get clipboardClearAfter;

  /// No description provided for @clipboardClearDescription.
  ///
  /// In en, this message translates to:
  /// **'Copied passwords and codes are removed from the clipboard after this time, if they are still there when it ends.'**
  String get clipboardClearDescription;

  /// No description provided for @clipboardClearNever.
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get clipboardClearNever;

  /// No description provided for @clipboardClearSeconds.
  ///
  /// In en, this message translates to:
  /// **'{seconds, plural, =1{1 second} other{{seconds} seconds}}'**
  String clipboardClearSeconds(num seconds);

  /// No description provided for @clipboardClearMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes, plural, =1{1 minute} other{{minutes} minutes}}'**
  String clipboardClearMinutes(num minutes);

  /// No description provided for @autoLockSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault could not save your changes so it has not locked. Please save manually.'**
  String get autoLockSaveFailed;

  /// No description provided for @savedDuringLockLabel.
  ///
  /// In en, this message translates to:
  /// **'Saved during lock'**
  String get savedDuringLockLabel;

  /// No description provided for @importMayTakeAWhile.
  ///
  /// In en, this message translates to:
  /// **'Opening your file. This may take a while.'**
  String get importMayTakeAWhile;

  /// No description provided for @accResetForgotPassword.
  ///
  /// In en, this message translates to:
  /// **'Forgot password'**
  String get accResetForgotPassword;

  /// No description provided for @accResetOhNo.
  ///
  /// In en, this message translates to:
  /// **'Oh no!'**
  String get accResetOhNo;

  /// No description provided for @accResetDesc1.
  ///
  /// In en, this message translates to:
  /// **'Unlike most online services, Kee Vault never knows your master password and can never access anything within your Vault so a forgotten password means the data inside your Vault is gone forever.'**
  String get accResetDesc1;

  /// No description provided for @accResetDesc2.
  ///
  /// In en, this message translates to:
  /// **'There are no \"back doors\" we can open for you, no matter how much beer and cake you offer us!'**
  String get accResetDesc2;

  /// No description provided for @accResetDesc3.
  ///
  /// In en, this message translates to:
  /// **'Maybe sleep on it and see if you can remember it later. If that doesn\'t help you can reset your account to a new and empty vault to get started again.'**
  String get accResetDesc3;

  /// No description provided for @accResetDesc5.
  ///
  /// In en, this message translates to:
  /// **'To start the reset process, enter your email address below.'**
  String get accResetDesc5;

  /// No description provided for @accResetDesc6.
  ///
  /// In en, this message translates to:
  /// **'An email will be sent to the address entered above providing the owner of the email account with instructions for the next step in the reset process.'**
  String get accResetDesc6;

  /// No description provided for @accResetIUnderstand.
  ///
  /// In en, this message translates to:
  /// **'I understand that this operation will delete everything within my Kee Vault'**
  String get accResetIUnderstand;

  /// No description provided for @accResetSendEmail.
  ///
  /// In en, this message translates to:
  /// **'Send Reset email'**
  String get accResetSendEmail;

  /// No description provided for @accResetStarted.
  ///
  /// In en, this message translates to:
  /// **'Reset Started'**
  String get accResetStarted;

  /// No description provided for @accResetCheckEmails.
  ///
  /// In en, this message translates to:
  /// **'Please check your emails to continue.'**
  String get accResetCheckEmails;

  /// No description provided for @accResetVaultReset.
  ///
  /// In en, this message translates to:
  /// **'Vault Reset'**
  String get accResetVaultReset;

  /// No description provided for @accResetTimeLimit.
  ///
  /// In en, this message translates to:
  /// **'You have {minutes} minutes to complete this final step.'**
  String accResetTimeLimit(Object minutes);

  /// No description provided for @accResetChooseNewPassword.
  ///
  /// In en, this message translates to:
  /// **'Choose a new secure (but memorable!) password and enter it twice below.'**
  String get accResetChooseNewPassword;

  /// No description provided for @accResetIKnow.
  ///
  /// In en, this message translates to:
  /// **'I know that all passwords and information stored in my Kee Vault will be permanently deleted now.'**
  String get accResetIKnow;

  /// No description provided for @accResetResetMyVault.
  ///
  /// In en, this message translates to:
  /// **'Reset my Kee Vault'**
  String get accResetResetMyVault;

  /// No description provided for @accResetLinkExpired.
  ///
  /// In en, this message translates to:
  /// **'Link expired'**
  String get accResetLinkExpired;

  /// No description provided for @accResetLinkExpiredDetails.
  ///
  /// In en, this message translates to:
  /// **'Sorry, the reset link you followed has expired so you will need to start the reset process again. Next time please complete the process within one hour.'**
  String get accResetLinkExpiredDetails;

  /// No description provided for @accResetNeedsSubscription.
  ///
  /// In en, this message translates to:
  /// **'We have reset your account but your subscription needs to be re-enabled before your new Vault can be created. Sign in again to continue.'**
  String get accResetNeedsSubscription;

  /// No description provided for @accResetFinished.
  ///
  /// In en, this message translates to:
  /// **'Your account has been reset. Sign in with your new password to open your new, empty Vault.'**
  String get accResetFinished;

  /// No description provided for @accResetFailed.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong and your account has not been reset. Please try again in a moment, and check your emails for confirmation if applicable. If it keeps happening ask on the community forum: https://forum.kee.pm'**
  String get accResetFailed;

  /// No description provided for @startupLinkVerificationSuccess.
  ///
  /// In en, this message translates to:
  /// **'Thanks! Email verification was successful'**
  String get startupLinkVerificationSuccess;

  /// No description provided for @startupLinkVerificationFailure.
  ///
  /// In en, this message translates to:
  /// **'Email verification did not work. Please ensure the link you click on or copy/paste is not cut off and does not contain extra characters after the end.'**
  String get startupLinkVerificationFailure;

  /// No description provided for @startupLinkDemoUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The demo Vault is not available in this version yet.'**
  String get startupLinkDemoUnavailable;

  /// No description provided for @startupLinkPleaseSignIn.
  ///
  /// In en, this message translates to:
  /// **'Please sign in to continue.'**
  String get startupLinkPleaseSignIn;

  /// No description provided for @selectAnEntry.
  ///
  /// In en, this message translates to:
  /// **'Select an entry'**
  String get selectAnEntry;

  /// No description provided for @selectAnEntryHint.
  ///
  /// In en, this message translates to:
  /// **'Choose an entry from the list to view or edit it, or create a new one.'**
  String get selectAnEntryHint;

  /// No description provided for @copyUsername.
  ///
  /// In en, this message translates to:
  /// **'Copy username'**
  String get copyUsername;

  /// No description provided for @copyPassword.
  ///
  /// In en, this message translates to:
  /// **'Copy password'**
  String get copyPassword;

  /// No description provided for @copyUrl.
  ///
  /// In en, this message translates to:
  /// **'Copy URL'**
  String get copyUrl;

  /// No description provided for @copyTotp.
  ///
  /// In en, this message translates to:
  /// **'Copy one-time password'**
  String get copyTotp;

  /// No description provided for @editEntry.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get editEntry;

  /// No description provided for @entryCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get entryCopied;

  /// No description provided for @nothingToCopy.
  ///
  /// In en, this message translates to:
  /// **'There is nothing to copy'**
  String get nothingToCopy;

  /// No description provided for @confirmDeleteEntry.
  ///
  /// In en, this message translates to:
  /// **'Delete this entry? It will be moved to the bin.'**
  String get confirmDeleteEntry;

  /// No description provided for @confirmDeleteEntryPermanently.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete this entry? This cannot be undone.'**
  String get confirmDeleteEntryPermanently;

  /// No description provided for @showFilters.
  ///
  /// In en, this message translates to:
  /// **'Show filters'**
  String get showFilters;

  /// No description provided for @hideFilters.
  ///
  /// In en, this message translates to:
  /// **'Hide filters'**
  String get hideFilters;

  /// No description provided for @entryListPane.
  ///
  /// In en, this message translates to:
  /// **'Entries'**
  String get entryListPane;

  /// No description provided for @entryDetailPane.
  ///
  /// In en, this message translates to:
  /// **'Entry details'**
  String get entryDetailPane;

  /// No description provided for @filtersPane.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get filtersPane;

  /// No description provided for @menuEntry.
  ///
  /// In en, this message translates to:
  /// **'Entry'**
  String get menuEntry;

  /// No description provided for @menuVault.
  ///
  /// In en, this message translates to:
  /// **'Vault'**
  String get menuVault;

  /// No description provided for @updateReadyBanner.
  ///
  /// In en, this message translates to:
  /// **'An update is ready. Restart Kee Vault to apply it.'**
  String get updateReadyBanner;

  /// No description provided for @updateRestart.
  ///
  /// In en, this message translates to:
  /// **'Restart'**
  String get updateRestart;

  /// No description provided for @updateNotApplied.
  ///
  /// In en, this message translates to:
  /// **'Your vault could not be saved and locked, so the update was not applied. Please save your changes and try again.'**
  String get updateNotApplied;

  /// No description provided for @accountChangeSaveFirst.
  ///
  /// In en, this message translates to:
  /// **'You have unsaved changes. Please save your vault first, then try again.'**
  String get accountChangeSaveFirst;

  /// No description provided for @accountChangeWaitForSync.
  ///
  /// In en, this message translates to:
  /// **'Please wait a moment until background vault updates have completed, then try again.'**
  String get accountChangeWaitForSync;

  /// No description provided for @offlineIndicator.
  ///
  /// In en, this message translates to:
  /// **'Offline. Changes are saved on this device and will sync when you reconnect.'**
  String get offlineIndicator;

  /// No description provided for @otherTabTitle.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault is open in another tab'**
  String get otherTabTitle;

  /// No description provided for @otherTabBody.
  ///
  /// In en, this message translates to:
  /// **'Only one tab can work with your vault at a time, so that changes made in different tabs cannot overwrite each other.'**
  String get otherTabBody;

  /// No description provided for @useHereInstead.
  ///
  /// In en, this message translates to:
  /// **'Use here instead'**
  String get useHereInstead;

  /// No description provided for @screenLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'This screen could not be loaded.'**
  String get screenLoadFailed;

  /// No description provided for @webStorageGroup.
  ///
  /// In en, this message translates to:
  /// **'Storage in this browser'**
  String get webStorageGroup;

  /// No description provided for @webStoragePersistent.
  ///
  /// In en, this message translates to:
  /// **'Protected. Your browser has agreed not to delete this site\'s data automatically.'**
  String get webStoragePersistent;

  /// No description provided for @webStoragePartlyProtectedFree.
  ///
  /// In en, this message translates to:
  /// **'Partly protected. Your browser has agreed not to delete this site\'s data automatically, but it can still be lost, for example if you clear site data or lose this device. Export a backup regularly.'**
  String get webStoragePartlyProtectedFree;

  /// No description provided for @webStorageNotPersistent.
  ///
  /// In en, this message translates to:
  /// **'Not protected. Your browser may delete this site\'s data without asking, for example when it is short of space.'**
  String get webStorageNotPersistent;

  /// No description provided for @webStorageUnknown.
  ///
  /// In en, this message translates to:
  /// **'Checking whether your browser protects this site\'s data.'**
  String get webStorageUnknown;

  /// No description provided for @freeVaultLastBackup.
  ///
  /// In en, this message translates to:
  /// **'Last backup: {date}'**
  String freeVaultLastBackup(Object date);

  /// No description provided for @freeVaultNeverBackedUp.
  ///
  /// In en, this message translates to:
  /// **'You have not exported a backup of this vault yet.'**
  String get freeVaultNeverBackedUp;

  /// No description provided for @freeVaultExportBackup.
  ///
  /// In en, this message translates to:
  /// **'Export backup'**
  String get freeVaultExportBackup;

  /// No description provided for @freeVaultBackupReminder.
  ///
  /// In en, this message translates to:
  /// **'Your free vault exists only in this browser. Export a backup now, or create a Kee Vault account to keep a protected copy online.'**
  String get freeVaultBackupReminder;

  /// No description provided for @freeVaultBackupReminderUnprotected.
  ///
  /// In en, this message translates to:
  /// **'Your free vault exists only in this browser, and the browser has not promised to keep it. Export a backup now, or create a Kee Vault account to keep a protected copy online.'**
  String get freeVaultBackupReminderUnprotected;

  /// No description provided for @freeVaultBackupNow.
  ///
  /// In en, this message translates to:
  /// **'Export backup now'**
  String get freeVaultBackupNow;

  /// No description provided for @freeVaultRemindTomorrow.
  ///
  /// In en, this message translates to:
  /// **'Remind me tomorrow'**
  String get freeVaultRemindTomorrow;

  /// No description provided for @webFreeVaultWarningTitle.
  ///
  /// In en, this message translates to:
  /// **'Please read: this vault lives only in this browser'**
  String get webFreeVaultWarningTitle;

  /// No description provided for @webFreeVaultWarning1.
  ///
  /// In en, this message translates to:
  /// **'The vault will exist only in this browser on this device.'**
  String get webFreeVaultWarning1;

  /// No description provided for @webFreeVaultWarning2.
  ///
  /// In en, this message translates to:
  /// **'Your browser may delete it, for example if you clear site data, use a private window, or (in Safari) do not visit for seven days.'**
  String get webFreeVaultWarning2;

  /// No description provided for @webFreeVaultWarning3.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault cannot recover a vault that has been deleted.'**
  String get webFreeVaultWarning3;

  /// No description provided for @webFreeVaultWarning4.
  ///
  /// In en, this message translates to:
  /// **'Create a Kee Vault account, or export a backup regularly, to stay safe.'**
  String get webFreeVaultWarning4;

  /// No description provided for @webFreeVaultPersistenceDenied.
  ///
  /// In en, this message translates to:
  /// **'Your browser refused to protect this vault from automatic deletion, so the risk is higher than usual.'**
  String get webFreeVaultPersistenceDenied;

  /// No description provided for @webFreeVaultPersistenceGranted.
  ///
  /// In en, this message translates to:
  /// **'Your browser has agreed not to delete this site\'s data automatically. You can still lose the vault by clearing site data.'**
  String get webFreeVaultPersistenceGranted;

  /// No description provided for @webFreeVaultAck.
  ///
  /// In en, this message translates to:
  /// **'I understand that this vault could be lost'**
  String get webFreeVaultAck;

  /// No description provided for @quitAnywayTitle.
  ///
  /// In en, this message translates to:
  /// **'Your changes could not be saved'**
  String get quitAnywayTitle;

  /// No description provided for @quitAnywayContent.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault could not save your latest changes to this computer. Quit anyway (discard changes)?'**
  String get quitAnywayContent;

  /// No description provided for @quitAnywayConfirm.
  ///
  /// In en, this message translates to:
  /// **'Quit and discard'**
  String get quitAnywayConfirm;

  /// No description provided for @quitAnywayKeepOpen.
  ///
  /// In en, this message translates to:
  /// **'Keep open'**
  String get quitAnywayKeepOpen;

  /// No description provided for @menuWindow.
  ///
  /// In en, this message translates to:
  /// **'Window'**
  String get menuWindow;

  /// No description provided for @mainMenu.
  ///
  /// In en, this message translates to:
  /// **'Main menu'**
  String get mainMenu;

  /// No description provided for @sortEntries.
  ///
  /// In en, this message translates to:
  /// **'Sort entries'**
  String get sortEntries;

  /// No description provided for @newEntryShort.
  ///
  /// In en, this message translates to:
  /// **'Entry'**
  String get newEntryShort;

  /// No description provided for @introWideFilters.
  ///
  /// In en, this message translates to:
  /// **'Filter by group, label, colour and text'**
  String get introWideFilters;

  /// No description provided for @introWideFiltersHidden.
  ///
  /// In en, this message translates to:
  /// **'Show the filters to filter by group, label, colour and text'**
  String get introWideFiltersHidden;

  /// No description provided for @introWideSearchSort.
  ///
  /// In en, this message translates to:
  /// **'Search and sort your entries'**
  String get introWideSearchSort;

  /// No description provided for @introWideEntries.
  ///
  /// In en, this message translates to:
  /// **'Your password entries'**
  String get introWideEntries;

  /// No description provided for @importFromAnotherApp.
  ///
  /// In en, this message translates to:
  /// **'Import from another app'**
  String get importFromAnotherApp;

  /// No description provided for @importFromAnotherAppSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Passwords exported from another password manager, browser or spreadsheet.'**
  String get importFromAnotherAppSubtitle;

  /// No description provided for @importFormatCsv.
  ///
  /// In en, this message translates to:
  /// **'CSV file'**
  String get importFormatCsv;

  /// No description provided for @importFormatCsvSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Any app or spreadsheet'**
  String get importFormatCsvSubtitle;

  /// No description provided for @importFormat1Password.
  ///
  /// In en, this message translates to:
  /// **'1Password'**
  String get importFormat1Password;

  /// No description provided for @importFormat1PasswordSubtitle.
  ///
  /// In en, this message translates to:
  /// **'.1pux or .csv'**
  String get importFormat1PasswordSubtitle;

  /// No description provided for @importFormatBitwarden.
  ///
  /// In en, this message translates to:
  /// **'Bitwarden'**
  String get importFormatBitwarden;

  /// No description provided for @importFormatBitwardenSubtitle.
  ///
  /// In en, this message translates to:
  /// **'.json or .csv'**
  String get importFormatBitwardenSubtitle;

  /// No description provided for @importFormatDashlane.
  ///
  /// In en, this message translates to:
  /// **'Dashlane'**
  String get importFormatDashlane;

  /// No description provided for @importFormatDashlaneSubtitle.
  ///
  /// In en, this message translates to:
  /// **'.zip or .csv'**
  String get importFormatDashlaneSubtitle;

  /// No description provided for @importFormatLastPass.
  ///
  /// In en, this message translates to:
  /// **'LastPass'**
  String get importFormatLastPass;

  /// No description provided for @importFormatLastPassSubtitle.
  ///
  /// In en, this message translates to:
  /// **'.csv'**
  String get importFormatLastPassSubtitle;

  /// No description provided for @importFormatChrome.
  ///
  /// In en, this message translates to:
  /// **'Google Password Manager / Chrome'**
  String get importFormatChrome;

  /// No description provided for @importFormatChromeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Also Edge, Brave and other Chromium browsers (.csv)'**
  String get importFormatChromeSubtitle;

  /// No description provided for @importFormatFirefox.
  ///
  /// In en, this message translates to:
  /// **'Firefox'**
  String get importFormatFirefox;

  /// No description provided for @importFormatFirefoxSubtitle.
  ///
  /// In en, this message translates to:
  /// **'.csv from desktop Firefox'**
  String get importFormatFirefoxSubtitle;

  /// No description provided for @importFormatApple.
  ///
  /// In en, this message translates to:
  /// **'Apple Passwords'**
  String get importFormatApple;

  /// No description provided for @importFormatAppleSubtitle.
  ///
  /// In en, this message translates to:
  /// **'.csv'**
  String get importFormatAppleSubtitle;

  /// No description provided for @importChooseFile.
  ///
  /// In en, this message translates to:
  /// **'Choose file'**
  String get importChooseFile;

  /// No description provided for @importChooseDifferentFile.
  ///
  /// In en, this message translates to:
  /// **'Choose a different file'**
  String get importChooseDifferentFile;

  /// No description provided for @importReading.
  ///
  /// In en, this message translates to:
  /// **'Reading file…'**
  String get importReading;

  /// No description provided for @importing.
  ///
  /// In en, this message translates to:
  /// **'Importing…'**
  String get importing;

  /// No description provided for @importNothingToImport.
  ///
  /// In en, this message translates to:
  /// **'Nothing to import'**
  String get importNothingToImport;

  /// No description provided for @importPreviewSummary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry} other{{count} entries}} in {groups, plural, =1{1 group} other{{groups} groups}}'**
  String importPreviewSummary(num count, num groups);

  /// No description provided for @importFirstTitles.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{First entry} other{First {count} entries}}'**
  String importFirstTitles(num count);

  /// No description provided for @importConfirm.
  ///
  /// In en, this message translates to:
  /// **'Import {count, plural, =1{1 entry} other{{count} entries}}'**
  String importConfirm(num count);

  /// No description provided for @importSkippedSummary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 item will not be imported} other{{count} items will not be imported}}'**
  String importSkippedSummary(num count);

  /// No description provided for @importWarnings.
  ///
  /// In en, this message translates to:
  /// **'Warnings'**
  String get importWarnings;

  /// No description provided for @importKindLogin.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 login} other{{count} logins}}'**
  String importKindLogin(num count);

  /// No description provided for @importKindNote.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 secure note} other{{count} secure notes}}'**
  String importKindNote(num count);

  /// No description provided for @importKindCard.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 card} other{{count} cards}}'**
  String importKindCard(num count);

  /// No description provided for @importKindIdentity.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 identity} other{{count} identities}}'**
  String importKindIdentity(num count);

  /// No description provided for @importKindBankAccount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 bank account} other{{count} bank accounts}}'**
  String importKindBankAccount(num count);

  /// No description provided for @importKindDocument.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 document} other{{count} documents}}'**
  String importKindDocument(num count);

  /// No description provided for @importKindSshKey.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 SSH key} other{{count} SSH keys}}'**
  String importKindSshKey(num count);

  /// No description provided for @importKindWifi.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 Wi-Fi network} other{{count} Wi-Fi networks}}'**
  String importKindWifi(num count);

  /// No description provided for @importKindOther.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 other item} other{{count} other items}}'**
  String importKindOther(num count);

  /// No description provided for @importPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'File password'**
  String get importPasswordLabel;

  /// No description provided for @importPasswordPrompt.
  ///
  /// In en, this message translates to:
  /// **'This file is protected with a password. Enter the password you chose when you exported it.'**
  String get importPasswordPrompt;

  /// No description provided for @importWrongPassword.
  ///
  /// In en, this message translates to:
  /// **'That password is not correct. Try again.'**
  String get importWrongPassword;

  /// No description provided for @importLooksLike.
  ///
  /// In en, this message translates to:
  /// **'This looks like a {format} export.'**
  String importLooksLike(Object format);

  /// No description provided for @importAsFormat.
  ///
  /// In en, this message translates to:
  /// **'Import as {format}'**
  String importAsFormat(Object format);

  /// No description provided for @importPlaintextWarning.
  ///
  /// In en, this message translates to:
  /// **'This file contains your passwords without any protection. Delete it (and empty the bin) once the import has finished.'**
  String get importPlaintextWarning;

  /// No description provided for @importDeleteExportReminder.
  ///
  /// In en, this message translates to:
  /// **'The file you exported contains your passwords without any protection. Delete it, and empty the bin, now that the import has finished.'**
  String get importDeleteExportReminder;

  /// No description provided for @importCsvColumnsIntro.
  ///
  /// In en, this message translates to:
  /// **'The first line of the file must be a header line naming the columns below. Only the first four columns are required.'**
  String get importCsvColumnsIntro;

  /// No description provided for @importCsvTableColumn.
  ///
  /// In en, this message translates to:
  /// **'Column'**
  String get importCsvTableColumn;

  /// No description provided for @importCsvTableRequired.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get importCsvTableRequired;

  /// No description provided for @importCsvTableBecomes.
  ///
  /// In en, this message translates to:
  /// **'Becomes'**
  String get importCsvTableBecomes;

  /// No description provided for @importCsvTableAlternatives.
  ///
  /// In en, this message translates to:
  /// **'Also accepted'**
  String get importCsvTableAlternatives;

  /// No description provided for @importCsvYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get importCsvYes;

  /// No description provided for @importCsvNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get importCsvNo;

  /// No description provided for @importCsvDescTitle.
  ///
  /// In en, this message translates to:
  /// **'The name of the entry'**
  String get importCsvDescTitle;

  /// No description provided for @importCsvDescUserName.
  ///
  /// In en, this message translates to:
  /// **'The user name or login'**
  String get importCsvDescUserName;

  /// No description provided for @importCsvDescPassword.
  ///
  /// In en, this message translates to:
  /// **'The password'**
  String get importCsvDescPassword;

  /// No description provided for @importCsvDescUrl.
  ///
  /// In en, this message translates to:
  /// **'The web address the entry is for'**
  String get importCsvDescUrl;

  /// No description provided for @importCsvDescNotes.
  ///
  /// In en, this message translates to:
  /// **'Free text, stored as the entry\'s notes'**
  String get importCsvDescNotes;

  /// No description provided for @importCsvDescGroup.
  ///
  /// In en, this message translates to:
  /// **'The group the entry goes in (a single level)'**
  String get importCsvDescGroup;

  /// No description provided for @importCsvDescTags.
  ///
  /// In en, this message translates to:
  /// **'Tags, separated by commas'**
  String get importCsvDescTags;

  /// No description provided for @importCsvDescOther.
  ///
  /// In en, this message translates to:
  /// **'Any other column becomes a custom field with that name'**
  String get importCsvDescOther;

  /// No description provided for @importCsvRules.
  ///
  /// In en, this message translates to:
  /// **'The first line must be the header line.\nColumn order does not matter, and header names are not case-sensitive.\nCommas, semicolons or tabs are accepted as separators.\nA value that contains a comma, a double quote or a line break must be in double quotes, and a double quote inside it is written as two double quotes (\"\").\nUTF-8 is preferred.'**
  String get importCsvRules;

  /// No description provided for @importCsvExampleTitle.
  ///
  /// In en, this message translates to:
  /// **'Example'**
  String get importCsvExampleTitle;

  /// No description provided for @importCsvSpreadsheetTip.
  ///
  /// In en, this message translates to:
  /// **'Most spreadsheet apps can save in this format: choose CSV UTF-8.'**
  String get importCsvSpreadsheetTip;

  /// No description provided for @importLastPassInstructions1.
  ///
  /// In en, this message translates to:
  /// **'Sign in to the LastPass web vault in a desktop browser.'**
  String get importLastPassInstructions1;

  /// No description provided for @importLastPassInstructions2.
  ///
  /// In en, this message translates to:
  /// **'Open Advanced Options (the More Options menu), then choose Advanced, then Export.'**
  String get importLastPassInstructions2;

  /// No description provided for @importLastPassInstructions3.
  ///
  /// In en, this message translates to:
  /// **'Choose the option to export as a CSV file, enter your master password if asked, and save the file.'**
  String get importLastPassInstructions3;

  /// No description provided for @importLastPassInstructions4.
  ///
  /// In en, this message translates to:
  /// **'Choose the saved file below.'**
  String get importLastPassInstructions4;

  /// No description provided for @import1PasswordInstructions1.
  ///
  /// In en, this message translates to:
  /// **'In 1Password 8 on your computer, choose File, then Export.'**
  String get import1PasswordInstructions1;

  /// No description provided for @import1PasswordInstructions2.
  ///
  /// In en, this message translates to:
  /// **'Choose the account and vault to export, then choose the format: 1PUX or CSV. 1PUX keeps more of your data, including attachments. CSV does not.'**
  String get import1PasswordInstructions2;

  /// No description provided for @import1PasswordInstructions3.
  ///
  /// In en, this message translates to:
  /// **'Confirm with your account password or biometrics if asked, then save the file.'**
  String get import1PasswordInstructions3;

  /// No description provided for @import1PasswordInstructions4.
  ///
  /// In en, this message translates to:
  /// **'Choose the saved file below.'**
  String get import1PasswordInstructions4;

  /// No description provided for @importBitwardenInstructions1.
  ///
  /// In en, this message translates to:
  /// **'Sign in to the Bitwarden web vault in a desktop browser.'**
  String get importBitwardenInstructions1;

  /// No description provided for @importBitwardenInstructions2.
  ///
  /// In en, this message translates to:
  /// **'Choose Tools, then Export vault.'**
  String get importBitwardenInstructions2;

  /// No description provided for @importBitwardenInstructions3.
  ///
  /// In en, this message translates to:
  /// **'Choose the file format: .json, .csv, or encrypted .json. For encrypted .json, choose Password protected. Account restricted exports cannot be imported here.'**
  String get importBitwardenInstructions3;

  /// No description provided for @importBitwardenInstructions4.
  ///
  /// In en, this message translates to:
  /// **'Enter your master password to confirm, then save the file.'**
  String get importBitwardenInstructions4;

  /// No description provided for @importBitwardenInstructions5.
  ///
  /// In en, this message translates to:
  /// **'Choose the saved file below.'**
  String get importBitwardenInstructions5;

  /// No description provided for @importDashlaneInstructions1.
  ///
  /// In en, this message translates to:
  /// **'In the Dashlane app, open Settings, then choose Export data.'**
  String get importDashlaneInstructions1;

  /// No description provided for @importDashlaneInstructions2.
  ///
  /// In en, this message translates to:
  /// **'Choose Export as CSV. This saves a .zip file. Do not use the encrypted .dash option, which Kee Vault cannot read.'**
  String get importDashlaneInstructions2;

  /// No description provided for @importDashlaneInstructions3.
  ///
  /// In en, this message translates to:
  /// **'Confirm with your master password if asked, then save the file.'**
  String get importDashlaneInstructions3;

  /// No description provided for @importDashlaneInstructions4.
  ///
  /// In en, this message translates to:
  /// **'Choose the saved file below.'**
  String get importDashlaneInstructions4;

  /// No description provided for @importChromeInstructions1.
  ///
  /// In en, this message translates to:
  /// **'In Chrome, open Google Password Manager at chrome://password-manager/settings, or at passwords.google.com.'**
  String get importChromeInstructions1;

  /// No description provided for @importChromeInstructions2.
  ///
  /// In en, this message translates to:
  /// **'Choose Export passwords and confirm with your device or Google account if asked.'**
  String get importChromeInstructions2;

  /// No description provided for @importChromeInstructions3.
  ///
  /// In en, this message translates to:
  /// **'Save the CSV file, then choose it below.'**
  String get importChromeInstructions3;

  /// No description provided for @importChromeInstructions4.
  ///
  /// In en, this message translates to:
  /// **'Edge, Brave, Opera, Vivaldi and Arc produce the same kind of file.'**
  String get importChromeInstructions4;

  /// No description provided for @importFirefoxInstructions1.
  ///
  /// In en, this message translates to:
  /// **'On a computer, open Firefox and go to about:logins.'**
  String get importFirefoxInstructions1;

  /// No description provided for @importFirefoxInstructions2.
  ///
  /// In en, this message translates to:
  /// **'Choose the More options (...) menu, then Export Logins.'**
  String get importFirefoxInstructions2;

  /// No description provided for @importFirefoxInstructions3.
  ///
  /// In en, this message translates to:
  /// **'Confirm with your computer password if asked, then save the CSV file.'**
  String get importFirefoxInstructions3;

  /// No description provided for @importFirefoxInstructions4.
  ///
  /// In en, this message translates to:
  /// **'Firefox on Android and iOS cannot export passwords. If your passwords are only there, sync them to desktop Firefox first, then export on the computer.'**
  String get importFirefoxInstructions4;

  /// No description provided for @importAppleInstructions1.
  ///
  /// In en, this message translates to:
  /// **'On a Mac, open the Passwords app.'**
  String get importAppleInstructions1;

  /// No description provided for @importAppleInstructions2.
  ///
  /// In en, this message translates to:
  /// **'Choose File, then Export All Passwords.'**
  String get importAppleInstructions2;

  /// No description provided for @importAppleInstructions3.
  ///
  /// In en, this message translates to:
  /// **'Confirm with your Mac login password or Touch ID if asked, then save the CSV file.'**
  String get importAppleInstructions3;

  /// No description provided for @importAppleInstructions4.
  ///
  /// In en, this message translates to:
  /// **'Choose the saved file below.'**
  String get importAppleInstructions4;

  /// No description provided for @importErrorMissingColumns.
  ///
  /// In en, this message translates to:
  /// **'The first line of this file has no column for {columns}. Check that the file has a header line naming these columns, then try again.'**
  String importErrorMissingColumns(Object columns);

  /// No description provided for @importErrorNoRows.
  ///
  /// In en, this message translates to:
  /// **'There are no rows to import in this file.'**
  String get importErrorNoRows;

  /// No description provided for @importErrorNotZip.
  ///
  /// In en, this message translates to:
  /// **'This file should be a zip archive, but it could not be opened. Check that it was not damaged or changed when it was downloaded or copied.'**
  String get importErrorNotZip;

  /// No description provided for @importErrorUnrecognised.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault does not recognise this file. Check that you chose the export from the app you expected, or import it as a CSV file.'**
  String get importErrorUnrecognised;

  /// No description provided for @importErrorBitwardenAccountRestricted.
  ///
  /// In en, this message translates to:
  /// **'This export is locked to your Bitwarden account. Export again choosing \"Password protected\" or unencrypted JSON.'**
  String get importErrorBitwardenAccountRestricted;

  /// No description provided for @importErrorDashlaneEncrypted.
  ///
  /// In en, this message translates to:
  /// **'This is Dashlane\'s encrypted archive. Export a CSV zip from Dashlane instead.'**
  String get importErrorDashlaneEncrypted;

  /// No description provided for @importErrorTooLarge.
  ///
  /// In en, this message translates to:
  /// **'This file is too large to import. Kee Vault can import files up to 100 MB, or zip archives that unpack to 200 MB or less.'**
  String get importErrorTooLarge;

  /// No description provided for @importErrorUnterminatedQuote.
  ///
  /// In en, this message translates to:
  /// **'A quoted value that starts on row {row} is never closed. Check the double quotes on that row and the rows after it.'**
  String importErrorUnterminatedQuote(Object row);

  /// No description provided for @importErrorUnsupportedEncoding.
  ///
  /// In en, this message translates to:
  /// **'This file uses a text encoding that Kee Vault cannot read. Save it again as CSV UTF-8.'**
  String get importErrorUnsupportedEncoding;

  /// No description provided for @importErrorGeneric.
  ///
  /// In en, this message translates to:
  /// **'Sorry, this file could not be imported. Check that it is an export from the app you chose. If it keeps happening, ask on the community forum.'**
  String get importErrorGeneric;

  /// No description provided for @importIssueNotUtf8.
  ///
  /// In en, this message translates to:
  /// **'This file is not UTF-8 encoded, so it was read as Windows text. Check passwords and names that contain accented or non-English characters.'**
  String get importIssueNotUtf8;

  /// No description provided for @importIssueRowTooShort.
  ///
  /// In en, this message translates to:
  /// **'Row {row} has fewer values than the header line. The missing values were left empty.'**
  String importIssueRowTooShort(Object row);

  /// No description provided for @importIssueRowTooLong.
  ///
  /// In en, this message translates to:
  /// **'Row {row} has more values than the header line. The extra values were ignored.'**
  String importIssueRowTooLong(Object row);

  /// No description provided for @importIssueOtpNotRecognised.
  ///
  /// In en, this message translates to:
  /// **'Some one-time codes were not recognised. They were kept unchanged in a field named TOTP (not recognised).'**
  String get importIssueOtpNotRecognised;

  /// No description provided for @importIssueUrlNotRecognised.
  ///
  /// In en, this message translates to:
  /// **'Some values in the URL column were not web addresses, so they were not imported as links.'**
  String get importIssueUrlNotRecognised;

  /// No description provided for @importIssueHtmlEntitiesDecoded.
  ///
  /// In en, this message translates to:
  /// **'Some values contained HTML codes such as &amp;. They were converted back to the characters they stand for.'**
  String get importIssueHtmlEntitiesDecoded;

  /// No description provided for @importIssueSkippedEmptyRow.
  ///
  /// In en, this message translates to:
  /// **'Empty rows were skipped.'**
  String get importIssueSkippedEmptyRow;

  /// No description provided for @importIssueSkippedFirefoxAccount.
  ///
  /// In en, this message translates to:
  /// **'Firefox Account sync records were not imported. They are not saved passwords.'**
  String get importIssueSkippedFirefoxAccount;

  /// No description provided for @importIssueSkippedTrashed.
  ///
  /// In en, this message translates to:
  /// **'Items in the trash or bin were not imported.'**
  String get importIssueSkippedTrashed;

  /// No description provided for @importIssueSkippedPasskey.
  ///
  /// In en, this message translates to:
  /// **'Passkeys were not imported.'**
  String get importIssueSkippedPasskey;

  /// No description provided for @importIssueSkippedUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Items of a type that Kee Vault cannot import were skipped.'**
  String get importIssueSkippedUnsupported;

  /// No description provided for @importIssuePasskeyKeptKeeCanUse.
  ///
  /// In en, this message translates to:
  /// **'Passkeys were kept in their entries as KeePassXC-style attributes. Kee can use ES256 passkeys through the browser extension.'**
  String get importIssuePasskeyKeptKeeCanUse;

  /// No description provided for @importIssueSteamOtp.
  ///
  /// In en, this message translates to:
  /// **'Some Steam codes could not be converted to one-time codes, so they were kept as a custom field.'**
  String get importIssueSteamOtp;

  /// No description provided for @importIssueIosAppDropped.
  ///
  /// In en, this message translates to:
  /// **'iOS app links were not imported, because Kee Vault only matches Android apps.'**
  String get importIssueIosAppDropped;

  /// No description provided for @importIssueFormFillProfiles.
  ///
  /// In en, this message translates to:
  /// **'Form-fill profiles (saved addresses and names) were not imported.'**
  String get importIssueFormFillProfiles;

  /// No description provided for @importIssueLargeAttachments.
  ///
  /// In en, this message translates to:
  /// **'The attachments add more than 10 MB to your vault, which may slow down syncing.'**
  String get importIssueLargeAttachments;

  /// No description provided for @importIssueControlCharsRemoved.
  ///
  /// In en, this message translates to:
  /// **'Some invisible control characters were removed from values.'**
  String get importIssueControlCharsRemoved;

  /// No description provided for @importIssueOther.
  ///
  /// In en, this message translates to:
  /// **'Some values in this file could not be imported exactly as they are.'**
  String get importIssueOther;

  /// No description provided for @importGroupName.
  ///
  /// In en, this message translates to:
  /// **'Imported from {source} {dateTime}'**
  String importGroupName(Object source, Object dateTime);

  /// No description provided for @keeBrowserExtensionGroup.
  ///
  /// In en, this message translates to:
  /// **'Kee browser extension'**
  String get keeBrowserExtensionGroup;

  /// No description provided for @keeStatusStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting the connection to Kee.'**
  String get keeStatusStarting;

  /// No description provided for @keeStatusInactive.
  ///
  /// In en, this message translates to:
  /// **'Another Kee Vault tab is connected to Kee. Kee Vault uses Kee in one tab at a time.'**
  String get keeStatusInactive;

  /// No description provided for @keeStatusWaiting.
  ///
  /// In en, this message translates to:
  /// **'Looking for Kee in this browser.'**
  String get keeStatusWaiting;

  /// No description provided for @keeStatusNotDetected.
  ///
  /// In en, this message translates to:
  /// **'Kee was not found in this browser, or it is an older version that cannot connect to Kee Vault. Install or update Kee from one of these links, then reload this page and keep it open.'**
  String get keeStatusNotDetected;

  /// No description provided for @keeStatusNeedsUpdate.
  ///
  /// In en, this message translates to:
  /// **'This version of Kee is too old to connect to Kee Vault. Update Kee from one of these links, then reload this page.'**
  String get keeStatusNeedsUpdate;

  /// No description provided for @keeStatusEnabling.
  ///
  /// In en, this message translates to:
  /// **'Connecting to Kee.'**
  String get keeStatusEnabling;

  /// No description provided for @keeStatusConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected to Kee.'**
  String get keeStatusConnected;

  /// No description provided for @keeInstallChromium.
  ///
  /// In en, this message translates to:
  /// **'Chrome, Edge, Brave and other Chromium browsers'**
  String get keeInstallChromium;

  /// No description provided for @keeInstallFirefox.
  ///
  /// In en, this message translates to:
  /// **'Firefox'**
  String get keeInstallFirefox;

  /// No description provided for @keeTutorial.
  ///
  /// In en, this message translates to:
  /// **'Tutorial'**
  String get keeTutorial;

  /// No description provided for @keeKeepOpenAdvice.
  ///
  /// In en, this message translates to:
  /// **'Keep Kee Vault open in a pinned tab or as an installed app. In Chrome you can also add this site to \'Always keep these sites active\'.'**
  String get keeKeepOpenAdvice;

  /// No description provided for @keeEnableTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect Kee to Kee Vault'**
  String get keeEnableTitle;

  /// No description provided for @keeEnableDescription.
  ///
  /// In en, this message translates to:
  /// **'Let the Kee browser extension connect to Kee Vault on this computer.'**
  String get keeEnableDescription;

  /// No description provided for @keePortTitle.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get keePortTitle;

  /// No description provided for @keePortDescription.
  ///
  /// In en, this message translates to:
  /// **'Kee must use the same port. The default is 12546.'**
  String get keePortDescription;

  /// No description provided for @keePortInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a port number from 1024 to 65535.'**
  String get keePortInvalid;

  /// No description provided for @keePasskeysTitle.
  ///
  /// In en, this message translates to:
  /// **'Allow the Kee browser extension to use passkeys stored in this vault'**
  String get keePasskeysTitle;

  /// No description provided for @keePasskeysDescription.
  ///
  /// In en, this message translates to:
  /// **'Kee can create and sign in with passkeys kept in this vault. Turn this off to stop Kee using them.'**
  String get keePasskeysDescription;

  /// No description provided for @keeServerStatusOff.
  ///
  /// In en, this message translates to:
  /// **'Off. Kee cannot connect to Kee Vault.'**
  String get keeServerStatusOff;

  /// No description provided for @keeServerStatusRunning.
  ///
  /// In en, this message translates to:
  /// **'Listening on port {port}. Connected Kee clients: {count}.'**
  String keeServerStatusRunning(Object port, Object count);

  /// No description provided for @keeServerStatusPortConflict.
  ///
  /// In en, this message translates to:
  /// **'Port {port} is used by another program, probably KeePass with KeePassRPC. Close that program, or choose another port.'**
  String keeServerStatusPortConflict(Object port);

  /// No description provided for @keeServerStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault could not start the connection for Kee.'**
  String get keeServerStatusFailed;

  /// No description provided for @keePairedClientsTitle.
  ///
  /// In en, this message translates to:
  /// **'Paired Kee clients'**
  String get keePairedClientsTitle;

  /// No description provided for @keePairedClientsNone.
  ///
  /// In en, this message translates to:
  /// **'No Kee client is paired with Kee Vault.'**
  String get keePairedClientsNone;

  /// No description provided for @keePairedClientExpiry.
  ///
  /// In en, this message translates to:
  /// **'Expires {date}'**
  String keePairedClientExpiry(Object date);

  /// No description provided for @keeRevoke.
  ///
  /// In en, this message translates to:
  /// **'Revoke'**
  String get keeRevoke;

  /// No description provided for @keeRevokeConfirm.
  ///
  /// In en, this message translates to:
  /// **'Revoke ‘{client}’? Kee will have to be connected again before it can use Kee Vault.'**
  String keeRevokeConfirm(Object client);

  /// No description provided for @keeNoSecureStorage.
  ///
  /// In en, this message translates to:
  /// **'Your system has no secure storage for Kee\'s connection keys, so Kee must be connected again each time Kee Vault starts.'**
  String get keeNoSecureStorage;

  /// No description provided for @keeIconConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected to Kee'**
  String get keeIconConnected;

  /// No description provided for @keeIconWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for Kee'**
  String get keeIconWaiting;

  /// No description provided for @keeIconNotDetected.
  ///
  /// In en, this message translates to:
  /// **'Kee was not found in this browser, or needs to be updated'**
  String get keeIconNotDetected;

  /// No description provided for @keeIconNeedsUpdate.
  ///
  /// In en, this message translates to:
  /// **'Kee needs to be updated'**
  String get keeIconNeedsUpdate;

  /// No description provided for @keeIconFailed.
  ///
  /// In en, this message translates to:
  /// **'Kee cannot connect to Kee Vault. Open Settings for details.'**
  String get keeIconFailed;

  /// No description provided for @keeUnlockBanner.
  ///
  /// In en, this message translates to:
  /// **'Kee wants to fill in a form. Unlock Kee Vault to continue.'**
  String get keeUnlockBanner;

  /// No description provided for @keePairingTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect Kee'**
  String get keePairingTitle;

  /// No description provided for @keePairingExplanation.
  ///
  /// In en, this message translates to:
  /// **'Enter this code in Kee to connect it to Kee Vault. Only do this if you just asked Kee to connect.'**
  String get keePairingExplanation;

  /// No description provided for @keePairingUnnamedClient.
  ///
  /// In en, this message translates to:
  /// **'A program that did not give a valid name. Be careful.'**
  String get keePairingUnnamedClient;

  /// No description provided for @keePairingNoDescription.
  ///
  /// In en, this message translates to:
  /// **'The program did not describe itself. Be careful.'**
  String get keePairingNoDescription;

  /// No description provided for @keeProblemInvalidRegex.
  ///
  /// In en, this message translates to:
  /// **'Kee could not use the URL settings of ‘{title}’: a regular expression is not valid.'**
  String keeProblemInvalidRegex(Object title);

  /// No description provided for @keeProblemInvalidConfiguration.
  ///
  /// In en, this message translates to:
  /// **'Kee could not read the Kee settings of ‘{title}’, so it used the defaults.'**
  String keeProblemInvalidConfiguration(Object title);

  /// No description provided for @keePortConflictTitle.
  ///
  /// In en, this message translates to:
  /// **'Kee cannot connect'**
  String get keePortConflictTitle;

  /// No description provided for @keePortConflictBody.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault cannot listen for Kee on port {port} because another program, probably KeePass with KeePassRPC, is using it. Close that program, or choose another port in Settings (Kee must then use the same port).'**
  String keePortConflictBody(Object port);

  /// No description provided for @keeOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get keeOpenSettings;

  /// No description provided for @keeServerFailed.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault could not start the connection for Kee.'**
  String get keeServerFailed;

  /// No description provided for @supportMessagesTitle.
  ///
  /// In en, this message translates to:
  /// **'Private message to the Kee Vault team'**
  String get supportMessagesTitle;

  /// No description provided for @supportMessagesHelpIntro.
  ///
  /// In en, this message translates to:
  /// **'If you need to contact the Kee Vault team about something that can\'t be discussed in public, you can send us a private message.'**
  String get supportMessagesHelpIntro;

  /// No description provided for @supportMessagesOpen.
  ///
  /// In en, this message translates to:
  /// **'Private messages'**
  String get supportMessagesOpen;

  /// No description provided for @supportGateTitle.
  ///
  /// In en, this message translates to:
  /// **'Before you send a private message'**
  String get supportGateTitle;

  /// No description provided for @supportGateForum.
  ///
  /// In en, this message translates to:
  /// **'The community forum is the right place for help, bug reports, feedback and feature requests. Many questions are already answered there and everyone benefits from the answers.'**
  String get supportGateForum;

  /// No description provided for @supportGateSubscription.
  ///
  /// In en, this message translates to:
  /// **'You don\'t need to contact us to change or cancel your subscription. You can do that yourself in Settings → Change or Cancel Subscription.'**
  String get supportGateSubscription;

  /// No description provided for @supportGatePrivate.
  ///
  /// In en, this message translates to:
  /// **'Only send a private message if your issue involves information that you can\'t share in public. We may not be able to reply to every message.'**
  String get supportGatePrivate;

  /// No description provided for @supportGateManageSubscription.
  ///
  /// In en, this message translates to:
  /// **'Manage subscription'**
  String get supportGateManageSubscription;

  /// No description provided for @supportGateContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue to private messages'**
  String get supportGateContinue;

  /// No description provided for @supportYourDetails.
  ///
  /// In en, this message translates to:
  /// **'Your details'**
  String get supportYourDetails;

  /// No description provided for @supportFirstName.
  ///
  /// In en, this message translates to:
  /// **'First name'**
  String get supportFirstName;

  /// No description provided for @supportLastName.
  ///
  /// In en, this message translates to:
  /// **'Last name'**
  String get supportLastName;

  /// No description provided for @supportEnableEmails.
  ///
  /// In en, this message translates to:
  /// **'Email me when you reply'**
  String get supportEnableEmails;

  /// No description provided for @supportSaveDetails.
  ///
  /// In en, this message translates to:
  /// **'Update details'**
  String get supportSaveDetails;

  /// No description provided for @supportMessages.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get supportMessages;

  /// No description provided for @supportMessagesExplainer.
  ///
  /// In en, this message translates to:
  /// **'You can send the Kee Vault team a secure private message here. We may not be able to respond to all messages but will try to do so for anything that we decide could not reasonably be addressed on the community forum. If we reply you will see the message here, and receive an email notification if you have enabled it.'**
  String get supportMessagesExplainer;

  /// No description provided for @supportNoMessagesYet.
  ///
  /// In en, this message translates to:
  /// **'You haven\'t sent us any messages yet.'**
  String get supportNoMessagesYet;

  /// No description provided for @supportNewMessage.
  ///
  /// In en, this message translates to:
  /// **'New message'**
  String get supportNewMessage;

  /// No description provided for @supportSendMessage.
  ///
  /// In en, this message translates to:
  /// **'Send message'**
  String get supportSendMessage;

  /// No description provided for @supportSenderMe.
  ///
  /// In en, this message translates to:
  /// **'Me'**
  String get supportSenderMe;

  /// No description provided for @supportSenderTeam.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault Support'**
  String get supportSenderTeam;

  /// No description provided for @supportMessageUnavailable.
  ///
  /// In en, this message translates to:
  /// **'There\'s a message here but we can\'t display it right now. Please use the community forum for assistance.'**
  String get supportMessageUnavailable;

  /// No description provided for @supportCommsError.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again in a moment, check your emails for confirmation if applicable, or ask for help on the community forum.'**
  String get supportCommsError;

  /// No description provided for @supportLoadError.
  ///
  /// In en, this message translates to:
  /// **'Sorry, we couldn\'t load your messages. Please try again later or use the community forum.'**
  String get supportLoadError;

  /// No description provided for @supportAccountCreatedTitle.
  ///
  /// In en, this message translates to:
  /// **'Message sent'**
  String get supportAccountCreatedTitle;

  /// No description provided for @supportDetailsSaved.
  ///
  /// In en, this message translates to:
  /// **'Your details have been saved.'**
  String get supportDetailsSaved;

  /// No description provided for @kv1RecoveryInProgress.
  ///
  /// In en, this message translates to:
  /// **'Recovering changes from the previous version of Kee Vault...'**
  String get kv1RecoveryInProgress;

  /// No description provided for @kv1RecoveredChanges.
  ///
  /// In en, this message translates to:
  /// **'Recovered changes from the previous version of Kee Vault'**
  String get kv1RecoveredChanges;

  /// No description provided for @kv1RecoveryPasswordRequired.
  ///
  /// In en, this message translates to:
  /// **'Some changes you made in the previous version of Kee Vault were never uploaded. Your password has changed since then, so enter the password you used at the time to recover them.'**
  String get kv1RecoveryPasswordRequired;

  /// No description provided for @kv1RecoveryEnterOldPassword.
  ///
  /// In en, this message translates to:
  /// **'Enter old password'**
  String get kv1RecoveryEnterOldPassword;

  /// No description provided for @kv1RecoveryWrongPassword.
  ///
  /// In en, this message translates to:
  /// **'That password did not open the saved changes. Please try again.'**
  String get kv1RecoveryWrongPassword;

  /// No description provided for @kv1RecoveryRecover.
  ///
  /// In en, this message translates to:
  /// **'Recover'**
  String get kv1RecoveryRecover;

  /// No description provided for @kv1RecoveryDownloadFile.
  ///
  /// In en, this message translates to:
  /// **'Download file'**
  String get kv1RecoveryDownloadFile;

  /// No description provided for @kv1RecoverySkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get kv1RecoverySkip;

  /// No description provided for @kv1RecoveryUnmergeable.
  ///
  /// In en, this message translates to:
  /// **'Some changes you made in the previous version of Kee Vault were never uploaded and could not be merged into your vault. You can download them as a file and open it with any KeePass compatible app, using the password you had at the time.'**
  String get kv1RecoveryUnmergeable;

  /// No description provided for @kv1WelcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault has been updated'**
  String get kv1WelcomeTitle;

  /// No description provided for @kv1WelcomeSameAccount.
  ///
  /// In en, this message translates to:
  /// **'It is the same account, the same password and the same vault, and the Kee browser extension works as before.'**
  String get kv1WelcomeSameAccount;

  /// No description provided for @kv1WelcomeMenuWide.
  ///
  /// In en, this message translates to:
  /// **'Settings, import and export, the password generator, help and sign out are now in the main menu, the button at the top left.'**
  String get kv1WelcomeMenuWide;

  /// No description provided for @kv1WelcomeMenuCompact.
  ///
  /// In en, this message translates to:
  /// **'Settings, import and export, the password generator, help and sign out are now in the main menu, the button at the bottom left.'**
  String get kv1WelcomeMenuCompact;

  /// No description provided for @vaultSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'{name} settings'**
  String vaultSettingsTitle(Object name);

  /// No description provided for @vaultSettingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Settings saved inside this vault, shared by all your devices'**
  String get vaultSettingsSubtitle;

  /// No description provided for @vaultSettingsSectionVault.
  ///
  /// In en, this message translates to:
  /// **'Vault'**
  String get vaultSettingsSectionVault;

  /// No description provided for @vaultSettingsName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get vaultSettingsName;

  /// No description provided for @vaultSettingsDefaultUserName.
  ///
  /// In en, this message translates to:
  /// **'Default username or email'**
  String get vaultSettingsDefaultUserName;

  /// No description provided for @vaultSettingsDefaultUserNameHelper.
  ///
  /// In en, this message translates to:
  /// **'Pre-filled into the username of new entries'**
  String get vaultSettingsDefaultUserNameHelper;

  /// No description provided for @vaultSettingsSectionHistory.
  ///
  /// In en, this message translates to:
  /// **'Deleted items and history'**
  String get vaultSettingsSectionHistory;

  /// No description provided for @vaultSettingsUseBin.
  ///
  /// In en, this message translates to:
  /// **'Use the bin'**
  String get vaultSettingsUseBin;

  /// No description provided for @vaultSettingsBinOffNote.
  ///
  /// In en, this message translates to:
  /// **'Deleted entries and groups are removed permanently'**
  String get vaultSettingsBinOffNote;

  /// No description provided for @vaultSettingsHistoryMaxItems.
  ///
  /// In en, this message translates to:
  /// **'Maximum history items per entry'**
  String get vaultSettingsHistoryMaxItems;

  /// No description provided for @vaultSettingsHistoryMaxSize.
  ///
  /// In en, this message translates to:
  /// **'Maximum history size per entry (KB)'**
  String get vaultSettingsHistoryMaxSize;

  /// No description provided for @vaultSettingsSectionMatching.
  ///
  /// In en, this message translates to:
  /// **'Matching websites and apps'**
  String get vaultSettingsSectionMatching;

  /// No description provided for @defaultForNewEntries.
  ///
  /// In en, this message translates to:
  /// **'Default for new entries'**
  String get defaultForNewEntries;

  /// No description provided for @vaultSettingsOverrides.
  ///
  /// In en, this message translates to:
  /// **'Overrides for web pages on certain domains'**
  String get vaultSettingsOverrides;

  /// No description provided for @vaultSettingsOverridesExplainer.
  ///
  /// In en, this message translates to:
  /// **'Pages on these domains use the minimum accuracy chosen here instead of the one set on each entry.'**
  String get vaultSettingsOverridesExplainer;

  /// No description provided for @vaultSettingsOverridesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No overrides'**
  String get vaultSettingsOverridesEmpty;

  /// No description provided for @vaultSettingsAddOverrideDomain.
  ///
  /// In en, this message translates to:
  /// **'Domain or web address'**
  String get vaultSettingsAddOverrideDomain;

  /// No description provided for @vaultSettingsOverrideInvalidDomain.
  ///
  /// In en, this message translates to:
  /// **'Enter a website address that has a registrable domain, such as example.com'**
  String get vaultSettingsOverrideInvalidDomain;

  /// No description provided for @vaultSettingsOverrideDuplicate.
  ///
  /// In en, this message translates to:
  /// **'{domain} is already in the list'**
  String vaultSettingsOverrideDuplicate(Object domain);

  /// No description provided for @vaultSettingsRemoveOverride.
  ///
  /// In en, this message translates to:
  /// **'Remove override for {domain}'**
  String vaultSettingsRemoveOverride(Object domain);

  /// No description provided for @vaultSettingsSectionPlaceholders.
  ///
  /// In en, this message translates to:
  /// **'Placeholders'**
  String get vaultSettingsSectionPlaceholders;

  /// No description provided for @vaultSettingsPlaceholdersSwitch.
  ///
  /// In en, this message translates to:
  /// **'Enable placeholder resolution for all fields of all entries by default (NOT recommended)'**
  String get vaultSettingsPlaceholdersSwitch;

  /// No description provided for @vaultSettingsPlaceholdersWarning.
  ///
  /// In en, this message translates to:
  /// **'Enabling placeholder support in the browser extension can increase the risk of information from your vault or computer being collected by malicious or compromised websites.'**
  String get vaultSettingsPlaceholdersWarning;

  /// No description provided for @vaultSettingsPlaceholdersMoreInfo.
  ///
  /// In en, this message translates to:
  /// **'More information'**
  String get vaultSettingsPlaceholdersMoreInfo;

  /// No description provided for @vaultSettingsSectionBoost.
  ///
  /// In en, this message translates to:
  /// **'Password security boost'**
  String get vaultSettingsSectionBoost;

  /// No description provided for @vaultSettingsBoostExplanation.
  ///
  /// In en, this message translates to:
  /// **'If an attacker obtains your encrypted vault data, such as through any offline copy you choose to make, there is a risk that they will be able to access your passwords by rapidly trying billions of possible master passwords. All vaults contain built-in protection against this risk but the level of this protection can be adjusted with this setting. Higher boosts will make opening and saving your vault take longer, especially on low-powered devices like smart phones.'**
  String get vaultSettingsBoostExplanation;

  /// No description provided for @vaultSettingsBoostAutoExplanation.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault adjusts the setting automatically when you create or change your master password, based upon how secure the password is. To ensure that in the unlikely event of a large-scale automated attack upon multiple vaults the attackers can not gain information to make their task easier, the security boost setting has been partially determined by random chance. For this reason, changes to the strength of your master password will not always result in a corresponding change to this setting.'**
  String get vaultSettingsBoostAutoExplanation;

  /// No description provided for @vaultSettingsBoostLevel.
  ///
  /// In en, this message translates to:
  /// **'Security boost'**
  String get vaultSettingsBoostLevel;

  /// No description provided for @vaultSettingsBoostVeryHigh.
  ///
  /// In en, this message translates to:
  /// **'Very high'**
  String get vaultSettingsBoostVeryHigh;

  /// No description provided for @vaultSettingsBoostHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get vaultSettingsBoostHigh;

  /// No description provided for @vaultSettingsBoostMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get vaultSettingsBoostMedium;

  /// No description provided for @vaultSettingsBoostLow.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get vaultSettingsBoostLow;

  /// No description provided for @vaultSettingsBoostVeryLow.
  ///
  /// In en, this message translates to:
  /// **'Very low'**
  String get vaultSettingsBoostVeryLow;

  /// No description provided for @vaultSettingsBoostCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get vaultSettingsBoostCustom;

  /// No description provided for @vaultSettingsBoostParams.
  ///
  /// In en, this message translates to:
  /// **'Argon2: {iterations, plural, =1{1 iteration} other{{iterations} iterations}}, {memory} MiB of memory, parallelism {parallelism}'**
  String vaultSettingsBoostParams(num iterations, Object memory, Object parallelism);

  /// No description provided for @vaultSettingsBoostIterations.
  ///
  /// In en, this message translates to:
  /// **'Iterations'**
  String get vaultSettingsBoostIterations;

  /// No description provided for @vaultSettingsBoostMemory.
  ///
  /// In en, this message translates to:
  /// **'Memory (MiB)'**
  String get vaultSettingsBoostMemory;

  /// No description provided for @vaultSettingsBoostParallelism.
  ///
  /// In en, this message translates to:
  /// **'Parallelism'**
  String get vaultSettingsBoostParallelism;

  /// No description provided for @vaultSettingsBoostCustomWarning.
  ///
  /// In en, this message translates to:
  /// **'These values are stronger than the Very high level. Opening and saving your vault will be slow, and may fail on some devices.'**
  String get vaultSettingsBoostCustomWarning;

  /// No description provided for @vaultSettingsBoostAes.
  ///
  /// In en, this message translates to:
  /// **'This vault uses the older AES key derivation function ({rounds} rounds). Choose a level below to switch to Argon2, which protects your passwords better. All your devices and the Kee browser extension work with it.'**
  String vaultSettingsBoostAes(Object rounds);

  /// No description provided for @vaultSettingsBoostAesUnknownRounds.
  ///
  /// In en, this message translates to:
  /// **'This vault uses the older AES key derivation function. Choose a level below to switch to Argon2, which protects your passwords better. All your devices and the Kee browser extension work with it.'**
  String get vaultSettingsBoostAesUnknownRounds;

  /// No description provided for @vaultSettingsBoostOther.
  ///
  /// In en, this message translates to:
  /// **'This vault uses a key derivation function that cannot be changed here.'**
  String get vaultSettingsBoostOther;

  /// No description provided for @vaultSettingsBoostKeepAes.
  ///
  /// In en, this message translates to:
  /// **'Not changed (AES)'**
  String get vaultSettingsBoostKeepAes;

  /// No description provided for @vaultSettingsSectionRelated.
  ///
  /// In en, this message translates to:
  /// **'Related'**
  String get vaultSettingsSectionRelated;

  /// No description provided for @vaultSettingsUnsavedTitle.
  ///
  /// In en, this message translates to:
  /// **'Save your changes?'**
  String get vaultSettingsUnsavedTitle;

  /// No description provided for @vaultSettingsUnsavedBody.
  ///
  /// In en, this message translates to:
  /// **'You have changed settings of this vault but have not saved them.'**
  String get vaultSettingsUnsavedBody;

  /// No description provided for @vaultSettingsSaved.
  ///
  /// In en, this message translates to:
  /// **'Vault settings saved'**
  String get vaultSettingsSaved;

  /// No description provided for @vaultSettingsSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'The settings could not be saved. Details: {error}'**
  String vaultSettingsSaveFailed(Object error);

  /// No description provided for @vaultSettingsBusy.
  ///
  /// In en, this message translates to:
  /// **'Please wait a moment until the vault has finished saving or syncing, then try again.'**
  String get vaultSettingsBusy;

  /// No description provided for @vaultSettingsDisabledNoVault.
  ///
  /// In en, this message translates to:
  /// **'Open your vault to change its settings'**
  String get vaultSettingsDisabledNoVault;

  /// No description provided for @vaultSettingsSectionGenerator.
  ///
  /// In en, this message translates to:
  /// **'Password generator'**
  String get vaultSettingsSectionGenerator;

  /// No description provided for @vaultSettingsBackupGeneratedPasswords.
  ///
  /// In en, this message translates to:
  /// **'Backup generated passwords'**
  String get vaultSettingsBackupGeneratedPasswords;

  /// No description provided for @vaultSettingsBackupGeneratedPasswordsExplainer.
  ///
  /// In en, this message translates to:
  /// **'When you use a new password, by copying it from the password generator or with the Kee browser extension, a copy is kept in the \"Generated password backups\" group in case you can\'t save the entry it was for. The backups are hidden from Kee and from autofill. Passwords generated while you edit an entry are not backed up.'**
  String get vaultSettingsBackupGeneratedPasswordsExplainer;

  /// No description provided for @generatedPasswordBackupFailed.
  ///
  /// In en, this message translates to:
  /// **'The password was copied but its backup could not be saved in your vault yet.'**
  String get generatedPasswordBackupFailed;

  /// No description provided for @sshAgentGroup.
  ///
  /// In en, this message translates to:
  /// **'SSH agent'**
  String get sshAgentGroup;

  /// No description provided for @sshAgentEnableTitle.
  ///
  /// In en, this message translates to:
  /// **'Serve SSH keys from Kee Vault'**
  String get sshAgentEnableTitle;

  /// No description provided for @sshAgentEnableDescription.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault answers SSH clients with the keys in the unlocked vault. Private keys are only kept in memory while the vault is unlocked.'**
  String get sshAgentEnableDescription;

  /// No description provided for @sshAgentStatusStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting the SSH agent.'**
  String get sshAgentStatusStarting;

  /// No description provided for @sshAgentStatusOff.
  ///
  /// In en, this message translates to:
  /// **'The SSH agent is off.'**
  String get sshAgentStatusOff;

  /// No description provided for @sshAgentStatusUnsupported.
  ///
  /// In en, this message translates to:
  /// **'The SSH agent is not available on this platform.'**
  String get sshAgentStatusUnsupported;

  /// No description provided for @sshAgentStatusRunning.
  ///
  /// In en, this message translates to:
  /// **'Listening on {path}.'**
  String sshAgentStatusRunning(Object path);

  /// No description provided for @sshAgentStatusConflict.
  ///
  /// In en, this message translates to:
  /// **'Another SSH agent is already using {path}. Kee Vault left it alone. Choose another socket path below.'**
  String sshAgentStatusConflict(Object path);

  /// No description provided for @sshAgentStatusPathTooLong.
  ///
  /// In en, this message translates to:
  /// **'The socket path is too long for this system. Choose a shorter one below.'**
  String get sshAgentStatusPathTooLong;

  /// No description provided for @sshAgentStatusNotASocket.
  ///
  /// In en, this message translates to:
  /// **'Another file is at the socket path. Kee Vault left it alone. Choose another path below.'**
  String get sshAgentStatusNotASocket;

  /// No description provided for @sshAgentStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'The SSH agent could not start.'**
  String get sshAgentStatusFailed;

  /// No description provided for @sshAgentSocketPathTitle.
  ///
  /// In en, this message translates to:
  /// **'Socket path'**
  String get sshAgentSocketPathTitle;

  /// No description provided for @sshAgentSocketPathHelper.
  ///
  /// In en, this message translates to:
  /// **'Leave empty for the default path. Otherwise enter an absolute path.'**
  String get sshAgentSocketPathHelper;

  /// No description provided for @sshAgentSocketPathInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter an absolute path, or leave it empty.'**
  String get sshAgentSocketPathInvalid;

  /// No description provided for @sshAgentSocketPathLabel.
  ///
  /// In en, this message translates to:
  /// **'Socket'**
  String get sshAgentSocketPathLabel;

  /// No description provided for @sshAgentCopyPath.
  ///
  /// In en, this message translates to:
  /// **'Copy the socket path'**
  String get sshAgentCopyPath;

  /// No description provided for @sshAgentSnippetsTitle.
  ///
  /// In en, this message translates to:
  /// **'Point SSH at Kee Vault'**
  String get sshAgentSnippetsTitle;

  /// No description provided for @sshAgentSnippetsIntro.
  ///
  /// In en, this message translates to:
  /// **'Copy one of these into your SSH configuration or shell startup file. Each one uses the socket path above.'**
  String get sshAgentSnippetsIntro;

  /// No description provided for @sshAgentSnippetAllHostsTitle.
  ///
  /// In en, this message translates to:
  /// **'All hosts (~/.ssh/config)'**
  String get sshAgentSnippetAllHostsTitle;

  /// No description provided for @sshAgentSnippetAllHostsIntro.
  ///
  /// In en, this message translates to:
  /// **'Makes every SSH connection use Kee Vault.'**
  String get sshAgentSnippetAllHostsIntro;

  /// No description provided for @sshAgentSnippetHostTitle.
  ///
  /// In en, this message translates to:
  /// **'One host (~/.ssh/config)'**
  String get sshAgentSnippetHostTitle;

  /// No description provided for @sshAgentSnippetHostIntro.
  ///
  /// In en, this message translates to:
  /// **'Replace example.com with the host name. Use this to limit Kee Vault to some hosts.'**
  String get sshAgentSnippetHostIntro;

  /// No description provided for @sshAgentSnippetShellTitle.
  ///
  /// In en, this message translates to:
  /// **'Git and other programs (shell startup file)'**
  String get sshAgentSnippetShellTitle;

  /// No description provided for @sshAgentSnippetShellIntro.
  ///
  /// In en, this message translates to:
  /// **'Git signing ignores IdentityAgent and needs SSH_AUTH_SOCK. Add this line to your shell startup file.'**
  String get sshAgentSnippetShellIntro;

  /// No description provided for @sshAgentCopySnippet.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get sshAgentCopySnippet;

  /// No description provided for @sshAgentCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied.'**
  String get sshAgentCopied;

  /// No description provided for @sshAgentListWhileLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Listing keys while the vault is locked'**
  String get sshAgentListWhileLockedTitle;

  /// No description provided for @sshAgentListEmpty.
  ///
  /// In en, this message translates to:
  /// **'Answer with no keys'**
  String get sshAgentListEmpty;

  /// No description provided for @sshAgentListPromptUnlock.
  ///
  /// In en, this message translates to:
  /// **'Ask to unlock first'**
  String get sshAgentListPromptUnlock;

  /// No description provided for @sshAgentApprovalTitle.
  ///
  /// In en, this message translates to:
  /// **'Approving key use by default'**
  String get sshAgentApprovalTitle;

  /// No description provided for @sshAgentApprovalEachDevice.
  ///
  /// In en, this message translates to:
  /// **'Each device decides (set in that device\'s settings)'**
  String get sshAgentApprovalEachDevice;

  /// No description provided for @sshAgentApprovalAskEveryTime.
  ///
  /// In en, this message translates to:
  /// **'Ask every time'**
  String get sshAgentApprovalAskEveryTime;

  /// No description provided for @sshAgentApprovalRemember.
  ///
  /// In en, this message translates to:
  /// **'Ask once, remember until the vault locks'**
  String get sshAgentApprovalRemember;

  /// No description provided for @sshAgentApprovalNever.
  ///
  /// In en, this message translates to:
  /// **'Never ask'**
  String get sshAgentApprovalNever;

  /// No description provided for @sshAgentApprovalNeverWarning.
  ///
  /// In en, this message translates to:
  /// **'Never ask lets every program that can reach the socket use your keys without a prompt. Access is then only restricted by file permissions. Forwarded and unrecognised requests still ask.'**
  String get sshAgentApprovalNeverWarning;

  /// No description provided for @sshAgentCloseHidesTitle.
  ///
  /// In en, this message translates to:
  /// **'Closing the window keeps the agent running'**
  String get sshAgentCloseHidesTitle;

  /// No description provided for @sshAgentCloseHidesDescription.
  ///
  /// In en, this message translates to:
  /// **'Closing the window saves, locks the vault, clears the clipboard and hides Kee Vault, so the agent stays available. Turn this off to quit instead.'**
  String get sshAgentCloseHidesDescription;

  /// No description provided for @sshAgentVaultSection.
  ///
  /// In en, this message translates to:
  /// **'SSH agent'**
  String get sshAgentVaultSection;

  /// No description provided for @sshAgentAlwaysConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Require confirmation for every SSH key use'**
  String get sshAgentAlwaysConfirmTitle;

  /// No description provided for @sshAgentAlwaysConfirmExplainer.
  ///
  /// In en, this message translates to:
  /// **'Every use of a key asks first, whatever the key\'s own approval setting says.'**
  String get sshAgentAlwaysConfirmExplainer;

  /// No description provided for @sshAgentDefaultApprovalTitle.
  ///
  /// In en, this message translates to:
  /// **'Default SSH approval'**
  String get sshAgentDefaultApprovalTitle;

  /// No description provided for @sshAgentDefaultApprovalExplainer.
  ///
  /// In en, this message translates to:
  /// **'Used for keys whose entry does not choose an approval mode. Applies to every device that opens this vault.'**
  String get sshAgentDefaultApprovalExplainer;

  /// No description provided for @sshAgentApprovalDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Use an SSH key?'**
  String get sshAgentApprovalDialogTitle;

  /// No description provided for @sshAgentApprovalEntry.
  ///
  /// In en, this message translates to:
  /// **'Entry: {title}'**
  String sshAgentApprovalEntry(Object title);

  /// No description provided for @sshAgentApprovalGroup.
  ///
  /// In en, this message translates to:
  /// **'Group: {group}'**
  String sshAgentApprovalGroup(Object group);

  /// No description provided for @sshAgentApprovalKey.
  ///
  /// In en, this message translates to:
  /// **'Key: {keyType}, fingerprint {fingerprint}'**
  String sshAgentApprovalKey(Object keyType, Object fingerprint);

  /// No description provided for @sshAgentApprovalProgram.
  ///
  /// In en, this message translates to:
  /// **'Program: {program}'**
  String sshAgentApprovalProgram(Object program);

  /// No description provided for @sshAgentApprovalProgramWithPid.
  ///
  /// In en, this message translates to:
  /// **'Program: {program} (process {pid})'**
  String sshAgentApprovalProgramWithPid(Object program, Object pid);

  /// No description provided for @sshAgentApprovalUnknownProgram.
  ///
  /// In en, this message translates to:
  /// **'Unknown program. Kee Vault cannot tell which program is asking.'**
  String get sshAgentApprovalUnknownProgram;

  /// No description provided for @sshAgentApprovalUnverified.
  ///
  /// In en, this message translates to:
  /// **'Unverified: the system did not confirm which program this is, so the name is only a hint.'**
  String get sshAgentApprovalUnverified;

  /// No description provided for @sshAgentApprovalParents.
  ///
  /// In en, this message translates to:
  /// **'Started by: {chain}'**
  String sshAgentApprovalParents(Object chain);

  /// No description provided for @sshAgentApprovalUserAuth.
  ///
  /// In en, this message translates to:
  /// **'SSH login as user {user}.'**
  String sshAgentApprovalUserAuth(Object user);

  /// No description provided for @sshAgentApprovalToHost.
  ///
  /// In en, this message translates to:
  /// **'To host {fingerprint}.'**
  String sshAgentApprovalToHost(Object fingerprint);

  /// No description provided for @sshAgentApprovalForwarded.
  ///
  /// In en, this message translates to:
  /// **'Forwarded via host {fingerprint}. Only allow this if you trust that host.'**
  String sshAgentApprovalForwarded(Object fingerprint);

  /// No description provided for @sshAgentApprovalForwardedUnknownHost.
  ///
  /// In en, this message translates to:
  /// **'Forwarded through another host. Only allow this if you trust that host.'**
  String get sshAgentApprovalForwardedUnknownHost;

  /// No description provided for @sshAgentApprovalSignNamespace.
  ///
  /// In en, this message translates to:
  /// **'Sign data in namespace {namespace}.'**
  String sshAgentApprovalSignNamespace(Object namespace);

  /// No description provided for @sshAgentApprovalNamespaceGit.
  ///
  /// In en, this message translates to:
  /// **'Namespace git: a Git commit, tag or other object is being signed.'**
  String get sshAgentApprovalNamespaceGit;

  /// No description provided for @sshAgentApprovalNamespaceFile.
  ///
  /// In en, this message translates to:
  /// **'Namespace file: ssh-keygen is signing a file.'**
  String get sshAgentApprovalNamespaceFile;

  /// No description provided for @sshAgentApprovalOtherPayload.
  ///
  /// In en, this message translates to:
  /// **'This is neither a login nor a signature the agent recognises. Only allow it if you know what it is for.'**
  String get sshAgentApprovalOtherPayload;

  /// No description provided for @sshAgentApprovalDeny.
  ///
  /// In en, this message translates to:
  /// **'Deny'**
  String get sshAgentApprovalDeny;

  /// No description provided for @sshAgentApprovalAllowOnce.
  ///
  /// In en, this message translates to:
  /// **'Allow once'**
  String get sshAgentApprovalAllowOnce;

  /// No description provided for @sshAgentApprovalAllowRemember.
  ///
  /// In en, this message translates to:
  /// **'Allow until the vault locks'**
  String get sshAgentApprovalAllowRemember;

  /// No description provided for @sshAgentUnlockBanner.
  ///
  /// In en, this message translates to:
  /// **'An SSH client wants to use a key. Unlock Kee Vault.'**
  String get sshAgentUnlockBanner;

  /// No description provided for @sshAgentUnlockAction.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get sshAgentUnlockAction;

  /// No description provided for @sshAgentConflictBody.
  ///
  /// In en, this message translates to:
  /// **'Another SSH agent or program is already using {path}. Kee Vault did not change it. Close that agent, or choose another socket path in Settings.'**
  String sshAgentConflictBody(Object path);

  /// No description provided for @sshAgentKeyNeedsPassphrase.
  ///
  /// In en, this message translates to:
  /// **'The SSH key in \"{title}\" is protected by a passphrase. Put the passphrase in the entry\'s Password field.'**
  String sshAgentKeyNeedsPassphrase(Object title);

  /// No description provided for @sshAgentKeyWrongPassphrase.
  ///
  /// In en, this message translates to:
  /// **'The passphrase in the Password field of \"{title}\" does not open its SSH key. Correct it to use the key.'**
  String sshAgentKeyWrongPassphrase(Object title);

  /// No description provided for @sshAgentEntryTitle.
  ///
  /// In en, this message translates to:
  /// **'SSH key'**
  String get sshAgentEntryTitle;

  /// No description provided for @sshAgentEntryExplainer.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault can use a private key stored in this entry\'s attachments as an SSH key, as KeeAgent and KeePassXC do. The key stays in the vault and is only used while the vault is unlocked.'**
  String get sshAgentEntryExplainer;

  /// No description provided for @sshAgentEntryNoKey.
  ///
  /// In en, this message translates to:
  /// **'This entry does not hold an SSH key.'**
  String get sshAgentEntryNoKey;

  /// No description provided for @sshAgentEntryUnreadable.
  ///
  /// In en, this message translates to:
  /// **'The KeeAgent settings attachment of this entry cannot be read. Choosing a key replaces it.'**
  String get sshAgentEntryUnreadable;

  /// No description provided for @sshAgentEntryUseKey.
  ///
  /// In en, this message translates to:
  /// **'Use an SSH key with this entry'**
  String get sshAgentEntryUseKey;

  /// No description provided for @sshAgentEntryChooseTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose the SSH key'**
  String get sshAgentEntryChooseTitle;

  /// No description provided for @sshAgentEntryChooseExisting.
  ///
  /// In en, this message translates to:
  /// **'An attachment of this entry'**
  String get sshAgentEntryChooseExisting;

  /// No description provided for @sshAgentEntryUseAttachment.
  ///
  /// In en, this message translates to:
  /// **'Use this attachment'**
  String get sshAgentEntryUseAttachment;

  /// No description provided for @sshAgentEntryAttachKeyFile.
  ///
  /// In en, this message translates to:
  /// **'Attach a key file'**
  String get sshAgentEntryAttachKeyFile;

  /// No description provided for @sshAgentEntryNoCandidates.
  ///
  /// In en, this message translates to:
  /// **'No attachment of this entry holds a private key. Attach a key file instead.'**
  String get sshAgentEntryNoCandidates;

  /// No description provided for @sshAgentEntryKeyAttachment.
  ///
  /// In en, this message translates to:
  /// **'Key attachment'**
  String get sshAgentEntryKeyAttachment;

  /// No description provided for @sshAgentEntryKeyMissing.
  ///
  /// In en, this message translates to:
  /// **'The attachment this key uses is not in this entry. Choose another.'**
  String get sshAgentEntryKeyMissing;

  /// No description provided for @sshAgentEntryReading.
  ///
  /// In en, this message translates to:
  /// **'Reading the key.'**
  String get sshAgentEntryReading;

  /// No description provided for @sshAgentEntryType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get sshAgentEntryType;

  /// No description provided for @sshAgentEntryFingerprint.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint (SHA-256)'**
  String get sshAgentEntryFingerprint;

  /// No description provided for @sshAgentEntryComment.
  ///
  /// In en, this message translates to:
  /// **'Comment'**
  String get sshAgentEntryComment;

  /// No description provided for @sshAgentEntryUsesPassword.
  ///
  /// In en, this message translates to:
  /// **'Uses this entry\'s password as the passphrase.'**
  String get sshAgentEntryUsesPassword;

  /// No description provided for @sshAgentEntryNeedsPassphrase.
  ///
  /// In en, this message translates to:
  /// **'The key is encrypted. Put its passphrase in this entry\'s Password field to use it.'**
  String get sshAgentEntryNeedsPassphrase;

  /// No description provided for @sshAgentEntryWrongPassphrase.
  ///
  /// In en, this message translates to:
  /// **'The passphrase in this entry\'s Password field does not open this key.'**
  String get sshAgentEntryWrongPassphrase;

  /// No description provided for @sshAgentEntryUnsupportedType.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault cannot use this kind of key ({type}).'**
  String sshAgentEntryUnsupportedType(Object type);

  /// No description provided for @sshAgentEntryUnsupportedFormat.
  ///
  /// In en, this message translates to:
  /// **'This key file format is not supported.'**
  String get sshAgentEntryUnsupportedFormat;

  /// No description provided for @sshAgentEntryInvalidKey.
  ///
  /// In en, this message translates to:
  /// **'This attachment is not a readable SSH private key.'**
  String get sshAgentEntryInvalidKey;

  /// No description provided for @sshAgentEntryAllowUse.
  ///
  /// In en, this message translates to:
  /// **'Allow the SSH agent to use this key'**
  String get sshAgentEntryAllowUse;

  /// No description provided for @sshAgentEntryOfferAutomatically.
  ///
  /// In en, this message translates to:
  /// **'Offer automatically'**
  String get sshAgentEntryOfferAutomatically;

  /// No description provided for @sshAgentEntryOfferAutomaticallyHint.
  ///
  /// In en, this message translates to:
  /// **'Offer the key to the agent when the vault opens.'**
  String get sshAgentEntryOfferAutomaticallyHint;

  /// No description provided for @sshAgentEntryAlwaysAsk.
  ///
  /// In en, this message translates to:
  /// **'Always ask before use'**
  String get sshAgentEntryAlwaysAsk;

  /// No description provided for @sshAgentEntryUseFor.
  ///
  /// In en, this message translates to:
  /// **'Use for'**
  String get sshAgentEntryUseFor;

  /// No description provided for @sshAgentEntryUseForAuth.
  ///
  /// In en, this message translates to:
  /// **'SSH logins'**
  String get sshAgentEntryUseForAuth;

  /// No description provided for @sshAgentEntryUseForSign.
  ///
  /// In en, this message translates to:
  /// **'Signing (git and ssh-keygen -Y)'**
  String get sshAgentEntryUseForSign;

  /// No description provided for @sshAgentEntryUseForBoth.
  ///
  /// In en, this message translates to:
  /// **'SSH logins and signing'**
  String get sshAgentEntryUseForBoth;

  /// No description provided for @sshAgentEntryAllowForwarded.
  ///
  /// In en, this message translates to:
  /// **'Allow forwarded use'**
  String get sshAgentEntryAllowForwarded;

  /// No description provided for @sshAgentEntryConstraints.
  ///
  /// In en, this message translates to:
  /// **'{count} destination constraints apply. Edit them in KeeAgent: KeePassXC drops them when it edits the entry.'**
  String sshAgentEntryConstraints(Object count);

  /// No description provided for @sshAgentEntryCopyPublicKey.
  ///
  /// In en, this message translates to:
  /// **'Copy public key'**
  String get sshAgentEntryCopyPublicKey;

  /// No description provided for @sshAgentEntryStopUsing.
  ///
  /// In en, this message translates to:
  /// **'Stop using as SSH key'**
  String get sshAgentEntryStopUsing;

  /// No description provided for @sshAgentEntryGenerate.
  ///
  /// In en, this message translates to:
  /// **'Generate a new key'**
  String get sshAgentEntryGenerate;

  /// No description provided for @sshAgentEntryImportKey.
  ///
  /// In en, this message translates to:
  /// **'Import a key file'**
  String get sshAgentEntryImportKey;

  /// No description provided for @sshAgentEntrySavePublicKey.
  ///
  /// In en, this message translates to:
  /// **'Save public key'**
  String get sshAgentEntrySavePublicKey;

  /// No description provided for @sshAgentEntryExportPrivateKey.
  ///
  /// In en, this message translates to:
  /// **'Export private key'**
  String get sshAgentEntryExportPrivateKey;

  /// No description provided for @sshAgentEntryExportUnencrypted.
  ///
  /// In en, this message translates to:
  /// **'Export without a passphrase'**
  String get sshAgentEntryExportUnencrypted;

  /// No description provided for @sshAgentKeyGenerateTitle.
  ///
  /// In en, this message translates to:
  /// **'Generate a new SSH key'**
  String get sshAgentKeyGenerateTitle;

  /// No description provided for @sshAgentKeyTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Key type'**
  String get sshAgentKeyTypeLabel;

  /// No description provided for @sshAgentKeyTypeEd25519.
  ///
  /// In en, this message translates to:
  /// **'Ed25519 (recommended)'**
  String get sshAgentKeyTypeEd25519;

  /// No description provided for @sshAgentKeyTypeRsa3072.
  ///
  /// In en, this message translates to:
  /// **'RSA 3072'**
  String get sshAgentKeyTypeRsa3072;

  /// No description provided for @sshAgentKeyTypeRsa4096.
  ///
  /// In en, this message translates to:
  /// **'RSA 4096'**
  String get sshAgentKeyTypeRsa4096;

  /// No description provided for @sshAgentKeyTypeEcdsaP256.
  ///
  /// In en, this message translates to:
  /// **'ECDSA P-256'**
  String get sshAgentKeyTypeEcdsaP256;

  /// No description provided for @sshAgentKeyRsaSlow.
  ///
  /// In en, this message translates to:
  /// **'RSA keys take a few seconds to generate.'**
  String get sshAgentKeyRsaSlow;

  /// No description provided for @sshAgentKeyCommentLabel.
  ///
  /// In en, this message translates to:
  /// **'Comment'**
  String get sshAgentKeyCommentLabel;

  /// No description provided for @sshAgentKeyProtectTitle.
  ///
  /// In en, this message translates to:
  /// **'Protect the key with this entry\'s Password'**
  String get sshAgentKeyProtectTitle;

  /// No description provided for @sshAgentKeyProtectHint.
  ///
  /// In en, this message translates to:
  /// **'The private key is stored encrypted with the Password field. Programs ask for that password when they first use the key.'**
  String get sshAgentKeyProtectHint;

  /// No description provided for @sshAgentKeyUnprotectedWarning.
  ///
  /// In en, this message translates to:
  /// **'Without a passphrase, anyone who gets the key file can use the key. Keep this off unless you have a reason to need it.'**
  String get sshAgentKeyUnprotectedWarning;

  /// No description provided for @sshAgentKeyGenerating.
  ///
  /// In en, this message translates to:
  /// **'Generating the key. This can take a few seconds.'**
  String get sshAgentKeyGenerating;

  /// No description provided for @sshAgentKeyGenerateAction.
  ///
  /// In en, this message translates to:
  /// **'Generate'**
  String get sshAgentKeyGenerateAction;

  /// No description provided for @sshAgentKeyGenerateFailed.
  ///
  /// In en, this message translates to:
  /// **'The key could not be generated. Try again.'**
  String get sshAgentKeyGenerateFailed;

  /// No description provided for @sshAgentKeyPasswordEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'The Password field is empty'**
  String get sshAgentKeyPasswordEmptyTitle;

  /// No description provided for @sshAgentKeyPasswordEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'The key is protected with this entry\'s Password field, and that field is empty. Generate a password for it now, or store the key without a passphrase.'**
  String get sshAgentKeyPasswordEmptyBody;

  /// No description provided for @sshAgentKeyGeneratePassword.
  ///
  /// In en, this message translates to:
  /// **'Generate a password'**
  String get sshAgentKeyGeneratePassword;

  /// No description provided for @sshAgentKeyStoreUnencrypted.
  ///
  /// In en, this message translates to:
  /// **'Store without a passphrase'**
  String get sshAgentKeyStoreUnencrypted;

  /// No description provided for @sshAgentKeyPassphraseTitle.
  ///
  /// In en, this message translates to:
  /// **'Passphrase'**
  String get sshAgentKeyPassphraseTitle;

  /// No description provided for @sshAgentKeyPassphraseBody.
  ///
  /// In en, this message translates to:
  /// **'This key is protected by a passphrase. Enter it to read the key.'**
  String get sshAgentKeyPassphraseBody;

  /// No description provided for @sshAgentKeyPassphraseWrong.
  ///
  /// In en, this message translates to:
  /// **'That passphrase does not open this key. Try again.'**
  String get sshAgentKeyPassphraseWrong;

  /// No description provided for @sshAgentKeyPassphraseLabel.
  ///
  /// In en, this message translates to:
  /// **'Passphrase'**
  String get sshAgentKeyPassphraseLabel;

  /// No description provided for @sshAgentImportConvertTitle.
  ///
  /// In en, this message translates to:
  /// **'Import this key'**
  String get sshAgentImportConvertTitle;

  /// No description provided for @sshAgentImportConvertBody.
  ///
  /// In en, this message translates to:
  /// **'This key is not in OpenSSH format. KeePassXC, Strongbox and KeeAgent read OpenSSH keys, so Kee Vault can save an OpenSSH copy too.'**
  String get sshAgentImportConvertBody;

  /// No description provided for @sshAgentImportConvertOption.
  ///
  /// In en, this message translates to:
  /// **'Convert to OpenSSH for use in KeePassXC, Strongbox and KeeAgent'**
  String get sshAgentImportConvertOption;

  /// No description provided for @sshAgentImportConvertHint.
  ///
  /// In en, this message translates to:
  /// **'The OpenSSH copy is protected with this entry\'s Password. If the Password field is empty you can generate one or store it without a passphrase.'**
  String get sshAgentImportConvertHint;

  /// No description provided for @sshAgentImportKeepOriginal.
  ///
  /// In en, this message translates to:
  /// **'Keep the original file'**
  String get sshAgentImportKeepOriginal;

  /// No description provided for @sshAgentImportAction.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get sshAgentImportAction;

  /// No description provided for @sshAgentImportUnsupportedType.
  ///
  /// In en, this message translates to:
  /// **'This kind of key is not supported. Kee Vault cannot use a {type} key.'**
  String sshAgentImportUnsupportedType(Object type);

  /// No description provided for @sshAgentImportInvalid.
  ///
  /// In en, this message translates to:
  /// **'This file is not a private key that Kee Vault can read.'**
  String get sshAgentImportInvalid;

  /// No description provided for @sshAgentImportFailed.
  ///
  /// In en, this message translates to:
  /// **'The key could not be imported.'**
  String get sshAgentImportFailed;

  /// No description provided for @sshAgentExportPassphraseTitle.
  ///
  /// In en, this message translates to:
  /// **'Export private key'**
  String get sshAgentExportPassphraseTitle;

  /// No description provided for @sshAgentExportPassphraseBody.
  ///
  /// In en, this message translates to:
  /// **'The exported file is protected with this passphrase. Enter it twice to be sure.'**
  String get sshAgentExportPassphraseBody;

  /// No description provided for @sshAgentExportPassphraseLabel.
  ///
  /// In en, this message translates to:
  /// **'Passphrase'**
  String get sshAgentExportPassphraseLabel;

  /// No description provided for @sshAgentExportRepeatLabel.
  ///
  /// In en, this message translates to:
  /// **'Repeat passphrase'**
  String get sshAgentExportRepeatLabel;

  /// No description provided for @sshAgentExportMismatch.
  ///
  /// In en, this message translates to:
  /// **'The two passphrases do not match.'**
  String get sshAgentExportMismatch;

  /// No description provided for @sshAgentExportEmpty.
  ///
  /// In en, this message translates to:
  /// **'Enter a passphrase. To export without one, use Export without a passphrase.'**
  String get sshAgentExportEmpty;

  /// No description provided for @sshAgentExportUnencryptedTitle.
  ///
  /// In en, this message translates to:
  /// **'Export without a passphrase?'**
  String get sshAgentExportUnencryptedTitle;

  /// No description provided for @sshAgentExportUnencryptedBody.
  ///
  /// In en, this message translates to:
  /// **'The private key will be saved as plain text. Anyone who gets the file can use the key to log in to your servers. Keep it somewhere safe and delete it when you no longer need it.'**
  String get sshAgentExportUnencryptedBody;

  /// No description provided for @sshAgentExportUnencryptedAction.
  ///
  /// In en, this message translates to:
  /// **'Export without a passphrase'**
  String get sshAgentExportUnencryptedAction;

  /// No description provided for @sshAgentExportFailed.
  ///
  /// In en, this message translates to:
  /// **'The key could not be exported.'**
  String get sshAgentExportFailed;

  /// No description provided for @sshAgentPageantPipeTitle.
  ///
  /// In en, this message translates to:
  /// **'Serve PuTTY\'s Pageant pipe'**
  String get sshAgentPageantPipeTitle;

  /// No description provided for @sshAgentPageantPipeDescription.
  ///
  /// In en, this message translates to:
  /// **'PuTTY, plink and psftp 0.75 or later use Kee Vault when this is on. Restarts the agent.'**
  String get sshAgentPageantPipeDescription;

  /// No description provided for @sshAgentPageantWindowTitle.
  ///
  /// In en, this message translates to:
  /// **'Serve the Pageant window (older PuTTY, WinSCP)'**
  String get sshAgentPageantWindowTitle;

  /// No description provided for @sshAgentPageantWindowDescription.
  ///
  /// In en, this message translates to:
  /// **'Older PuTTY versions and tools such as WinSCP use the Pageant window. Restarts the agent.'**
  String get sshAgentPageantWindowDescription;

  /// No description provided for @sshAgentWebNote.
  ///
  /// In en, this message translates to:
  /// **'The SSH agent needs the Kee Vault desktop app'**
  String get sshAgentWebNote;

  /// No description provided for @importIssueSshKeyNotConverted.
  ///
  /// In en, this message translates to:
  /// **'An SSH key could not be converted for use with SSH agents; it is kept in the entry\'s fields.'**
  String get importIssueSshKeyNotConverted;

  /// No description provided for @trayOpen.
  ///
  /// In en, this message translates to:
  /// **'Open Kee Vault'**
  String get trayOpen;

  /// No description provided for @trayLock.
  ///
  /// In en, this message translates to:
  /// **'Lock'**
  String get trayLock;

  /// No description provided for @trayQuit.
  ///
  /// In en, this message translates to:
  /// **'Quit'**
  String get trayQuit;

  /// No description provided for @sshAgentTrayTooltip.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault: the SSH agent is running'**
  String get sshAgentTrayTooltip;

  /// No description provided for @sshAgentTrayHiddenTitle.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault is still running'**
  String get sshAgentTrayHiddenTitle;

  /// No description provided for @sshAgentTrayHiddenBody.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault is still running in the tray so the SSH agent keeps working. Use Quit in the tray menu to exit.'**
  String get sshAgentTrayHiddenBody;

  /// No description provided for @sshAgentTrayDontShowAgain.
  ///
  /// In en, this message translates to:
  /// **'Don\'t show again'**
  String get sshAgentTrayDontShowAgain;

  /// No description provided for @sshAgentTrayNotSaved.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault could not save the vault, so it stays open. Your changes have not been discarded. Fix the problem and try again.'**
  String get sshAgentTrayNotSaved;

  /// No description provided for @sshAgentNotifyUseSettingTitle.
  ///
  /// In en, this message translates to:
  /// **'Notify when a vault key is used'**
  String get sshAgentNotifyUseSettingTitle;

  /// No description provided for @sshAgentNotifyUseSettingDescription.
  ///
  /// In en, this message translates to:
  /// **'Show a notification each time a signature is made with a key from this vault, even when it was approved without asking. At most one per key and program every 10 seconds. Approval requests always show.'**
  String get sshAgentNotifyUseSettingDescription;

  /// No description provided for @sshAgentEntryAllowForwardedHint.
  ///
  /// In en, this message translates to:
  /// **'Lets a host you connected to through agent forwarding (ssh -A) use this key through Kee Vault. Each such request still asks you, and is refused unless this is on.'**
  String get sshAgentEntryAllowForwardedHint;

  /// No description provided for @sshAgentEntryAdvanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get sshAgentEntryAdvanced;

  /// No description provided for @sshAgentEntryAllowOther.
  ///
  /// In en, this message translates to:
  /// **'Allow other signing requests (not logins or SSH signatures)'**
  String get sshAgentEntryAllowOther;

  /// No description provided for @sshAgentEntryAllowOtherWarning.
  ///
  /// In en, this message translates to:
  /// **'Dangerous. Other requests are neither SSH logins nor SSHSIG signatures, so Kee Vault cannot tell what they are for. Turn this on only for a program you trust, and only for this key.'**
  String get sshAgentEntryAllowOtherWarning;

  /// No description provided for @sshAgentEntryConstraintsTitle.
  ///
  /// In en, this message translates to:
  /// **'Destination constraints (read only)'**
  String get sshAgentEntryConstraintsTitle;

  /// No description provided for @sshAgentEntryConstraintToUser.
  ///
  /// In en, this message translates to:
  /// **'To user'**
  String get sshAgentEntryConstraintToUser;

  /// No description provided for @sshAgentEntryConstraintToHost.
  ///
  /// In en, this message translates to:
  /// **'To host'**
  String get sshAgentEntryConstraintToHost;

  /// No description provided for @sshAgentEntryConstraintToHostKey.
  ///
  /// In en, this message translates to:
  /// **'To host key'**
  String get sshAgentEntryConstraintToHostKey;

  /// No description provided for @sshAgentEntryConstraintFromHost.
  ///
  /// In en, this message translates to:
  /// **'From host'**
  String get sshAgentEntryConstraintFromHost;

  /// No description provided for @sshAgentEntryConstraintFromHostKey.
  ///
  /// In en, this message translates to:
  /// **'From host key'**
  String get sshAgentEntryConstraintFromHostKey;

  /// No description provided for @sshAgentEntryHostKeyUnreadable.
  ///
  /// In en, this message translates to:
  /// **'not a readable host key (this constraint never matches)'**
  String get sshAgentEntryHostKeyUnreadable;

  /// No description provided for @sshAgentEntryHostKeyCa.
  ///
  /// In en, this message translates to:
  /// **'{fingerprint} (CA)'**
  String sshAgentEntryHostKeyCa(Object fingerprint);

  /// No description provided for @sshAgentNotifyUseSummary.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault used an SSH key'**
  String get sshAgentNotifyUseSummary;

  /// No description provided for @sshAgentNotifyUseBody.
  ///
  /// In en, this message translates to:
  /// **'Key: {title}\nProgram: {program}'**
  String sshAgentNotifyUseBody(Object title, Object program);

  /// No description provided for @sshAgentNotifyApprovalSummary.
  ///
  /// In en, this message translates to:
  /// **'Allow SSH key use?'**
  String get sshAgentNotifyApprovalSummary;

  /// No description provided for @sshAgentNotifyApprovalBody.
  ///
  /// In en, this message translates to:
  /// **'Key: {title}\nProgram: {program}\n{kind}'**
  String sshAgentNotifyApprovalBody(Object title, Object program, Object kind);

  /// No description provided for @sshAgentNotifyForwarded.
  ///
  /// In en, this message translates to:
  /// **'Forwarded via host {fingerprint}. Only allow this if you trust that host.'**
  String sshAgentNotifyForwarded(Object fingerprint);

  /// No description provided for @sshAgentNotifyForwardedUnknown.
  ///
  /// In en, this message translates to:
  /// **'Forwarded through another host. Only allow this if you trust that host.'**
  String get sshAgentNotifyForwardedUnknown;

  /// No description provided for @sshAgentNotifyUnknownProgram.
  ///
  /// In en, this message translates to:
  /// **'an unknown program'**
  String get sshAgentNotifyUnknownProgram;

  /// No description provided for @sshAgentNotifyUnverifiedProgram.
  ///
  /// In en, this message translates to:
  /// **'{program} (unverified)'**
  String sshAgentNotifyUnverifiedProgram(Object program);

  /// No description provided for @sshAgentNotifyKindUserAuth.
  ///
  /// In en, this message translates to:
  /// **'SSH login as user {user}'**
  String sshAgentNotifyKindUserAuth(Object user);

  /// No description provided for @sshAgentNotifyKindUserAuthNoUser.
  ///
  /// In en, this message translates to:
  /// **'SSH login'**
  String get sshAgentNotifyKindUserAuthNoUser;

  /// No description provided for @sshAgentNotifyKindSshSig.
  ///
  /// In en, this message translates to:
  /// **'Signature in namespace {namespace}'**
  String sshAgentNotifyKindSshSig(Object namespace);

  /// No description provided for @sshAgentNotifyKindOther.
  ///
  /// In en, this message translates to:
  /// **'Other request. Only allow it if you know what it is for.'**
  String get sshAgentNotifyKindOther;

  /// No description provided for @sshAgentNotifyApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve once'**
  String get sshAgentNotifyApprove;

  /// No description provided for @sshAgentNotifyDeny.
  ///
  /// In en, this message translates to:
  /// **'Deny'**
  String get sshAgentNotifyDeny;

  /// No description provided for @sshAgentNotifyRememberNote.
  ///
  /// In en, this message translates to:
  /// **'Allow until the vault locks is only offered in Kee Vault.'**
  String get sshAgentNotifyRememberNote;

  /// No description provided for @sshAgentHostsTitle.
  ///
  /// In en, this message translates to:
  /// **'Host names for this key'**
  String get sshAgentHostsTitle;

  /// No description provided for @sshAgentHostsIntro.
  ///
  /// In en, this message translates to:
  /// **'The names you use in ssh for this key, such as github.com or *.example.com. They go into the ~/.ssh/config block.'**
  String get sshAgentHostsIntro;

  /// No description provided for @sshAgentHostsHint.
  ///
  /// In en, this message translates to:
  /// **'Host name'**
  String get sshAgentHostsHint;

  /// No description provided for @sshAgentHostsAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get sshAgentHostsAdd;

  /// No description provided for @sshAgentHostsRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove host name'**
  String get sshAgentHostsRemove;

  /// No description provided for @sshAgentHostsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No host names yet.'**
  String get sshAgentHostsEmpty;

  /// No description provided for @sshAgentHostsInvalid.
  ///
  /// In en, this message translates to:
  /// **'A host name cannot be empty or contain spaces, quotes, backslashes, commas, equals signs or #.'**
  String get sshAgentHostsInvalid;

  /// No description provided for @sshAgentHelperConfigButton.
  ///
  /// In en, this message translates to:
  /// **'Show ~/.ssh/config block'**
  String get sshAgentHelperConfigButton;

  /// No description provided for @sshAgentHelperConfigTitle.
  ///
  /// In en, this message translates to:
  /// **'~/.ssh/config block'**
  String get sshAgentHelperConfigTitle;

  /// No description provided for @sshAgentHelperConfigIntro.
  ///
  /// In en, this message translates to:
  /// **'Add this block to ~/.ssh/config. ssh then offers only this key, and only to these hosts.'**
  String get sshAgentHelperConfigIntro;

  /// No description provided for @sshAgentHelperConfigSaveFirst.
  ///
  /// In en, this message translates to:
  /// **'First save the public key as {path} with Save public key above. ssh reads the IdentityFile from that path.'**
  String sshAgentHelperConfigSaveFirst(Object path);

  /// No description provided for @sshAgentHelperConfigNoHosts.
  ///
  /// In en, this message translates to:
  /// **'Add at least one host name first.'**
  String get sshAgentHelperConfigNoHosts;

  /// No description provided for @sshAgentHelperConfigNoAgent.
  ///
  /// In en, this message translates to:
  /// **'The SSH agent is not running on this device, so this block has no IdentityAgent line. Turn the agent on in Settings to add it.'**
  String get sshAgentHelperConfigNoAgent;

  /// No description provided for @sshAgentHelperConfigWebNote.
  ///
  /// In en, this message translates to:
  /// **'The SSH agent runs only in the desktop app, so this block has no IdentityAgent line.'**
  String get sshAgentHelperConfigWebNote;

  /// No description provided for @sshAgentHelperConfigCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy block'**
  String get sshAgentHelperConfigCopy;

  /// No description provided for @sshAgentGitButton.
  ///
  /// In en, this message translates to:
  /// **'Configure Git signing'**
  String get sshAgentGitButton;

  /// No description provided for @sshAgentGitTitle.
  ///
  /// In en, this message translates to:
  /// **'Git signing with this key'**
  String get sshAgentGitTitle;

  /// No description provided for @sshAgentGitIntro.
  ///
  /// In en, this message translates to:
  /// **'Git signs commits and tags over SSH. It checks signatures with the allowed signers file, and reads the agent through SSH_AUTH_SOCK, so set that for new sessions in the agent settings.'**
  String get sshAgentGitIntro;

  /// No description provided for @sshAgentGitEmail.
  ///
  /// In en, this message translates to:
  /// **'Email for the allowed signers file'**
  String get sshAgentGitEmail;

  /// No description provided for @sshAgentGitEmailInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter an email address with no spaces or quotes.'**
  String get sshAgentGitEmailInvalid;

  /// No description provided for @sshAgentGitKeyFile.
  ///
  /// In en, this message translates to:
  /// **'Public key file: {path}. Save it there with Save public key first.'**
  String sshAgentGitKeyFile(Object path);

  /// No description provided for @sshAgentGitAllowedSignersTitle.
  ///
  /// In en, this message translates to:
  /// **'Allowed signers line'**
  String get sshAgentGitAllowedSignersTitle;

  /// No description provided for @sshAgentGitSaveSigners.
  ///
  /// In en, this message translates to:
  /// **'Save allowed signers file'**
  String get sshAgentGitSaveSigners;

  /// No description provided for @sshAgentGitSignersPath.
  ///
  /// In en, this message translates to:
  /// **'Allowed signers file: {path}'**
  String sshAgentGitSignersPath(Object path);

  /// No description provided for @sshAgentGitCommandsTitle.
  ///
  /// In en, this message translates to:
  /// **'Commands'**
  String get sshAgentGitCommandsTitle;

  /// No description provided for @sshAgentGitAlsoSign.
  ///
  /// In en, this message translates to:
  /// **'Sign every commit (commit.gpgsign)'**
  String get sshAgentGitAlsoSign;

  /// No description provided for @sshAgentGitAlsoSignHint.
  ///
  /// In en, this message translates to:
  /// **'Off by default. Without it, sign a commit with git commit -S.'**
  String get sshAgentGitAlsoSignHint;

  /// No description provided for @sshAgentGitCopyAll.
  ///
  /// In en, this message translates to:
  /// **'Copy commands'**
  String get sshAgentGitCopyAll;

  /// No description provided for @sshAgentGitCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy command'**
  String get sshAgentGitCopy;

  /// No description provided for @sshAgentGitRun.
  ///
  /// In en, this message translates to:
  /// **'Run these commands'**
  String get sshAgentGitRun;

  /// No description provided for @sshAgentGitRunConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Run these git commands?'**
  String get sshAgentGitRunConfirmTitle;

  /// No description provided for @sshAgentGitRunConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault runs each command below with git. They change your global Git configuration. Undo removes the keys this run sets.'**
  String get sshAgentGitRunConfirmBody;

  /// No description provided for @sshAgentGitRunAction.
  ///
  /// In en, this message translates to:
  /// **'Run'**
  String get sshAgentGitRunAction;

  /// No description provided for @sshAgentGitUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get sshAgentGitUndo;

  /// No description provided for @sshAgentGitResultCode.
  ///
  /// In en, this message translates to:
  /// **'Exit code {code}'**
  String sshAgentGitResultCode(Object code);

  /// No description provided for @sshAgentGitNotStarted.
  ///
  /// In en, this message translates to:
  /// **'git could not be started. Is it installed and on the PATH?'**
  String get sshAgentGitNotStarted;

  /// No description provided for @sshAgentGitWindowsNote.
  ///
  /// In en, this message translates to:
  /// **'On Windows, Git uses the OpenSSH programs in System32, which talk to the vault agent pipe.'**
  String get sshAgentGitWindowsNote;

  /// No description provided for @sshAgentHelperSystemdTitle.
  ///
  /// In en, this message translates to:
  /// **'Set SSH_AUTH_SOCK for new sessions'**
  String get sshAgentHelperSystemdTitle;

  /// No description provided for @sshAgentHelperSystemdIntro.
  ///
  /// In en, this message translates to:
  /// **'Writes a systemd user environment file, so new graphical logins start with SSH_AUTH_SOCK set. Log out and back in to apply it.'**
  String get sshAgentHelperSystemdIntro;

  /// No description provided for @sshAgentHelperSystemdActive.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault has set SSH_AUTH_SOCK in {path}.'**
  String sshAgentHelperSystemdActive(Object path);

  /// No description provided for @sshAgentHelperRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get sshAgentHelperRemove;

  /// No description provided for @sshAgentHelperWriteTitle.
  ///
  /// In en, this message translates to:
  /// **'Write this file?'**
  String get sshAgentHelperWriteTitle;

  /// No description provided for @sshAgentHelperWriteBody.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault will write this file:\n\n{path}\n\n{content}'**
  String sshAgentHelperWriteBody(Object path, Object content);

  /// No description provided for @sshAgentHelperWriteAction.
  ///
  /// In en, this message translates to:
  /// **'Write file'**
  String get sshAgentHelperWriteAction;

  /// No description provided for @sshAgentHelperRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove this file?'**
  String get sshAgentHelperRemoveTitle;

  /// No description provided for @sshAgentHelperRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault removes only this file, and only because it wrote it:\n\n{path}'**
  String sshAgentHelperRemoveBody(Object path);

  /// No description provided for @sshAgentHelperRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed.'**
  String get sshAgentHelperRemoved;

  /// No description provided for @sshAgentHelperWritten.
  ///
  /// In en, this message translates to:
  /// **'Written. Log out and back in for it to apply.'**
  String get sshAgentHelperWritten;

  /// No description provided for @sshAgentHelperNotOurs.
  ///
  /// In en, this message translates to:
  /// **'A file with this name was not written by Kee Vault, so it was left alone.'**
  String get sshAgentHelperNotOurs;

  /// No description provided for @sshAgentHelperFailed.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault could not do that. Run these commands yourself instead.'**
  String get sshAgentHelperFailed;

  /// No description provided for @sshAgentHelperRunInstead.
  ///
  /// In en, this message translates to:
  /// **'Run these commands in a terminal:'**
  String get sshAgentHelperRunInstead;

  /// No description provided for @sshAgentHelperMacSessionTitle.
  ///
  /// In en, this message translates to:
  /// **'Set SSH_AUTH_SOCK for this login session'**
  String get sshAgentHelperMacSessionTitle;

  /// No description provided for @sshAgentHelperMacSessionIntro.
  ///
  /// In en, this message translates to:
  /// **'Runs launchctl setenv for this login. Apps started from now on get the variable. It is lost at logout.'**
  String get sshAgentHelperMacSessionIntro;

  /// No description provided for @sshAgentHelperMacSet.
  ///
  /// In en, this message translates to:
  /// **'Set for this login session'**
  String get sshAgentHelperMacSet;

  /// No description provided for @sshAgentHelperMacUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get sshAgentHelperMacUndo;

  /// No description provided for @sshAgentHelperMacAgentTitle.
  ///
  /// In en, this message translates to:
  /// **'Set it at every login (LaunchAgent)'**
  String get sshAgentHelperMacAgentTitle;

  /// No description provided for @sshAgentHelperMacAgentIntro.
  ///
  /// In en, this message translates to:
  /// **'Writes {path}, which runs the same command at every login.'**
  String sshAgentHelperMacAgentIntro(Object path);

  /// No description provided for @sshAgentHelperMacAgentInstall.
  ///
  /// In en, this message translates to:
  /// **'Install LaunchAgent'**
  String get sshAgentHelperMacAgentInstall;

  /// No description provided for @sshAgentHelperMacAgentActive.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault has installed the LaunchAgent at {path}.'**
  String sshAgentHelperMacAgentActive(Object path);

  /// No description provided for @sshAgentHelperMacUnverified.
  ///
  /// In en, this message translates to:
  /// **'Not verified on macOS yet.'**
  String get sshAgentHelperMacUnverified;

  /// No description provided for @sshAgentHelperWindowsTitle.
  ///
  /// In en, this message translates to:
  /// **'Set SSH_AUTH_SOCK on Windows'**
  String get sshAgentHelperWindowsTitle;

  /// No description provided for @sshAgentHelperWindowsIntro.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault does not change the environment on Windows. Run this command in a terminal to set it for your user account:'**
  String get sshAgentHelperWindowsIntro;

  /// No description provided for @sshAgentHelperSetDone.
  ///
  /// In en, this message translates to:
  /// **'Set for this login session. Apps started from now on get it.'**
  String get sshAgentHelperSetDone;

  /// No description provided for @passkeySectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Passkey'**
  String get passkeySectionTitle;

  /// No description provided for @passkeyExplainer.
  ///
  /// In en, this message translates to:
  /// **'This entry holds a passkey that Kee can use to sign in to the site below through the browser extension. The private key is never shown.'**
  String get passkeyExplainer;

  /// No description provided for @passkeyRelyingParty.
  ///
  /// In en, this message translates to:
  /// **'Site (RP ID)'**
  String get passkeyRelyingParty;

  /// No description provided for @passkeyUserName.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get passkeyUserName;

  /// No description provided for @passkeyNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get passkeyNotSet;

  /// No description provided for @passkeyRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove passkey'**
  String get passkeyRemove;

  /// No description provided for @passkeyRemoveConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove this passkey?'**
  String get passkeyRemoveConfirmTitle;

  /// No description provided for @passkeyRemoveConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'The site will no longer accept this passkey to sign in. The passkey is removed from this entry when you save. The entry\'s history and its other fields are kept.'**
  String get passkeyRemoveConfirmBody;

  /// No description provided for @passkeyRemoveAction.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get passkeyRemoveAction;

  /// No description provided for @passkeySiteUnknownNotice.
  ///
  /// In en, this message translates to:
  /// **'The site says this passkey no longer exists'**
  String get passkeySiteUnknownNotice;

  /// No description provided for @passkeySiteUnknownRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get passkeySiteUnknownRestore;

  /// No description provided for @fieldNameReserved.
  ///
  /// In en, this message translates to:
  /// **'Names that start with KPEX_PASSKEY are reserved for passkey data. Choose another name.'**
  String get fieldNameReserved;

  /// The user name of the WebAuthn credential that quick unlock creates in the browser. Windows and other systems show it in their own passkey dialogs, so it must make clear it is not a passkey for a website.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault quick unlock (this device)'**
  String get quickUnlockCredentialName;

  /// No description provided for @quickUnlockButtonDevice.
  ///
  /// In en, this message translates to:
  /// **'Unlock with your device'**
  String get quickUnlockButtonDevice;

  /// No description provided for @quickUnlockButtonWindowsHello.
  ///
  /// In en, this message translates to:
  /// **'Unlock with Windows Hello'**
  String get quickUnlockButtonWindowsHello;

  /// No description provided for @quickUnlockButtonSystem.
  ///
  /// In en, this message translates to:
  /// **'Unlock with system authentication'**
  String get quickUnlockButtonSystem;

  /// No description provided for @quickUnlockExplainerWeb.
  ///
  /// In en, this message translates to:
  /// **'Unlock Kee Vault in this browser with your device\'s screen lock (fingerprint, face or PIN) instead of typing your password. Your browser or device may call this a passkey for {host}. It is not one of the passkeys stored in your vault, and it works only in this browser on this device.'**
  String quickUnlockExplainerWeb(Object host);

  /// No description provided for @quickUnlockExplainerWindows.
  ///
  /// In en, this message translates to:
  /// **'Unlock Kee Vault with Windows Hello (face, fingerprint or PIN) instead of typing your password. Windows asks twice when you turn this on.'**
  String get quickUnlockExplainerWindows;

  /// No description provided for @quickUnlockExplainerLinux.
  ///
  /// In en, this message translates to:
  /// **'Unlock Kee Vault with your login password, or your fingerprint where your system is set up for it, until you quit Kee Vault. You\'ll need your Kee Vault password each time it starts. While Kee Vault runs, it keeps what it needs in memory that other programs can\'t normally read, and never saves it to your disk or keyring.'**
  String get quickUnlockExplainerLinux;

  /// No description provided for @quickUnlockTurnOn.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get quickUnlockTurnOn;

  /// No description provided for @quickUnlockTurnOff.
  ///
  /// In en, this message translates to:
  /// **'Turn off'**
  String get quickUnlockTurnOff;

  /// No description provided for @quickUnlockIsOn.
  ///
  /// In en, this message translates to:
  /// **'Quick sign-in is on for this device.'**
  String get quickUnlockIsOn;

  /// No description provided for @quickUnlockIsOff.
  ///
  /// In en, this message translates to:
  /// **'Quick sign-in is off for this device.'**
  String get quickUnlockIsOff;

  /// No description provided for @quickUnlockNeedsOpenVault.
  ///
  /// In en, this message translates to:
  /// **'Unlock your vault first to turn on quick sign-in.'**
  String get quickUnlockNeedsOpenVault;

  /// No description provided for @quickUnlockReasonNoAuthenticatorWeb.
  ///
  /// In en, this message translates to:
  /// **'This browser or device has no screen lock that Kee Vault can use.'**
  String get quickUnlockReasonNoAuthenticatorWeb;

  /// No description provided for @quickUnlockReasonNoAuthenticatorWindows.
  ///
  /// In en, this message translates to:
  /// **'Set up Windows Hello (Settings, Accounts, Sign-in options) to use quick sign-in.'**
  String get quickUnlockReasonNoAuthenticatorWindows;

  /// No description provided for @quickUnlockReasonNoPrf.
  ///
  /// In en, this message translates to:
  /// **'This browser can\'t protect Kee Vault\'s key with your screen lock. Try another browser.'**
  String get quickUnlockReasonNoPrf;

  /// No description provided for @quickUnlockReasonPrfFailed.
  ///
  /// In en, this message translates to:
  /// **'Your device created a credential but it can\'t protect Kee Vault\'s key. Try another browser. You can delete the credential named \"{name}\" in your browser\'s or system\'s passkey settings.'**
  String quickUnlockReasonPrfFailed(Object name);

  /// No description provided for @quickUnlockReasonNoPolicy.
  ///
  /// In en, this message translates to:
  /// **'Your system needs a small polkit policy installed before Kee Vault can ask it to confirm it\'s you.'**
  String get quickUnlockReasonNoPolicy;

  /// No description provided for @quickUnlockInstallPolicy.
  ///
  /// In en, this message translates to:
  /// **'Install policy'**
  String get quickUnlockInstallPolicy;

  /// No description provided for @quickUnlockPolicyInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'The policy was not installed.'**
  String get quickUnlockPolicyInstallFailed;

  /// No description provided for @quickUnlockReasonFlatpak.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault is running in a Flatpak sandbox, so the polkit policy must be installed on the host system. As an administrator, save the policy as {path}, then come back here.'**
  String quickUnlockReasonFlatpak(Object path);

  /// No description provided for @quickUnlockCopyPolicy.
  ///
  /// In en, this message translates to:
  /// **'Copy policy'**
  String get quickUnlockCopyPolicy;

  /// No description provided for @quickUnlockPolicyCopied.
  ///
  /// In en, this message translates to:
  /// **'Policy copied'**
  String get quickUnlockPolicyCopied;

  /// No description provided for @quickUnlockReasonUnprotectedMemory.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault could not protect its memory from other programs, so quick sign-in is not safe to use here.'**
  String get quickUnlockReasonUnprotectedMemory;

  /// No description provided for @quickUnlockPasswordAfterStart.
  ///
  /// In en, this message translates to:
  /// **'You can use quick sign-in again once you have entered your Kee Vault password. You need it each time Kee Vault starts.'**
  String get quickUnlockPasswordAfterStart;

  /// No description provided for @quickUnlockReasonPolicyPermissive.
  ///
  /// In en, this message translates to:
  /// **'Your system approves this check without asking you, so quick sign-in would not protect your vault. The person who manages this computer can remove the polkit rule for {action}.'**
  String quickUnlockReasonPolicyPermissive(Object action);

  /// No description provided for @quickUnlockRecordUntrusted.
  ///
  /// In en, this message translates to:
  /// **'Quick sign-in could not be updated, so it may stop working. This can happen when your password changed on another device, when a different account set up quick sign-in here, or when its saved data on this device was altered. Turn quick sign-in off and on again.'**
  String get quickUnlockRecordUntrusted;

  /// No description provided for @quickUnlockReasonNotActiveTab.
  ///
  /// In en, this message translates to:
  /// **'Kee Vault is in use in another tab.'**
  String get quickUnlockReasonNotActiveTab;

  /// No description provided for @quickUnlockReasonError.
  ///
  /// In en, this message translates to:
  /// **'Quick sign-in is not available right now.'**
  String get quickUnlockReasonError;

  /// No description provided for @quickUnlockEnrolCancelled.
  ///
  /// In en, this message translates to:
  /// **'Quick sign-in was not turned on.'**
  String get quickUnlockEnrolCancelled;

  /// No description provided for @quickUnlockUnlockFailed.
  ///
  /// In en, this message translates to:
  /// **'Quick sign-in didn\'t work this time. Enter your password. If this keeps happening, turn quick sign-in off and on again in Settings.'**
  String get quickUnlockUnlockFailed;

  /// No description provided for @deviceApprovalRequestButton.
  ///
  /// In en, this message translates to:
  /// **'Approve from your phone'**
  String get deviceApprovalRequestButton;

  /// No description provided for @deviceApprovalOpenPhone.
  ///
  /// In en, this message translates to:
  /// **'On your phone, open Kee Vault and choose Settings, then \"Approve a sign-in\".'**
  String get deviceApprovalOpenPhone;

  /// No description provided for @deviceApprovalTypeCode.
  ///
  /// In en, this message translates to:
  /// **'Type this code into Kee Vault on your phone:'**
  String get deviceApprovalTypeCode;

  /// No description provided for @deviceApprovalDenied.
  ///
  /// In en, this message translates to:
  /// **'The sign-in was denied on your phone.'**
  String get deviceApprovalDenied;

  /// No description provided for @deviceApprovalExpired.
  ///
  /// In en, this message translates to:
  /// **'The request expired. Try again.'**
  String get deviceApprovalExpired;

  /// No description provided for @deviceApprovalFailed.
  ///
  /// In en, this message translates to:
  /// **'The sign-in could not be approved. Enter your password instead.'**
  String get deviceApprovalFailed;

  /// No description provided for @deviceApprovalUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Approving from your phone isn\'t available right now. Enter your password instead.'**
  String get deviceApprovalUnavailable;

  /// No description provided for @deviceApprovalApproveTitle.
  ///
  /// In en, this message translates to:
  /// **'Approve a sign-in'**
  String get deviceApprovalApproveTitle;

  /// No description provided for @deviceApprovalApproveSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock Kee Vault on another device without typing your password'**
  String get deviceApprovalApproveSubtitle;

  /// No description provided for @deviceApprovalNoRequests.
  ///
  /// In en, this message translates to:
  /// **'No other device is asking to sign in.'**
  String get deviceApprovalNoRequests;

  /// No description provided for @deviceApprovalWaitingForCode.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the other device…'**
  String get deviceApprovalWaitingForCode;

  /// No description provided for @deviceApprovalEnterCode.
  ///
  /// In en, this message translates to:
  /// **'Code shown on the other device'**
  String get deviceApprovalEnterCode;

  /// No description provided for @deviceApprovalApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get deviceApprovalApprove;

  /// No description provided for @deviceApprovalDeny.
  ///
  /// In en, this message translates to:
  /// **'Deny'**
  String get deviceApprovalDeny;

  /// No description provided for @deviceApprovalWrongCode.
  ///
  /// In en, this message translates to:
  /// **'That code doesn\'t match. Check the other device and try again.'**
  String get deviceApprovalWrongCode;

  /// No description provided for @deviceApprovalApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved. The other device is unlocking.'**
  String get deviceApprovalApproved;

  /// No description provided for @deviceApprovalNoVault.
  ///
  /// In en, this message translates to:
  /// **'Unlock your vault on this phone first.'**
  String get deviceApprovalNoVault;

  /// No description provided for @deviceApprovalRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get deviceApprovalRefresh;
}

class _SDelegate extends LocalizationsDelegate<S> {
  const _SDelegate();

  @override
  Future<S> load(Locale locale) {
    return SynchronousFuture<S>(lookupS(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_SDelegate old) => false;
}

S lookupS(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return SEn();
  }

  throw FlutterError(
    'S.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
