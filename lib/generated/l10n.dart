// GENERATED CODE - DO NOT MODIFY BY HAND
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import 'intl/messages_all.dart';

// **************************************************************************
// Generator: Flutter Intl IDE plugin
// Made by Localizely
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, lines_longer_than_80_chars
// ignore_for_file: join_return_with_assignment, prefer_final_in_for_each
// ignore_for_file: avoid_redundant_argument_values, avoid_escaping_inner_quotes

class S {
  S();

  static S? _current;

  static S get current {
    assert(
      _current != null,
      'No instance of S was loaded. Try to initialize the S delegate before accessing S.current.',
    );
    return _current!;
  }

  static const AppLocalizationDelegate delegate = AppLocalizationDelegate();

  static Future<S> load(Locale locale) {
    final name = (locale.countryCode?.isEmpty ?? false)
        ? locale.languageCode
        : locale.toString();
    final localeName = Intl.canonicalizedLocale(name);
    return initializeMessages(localeName).then((_) {
      Intl.defaultLocale = localeName;
      final instance = S();
      S._current = instance;

      return instance;
    });
  }

  static S of(BuildContext context) {
    final instance = S.maybeOf(context);
    assert(
      instance != null,
      'No instance of S present in the widget tree. Did you add S.delegate in localizationsDelegates?',
    );
    return instance!;
  }

  static S? maybeOf(BuildContext context) {
    return Localizations.of<S>(context, S);
  }

  /// `Loading`
  String get loading {
    return Intl.message('Loading', name: 'loading', desc: '', args: []);
  }

  /// `Downloading`
  String get downloading {
    return Intl.message('Downloading', name: 'downloading', desc: '', args: []);
  }

  /// `Opening`
  String get opening {
    return Intl.message('Opening', name: 'opening', desc: '', args: []);
  }

  /// `Merging`
  String get merging {
    return Intl.message('Merging', name: 'merging', desc: '', args: []);
  }

  /// `Identifying`
  String get identifying {
    return Intl.message('Identifying', name: 'identifying', desc: '', args: []);
  }

  /// `Authenticating`
  String get authenticating {
    return Intl.message(
      'Authenticating',
      name: 'authenticating',
      desc: '',
      args: [],
    );
  }

  /// `Welcome {email}`
  String welcome_message(Object email) {
    return Intl.message(
      'Welcome $email',
      name: 'welcome_message',
      desc: '',
      args: [email],
    );
  }

  /// `Enter your email address`
  String get enter_your_email_address {
    return Intl.message(
      'Enter your email address',
      name: 'enter_your_email_address',
      desc: '',
      args: [],
    );
  }

  /// `Enter your account password`
  String get enter_your_account_password {
    return Intl.message(
      'Enter your account password',
      name: 'enter_your_account_password',
      desc: '',
      args: [],
    );
  }

  /// `Email`
  String get email {
    return Intl.message('Email', name: 'email', desc: '', args: []);
  }

  /// `Password`
  String get password {
    return Intl.message('Password', name: 'password', desc: '', args: []);
  }

  /// `This field is required`
  String get this_field_required {
    return Intl.message(
      'This field is required',
      name: 'this_field_required',
      desc: '',
      args: [],
    );
  }

  /// `Unlock`
  String get unlock {
    return Intl.message('Unlock', name: 'unlock', desc: '', args: []);
  }

  /// `Save`
  String get save {
    return Intl.message('Save', name: 'save', desc: '', args: []);
  }

  /// `Save Vault`
  String get saveVault {
    return Intl.message('Save Vault', name: 'saveVault', desc: '', args: []);
  }

  /// `Lock`
  String get lock {
    return Intl.message('Lock', name: 'lock', desc: '', args: []);
  }

  /// `OTP`
  String get otp {
    return Intl.message('OTP', name: 'otp', desc: '', args: []);
  }

  /// `Showing all entries`
  String get showing_all_entries {
    return Intl.message(
      'Showing all entries',
      name: 'showing_all_entries',
      desc: '',
      args: [],
    );
  }

  /// `Unexpected error. Sorry! Please let us know, then close and restart the app. Details: {error}`
  String unexpected_error(Object error) {
    return Intl.message(
      'Unexpected error. Sorry! Please let us know, then close and restart the app. Details: $error',
      name: 'unexpected_error',
      desc: '',
      args: [error],
    );
  }

  /// `Use biometrics`
  String get unlock_with_biometrics {
    return Intl.message(
      'Use biometrics',
      name: 'unlock_with_biometrics',
      desc: '',
      args: [],
    );
  }

  /// `Do you want to keep your changes?`
  String get keep_your_changes_question {
    return Intl.message(
      'Do you want to keep your changes?',
      name: 'keep_your_changes_question',
      desc: '',
      args: [],
    );
  }

  /// `Discard`
  String get discard {
    return Intl.message('Discard', name: 'discard', desc: '', args: []);
  }

  /// `Keep`
  String get keep {
    return Intl.message('Keep', name: 'keep', desc: '', args: []);
  }

  /// `Colour`
  String get color {
    return Intl.message('Colour', name: 'color', desc: '', args: []);
  }

  /// `Title`
  String get sortTitle {
    return Intl.message('Title', name: 'sortTitle', desc: '', args: []);
  }

  /// `Title - reversed`
  String get sortTitleReversed {
    return Intl.message(
      'Title - reversed',
      name: 'sortTitleReversed',
      desc: '',
      args: [],
    );
  }

  /// `Recently updated`
  String get sortModified {
    return Intl.message(
      'Recently updated',
      name: 'sortModified',
      desc: '',
      args: [],
    );
  }

  /// `Least recently updated`
  String get sortModifiedReversed {
    return Intl.message(
      'Least recently updated',
      name: 'sortModifiedReversed',
      desc: '',
      args: [],
    );
  }

  /// `Newest`
  String get sortCreated {
    return Intl.message('Newest', name: 'sortCreated', desc: '', args: []);
  }

  /// `Oldest`
  String get sortCreatedReversed {
    return Intl.message(
      'Oldest',
      name: 'sortCreatedReversed',
      desc: '',
      args: [],
    );
  }

  /// `Manage your Kee Vault account`
  String get manageAccountDetail {
    return Intl.message(
      'Manage your Kee Vault account',
      name: 'manageAccountDetail',
      desc: '',
      args: [],
    );
  }

  /// `Manage account`
  String get manageAccount {
    return Intl.message(
      'Manage account',
      name: 'manageAccount',
      desc: '',
      args: [],
    );
  }

  /// `Not a valid email address. Please try again.`
  String get emailValidationFail {
    return Intl.message(
      'Not a valid email address. Please try again.',
      name: 'emailValidationFail',
      desc: '',
      args: [],
    );
  }

  /// `Enable Quick sign-in (biometrics)`
  String get biometricSignIn {
    return Intl.message(
      'Enable Quick sign-in (biometrics)',
      name: 'biometricSignIn',
      desc: '',
      args: [],
    );
  }

  /// `You must change your device's Autofill provider to {appName}.`
  String enableAutofillRequired(Object appName) {
    return Intl.message(
      'You must change your device\'s Autofill provider to $appName.',
      name: 'enableAutofillRequired',
      desc: '',
      args: [appName],
    );
  }

  /// `Kee Vault is correctly set as your device's Autofill provider.`
  String get autofillEnabled {
    return Intl.message(
      'Kee Vault is correctly set as your device\'s Autofill provider.',
      name: 'autofillEnabled',
      desc: '',
      args: [],
    );
  }

  /// ` You need to add a Passcode, FaceId or TouchId to your device too!`
  String get autofillRequiresQU {
    return Intl.message(
      ' You need to add a Passcode, FaceId or TouchId to your device too!',
      name: 'autofillRequiresQU',
      desc: '',
      args: [],
    );
  }

  /// `Enable Autofill`
  String get enableAutofill {
    return Intl.message(
      'Enable Autofill',
      name: 'enableAutofill',
      desc: '',
      args: [],
    );
  }

  /// `1. Please switch to your device's Settings app and load the "Passwords" section.\n\n2. Click on "AutoFill passwords".\n\n3. Ensure the switch at the top is enabled.\n\n4. Deselect Keychain (or other selected items) and then select "{appName}".\n\nThen switch back to this Kee Vault App and click "OK" to confirm that you are finished.\n\nFinally, double check that the status information in the Kee Vault Settings page now says that AutoFill is enabled.\n\nApologies that we can't make this easier - Apple won't allow us to help you in this situation.`
  String enableAutofillIosInstructions(Object appName) {
    return Intl.message(
      '1. Please switch to your device\'s Settings app and load the "Passwords" section.\n\n2. Click on "AutoFill passwords".\n\n3. Ensure the switch at the top is enabled.\n\n4. Deselect Keychain (or other selected items) and then select "$appName".\n\nThen switch back to this Kee Vault App and click "OK" to confirm that you are finished.\n\nFinally, double check that the status information in the Kee Vault Settings page now says that AutoFill is enabled.\n\nApologies that we can\'t make this easier - Apple won\'t allow us to help you in this situation.',
      name: 'enableAutofillIosInstructions',
      desc: '',
      args: [appName],
    );
  }

  /// `You can change some additional settings from the Kee Vault web app by using your web browser to sign in to Kee Vault.`
  String get useWebAppForOtherSettings {
    return Intl.message(
      'You can change some additional settings from the Kee Vault web app by using your web browser to sign in to Kee Vault.',
      name: 'useWebAppForOtherSettings',
      desc: '',
      args: [],
    );
  }

  /// `Open Kee Vault in your browser`
  String get openWebApp {
    return Intl.message(
      'Open Kee Vault in your browser',
      name: 'openWebApp',
      desc: '',
      args: [],
    );
  }

  /// `Edit your subscription, payment details or email contact preferences from the Kee Vault Account website.`
  String get manageAccountSettingsDetail {
    return Intl.message(
      'Edit your subscription, payment details or email contact preferences from the Kee Vault Account website.',
      name: 'manageAccountSettingsDetail',
      desc: '',
      args: [],
    );
  }

  /// `Device AutoFill`
  String get deviceAutoFill {
    return Intl.message(
      'Device AutoFill',
      name: 'deviceAutoFill',
      desc: '',
      args: [],
    );
  }

  /// `Quick sign-in`
  String get quickSignIn {
    return Intl.message(
      'Quick sign-in',
      name: 'quickSignIn',
      desc: '',
      args: [],
    );
  }

  /// `Use device biometrics or {pinName} for faster sign-in`
  String quickSignInExplainer(Object pinName) {
    return Intl.message(
      'Use device biometrics or $pinName for faster sign-in',
      name: 'quickSignInExplainer',
      desc: '',
      args: [pinName],
    );
  }

  /// `Integration settings`
  String get integrationSettings {
    return Intl.message(
      'Integration settings',
      name: 'integrationSettings',
      desc: '',
      args: [],
    );
  }

  /// `These settings help you to refine when this entry is autofilled into other apps and websites. Some settings apply only to when you use Kee on a desktop computer and others only to specific mobile platforms (such as Android).`
  String get integrationSettingsExplainer {
    return Intl.message(
      'These settings help you to refine when this entry is autofilled into other apps and websites. Some settings apply only to when you use Kee on a desktop computer and others only to specific mobile platforms (such as Android).',
      name: 'integrationSettingsExplainer',
      desc: '',
      args: [],
    );
  }

  /// `Additional URLs to match`
  String get additionalUrlsToMatch {
    return Intl.message(
      'Additional URLs to match',
      name: 'additionalUrlsToMatch',
      desc: '',
      args: [],
    );
  }

  /// `Android app technical names to match`
  String get androidAppIdsToMatch {
    return Intl.message(
      'Android app technical names to match',
      name: 'androidAppIdsToMatch',
      desc: '',
      args: [],
    );
  }

  /// `Offer this entry for autofill in the Kee browser extension on desktop, and in apps and browsers on mobile`
  String get showEntryInBrowsersAndApps {
    return Intl.message(
      'Offer this entry for autofill in the Kee browser extension on desktop, and in apps and browsers on mobile',
      name: 'showEntryInBrowsersAndApps',
      desc: '',
      args: [],
    );
  }

  /// `If you select Exact (for use on desktop web browsers) we'll use Hostname matching on mobile instead because Android and iOS do not permit Exact matching.`
  String get minURLMatchAccuracyExactWarning {
    return Intl.message(
      'If you select Exact (for use on desktop web browsers) we\'ll use Hostname matching on mobile instead because Android and iOS do not permit Exact matching.',
      name: 'minURLMatchAccuracyExactWarning',
      desc: '',
      args: [],
    );
  }

  /// `Add`
  String get add {
    return Intl.message('Add', name: 'add', desc: '', args: []);
  }

  /// `The URL only needs to be part of the same domain to match.`
  String get minimumMatchAccuracyDomainExplainer {
    return Intl.message(
      'The URL only needs to be part of the same domain to match.',
      name: 'minimumMatchAccuracyDomainExplainer',
      desc: '',
      args: [],
    );
  }

  /// `The URL must match the hostname (domain and subdomains) and port.`
  String get minimumMatchAccuracyHostnameExplainer {
    return Intl.message(
      'The URL must match the hostname (domain and subdomains) and port.',
      name: 'minimumMatchAccuracyHostnameExplainer',
      desc: '',
      args: [],
    );
  }

  /// `The URL must match exactly including full path and query string.`
  String get minimumMatchAccuracyExactExplainer {
    return Intl.message(
      'The URL must match exactly including full path and query string.',
      name: 'minimumMatchAccuracyExactExplainer',
      desc: '',
      args: [],
    );
  }

  /// `Set as default`
  String get setDefault {
    return Intl.message(
      'Set as default',
      name: 'setDefault',
      desc: '',
      args: [],
    );
  }

  /// `Additional characters`
  String get additionalCharacters {
    return Intl.message(
      'Additional characters',
      name: 'additionalCharacters',
      desc: '',
      args: [],
    );
  }

  /// `Preset`
  String get preset {
    return Intl.message('Preset', name: 'preset', desc: '', args: []);
  }

  /// `Manage presets`
  String get managePresets {
    return Intl.message(
      'Manage presets',
      name: 'managePresets',
      desc: '',
      args: [],
    );
  }

  /// `Manage password presets`
  String get managePasswordPresets {
    return Intl.message(
      'Manage password presets',
      name: 'managePasswordPresets',
      desc: '',
      args: [],
    );
  }

  /// `Move`
  String get move {
    return Intl.message('Move', name: 'move', desc: '', args: []);
  }

  /// `New Group`
  String get newGroup {
    return Intl.message('New Group', name: 'newGroup', desc: '', args: []);
  }

  /// `Long-press on a group to rename, move or delete it, or to create a new subgroup.`
  String get longPressGroupExplanation {
    return Intl.message(
      'Long-press on a group to rename, move or delete it, or to create a new subgroup.',
      name: 'longPressGroupExplanation',
      desc: '',
      args: [],
    );
  }

  /// `Right-click on a group to rename, move or delete it, or to create a new subgroup.`
  String get rightClickGroupExplanation {
    return Intl.message(
      'Right-click on a group to rename, move or delete it, or to create a new subgroup.',
      name: 'rightClickGroupExplanation',
      desc: '',
      args: [],
    );
  }

  /// `Restore`
  String get restore {
    return Intl.message('Restore', name: 'restore', desc: '', args: []);
  }

  /// `Enter the new name for the group`
  String get groupNameRenameExplanation {
    return Intl.message(
      'Enter the new name for the group',
      name: 'groupNameRenameExplanation',
      desc: '',
      args: [],
    );
  }

  /// `Enter the name for the new group`
  String get groupNameNewExplanation {
    return Intl.message(
      'Enter the name for the new group',
      name: 'groupNameNewExplanation',
      desc: '',
      args: [],
    );
  }

  /// `Delete the group and all entries within it?`
  String get deleteGroupConfirm {
    return Intl.message(
      'Delete the group and all entries within it?',
      name: 'deleteGroupConfirm',
      desc: '',
      args: [],
    );
  }

  /// `Permanently delete the group and all entries within it?`
  String get permanentlyDeleteGroupConfirm {
    return Intl.message(
      'Permanently delete the group and all entries within it?',
      name: 'permanentlyDeleteGroupConfirm',
      desc: '',
      args: [],
    );
  }

  /// `Select the new parent for the "{name}" group`
  String chooseNewParentGroupForGroup(Object name) {
    return Intl.message(
      'Select the new parent for the "$name" group',
      name: 'chooseNewParentGroupForGroup',
      desc: '',
      args: [name],
    );
  }

  /// `Select the group for this entry`
  String get chooseNewParentGroupForEntry {
    return Intl.message(
      'Select the group for this entry',
      name: 'chooseNewParentGroupForEntry',
      desc: '',
      args: [],
    );
  }

  /// `Select the group in which to restore this item`
  String get chooseRestoreGroup {
    return Intl.message(
      'Select the group in which to restore this item',
      name: 'chooseRestoreGroup',
      desc: '',
      args: [],
    );
  }

  /// `Labels allow you to categorise your entries.`
  String get labelsExplanation {
    return Intl.message(
      'Labels allow you to categorise your entries.',
      name: 'labelsExplanation',
      desc: '',
      args: [],
    );
  }

  /// `Unlike Groups, each entry can be assigned more than one label.`
  String get labelsExplanation2 {
    return Intl.message(
      'Unlike Groups, each entry can be assigned more than one label.',
      name: 'labelsExplanation2',
      desc: '',
      args: [],
    );
  }

  /// `Add new or existing labels to entries by editing the entry.`
  String get labelAssignmentExplanation {
    return Intl.message(
      'Add new or existing labels to entries by editing the entry.',
      name: 'labelAssignmentExplanation',
      desc: '',
      args: [],
    );
  }

  /// `Select labels above to display only entries with a matching label.`
  String get labelFilteringHint {
    return Intl.message(
      'Select labels above to display only entries with a matching label.',
      name: 'labelFilteringHint',
      desc: '',
      args: [],
    );
  }

  /// `Label`
  String get label {
    return Intl.message('Label', name: 'label', desc: '', args: []);
  }

  /// `Labels`
  String get labels {
    return Intl.message('Labels', name: 'labels', desc: '', args: []);
  }

  /// `Colours allow you to categorise your entries in a more simplistic and visual way than Groups or Labels.`
  String get colorsExplanation {
    return Intl.message(
      'Colours allow you to categorise your entries in a more simplistic and visual way than Groups or Labels.',
      name: 'colorsExplanation',
      desc: '',
      args: [],
    );
  }

  /// `Select colours above to display only entries with a matching colour.`
  String get colorFilteringHint {
    return Intl.message(
      'Select colours above to display only entries with a matching colour.',
      name: 'colorFilteringHint',
      desc: '',
      args: [],
    );
  }

  /// `These options change how Search uses your text input to find entries.`
  String get textFilteringHint {
    return Intl.message(
      'These options change how Search uses your text input to find entries.',
      name: 'textFilteringHint',
      desc: '',
      args: [],
    );
  }

  /// `Search in these entry fields:`
  String get searchSearchIn {
    return Intl.message(
      'Search in these entry fields:',
      name: 'searchSearchIn',
      desc: '',
      args: [],
    );
  }

  /// `Other standard fields`
  String get searchOtherStandard {
    return Intl.message(
      'Other standard fields',
      name: 'searchOtherStandard',
      desc: '',
      args: [],
    );
  }

  /// `Other protected fields`
  String get searchOtherSecure {
    return Intl.message(
      'Other protected fields',
      name: 'searchOtherSecure',
      desc: '',
      args: [],
    );
  }

  /// `Notes`
  String get notes {
    return Intl.message('Notes', name: 'notes', desc: '', args: []);
  }

  /// `Website`
  String get website {
    return Intl.message('Website', name: 'website', desc: '', args: []);
  }

  /// `Include entry history`
  String get searchHistory {
    return Intl.message(
      'Include entry history',
      name: 'searchHistory',
      desc: '',
      args: [],
    );
  }

  /// `Colours`
  String get colors {
    return Intl.message('Colours', name: 'colors', desc: '', args: []);
  }

  /// `Filtered by {criteria}`
  String filteredByCriteria(Object criteria) {
    return Intl.message(
      'Filtered by $criteria',
      name: 'filteredByCriteria',
      desc: '',
      args: [criteria],
    );
  }

  /// `Choose an icon`
  String get chooseAnIcon {
    return Intl.message(
      'Choose an icon',
      name: 'chooseAnIcon',
      desc: '',
      args: [],
    );
  }

  /// `Generate single password`
  String get generateSinglePassword {
    return Intl.message(
      'Generate single password',
      name: 'generateSinglePassword',
      desc: '',
      args: [],
    );
  }

  /// `Action needed`
  String get vaultStatusActionNeeded {
    return Intl.message(
      'Action needed',
      name: 'vaultStatusActionNeeded',
      desc: '',
      args: [],
    );
  }

  /// `Uploading`
  String get vaultStatusUploading {
    return Intl.message(
      'Uploading',
      name: 'vaultStatusUploading',
      desc: '',
      args: [],
    );
  }

  /// `Saving`
  String get vaultStatusSaving {
    return Intl.message(
      'Saving',
      name: 'vaultStatusSaving',
      desc: '',
      args: [],
    );
  }

  /// `Refreshing`
  String get vaultStatusRefreshing {
    return Intl.message(
      'Refreshing',
      name: 'vaultStatusRefreshing',
      desc: '',
      args: [],
    );
  }

  /// `Error`
  String get vaultStatusError {
    return Intl.message('Error', name: 'vaultStatusError', desc: '', args: []);
  }

  /// `Save needed`
  String get vaultStatusSaveNeeded {
    return Intl.message(
      'Save needed',
      name: 'vaultStatusSaveNeeded',
      desc: '',
      args: [],
    );
  }

  /// `Loaded`
  String get vaultStatusLoaded {
    return Intl.message(
      'Loaded',
      name: 'vaultStatusLoaded',
      desc: '',
      args: [],
    );
  }

  /// `Unknown state`
  String get vaultStatusUnknownState {
    return Intl.message(
      'Unknown state',
      name: 'vaultStatusUnknownState',
      desc: '',
      args: [],
    );
  }

  /// `Your password has changed`
  String get vaultStatusDescPasswordChanged {
    return Intl.message(
      'Your password has changed',
      name: 'vaultStatusDescPasswordChanged',
      desc: '',
      args: [],
    );
  }

  /// `Merging your changes from your other devices`
  String get vaultStatusDescMerging {
    return Intl.message(
      'Merging your changes from your other devices',
      name: 'vaultStatusDescMerging',
      desc: '',
      args: [],
    );
  }

  /// `Uploading your changes`
  String get vaultStatusDescUploading {
    return Intl.message(
      'Uploading your changes',
      name: 'vaultStatusDescUploading',
      desc: '',
      args: [],
    );
  }

  /// `Saving your changes`
  String get vaultStatusDescSaving {
    return Intl.message(
      'Saving your changes',
      name: 'vaultStatusDescSaving',
      desc: '',
      args: [],
    );
  }

  /// `Checking for changes from your other devices`
  String get vaultStatusDescRefreshing {
    return Intl.message(
      'Checking for changes from your other devices',
      name: 'vaultStatusDescRefreshing',
      desc: '',
      args: [],
    );
  }

  /// `There are changes from other devices which will be merged with this device when you next save.`
  String get vaultStatusDescSaveNeeded {
    return Intl.message(
      'There are changes from other devices which will be merged with this device when you next save.',
      name: 'vaultStatusDescSaveNeeded',
      desc: '',
      args: [],
    );
  }

  /// `Your Vault is loaded and ready for use.`
  String get vaultStatusDescLoaded {
    return Intl.message(
      'Your Vault is loaded and ready for use.',
      name: 'vaultStatusDescLoaded',
      desc: '',
      args: [],
    );
  }

  /// `If this situation does not automatically resolve itself within a minute, please check the Console Log in the Help section, report the problem and restart the app.`
  String get vaultStatusDescUnknown {
    return Intl.message(
      'If this situation does not automatically resolve itself within a minute, please check the Console Log in the Help section, report the problem and restart the app.',
      name: 'vaultStatusDescUnknown',
      desc: '',
      args: [],
    );
  }

  /// `Unlock your Vault`
  String get unlockRequired {
    return Intl.message(
      'Unlock your Vault',
      name: 'unlockRequired',
      desc: '',
      args: [],
    );
  }

  /// `Unlock your Vault ({email})`
  String unlockRequiredForAccount(Object email) {
    return Intl.message(
      'Unlock your Vault ($email)',
      name: 'unlockRequiredForAccount',
      desc: '',
      args: [email],
    );
  }

  /// `Try again`
  String get tryAgain {
    return Intl.message('Try again', name: 'tryAgain', desc: '', args: []);
  }

  /// `Not signed in`
  String get notSignedIn {
    return Intl.message(
      'Not signed in',
      name: 'notSignedIn',
      desc: '',
      args: [],
    );
  }

  /// `Please re-enter your password`
  String get reenterYourPassword {
    return Intl.message(
      'Please re-enter your password',
      name: 'reenterYourPassword',
      desc: '',
      args: [],
    );
  }

  /// `Reveal search options and other filters`
  String get filterTooltipClosed {
    return Intl.message(
      'Reveal search options and other filters',
      name: 'filterTooltipClosed',
      desc: '',
      args: [],
    );
  }

  /// `Show matching entries`
  String get filterTooltipOpen {
    return Intl.message(
      'Show matching entries',
      name: 'filterTooltipOpen',
      desc: '',
      args: [],
    );
  }

  /// `New profile`
  String get newProfile {
    return Intl.message('New profile', name: 'newProfile', desc: '', args: []);
  }

  /// `You need to agree to the `
  String get localOnlyAgree1 {
    return Intl.message(
      'You need to agree to the ',
      name: 'localOnlyAgree1',
      desc: '',
      args: [],
    );
  }

  /// `Terms of Service and Privacy Statement`
  String get localOnlyAgree2 {
    return Intl.message(
      'Terms of Service and Privacy Statement',
      name: 'localOnlyAgree2',
      desc: '',
      args: [],
    );
  }

  /// `. We'll remember this until you uninstall the app or clear the app data. You MUST avoid clearing stored App data or you will also delete the passwords, usernames and other data you store in the app!`
  String get localOnlyAgree3 {
    return Intl.message(
      '. We\'ll remember this until you uninstall the app or clear the app data. You MUST avoid clearing stored App data or you will also delete the passwords, usernames and other data you store in the app!',
      name: 'localOnlyAgree3',
      desc: '',
      args: [],
    );
  }

  /// `I understand and agree to the above`
  String get localOnlyAgree4 {
    return Intl.message(
      'I understand and agree to the above',
      name: 'localOnlyAgree4',
      desc: '',
      args: [],
    );
  }

  /// `Creating`
  String get creating {
    return Intl.message('Creating', name: 'creating', desc: '', args: []);
  }

  /// `By using this app for free without an associated Kee Vault account, you are bound by the same terms and privacy policy as a user with an Account.`
  String get freeUserTermsPopup1 {
    return Intl.message(
      'By using this app for free without an associated Kee Vault account, you are bound by the same terms and privacy policy as a user with an Account.',
      name: 'freeUserTermsPopup1',
      desc: '',
      args: [],
    );
  }

  /// `However, some terms will obviously not be relevant to you immediately. To save time, you could skip these sections of the Terms of Service: B - Account Terms, E - Payment, F - Free Trial and G - Cancellation and Termination, although you might wish to review them anyway if you think that you may sign up for an Account one day in the future.`
  String get freeUserTermsPopup2 {
    return Intl.message(
      'However, some terms will obviously not be relevant to you immediately. To save time, you could skip these sections of the Terms of Service: B - Account Terms, E - Payment, F - Free Trial and G - Cancellation and Termination, although you might wish to review them anyway if you think that you may sign up for an Account one day in the future.',
      name: 'freeUserTermsPopup2',
      desc: '',
      args: [],
    );
  }

  /// `You can view the documents here:`
  String get freeUserTermsPopup3 {
    return Intl.message(
      'You can view the documents here:',
      name: 'freeUserTermsPopup3',
      desc: '',
      args: [],
    );
  }

  /// `You will be given a further opportunity to review these documents if you later create a Kee Vault account.`
  String get freeUserTermsPopup4 {
    return Intl.message(
      'You will be given a further opportunity to review these documents if you later create a Kee Vault account.',
      name: 'freeUserTermsPopup4',
      desc: '',
      args: [],
    );
  }

  /// `Please choose a password`
  String get chooseAPassword {
    return Intl.message(
      'Please choose a password',
      name: 'chooseAPassword',
      desc: '',
      args: [],
    );
  }

  /// `Kee Vault supports one free user on your device. The passwords you store into your Vault will be held securely on only this device so you should ensure that you do not delete the App's Data and that you take regular backups.`
  String get localOnlyIntro {
    return Intl.message(
      'Kee Vault supports one free user on your device. The passwords you store into your Vault will be held securely on only this device so you should ensure that you do not delete the App\'s Data and that you take regular backups.',
      name: 'localOnlyIntro',
      desc: '',
      args: [],
    );
  }

  /// `You have no password entries yet. Create one using the + button below. If you have passwords already stored in the standard KDBX (KeePass) format you can import them.`
  String get noEntriesCreateNewInstruction {
    return Intl.message(
      'You have no password entries yet. Create one using the + button below. If you have passwords already stored in the standard KDBX (KeePass) format you can import them.',
      name: 'noEntriesCreateNewInstruction',
      desc: '',
      args: [],
    );
  }

  /// `Enter your other password. This may be the old password you used on this device.`
  String get importUnlockRequired {
    return Intl.message(
      'Enter your other password. This may be the old password you used on this device.',
      name: 'importUnlockRequired',
      desc: '',
      args: [],
    );
  }

  /// `Thanks for signing in to a Kee Vault account. You already had a locally stored Vault on this device.`
  String get importedFree1 {
    return Intl.message(
      'Thanks for signing in to a Kee Vault account. You already had a locally stored Vault on this device.',
      name: 'importedFree1',
      desc: '',
      args: [],
    );
  }

  /// `We have automatically imported your local passwords to a new Group in your Kee Vault account. You may wish to rename the group or manually remove/edit the entries to resolve any duplication. You can read more about this and find more detailed instructions in `
  String get importedFree2 {
    return Intl.message(
      'We have automatically imported your local passwords to a new Group in your Kee Vault account. You may wish to rename the group or manually remove/edit the entries to resolve any duplication. You can read more about this and find more detailed instructions in ',
      name: 'importedFree2',
      desc: '',
      args: [],
    );
  }

  /// `this community forum topic`
  String get thisCommunityForumTopic {
    return Intl.message(
      'this community forum topic',
      name: 'thisCommunityForumTopic',
      desc: '',
      args: [],
    );
  }

  /// `We have imported your passwords to a new Group in your Kee Vault. You may wish to rename the group or manually remove/edit the entries to resolve any duplication. You can read more about this and find more detailed instructions in `
  String get importedManual {
    return Intl.message(
      'We have imported your passwords to a new Group in your Kee Vault. You may wish to rename the group or manually remove/edit the entries to resolve any duplication. You can read more about this and find more detailed instructions in ',
      name: 'importedManual',
      desc: '',
      args: [],
    );
  }

  /// `Import completed`
  String get importComplete {
    return Intl.message(
      'Import completed',
      name: 'importComplete',
      desc: '',
      args: [],
    );
  }

  /// `Continue to your Vault`
  String get importedContinueToVault {
    return Intl.message(
      'Continue to your Vault',
      name: 'importedContinueToVault',
      desc: '',
      args: [],
    );
  }

  /// `Export`
  String get export {
    return Intl.message('Export', name: 'export', desc: '', args: []);
  }

  /// `Import / Export`
  String get importExport {
    return Intl.message(
      'Import / Export',
      name: 'importExport',
      desc: '',
      args: [],
    );
  }

  /// `.kdbx file (Kee Vault, KeePass, etc.)`
  String get importKdbx {
    return Intl.message(
      '.kdbx file (Kee Vault, KeePass, etc.)',
      name: 'importKdbx',
      desc: '',
      args: [],
    );
  }

  /// `We'll try using the same password you have used to open your current Kee Vault. If that doesn't work, you can type in the correct password in a moment.`
  String get willTrySamePasswordFirst {
    return Intl.message(
      'We\'ll try using the same password you have used to open your current Kee Vault. If that doesn\'t work, you can type in the correct password in a moment.',
      name: 'willTrySamePasswordFirst',
      desc: '',
      args: [],
    );
  }

  /// `Kee Vault uses a standard format to securely store your passwords. You are free to export your passwords in this format to create a backup of your data. You can also import additional passwords to your vault from this screen.`
  String get keeVaultFormatExplainer {
    return Intl.message(
      'Kee Vault uses a standard format to securely store your passwords. You are free to export your passwords in this format to create a backup of your data. You can also import additional passwords to your vault from this screen.',
      name: 'keeVaultFormatExplainer',
      desc: '',
      args: [],
    );
  }

  /// `Exports are encrypted and can be unlocked using the same password you use to open your Kee Vault.`
  String get exportUsesCurrentPassword {
    return Intl.message(
      'Exports are encrypted and can be unlocked using the same password you use to open your Kee Vault.',
      name: 'exportUsesCurrentPassword',
      desc: '',
      args: [],
    );
  }

  /// `Remember that Exports do not automatically update. The information stored within and the password required to unlock it does not change after you create the export.`
  String get rememberExportsDoNotUpdate {
    return Intl.message(
      'Remember that Exports do not automatically update. The information stored within and the password required to unlock it does not change after you create the export.',
      name: 'rememberExportsDoNotUpdate',
      desc: '',
      args: [],
    );
  }

  /// `Remember chosen filter group`
  String get rememberFilterGroup {
    return Intl.message(
      'Remember chosen filter group',
      name: 'rememberFilterGroup',
      desc: '',
      args: [],
    );
  }

  /// `Show`
  String get show {
    return Intl.message('Show', name: 'show', desc: '', args: []);
  }

  /// `Hide`
  String get hide {
    return Intl.message('Hide', name: 'hide', desc: '', args: []);
  }

  /// `Reset entry to this state`
  String get resetEntryToThis {
    return Intl.message(
      'Reset entry to this state',
      name: 'resetEntryToThis',
      desc: '',
      args: [],
    );
  }

  /// `Entry history`
  String get entryHistory {
    return Intl.message(
      'Entry history',
      name: 'entryHistory',
      desc: '',
      args: [],
    );
  }

  /// `Old versions of this entry are listed below. If you need to revert to an older version, we will automatically add your latest saved version to this list.`
  String get entryHistoryExplainer {
    return Intl.message(
      'Old versions of this entry are listed below. If you need to revert to an older version, we will automatically add your latest saved version to this list.',
      name: 'entryHistoryExplainer',
      desc: '',
      args: [],
    );
  }

  /// `Your unsaved changes will be permanently lost if you change to this older version now. Do you want to discard your changes?`
  String get revertUnsavedWarning {
    return Intl.message(
      'Your unsaved changes will be permanently lost if you change to this older version now. Do you want to discard your changes?',
      name: 'revertUnsavedWarning',
      desc: '',
      args: [],
    );
  }

  /// `Medium-sized file attachments like this one are allowed. However, including more than a small number of them in your Vault will significantly slow down common tasks such as signing-in to your Vault and saving changes. Try to keep your attachments below 20KB`
  String get entryAttachmentSizeWarning {
    return Intl.message(
      'Medium-sized file attachments like this one are allowed. However, including more than a small number of them in your Vault will significantly slow down common tasks such as signing-in to your Vault and saving changes. Try to keep your attachments below 20KB',
      name: 'entryAttachmentSizeWarning',
      desc: '',
      args: [],
    );
  }

  /// `Large-sized file attachments like this one are not allowed because including them in your Vault will significantly slow down common tasks such as signing-in to your Vault and saving changes. Keep your attachments to a maximum of 250KB`
  String get entryAttachmentSizeError {
    return Intl.message(
      'Large-sized file attachments like this one are not allowed because including them in your Vault will significantly slow down common tasks such as signing-in to your Vault and saving changes. Keep your attachments to a maximum of 250KB',
      name: 'entryAttachmentSizeError',
      desc: '',
      args: [],
    );
  }

  /// `Add small attachment`
  String get addAttachment {
    return Intl.message(
      'Add small attachment',
      name: 'addAttachment',
      desc: '',
      args: [],
    );
  }

  /// `{count} bytes`
  String sizeBytes(Object count) {
    return Intl.message(
      '$count bytes',
      name: 'sizeBytes',
      desc: '',
      args: [count],
    );
  }

  /// `Delete attachment`
  String get deleteAttachment {
    return Intl.message(
      'Delete attachment',
      name: 'deleteAttachment',
      desc: '',
      args: [],
    );
  }

  /// `Share`
  String get share {
    return Intl.message('Share', name: 'share', desc: '', args: []);
  }

  /// `Are you sure you want to delete {name}`
  String attachmentConfirmDelete(Object name) {
    return Intl.message(
      'Are you sure you want to delete $name',
      name: 'attachmentConfirmDelete',
      desc: '',
      args: [name],
    );
  }

  /// `Delete`
  String get delete {
    return Intl.message('Delete', name: 'delete', desc: '', args: []);
  }

  /// `Permission error`
  String get permissionError {
    return Intl.message(
      'Permission error',
      name: 'permissionError',
      desc: '',
      args: [],
    );
  }

  /// `Sorry, we can't {action} unless you grant us permission. Please grant the permission in your settings and then try again.`
  String permissionDeniedPermanentlyError(Object action) {
    return Intl.message(
      'Sorry, we can\'t $action unless you grant us permission. Please grant the permission in your settings and then try again.',
      name: 'permissionDeniedPermanentlyError',
      desc: '',
      args: [action],
    );
  }

  /// `Cancel {action}`
  String cancelExportOrImport(Object action) {
    return Intl.message(
      'Cancel $action',
      name: 'cancelExportOrImport',
      desc: '',
      args: [action],
    );
  }

  /// `Open settings`
  String get openSettings {
    return Intl.message(
      'Open settings',
      name: 'openSettings',
      desc: '',
      args: [],
    );
  }

  /// `Sorry, we can't {action} unless you grant us permission. Please try again.`
  String permissionDeniedError(Object action) {
    return Intl.message(
      'Sorry, we can\'t $action unless you grant us permission. Please try again.',
      name: 'permissionDeniedError',
      desc: '',
      args: [action],
    );
  }

  /// `Export error`
  String get exportError {
    return Intl.message(
      'Export error',
      name: 'exportError',
      desc: '',
      args: [],
    );
  }

  /// `Import error`
  String get importError {
    return Intl.message(
      'Import error',
      name: 'importError',
      desc: '',
      args: [],
    );
  }

  /// `Sorry, we were unable to export to this location. Please check that you have enabled the necessary permissions for Kee Vault to access the file. If you still have problems please report it on the community forum along with full details of your device so that we can investigate whether we can add support for your particular device in future.`
  String get exportErrorDetails {
    return Intl.message(
      'Sorry, we were unable to export to this location. Please check that you have enabled the necessary permissions for Kee Vault to access the file. If you still have problems please report it on the community forum along with full details of your device so that we can investigate whether we can add support for your particular device in future.',
      name: 'exportErrorDetails',
      desc: '',
      args: [],
    );
  }

  /// `Sorry, we were unable to import this file. Please check that it is a valid KDBX file and that you have enabled the necessary permissions for Kee Vault to access the file. If you still have problems please report it on the community forum along with full details of your device so that we can investigate whether we can add support for your particular device in future.`
  String get importErrorDetails {
    return Intl.message(
      'Sorry, we were unable to import this file. Please check that it is a valid KDBX file and that you have enabled the necessary permissions for Kee Vault to access the file. If you still have problems please report it on the community forum along with full details of your device so that we can investigate whether we can add support for your particular device in future.',
      name: 'importErrorDetails',
      desc: '',
      args: [],
    );
  }

  /// `Sorry, we were unable to import this KDBX file. You probably need to save it in a different way. More details: `
  String get importErrorKdbx {
    return Intl.message(
      'Sorry, we were unable to import this KDBX file. You probably need to save it in a different way. More details: ',
      name: 'importErrorKdbx',
      desc: '',
      args: [],
    );
  }

  /// `We export the latest saved version of your Kee Vault. You may want to save your current changes before exporting.`
  String get exportDirtyFileWarning {
    return Intl.message(
      'We export the latest saved version of your Kee Vault. You may want to save your current changes before exporting.',
      name: 'exportDirtyFileWarning',
      desc: '',
      args: [],
    );
  }

  /// `Export anyway`
  String get exportAnyway {
    return Intl.message(
      'Export anyway',
      name: 'exportAnyway',
      desc: '',
      args: [],
    );
  }

  /// `Incorrect file`
  String get incorrectFile {
    return Intl.message(
      'Incorrect file',
      name: 'incorrectFile',
      desc: '',
      args: [],
    );
  }

  /// `Please select a KDBX file.`
  String get selectKdbxFile {
    return Intl.message(
      'Please select a KDBX file.',
      name: 'selectKdbxFile',
      desc: '',
      args: [],
    );
  }

  /// `Invalid TOTP code`
  String get otpManualError {
    return Intl.message(
      'Invalid TOTP code',
      name: 'otpManualError',
      desc: '',
      args: [],
    );
  }

  /// `You did not enter a valid TOTP base32 code. Please try again.`
  String get otpManualErrorBody {
    return Intl.message(
      'You did not enter a valid TOTP base32 code. Please try again.',
      name: 'otpManualErrorBody',
      desc: '',
      args: [],
    );
  }

  /// `Time-based One Time Password`
  String get otpManualTitle {
    return Intl.message(
      'Time-based One Time Password',
      name: 'otpManualTitle',
      desc: '',
      args: [],
    );
  }

  /// `TOTP code (base32 format)`
  String get otpCodeLabel {
    return Intl.message(
      'TOTP code (base32 format)',
      name: 'otpCodeLabel',
      desc: '',
      args: [],
    );
  }

  /// `Sorry, your device did not allow us to open the settings for this app. Please use your device settings app to find and change the permissions settings for Kee Vault and then return here to try again.`
  String get permissionSettingsOpenError {
    return Intl.message(
      'Sorry, your device did not allow us to open the settings for this app. Please use your device settings app to find and change the permissions settings for Kee Vault and then return here to try again.',
      name: 'permissionSettingsOpenError',
      desc: '',
      args: [],
    );
  }

  /// `Add field`
  String get addField {
    return Intl.message('Add field', name: 'addField', desc: '', args: []);
  }

  /// `Add TOTP / 2FA secret`
  String get addTOTPSecret {
    return Intl.message(
      'Add TOTP / 2FA secret',
      name: 'addTOTPSecret',
      desc: '',
      args: [],
    );
  }

  /// `Exported`
  String get exported {
    return Intl.message('Exported', name: 'exported', desc: '', args: []);
  }

  /// `Visit the forum`
  String get visitTheForum {
    return Intl.message(
      'Visit the forum',
      name: 'visitTheForum',
      desc: '',
      args: [],
    );
  }

  /// `Enter a number between {x} and {y}`
  String enterNumberBetweenXAndY(Object x, Object y) {
    return Intl.message(
      'Enter a number between $x and $y',
      name: 'enterNumberBetweenXAndY',
      desc: '',
      args: [x, y],
    );
  }

  /// `Require full password every (days)`
  String get requireFullPasswordEvery {
    return Intl.message(
      'Require full password every (days)',
      name: 'requireFullPasswordEvery',
      desc: '',
      args: [],
    );
  }

  /// `Automatically sign-in for (seconds)`
  String get automaticallySignInFor {
    return Intl.message(
      'Automatically sign-in for (seconds)',
      name: 'automaticallySignInFor',
      desc: '',
      args: [],
    );
  }

  /// `To access your passwords please confirm it's you`
  String get confirmItsYou {
    return Intl.message(
      'To access your passwords please confirm it\'s you',
      name: 'confirmItsYou',
      desc: '',
      args: [],
    );
  }

  /// `Remember your Vault password?`
  String get rememberVaultPassword {
    return Intl.message(
      'Remember your Vault password?',
      name: 'rememberVaultPassword',
      desc: '',
      args: [],
    );
  }

  /// `Access Kee Vault faster by protecting your password with biometrics or your device {PINname}`
  String biometricsStoreDescription(Object PINname) {
    return Intl.message(
      'Access Kee Vault faster by protecting your password with biometrics or your device $PINname',
      name: 'biometricsStoreDescription',
      desc: '',
      args: [PINname],
    );
  }

  /// `Hexadecimal`
  String get hexadecimal {
    return Intl.message('Hexadecimal', name: 'hexadecimal', desc: '', args: []);
  }

  /// `Share/view logs`
  String get openLogConsole {
    return Intl.message(
      'Share/view logs',
      name: 'openLogConsole',
      desc: '',
      args: [],
    );
  }

  /// `Autofilling`
  String get autofilling {
    return Intl.message('Autofilling', name: 'autofilling', desc: '', args: []);
  }

  /// `attach a file`
  String get permissionReasonAttachFile {
    return Intl.message(
      'attach a file',
      name: 'permissionReasonAttachFile',
      desc: '',
      args: [],
    );
  }

  /// `quickly scan QR codes (barcodes)`
  String get permissionReasonScanBarcodes {
    return Intl.message(
      'quickly scan QR codes (barcodes)',
      name: 'permissionReasonScanBarcodes',
      desc: '',
      args: [],
    );
  }

  /// `Attachment error`
  String get attachmentError {
    return Intl.message(
      'Attachment error',
      name: 'attachmentError',
      desc: '',
      args: [],
    );
  }

  /// `Sorry, we were unable to attach this file. Please check that you have enabled the necessary permissions for Kee Vault to access the file. If you still have problems please report it on the community forum along with full details of your device so that we can investigate whether we can add support for your particular device in future.`
  String get attachmentErrorDetails {
    return Intl.message(
      'Sorry, we were unable to attach this file. Please check that you have enabled the necessary permissions for Kee Vault to access the file. If you still have problems please report it on the community forum along with full details of your device so that we can investigate whether we can add support for your particular device in future.',
      name: 'attachmentErrorDetails',
      desc: '',
      args: [],
    );
  }

  /// ` : A field in this entry is corrupt. Please check the 'Help > Console log' for details.`
  String get errorCorruptField {
    return Intl.message(
      ' : A field in this entry is corrupt. Please check the \'Help > Console log\' for details.',
      name: 'errorCorruptField',
      desc: '',
      args: [],
    );
  }

  /// `Got it`
  String get gotIt {
    return Intl.message('Got it', name: 'gotIt', desc: '', args: []);
  }

  /// `Your password entries`
  String get yourPasswordEntries {
    return Intl.message(
      'Your password entries',
      name: 'yourPasswordEntries',
      desc: '',
      args: [],
    );
  }

  /// `\nSort your entries`
  String get introSortYourEntries {
    return Intl.message(
      '\nSort your entries',
      name: 'introSortYourEntries',
      desc: '',
      args: [],
    );
  }

  /// `\nFilter by group, label, colour and text`
  String get introFilter {
    return Intl.message(
      '\nFilter by group, label, colour and text',
      name: 'introFilter',
      desc: '',
      args: [],
    );
  }

  /// `View Entries`
  String get viewEntries {
    return Intl.message(
      'View Entries',
      name: 'viewEntries',
      desc: '',
      args: [],
    );
  }

  /// `Create secure password`
  String get createSecurePassword {
    return Intl.message(
      'Create secure password',
      name: 'createSecurePassword',
      desc: '',
      args: [],
    );
  }

  /// `Renaming field`
  String get renamingField {
    return Intl.message(
      'Renaming field',
      name: 'renamingField',
      desc: '',
      args: [],
    );
  }

  /// `Enter the new name for the field`
  String get renameFieldEnterNewName {
    return Intl.message(
      'Enter the new name for the field',
      name: 'renameFieldEnterNewName',
      desc: '',
      args: [],
    );
  }

  /// `Copy Secret`
  String get copySecret {
    return Intl.message('Copy Secret', name: 'copySecret', desc: '', args: []);
  }

  /// `New URL (include https://)`
  String get entryIntegrationHintNewUrl {
    return Intl.message(
      'New URL (include https://)',
      name: 'entryIntegrationHintNewUrl',
      desc: '',
      args: [],
    );
  }

  /// `New ID (e.g. com.example... )`
  String get entryIntegrationHintNewId {
    return Intl.message(
      'New ID (e.g. com.example... )',
      name: 'entryIntegrationHintNewId',
      desc: '',
      args: [],
    );
  }

  /// `Protected field. Click to reveal.`
  String get protectedClickToReveal {
    return Intl.message(
      'Protected field. Click to reveal.',
      name: 'protectedClickToReveal',
      desc: '',
      args: [],
    );
  }

  /// `Show protected field`
  String get showProtectedField {
    return Intl.message(
      'Show protected field',
      name: 'showProtectedField',
      desc: '',
      args: [],
    );
  }

  /// `Renaming preset`
  String get renamingPreset {
    return Intl.message(
      'Renaming preset',
      name: 'renamingPreset',
      desc: '',
      args: [],
    );
  }

  /// `Enter the new name for the preset`
  String get enterNewPresetName {
    return Intl.message(
      'Enter the new name for the preset',
      name: 'enterNewPresetName',
      desc: '',
      args: [],
    );
  }

  /// `This name is used by a built-in preset. Please choose a different name.`
  String get presetNameReserved {
    return Intl.message(
      'This name is used by a built-in preset. Please choose a different name.',
      name: 'presetNameReserved',
      desc: '',
      args: [],
    );
  }

  /// `Search`
  String get search {
    return Intl.message('Search', name: 'search', desc: '', args: []);
  }

  /// `name`
  String get name {
    return Intl.message('name', name: 'name', desc: '', args: []);
  }

  /// `title`
  String get title {
    return Intl.message('title', name: 'title', desc: '', args: []);
  }

  /// `user`
  String get user {
    return Intl.message('user', name: 'user', desc: '', args: []);
  }

  /// `User/Email`
  String get userEmail {
    return Intl.message('User/Email', name: 'userEmail', desc: '', args: []);
  }

  /// `group`
  String get group {
    return Intl.message('group', name: 'group', desc: '', args: []);
  }

  /// `Confirm changes`
  String get saveChanges {
    return Intl.message(
      'Confirm changes',
      name: 'saveChanges',
      desc: '',
      args: [],
    );
  }

  /// `Discard changes`
  String get discardChanges {
    return Intl.message(
      'Discard changes',
      name: 'discardChanges',
      desc: '',
      args: [],
    );
  }

  /// `Help`
  String get help {
    return Intl.message('Help', name: 'help', desc: '', args: []);
  }

  /// `Settings`
  String get settings {
    return Intl.message('Settings', name: 'settings', desc: '', args: []);
  }

  /// `Bin`
  String get menuTrash {
    return Intl.message('Bin', name: 'menuTrash', desc: '', args: []);
  }

  /// `General`
  String get menuSetGeneral {
    return Intl.message('General', name: 'menuSetGeneral', desc: '', args: []);
  }

  /// `Empty Bin`
  String get menuEmptyTrash {
    return Intl.message(
      'Empty Bin',
      name: 'menuEmptyTrash',
      desc: '',
      args: [],
    );
  }

  /// `Empty Bin?`
  String get menuEmptyTrashAlert {
    return Intl.message(
      'Empty Bin?',
      name: 'menuEmptyTrashAlert',
      desc: '',
      args: [],
    );
  }

  /// `You will not be able to get the entries back`
  String get menuEmptyTrashAlertBody {
    return Intl.message(
      'You will not be able to get the entries back',
      name: 'menuEmptyTrashAlertBody',
      desc: '',
      args: [],
    );
  }

  /// `Yes`
  String get alertYes {
    return Intl.message('Yes', name: 'alertYes', desc: '', args: []);
  }

  /// `No`
  String get alertNo {
    return Intl.message('No', name: 'alertNo', desc: '', args: []);
  }

  /// `OK`
  String get alertOk {
    return Intl.message('OK', name: 'alertOk', desc: '', args: []);
  }

  /// `Cancel`
  String get alertCancel {
    return Intl.message('Cancel', name: 'alertCancel', desc: '', args: []);
  }

  /// `Copy`
  String get alertCopy {
    return Intl.message('Copy', name: 'alertCopy', desc: '', args: []);
  }

  /// `Close`
  String get alertClose {
    return Intl.message('Close', name: 'alertClose', desc: '', args: []);
  }

  /// `Generate`
  String get footerTitleGen {
    return Intl.message('Generate', name: 'footerTitleGen', desc: '', args: []);
  }

  /// `Length`
  String get genLen {
    return Intl.message('Length', name: 'genLen', desc: '', args: []);
  }

  /// `Pronounceable`
  String get genPresetPronounceable {
    return Intl.message(
      'Pronounceable',
      name: 'genPresetPronounceable',
      desc: '',
      args: [],
    );
  }

  /// `Medium security`
  String get genPresetMed {
    return Intl.message(
      'Medium security',
      name: 'genPresetMed',
      desc: '',
      args: [],
    );
  }

  /// `High security`
  String get genPresetHigh {
    return Intl.message(
      'High security',
      name: 'genPresetHigh',
      desc: '',
      args: [],
    );
  }

  /// `Very high security`
  String get genPresetVeryHigh {
    return Intl.message(
      'Very high security',
      name: 'genPresetVeryHigh',
      desc: '',
      args: [],
    );
  }

  /// `4-digit PIN`
  String get genPresetPin4 {
    return Intl.message(
      '4-digit PIN',
      name: 'genPresetPin4',
      desc: '',
      args: [],
    );
  }

  /// `MAC address`
  String get genPresetMac {
    return Intl.message(
      'MAC address',
      name: 'genPresetMac',
      desc: '',
      args: [],
    );
  }

  /// `Rename`
  String get tagRename {
    return Intl.message('Rename', name: 'tagRename', desc: '', args: []);
  }

  /// `Generator Presets`
  String get genPsTitle {
    return Intl.message(
      'Generator Presets',
      name: 'genPsTitle',
      desc: '',
      args: [],
    );
  }

  /// `Delete preset`
  String get genPsDelete {
    return Intl.message(
      'Delete preset',
      name: 'genPsDelete',
      desc: '',
      args: [],
    );
  }

  /// `Selected by default`
  String get genPsDefault {
    return Intl.message(
      'Selected by default',
      name: 'genPsDefault',
      desc: '',
      args: [],
    );
  }

  /// `Uppercase latin letters`
  String get genPsUpper {
    return Intl.message(
      'Uppercase latin letters',
      name: 'genPsUpper',
      desc: '',
      args: [],
    );
  }

  /// `Lowercase latin letters`
  String get genPsLower {
    return Intl.message(
      'Lowercase latin letters',
      name: 'genPsLower',
      desc: '',
      args: [],
    );
  }

  /// `Digits`
  String get genPsDigits {
    return Intl.message('Digits', name: 'genPsDigits', desc: '', args: []);
  }

  /// `Special symbols`
  String get genPsSpecial {
    return Intl.message(
      'Special symbols',
      name: 'genPsSpecial',
      desc: '',
      args: [],
    );
  }

  /// `Brackets`
  String get genPsBrackets {
    return Intl.message('Brackets', name: 'genPsBrackets', desc: '', args: []);
  }

  /// `High ASCII characters`
  String get genPsHigh {
    return Intl.message(
      'High ASCII characters',
      name: 'genPsHigh',
      desc: '',
      args: [],
    );
  }

  /// `Ambiguous symbols`
  String get genPsAmbiguous {
    return Intl.message(
      'Ambiguous symbols',
      name: 'genPsAmbiguous',
      desc: '',
      args: [],
    );
  }

  /// `Match case`
  String get searchCase {
    return Intl.message('Match case', name: 'searchCase', desc: '', args: []);
  }

  /// `RegEx`
  String get searchRegex {
    return Intl.message('RegEx', name: 'searchRegex', desc: '', args: []);
  }

  /// `URL`
  String get openUrl {
    return Intl.message('URL', name: 'openUrl', desc: '', args: []);
  }

  /// `Error`
  String get openError {
    return Intl.message('Error', name: 'openError', desc: '', args: []);
  }

  /// `Revert to state`
  String get detHistoryRevert {
    return Intl.message(
      'Revert to state',
      name: 'detHistoryRevert',
      desc: '',
      args: [],
    );
  }

  /// `Revert to this history state?`
  String get detHistoryRevertAlert {
    return Intl.message(
      'Revert to this history state?',
      name: 'detHistoryRevertAlert',
      desc: '',
      args: [],
    );
  }

  /// `Change icon`
  String get detSetIcon {
    return Intl.message('Change icon', name: 'detSetIcon', desc: '', args: []);
  }

  /// `Delete`
  String get detDelEntry {
    return Intl.message('Delete', name: 'detDelEntry', desc: '', args: []);
  }

  /// `Delete permanently`
  String get detDelEntryPerm {
    return Intl.message(
      'Delete permanently',
      name: 'detDelEntryPerm',
      desc: '',
      args: [],
    );
  }

  /// `Group`
  String get detGroup {
    return Intl.message('Group', name: 'detGroup', desc: '', args: []);
  }

  /// `Created`
  String get detCreated {
    return Intl.message('Created', name: 'detCreated', desc: '', args: []);
  }

  /// `Updated`
  String get detUpdated {
    return Intl.message('Updated', name: 'detUpdated', desc: '', args: []);
  }

  /// `Expires at`
  String get detExpires {
    return Intl.message('Expires at', name: 'detExpires', desc: '', args: []);
  }

  /// `Never`
  String get detExpiresNever {
    return Intl.message('Never', name: 'detExpiresNever', desc: '', args: []);
  }

  /// `Clear expiry date`
  String get detExpiresClear {
    return Intl.message(
      'Clear expiry date',
      name: 'detExpiresClear',
      desc: '',
      args: [],
    );
  }

  /// `New Field`
  String get detNetField {
    return Intl.message('New Field', name: 'detNetField', desc: '', args: []);
  }

  /// `Copied`
  String get detFieldCopied {
    return Intl.message('Copied', name: 'detFieldCopied', desc: '', args: []);
  }

  /// `"One Time Passwords" (OTP) are a feature some websites offer to improve security. It is a type of Two/Multi Factor Authentication (2FA/MFA).`
  String get otpExplainer1 {
    return Intl.message(
      '"One Time Passwords" (OTP) are a feature some websites offer to improve security. It is a type of Two/Multi Factor Authentication (2FA/MFA).',
      name: 'otpExplainer1',
      desc: '',
      args: [],
    );
  }

  /// `Enter code manually`
  String get detSetupOtpManualButton {
    return Intl.message(
      'Enter code manually',
      name: 'detSetupOtpManualButton',
      desc: '',
      args: [],
    );
  }

  /// `QR code scan error`
  String get detOtpQrError {
    return Intl.message(
      'QR code scan error',
      name: 'detOtpQrError',
      desc: '',
      args: [],
    );
  }

  /// `Sorry, we could not read the QR code, please try once again or contact the app authors with error details.`
  String get detOtpQrErrorBody {
    return Intl.message(
      'Sorry, we could not read the QR code, please try once again or contact the app authors with error details.',
      name: 'detOtpQrErrorBody',
      desc: '',
      args: [],
    );
  }

  /// `Wrong QR code`
  String get detOtpQrWrong {
    return Intl.message(
      'Wrong QR code',
      name: 'detOtpQrWrong',
      desc: '',
      args: [],
    );
  }

  /// `Your QR code was successfully scanned but it doesn't contain one-time password data.`
  String get detOtpQrWrongBody {
    return Intl.message(
      'Your QR code was successfully scanned but it doesn\'t contain one-time password data.',
      name: 'detOtpQrWrongBody',
      desc: '',
      args: [],
    );
  }

  /// `You have unsaved changes that will be lost. Continue?`
  String get appCannotLock {
    return Intl.message(
      'You have unsaved changes that will be lost. Continue?',
      name: 'appCannotLock',
      desc: '',
      args: [],
    );
  }

  /// `Theme`
  String get setGenTheme {
    return Intl.message('Theme', name: 'setGenTheme', desc: '', args: []);
  }

  /// `Light`
  String get setGenThemeLt {
    return Intl.message('Light', name: 'setGenThemeLt', desc: '', args: []);
  }

  /// `Dark`
  String get setGenThemeDk {
    return Intl.message('Dark', name: 'setGenThemeDk', desc: '', args: []);
  }

  /// `Default`
  String get setGenTitlebarStyleDefault {
    return Intl.message(
      'Default',
      name: 'setGenTitlebarStyleDefault',
      desc: '',
      args: [],
    );
  }

  /// `Show entries from all subgroups`
  String get setGenShowSubgroups {
    return Intl.message(
      'Show entries from all subgroups',
      name: 'setGenShowSubgroups',
      desc: '',
      args: [],
    );
  }

  /// `Passwords don't match, please type them again`
  String get setFilePassNotMatch {
    return Intl.message(
      'Passwords don\'t match, please type them again',
      name: 'setFilePassNotMatch',
      desc: '',
      args: [],
    );
  }

  /// `Sign in`
  String get signin {
    return Intl.message('Sign in', name: 'signin', desc: '', args: []);
  }

  /// `Sign out`
  String get signout {
    return Intl.message('Sign out', name: 'signout', desc: '', args: []);
  }

  /// `New User`
  String get newUser {
    return Intl.message('New User', name: 'newUser', desc: '', args: []);
  }

  /// `Existing User`
  String get existingUser {
    return Intl.message(
      'Existing User',
      name: 'existingUser',
      desc: '',
      args: [],
    );
  }

  /// `Register`
  String get register {
    return Intl.message('Register', name: 'register', desc: '', args: []);
  }

  /// `Create my Vault`
  String get createVault {
    return Intl.message(
      'Create my Vault',
      name: 'createVault',
      desc: '',
      args: [],
    );
  }

  /// `Back`
  String get back {
    return Intl.message('Back', name: 'back', desc: '', args: []);
  }

  /// `Choose a secure password to protect your Kee Vault. There are no "requirements" so just make it as strong as you can. Only you will know this password - it never leaves your device. It can not be reset so you must not forget it, but you can change it when you're signed in to Kee Vault.`
  String get registrationBlurb1 {
    return Intl.message(
      'Choose a secure password to protect your Kee Vault. There are no "requirements" so just make it as strong as you can. Only you will know this password - it never leaves your device. It can not be reset so you must not forget it, but you can change it when you\'re signed in to Kee Vault.',
      name: 'registrationBlurb1',
      desc: '',
      args: [],
    );
  }

  /// `New password`
  String get newPassword {
    return Intl.message(
      'New password',
      name: 'newPassword',
      desc: '',
      args: [],
    );
  }

  /// `New password (please repeat)`
  String get newPasswordRepeat {
    return Intl.message(
      'New password (please repeat)',
      name: 'newPasswordRepeat',
      desc: '',
      args: [],
    );
  }

  /// `Password (please repeat)`
  String get passwordRepeat {
    return Intl.message(
      'Password (please repeat)',
      name: 'passwordRepeat',
      desc: '',
      args: [],
    );
  }

  /// `Change email preferences`
  String get changeEmailPrefs {
    return Intl.message(
      'Change email preferences',
      name: 'changeEmailPrefs',
      desc: '',
      args: [],
    );
  }

  /// `Change or Cancel Subscription`
  String get changeCancelSubscription {
    return Intl.message(
      'Change or Cancel Subscription',
      name: 'changeCancelSubscription',
      desc: '',
      args: [],
    );
  }

  /// `Cancellation notes: If you cancel your subscription, once your current subscription term ends, we will delete your account in a way that protects your data at all times. After some time, your Kee Vault data will be permanently deleted so you must make sure that you have exported the latest copy of your data before you cancel your subscription. To continue using the app as a free user, you must first export your data to a KDBX file, then uninstall and reinstall the app. You can then import the exported KDBX file once you start using the app again as a free user. We recommend you plan carefully to minimise your risk of data loss.`
  String get subscriptionCancellationNotes {
    return Intl.message(
      'Cancellation notes: If you cancel your subscription, once your current subscription term ends, we will delete your account in a way that protects your data at all times. After some time, your Kee Vault data will be permanently deleted so you must make sure that you have exported the latest copy of your data before you cancel your subscription. To continue using the app as a free user, you must first export your data to a KDBX file, then uninstall and reinstall the app. You can then import the exported KDBX file once you start using the app again as a free user. We recommend you plan carefully to minimise your risk of data loss.',
      name: 'subscriptionCancellationNotes',
      desc: '',
      args: [],
    );
  }

  /// `You don't need to delete your account. If you want to cancel your subscription, just do that using the information above. We'll then automatically delete your account, but if you really want to take additional steps to request the deletion of your account, we have created a way for you to do this on our website, which you can access by using the button below.`
  String get accountDeletionNotes {
    return Intl.message(
      'You don\'t need to delete your account. If you want to cancel your subscription, just do that using the information above. We\'ll then automatically delete your account, but if you really want to take additional steps to request the deletion of your account, we have created a way for you to do this on our website, which you can access by using the button below.',
      name: 'accountDeletionNotes',
      desc: '',
      args: [],
    );
  }

  /// `Delete Account`
  String get deleteAccount {
    return Intl.message(
      'Delete Account',
      name: 'deleteAccount',
      desc: '',
      args: [],
    );
  }

  /// `Your Subscription`
  String get yourSubscription {
    return Intl.message(
      'Your Subscription',
      name: 'yourSubscription',
      desc: '',
      args: [],
    );
  }

  /// `You are not signed in so we cannot proceed. Try returning to the app home page or kill and re-open the app if you are having trouble reaching the sign-in screen again.`
  String get settingsNotSignedInError {
    return Intl.message(
      'You are not signed in so we cannot proceed. Try returning to the app home page or kill and re-open the app if you are having trouble reaching the sign-in screen again.',
      name: 'settingsNotSignedInError',
      desc: '',
      args: [],
    );
  }

  /// `Sign in failed because the response we received from the server indicates that it may be compromised. The most likely explanation is that someone near you or at your internet service provider is attempting to interfere with the secure connection and connect you to a malicious server (A Miscreant In The Middle attack). Find a different internet connection immediately, shut down the Kee Vault app and try again. If it keeps happening, your local device may be compromised. The security of your Kee Vault remains intact so you need not panic. More information about the error is available at https://forum.kee.pm/`
  String get serverMITMWarning {
    return Intl.message(
      'Sign in failed because the response we received from the server indicates that it may be compromised. The most likely explanation is that someone near you or at your internet service provider is attempting to interfere with the secure connection and connect you to a malicious server (A Miscreant In The Middle attack). Find a different internet connection immediately, shut down the Kee Vault app and try again. If it keeps happening, your local device may be compromised. The security of your Kee Vault remains intact so you need not panic. More information about the error is available at https://forum.kee.pm/',
      name: 'serverMITMWarning',
      desc: '',
      args: [],
    );
  }

  /// `Import`
  String get import {
    return Intl.message('Import', name: 'import', desc: '', args: []);
  }

  /// `Kee Vault can import directly from the password managers listed below.`
  String get importOtherInstructions1 {
    return Intl.message(
      'Kee Vault can import directly from the password managers listed below.',
      name: 'importOtherInstructions1',
      desc: '',
      args: [],
    );
  }

  /// `Your app isn't listed? Export a CSV file and use the CSV option, or use KeePass to convert it to KDBX.`
  String get importOtherInstructions4 {
    return Intl.message(
      'Your app isn\'t listed? Export a CSV file and use the CSV option, or use KeePass to convert it to KDBX.',
      name: 'importOtherInstructions4',
      desc: '',
      args: [],
    );
  }

  /// `Domain`
  String get domain {
    return Intl.message('Domain', name: 'domain', desc: '', args: []);
  }

  /// `Exact`
  String get exact {
    return Intl.message('Exact', name: 'exact', desc: '', args: []);
  }

  /// `Hostname`
  String get hostname {
    return Intl.message('Hostname', name: 'hostname', desc: '', args: []);
  }

  /// `Minimum accuracy for a URL match`
  String get minURLMatchAccuracy {
    return Intl.message(
      'Minimum accuracy for a URL match',
      name: 'minURLMatchAccuracy',
      desc: '',
      args: [],
    );
  }

  /// `Text`
  String get text {
    return Intl.message('Text', name: 'text', desc: '', args: []);
  }

  /// `Field name`
  String get fieldName {
    return Intl.message('Field name', name: 'fieldName', desc: '', args: []);
  }

  /// `Enabled`
  String get enabled {
    return Intl.message('Enabled', name: 'enabled', desc: '', args: []);
  }

  /// `Disabled`
  String get disabled {
    return Intl.message('Disabled', name: 'disabled', desc: '', args: []);
  }

  /// `Protect field`
  String get protectField {
    return Intl.message(
      'Protect field',
      name: 'protectField',
      desc: '',
      args: [],
    );
  }

  /// `Unprotect field`
  String get unprotectField {
    return Intl.message(
      'Unprotect field',
      name: 'unprotectField',
      desc: '',
      args: [],
    );
  }

  /// `Apply`
  String get apply {
    return Intl.message('Apply', name: 'apply', desc: '', args: []);
  }

  /// `Saving...`
  String get saveExplainerAlertTitle {
    return Intl.message(
      'Saving...',
      name: 'saveExplainerAlertTitle',
      desc: '',
      args: [],
    );
  }

  /// `Create new entry`
  String get createNewEntry {
    return Intl.message(
      'Create new entry',
      name: 'createNewEntry',
      desc: '',
      args: [],
    );
  }

  /// `Check the new entry below, then tap Save to add it to your vault. It has not been saved yet.`
  String get autofillSaveHeaderTrusted {
    return Intl.message(
      'Check the new entry below, then tap Save to add it to your vault. It has not been saved yet.',
      name: 'autofillSaveHeaderTrusted',
      desc: '',
      args: [],
    );
  }

  /// `This entry has not been saved. Kee Vault could not verify the app or website that asked to save it, so it has not been linked to this entry. Only tap Save if you are sure it is genuine.`
  String get autofillSaveHeaderUntrusted {
    return Intl.message(
      'This entry has not been saved. Kee Vault could not verify the app or website that asked to save it, so it has not been linked to this entry. Only tap Save if you are sure it is genuine.',
      name: 'autofillSaveHeaderUntrusted',
      desc: '',
      args: [],
    );
  }

  /// `This entry has not been saved. Kee Vault could not fully verify the app or website that asked to save it, so only the parts that could be verified have been linked to this entry. Only tap Save if you are sure it is genuine.`
  String get autofillSaveHeaderPartlyTrusted {
    return Intl.message(
      'This entry has not been saved. Kee Vault could not fully verify the app or website that asked to save it, so only the parts that could be verified have been linked to this entry. Only tap Save if you are sure it is genuine.',
      name: 'autofillSaveHeaderPartlyTrusted',
      desc: '',
      args: [],
    );
  }

  /// `Android reported the same value for the username and password. Check both before saving.`
  String get autofillSaveSameValueNotice {
    return Intl.message(
      'Android reported the same value for the username and password. Check both before saving.',
      name: 'autofillSaveSameValueNotice',
      desc: '',
      args: [],
    );
  }

  /// `Do you want to save this new entry?`
  String get autofillSaveEntryQuestion {
    return Intl.message(
      'Do you want to save this new entry?',
      name: 'autofillSaveEntryQuestion',
      desc: '',
      args: [],
    );
  }

  /// `Offer to save passwords`
  String get offerToSave {
    return Intl.message(
      'Offer to save passwords',
      name: 'offerToSave',
      desc: '',
      args: [],
    );
  }

  /// `Subscription expired`
  String get subscriptionExpired {
    return Intl.message(
      'Subscription expired',
      name: 'subscriptionExpired',
      desc: '',
      args: [],
    );
  }

  /// `Your subscription or trial period has ended. Provide up to date payment details and re-enable your subscription on the Kee Vault Account Management web site.`
  String get subscriptionExpiredDetails {
    return Intl.message(
      'Your subscription or trial period has ended. Provide up to date payment details and re-enable your subscription on the Kee Vault Account Management web site.',
      name: 'subscriptionExpiredDetails',
      desc: '',
      args: [],
    );
  }

  /// `Your subscription or trial period has ended. Please restart your subscription to continue.`
  String get subscriptionExpiredIapDetails {
    return Intl.message(
      'Your subscription or trial period has ended. Please restart your subscription to continue.',
      name: 'subscriptionExpiredIapDetails',
      desc: '',
      args: [],
    );
  }

  /// `Your subscription or trial period has ended. Please contact us to discuss options for renewal.`
  String get subscriptionExpiredNoAction {
    return Intl.message(
      'Your subscription or trial period has ended. Please contact us to discuss options for renewal.',
      name: 'subscriptionExpiredNoAction',
      desc: '',
      args: [],
    );
  }

  /// `Restart subscription`
  String get restartSubscription {
    return Intl.message(
      'Restart subscription',
      name: 'restartSubscription',
      desc: '',
      args: [],
    );
  }

  /// `Welcome back to Kee Vault. You can enable a new 30 day free trial to see what has improved since you first created your Kee Vault account.`
  String get subscriptionExpiredTrialAvailable {
    return Intl.message(
      'Welcome back to Kee Vault. You can enable a new 30 day free trial to see what has improved since you first created your Kee Vault account.',
      name: 'subscriptionExpiredTrialAvailable',
      desc: '',
      args: [],
    );
  }

  /// `Start free trial`
  String get startFreeTrial {
    return Intl.message(
      'Start free trial',
      name: 'startFreeTrial',
      desc: '',
      args: [],
    );
  }

  /// `Sorry, we weren't able to restart your trial now. Please try again later and ask for help on the community forum if the problem continues.`
  String get startNewTrialError {
    return Intl.message(
      'Sorry, we weren\'t able to restart your trial now. Please try again later and ask for help on the community forum if the problem continues.',
      name: 'startNewTrialError',
      desc: '',
      args: [],
    );
  }

  /// `All done!`
  String get startNewTrialSuccess {
    return Intl.message(
      'All done!',
      name: 'startNewTrialSuccess',
      desc: '',
      args: [],
    );
  }

  /// `We take pride in how we protect your privacy and security, particularly in comparison to other password management services, so we highlight the most important information right here.`
  String get privacySummaryExplainer {
    return Intl.message(
      'We take pride in how we protect your privacy and security, particularly in comparison to other password management services, so we highlight the most important information right here.',
      name: 'privacySummaryExplainer',
      desc: '',
      args: [],
    );
  }

  /// `Your email address is securely sent to a Kee Vault server (a computer on the internet) and immediately encrypted so that no-one can view it, even if the Kee Vault account database is illegally accessed. Our advanced personal data protection solution means that even when you next sign in to Kee Vault, your email address is not transmitted.`
  String get registrationBlurb2 {
    return Intl.message(
      'Your email address is securely sent to a Kee Vault server (a computer on the internet) and immediately encrypted so that no-one can view it, even if the Kee Vault account database is illegally accessed. Our advanced personal data protection solution means that even when you next sign in to Kee Vault, your email address is not transmitted.',
      name: 'registrationBlurb2',
      desc: '',
      args: [],
    );
  }

  /// `We will share your email address only with 3rd parties that are essential to the operation of the Kee Vault service. For example, for payment processing. We demand the highest level of security and privacy from these recipients of your personal data.`
  String get registrationBlurb3 {
    return Intl.message(
      'We will share your email address only with 3rd parties that are essential to the operation of the Kee Vault service. For example, for payment processing. We demand the highest level of security and privacy from these recipients of your personal data.',
      name: 'registrationBlurb3',
      desc: '',
      args: [],
    );
  }

  /// `The Kee Vault servers are connected to the internet so various internet infrastructure companies may be in a position to view your email address. As explained above, we will encrypt it during transfer and storage, and follow all other best practice to minimise this risk.`
  String get registrationBlurb4old {
    return Intl.message(
      'The Kee Vault servers are connected to the internet so various internet infrastructure companies may be in a position to view your email address. As explained above, we will encrypt it during transfer and storage, and follow all other best practice to minimise this risk.',
      name: 'registrationBlurb4old',
      desc: '',
      args: [],
    );
  }

  /// `Potentially personally identifiable information is only kept for as long as is needed for us to deliver the service to you and meet our legal obligations. For example, the server logs IP addresses as part of protecting your account from unauthorised access attempts.`
  String get registrationBlurb4 {
    return Intl.message(
      'Potentially personally identifiable information is only kept for as long as is needed for us to deliver the service to you and meet our legal obligations. For example, the server logs IP addresses as part of protecting your account from unauthorised access attempts.',
      name: 'registrationBlurb4',
      desc: '',
      args: [],
    );
  }

  /// `To improve Kee Vault for you, we may record anonymous usage data across our apps, keevault.pm and our associated websites. This never includes personally identifiable information (or passwords!) and is never shared.`
  String get registrationBlurb5 {
    return Intl.message(
      'To improve Kee Vault for you, we may record anonymous usage data across our apps, keevault.pm and our associated websites. This never includes personally identifiable information (or passwords!) and is never shared.',
      name: 'registrationBlurb5',
      desc: '',
      args: [],
    );
  }

  /// `The security of your information depends upon the security of the devices that you use to access Kee Vault. This is no different to every other online or offline app but we want to re-iterate that point here: any software or service that claims to protect you from a security breach on a local device is misleading you - it is your responsibility to keep your local device secure.`
  String get registrationBlurb7 {
    return Intl.message(
      'The security of your information depends upon the security of the devices that you use to access Kee Vault. This is no different to every other online or offline app but we want to re-iterate that point here: any software or service that claims to protect you from a security breach on a local device is misleading you - it is your responsibility to keep your local device secure.',
      name: 'registrationBlurb7',
      desc: '',
      args: [],
    );
  }

  /// `We and/or our essential 3rd party partners will send you emails that relate to critical service or security issues as necessary. We'll send a handful of introductory emails with usage instructions and tips which are legitimately in your interest but you can unsubscribe any time from the emails themselves. Receiving marketing emails is optional. We recommend opting in to evaluate whether the frequency and content of emails is suitable for you because it's easy to unsubscribe at any time.`
  String get registrationEmailUsage1 {
    return Intl.message(
      'We and/or our essential 3rd party partners will send you emails that relate to critical service or security issues as necessary. We\'ll send a handful of introductory emails with usage instructions and tips which are legitimately in your interest but you can unsubscribe any time from the emails themselves. Receiving marketing emails is optional. We recommend opting in to evaluate whether the frequency and content of emails is suitable for you because it\'s easy to unsubscribe at any time.',
      name: 'registrationEmailUsage1',
      desc: '',
      args: [],
    );
  }

  /// `Please send me occasional emails including new feature announcements and tips/advice on how to stay secure and get the most out of your Kee Vault account.`
  String get occasionalNotifications {
    return Intl.message(
      'Please send me occasional emails including new feature announcements and tips/advice on how to stay secure and get the most out of your Kee Vault account.',
      name: 'occasionalNotifications',
      desc: '',
      args: [],
    );
  }

  /// `The information above is intended as simple guide to what we think are the most critical privacy and security concerns relating to your use of the Kee Vault service but they are not a substitute for our full Terms of Service and Privacy Statement. Also note that your Subscription (payment) agreement may be with a 3rd party and they will show you those additional terms and conditions at the appropriate point of your subscription sign-up.`
  String get registrationPrivacyOverview1 {
    return Intl.message(
      'The information above is intended as simple guide to what we think are the most critical privacy and security concerns relating to your use of the Kee Vault service but they are not a substitute for our full Terms of Service and Privacy Statement. Also note that your Subscription (payment) agreement may be with a 3rd party and they will show you those additional terms and conditions at the appropriate point of your subscription sign-up.',
      name: 'registrationPrivacyOverview1',
      desc: '',
      args: [],
    );
  }

  /// `Want to hear about new features?`
  String get bannerMsg1TitleA {
    return Intl.message(
      'Want to hear about new features?',
      name: 'bannerMsg1TitleA',
      desc: '',
      args: [],
    );
  }

  /// `Want to hear about new features and how to register for automatic backups and access from your other devices?`
  String get bannerMsg1TitleB {
    return Intl.message(
      'Want to hear about new features and how to register for automatic backups and access from your other devices?',
      name: 'bannerMsg1TitleB',
      desc: '',
      args: [],
    );
  }

  /// `The same privacy policy applies as when you started using the app. In brief, we'll protect (encrypt) your email address when we store it and will never share it or use it for anything you haven't agreed to. You can unsubscribe easily from each email we send to you.`
  String get prcRegistrationPrivacy1 {
    return Intl.message(
      'The same privacy policy applies as when you started using the app. In brief, we\'ll protect (encrypt) your email address when we store it and will never share it or use it for anything you haven\'t agreed to. You can unsubscribe easily from each email we send to you.',
      name: 'prcRegistrationPrivacy1',
      desc: '',
      args: [],
    );
  }

  /// `You can review the full policy here:`
  String get prcRegistrationPrivacy2 {
    return Intl.message(
      'You can review the full policy here:',
      name: 'prcRegistrationPrivacy2',
      desc: '',
      args: [],
    );
  }

  /// `Sign up to receive emails`
  String get prcRegistrationSignUpButton {
    return Intl.message(
      'Sign up to receive emails',
      name: 'prcRegistrationSignUpButton',
      desc: '',
      args: [],
    );
  }

  /// `Remind me...`
  String get bannerReminderDelayRemindMe {
    return Intl.message(
      'Remind me...',
      name: 'bannerReminderDelayRemindMe',
      desc: '',
      args: [],
    );
  }

  /// `in 3 days`
  String get bannerReminderDelay3days {
    return Intl.message(
      'in 3 days',
      name: 'bannerReminderDelay3days',
      desc: '',
      args: [],
    );
  }

  /// `in 3 weeks`
  String get bannerReminderDelay3weeks {
    return Intl.message(
      'in 3 weeks',
      name: 'bannerReminderDelay3weeks',
      desc: '',
      args: [],
    );
  }

  /// `in 3 months`
  String get bannerReminderDelay3months {
    return Intl.message(
      'in 3 months',
      name: 'bannerReminderDelay3months',
      desc: '',
      args: [],
    );
  }

  /// `never`
  String get bannerReminderDelayNever {
    return Intl.message(
      'never',
      name: 'bannerReminderDelayNever',
      desc: '',
      args: [],
    );
  }

  /// `Privacy Statement`
  String get privacyStatement {
    return Intl.message(
      'Privacy Statement',
      name: 'privacyStatement',
      desc: '',
      args: [],
    );
  }

  /// `Yes please`
  String get alertYesPlease {
    return Intl.message(
      'Yes please',
      name: 'alertYesPlease',
      desc: '',
      args: [],
    );
  }

  /// `Sorry, we weren't able to register your email address now. Please check that you have a good network connection and try again or ask for help on the community forum if the problem continues.`
  String get prcRegistrationError {
    return Intl.message(
      'Sorry, we weren\'t able to register your email address now. Please check that you have a good network connection and try again or ask for help on the community forum if the problem continues.',
      name: 'prcRegistrationError',
      desc: '',
      args: [],
    );
  }

  /// `Success! Please check your emails soon to confirm that you want to receive updates from us.`
  String get prcRegistrationSuccess {
    return Intl.message(
      'Success! Please check your emails soon to confirm that you want to receive updates from us.',
      name: 'prcRegistrationSuccess',
      desc: '',
      args: [],
    );
  }

  /// `Entry updated. Don't forget to Save your Vault when you have finished creating and changing entries.`
  String get makeMoreChangesOrSave1 {
    return Intl.message(
      'Entry updated. Don\'t forget to Save your Vault when you have finished creating and changing entries.',
      name: 'makeMoreChangesOrSave1',
      desc: '',
      args: [],
    );
  }

  /// `You don't need to save after every change you make but make sure you save before closing the app or locking your Vault.`
  String get makeMoreChangesOrSave2 {
    return Intl.message(
      'You don\'t need to save after every change you make but make sure you save before closing the app or locking your Vault.',
      name: 'makeMoreChangesOrSave2',
      desc: '',
      args: [],
    );
  }

  /// `Beware that some devices will randomly delete unsaved data if you switch to using a different app for a little while.`
  String get makeMoreChangesOrSave3 {
    return Intl.message(
      'Beware that some devices will randomly delete unsaved data if you switch to using a different app for a little while.',
      name: 'makeMoreChangesOrSave3',
      desc: '',
      args: [],
    );
  }

  /// `Your Vault is being saved when this lock icon is flashing at the bottom of the screen.`
  String get bannerMsgSaving1 {
    return Intl.message(
      'Your Vault is being saved when this lock icon is flashing at the bottom of the screen.',
      name: 'bannerMsgSaving1',
      desc: '',
      args: [],
    );
  }

  /// `Our high security protection is applied to your Vault every time you save it. This can take a little bit of time, and a slow internet connection can make it take longer too.`
  String get bannerMsgSaving2 {
    return Intl.message(
      'Our high security protection is applied to your Vault every time you save it. This can take a little bit of time, and a slow internet connection can make it take longer too.',
      name: 'bannerMsgSaving2',
      desc: '',
      args: [],
    );
  }

  /// `For easier sign-in to your apps and websites, you need to change your device's Autofill provider to Kee Vault.`
  String get bannerMsgAutofillDisabled {
    return Intl.message(
      'For easier sign-in to your apps and websites, you need to change your device\'s Autofill provider to Kee Vault.',
      name: 'bannerMsgAutofillDisabled',
      desc: '',
      args: [],
    );
  }

  /// `Everyone else is welcome to use the app for free without an account.`
  String get everyoneElseCanUseForFree {
    return Intl.message(
      'Everyone else is welcome to use the app for free without an account.',
      name: 'everyoneElseCanUseForFree',
      desc: '',
      args: [],
    );
  }

  /// `If you already have a Kee Vault account on the https://keevault.pm "Web App" you can sign-in below.`
  String get existingUsersSignInBelow {
    return Intl.message(
      'If you already have a Kee Vault account on the https://keevault.pm "Web App" you can sign-in below.',
      name: 'existingUsersSignInBelow',
      desc: '',
      args: [],
    );
  }

  /// `Welcome to Kee Vault`
  String get welcomeToKeeVault {
    return Intl.message(
      'Welcome to Kee Vault',
      name: 'welcomeToKeeVault',
      desc: '',
      args: [],
    );
  }

  /// `Your Kee Vault is too large to save and sync to other devices. Delete some large file attachments, empty the bin, etc. and then try again.`
  String get vaultTooLarge {
    return Intl.message(
      'Your Kee Vault is too large to save and sync to other devices. Delete some large file attachments, empty the bin, etc. and then try again.',
      name: 'vaultTooLarge',
      desc: '',
      args: [],
    );
  }

  /// `Forgot your password or unsure if you have a Kee Vault account?`
  String get forgotPasswordOrCheckAccount {
    return Intl.message(
      'Forgot your password or unsure if you have a Kee Vault account?',
      name: 'forgotPasswordOrCheckAccount',
      desc: '',
      args: [],
    );
  }

  /// `If you have forgotten your password, you can reset your account to a new, empty Vault. We will email a link to the address of your account to confirm that it is you.`
  String get resetPasswordInstructions {
    return Intl.message(
      'If you have forgotten your password, you can reset your account to a new, empty Vault. We will email a link to the address of your account to confirm that it is you.',
      name: 'resetPasswordInstructions',
      desc: '',
      args: [],
    );
  }

  /// `Start account reset`
  String get startAccountReset {
    return Intl.message(
      'Start account reset',
      name: 'startAccountReset',
      desc: '',
      args: [],
    );
  }

  /// `You can click the button below to agree to receive occasional marketing emails from us and allow us to check the status of any Kee Vault account associated with {email}`
  String prcSignupOrAccountStatusCheck(Object email) {
    return Intl.message(
      'You can click the button below to agree to receive occasional marketing emails from us and allow us to check the status of any Kee Vault account associated with $email',
      name: 'prcSignupOrAccountStatusCheck',
      desc: '',
      args: [email],
    );
  }

  /// `Agree and check account status`
  String get agreeAndCheckAccountStatus {
    return Intl.message(
      'Agree and check account status',
      name: 'agreeAndCheckAccountStatus',
      desc: '',
      args: [],
    );
  }

  /// `The "Big Tech" companies prohibit us from directly linking to the account registration page on our website.`
  String get bigTechAntiCompetitionStatement {
    return Intl.message(
      'The "Big Tech" companies prohibit us from directly linking to the account registration page on our website.',
      name: 'bigTechAntiCompetitionStatement',
      desc: '',
      args: [],
    );
  }

  /// `Change Password`
  String get changePassword {
    return Intl.message(
      'Change Password',
      name: 'changePassword',
      desc: '',
      args: [],
    );
  }

  /// `Change the password you use to sign in to Kee Vault`
  String get changePasswordDetail {
    return Intl.message(
      'Change the password you use to sign in to Kee Vault',
      name: 'changePasswordDetail',
      desc: '',
      args: [],
    );
  }

  /// `First, enter your current password.`
  String get enterOldPassword {
    return Intl.message(
      'First, enter your current password.',
      name: 'enterOldPassword',
      desc: '',
      args: [],
    );
  }

  /// `Current Password`
  String get currentPassword {
    return Intl.message(
      'Current Password',
      name: 'currentPassword',
      desc: '',
      args: [],
    );
  }

  /// `Current password is not correct`
  String get currentPasswordNotCorrect {
    return Intl.message(
      'Current password is not correct',
      name: 'currentPasswordNotCorrect',
      desc: '',
      args: [],
    );
  }

  /// `Password changed. Use it when you next unlock Kee Vault.`
  String get passwordChanged {
    return Intl.message(
      'Password changed. Use it when you next unlock Kee Vault.',
      name: 'passwordChanged',
      desc: '',
      args: [],
    );
  }

  /// `View documentation`
  String get viewDocumentation {
    return Intl.message(
      'View documentation',
      name: 'viewDocumentation',
      desc: '',
      args: [],
    );
  }

  /// `Please enter your password`
  String get biometricsMaybeExpired {
    return Intl.message(
      'Please enter your password',
      name: 'biometricsMaybeExpired',
      desc: '',
      args: [],
    );
  }

  /// `Your biometrics/{PINname} access needs refreshing so please enter your Kee Vault password above. This is usually because it has been quite a while since you last entered your full password. You can adjust this amount of time in the Settings once you're signed in but to help protect you against data loss, you can't avoid entering your password forever.`
  String biometricsErrorExplanation(Object PINname) {
    return Intl.message(
      'Your biometrics/$PINname access needs refreshing so please enter your Kee Vault password above. This is usually because it has been quite a while since you last entered your full password. You can adjust this amount of time in the Settings once you\'re signed in but to help protect you against data loss, you can\'t avoid entering your password forever.',
      name: 'biometricsErrorExplanation',
      desc: '',
      args: [PINname],
    );
  }

  /// `Replace your old password with the new secure one shown above.`
  String get createNewPasswordApplyExplanation {
    return Intl.message(
      'Replace your old password with the new secure one shown above.',
      name: 'createNewPasswordApplyExplanation',
      desc: '',
      args: [],
    );
  }

  /// `Copy the new secure password shown above to your device's copy/paste clipboard.`
  String get createNewPasswordCopyExplanation {
    return Intl.message(
      'Copy the new secure password shown above to your device\'s copy/paste clipboard.',
      name: 'createNewPasswordCopyExplanation',
      desc: '',
      args: [],
    );
  }

  /// `Create a different password by choosing a preset and/or adjusting the settings below.`
  String get createNewPasswordConfigurationExplanation {
    return Intl.message(
      'Create a different password by choosing a preset and/or adjusting the settings below.',
      name: 'createNewPasswordConfigurationExplanation',
      desc: '',
      args: [],
    );
  }

  /// `Password strength`
  String get passwordStrength {
    return Intl.message(
      'Password strength',
      name: 'passwordStrength',
      desc: '',
      args: [],
    );
  }

  /// `Your device stopped us opening that resource`
  String get urlOpenFailed {
    return Intl.message(
      'Your device stopped us opening that resource',
      name: 'urlOpenFailed',
      desc: '',
      args: [],
    );
  }

  /// `Nearly there. Your subscription is being processed and we are setting up your account. This usually takes a few seconds but can take longer at busy times. We'll keep trying for a minute so don't close the app or lock your phone before then.`
  String get subscriptionAssociatingDescription {
    return Intl.message(
      'Nearly there. Your subscription is being processed and we are setting up your account. This usually takes a few seconds but can take longer at busy times. We\'ll keep trying for a minute so don\'t close the app or lock your phone before then.',
      name: 'subscriptionAssociatingDescription',
      desc: '',
      args: [],
    );
  }

  /// `Email verification`
  String get emailVerification {
    return Intl.message(
      'Email verification',
      name: 'emailVerification',
      desc: '',
      args: [],
    );
  }

  /// `Please verify your email address. When you registered we sent you a verification link to {email}. Please now follow the instructions in that email. If you can't find it, you can request that we send a new one.`
  String verificationRequest(Object email) {
    return Intl.message(
      'Please verify your email address. When you registered we sent you a verification link to $email. Please now follow the instructions in that email. If you can\'t find it, you can request that we send a new one.',
      name: 'verificationRequest',
      desc: '',
      args: [email],
    );
  }

  /// `Resend the verification link`
  String get resendVerification {
    return Intl.message(
      'Resend the verification link',
      name: 'resendVerification',
      desc: '',
      args: [],
    );
  }

  /// `When your email address is successfully verified you can click the button below to continue your sign-in.`
  String get signInAgainWhenVerified {
    return Intl.message(
      'When your email address is successfully verified you can click the button below to continue your sign-in.',
      name: 'signInAgainWhenVerified',
      desc: '',
      args: [],
    );
  }

  /// `Your subscription has just expired. Please click "Sign out" from the main menu below, then sign-in and follow the instructions. Your data is still available at the moment so don't panic.`
  String get expiredWhileSignedIn {
    return Intl.message(
      'Your subscription has just expired. Please click "Sign out" from the main menu below, then sign-in and follow the instructions. Your data is still available at the moment so don\'t panic.',
      name: 'expiredWhileSignedIn',
      desc: '',
      args: [],
    );
  }

  /// `Open in browser`
  String get openInBrowser {
    return Intl.message(
      'Open in browser',
      name: 'openInBrowser',
      desc: '',
      args: [],
    );
  }

  /// `Continue signing in`
  String get continueSigningIn {
    return Intl.message(
      'Continue signing in',
      name: 'continueSigningIn',
      desc: '',
      args: [],
    );
  }

  /// `No longer have access to your email address?`
  String get noLongerHaveAccessToUnverifiedEmail {
    return Intl.message(
      'No longer have access to your email address?',
      name: 'noLongerHaveAccessToUnverifiedEmail',
      desc: '',
      args: [],
    );
  }

  /// `Change email address`
  String get changeEmail {
    return Intl.message(
      'Change email address',
      name: 'changeEmail',
      desc: '',
      args: [],
    );
  }

  /// `Your email address has a crucial role in the advanced security protections Kee Vault offers. Changing it securely is a far more complex task than for most of the places you might wish to change it. We are happy to finally offer this feature to you but please read the information carefully and don't proceed when you are in a rush.`
  String get changeEmailInfo1 {
    return Intl.message(
      'Your email address has a crucial role in the advanced security protections Kee Vault offers. Changing it securely is a far more complex task than for most of the places you might wish to change it. We are happy to finally offer this feature to you but please read the information carefully and don\'t proceed when you are in a rush.',
      name: 'changeEmailInfo1',
      desc: '',
      args: [],
    );
  }

  /// `Your new email address will:`
  String get changeEmailInfo2 {
    return Intl.message(
      'Your new email address will:',
      name: 'changeEmailInfo2',
      desc: '',
      args: [],
    );
  }

  /// `become your new sign-in ID`
  String get changeEmailInfo2a {
    return Intl.message(
      'become your new sign-in ID',
      name: 'changeEmailInfo2a',
      desc: '',
      args: [],
    );
  }

  /// `need to be verified to confirm it belongs to you`
  String get changeEmailInfo2b {
    return Intl.message(
      'need to be verified to confirm it belongs to you',
      name: 'changeEmailInfo2b',
      desc: '',
      args: [],
    );
  }

  /// `We recommend that you:`
  String get changeEmailInfo3 {
    return Intl.message(
      'We recommend that you:',
      name: 'changeEmailInfo3',
      desc: '',
      args: [],
    );
  }

  /// `1) Click the Cancel button below, sign in to Kee Vault again, Export your Vault to a KDBX file and store it somewhere safe as a backup.`
  String get changeEmailInfo3a {
    return Intl.message(
      '1) Click the Cancel button below, sign in to Kee Vault again, Export your Vault to a KDBX file and store it somewhere safe as a backup.',
      name: 'changeEmailInfo3a',
      desc: '',
      args: [],
    );
  }

  /// `2) Double check you enter the correct email address - you will need to type it exactly to sign in to your account in a moment.`
  String get changeEmailInfo3b {
    return Intl.message(
      '2) Double check you enter the correct email address - you will need to type it exactly to sign in to your account in a moment.',
      name: 'changeEmailInfo3b',
      desc: '',
      args: [],
    );
  }

  /// `3) Copy/paste what you have entered in the email address box and store somewhere like a note on your phone.`
  String get changeEmailInfo3c {
    return Intl.message(
      '3) Copy/paste what you have entered in the email address box and store somewhere like a note on your phone.',
      name: 'changeEmailInfo3c',
      desc: '',
      args: [],
    );
  }

  /// `If you make a mistake, you should be able to regain access to your Vault but in some cases you may need to create a new Kee Vault subscription and import from your previously exported KDBX file - this can result in additional hassle and costs since your old subscription would not be refundable.`
  String get changeEmailInfo4 {
    return Intl.message(
      'If you make a mistake, you should be able to regain access to your Vault but in some cases you may need to create a new Kee Vault subscription and import from your previously exported KDBX file - this can result in additional hassle and costs since your old subscription would not be refundable.',
      name: 'changeEmailInfo4',
      desc: '',
      args: [],
    );
  }

  /// `Your password will remain the same throughout the process. If you want to change that too, we first recommend signing in on multiple devices using your new email address and waiting at least an hour.`
  String get changeEmailInfo5 {
    return Intl.message(
      'Your password will remain the same throughout the process. If you want to change that too, we first recommend signing in on multiple devices using your new email address and waiting at least an hour.',
      name: 'changeEmailInfo5',
      desc: '',
      args: [],
    );
  }

  /// `I have read the above warnings, mitigated the risks and wish to continue`
  String get changeEmailConfirmCheckbox {
    return Intl.message(
      'I have read the above warnings, mitigated the risks and wish to continue',
      name: 'changeEmailConfirmCheckbox',
      desc: '',
      args: [],
    );
  }

  /// `Current email address`
  String get currentEmailAddress {
    return Intl.message(
      'Current email address',
      name: 'currentEmailAddress',
      desc: '',
      args: [],
    );
  }

  /// `New email address`
  String get newEmailAddress {
    return Intl.message(
      'New email address',
      name: 'newEmailAddress',
      desc: '',
      args: [],
    );
  }

  /// `Email address changed`
  String get emailChanged {
    return Intl.message(
      'Email address changed',
      name: 'emailChanged',
      desc: '',
      args: [],
    );
  }

  /// `You may lose data if you are signed in on any other devices now. Please cancel (press back) and then sign out of all other devices, including the Kee Vault 1 web app. Then wait a minute and start this process again.`
  String get changePasswordWarning {
    return Intl.message(
      'You may lose data if you are signed in on any other devices now. Please cancel (press back) and then sign out of all other devices, including the Kee Vault 1 web app. Then wait a minute and start this process again.',
      name: 'changePasswordWarning',
      desc: '',
      args: [],
    );
  }

  /// `Filling into`
  String get autofillFillInto {
    return Intl.message(
      'Filling into',
      name: 'autofillFillInto',
      desc: '',
      args: [],
    );
  }

  /// `Unknown app or website`
  String get autofillUnknownTarget {
    return Intl.message(
      'Unknown app or website',
      name: 'autofillUnknownTarget',
      desc: '',
      args: [],
    );
  }

  /// `Verified`
  String get autofillChipVerified {
    return Intl.message(
      'Verified',
      name: 'autofillChipVerified',
      desc: '',
      args: [],
    );
  }

  /// `Android told us directly which app is asking for your details, so this can't be faked by what the app displays on screen.`
  String get autofillChipVerifiedAppHint {
    return Intl.message(
      'Android told us directly which app is asking for your details, so this can\'t be faked by what the app displays on screen.',
      name: 'autofillChipVerifiedAppHint',
      desc: '',
      args: [],
    );
  }

  /// `Android or a browser we recognise has confirmed that this website address is genuine, so it can't be faked by what the page displays.`
  String get autofillChipVerifiedSiteHint {
    return Intl.message(
      'Android or a browser we recognise has confirmed that this website address is genuine, so it can\'t be faked by what the page displays.',
      name: 'autofillChipVerifiedSiteHint',
      desc: '',
      args: [],
    );
  }

  /// `Not verified`
  String get autofillChipNotVerified {
    return Intl.message(
      'Not verified',
      name: 'autofillChipNotVerified',
      desc: '',
      args: [],
    );
  }

  /// `Not the app's site`
  String get autofillChipNotAppsSite {
    return Intl.message(
      'Not the app\'s site',
      name: 'autofillChipNotAppsSite',
      desc: '',
      args: [],
    );
  }

  /// `Unrecognised browser`
  String get autofillChipUnrecognisedBrowser {
    return Intl.message(
      'Unrecognised browser',
      name: 'autofillChipUnrecognisedBrowser',
      desc: '',
      args: [],
    );
  }

  /// `in {appId}`
  String autofillInApp(Object appId) {
    return Intl.message(
      'in $appId',
      name: 'autofillInApp',
      desc: '',
      args: [appId],
    );
  }

  /// `Matches are listed first. Tap any entry to fill it.`
  String get autofillListedFirstHint {
    return Intl.message(
      'Matches are listed first. Tap any entry to fill it.',
      name: 'autofillListedFirstHint',
      desc: '',
      args: [],
    );
  }

  /// `Tap the button below to sign in using Kee Vault`
  String get autofillDialogHeader {
    return Intl.message(
      'Tap the button below to sign in using Kee Vault',
      name: 'autofillDialogHeader',
      desc: '',
      args: [],
    );
  }

  /// `We'll link your choice to this site for next time.`
  String get autofillWillLinkSite {
    return Intl.message(
      'We\'ll link your choice to this site for next time.',
      name: 'autofillWillLinkSite',
      desc: '',
      args: [],
    );
  }

  /// `We'll link your choice to this app for next time.`
  String get autofillWillLinkApp {
    return Intl.message(
      'We\'ll link your choice to this app for next time.',
      name: 'autofillWillLinkApp',
      desc: '',
      args: [],
    );
  }

  /// `We'll link your choice to this app and site for next time.`
  String get autofillWillLinkAppAndSite {
    return Intl.message(
      'We\'ll link your choice to this app and site for next time.',
      name: 'autofillWillLinkAppAndSite',
      desc: '',
      args: [],
    );
  }

  /// `We won't link your choice to this target because we can't verify it.`
  String get autofillWontLink {
    return Intl.message(
      'We won\'t link your choice to this target because we can\'t verify it.',
      name: 'autofillWontLink',
      desc: '',
      args: [],
    );
  }

  /// `Also link {domain}`
  String autofillAlsoLinkDomain(Object domain) {
    return Intl.message(
      'Also link $domain',
      name: 'autofillAlsoLinkDomain',
      desc: '',
      args: [domain],
    );
  }

  /// `Cancel AutoFill`
  String get autofillCancel {
    return Intl.message(
      'Cancel AutoFill',
      name: 'autofillCancel',
      desc: '',
      args: [],
    );
  }

  /// `How to choose an entry`
  String get autofillHelpTitle {
    return Intl.message(
      'How to choose an entry',
      name: 'autofillHelpTitle',
      desc: '',
      args: [],
    );
  }

  /// `Tap anywhere on a matching entry to fill it.`
  String get autofillHelpMatching {
    return Intl.message(
      'Tap anywhere on a matching entry to fill it.',
      name: 'autofillHelpMatching',
      desc: '',
      args: [],
    );
  }

  /// `You can also pick an entry that doesn't match, but check carefully that it is the right one first.`
  String get autofillHelpOther {
    return Intl.message(
      'You can also pick an entry that doesn\'t match, but check carefully that it is the right one first.',
      name: 'autofillHelpOther',
      desc: '',
      args: [],
    );
  }

  /// `Use the search, filter and sort options as usual to find the entry you need.`
  String get autofillHelpTools {
    return Intl.message(
      'Use the search, filter and sort options as usual to find the entry you need.',
      name: 'autofillHelpTools',
      desc: '',
      args: [],
    );
  }

  /// `Got it`
  String get autofillHelpDismiss {
    return Intl.message(
      'Got it',
      name: 'autofillHelpDismiss',
      desc: '',
      args: [],
    );
  }

  /// `Matching entries for {target} ({count})`
  String autofillMatchesHeader(Object target, Object count) {
    return Intl.message(
      'Matching entries for $target ($count)',
      name: 'autofillMatchesHeader',
      desc: '',
      args: [target, count],
    );
  }

  /// `No entries are linked to {target} yet.`
  String autofillNoMatches(Object target) {
    return Intl.message(
      'No entries are linked to $target yet.',
      name: 'autofillNoMatches',
      desc: '',
      args: [target],
    );
  }

  /// `Your filter is hiding the entries that match this app or site.`
  String get autofillMatchesHiddenBySearch {
    return Intl.message(
      'Your filter is hiding the entries that match this app or site.',
      name: 'autofillMatchesHiddenBySearch',
      desc: '',
      args: [],
    );
  }

  /// `Other entries`
  String get autofillOtherEntries {
    return Intl.message(
      'Other entries',
      name: 'autofillOtherEntries',
      desc: '',
      args: [],
    );
  }

  /// `Not linked to {target} yet.`
  String autofillOtherEntriesLinkedHint(Object target) {
    return Intl.message(
      'Not linked to $target yet.',
      name: 'autofillOtherEntriesLinkedHint',
      desc: '',
      args: [target],
    );
  }

  /// `Not linked to {target}. Check carefully before choosing one.`
  String autofillOtherEntriesCautionHint(Object target) {
    return Intl.message(
      'Not linked to $target. Check carefully before choosing one.',
      name: 'autofillOtherEntriesCautionHint',
      desc: '',
      args: [target],
    );
  }

  /// `App and site match`
  String get autofillBadgeAppAndSiteMatch {
    return Intl.message(
      'App and site match',
      name: 'autofillBadgeAppAndSiteMatch',
      desc: '',
      args: [],
    );
  }

  /// `App match`
  String get autofillBadgeAppMatch {
    return Intl.message(
      'App match',
      name: 'autofillBadgeAppMatch',
      desc: '',
      args: [],
    );
  }

  /// `Exact match`
  String get autofillBadgeExactMatch {
    return Intl.message(
      'Exact match',
      name: 'autofillBadgeExactMatch',
      desc: '',
      args: [],
    );
  }

  /// `Domain match`
  String get autofillBadgeDomainMatch {
    return Intl.message(
      'Domain match',
      name: 'autofillBadgeDomainMatch',
      desc: '',
      args: [],
    );
  }

  /// `Unverified`
  String get autofillBadgeUnverified {
    return Intl.message(
      'Unverified',
      name: 'autofillBadgeUnverified',
      desc: '',
      args: [],
    );
  }

  /// `Linked to {appId} and saved for {host}`
  String autofillBadgeTooltipAppAndSite(Object appId, Object host) {
    return Intl.message(
      'Linked to $appId and saved for $host',
      name: 'autofillBadgeTooltipAppAndSite',
      desc: '',
      args: [appId, host],
    );
  }

  /// `Linked to {appId}`
  String autofillBadgeTooltipApp(Object appId) {
    return Intl.message(
      'Linked to $appId',
      name: 'autofillBadgeTooltipApp',
      desc: '',
      args: [appId],
    );
  }

  /// `Also saved for {host}, which this app doesn't own.`
  String autofillBadgeTooltipAlsoSavedForUnowned(Object host) {
    return Intl.message(
      'Also saved for $host, which this app doesn\'t own.',
      name: 'autofillBadgeTooltipAlsoSavedForUnowned',
      desc: '',
      args: [host],
    );
  }

  /// `Saved for {host}`
  String autofillBadgeTooltipExact(Object host) {
    return Intl.message(
      'Saved for $host',
      name: 'autofillBadgeTooltipExact',
      desc: '',
      args: [host],
    );
  }

  /// `Saved for {host}, a different address on the same domain`
  String autofillBadgeTooltipDomain(Object host) {
    return Intl.message(
      'Saved for $host, a different address on the same domain',
      name: 'autofillBadgeTooltipDomain',
      desc: '',
      args: [host],
    );
  }

  /// `Saved for {host}, but we couldn't verify the app asking for it`
  String autofillBadgeTooltipUnverifiedSite(Object host) {
    return Intl.message(
      'Saved for $host, but we couldn\'t verify the app asking for it',
      name: 'autofillBadgeTooltipUnverifiedSite',
      desc: '',
      args: [host],
    );
  }

  /// `Linked to {appId}, but we couldn't reliably identify this app`
  String autofillBadgeTooltipUnverifiedApp(Object appId) {
    return Intl.message(
      'Linked to $appId, but we couldn\'t reliably identify this app',
      name: 'autofillBadgeTooltipUnverifiedApp',
      desc: '',
      args: [appId],
    );
  }

  /// `This app is showing a page from {domain}, which Android could not confirm it owns. That's normal for apps that use a separate sign-in service, but it is also how a fake app would look. Entries linked to this app are marked as matches. Entries linked only to {domain} are marked Unverified.`
  String autofillWarningDomainNotOwnedByApp(Object domain) {
    return Intl.message(
      'This app is showing a page from $domain, which Android could not confirm it owns. That\'s normal for apps that use a separate sign-in service, but it is also how a fake app would look. Entries linked to this app are marked as matches. Entries linked only to $domain are marked Unverified.',
      name: 'autofillWarningDomainNotOwnedByApp',
      desc: '',
      args: [domain],
    );
  }

  /// `This browser isn't one we recognise, so we can't confirm the page really is {domain}. Check the app before filling.`
  String autofillWarningUnrecognisedBrowser(Object domain) {
    return Intl.message(
      'This browser isn\'t one we recognise, so we can\'t confirm the page really is $domain. Check the app before filling.',
      name: 'autofillWarningUnrecognisedBrowser',
      desc: '',
      args: [domain],
    );
  }

  /// `Android didn't tell us which app this is. The ID shown is a best guess from the window title, which the app controls. Check the app is genuine before filling.`
  String get autofillWarningAppIdFromTitle {
    return Intl.message(
      'Android didn\'t tell us which app this is. The ID shown is a best guess from the window title, which the app controls. Check the app is genuine before filling.',
      name: 'autofillWarningAppIdFromTitle',
      desc: '',
      args: [],
    );
  }

  /// `This app shows web content that this version of Android cannot verify. Only entries linked to the app are shown as matches.`
  String get autofillWarningWebContentNotVerifiable {
    return Intl.message(
      'This app shows web content that this version of Android cannot verify. Only entries linked to the app are shown as matches.',
      name: 'autofillWarningWebContentNotVerifiable',
      desc: '',
      args: [],
    );
  }

  /// `Android did not tell us which app or website is asking.`
  String get autofillWarningNoIdentity {
    return Intl.message(
      'Android did not tell us which app or website is asking.',
      name: 'autofillWarningNoIdentity',
      desc: '',
      args: [],
    );
  }

  /// `Fill into an unidentified target?`
  String get autofillConfirmUnverifiedTitle {
    return Intl.message(
      'Fill into an unidentified target?',
      name: 'autofillConfirmUnverifiedTitle',
      desc: '',
      args: [],
    );
  }

  /// `We can't tell which app or website will receive your details. Only continue if you are sure you want to share this entry with whatever is asking for it.`
  String get autofillConfirmUnverifiedBody {
    return Intl.message(
      'We can\'t tell which app or website will receive your details. Only continue if you are sure you want to share this entry with whatever is asking for it.',
      name: 'autofillConfirmUnverifiedBody',
      desc: '',
      args: [],
    );
  }

  /// `Reported by app`
  String get autofillChipReportedByApp {
    return Intl.message(
      'Reported by app',
      name: 'autofillChipReportedByApp',
      desc: '',
      args: [],
    );
  }

  /// `Android didn't tell us which app this is, so this is the ID the app reported about itself. Any app can report any ID.`
  String get autofillChipReportedByAppHint {
    return Intl.message(
      'Android didn\'t tell us which app this is, so this is the ID the app reported about itself. Any app can report any ID.',
      name: 'autofillChipReportedByAppHint',
      desc: '',
      args: [],
    );
  }

  /// `Best guess`
  String get autofillChipBestGuess {
    return Intl.message(
      'Best guess',
      name: 'autofillChipBestGuess',
      desc: '',
      args: [],
    );
  }

  /// `Android didn't tell us which app this is, so this ID is a best guess from the window title, which the app controls.`
  String get autofillChipBestGuessHint {
    return Intl.message(
      'Android didn\'t tell us which app this is, so this ID is a best guess from the window title, which the app controls.',
      name: 'autofillChipBestGuessHint',
      desc: '',
      args: [],
    );
  }

  /// `Link setting only`
  String get autofillChipLinkSettingOnly {
    return Intl.message(
      'Link setting only',
      name: 'autofillChipLinkSettingOnly',
      desc: '',
      args: [],
    );
  }

  /// `You let this app open links for this website, but Android hasn't confirmed that the app owns it.`
  String get autofillChipLinkSettingOnlyHint {
    return Intl.message(
      'You let this app open links for this website, but Android hasn\'t confirmed that the app owns it.',
      name: 'autofillChipLinkSettingOnlyHint',
      desc: '',
      args: [],
    );
  }

  /// `Can't check`
  String get autofillChipCantCheck {
    return Intl.message(
      'Can\'t check',
      name: 'autofillChipCantCheck',
      desc: '',
      args: [],
    );
  }

  /// `Won't be filled`
  String get autofillChipWontBeFilled {
    return Intl.message(
      'Won\'t be filled',
      name: 'autofillChipWontBeFilled',
      desc: '',
      args: [],
    );
  }

  /// `in an app that says it is {appId}`
  String autofillClaimsToBeApp(Object appId) {
    return Intl.message(
      'in an app that says it is $appId',
      name: 'autofillClaimsToBeApp',
      desc: '',
      args: [appId],
    );
  }

  /// `On a page that also shows {domains} (these won't be filled)`
  String autofillAlsoOnPage(Object domains) {
    return Intl.message(
      'On a page that also shows $domains (these won\'t be filled)',
      name: 'autofillAlsoOnPage',
      desc: '',
      args: [domains],
    );
  }

  /// `On a page that also shows {domains} and {count} more (these won't be filled)`
  String autofillAlsoOnPageMore(Object domains, Object count) {
    return Intl.message(
      'On a page that also shows $domains and $count more (these won\'t be filled)',
      name: 'autofillAlsoOnPageMore',
      desc: '',
      args: [domains, count],
    );
  }

  /// `Web content from {domains}`
  String autofillWebContentFrom(Object domains) {
    return Intl.message(
      'Web content from $domains',
      name: 'autofillWebContentFrom',
      desc: '',
      args: [domains],
    );
  }

  /// `Web content from an unidentified website`
  String get autofillWebContentUnidentified {
    return Intl.message(
      'Web content from an unidentified website',
      name: 'autofillWebContentUnidentified',
      desc: '',
      args: [],
    );
  }

  /// `Your details will go to {focused}, not {other}. Entries saved only for {other} aren't matched.`
  String autofillEmbeddedSiteHint(Object focused, Object other) {
    return Intl.message(
      'Your details will go to $focused, not $other. Entries saved only for $other aren\'t matched.',
      name: 'autofillEmbeddedSiteHint',
      desc: '',
      args: [focused, other],
    );
  }

  /// `This app reported its own ID ({appId}) because Android didn't supply one. A fake app could report any ID, so check it is genuine before filling.`
  String autofillWarningAppIdSelfReported(Object appId) {
    return Intl.message(
      'This app reported its own ID ($appId) because Android didn\'t supply one. A fake app could report any ID, so check it is genuine before filling.',
      name: 'autofillWarningAppIdSelfReported',
      desc: '',
      args: [appId],
    );
  }

  /// `You allowed this app to open {domain} links, but Android hasn't confirmed the app owns {domain}. Any app can ask you to change that setting, so it isn't proof the page is genuine.`
  String autofillWarningDomainUserSelectedOnly(Object domain) {
    return Intl.message(
      'You allowed this app to open $domain links, but Android hasn\'t confirmed the app owns $domain. Any app can ask you to change that setting, so it isn\'t proof the page is genuine.',
      name: 'autofillWarningDomainUserSelectedOnly',
      desc: '',
      args: [domain],
    );
  }

  /// `Android didn't tell us which app is showing {domain}, so we can't confirm the page is genuine.`
  String autofillWarningDomainUncheckable(Object domain) {
    return Intl.message(
      'Android didn\'t tell us which app is showing $domain, so we can\'t confirm the page is genuine.',
      name: 'autofillWarningDomainUncheckable',
      desc: '',
      args: [domain],
    );
  }

  /// `This app also shows web content. Only the app's own fields will be filled, not the web pages.`
  String get autofillWarningFocusedDomainUnknownApp {
    return Intl.message(
      'This app also shows web content. Only the app\'s own fields will be filled, not the web pages.',
      name: 'autofillWarningFocusedDomainUnknownApp',
      desc: '',
      args: [],
    );
  }

  /// `We can't tell which website you are filling in, so fields on these web pages won't be filled.`
  String get autofillWarningFocusedDomainUnknown {
    return Intl.message(
      'We can\'t tell which website you are filling in, so fields on these web pages won\'t be filled.',
      name: 'autofillWarningFocusedDomainUnknown',
      desc: '',
      args: [],
    );
  }

  /// `This version of Android can't tell us which website this browser is showing, so no entries are shown as matches. Check the address bar before filling.`
  String get autofillWarningWebContentNotVerifiableBrowser {
    return Intl.message(
      'This version of Android can\'t tell us which website this browser is showing, so no entries are shown as matches. Check the address bar before filling.',
      name: 'autofillWarningWebContentNotVerifiableBrowser',
      desc: '',
      args: [],
    );
  }

  /// `This app is showing a page from {domain}, which Android could not confirm it owns. That's normal for apps that use a separate sign-in service, but it is also how a fake app would look. The new entry will be linked to this app but not to {domain}.`
  String autofillSaveWarningDomainNotOwnedByApp(Object domain) {
    return Intl.message(
      'This app is showing a page from $domain, which Android could not confirm it owns. That\'s normal for apps that use a separate sign-in service, but it is also how a fake app would look. The new entry will be linked to this app but not to $domain.',
      name: 'autofillSaveWarningDomainNotOwnedByApp',
      desc: '',
      args: [domain],
    );
  }

  /// `This browser isn't one we recognise, so we can't confirm the page really is {domain}. The new entry won't be linked to {domain}.`
  String autofillSaveWarningUnrecognisedBrowser(Object domain) {
    return Intl.message(
      'This browser isn\'t one we recognise, so we can\'t confirm the page really is $domain. The new entry won\'t be linked to $domain.',
      name: 'autofillSaveWarningUnrecognisedBrowser',
      desc: '',
      args: [domain],
    );
  }

  /// `You allowed this app to open {domain} links, but Android hasn't confirmed the app owns {domain}. Any app can ask you to change that setting, so the new entry won't be linked to {domain}.`
  String autofillSaveWarningDomainUserSelectedOnly(Object domain) {
    return Intl.message(
      'You allowed this app to open $domain links, but Android hasn\'t confirmed the app owns $domain. Any app can ask you to change that setting, so the new entry won\'t be linked to $domain.',
      name: 'autofillSaveWarningDomainUserSelectedOnly',
      desc: '',
      args: [domain],
    );
  }

  /// `Android didn't tell us which app is showing {domain}, so we can't confirm the page is genuine. The new entry won't be linked to {domain}.`
  String autofillSaveWarningDomainUncheckable(Object domain) {
    return Intl.message(
      'Android didn\'t tell us which app is showing $domain, so we can\'t confirm the page is genuine. The new entry won\'t be linked to $domain.',
      name: 'autofillSaveWarningDomainUncheckable',
      desc: '',
      args: [domain],
    );
  }

  /// `This app reported its own ID ({appId}) because Android didn't supply one. A fake app could report any ID, so the new entry won't be linked to it.`
  String autofillSaveWarningAppIdSelfReported(Object appId) {
    return Intl.message(
      'This app reported its own ID ($appId) because Android didn\'t supply one. A fake app could report any ID, so the new entry won\'t be linked to it.',
      name: 'autofillSaveWarningAppIdSelfReported',
      desc: '',
      args: [appId],
    );
  }

  /// `Android didn't tell us which app this is. We could only guess from the window title, which the app controls, so the new entry won't be linked to any app.`
  String get autofillSaveWarningAppIdFromTitle {
    return Intl.message(
      'Android didn\'t tell us which app this is. We could only guess from the window title, which the app controls, so the new entry won\'t be linked to any app.',
      name: 'autofillSaveWarningAppIdFromTitle',
      desc: '',
      args: [],
    );
  }

  /// `This app shows web content that this version of Android cannot verify, so the new entry won't be linked to any website.`
  String get autofillSaveWarningWebContentNotVerifiable {
    return Intl.message(
      'This app shows web content that this version of Android cannot verify, so the new entry won\'t be linked to any website.',
      name: 'autofillSaveWarningWebContentNotVerifiable',
      desc: '',
      args: [],
    );
  }

  /// `This version of Android can't tell us which website this browser is showing, so the new entry won't be linked to any website.`
  String get autofillSaveWarningWebContentNotVerifiableBrowser {
    return Intl.message(
      'This version of Android can\'t tell us which website this browser is showing, so the new entry won\'t be linked to any website.',
      name: 'autofillSaveWarningWebContentNotVerifiableBrowser',
      desc: '',
      args: [],
    );
  }

  /// `This app also shows web content. The new entry will be linked to the app only, not to any of the websites.`
  String get autofillSaveWarningFocusedDomainUnknownApp {
    return Intl.message(
      'This app also shows web content. The new entry will be linked to the app only, not to any of the websites.',
      name: 'autofillSaveWarningFocusedDomainUnknownApp',
      desc: '',
      args: [],
    );
  }

  /// `We can't tell which website these details were entered on, so the new entry won't be linked to any website.`
  String get autofillSaveWarningFocusedDomainUnknown {
    return Intl.message(
      'We can\'t tell which website these details were entered on, so the new entry won\'t be linked to any website.',
      name: 'autofillSaveWarningFocusedDomainUnknown',
      desc: '',
      args: [],
    );
  }

  /// `Android did not tell us which app or website is asking to save these details, so the new entry won't be linked to either.`
  String get autofillSaveWarningNoIdentity {
    return Intl.message(
      'Android did not tell us which app or website is asking to save these details, so the new entry won\'t be linked to either.',
      name: 'autofillSaveWarningNoIdentity',
      desc: '',
      args: [],
    );
  }

  /// `Fill into an unverified app or website?`
  String get autofillConfirmUnverifiedTargetTitle {
    return Intl.message(
      'Fill into an unverified app or website?',
      name: 'autofillConfirmUnverifiedTargetTitle',
      desc: '',
      args: [],
    );
  }

  /// `We couldn't verify that {target} is genuine. Only continue if you are sure you want to share this entry with it.`
  String autofillConfirmUnverifiedTargetBody(Object target) {
    return Intl.message(
      'We couldn\'t verify that $target is genuine. Only continue if you are sure you want to share this entry with it.',
      name: 'autofillConfirmUnverifiedTargetBody',
      desc: '',
      args: [target],
    );
  }

  /// `This entry is saved for {host}, but Android couldn't confirm that {appId} owns that website. A fake app could show a copy of the site to collect your details. Only continue if you trust this app.`
  String autofillConfirmUnverifiedSiteMatchBody(Object host, Object appId) {
    return Intl.message(
      'This entry is saved for $host, but Android couldn\'t confirm that $appId owns that website. A fake app could show a copy of the site to collect your details. Only continue if you trust this app.',
      name: 'autofillConfirmUnverifiedSiteMatchBody',
      desc: '',
      args: [host, appId],
    );
  }

  /// `Saved for {host}. You let this app open {host} links, but Android hasn't confirmed it owns that site.`
  String autofillBadgeTooltipUnverifiedSiteUserSelected(Object host) {
    return Intl.message(
      'Saved for $host. You let this app open $host links, but Android hasn\'t confirmed it owns that site.',
      name: 'autofillBadgeTooltipUnverifiedSiteUserSelected',
      desc: '',
      args: [host],
    );
  }

  /// `Linked to {appId}, but that ID was reported by the app itself so it could be fake`
  String autofillBadgeTooltipSelfReportedApp(Object appId) {
    return Intl.message(
      'Linked to $appId, but that ID was reported by the app itself so it could be fake',
      name: 'autofillBadgeTooltipSelfReportedApp',
      desc: '',
      args: [appId],
    );
  }

  /// `Download started`
  String get downloadStarted {
    return Intl.message(
      'Download started',
      name: 'downloadStarted',
      desc: '',
      args: [],
    );
  }

  /// `Open with default app`
  String get openWithDefaultApp {
    return Intl.message(
      'Open with default app',
      name: 'openWithDefaultApp',
      desc: '',
      args: [],
    );
  }

  /// `Sorry, we could not find an app to open this file with. Use Export to save it instead.`
  String get openWithDefaultAppError {
    return Intl.message(
      'Sorry, we could not find an app to open this file with. Use Export to save it instead.',
      name: 'openWithDefaultAppError',
      desc: '',
      args: [],
    );
  }

  /// `Paste the secret key (base32 text) or the full otpauth:// link that the website shows. If you only have a QR code, import it from an image file such as a screenshot.`
  String get otpPasteExplainer {
    return Intl.message(
      'Paste the secret key (base32 text) or the full otpauth:// link that the website shows. If you only have a QR code, import it from an image file such as a screenshot.',
      name: 'otpPasteExplainer',
      desc: '',
      args: [],
    );
  }

  /// `Import QR code from image...`
  String get otpImportQrFromImage {
    return Intl.message(
      'Import QR code from image...',
      name: 'otpImportQrFromImage',
      desc: '',
      args: [],
    );
  }

  /// `Paste QR code image`
  String get otpPasteQrFromClipboard {
    return Intl.message(
      'Paste QR code image',
      name: 'otpPasteQrFromClipboard',
      desc: '',
      args: [],
    );
  }

  /// `We could not find a QR code in that image. Try a clearer or larger image that contains only the QR code.`
  String get otpQrImageNotFound {
    return Intl.message(
      'We could not find a QR code in that image. Try a clearer or larger image that contains only the QR code.',
      name: 'otpQrImageNotFound',
      desc: '',
      args: [],
    );
  }

  /// `. We'll remember this until you uninstall the app or delete its data folder. You MUST avoid deleting that data or you will also delete the passwords, usernames and other data you store in the app!`
  String get localOnlyAgree3Desktop {
    return Intl.message(
      '. We\'ll remember this until you uninstall the app or delete its data folder. You MUST avoid deleting that data or you will also delete the passwords, usernames and other data you store in the app!',
      name: 'localOnlyAgree3Desktop',
      desc: '',
      args: [],
    );
  }

  /// `. We'll remember this until you clear the data that this website has stored in your browser. Your browser may also delete it on its own, for example in a private window or after a long time without a visit. You MUST avoid clearing site data or you will also delete the passwords, usernames and other data you store in the app!`
  String get localOnlyAgree3Web {
    return Intl.message(
      '. We\'ll remember this until you clear the data that this website has stored in your browser. Your browser may also delete it on its own, for example in a private window or after a long time without a visit. You MUST avoid clearing site data or you will also delete the passwords, usernames and other data you store in the app!',
      name: 'localOnlyAgree3Web',
      desc: '',
      args: [],
    );
  }

  /// `Kee Vault supports one free user on your computer. The passwords you store into your Vault will be held securely on only this computer so you should ensure that you do not delete the app's data and that you take regular backups.`
  String get localOnlyIntroDesktop {
    return Intl.message(
      'Kee Vault supports one free user on your computer. The passwords you store into your Vault will be held securely on only this computer so you should ensure that you do not delete the app\'s data and that you take regular backups.',
      name: 'localOnlyIntroDesktop',
      desc: '',
      args: [],
    );
  }

  /// `Kee Vault supports one free user in this browser. The passwords you store into your Vault will be held securely in only this browser, so you should ensure that you do not clear this website's data and that you take regular backups by exporting your Vault.`
  String get localOnlyIntroWeb {
    return Intl.message(
      'Kee Vault supports one free user in this browser. The passwords you store into your Vault will be held securely in only this browser, so you should ensure that you do not clear this website\'s data and that you take regular backups by exporting your Vault.',
      name: 'localOnlyIntroWeb',
      desc: '',
      args: [],
    );
  }

  /// `This needs an internet connection. Please check your connection and try again.`
  String get needsInternetConnection {
    return Intl.message(
      'This needs an internet connection. Please check your connection and try again.',
      name: 'needsInternetConnection',
      desc: '',
      args: [],
    );
  }

  /// `Not available on dev`
  String get accountManagementNotAvailableOnDev {
    return Intl.message(
      'Not available on dev',
      name: 'accountManagementNotAvailableOnDev',
      desc: '',
      args: [],
    );
  }

  /// `Your browser blocked the new tab. Please allow pop-ups for this site and try again.`
  String get accountManagementPopupBlocked {
    return Intl.message(
      'Your browser blocked the new tab. Please allow pop-ups for this site and try again.',
      name: 'accountManagementPopupBlocked',
      desc: '',
      args: [],
    );
  }

  /// `Sorry, we could not open the account management site. Please try again in a moment, or sign out and in again if the problem continues.`
  String get accountManagementFailed {
    return Intl.message(
      'Sorry, we could not open the account management site. Please try again in a moment, or sign out and in again if the problem continues.',
      name: 'accountManagementFailed',
      desc: '',
      args: [],
    );
  }

  /// `Refresh subscription status`
  String get refreshSubscriptionStatus {
    return Intl.message(
      'Refresh subscription status',
      name: 'refreshSubscriptionStatus',
      desc: '',
      args: [],
    );
  }

  /// `Add payment details`
  String get addPaymentDetails {
    return Intl.message(
      'Add payment details',
      name: 'addPaymentDetails',
      desc: '',
      args: [],
    );
  }

  /// `Reactivate subscription`
  String get reactivateSubscription {
    return Intl.message(
      'Reactivate subscription',
      name: 'reactivateSubscription',
      desc: '',
      args: [],
    );
  }

  /// `The Kee Vault service does cost us money to run so after a free trial we request a small yearly contribution. You can add your payment details at any time during the trial.`
  String get trialRegistrationPricing {
    return Intl.message(
      'The Kee Vault service does cost us money to run so after a free trial we request a small yearly contribution. You can add your payment details at any time during the trial.',
      name: 'trialRegistrationPricing',
      desc: '',
      args: [],
    );
  }

  /// `Welcome! Your free trial currently ends on {date}. Add your payment details any time before then to keep using Kee Vault.`
  String trialRegistrationWelcome(Object date) {
    return Intl.message(
      'Welcome! Your free trial currently ends on $date. Add your payment details any time before then to keep using Kee Vault.',
      name: 'trialRegistrationWelcome',
      desc: '',
      args: [date],
    );
  }

  /// `Subscription status updated`
  String get subscriptionStatusRefreshed {
    return Intl.message(
      'Subscription status updated',
      name: 'subscriptionStatusRefreshed',
      desc: '',
      args: [],
    );
  }

  /// `Auto-lock`
  String get autoLockSettingsGroup {
    return Intl.message(
      'Auto-lock',
      name: 'autoLockSettingsGroup',
      desc: '',
      args: [],
    );
  }

  /// `Lock after being idle for`
  String get autoLockIdle {
    return Intl.message(
      'Lock after being idle for',
      name: 'autoLockIdle',
      desc: '',
      args: [],
    );
  }

  /// `Never`
  String get autoLockNever {
    return Intl.message('Never', name: 'autoLockNever', desc: '', args: []);
  }

  /// `{minutes, plural, =1{1 minute} other{{minutes} minutes}}`
  String autoLockMinutes(num minutes) {
    return Intl.plural(
      minutes,
      one: '1 minute',
      other: '$minutes minutes',
      name: 'autoLockMinutes',
      desc: '',
      args: [minutes],
    );
  }

  /// `{hours, plural, =1{1 hour} other{{hours} hours}}`
  String autoLockHours(num hours) {
    return Intl.plural(
      hours,
      one: '1 hour',
      other: '$hours hours',
      name: 'autoLockHours',
      desc: '',
      args: [hours],
    );
  }

  /// `Lock when the computer is locked`
  String get autoLockOnOsLock {
    return Intl.message(
      'Lock when the computer is locked',
      name: 'autoLockOnOsLock',
      desc: '',
      args: [],
    );
  }

  /// `Lock when the window or tab is hidden`
  String get autoLockOnHide {
    return Intl.message(
      'Lock when the window or tab is hidden',
      name: 'autoLockOnHide',
      desc: '',
      args: [],
    );
  }

  /// `Clipboard`
  String get clipboardSettingsGroup {
    return Intl.message(
      'Clipboard',
      name: 'clipboardSettingsGroup',
      desc: '',
      args: [],
    );
  }

  /// `Clear copied passwords after`
  String get clipboardClearAfter {
    return Intl.message(
      'Clear copied passwords after',
      name: 'clipboardClearAfter',
      desc: '',
      args: [],
    );
  }

  /// `Copied passwords and codes are removed from the clipboard after this time, if they are still there when it ends.`
  String get clipboardClearDescription {
    return Intl.message(
      'Copied passwords and codes are removed from the clipboard after this time, if they are still there when it ends.',
      name: 'clipboardClearDescription',
      desc: '',
      args: [],
    );
  }

  /// `Never`
  String get clipboardClearNever {
    return Intl.message(
      'Never',
      name: 'clipboardClearNever',
      desc: '',
      args: [],
    );
  }

  /// `{seconds, plural, =1{1 second} other{{seconds} seconds}}`
  String clipboardClearSeconds(num seconds) {
    return Intl.plural(
      seconds,
      one: '1 second',
      other: '$seconds seconds',
      name: 'clipboardClearSeconds',
      desc: '',
      args: [seconds],
    );
  }

  /// `{minutes, plural, =1{1 minute} other{{minutes} minutes}}`
  String clipboardClearMinutes(num minutes) {
    return Intl.plural(
      minutes,
      one: '1 minute',
      other: '$minutes minutes',
      name: 'clipboardClearMinutes',
      desc: '',
      args: [minutes],
    );
  }

  /// `Kee Vault could not save your changes so it has not locked. Please save manually.`
  String get autoLockSaveFailed {
    return Intl.message(
      'Kee Vault could not save your changes so it has not locked. Please save manually.',
      name: 'autoLockSaveFailed',
      desc: '',
      args: [],
    );
  }

  /// `Saved during lock`
  String get savedDuringLockLabel {
    return Intl.message(
      'Saved during lock',
      name: 'savedDuringLockLabel',
      desc: '',
      args: [],
    );
  }

  /// `Opening your file. This may take a while.`
  String get importMayTakeAWhile {
    return Intl.message(
      'Opening your file. This may take a while.',
      name: 'importMayTakeAWhile',
      desc: '',
      args: [],
    );
  }

  /// `Forgot password`
  String get accResetForgotPassword {
    return Intl.message(
      'Forgot password',
      name: 'accResetForgotPassword',
      desc: '',
      args: [],
    );
  }

  /// `Oh no!`
  String get accResetOhNo {
    return Intl.message('Oh no!', name: 'accResetOhNo', desc: '', args: []);
  }

  /// `Unlike most online services, Kee Vault never knows your master password and can never access anything within your Vault so a forgotten password means the data inside your Vault is gone forever.`
  String get accResetDesc1 {
    return Intl.message(
      'Unlike most online services, Kee Vault never knows your master password and can never access anything within your Vault so a forgotten password means the data inside your Vault is gone forever.',
      name: 'accResetDesc1',
      desc: '',
      args: [],
    );
  }

  /// `There are no "back doors" we can open for you, no matter how much beer and cake you offer us!`
  String get accResetDesc2 {
    return Intl.message(
      'There are no "back doors" we can open for you, no matter how much beer and cake you offer us!',
      name: 'accResetDesc2',
      desc: '',
      args: [],
    );
  }

  /// `Maybe sleep on it and see if you can remember it later. If that doesn't help you can reset your account to a new and empty vault to get started again.`
  String get accResetDesc3 {
    return Intl.message(
      'Maybe sleep on it and see if you can remember it later. If that doesn\'t help you can reset your account to a new and empty vault to get started again.',
      name: 'accResetDesc3',
      desc: '',
      args: [],
    );
  }

  /// `To start the reset process, enter your email address below.`
  String get accResetDesc5 {
    return Intl.message(
      'To start the reset process, enter your email address below.',
      name: 'accResetDesc5',
      desc: '',
      args: [],
    );
  }

  /// `An email will be sent to the address entered above providing the owner of the email account with instructions for the next step in the reset process.`
  String get accResetDesc6 {
    return Intl.message(
      'An email will be sent to the address entered above providing the owner of the email account with instructions for the next step in the reset process.',
      name: 'accResetDesc6',
      desc: '',
      args: [],
    );
  }

  /// `I understand that this operation will delete everything within my Kee Vault`
  String get accResetIUnderstand {
    return Intl.message(
      'I understand that this operation will delete everything within my Kee Vault',
      name: 'accResetIUnderstand',
      desc: '',
      args: [],
    );
  }

  /// `Send Reset email`
  String get accResetSendEmail {
    return Intl.message(
      'Send Reset email',
      name: 'accResetSendEmail',
      desc: '',
      args: [],
    );
  }

  /// `Reset Started`
  String get accResetStarted {
    return Intl.message(
      'Reset Started',
      name: 'accResetStarted',
      desc: '',
      args: [],
    );
  }

  /// `Please check your emails to continue.`
  String get accResetCheckEmails {
    return Intl.message(
      'Please check your emails to continue.',
      name: 'accResetCheckEmails',
      desc: '',
      args: [],
    );
  }

  /// `Vault Reset`
  String get accResetVaultReset {
    return Intl.message(
      'Vault Reset',
      name: 'accResetVaultReset',
      desc: '',
      args: [],
    );
  }

  /// `You have {minutes} minutes to complete this final step.`
  String accResetTimeLimit(Object minutes) {
    return Intl.message(
      'You have $minutes minutes to complete this final step.',
      name: 'accResetTimeLimit',
      desc: '',
      args: [minutes],
    );
  }

  /// `Choose a new secure (but memorable!) password and enter it twice below.`
  String get accResetChooseNewPassword {
    return Intl.message(
      'Choose a new secure (but memorable!) password and enter it twice below.',
      name: 'accResetChooseNewPassword',
      desc: '',
      args: [],
    );
  }

  /// `I know that all passwords and information stored in my Kee Vault will be permanently deleted now.`
  String get accResetIKnow {
    return Intl.message(
      'I know that all passwords and information stored in my Kee Vault will be permanently deleted now.',
      name: 'accResetIKnow',
      desc: '',
      args: [],
    );
  }

  /// `Reset my Kee Vault`
  String get accResetResetMyVault {
    return Intl.message(
      'Reset my Kee Vault',
      name: 'accResetResetMyVault',
      desc: '',
      args: [],
    );
  }

  /// `Link expired`
  String get accResetLinkExpired {
    return Intl.message(
      'Link expired',
      name: 'accResetLinkExpired',
      desc: '',
      args: [],
    );
  }

  /// `Sorry, the reset link you followed has expired so you will need to start the reset process again. Next time please complete the process within one hour.`
  String get accResetLinkExpiredDetails {
    return Intl.message(
      'Sorry, the reset link you followed has expired so you will need to start the reset process again. Next time please complete the process within one hour.',
      name: 'accResetLinkExpiredDetails',
      desc: '',
      args: [],
    );
  }

  /// `We have reset your account but your subscription needs to be re-enabled before your new Vault can be created. Sign in again to continue.`
  String get accResetNeedsSubscription {
    return Intl.message(
      'We have reset your account but your subscription needs to be re-enabled before your new Vault can be created. Sign in again to continue.',
      name: 'accResetNeedsSubscription',
      desc: '',
      args: [],
    );
  }

  /// `Your account has been reset. Sign in with your new password to open your new, empty Vault.`
  String get accResetFinished {
    return Intl.message(
      'Your account has been reset. Sign in with your new password to open your new, empty Vault.',
      name: 'accResetFinished',
      desc: '',
      args: [],
    );
  }

  /// `Something went wrong and your account has not been reset. Please try again in a moment, and check your emails for confirmation if applicable. If it keeps happening ask on the community forum: https://forum.kee.pm`
  String get accResetFailed {
    return Intl.message(
      'Something went wrong and your account has not been reset. Please try again in a moment, and check your emails for confirmation if applicable. If it keeps happening ask on the community forum: https://forum.kee.pm',
      name: 'accResetFailed',
      desc: '',
      args: [],
    );
  }

  /// `Thanks! Email verification was successful`
  String get startupLinkVerificationSuccess {
    return Intl.message(
      'Thanks! Email verification was successful',
      name: 'startupLinkVerificationSuccess',
      desc: '',
      args: [],
    );
  }

  /// `Email verification did not work. Please ensure the link you click on or copy/paste is not cut off and does not contain extra characters after the end.`
  String get startupLinkVerificationFailure {
    return Intl.message(
      'Email verification did not work. Please ensure the link you click on or copy/paste is not cut off and does not contain extra characters after the end.',
      name: 'startupLinkVerificationFailure',
      desc: '',
      args: [],
    );
  }

  /// `The demo Vault is not available in this version yet.`
  String get startupLinkDemoUnavailable {
    return Intl.message(
      'The demo Vault is not available in this version yet.',
      name: 'startupLinkDemoUnavailable',
      desc: '',
      args: [],
    );
  }

  /// `Please sign in to continue.`
  String get startupLinkPleaseSignIn {
    return Intl.message(
      'Please sign in to continue.',
      name: 'startupLinkPleaseSignIn',
      desc: '',
      args: [],
    );
  }

  /// `Select an entry`
  String get selectAnEntry {
    return Intl.message(
      'Select an entry',
      name: 'selectAnEntry',
      desc: '',
      args: [],
    );
  }

  /// `Choose an entry from the list to view or edit it, or create a new one.`
  String get selectAnEntryHint {
    return Intl.message(
      'Choose an entry from the list to view or edit it, or create a new one.',
      name: 'selectAnEntryHint',
      desc: '',
      args: [],
    );
  }

  /// `Copy username`
  String get copyUsername {
    return Intl.message(
      'Copy username',
      name: 'copyUsername',
      desc: '',
      args: [],
    );
  }

  /// `Copy password`
  String get copyPassword {
    return Intl.message(
      'Copy password',
      name: 'copyPassword',
      desc: '',
      args: [],
    );
  }

  /// `Copy URL`
  String get copyUrl {
    return Intl.message('Copy URL', name: 'copyUrl', desc: '', args: []);
  }

  /// `Copy one-time password`
  String get copyTotp {
    return Intl.message(
      'Copy one-time password',
      name: 'copyTotp',
      desc: '',
      args: [],
    );
  }

  /// `Edit`
  String get editEntry {
    return Intl.message('Edit', name: 'editEntry', desc: '', args: []);
  }

  /// `Copied`
  String get entryCopied {
    return Intl.message('Copied', name: 'entryCopied', desc: '', args: []);
  }

  /// `There is nothing to copy`
  String get nothingToCopy {
    return Intl.message(
      'There is nothing to copy',
      name: 'nothingToCopy',
      desc: '',
      args: [],
    );
  }

  /// `Delete this entry? It will be moved to the recycle bin unless it is already there, in which case it is deleted permanently.`
  String get confirmDeleteEntry {
    return Intl.message(
      'Delete this entry? It will be moved to the recycle bin unless it is already there, in which case it is deleted permanently.',
      name: 'confirmDeleteEntry',
      desc: '',
      args: [],
    );
  }

  /// `Show filters`
  String get showFilters {
    return Intl.message(
      'Show filters',
      name: 'showFilters',
      desc: '',
      args: [],
    );
  }

  /// `Hide filters`
  String get hideFilters {
    return Intl.message(
      'Hide filters',
      name: 'hideFilters',
      desc: '',
      args: [],
    );
  }

  /// `Entries`
  String get entryListPane {
    return Intl.message('Entries', name: 'entryListPane', desc: '', args: []);
  }

  /// `Entry details`
  String get entryDetailPane {
    return Intl.message(
      'Entry details',
      name: 'entryDetailPane',
      desc: '',
      args: [],
    );
  }

  /// `Filters`
  String get filtersPane {
    return Intl.message('Filters', name: 'filtersPane', desc: '', args: []);
  }

  /// `Entry`
  String get menuEntry {
    return Intl.message('Entry', name: 'menuEntry', desc: '', args: []);
  }

  /// `Vault`
  String get menuVault {
    return Intl.message('Vault', name: 'menuVault', desc: '', args: []);
  }

  /// `An update is ready. Restart Kee Vault to apply it.`
  String get updateReadyBanner {
    return Intl.message(
      'An update is ready. Restart Kee Vault to apply it.',
      name: 'updateReadyBanner',
      desc: '',
      args: [],
    );
  }

  /// `Restart`
  String get updateRestart {
    return Intl.message('Restart', name: 'updateRestart', desc: '', args: []);
  }

  /// `Your vault could not be saved and locked, so the update was not applied. Please save your changes and try again.`
  String get updateNotApplied {
    return Intl.message(
      'Your vault could not be saved and locked, so the update was not applied. Please save your changes and try again.',
      name: 'updateNotApplied',
      desc: '',
      args: [],
    );
  }

  /// `You have unsaved changes. Please save your vault first, then try again.`
  String get accountChangeSaveFirst {
    return Intl.message(
      'You have unsaved changes. Please save your vault first, then try again.',
      name: 'accountChangeSaveFirst',
      desc: '',
      args: [],
    );
  }

  /// `Please wait a moment until background vault updates have completed, then try again.`
  String get accountChangeWaitForSync {
    return Intl.message(
      'Please wait a moment until background vault updates have completed, then try again.',
      name: 'accountChangeWaitForSync',
      desc: '',
      args: [],
    );
  }

  /// `Offline. Changes are saved on this device and will sync when you reconnect.`
  String get offlineIndicator {
    return Intl.message(
      'Offline. Changes are saved on this device and will sync when you reconnect.',
      name: 'offlineIndicator',
      desc: '',
      args: [],
    );
  }

  /// `Kee Vault is open in another tab`
  String get otherTabTitle {
    return Intl.message(
      'Kee Vault is open in another tab',
      name: 'otherTabTitle',
      desc: '',
      args: [],
    );
  }

  /// `Only one tab can work with your vault at a time, so that changes made in different tabs cannot overwrite each other.`
  String get otherTabBody {
    return Intl.message(
      'Only one tab can work with your vault at a time, so that changes made in different tabs cannot overwrite each other.',
      name: 'otherTabBody',
      desc: '',
      args: [],
    );
  }

  /// `Use here instead`
  String get useHereInstead {
    return Intl.message(
      'Use here instead',
      name: 'useHereInstead',
      desc: '',
      args: [],
    );
  }

  /// `This screen could not be loaded.`
  String get screenLoadFailed {
    return Intl.message(
      'This screen could not be loaded.',
      name: 'screenLoadFailed',
      desc: '',
      args: [],
    );
  }

  /// `Storage in this browser`
  String get webStorageGroup {
    return Intl.message(
      'Storage in this browser',
      name: 'webStorageGroup',
      desc: '',
      args: [],
    );
  }

  /// `Protected. Your browser has agreed not to delete this site's data automatically.`
  String get webStoragePersistent {
    return Intl.message(
      'Protected. Your browser has agreed not to delete this site\'s data automatically.',
      name: 'webStoragePersistent',
      desc: '',
      args: [],
    );
  }

  /// `Partly protected. Your browser has agreed not to delete this site's data automatically, but it can still be lost, for example if you clear site data or lose this device. Export a backup regularly.`
  String get webStoragePartlyProtectedFree {
    return Intl.message(
      'Partly protected. Your browser has agreed not to delete this site\'s data automatically, but it can still be lost, for example if you clear site data or lose this device. Export a backup regularly.',
      name: 'webStoragePartlyProtectedFree',
      desc: '',
      args: [],
    );
  }

  /// `Not protected. Your browser may delete this site's data without asking, for example when it is short of space.`
  String get webStorageNotPersistent {
    return Intl.message(
      'Not protected. Your browser may delete this site\'s data without asking, for example when it is short of space.',
      name: 'webStorageNotPersistent',
      desc: '',
      args: [],
    );
  }

  /// `Checking whether your browser protects this site's data.`
  String get webStorageUnknown {
    return Intl.message(
      'Checking whether your browser protects this site\'s data.',
      name: 'webStorageUnknown',
      desc: '',
      args: [],
    );
  }

  /// `Last backup: {date}`
  String freeVaultLastBackup(Object date) {
    return Intl.message(
      'Last backup: $date',
      name: 'freeVaultLastBackup',
      desc: '',
      args: [date],
    );
  }

  /// `You have not exported a backup of this vault yet.`
  String get freeVaultNeverBackedUp {
    return Intl.message(
      'You have not exported a backup of this vault yet.',
      name: 'freeVaultNeverBackedUp',
      desc: '',
      args: [],
    );
  }

  /// `Export backup`
  String get freeVaultExportBackup {
    return Intl.message(
      'Export backup',
      name: 'freeVaultExportBackup',
      desc: '',
      args: [],
    );
  }

  /// `Your free vault exists only in this browser. Export a backup now, or create a Kee Vault account to keep a protected copy online.`
  String get freeVaultBackupReminder {
    return Intl.message(
      'Your free vault exists only in this browser. Export a backup now, or create a Kee Vault account to keep a protected copy online.',
      name: 'freeVaultBackupReminder',
      desc: '',
      args: [],
    );
  }

  /// `Your free vault exists only in this browser, and the browser has not promised to keep it. Export a backup now, or create a Kee Vault account to keep a protected copy online.`
  String get freeVaultBackupReminderUnprotected {
    return Intl.message(
      'Your free vault exists only in this browser, and the browser has not promised to keep it. Export a backup now, or create a Kee Vault account to keep a protected copy online.',
      name: 'freeVaultBackupReminderUnprotected',
      desc: '',
      args: [],
    );
  }

  /// `Export backup now`
  String get freeVaultBackupNow {
    return Intl.message(
      'Export backup now',
      name: 'freeVaultBackupNow',
      desc: '',
      args: [],
    );
  }

  /// `Remind me tomorrow`
  String get freeVaultRemindTomorrow {
    return Intl.message(
      'Remind me tomorrow',
      name: 'freeVaultRemindTomorrow',
      desc: '',
      args: [],
    );
  }

  /// `Please read: this vault lives only in this browser`
  String get webFreeVaultWarningTitle {
    return Intl.message(
      'Please read: this vault lives only in this browser',
      name: 'webFreeVaultWarningTitle',
      desc: '',
      args: [],
    );
  }

  /// `The vault will exist only in this browser on this device.`
  String get webFreeVaultWarning1 {
    return Intl.message(
      'The vault will exist only in this browser on this device.',
      name: 'webFreeVaultWarning1',
      desc: '',
      args: [],
    );
  }

  /// `Your browser may delete it, for example if you clear site data, use a private window, or (in Safari) do not visit for seven days.`
  String get webFreeVaultWarning2 {
    return Intl.message(
      'Your browser may delete it, for example if you clear site data, use a private window, or (in Safari) do not visit for seven days.',
      name: 'webFreeVaultWarning2',
      desc: '',
      args: [],
    );
  }

  /// `Kee Vault cannot recover a vault that has been deleted.`
  String get webFreeVaultWarning3 {
    return Intl.message(
      'Kee Vault cannot recover a vault that has been deleted.',
      name: 'webFreeVaultWarning3',
      desc: '',
      args: [],
    );
  }

  /// `Create a Kee Vault account, or export a backup regularly, to stay safe.`
  String get webFreeVaultWarning4 {
    return Intl.message(
      'Create a Kee Vault account, or export a backup regularly, to stay safe.',
      name: 'webFreeVaultWarning4',
      desc: '',
      args: [],
    );
  }

  /// `Your browser refused to protect this vault from automatic deletion, so the risk is higher than usual.`
  String get webFreeVaultPersistenceDenied {
    return Intl.message(
      'Your browser refused to protect this vault from automatic deletion, so the risk is higher than usual.',
      name: 'webFreeVaultPersistenceDenied',
      desc: '',
      args: [],
    );
  }

  /// `Your browser has agreed not to delete this site's data automatically. You can still lose the vault by clearing site data.`
  String get webFreeVaultPersistenceGranted {
    return Intl.message(
      'Your browser has agreed not to delete this site\'s data automatically. You can still lose the vault by clearing site data.',
      name: 'webFreeVaultPersistenceGranted',
      desc: '',
      args: [],
    );
  }

  /// `I understand that this vault could be lost`
  String get webFreeVaultAck {
    return Intl.message(
      'I understand that this vault could be lost',
      name: 'webFreeVaultAck',
      desc: '',
      args: [],
    );
  }

  /// `Your changes could not be saved`
  String get quitAnywayTitle {
    return Intl.message(
      'Your changes could not be saved',
      name: 'quitAnywayTitle',
      desc: '',
      args: [],
    );
  }

  /// `Kee Vault could not save your latest changes to this computer. Quit anyway (discard changes)?`
  String get quitAnywayContent {
    return Intl.message(
      'Kee Vault could not save your latest changes to this computer. Quit anyway (discard changes)?',
      name: 'quitAnywayContent',
      desc: '',
      args: [],
    );
  }

  /// `Quit and discard`
  String get quitAnywayConfirm {
    return Intl.message(
      'Quit and discard',
      name: 'quitAnywayConfirm',
      desc: '',
      args: [],
    );
  }

  /// `Keep open`
  String get quitAnywayKeepOpen {
    return Intl.message(
      'Keep open',
      name: 'quitAnywayKeepOpen',
      desc: '',
      args: [],
    );
  }

  /// `Window`
  String get menuWindow {
    return Intl.message('Window', name: 'menuWindow', desc: '', args: []);
  }

  /// `Main menu`
  String get mainMenu {
    return Intl.message('Main menu', name: 'mainMenu', desc: '', args: []);
  }

  /// `Sort entries`
  String get sortEntries {
    return Intl.message(
      'Sort entries',
      name: 'sortEntries',
      desc: '',
      args: [],
    );
  }

  /// `Entry`
  String get newEntryShort {
    return Intl.message('Entry', name: 'newEntryShort', desc: '', args: []);
  }

  /// `Filter by group, label, colour and text`
  String get introWideFilters {
    return Intl.message(
      'Filter by group, label, colour and text',
      name: 'introWideFilters',
      desc: '',
      args: [],
    );
  }

  /// `Show the filters to filter by group, label, colour and text`
  String get introWideFiltersHidden {
    return Intl.message(
      'Show the filters to filter by group, label, colour and text',
      name: 'introWideFiltersHidden',
      desc: '',
      args: [],
    );
  }

  /// `Search and sort your entries`
  String get introWideSearchSort {
    return Intl.message(
      'Search and sort your entries',
      name: 'introWideSearchSort',
      desc: '',
      args: [],
    );
  }

  /// `Your password entries`
  String get introWideEntries {
    return Intl.message(
      'Your password entries',
      name: 'introWideEntries',
      desc: '',
      args: [],
    );
  }

  /// `Import from another app`
  String get importFromAnotherApp {
    return Intl.message(
      'Import from another app',
      name: 'importFromAnotherApp',
      desc: '',
      args: [],
    );
  }

  /// `Passwords exported from another password manager, browser or spreadsheet.`
  String get importFromAnotherAppSubtitle {
    return Intl.message(
      'Passwords exported from another password manager, browser or spreadsheet.',
      name: 'importFromAnotherAppSubtitle',
      desc: '',
      args: [],
    );
  }

  /// `CSV file`
  String get importFormatCsv {
    return Intl.message(
      'CSV file',
      name: 'importFormatCsv',
      desc: '',
      args: [],
    );
  }

  /// `Any app or spreadsheet`
  String get importFormatCsvSubtitle {
    return Intl.message(
      'Any app or spreadsheet',
      name: 'importFormatCsvSubtitle',
      desc: '',
      args: [],
    );
  }

  /// `1Password`
  String get importFormat1Password {
    return Intl.message(
      '1Password',
      name: 'importFormat1Password',
      desc: '',
      args: [],
    );
  }

  /// `.1pux or .csv`
  String get importFormat1PasswordSubtitle {
    return Intl.message(
      '.1pux or .csv',
      name: 'importFormat1PasswordSubtitle',
      desc: '',
      args: [],
    );
  }

  /// `Bitwarden`
  String get importFormatBitwarden {
    return Intl.message(
      'Bitwarden',
      name: 'importFormatBitwarden',
      desc: '',
      args: [],
    );
  }

  /// `.json or .csv`
  String get importFormatBitwardenSubtitle {
    return Intl.message(
      '.json or .csv',
      name: 'importFormatBitwardenSubtitle',
      desc: '',
      args: [],
    );
  }

  /// `Dashlane`
  String get importFormatDashlane {
    return Intl.message(
      'Dashlane',
      name: 'importFormatDashlane',
      desc: '',
      args: [],
    );
  }

  /// `.zip or .csv`
  String get importFormatDashlaneSubtitle {
    return Intl.message(
      '.zip or .csv',
      name: 'importFormatDashlaneSubtitle',
      desc: '',
      args: [],
    );
  }

  /// `LastPass`
  String get importFormatLastPass {
    return Intl.message(
      'LastPass',
      name: 'importFormatLastPass',
      desc: '',
      args: [],
    );
  }

  /// `.csv`
  String get importFormatLastPassSubtitle {
    return Intl.message(
      '.csv',
      name: 'importFormatLastPassSubtitle',
      desc: '',
      args: [],
    );
  }

  /// `Google Password Manager / Chrome`
  String get importFormatChrome {
    return Intl.message(
      'Google Password Manager / Chrome',
      name: 'importFormatChrome',
      desc: '',
      args: [],
    );
  }

  /// `Also Edge, Brave and other Chromium browsers (.csv)`
  String get importFormatChromeSubtitle {
    return Intl.message(
      'Also Edge, Brave and other Chromium browsers (.csv)',
      name: 'importFormatChromeSubtitle',
      desc: '',
      args: [],
    );
  }

  /// `Firefox`
  String get importFormatFirefox {
    return Intl.message(
      'Firefox',
      name: 'importFormatFirefox',
      desc: '',
      args: [],
    );
  }

  /// `.csv from desktop Firefox`
  String get importFormatFirefoxSubtitle {
    return Intl.message(
      '.csv from desktop Firefox',
      name: 'importFormatFirefoxSubtitle',
      desc: '',
      args: [],
    );
  }

  /// `Apple Passwords`
  String get importFormatApple {
    return Intl.message(
      'Apple Passwords',
      name: 'importFormatApple',
      desc: '',
      args: [],
    );
  }

  /// `.csv`
  String get importFormatAppleSubtitle {
    return Intl.message(
      '.csv',
      name: 'importFormatAppleSubtitle',
      desc: '',
      args: [],
    );
  }

  /// `Choose file`
  String get importChooseFile {
    return Intl.message(
      'Choose file',
      name: 'importChooseFile',
      desc: '',
      args: [],
    );
  }

  /// `Choose a different file`
  String get importChooseDifferentFile {
    return Intl.message(
      'Choose a different file',
      name: 'importChooseDifferentFile',
      desc: '',
      args: [],
    );
  }

  /// `Reading file…`
  String get importReading {
    return Intl.message(
      'Reading file…',
      name: 'importReading',
      desc: '',
      args: [],
    );
  }

  /// `Importing…`
  String get importing {
    return Intl.message('Importing…', name: 'importing', desc: '', args: []);
  }

  /// `Nothing to import`
  String get importNothingToImport {
    return Intl.message(
      'Nothing to import',
      name: 'importNothingToImport',
      desc: '',
      args: [],
    );
  }

  /// `{count, plural, =1{1 entry} other{{count} entries}} in {groups, plural, =1{1 group} other{{groups} groups}}`
  String importPreviewSummary(num count, num groups) {
    return Intl.message(
      '${Intl.plural(count, one: '1 entry', other: '$count entries')} in ${Intl.plural(groups, one: '1 group', other: '$groups groups')}',
      name: 'importPreviewSummary',
      desc: '',
      args: [count, groups],
    );
  }

  /// `{count, plural, =1{First entry} other{First {count} entries}}`
  String importFirstTitles(num count) {
    return Intl.plural(
      count,
      one: 'First entry',
      other: 'First $count entries',
      name: 'importFirstTitles',
      desc: '',
      args: [count],
    );
  }

  /// `Import {count, plural, =1{1 entry} other{{count} entries}}`
  String importConfirm(num count) {
    return Intl.message(
      'Import ${Intl.plural(count, one: '1 entry', other: '$count entries')}',
      name: 'importConfirm',
      desc: '',
      args: [count],
    );
  }

  /// `{count, plural, =1{1 item will not be imported} other{{count} items will not be imported}}`
  String importSkippedSummary(num count) {
    return Intl.plural(
      count,
      one: '1 item will not be imported',
      other: '$count items will not be imported',
      name: 'importSkippedSummary',
      desc: '',
      args: [count],
    );
  }

  /// `Warnings`
  String get importWarnings {
    return Intl.message('Warnings', name: 'importWarnings', desc: '', args: []);
  }

  /// `{count, plural, =1{1 login} other{{count} logins}}`
  String importKindLogin(num count) {
    return Intl.plural(
      count,
      one: '1 login',
      other: '$count logins',
      name: 'importKindLogin',
      desc: '',
      args: [count],
    );
  }

  /// `{count, plural, =1{1 secure note} other{{count} secure notes}}`
  String importKindNote(num count) {
    return Intl.plural(
      count,
      one: '1 secure note',
      other: '$count secure notes',
      name: 'importKindNote',
      desc: '',
      args: [count],
    );
  }

  /// `{count, plural, =1{1 card} other{{count} cards}}`
  String importKindCard(num count) {
    return Intl.plural(
      count,
      one: '1 card',
      other: '$count cards',
      name: 'importKindCard',
      desc: '',
      args: [count],
    );
  }

  /// `{count, plural, =1{1 identity} other{{count} identities}}`
  String importKindIdentity(num count) {
    return Intl.plural(
      count,
      one: '1 identity',
      other: '$count identities',
      name: 'importKindIdentity',
      desc: '',
      args: [count],
    );
  }

  /// `{count, plural, =1{1 bank account} other{{count} bank accounts}}`
  String importKindBankAccount(num count) {
    return Intl.plural(
      count,
      one: '1 bank account',
      other: '$count bank accounts',
      name: 'importKindBankAccount',
      desc: '',
      args: [count],
    );
  }

  /// `{count, plural, =1{1 document} other{{count} documents}}`
  String importKindDocument(num count) {
    return Intl.plural(
      count,
      one: '1 document',
      other: '$count documents',
      name: 'importKindDocument',
      desc: '',
      args: [count],
    );
  }

  /// `{count, plural, =1{1 SSH key} other{{count} SSH keys}}`
  String importKindSshKey(num count) {
    return Intl.plural(
      count,
      one: '1 SSH key',
      other: '$count SSH keys',
      name: 'importKindSshKey',
      desc: '',
      args: [count],
    );
  }

  /// `{count, plural, =1{1 Wi-Fi network} other{{count} Wi-Fi networks}}`
  String importKindWifi(num count) {
    return Intl.plural(
      count,
      one: '1 Wi-Fi network',
      other: '$count Wi-Fi networks',
      name: 'importKindWifi',
      desc: '',
      args: [count],
    );
  }

  /// `{count, plural, =1{1 other item} other{{count} other items}}`
  String importKindOther(num count) {
    return Intl.plural(
      count,
      one: '1 other item',
      other: '$count other items',
      name: 'importKindOther',
      desc: '',
      args: [count],
    );
  }

  /// `File password`
  String get importPasswordLabel {
    return Intl.message(
      'File password',
      name: 'importPasswordLabel',
      desc: '',
      args: [],
    );
  }

  /// `This file is protected with a password. Enter the password you chose when you exported it.`
  String get importPasswordPrompt {
    return Intl.message(
      'This file is protected with a password. Enter the password you chose when you exported it.',
      name: 'importPasswordPrompt',
      desc: '',
      args: [],
    );
  }

  /// `That password is not correct. Try again.`
  String get importWrongPassword {
    return Intl.message(
      'That password is not correct. Try again.',
      name: 'importWrongPassword',
      desc: '',
      args: [],
    );
  }

  /// `This looks like a {format} export.`
  String importLooksLike(Object format) {
    return Intl.message(
      'This looks like a $format export.',
      name: 'importLooksLike',
      desc: '',
      args: [format],
    );
  }

  /// `Import as {format}`
  String importAsFormat(Object format) {
    return Intl.message(
      'Import as $format',
      name: 'importAsFormat',
      desc: '',
      args: [format],
    );
  }

  /// `This file contains your passwords without any protection. Delete it (and empty the bin) once the import has finished.`
  String get importPlaintextWarning {
    return Intl.message(
      'This file contains your passwords without any protection. Delete it (and empty the bin) once the import has finished.',
      name: 'importPlaintextWarning',
      desc: '',
      args: [],
    );
  }

  /// `The file you exported contains your passwords without any protection. Delete it, and empty the bin, now that the import has finished.`
  String get importDeleteExportReminder {
    return Intl.message(
      'The file you exported contains your passwords without any protection. Delete it, and empty the bin, now that the import has finished.',
      name: 'importDeleteExportReminder',
      desc: '',
      args: [],
    );
  }

  /// `The first line of the file must be a header line naming the columns below. Only the first four columns are required.`
  String get importCsvColumnsIntro {
    return Intl.message(
      'The first line of the file must be a header line naming the columns below. Only the first four columns are required.',
      name: 'importCsvColumnsIntro',
      desc: '',
      args: [],
    );
  }

  /// `Column`
  String get importCsvTableColumn {
    return Intl.message(
      'Column',
      name: 'importCsvTableColumn',
      desc: '',
      args: [],
    );
  }

  /// `Required`
  String get importCsvTableRequired {
    return Intl.message(
      'Required',
      name: 'importCsvTableRequired',
      desc: '',
      args: [],
    );
  }

  /// `Becomes`
  String get importCsvTableBecomes {
    return Intl.message(
      'Becomes',
      name: 'importCsvTableBecomes',
      desc: '',
      args: [],
    );
  }

  /// `Also accepted`
  String get importCsvTableAlternatives {
    return Intl.message(
      'Also accepted',
      name: 'importCsvTableAlternatives',
      desc: '',
      args: [],
    );
  }

  /// `Yes`
  String get importCsvYes {
    return Intl.message('Yes', name: 'importCsvYes', desc: '', args: []);
  }

  /// `No`
  String get importCsvNo {
    return Intl.message('No', name: 'importCsvNo', desc: '', args: []);
  }

  /// `The name of the entry`
  String get importCsvDescTitle {
    return Intl.message(
      'The name of the entry',
      name: 'importCsvDescTitle',
      desc: '',
      args: [],
    );
  }

  /// `The user name or login`
  String get importCsvDescUserName {
    return Intl.message(
      'The user name or login',
      name: 'importCsvDescUserName',
      desc: '',
      args: [],
    );
  }

  /// `The password`
  String get importCsvDescPassword {
    return Intl.message(
      'The password',
      name: 'importCsvDescPassword',
      desc: '',
      args: [],
    );
  }

  /// `The web address the entry is for`
  String get importCsvDescUrl {
    return Intl.message(
      'The web address the entry is for',
      name: 'importCsvDescUrl',
      desc: '',
      args: [],
    );
  }

  /// `Free text, stored as the entry's notes`
  String get importCsvDescNotes {
    return Intl.message(
      'Free text, stored as the entry\'s notes',
      name: 'importCsvDescNotes',
      desc: '',
      args: [],
    );
  }

  /// `The group the entry goes in (a single level)`
  String get importCsvDescGroup {
    return Intl.message(
      'The group the entry goes in (a single level)',
      name: 'importCsvDescGroup',
      desc: '',
      args: [],
    );
  }

  /// `Tags, separated by commas`
  String get importCsvDescTags {
    return Intl.message(
      'Tags, separated by commas',
      name: 'importCsvDescTags',
      desc: '',
      args: [],
    );
  }

  /// `Any other column becomes a custom field with that name`
  String get importCsvDescOther {
    return Intl.message(
      'Any other column becomes a custom field with that name',
      name: 'importCsvDescOther',
      desc: '',
      args: [],
    );
  }

  /// `The first line must be the header line.\nColumn order does not matter, and header names are not case-sensitive.\nCommas, semicolons or tabs are accepted as separators.\nA value that contains a comma, a double quote or a line break must be in double quotes, and a double quote inside it is written as two double quotes ("").\nUTF-8 is preferred.`
  String get importCsvRules {
    return Intl.message(
      'The first line must be the header line.\nColumn order does not matter, and header names are not case-sensitive.\nCommas, semicolons or tabs are accepted as separators.\nA value that contains a comma, a double quote or a line break must be in double quotes, and a double quote inside it is written as two double quotes ("").\nUTF-8 is preferred.',
      name: 'importCsvRules',
      desc: '',
      args: [],
    );
  }

  /// `Example`
  String get importCsvExampleTitle {
    return Intl.message(
      'Example',
      name: 'importCsvExampleTitle',
      desc: '',
      args: [],
    );
  }

  /// `Most spreadsheet apps can save in this format: choose CSV UTF-8.`
  String get importCsvSpreadsheetTip {
    return Intl.message(
      'Most spreadsheet apps can save in this format: choose CSV UTF-8.',
      name: 'importCsvSpreadsheetTip',
      desc: '',
      args: [],
    );
  }

  /// `Sign in to the LastPass web vault in a desktop browser.`
  String get importLastPassInstructions1 {
    return Intl.message(
      'Sign in to the LastPass web vault in a desktop browser.',
      name: 'importLastPassInstructions1',
      desc: '',
      args: [],
    );
  }

  /// `Open Advanced Options (the More Options menu), then choose Advanced, then Export.`
  String get importLastPassInstructions2 {
    return Intl.message(
      'Open Advanced Options (the More Options menu), then choose Advanced, then Export.',
      name: 'importLastPassInstructions2',
      desc: '',
      args: [],
    );
  }

  /// `Choose the option to export as a CSV file, enter your master password if asked, and save the file.`
  String get importLastPassInstructions3 {
    return Intl.message(
      'Choose the option to export as a CSV file, enter your master password if asked, and save the file.',
      name: 'importLastPassInstructions3',
      desc: '',
      args: [],
    );
  }

  /// `Choose the saved file below.`
  String get importLastPassInstructions4 {
    return Intl.message(
      'Choose the saved file below.',
      name: 'importLastPassInstructions4',
      desc: '',
      args: [],
    );
  }

  /// `In 1Password 8 on your computer, choose File, then Export.`
  String get import1PasswordInstructions1 {
    return Intl.message(
      'In 1Password 8 on your computer, choose File, then Export.',
      name: 'import1PasswordInstructions1',
      desc: '',
      args: [],
    );
  }

  /// `Choose the account and vault to export, then choose the format: 1PUX or CSV. 1PUX keeps more of your data, including attachments. CSV does not.`
  String get import1PasswordInstructions2 {
    return Intl.message(
      'Choose the account and vault to export, then choose the format: 1PUX or CSV. 1PUX keeps more of your data, including attachments. CSV does not.',
      name: 'import1PasswordInstructions2',
      desc: '',
      args: [],
    );
  }

  /// `Confirm with your account password or biometrics if asked, then save the file.`
  String get import1PasswordInstructions3 {
    return Intl.message(
      'Confirm with your account password or biometrics if asked, then save the file.',
      name: 'import1PasswordInstructions3',
      desc: '',
      args: [],
    );
  }

  /// `Choose the saved file below.`
  String get import1PasswordInstructions4 {
    return Intl.message(
      'Choose the saved file below.',
      name: 'import1PasswordInstructions4',
      desc: '',
      args: [],
    );
  }

  /// `Sign in to the Bitwarden web vault in a desktop browser.`
  String get importBitwardenInstructions1 {
    return Intl.message(
      'Sign in to the Bitwarden web vault in a desktop browser.',
      name: 'importBitwardenInstructions1',
      desc: '',
      args: [],
    );
  }

  /// `Choose Tools, then Export vault.`
  String get importBitwardenInstructions2 {
    return Intl.message(
      'Choose Tools, then Export vault.',
      name: 'importBitwardenInstructions2',
      desc: '',
      args: [],
    );
  }

  /// `Choose the file format: .json, .csv, or encrypted .json. For encrypted .json, choose Password protected. Account restricted exports cannot be imported here.`
  String get importBitwardenInstructions3 {
    return Intl.message(
      'Choose the file format: .json, .csv, or encrypted .json. For encrypted .json, choose Password protected. Account restricted exports cannot be imported here.',
      name: 'importBitwardenInstructions3',
      desc: '',
      args: [],
    );
  }

  /// `Enter your master password to confirm, then save the file.`
  String get importBitwardenInstructions4 {
    return Intl.message(
      'Enter your master password to confirm, then save the file.',
      name: 'importBitwardenInstructions4',
      desc: '',
      args: [],
    );
  }

  /// `Choose the saved file below.`
  String get importBitwardenInstructions5 {
    return Intl.message(
      'Choose the saved file below.',
      name: 'importBitwardenInstructions5',
      desc: '',
      args: [],
    );
  }

  /// `In the Dashlane app, open Settings, then choose Export data.`
  String get importDashlaneInstructions1 {
    return Intl.message(
      'In the Dashlane app, open Settings, then choose Export data.',
      name: 'importDashlaneInstructions1',
      desc: '',
      args: [],
    );
  }

  /// `Choose Export as CSV. This saves a .zip file. Do not use the encrypted .dash option, which Kee Vault cannot read.`
  String get importDashlaneInstructions2 {
    return Intl.message(
      'Choose Export as CSV. This saves a .zip file. Do not use the encrypted .dash option, which Kee Vault cannot read.',
      name: 'importDashlaneInstructions2',
      desc: '',
      args: [],
    );
  }

  /// `Confirm with your master password if asked, then save the file.`
  String get importDashlaneInstructions3 {
    return Intl.message(
      'Confirm with your master password if asked, then save the file.',
      name: 'importDashlaneInstructions3',
      desc: '',
      args: [],
    );
  }

  /// `Choose the saved file below.`
  String get importDashlaneInstructions4 {
    return Intl.message(
      'Choose the saved file below.',
      name: 'importDashlaneInstructions4',
      desc: '',
      args: [],
    );
  }

  /// `In Chrome, open Google Password Manager at chrome://password-manager/settings, or at passwords.google.com.`
  String get importChromeInstructions1 {
    return Intl.message(
      'In Chrome, open Google Password Manager at chrome://password-manager/settings, or at passwords.google.com.',
      name: 'importChromeInstructions1',
      desc: '',
      args: [],
    );
  }

  /// `Choose Export passwords and confirm with your device or Google account if asked.`
  String get importChromeInstructions2 {
    return Intl.message(
      'Choose Export passwords and confirm with your device or Google account if asked.',
      name: 'importChromeInstructions2',
      desc: '',
      args: [],
    );
  }

  /// `Save the CSV file, then choose it below.`
  String get importChromeInstructions3 {
    return Intl.message(
      'Save the CSV file, then choose it below.',
      name: 'importChromeInstructions3',
      desc: '',
      args: [],
    );
  }

  /// `Edge, Brave, Opera, Vivaldi and Arc produce the same kind of file.`
  String get importChromeInstructions4 {
    return Intl.message(
      'Edge, Brave, Opera, Vivaldi and Arc produce the same kind of file.',
      name: 'importChromeInstructions4',
      desc: '',
      args: [],
    );
  }

  /// `On a computer, open Firefox and go to about:logins.`
  String get importFirefoxInstructions1 {
    return Intl.message(
      'On a computer, open Firefox and go to about:logins.',
      name: 'importFirefoxInstructions1',
      desc: '',
      args: [],
    );
  }

  /// `Choose the More options (...) menu, then Export Logins.`
  String get importFirefoxInstructions2 {
    return Intl.message(
      'Choose the More options (...) menu, then Export Logins.',
      name: 'importFirefoxInstructions2',
      desc: '',
      args: [],
    );
  }

  /// `Confirm with your computer password if asked, then save the CSV file.`
  String get importFirefoxInstructions3 {
    return Intl.message(
      'Confirm with your computer password if asked, then save the CSV file.',
      name: 'importFirefoxInstructions3',
      desc: '',
      args: [],
    );
  }

  /// `Firefox on Android and iOS cannot export passwords. If your passwords are only there, sync them to desktop Firefox first, then export on the computer.`
  String get importFirefoxInstructions4 {
    return Intl.message(
      'Firefox on Android and iOS cannot export passwords. If your passwords are only there, sync them to desktop Firefox first, then export on the computer.',
      name: 'importFirefoxInstructions4',
      desc: '',
      args: [],
    );
  }

  /// `On a Mac, open the Passwords app.`
  String get importAppleInstructions1 {
    return Intl.message(
      'On a Mac, open the Passwords app.',
      name: 'importAppleInstructions1',
      desc: '',
      args: [],
    );
  }

  /// `Choose File, then Export All Passwords.`
  String get importAppleInstructions2 {
    return Intl.message(
      'Choose File, then Export All Passwords.',
      name: 'importAppleInstructions2',
      desc: '',
      args: [],
    );
  }

  /// `Confirm with your Mac login password or Touch ID if asked, then save the CSV file.`
  String get importAppleInstructions3 {
    return Intl.message(
      'Confirm with your Mac login password or Touch ID if asked, then save the CSV file.',
      name: 'importAppleInstructions3',
      desc: '',
      args: [],
    );
  }

  /// `Choose the saved file below.`
  String get importAppleInstructions4 {
    return Intl.message(
      'Choose the saved file below.',
      name: 'importAppleInstructions4',
      desc: '',
      args: [],
    );
  }

  /// `The first line of this file has no column for {columns}. Check that the file has a header line naming these columns, then try again.`
  String importErrorMissingColumns(Object columns) {
    return Intl.message(
      'The first line of this file has no column for $columns. Check that the file has a header line naming these columns, then try again.',
      name: 'importErrorMissingColumns',
      desc: '',
      args: [columns],
    );
  }

  /// `There are no rows to import in this file.`
  String get importErrorNoRows {
    return Intl.message(
      'There are no rows to import in this file.',
      name: 'importErrorNoRows',
      desc: '',
      args: [],
    );
  }

  /// `This file should be a zip archive, but it could not be opened. Check that it was not damaged or changed when it was downloaded or copied.`
  String get importErrorNotZip {
    return Intl.message(
      'This file should be a zip archive, but it could not be opened. Check that it was not damaged or changed when it was downloaded or copied.',
      name: 'importErrorNotZip',
      desc: '',
      args: [],
    );
  }

  /// `Kee Vault does not recognise this file. Check that you chose the export from the app you expected, or import it as a CSV file.`
  String get importErrorUnrecognised {
    return Intl.message(
      'Kee Vault does not recognise this file. Check that you chose the export from the app you expected, or import it as a CSV file.',
      name: 'importErrorUnrecognised',
      desc: '',
      args: [],
    );
  }

  /// `This export is locked to your Bitwarden account. Export again choosing "Password protected" or unencrypted JSON.`
  String get importErrorBitwardenAccountRestricted {
    return Intl.message(
      'This export is locked to your Bitwarden account. Export again choosing "Password protected" or unencrypted JSON.',
      name: 'importErrorBitwardenAccountRestricted',
      desc: '',
      args: [],
    );
  }

  /// `This is Dashlane's encrypted archive. Export a CSV zip from Dashlane instead.`
  String get importErrorDashlaneEncrypted {
    return Intl.message(
      'This is Dashlane\'s encrypted archive. Export a CSV zip from Dashlane instead.',
      name: 'importErrorDashlaneEncrypted',
      desc: '',
      args: [],
    );
  }

  /// `This file is too large to import. Kee Vault can import files up to 100 MB, or zip archives that unpack to 200 MB or less.`
  String get importErrorTooLarge {
    return Intl.message(
      'This file is too large to import. Kee Vault can import files up to 100 MB, or zip archives that unpack to 200 MB or less.',
      name: 'importErrorTooLarge',
      desc: '',
      args: [],
    );
  }

  /// `A quoted value that starts on row {row} is never closed. Check the double quotes on that row and the rows after it.`
  String importErrorUnterminatedQuote(Object row) {
    return Intl.message(
      'A quoted value that starts on row $row is never closed. Check the double quotes on that row and the rows after it.',
      name: 'importErrorUnterminatedQuote',
      desc: '',
      args: [row],
    );
  }

  /// `This file uses a text encoding that Kee Vault cannot read. Save it again as CSV UTF-8.`
  String get importErrorUnsupportedEncoding {
    return Intl.message(
      'This file uses a text encoding that Kee Vault cannot read. Save it again as CSV UTF-8.',
      name: 'importErrorUnsupportedEncoding',
      desc: '',
      args: [],
    );
  }

  /// `Sorry, this file could not be imported. Check that it is an export from the app you chose. If it keeps happening, ask on the community forum.`
  String get importErrorGeneric {
    return Intl.message(
      'Sorry, this file could not be imported. Check that it is an export from the app you chose. If it keeps happening, ask on the community forum.',
      name: 'importErrorGeneric',
      desc: '',
      args: [],
    );
  }

  /// `This file is not UTF-8 encoded, so it was read as Windows text. Check passwords and names that contain accented or non-English characters.`
  String get importIssueNotUtf8 {
    return Intl.message(
      'This file is not UTF-8 encoded, so it was read as Windows text. Check passwords and names that contain accented or non-English characters.',
      name: 'importIssueNotUtf8',
      desc: '',
      args: [],
    );
  }

  /// `Row {row} has fewer values than the header line. The missing values were left empty.`
  String importIssueRowTooShort(Object row) {
    return Intl.message(
      'Row $row has fewer values than the header line. The missing values were left empty.',
      name: 'importIssueRowTooShort',
      desc: '',
      args: [row],
    );
  }

  /// `Row {row} has more values than the header line. The extra values were ignored.`
  String importIssueRowTooLong(Object row) {
    return Intl.message(
      'Row $row has more values than the header line. The extra values were ignored.',
      name: 'importIssueRowTooLong',
      desc: '',
      args: [row],
    );
  }

  /// `Some one-time codes were not recognised. They were kept unchanged in a field named TOTP (not recognised).`
  String get importIssueOtpNotRecognised {
    return Intl.message(
      'Some one-time codes were not recognised. They were kept unchanged in a field named TOTP (not recognised).',
      name: 'importIssueOtpNotRecognised',
      desc: '',
      args: [],
    );
  }

  /// `Some values in the URL column were not web addresses, so they were not imported as links.`
  String get importIssueUrlNotRecognised {
    return Intl.message(
      'Some values in the URL column were not web addresses, so they were not imported as links.',
      name: 'importIssueUrlNotRecognised',
      desc: '',
      args: [],
    );
  }

  /// `Some values contained HTML codes such as &amp;. They were converted back to the characters they stand for.`
  String get importIssueHtmlEntitiesDecoded {
    return Intl.message(
      'Some values contained HTML codes such as &amp;. They were converted back to the characters they stand for.',
      name: 'importIssueHtmlEntitiesDecoded',
      desc: '',
      args: [],
    );
  }

  /// `Empty rows were skipped.`
  String get importIssueSkippedEmptyRow {
    return Intl.message(
      'Empty rows were skipped.',
      name: 'importIssueSkippedEmptyRow',
      desc: '',
      args: [],
    );
  }

  /// `Firefox Account sync records were not imported. They are not saved passwords.`
  String get importIssueSkippedFirefoxAccount {
    return Intl.message(
      'Firefox Account sync records were not imported. They are not saved passwords.',
      name: 'importIssueSkippedFirefoxAccount',
      desc: '',
      args: [],
    );
  }

  /// `Items in the trash or bin were not imported.`
  String get importIssueSkippedTrashed {
    return Intl.message(
      'Items in the trash or bin were not imported.',
      name: 'importIssueSkippedTrashed',
      desc: '',
      args: [],
    );
  }

  /// `Passkeys were not imported.`
  String get importIssueSkippedPasskey {
    return Intl.message(
      'Passkeys were not imported.',
      name: 'importIssueSkippedPasskey',
      desc: '',
      args: [],
    );
  }

  /// `Items of a type that Kee Vault cannot import were skipped.`
  String get importIssueSkippedUnsupported {
    return Intl.message(
      'Items of a type that Kee Vault cannot import were skipped.',
      name: 'importIssueSkippedUnsupported',
      desc: '',
      args: [],
    );
  }

  /// `Passkeys were kept in their entries as KeePassXC-style attributes. Kee Vault cannot use them yet.`
  String get importIssuePasskeyKept {
    return Intl.message(
      'Passkeys were kept in their entries as KeePassXC-style attributes. Kee Vault cannot use them yet.',
      name: 'importIssuePasskeyKept',
      desc: '',
      args: [],
    );
  }

  /// `Some Steam codes could not be converted to one-time codes, so they were kept as a custom field.`
  String get importIssueSteamOtp {
    return Intl.message(
      'Some Steam codes could not be converted to one-time codes, so they were kept as a custom field.',
      name: 'importIssueSteamOtp',
      desc: '',
      args: [],
    );
  }

  /// `iOS app links were not imported, because Kee Vault only matches Android apps.`
  String get importIssueIosAppDropped {
    return Intl.message(
      'iOS app links were not imported, because Kee Vault only matches Android apps.',
      name: 'importIssueIosAppDropped',
      desc: '',
      args: [],
    );
  }

  /// `Form-fill profiles (saved addresses and names) were not imported.`
  String get importIssueFormFillProfiles {
    return Intl.message(
      'Form-fill profiles (saved addresses and names) were not imported.',
      name: 'importIssueFormFillProfiles',
      desc: '',
      args: [],
    );
  }

  /// `The attachments add more than 10 MB to your vault, which may slow down syncing.`
  String get importIssueLargeAttachments {
    return Intl.message(
      'The attachments add more than 10 MB to your vault, which may slow down syncing.',
      name: 'importIssueLargeAttachments',
      desc: '',
      args: [],
    );
  }

  /// `Some invisible control characters were removed from values.`
  String get importIssueControlCharsRemoved {
    return Intl.message(
      'Some invisible control characters were removed from values.',
      name: 'importIssueControlCharsRemoved',
      desc: '',
      args: [],
    );
  }

  /// `Some values in this file could not be imported exactly as they are.`
  String get importIssueOther {
    return Intl.message(
      'Some values in this file could not be imported exactly as they are.',
      name: 'importIssueOther',
      desc: '',
      args: [],
    );
  }

  /// `Imported from {source} {dateTime}`
  String importGroupName(Object source, Object dateTime) {
    return Intl.message(
      'Imported from $source $dateTime',
      name: 'importGroupName',
      desc: '',
      args: [source, dateTime],
    );
  }

  /// `Kee browser extension`
  String get keeBrowserExtensionGroup {
    return Intl.message(
      'Kee browser extension',
      name: 'keeBrowserExtensionGroup',
      desc: '',
      args: [],
    );
  }

  /// `Starting the connection to Kee.`
  String get keeStatusStarting {
    return Intl.message(
      'Starting the connection to Kee.',
      name: 'keeStatusStarting',
      desc: '',
      args: [],
    );
  }

  /// `Another Kee Vault tab is connected to Kee. Kee Vault uses Kee in one tab at a time.`
  String get keeStatusInactive {
    return Intl.message(
      'Another Kee Vault tab is connected to Kee. Kee Vault uses Kee in one tab at a time.',
      name: 'keeStatusInactive',
      desc: '',
      args: [],
    );
  }

  /// `Looking for Kee in this browser.`
  String get keeStatusWaiting {
    return Intl.message(
      'Looking for Kee in this browser.',
      name: 'keeStatusWaiting',
      desc: '',
      args: [],
    );
  }

  /// `Kee was not found in this browser. Install it from one of these links, then keep this page open.`
  String get keeStatusNotDetected {
    return Intl.message(
      'Kee was not found in this browser. Install it from one of these links, then keep this page open.',
      name: 'keeStatusNotDetected',
      desc: '',
      args: [],
    );
  }

  /// `Update Kee to the latest version`
  String get keeStatusNeedsUpdate {
    return Intl.message(
      'Update Kee to the latest version',
      name: 'keeStatusNeedsUpdate',
      desc: '',
      args: [],
    );
  }

  /// `Connecting to Kee.`
  String get keeStatusEnabling {
    return Intl.message(
      'Connecting to Kee.',
      name: 'keeStatusEnabling',
      desc: '',
      args: [],
    );
  }

  /// `Connected to Kee.`
  String get keeStatusConnected {
    return Intl.message(
      'Connected to Kee.',
      name: 'keeStatusConnected',
      desc: '',
      args: [],
    );
  }

  /// `Chrome, Edge, Brave and other Chromium browsers`
  String get keeInstallChromium {
    return Intl.message(
      'Chrome, Edge, Brave and other Chromium browsers',
      name: 'keeInstallChromium',
      desc: '',
      args: [],
    );
  }

  /// `Firefox`
  String get keeInstallFirefox {
    return Intl.message(
      'Firefox',
      name: 'keeInstallFirefox',
      desc: '',
      args: [],
    );
  }

  /// `Tutorial`
  String get keeTutorial {
    return Intl.message('Tutorial', name: 'keeTutorial', desc: '', args: []);
  }

  /// `Keep Kee Vault open in a pinned tab or as an installed app. In Chrome you can also add this site to 'Always keep these sites active'.`
  String get keeKeepOpenAdvice {
    return Intl.message(
      'Keep Kee Vault open in a pinned tab or as an installed app. In Chrome you can also add this site to \'Always keep these sites active\'.',
      name: 'keeKeepOpenAdvice',
      desc: '',
      args: [],
    );
  }

  /// `Connect Kee to Kee Vault`
  String get keeEnableTitle {
    return Intl.message(
      'Connect Kee to Kee Vault',
      name: 'keeEnableTitle',
      desc: '',
      args: [],
    );
  }

  /// `Let the Kee browser extension connect to Kee Vault on this computer.`
  String get keeEnableDescription {
    return Intl.message(
      'Let the Kee browser extension connect to Kee Vault on this computer.',
      name: 'keeEnableDescription',
      desc: '',
      args: [],
    );
  }

  /// `Port`
  String get keePortTitle {
    return Intl.message('Port', name: 'keePortTitle', desc: '', args: []);
  }

  /// `Kee must use the same port. The default is 12546.`
  String get keePortDescription {
    return Intl.message(
      'Kee must use the same port. The default is 12546.',
      name: 'keePortDescription',
      desc: '',
      args: [],
    );
  }

  /// `Enter a port number from 1024 to 65535.`
  String get keePortInvalid {
    return Intl.message(
      'Enter a port number from 1024 to 65535.',
      name: 'keePortInvalid',
      desc: '',
      args: [],
    );
  }

  /// `Off. Kee cannot connect to Kee Vault.`
  String get keeServerStatusOff {
    return Intl.message(
      'Off. Kee cannot connect to Kee Vault.',
      name: 'keeServerStatusOff',
      desc: '',
      args: [],
    );
  }

  /// `Listening on port {port}. Connected Kee clients: {count}.`
  String keeServerStatusRunning(Object port, Object count) {
    return Intl.message(
      'Listening on port $port. Connected Kee clients: $count.',
      name: 'keeServerStatusRunning',
      desc: '',
      args: [port, count],
    );
  }

  /// `Port {port} is used by another program, probably KeePass with KeePassRPC. Close that program, or choose another port.`
  String keeServerStatusPortConflict(Object port) {
    return Intl.message(
      'Port $port is used by another program, probably KeePass with KeePassRPC. Close that program, or choose another port.',
      name: 'keeServerStatusPortConflict',
      desc: '',
      args: [port],
    );
  }

  /// `Kee Vault could not start the connection for Kee.`
  String get keeServerStatusFailed {
    return Intl.message(
      'Kee Vault could not start the connection for Kee.',
      name: 'keeServerStatusFailed',
      desc: '',
      args: [],
    );
  }

  /// `Paired Kee clients`
  String get keePairedClientsTitle {
    return Intl.message(
      'Paired Kee clients',
      name: 'keePairedClientsTitle',
      desc: '',
      args: [],
    );
  }

  /// `No Kee client is paired with Kee Vault.`
  String get keePairedClientsNone {
    return Intl.message(
      'No Kee client is paired with Kee Vault.',
      name: 'keePairedClientsNone',
      desc: '',
      args: [],
    );
  }

  /// `Expires {date}`
  String keePairedClientExpiry(Object date) {
    return Intl.message(
      'Expires $date',
      name: 'keePairedClientExpiry',
      desc: '',
      args: [date],
    );
  }

  /// `Revoke`
  String get keeRevoke {
    return Intl.message('Revoke', name: 'keeRevoke', desc: '', args: []);
  }

  /// `Revoke ‘{client}’? Kee will have to be connected again before it can use Kee Vault.`
  String keeRevokeConfirm(Object client) {
    return Intl.message(
      'Revoke ‘$client’? Kee will have to be connected again before it can use Kee Vault.',
      name: 'keeRevokeConfirm',
      desc: '',
      args: [client],
    );
  }

  /// `Your system has no secure storage for Kee's connection keys, so Kee must be connected again each time Kee Vault starts.`
  String get keeNoSecureStorage {
    return Intl.message(
      'Your system has no secure storage for Kee\'s connection keys, so Kee must be connected again each time Kee Vault starts.',
      name: 'keeNoSecureStorage',
      desc: '',
      args: [],
    );
  }

  /// `Connected to Kee`
  String get keeIconConnected {
    return Intl.message(
      'Connected to Kee',
      name: 'keeIconConnected',
      desc: '',
      args: [],
    );
  }

  /// `Waiting for Kee`
  String get keeIconWaiting {
    return Intl.message(
      'Waiting for Kee',
      name: 'keeIconWaiting',
      desc: '',
      args: [],
    );
  }

  /// `Kee was not found in this browser`
  String get keeIconNotDetected {
    return Intl.message(
      'Kee was not found in this browser',
      name: 'keeIconNotDetected',
      desc: '',
      args: [],
    );
  }

  /// `Kee needs to be updated`
  String get keeIconNeedsUpdate {
    return Intl.message(
      'Kee needs to be updated',
      name: 'keeIconNeedsUpdate',
      desc: '',
      args: [],
    );
  }

  /// `Kee cannot connect to Kee Vault. Open Settings for details.`
  String get keeIconFailed {
    return Intl.message(
      'Kee cannot connect to Kee Vault. Open Settings for details.',
      name: 'keeIconFailed',
      desc: '',
      args: [],
    );
  }

  /// `Kee wants to fill in a form. Unlock Kee Vault to continue.`
  String get keeUnlockBanner {
    return Intl.message(
      'Kee wants to fill in a form. Unlock Kee Vault to continue.',
      name: 'keeUnlockBanner',
      desc: '',
      args: [],
    );
  }

  /// `Connect Kee`
  String get keePairingTitle {
    return Intl.message(
      'Connect Kee',
      name: 'keePairingTitle',
      desc: '',
      args: [],
    );
  }

  /// `Enter this code in Kee to connect it to Kee Vault. Only do this if you just asked Kee to connect.`
  String get keePairingExplanation {
    return Intl.message(
      'Enter this code in Kee to connect it to Kee Vault. Only do this if you just asked Kee to connect.',
      name: 'keePairingExplanation',
      desc: '',
      args: [],
    );
  }

  /// `A program that did not give a valid name. Be careful.`
  String get keePairingUnnamedClient {
    return Intl.message(
      'A program that did not give a valid name. Be careful.',
      name: 'keePairingUnnamedClient',
      desc: '',
      args: [],
    );
  }

  /// `The program did not describe itself. Be careful.`
  String get keePairingNoDescription {
    return Intl.message(
      'The program did not describe itself. Be careful.',
      name: 'keePairingNoDescription',
      desc: '',
      args: [],
    );
  }

  /// `Kee could not use the URL settings of ‘{title}’: a regular expression is not valid.`
  String keeProblemInvalidRegex(Object title) {
    return Intl.message(
      'Kee could not use the URL settings of ‘$title’: a regular expression is not valid.',
      name: 'keeProblemInvalidRegex',
      desc: '',
      args: [title],
    );
  }

  /// `Kee could not read the Kee settings of ‘{title}’, so it used the defaults.`
  String keeProblemInvalidConfiguration(Object title) {
    return Intl.message(
      'Kee could not read the Kee settings of ‘$title’, so it used the defaults.',
      name: 'keeProblemInvalidConfiguration',
      desc: '',
      args: [title],
    );
  }

  /// `Kee cannot connect`
  String get keePortConflictTitle {
    return Intl.message(
      'Kee cannot connect',
      name: 'keePortConflictTitle',
      desc: '',
      args: [],
    );
  }

  /// `Kee Vault cannot listen for Kee on port {port} because another program, probably KeePass with KeePassRPC, is using it. Close that program, or choose another port in Settings (Kee must then use the same port).`
  String keePortConflictBody(Object port) {
    return Intl.message(
      'Kee Vault cannot listen for Kee on port $port because another program, probably KeePass with KeePassRPC, is using it. Close that program, or choose another port in Settings (Kee must then use the same port).',
      name: 'keePortConflictBody',
      desc: '',
      args: [port],
    );
  }

  /// `Open Settings`
  String get keeOpenSettings {
    return Intl.message(
      'Open Settings',
      name: 'keeOpenSettings',
      desc: '',
      args: [],
    );
  }

  /// `Kee Vault could not start the connection for Kee.`
  String get keeServerFailed {
    return Intl.message(
      'Kee Vault could not start the connection for Kee.',
      name: 'keeServerFailed',
      desc: '',
      args: [],
    );
  }

  /// `Private message to the Kee Vault team`
  String get supportMessagesTitle {
    return Intl.message(
      'Private message to the Kee Vault team',
      name: 'supportMessagesTitle',
      desc: '',
      args: [],
    );
  }

  /// `If you need to contact the Kee Vault team about something that can't be discussed in public, you can send us a private message.`
  String get supportMessagesHelpIntro {
    return Intl.message(
      'If you need to contact the Kee Vault team about something that can\'t be discussed in public, you can send us a private message.',
      name: 'supportMessagesHelpIntro',
      desc: '',
      args: [],
    );
  }

  /// `Private messages`
  String get supportMessagesOpen {
    return Intl.message(
      'Private messages',
      name: 'supportMessagesOpen',
      desc: '',
      args: [],
    );
  }

  /// `Before you send a private message`
  String get supportGateTitle {
    return Intl.message(
      'Before you send a private message',
      name: 'supportGateTitle',
      desc: '',
      args: [],
    );
  }

  /// `The community forum is the right place for help, bug reports, feedback and feature requests. Many questions are already answered there and everyone benefits from the answers.`
  String get supportGateForum {
    return Intl.message(
      'The community forum is the right place for help, bug reports, feedback and feature requests. Many questions are already answered there and everyone benefits from the answers.',
      name: 'supportGateForum',
      desc: '',
      args: [],
    );
  }

  /// `You don't need to contact us to change or cancel your subscription. You can do that yourself in Settings → Change or Cancel Subscription.`
  String get supportGateSubscription {
    return Intl.message(
      'You don\'t need to contact us to change or cancel your subscription. You can do that yourself in Settings → Change or Cancel Subscription.',
      name: 'supportGateSubscription',
      desc: '',
      args: [],
    );
  }

  /// `Only send a private message if your issue involves information that you can't share in public. We may not be able to reply to every message.`
  String get supportGatePrivate {
    return Intl.message(
      'Only send a private message if your issue involves information that you can\'t share in public. We may not be able to reply to every message.',
      name: 'supportGatePrivate',
      desc: '',
      args: [],
    );
  }

  /// `Manage subscription`
  String get supportGateManageSubscription {
    return Intl.message(
      'Manage subscription',
      name: 'supportGateManageSubscription',
      desc: '',
      args: [],
    );
  }

  /// `Continue to private messages`
  String get supportGateContinue {
    return Intl.message(
      'Continue to private messages',
      name: 'supportGateContinue',
      desc: '',
      args: [],
    );
  }

  /// `Your details`
  String get supportYourDetails {
    return Intl.message(
      'Your details',
      name: 'supportYourDetails',
      desc: '',
      args: [],
    );
  }

  /// `First name`
  String get supportFirstName {
    return Intl.message(
      'First name',
      name: 'supportFirstName',
      desc: '',
      args: [],
    );
  }

  /// `Last name`
  String get supportLastName {
    return Intl.message(
      'Last name',
      name: 'supportLastName',
      desc: '',
      args: [],
    );
  }

  /// `Email me when you reply`
  String get supportEnableEmails {
    return Intl.message(
      'Email me when you reply',
      name: 'supportEnableEmails',
      desc: '',
      args: [],
    );
  }

  /// `Update details`
  String get supportSaveDetails {
    return Intl.message(
      'Update details',
      name: 'supportSaveDetails',
      desc: '',
      args: [],
    );
  }

  /// `Messages`
  String get supportMessages {
    return Intl.message(
      'Messages',
      name: 'supportMessages',
      desc: '',
      args: [],
    );
  }

  /// `You can send the Kee Vault team a secure private message here. We may not be able to respond to all messages but will try to do so for anything that we decide could not reasonably be addressed on the community forum. If we reply you will see the message here, and receive an email notification if you have enabled it.`
  String get supportMessagesExplainer {
    return Intl.message(
      'You can send the Kee Vault team a secure private message here. We may not be able to respond to all messages but will try to do so for anything that we decide could not reasonably be addressed on the community forum. If we reply you will see the message here, and receive an email notification if you have enabled it.',
      name: 'supportMessagesExplainer',
      desc: '',
      args: [],
    );
  }

  /// `You haven't sent us any messages yet.`
  String get supportNoMessagesYet {
    return Intl.message(
      'You haven\'t sent us any messages yet.',
      name: 'supportNoMessagesYet',
      desc: '',
      args: [],
    );
  }

  /// `New message`
  String get supportNewMessage {
    return Intl.message(
      'New message',
      name: 'supportNewMessage',
      desc: '',
      args: [],
    );
  }

  /// `Send message`
  String get supportSendMessage {
    return Intl.message(
      'Send message',
      name: 'supportSendMessage',
      desc: '',
      args: [],
    );
  }

  /// `Me`
  String get supportSenderMe {
    return Intl.message('Me', name: 'supportSenderMe', desc: '', args: []);
  }

  /// `Kee Vault Support`
  String get supportSenderTeam {
    return Intl.message(
      'Kee Vault Support',
      name: 'supportSenderTeam',
      desc: '',
      args: [],
    );
  }

  /// `There's a message here but we can't display it right now. Please use the community forum for assistance.`
  String get supportMessageUnavailable {
    return Intl.message(
      'There\'s a message here but we can\'t display it right now. Please use the community forum for assistance.',
      name: 'supportMessageUnavailable',
      desc: '',
      args: [],
    );
  }

  /// `Something went wrong. Please try again in a moment, check your emails for confirmation if applicable, or ask for help on the community forum.`
  String get supportCommsError {
    return Intl.message(
      'Something went wrong. Please try again in a moment, check your emails for confirmation if applicable, or ask for help on the community forum.',
      name: 'supportCommsError',
      desc: '',
      args: [],
    );
  }

  /// `Sorry, we couldn't load your messages. Please try again later or use the community forum.`
  String get supportLoadError {
    return Intl.message(
      'Sorry, we couldn\'t load your messages. Please try again later or use the community forum.',
      name: 'supportLoadError',
      desc: '',
      args: [],
    );
  }

  /// `Message sent`
  String get supportAccountCreatedTitle {
    return Intl.message(
      'Message sent',
      name: 'supportAccountCreatedTitle',
      desc: '',
      args: [],
    );
  }

  /// `Your details have been saved.`
  String get supportDetailsSaved {
    return Intl.message(
      'Your details have been saved.',
      name: 'supportDetailsSaved',
      desc: '',
      args: [],
    );
  }

  /// `Recovering changes from the previous version of Kee Vault...`
  String get kv1RecoveryInProgress {
    return Intl.message(
      'Recovering changes from the previous version of Kee Vault...',
      name: 'kv1RecoveryInProgress',
      desc: '',
      args: [],
    );
  }

  /// `Recovered changes from the previous version of Kee Vault`
  String get kv1RecoveredChanges {
    return Intl.message(
      'Recovered changes from the previous version of Kee Vault',
      name: 'kv1RecoveredChanges',
      desc: '',
      args: [],
    );
  }

  /// `Some changes you made in the previous version of Kee Vault were never uploaded. Your password has changed since then, so enter the password you used at the time to recover them.`
  String get kv1RecoveryPasswordRequired {
    return Intl.message(
      'Some changes you made in the previous version of Kee Vault were never uploaded. Your password has changed since then, so enter the password you used at the time to recover them.',
      name: 'kv1RecoveryPasswordRequired',
      desc: '',
      args: [],
    );
  }

  /// `Enter old password`
  String get kv1RecoveryEnterOldPassword {
    return Intl.message(
      'Enter old password',
      name: 'kv1RecoveryEnterOldPassword',
      desc: '',
      args: [],
    );
  }

  /// `That password did not open the saved changes. Please try again.`
  String get kv1RecoveryWrongPassword {
    return Intl.message(
      'That password did not open the saved changes. Please try again.',
      name: 'kv1RecoveryWrongPassword',
      desc: '',
      args: [],
    );
  }

  /// `Recover`
  String get kv1RecoveryRecover {
    return Intl.message(
      'Recover',
      name: 'kv1RecoveryRecover',
      desc: '',
      args: [],
    );
  }

  /// `Download file`
  String get kv1RecoveryDownloadFile {
    return Intl.message(
      'Download file',
      name: 'kv1RecoveryDownloadFile',
      desc: '',
      args: [],
    );
  }

  /// `Skip`
  String get kv1RecoverySkip {
    return Intl.message('Skip', name: 'kv1RecoverySkip', desc: '', args: []);
  }

  /// `Some changes you made in the previous version of Kee Vault were never uploaded and could not be merged into your vault. You can download them as a file and open it with any KeePass compatible app, using the password you had at the time.`
  String get kv1RecoveryUnmergeable {
    return Intl.message(
      'Some changes you made in the previous version of Kee Vault were never uploaded and could not be merged into your vault. You can download them as a file and open it with any KeePass compatible app, using the password you had at the time.',
      name: 'kv1RecoveryUnmergeable',
      desc: '',
      args: [],
    );
  }

  /// `Kee Vault has been updated`
  String get kv1WelcomeTitle {
    return Intl.message(
      'Kee Vault has been updated',
      name: 'kv1WelcomeTitle',
      desc: '',
      args: [],
    );
  }

  /// `It is the same account, the same password and the same vault, and the Kee browser extension works as before.`
  String get kv1WelcomeSameAccount {
    return Intl.message(
      'It is the same account, the same password and the same vault, and the Kee browser extension works as before.',
      name: 'kv1WelcomeSameAccount',
      desc: '',
      args: [],
    );
  }

  /// `Settings, import and export, the password generator, help and sign out are now in the main menu, the button at the top left.`
  String get kv1WelcomeMenuWide {
    return Intl.message(
      'Settings, import and export, the password generator, help and sign out are now in the main menu, the button at the top left.',
      name: 'kv1WelcomeMenuWide',
      desc: '',
      args: [],
    );
  }

  /// `Settings, import and export, the password generator, help and sign out are now in the main menu, the button at the bottom left.`
  String get kv1WelcomeMenuCompact {
    return Intl.message(
      'Settings, import and export, the password generator, help and sign out are now in the main menu, the button at the bottom left.',
      name: 'kv1WelcomeMenuCompact',
      desc: '',
      args: [],
    );
  }
}

class AppLocalizationDelegate extends LocalizationsDelegate<S> {
  const AppLocalizationDelegate();

  List<Locale> get supportedLocales {
    return const <Locale>[Locale.fromSubtags(languageCode: 'en')];
  }

  @override
  bool isSupported(Locale locale) => _isSupported(locale);
  @override
  Future<S> load(Locale locale) => S.load(locale);
  @override
  bool shouldReload(AppLocalizationDelegate old) => false;

  bool _isSupported(Locale locale) {
    for (var supportedLocale in supportedLocales) {
      if (supportedLocale.languageCode == locale.languageCode) {
        return true;
      }
    }
    return false;
  }
}
