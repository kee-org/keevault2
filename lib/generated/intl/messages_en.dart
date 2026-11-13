// DO NOT EDIT. This is code generated via package:intl/generate_localized.dart
// This is a library that provides messages for a en locale. All the
// messages from the main program should be duplicated here with the same
// function name.

// Ignore issues from commonly used lints in this file.
// ignore_for_file:unnecessary_brace_in_string_interps, unnecessary_new
// ignore_for_file:prefer_single_quotes,comment_references, directives_ordering
// ignore_for_file:annotate_overrides,prefer_generic_function_type_aliases
// ignore_for_file:unused_import, file_names, avoid_escaping_inner_quotes
// ignore_for_file:unnecessary_string_interpolations, unnecessary_string_escapes

import 'package:intl/intl.dart';
import 'package:intl/message_lookup_by_library.dart';

final messages = new MessageLookup();

typedef String MessageIfAbsent(String messageStr, List<dynamic> args);

class MessageLookup extends MessageLookupByLibrary {
  String get localeName => 'en';

  static String m0(minutes) =>
      "You have ${minutes} minutes to complete this final step.";

  static String m1(name) => "Are you sure you want to delete ${name}";

  static String m2(hours) =>
      "${Intl.plural(hours, one: '1 hour', other: '${hours} hours')}";

  static String m3(minutes) =>
      "${Intl.plural(minutes, one: '1 minute', other: '${minutes} minutes')}";

  static String m4(domain) => "Also link ${domain}";

  static String m5(domains) =>
      "On a page that also shows ${domains} (these won\'t be filled)";

  static String m6(domains, count) =>
      "On a page that also shows ${domains} and ${count} more (these won\'t be filled)";

  static String m7(host) =>
      "Also saved for ${host}, which this app doesn\'t own.";

  static String m8(appId) => "Linked to ${appId}";

  static String m9(appId, host) => "Linked to ${appId} and saved for ${host}";

  static String m10(host) =>
      "Saved for ${host}, a different address on the same domain";

  static String m11(host) => "Saved for ${host}";

  static String m12(appId) =>
      "Linked to ${appId}, but that ID was reported by the app itself so it could be fake";

  static String m13(appId) =>
      "Linked to ${appId}, but we couldn\'t reliably identify this app";

  static String m14(host) =>
      "Saved for ${host}, but we couldn\'t verify the app asking for it";

  static String m15(host) =>
      "Saved for ${host}. You let this app open ${host} links, but Android hasn\'t confirmed it owns that site.";

  static String m16(appId) => "in an app that says it is ${appId}";

  static String m17(host, appId) =>
      "This entry is saved for ${host}, but Android couldn\'t confirm that ${appId} owns that website. A fake app could show a copy of the site to collect your details. Only continue if you trust this app.";

  static String m18(target) =>
      "We couldn\'t verify that ${target} is genuine. Only continue if you are sure you want to share this entry with it.";

  static String m19(focused, other) =>
      "Your details will go to ${focused}, not ${other}. Entries saved only for ${other} aren\'t matched.";

  static String m20(appId) => "in ${appId}";

  static String m21(target, count) =>
      "Matching entries for ${target} (${count})";

  static String m22(target) => "No entries are linked to ${target} yet.";

  static String m23(target) =>
      "Not linked to ${target}. Check carefully before choosing one.";

  static String m24(target) => "Not linked to ${target} yet.";

  static String m25(appId) =>
      "This app reported its own ID (${appId}) because Android didn\'t supply one. A fake app could report any ID, so the new entry won\'t be linked to it.";

  static String m26(domain) =>
      "This app is showing a page from ${domain}, which Android could not confirm it owns. That\'s normal for apps that use a separate sign-in service, but it is also how a fake app would look. The new entry will be linked to this app but not to ${domain}.";

  static String m27(domain) =>
      "Android didn\'t tell us which app is showing ${domain}, so we can\'t confirm the page is genuine. The new entry won\'t be linked to ${domain}.";

  static String m28(domain) =>
      "You allowed this app to open ${domain} links, but Android hasn\'t confirmed the app owns ${domain}. Any app can ask you to change that setting, so the new entry won\'t be linked to ${domain}.";

  static String m29(domain) =>
      "This browser isn\'t one we recognise, so we can\'t confirm the page really is ${domain}. The new entry won\'t be linked to ${domain}.";

  static String m30(appId) =>
      "This app reported its own ID (${appId}) because Android didn\'t supply one. A fake app could report any ID, so check it is genuine before filling.";

  static String m31(domain) =>
      "This app is showing a page from ${domain}, which Android could not confirm it owns. That\'s normal for apps that use a separate sign-in service, but it is also how a fake app would look. Entries linked to this app are marked as matches. Entries linked only to ${domain} are marked Unverified.";

  static String m32(domain) =>
      "Android didn\'t tell us which app is showing ${domain}, so we can\'t confirm the page is genuine.";

  static String m33(domain) =>
      "You allowed this app to open ${domain} links, but Android hasn\'t confirmed the app owns ${domain}. Any app can ask you to change that setting, so it isn\'t proof the page is genuine.";

  static String m34(domain) =>
      "This browser isn\'t one we recognise, so we can\'t confirm the page really is ${domain}. Check the app before filling.";

  static String m35(domains) => "Web content from ${domains}";

  static String m36(PINname) =>
      "Your biometrics/${PINname} access needs refreshing so please enter your Kee Vault password above. This is usually because it has been quite a while since you last entered your full password. You can adjust this amount of time in the Settings once you\'re signed in but to help protect you against data loss, you can\'t avoid entering your password forever.";

  static String m37(PINname) =>
      "Access Kee Vault faster by protecting your password with biometrics or your device ${PINname}";

  static String m38(action) => "Cancel ${action}";

  static String m39(name) => "Select the new parent for the \"${name}\" group";

  static String m40(minutes) =>
      "${Intl.plural(minutes, one: '1 minute', other: '${minutes} minutes')}";

  static String m41(seconds) =>
      "${Intl.plural(seconds, one: '1 second', other: '${seconds} seconds')}";

  static String m42(appName) =>
      "1. Please switch to your device\'s Settings app and load the \"Passwords\" section.\n\n2. Click on \"AutoFill passwords\".\n\n3. Ensure the switch at the top is enabled.\n\n4. Deselect Keychain (or other selected items) and then select \"${appName}\".\n\nThen switch back to this Kee Vault App and click \"OK\" to confirm that you are finished.\n\nFinally, double check that the status information in the Kee Vault Settings page now says that AutoFill is enabled.\n\nApologies that we can\'t make this easier - Apple won\'t allow us to help you in this situation.";

  static String m43(appName) =>
      "You must change your device\'s Autofill provider to ${appName}.";

  static String m44(x, y) => "Enter a number between ${x} and ${y}";

  static String m45(criteria) => "Filtered by ${criteria}";

  static String m46(date) => "Last backup: ${date}";

  static String m47(format) => "Import as ${format}";

  static String m48(count) =>
      "Import ${Intl.plural(count, one: '1 entry', other: '${count} entries')}";

  static String m49(columns) =>
      "The first line of this file has no column for ${columns}. Check that the file has a header line naming these columns, then try again.";

  static String m50(row) =>
      "A quoted value that starts on row ${row} is never closed. Check the double quotes on that row and the rows after it.";

  static String m51(count) =>
      "${Intl.plural(count, one: 'First entry', other: 'First ${count} entries')}";

  static String m52(source, dateTime) => "Imported from ${source} ${dateTime}";

  static String m53(row) =>
      "Row ${row} has more values than the header line. The extra values were ignored.";

  static String m54(row) =>
      "Row ${row} has fewer values than the header line. The missing values were left empty.";

  static String m55(count) =>
      "${Intl.plural(count, one: '1 bank account', other: '${count} bank accounts')}";

  static String m56(count) =>
      "${Intl.plural(count, one: '1 card', other: '${count} cards')}";

  static String m57(count) =>
      "${Intl.plural(count, one: '1 document', other: '${count} documents')}";

  static String m58(count) =>
      "${Intl.plural(count, one: '1 identity', other: '${count} identities')}";

  static String m59(count) =>
      "${Intl.plural(count, one: '1 login', other: '${count} logins')}";

  static String m60(count) =>
      "${Intl.plural(count, one: '1 secure note', other: '${count} secure notes')}";

  static String m61(count) =>
      "${Intl.plural(count, one: '1 other item', other: '${count} other items')}";

  static String m62(count) =>
      "${Intl.plural(count, one: '1 SSH key', other: '${count} SSH keys')}";

  static String m63(count) =>
      "${Intl.plural(count, one: '1 Wi-Fi network', other: '${count} Wi-Fi networks')}";

  static String m64(format) => "This looks like a ${format} export.";

  static String m65(count, groups) =>
      "${Intl.plural(count, one: '1 entry', other: '${count} entries')} in ${Intl.plural(groups, one: '1 group', other: '${groups} groups')}";

  static String m66(count) =>
      "${Intl.plural(count, one: '1 item will not be imported', other: '${count} items will not be imported')}";

  static String m67(date) => "Expires ${date}";

  static String m68(port) =>
      "Kee Vault cannot listen for Kee on port ${port} because another program, probably KeePass with KeePassRPC, is using it. Close that program, or choose another port in Settings (Kee must then use the same port).";

  static String m69(title) =>
      "Kee could not read the Kee settings of ‘${title}’, so it used the defaults.";

  static String m70(title) =>
      "Kee could not use the URL settings of ‘${title}’: a regular expression is not valid.";

  static String m71(client) =>
      "Revoke ‘${client}’? Kee will have to be connected again before it can use Kee Vault.";

  static String m72(port) =>
      "Port ${port} is used by another program, probably KeePass with KeePassRPC. Close that program, or choose another port.";

  static String m73(port, count) =>
      "Listening on port ${port}. Connected Kee clients: ${count}.";

  static String m74(action) =>
      "Sorry, we can\'t ${action} unless you grant us permission. Please try again.";

  static String m75(action) =>
      "Sorry, we can\'t ${action} unless you grant us permission. Please grant the permission in your settings and then try again.";

  static String m76(email) =>
      "You can click the button below to agree to receive occasional marketing emails from us and allow us to check the status of any Kee Vault account associated with ${email}";

  static String m77(pinName) =>
      "Use device biometrics or ${pinName} for faster sign-in";

  static String m78(count) => "${count} bytes";

  static String m79(date) =>
      "Welcome! Your free trial currently ends on ${date}. Add your payment details any time before then to keep using Kee Vault.";

  static String m80(error) =>
      "Unexpected error. Sorry! Please let us know, then close and restart the app. Details: ${error}";

  static String m81(email) => "Unlock your Vault (${email})";

  static String m82(email) =>
      "Please verify your email address. When you registered we sent you a verification link to ${email}. Please now follow the instructions in that email. If you can\'t find it, you can request that we send a new one.";

  static String m83(email) => "Welcome ${email}";

  final messages = _notInlinedMessages(_notInlinedMessages);
  static Map<String, Function> _notInlinedMessages(_) => <String, Function>{
    "accResetCheckEmails": MessageLookupByLibrary.simpleMessage(
      "Please check your emails to continue.",
    ),
    "accResetChooseNewPassword": MessageLookupByLibrary.simpleMessage(
      "Choose a new secure (but memorable!) password and enter it twice below.",
    ),
    "accResetDesc1": MessageLookupByLibrary.simpleMessage(
      "Unlike most online services, Kee Vault never knows your master password and can never access anything within your Vault so a forgotten password means the data inside your Vault is gone forever.",
    ),
    "accResetDesc2": MessageLookupByLibrary.simpleMessage(
      "There are no \"back doors\" we can open for you, no matter how much beer and cake you offer us!",
    ),
    "accResetDesc3": MessageLookupByLibrary.simpleMessage(
      "Maybe sleep on it and see if you can remember it later. If that doesn\'t help you can reset your account to a new and empty vault to get started again.",
    ),
    "accResetDesc5": MessageLookupByLibrary.simpleMessage(
      "To start the reset process, enter your email address below.",
    ),
    "accResetDesc6": MessageLookupByLibrary.simpleMessage(
      "An email will be sent to the address entered above providing the owner of the email account with instructions for the next step in the reset process.",
    ),
    "accResetFailed": MessageLookupByLibrary.simpleMessage(
      "Something went wrong and your account has not been reset. Please try again in a moment, and check your emails for confirmation if applicable. If it keeps happening ask on the community forum: https://forum.kee.pm",
    ),
    "accResetFinished": MessageLookupByLibrary.simpleMessage(
      "Your account has been reset. Sign in with your new password to open your new, empty Vault.",
    ),
    "accResetForgotPassword": MessageLookupByLibrary.simpleMessage(
      "Forgot password",
    ),
    "accResetIKnow": MessageLookupByLibrary.simpleMessage(
      "I know that all passwords and information stored in my Kee Vault will be permanently deleted now.",
    ),
    "accResetIUnderstand": MessageLookupByLibrary.simpleMessage(
      "I understand that this operation will delete everything within my Kee Vault",
    ),
    "accResetLinkExpired": MessageLookupByLibrary.simpleMessage("Link expired"),
    "accResetLinkExpiredDetails": MessageLookupByLibrary.simpleMessage(
      "Sorry, the reset link you followed has expired so you will need to start the reset process again. Next time please complete the process within one hour.",
    ),
    "accResetNeedsSubscription": MessageLookupByLibrary.simpleMessage(
      "We have reset your account but your subscription needs to be re-enabled before your new Vault can be created. Sign in again to continue.",
    ),
    "accResetOhNo": MessageLookupByLibrary.simpleMessage("Oh no!"),
    "accResetResetMyVault": MessageLookupByLibrary.simpleMessage(
      "Reset my Kee Vault",
    ),
    "accResetSendEmail": MessageLookupByLibrary.simpleMessage(
      "Send Reset email",
    ),
    "accResetStarted": MessageLookupByLibrary.simpleMessage("Reset Started"),
    "accResetTimeLimit": m0,
    "accResetVaultReset": MessageLookupByLibrary.simpleMessage("Vault Reset"),
    "accountChangeSaveFirst": MessageLookupByLibrary.simpleMessage(
      "You have unsaved changes. Please save your vault first, then try again.",
    ),
    "accountChangeWaitForSync": MessageLookupByLibrary.simpleMessage(
      "Please wait a moment until background vault updates have completed, then try again.",
    ),
    "accountDeletionNotes": MessageLookupByLibrary.simpleMessage(
      "You don\'t need to delete your account. If you want to cancel your subscription, just do that using the information above. We\'ll then automatically delete your account, but if you really want to take additional steps to request the deletion of your account, we have created a way for you to do this on our website, which you can access by using the button below.",
    ),
    "accountManagementFailed": MessageLookupByLibrary.simpleMessage(
      "Sorry, we could not open the account management site. Please try again in a moment, or sign out and in again if the problem continues.",
    ),
    "accountManagementNotAvailableOnDev": MessageLookupByLibrary.simpleMessage(
      "Not available on dev",
    ),
    "accountManagementPopupBlocked": MessageLookupByLibrary.simpleMessage(
      "Your browser blocked the new tab. Please allow pop-ups for this site and try again.",
    ),
    "add": MessageLookupByLibrary.simpleMessage("Add"),
    "addAttachment": MessageLookupByLibrary.simpleMessage(
      "Add small attachment",
    ),
    "addField": MessageLookupByLibrary.simpleMessage("Add field"),
    "addPaymentDetails": MessageLookupByLibrary.simpleMessage(
      "Add payment details",
    ),
    "addTOTPSecret": MessageLookupByLibrary.simpleMessage(
      "Add TOTP / 2FA secret",
    ),
    "additionalCharacters": MessageLookupByLibrary.simpleMessage(
      "Additional characters",
    ),
    "additionalUrlsToMatch": MessageLookupByLibrary.simpleMessage(
      "Additional URLs to match",
    ),
    "agreeAndCheckAccountStatus": MessageLookupByLibrary.simpleMessage(
      "Agree and check account status",
    ),
    "alertCancel": MessageLookupByLibrary.simpleMessage("Cancel"),
    "alertClose": MessageLookupByLibrary.simpleMessage("Close"),
    "alertCopy": MessageLookupByLibrary.simpleMessage("Copy"),
    "alertNo": MessageLookupByLibrary.simpleMessage("No"),
    "alertOk": MessageLookupByLibrary.simpleMessage("OK"),
    "alertYes": MessageLookupByLibrary.simpleMessage("Yes"),
    "alertYesPlease": MessageLookupByLibrary.simpleMessage("Yes please"),
    "androidAppIdsToMatch": MessageLookupByLibrary.simpleMessage(
      "Android app technical names to match",
    ),
    "appCannotLock": MessageLookupByLibrary.simpleMessage(
      "You have unsaved changes that will be lost. Continue?",
    ),
    "apply": MessageLookupByLibrary.simpleMessage("Apply"),
    "attachmentConfirmDelete": m1,
    "attachmentError": MessageLookupByLibrary.simpleMessage("Attachment error"),
    "attachmentErrorDetails": MessageLookupByLibrary.simpleMessage(
      "Sorry, we were unable to attach this file. Please check that you have enabled the necessary permissions for Kee Vault to access the file. If you still have problems please report it on the community forum along with full details of your device so that we can investigate whether we can add support for your particular device in future.",
    ),
    "authenticating": MessageLookupByLibrary.simpleMessage("Authenticating"),
    "autoLockHours": m2,
    "autoLockIdle": MessageLookupByLibrary.simpleMessage(
      "Lock after being idle for",
    ),
    "autoLockMinutes": m3,
    "autoLockNever": MessageLookupByLibrary.simpleMessage("Never"),
    "autoLockOnHide": MessageLookupByLibrary.simpleMessage(
      "Lock when the window or tab is hidden",
    ),
    "autoLockOnOsLock": MessageLookupByLibrary.simpleMessage(
      "Lock when the computer is locked",
    ),
    "autoLockSaveFailed": MessageLookupByLibrary.simpleMessage(
      "Kee Vault could not save your changes so it has not locked. Please save manually.",
    ),
    "autoLockSettingsGroup": MessageLookupByLibrary.simpleMessage("Auto-lock"),
    "autofillAlsoLinkDomain": m4,
    "autofillAlsoOnPage": m5,
    "autofillAlsoOnPageMore": m6,
    "autofillBadgeAppAndSiteMatch": MessageLookupByLibrary.simpleMessage(
      "App and site match",
    ),
    "autofillBadgeAppMatch": MessageLookupByLibrary.simpleMessage("App match"),
    "autofillBadgeDomainMatch": MessageLookupByLibrary.simpleMessage(
      "Domain match",
    ),
    "autofillBadgeExactMatch": MessageLookupByLibrary.simpleMessage(
      "Exact match",
    ),
    "autofillBadgeTooltipAlsoSavedForUnowned": m7,
    "autofillBadgeTooltipApp": m8,
    "autofillBadgeTooltipAppAndSite": m9,
    "autofillBadgeTooltipDomain": m10,
    "autofillBadgeTooltipExact": m11,
    "autofillBadgeTooltipSelfReportedApp": m12,
    "autofillBadgeTooltipUnverifiedApp": m13,
    "autofillBadgeTooltipUnverifiedSite": m14,
    "autofillBadgeTooltipUnverifiedSiteUserSelected": m15,
    "autofillBadgeUnverified": MessageLookupByLibrary.simpleMessage(
      "Unverified",
    ),
    "autofillCancel": MessageLookupByLibrary.simpleMessage("Cancel AutoFill"),
    "autofillChipBestGuess": MessageLookupByLibrary.simpleMessage("Best guess"),
    "autofillChipBestGuessHint": MessageLookupByLibrary.simpleMessage(
      "Android didn\'t tell us which app this is, so this ID is a best guess from the window title, which the app controls.",
    ),
    "autofillChipCantCheck": MessageLookupByLibrary.simpleMessage(
      "Can\'t check",
    ),
    "autofillChipLinkSettingOnly": MessageLookupByLibrary.simpleMessage(
      "Link setting only",
    ),
    "autofillChipLinkSettingOnlyHint": MessageLookupByLibrary.simpleMessage(
      "You let this app open links for this website, but Android hasn\'t confirmed that the app owns it.",
    ),
    "autofillChipNotAppsSite": MessageLookupByLibrary.simpleMessage(
      "Not the app\'s site",
    ),
    "autofillChipNotVerified": MessageLookupByLibrary.simpleMessage(
      "Not verified",
    ),
    "autofillChipReportedByApp": MessageLookupByLibrary.simpleMessage(
      "Reported by app",
    ),
    "autofillChipReportedByAppHint": MessageLookupByLibrary.simpleMessage(
      "Android didn\'t tell us which app this is, so this is the ID the app reported about itself. Any app can report any ID.",
    ),
    "autofillChipUnrecognisedBrowser": MessageLookupByLibrary.simpleMessage(
      "Unrecognised browser",
    ),
    "autofillChipVerified": MessageLookupByLibrary.simpleMessage("Verified"),
    "autofillChipVerifiedAppHint": MessageLookupByLibrary.simpleMessage(
      "Android told us directly which app is asking for your details, so this can\'t be faked by what the app displays on screen.",
    ),
    "autofillChipVerifiedSiteHint": MessageLookupByLibrary.simpleMessage(
      "Android or a browser we recognise has confirmed that this website address is genuine, so it can\'t be faked by what the page displays.",
    ),
    "autofillChipWontBeFilled": MessageLookupByLibrary.simpleMessage(
      "Won\'t be filled",
    ),
    "autofillClaimsToBeApp": m16,
    "autofillConfirmUnverifiedBody": MessageLookupByLibrary.simpleMessage(
      "We can\'t tell which app or website will receive your details. Only continue if you are sure you want to share this entry with whatever is asking for it.",
    ),
    "autofillConfirmUnverifiedSiteMatchBody": m17,
    "autofillConfirmUnverifiedTargetBody": m18,
    "autofillConfirmUnverifiedTargetTitle":
        MessageLookupByLibrary.simpleMessage(
          "Fill into an unverified app or website?",
        ),
    "autofillConfirmUnverifiedTitle": MessageLookupByLibrary.simpleMessage(
      "Fill into an unidentified target?",
    ),
    "autofillDialogHeader": MessageLookupByLibrary.simpleMessage(
      "Tap the button below to sign in using Kee Vault",
    ),
    "autofillEmbeddedSiteHint": m19,
    "autofillEnabled": MessageLookupByLibrary.simpleMessage(
      "Kee Vault is correctly set as your device\'s Autofill provider.",
    ),
    "autofillFillInto": MessageLookupByLibrary.simpleMessage("Filling into"),
    "autofillHelpDismiss": MessageLookupByLibrary.simpleMessage("Got it"),
    "autofillHelpMatching": MessageLookupByLibrary.simpleMessage(
      "Tap anywhere on a matching entry to fill it.",
    ),
    "autofillHelpOther": MessageLookupByLibrary.simpleMessage(
      "You can also pick an entry that doesn\'t match, but check carefully that it is the right one first.",
    ),
    "autofillHelpTitle": MessageLookupByLibrary.simpleMessage(
      "How to choose an entry",
    ),
    "autofillHelpTools": MessageLookupByLibrary.simpleMessage(
      "Use the search, filter and sort options as usual to find the entry you need.",
    ),
    "autofillInApp": m20,
    "autofillListedFirstHint": MessageLookupByLibrary.simpleMessage(
      "Matches are listed first. Tap any entry to fill it.",
    ),
    "autofillMatchesHeader": m21,
    "autofillMatchesHiddenBySearch": MessageLookupByLibrary.simpleMessage(
      "Your filter is hiding the entries that match this app or site.",
    ),
    "autofillNoMatches": m22,
    "autofillOtherEntries": MessageLookupByLibrary.simpleMessage(
      "Other entries",
    ),
    "autofillOtherEntriesCautionHint": m23,
    "autofillOtherEntriesLinkedHint": m24,
    "autofillRequiresQU": MessageLookupByLibrary.simpleMessage(
      " You need to add a Passcode, FaceId or TouchId to your device too!",
    ),
    "autofillSaveEntryQuestion": MessageLookupByLibrary.simpleMessage(
      "Do you want to save this new entry?",
    ),
    "autofillSaveHeaderPartlyTrusted": MessageLookupByLibrary.simpleMessage(
      "This entry has not been saved. Kee Vault could not fully verify the app or website that asked to save it, so only the parts that could be verified have been linked to this entry. Only tap Save if you are sure it is genuine.",
    ),
    "autofillSaveHeaderTrusted": MessageLookupByLibrary.simpleMessage(
      "Check the new entry below, then tap Save to add it to your vault. It has not been saved yet.",
    ),
    "autofillSaveHeaderUntrusted": MessageLookupByLibrary.simpleMessage(
      "This entry has not been saved. Kee Vault could not verify the app or website that asked to save it, so it has not been linked to this entry. Only tap Save if you are sure it is genuine.",
    ),
    "autofillSaveSameValueNotice": MessageLookupByLibrary.simpleMessage(
      "Android reported the same value for the username and password. Check both before saving.",
    ),
    "autofillSaveWarningAppIdFromTitle": MessageLookupByLibrary.simpleMessage(
      "Android didn\'t tell us which app this is. We could only guess from the window title, which the app controls, so the new entry won\'t be linked to any app.",
    ),
    "autofillSaveWarningAppIdSelfReported": m25,
    "autofillSaveWarningDomainNotOwnedByApp": m26,
    "autofillSaveWarningDomainUncheckable": m27,
    "autofillSaveWarningDomainUserSelectedOnly": m28,
    "autofillSaveWarningFocusedDomainUnknown":
        MessageLookupByLibrary.simpleMessage(
          "We can\'t tell which website these details were entered on, so the new entry won\'t be linked to any website.",
        ),
    "autofillSaveWarningFocusedDomainUnknownApp":
        MessageLookupByLibrary.simpleMessage(
          "This app also shows web content. The new entry will be linked to the app only, not to any of the websites.",
        ),
    "autofillSaveWarningNoIdentity": MessageLookupByLibrary.simpleMessage(
      "Android did not tell us which app or website is asking to save these details, so the new entry won\'t be linked to either.",
    ),
    "autofillSaveWarningUnrecognisedBrowser": m29,
    "autofillSaveWarningWebContentNotVerifiable":
        MessageLookupByLibrary.simpleMessage(
          "This app shows web content that this version of Android cannot verify, so the new entry won\'t be linked to any website.",
        ),
    "autofillSaveWarningWebContentNotVerifiableBrowser":
        MessageLookupByLibrary.simpleMessage(
          "This version of Android can\'t tell us which website this browser is showing, so the new entry won\'t be linked to any website.",
        ),
    "autofillUnknownTarget": MessageLookupByLibrary.simpleMessage(
      "Unknown app or website",
    ),
    "autofillWarningAppIdFromTitle": MessageLookupByLibrary.simpleMessage(
      "Android didn\'t tell us which app this is. The ID shown is a best guess from the window title, which the app controls. Check the app is genuine before filling.",
    ),
    "autofillWarningAppIdSelfReported": m30,
    "autofillWarningDomainNotOwnedByApp": m31,
    "autofillWarningDomainUncheckable": m32,
    "autofillWarningDomainUserSelectedOnly": m33,
    "autofillWarningFocusedDomainUnknown": MessageLookupByLibrary.simpleMessage(
      "We can\'t tell which website you are filling in, so fields on these web pages won\'t be filled.",
    ),
    "autofillWarningFocusedDomainUnknownApp":
        MessageLookupByLibrary.simpleMessage(
          "This app also shows web content. Only the app\'s own fields will be filled, not the web pages.",
        ),
    "autofillWarningNoIdentity": MessageLookupByLibrary.simpleMessage(
      "Android did not tell us which app or website is asking.",
    ),
    "autofillWarningUnrecognisedBrowser": m34,
    "autofillWarningWebContentNotVerifiable":
        MessageLookupByLibrary.simpleMessage(
          "This app shows web content that this version of Android cannot verify. Only entries linked to the app are shown as matches.",
        ),
    "autofillWarningWebContentNotVerifiableBrowser":
        MessageLookupByLibrary.simpleMessage(
          "This version of Android can\'t tell us which website this browser is showing, so no entries are shown as matches. Check the address bar before filling.",
        ),
    "autofillWebContentFrom": m35,
    "autofillWebContentUnidentified": MessageLookupByLibrary.simpleMessage(
      "Web content from an unidentified website",
    ),
    "autofillWillLinkApp": MessageLookupByLibrary.simpleMessage(
      "We\'ll link your choice to this app for next time.",
    ),
    "autofillWillLinkAppAndSite": MessageLookupByLibrary.simpleMessage(
      "We\'ll link your choice to this app and site for next time.",
    ),
    "autofillWillLinkSite": MessageLookupByLibrary.simpleMessage(
      "We\'ll link your choice to this site for next time.",
    ),
    "autofillWontLink": MessageLookupByLibrary.simpleMessage(
      "We won\'t link your choice to this target because we can\'t verify it.",
    ),
    "autofilling": MessageLookupByLibrary.simpleMessage("Autofilling"),
    "automaticallySignInFor": MessageLookupByLibrary.simpleMessage(
      "Automatically sign-in for (seconds)",
    ),
    "back": MessageLookupByLibrary.simpleMessage("Back"),
    "bannerMsg1TitleA": MessageLookupByLibrary.simpleMessage(
      "Want to hear about new features?",
    ),
    "bannerMsg1TitleB": MessageLookupByLibrary.simpleMessage(
      "Want to hear about new features and how to register for automatic backups and access from your other devices?",
    ),
    "bannerMsgAutofillDisabled": MessageLookupByLibrary.simpleMessage(
      "For easier sign-in to your apps and websites, you need to change your device\'s Autofill provider to Kee Vault.",
    ),
    "bannerMsgSaving1": MessageLookupByLibrary.simpleMessage(
      "Your Vault is being saved when this lock icon is flashing at the bottom of the screen.",
    ),
    "bannerMsgSaving2": MessageLookupByLibrary.simpleMessage(
      "Our high security protection is applied to your Vault every time you save it. This can take a little bit of time, and a slow internet connection can make it take longer too.",
    ),
    "bannerReminderDelay3days": MessageLookupByLibrary.simpleMessage(
      "in 3 days",
    ),
    "bannerReminderDelay3months": MessageLookupByLibrary.simpleMessage(
      "in 3 months",
    ),
    "bannerReminderDelay3weeks": MessageLookupByLibrary.simpleMessage(
      "in 3 weeks",
    ),
    "bannerReminderDelayNever": MessageLookupByLibrary.simpleMessage("never"),
    "bannerReminderDelayRemindMe": MessageLookupByLibrary.simpleMessage(
      "Remind me...",
    ),
    "bigTechAntiCompetitionStatement": MessageLookupByLibrary.simpleMessage(
      "The \"Big Tech\" companies prohibit us from directly linking to the account registration page on our website.",
    ),
    "biometricSignIn": MessageLookupByLibrary.simpleMessage(
      "Enable Quick sign-in (biometrics)",
    ),
    "biometricsErrorExplanation": m36,
    "biometricsMaybeExpired": MessageLookupByLibrary.simpleMessage(
      "Please enter your password",
    ),
    "biometricsStoreDescription": m37,
    "cancelExportOrImport": m38,
    "changeCancelSubscription": MessageLookupByLibrary.simpleMessage(
      "Change or Cancel Subscription",
    ),
    "changeEmail": MessageLookupByLibrary.simpleMessage("Change email address"),
    "changeEmailConfirmCheckbox": MessageLookupByLibrary.simpleMessage(
      "I have read the above warnings, mitigated the risks and wish to continue",
    ),
    "changeEmailInfo1": MessageLookupByLibrary.simpleMessage(
      "Your email address has a crucial role in the advanced security protections Kee Vault offers. Changing it securely is a far more complex task than for most of the places you might wish to change it. We are happy to finally offer this feature to you but please read the information carefully and don\'t proceed when you are in a rush.",
    ),
    "changeEmailInfo2": MessageLookupByLibrary.simpleMessage(
      "Your new email address will:",
    ),
    "changeEmailInfo2a": MessageLookupByLibrary.simpleMessage(
      "become your new sign-in ID",
    ),
    "changeEmailInfo2b": MessageLookupByLibrary.simpleMessage(
      "need to be verified to confirm it belongs to you",
    ),
    "changeEmailInfo3": MessageLookupByLibrary.simpleMessage(
      "We recommend that you:",
    ),
    "changeEmailInfo3a": MessageLookupByLibrary.simpleMessage(
      "1) Click the Cancel button below, sign in to Kee Vault again, Export your Vault to a KDBX file and store it somewhere safe as a backup.",
    ),
    "changeEmailInfo3b": MessageLookupByLibrary.simpleMessage(
      "2) Double check you enter the correct email address - you will need to type it exactly to sign in to your account in a moment.",
    ),
    "changeEmailInfo3c": MessageLookupByLibrary.simpleMessage(
      "3) Copy/paste what you have entered in the email address box and store somewhere like a note on your phone.",
    ),
    "changeEmailInfo4": MessageLookupByLibrary.simpleMessage(
      "If you make a mistake, you should be able to regain access to your Vault but in some cases you may need to create a new Kee Vault subscription and import from your previously exported KDBX file - this can result in additional hassle and costs since your old subscription would not be refundable.",
    ),
    "changeEmailInfo5": MessageLookupByLibrary.simpleMessage(
      "Your password will remain the same throughout the process. If you want to change that too, we first recommend signing in on multiple devices using your new email address and waiting at least an hour.",
    ),
    "changeEmailPrefs": MessageLookupByLibrary.simpleMessage(
      "Change email preferences",
    ),
    "changePassword": MessageLookupByLibrary.simpleMessage("Change Password"),
    "changePasswordDetail": MessageLookupByLibrary.simpleMessage(
      "Change the password you use to sign in to Kee Vault",
    ),
    "changePasswordWarning": MessageLookupByLibrary.simpleMessage(
      "You may lose data if you are signed in on any other devices now. Please cancel (press back) and then sign out of all other devices, including the Kee Vault 1 web app. Then wait a minute and start this process again.",
    ),
    "chooseAPassword": MessageLookupByLibrary.simpleMessage(
      "Please choose a password",
    ),
    "chooseAnIcon": MessageLookupByLibrary.simpleMessage("Choose an icon"),
    "chooseNewParentGroupForEntry": MessageLookupByLibrary.simpleMessage(
      "Select the group for this entry",
    ),
    "chooseNewParentGroupForGroup": m39,
    "chooseRestoreGroup": MessageLookupByLibrary.simpleMessage(
      "Select the group in which to restore this item",
    ),
    "clipboardClearAfter": MessageLookupByLibrary.simpleMessage(
      "Clear copied passwords after",
    ),
    "clipboardClearDescription": MessageLookupByLibrary.simpleMessage(
      "Copied passwords and codes are removed from the clipboard after this time, if they are still there when it ends.",
    ),
    "clipboardClearMinutes": m40,
    "clipboardClearNever": MessageLookupByLibrary.simpleMessage("Never"),
    "clipboardClearSeconds": m41,
    "clipboardSettingsGroup": MessageLookupByLibrary.simpleMessage("Clipboard"),
    "color": MessageLookupByLibrary.simpleMessage("Colour"),
    "colorFilteringHint": MessageLookupByLibrary.simpleMessage(
      "Select colours above to display only entries with a matching colour.",
    ),
    "colors": MessageLookupByLibrary.simpleMessage("Colours"),
    "colorsExplanation": MessageLookupByLibrary.simpleMessage(
      "Colours allow you to categorise your entries in a more simplistic and visual way than Groups or Labels.",
    ),
    "confirmDeleteEntry": MessageLookupByLibrary.simpleMessage(
      "Delete this entry? It will be moved to the recycle bin unless it is already there, in which case it is deleted permanently.",
    ),
    "confirmItsYou": MessageLookupByLibrary.simpleMessage(
      "To access your passwords please confirm it\'s you",
    ),
    "continueSigningIn": MessageLookupByLibrary.simpleMessage(
      "Continue signing in",
    ),
    "copyPassword": MessageLookupByLibrary.simpleMessage("Copy password"),
    "copySecret": MessageLookupByLibrary.simpleMessage("Copy Secret"),
    "copyTotp": MessageLookupByLibrary.simpleMessage("Copy one-time password"),
    "copyUrl": MessageLookupByLibrary.simpleMessage("Copy URL"),
    "copyUsername": MessageLookupByLibrary.simpleMessage("Copy username"),
    "createNewEntry": MessageLookupByLibrary.simpleMessage("Create new entry"),
    "createNewPasswordApplyExplanation": MessageLookupByLibrary.simpleMessage(
      "Replace your old password with the new secure one shown above.",
    ),
    "createNewPasswordConfigurationExplanation":
        MessageLookupByLibrary.simpleMessage(
          "Create a different password by choosing a preset and/or adjusting the settings below.",
        ),
    "createNewPasswordCopyExplanation": MessageLookupByLibrary.simpleMessage(
      "Copy the new secure password shown above to your device\'s copy/paste clipboard.",
    ),
    "createSecurePassword": MessageLookupByLibrary.simpleMessage(
      "Create secure password",
    ),
    "createVault": MessageLookupByLibrary.simpleMessage("Create my Vault"),
    "creating": MessageLookupByLibrary.simpleMessage("Creating"),
    "currentEmailAddress": MessageLookupByLibrary.simpleMessage(
      "Current email address",
    ),
    "currentPassword": MessageLookupByLibrary.simpleMessage("Current Password"),
    "currentPasswordNotCorrect": MessageLookupByLibrary.simpleMessage(
      "Current password is not correct",
    ),
    "delete": MessageLookupByLibrary.simpleMessage("Delete"),
    "deleteAccount": MessageLookupByLibrary.simpleMessage("Delete Account"),
    "deleteAttachment": MessageLookupByLibrary.simpleMessage(
      "Delete attachment",
    ),
    "deleteGroupConfirm": MessageLookupByLibrary.simpleMessage(
      "Delete the group and all entries within it?",
    ),
    "detCreated": MessageLookupByLibrary.simpleMessage("Created"),
    "detDelEntry": MessageLookupByLibrary.simpleMessage("Delete"),
    "detDelEntryPerm": MessageLookupByLibrary.simpleMessage(
      "Delete permanently",
    ),
    "detExpires": MessageLookupByLibrary.simpleMessage("Expires at"),
    "detExpiresClear": MessageLookupByLibrary.simpleMessage(
      "Clear expiry date",
    ),
    "detExpiresNever": MessageLookupByLibrary.simpleMessage("Never"),
    "detFieldCopied": MessageLookupByLibrary.simpleMessage("Copied"),
    "detGroup": MessageLookupByLibrary.simpleMessage("Group"),
    "detHistoryRevert": MessageLookupByLibrary.simpleMessage("Revert to state"),
    "detHistoryRevertAlert": MessageLookupByLibrary.simpleMessage(
      "Revert to this history state?",
    ),
    "detNetField": MessageLookupByLibrary.simpleMessage("New Field"),
    "detOtpQrError": MessageLookupByLibrary.simpleMessage("QR code scan error"),
    "detOtpQrErrorBody": MessageLookupByLibrary.simpleMessage(
      "Sorry, we could not read the QR code, please try once again or contact the app authors with error details.",
    ),
    "detOtpQrWrong": MessageLookupByLibrary.simpleMessage("Wrong QR code"),
    "detOtpQrWrongBody": MessageLookupByLibrary.simpleMessage(
      "Your QR code was successfully scanned but it doesn\'t contain one-time password data.",
    ),
    "detSetIcon": MessageLookupByLibrary.simpleMessage("Change icon"),
    "detSetupOtpManualButton": MessageLookupByLibrary.simpleMessage(
      "Enter code manually",
    ),
    "detUpdated": MessageLookupByLibrary.simpleMessage("Updated"),
    "deviceAutoFill": MessageLookupByLibrary.simpleMessage("Device AutoFill"),
    "disabled": MessageLookupByLibrary.simpleMessage("Disabled"),
    "discard": MessageLookupByLibrary.simpleMessage("Discard"),
    "discardChanges": MessageLookupByLibrary.simpleMessage("Discard changes"),
    "domain": MessageLookupByLibrary.simpleMessage("Domain"),
    "downloadStarted": MessageLookupByLibrary.simpleMessage("Download started"),
    "downloading": MessageLookupByLibrary.simpleMessage("Downloading"),
    "editEntry": MessageLookupByLibrary.simpleMessage("Edit"),
    "email": MessageLookupByLibrary.simpleMessage("Email"),
    "emailChanged": MessageLookupByLibrary.simpleMessage(
      "Email address changed",
    ),
    "emailValidationFail": MessageLookupByLibrary.simpleMessage(
      "Not a valid email address. Please try again.",
    ),
    "emailVerification": MessageLookupByLibrary.simpleMessage(
      "Email verification",
    ),
    "enableAutofill": MessageLookupByLibrary.simpleMessage("Enable Autofill"),
    "enableAutofillIosInstructions": m42,
    "enableAutofillRequired": m43,
    "enabled": MessageLookupByLibrary.simpleMessage("Enabled"),
    "enterNewPresetName": MessageLookupByLibrary.simpleMessage(
      "Enter the new name for the preset",
    ),
    "enterNumberBetweenXAndY": m44,
    "enterOldPassword": MessageLookupByLibrary.simpleMessage(
      "First, enter your current password.",
    ),
    "enter_your_account_password": MessageLookupByLibrary.simpleMessage(
      "Enter your account password",
    ),
    "enter_your_email_address": MessageLookupByLibrary.simpleMessage(
      "Enter your email address",
    ),
    "entryAttachmentSizeError": MessageLookupByLibrary.simpleMessage(
      "Large-sized file attachments like this one are not allowed because including them in your Vault will significantly slow down common tasks such as signing-in to your Vault and saving changes. Keep your attachments to a maximum of 250KB",
    ),
    "entryAttachmentSizeWarning": MessageLookupByLibrary.simpleMessage(
      "Medium-sized file attachments like this one are allowed. However, including more than a small number of them in your Vault will significantly slow down common tasks such as signing-in to your Vault and saving changes. Try to keep your attachments below 20KB",
    ),
    "entryCopied": MessageLookupByLibrary.simpleMessage("Copied"),
    "entryDetailPane": MessageLookupByLibrary.simpleMessage("Entry details"),
    "entryHistory": MessageLookupByLibrary.simpleMessage("Entry history"),
    "entryHistoryExplainer": MessageLookupByLibrary.simpleMessage(
      "Old versions of this entry are listed below. If you need to revert to an older version, we will automatically add your latest saved version to this list.",
    ),
    "entryIntegrationHintNewId": MessageLookupByLibrary.simpleMessage(
      "New ID (e.g. com.example... )",
    ),
    "entryIntegrationHintNewUrl": MessageLookupByLibrary.simpleMessage(
      "New URL (include https://)",
    ),
    "entryListPane": MessageLookupByLibrary.simpleMessage("Entries"),
    "errorCorruptField": MessageLookupByLibrary.simpleMessage(
      " : A field in this entry is corrupt. Please check the \'Help > Console log\' for details.",
    ),
    "everyoneElseCanUseForFree": MessageLookupByLibrary.simpleMessage(
      "Everyone else is welcome to use the app for free without an account.",
    ),
    "exact": MessageLookupByLibrary.simpleMessage("Exact"),
    "existingUser": MessageLookupByLibrary.simpleMessage("Existing User"),
    "existingUsersSignInBelow": MessageLookupByLibrary.simpleMessage(
      "If you already have a Kee Vault account on the https://keevault.pm \"Web App\" you can sign-in below.",
    ),
    "expiredWhileSignedIn": MessageLookupByLibrary.simpleMessage(
      "Your subscription has just expired. Please click \"Sign out\" from the main menu below, then sign-in and follow the instructions. Your data is still available at the moment so don\'t panic.",
    ),
    "export": MessageLookupByLibrary.simpleMessage("Export"),
    "exportAnyway": MessageLookupByLibrary.simpleMessage("Export anyway"),
    "exportDirtyFileWarning": MessageLookupByLibrary.simpleMessage(
      "We export the latest saved version of your Kee Vault. You may want to save your current changes before exporting.",
    ),
    "exportError": MessageLookupByLibrary.simpleMessage("Export error"),
    "exportErrorDetails": MessageLookupByLibrary.simpleMessage(
      "Sorry, we were unable to export to this location. Please check that you have enabled the necessary permissions for Kee Vault to access the file. If you still have problems please report it on the community forum along with full details of your device so that we can investigate whether we can add support for your particular device in future.",
    ),
    "exportUsesCurrentPassword": MessageLookupByLibrary.simpleMessage(
      "Exports are encrypted and can be unlocked using the same password you use to open your Kee Vault.",
    ),
    "exported": MessageLookupByLibrary.simpleMessage("Exported"),
    "fieldName": MessageLookupByLibrary.simpleMessage("Field name"),
    "filterTooltipClosed": MessageLookupByLibrary.simpleMessage(
      "Reveal search options and other filters",
    ),
    "filterTooltipOpen": MessageLookupByLibrary.simpleMessage(
      "Show matching entries",
    ),
    "filteredByCriteria": m45,
    "filtersPane": MessageLookupByLibrary.simpleMessage("Filters"),
    "footerTitleGen": MessageLookupByLibrary.simpleMessage("Generate"),
    "forgotPasswordOrCheckAccount": MessageLookupByLibrary.simpleMessage(
      "Forgot your password or unsure if you have a Kee Vault account?",
    ),
    "freeUserTermsPopup1": MessageLookupByLibrary.simpleMessage(
      "By using this app for free without an associated Kee Vault account, you are bound by the same terms and privacy policy as a user with an Account.",
    ),
    "freeUserTermsPopup2": MessageLookupByLibrary.simpleMessage(
      "However, some terms will obviously not be relevant to you immediately. To save time, you could skip these sections of the Terms of Service: B - Account Terms, E - Payment, F - Free Trial and G - Cancellation and Termination, although you might wish to review them anyway if you think that you may sign up for an Account one day in the future.",
    ),
    "freeUserTermsPopup3": MessageLookupByLibrary.simpleMessage(
      "You can view the documents here:",
    ),
    "freeUserTermsPopup4": MessageLookupByLibrary.simpleMessage(
      "You will be given a further opportunity to review these documents if you later create a Kee Vault account.",
    ),
    "freeVaultBackupNow": MessageLookupByLibrary.simpleMessage(
      "Export backup now",
    ),
    "freeVaultBackupReminder": MessageLookupByLibrary.simpleMessage(
      "Your free vault exists only in this browser. Export a backup now, or create a Kee Vault account to keep a protected copy online.",
    ),
    "freeVaultBackupReminderUnprotected": MessageLookupByLibrary.simpleMessage(
      "Your free vault exists only in this browser, and the browser has not promised to keep it. Export a backup now, or create a Kee Vault account to keep a protected copy online.",
    ),
    "freeVaultExportBackup": MessageLookupByLibrary.simpleMessage(
      "Export backup",
    ),
    "freeVaultLastBackup": m46,
    "freeVaultNeverBackedUp": MessageLookupByLibrary.simpleMessage(
      "You have not exported a backup of this vault yet.",
    ),
    "freeVaultRemindTomorrow": MessageLookupByLibrary.simpleMessage(
      "Remind me tomorrow",
    ),
    "genLen": MessageLookupByLibrary.simpleMessage("Length"),
    "genPresetHigh": MessageLookupByLibrary.simpleMessage("High security"),
    "genPresetMac": MessageLookupByLibrary.simpleMessage("MAC address"),
    "genPresetMed": MessageLookupByLibrary.simpleMessage("Medium security"),
    "genPresetPin4": MessageLookupByLibrary.simpleMessage("4-digit PIN"),
    "genPresetPronounceable": MessageLookupByLibrary.simpleMessage(
      "Pronounceable",
    ),
    "genPresetVeryHigh": MessageLookupByLibrary.simpleMessage(
      "Very high security",
    ),
    "genPsAmbiguous": MessageLookupByLibrary.simpleMessage("Ambiguous symbols"),
    "genPsBrackets": MessageLookupByLibrary.simpleMessage("Brackets"),
    "genPsDefault": MessageLookupByLibrary.simpleMessage("Selected by default"),
    "genPsDelete": MessageLookupByLibrary.simpleMessage("Delete preset"),
    "genPsDigits": MessageLookupByLibrary.simpleMessage("Digits"),
    "genPsHigh": MessageLookupByLibrary.simpleMessage("High ASCII characters"),
    "genPsLower": MessageLookupByLibrary.simpleMessage(
      "Lowercase latin letters",
    ),
    "genPsSpecial": MessageLookupByLibrary.simpleMessage("Special symbols"),
    "genPsTitle": MessageLookupByLibrary.simpleMessage("Generator Presets"),
    "genPsUpper": MessageLookupByLibrary.simpleMessage(
      "Uppercase latin letters",
    ),
    "generateSinglePassword": MessageLookupByLibrary.simpleMessage(
      "Generate single password",
    ),
    "gotIt": MessageLookupByLibrary.simpleMessage("Got it"),
    "group": MessageLookupByLibrary.simpleMessage("group"),
    "groupNameNewExplanation": MessageLookupByLibrary.simpleMessage(
      "Enter the name for the new group",
    ),
    "groupNameRenameExplanation": MessageLookupByLibrary.simpleMessage(
      "Enter the new name for the group",
    ),
    "help": MessageLookupByLibrary.simpleMessage("Help"),
    "hexadecimal": MessageLookupByLibrary.simpleMessage("Hexadecimal"),
    "hide": MessageLookupByLibrary.simpleMessage("Hide"),
    "hideFilters": MessageLookupByLibrary.simpleMessage("Hide filters"),
    "hostname": MessageLookupByLibrary.simpleMessage("Hostname"),
    "identifying": MessageLookupByLibrary.simpleMessage("Identifying"),
    "import": MessageLookupByLibrary.simpleMessage("Import"),
    "import1PasswordInstructions1": MessageLookupByLibrary.simpleMessage(
      "In 1Password 8 on your computer, choose File, then Export.",
    ),
    "import1PasswordInstructions2": MessageLookupByLibrary.simpleMessage(
      "Choose the account and vault to export, then choose the format: 1PUX or CSV. 1PUX keeps more of your data, including attachments. CSV does not.",
    ),
    "import1PasswordInstructions3": MessageLookupByLibrary.simpleMessage(
      "Confirm with your account password or biometrics if asked, then save the file.",
    ),
    "import1PasswordInstructions4": MessageLookupByLibrary.simpleMessage(
      "Choose the saved file below.",
    ),
    "importAppleInstructions1": MessageLookupByLibrary.simpleMessage(
      "On a Mac, open the Passwords app.",
    ),
    "importAppleInstructions2": MessageLookupByLibrary.simpleMessage(
      "Choose File, then Export All Passwords.",
    ),
    "importAppleInstructions3": MessageLookupByLibrary.simpleMessage(
      "Confirm with your Mac login password or Touch ID if asked, then save the CSV file.",
    ),
    "importAppleInstructions4": MessageLookupByLibrary.simpleMessage(
      "Choose the saved file below.",
    ),
    "importAsFormat": m47,
    "importBitwardenInstructions1": MessageLookupByLibrary.simpleMessage(
      "Sign in to the Bitwarden web vault in a desktop browser.",
    ),
    "importBitwardenInstructions2": MessageLookupByLibrary.simpleMessage(
      "Choose Tools, then Export vault.",
    ),
    "importBitwardenInstructions3": MessageLookupByLibrary.simpleMessage(
      "Choose the file format: .json, .csv, or encrypted .json. For encrypted .json, choose Password protected. Account restricted exports cannot be imported here.",
    ),
    "importBitwardenInstructions4": MessageLookupByLibrary.simpleMessage(
      "Enter your master password to confirm, then save the file.",
    ),
    "importBitwardenInstructions5": MessageLookupByLibrary.simpleMessage(
      "Choose the saved file below.",
    ),
    "importChooseDifferentFile": MessageLookupByLibrary.simpleMessage(
      "Choose a different file",
    ),
    "importChooseFile": MessageLookupByLibrary.simpleMessage("Choose file"),
    "importChromeInstructions1": MessageLookupByLibrary.simpleMessage(
      "In Chrome, open Google Password Manager at chrome://password-manager/settings, or at passwords.google.com.",
    ),
    "importChromeInstructions2": MessageLookupByLibrary.simpleMessage(
      "Choose Export passwords and confirm with your device or Google account if asked.",
    ),
    "importChromeInstructions3": MessageLookupByLibrary.simpleMessage(
      "Save the CSV file, then choose it below.",
    ),
    "importChromeInstructions4": MessageLookupByLibrary.simpleMessage(
      "Edge, Brave, Opera, Vivaldi and Arc produce the same kind of file.",
    ),
    "importComplete": MessageLookupByLibrary.simpleMessage("Import completed"),
    "importConfirm": m48,
    "importCsvColumnsIntro": MessageLookupByLibrary.simpleMessage(
      "The first line of the file must be a header line naming the columns below. Only the first four columns are required.",
    ),
    "importCsvDescGroup": MessageLookupByLibrary.simpleMessage(
      "The group the entry goes in (a single level)",
    ),
    "importCsvDescNotes": MessageLookupByLibrary.simpleMessage(
      "Free text, stored as the entry\'s notes",
    ),
    "importCsvDescOther": MessageLookupByLibrary.simpleMessage(
      "Any other column becomes a custom field with that name",
    ),
    "importCsvDescPassword": MessageLookupByLibrary.simpleMessage(
      "The password",
    ),
    "importCsvDescTags": MessageLookupByLibrary.simpleMessage(
      "Tags, separated by commas",
    ),
    "importCsvDescTitle": MessageLookupByLibrary.simpleMessage(
      "The name of the entry",
    ),
    "importCsvDescUrl": MessageLookupByLibrary.simpleMessage(
      "The web address the entry is for",
    ),
    "importCsvDescUserName": MessageLookupByLibrary.simpleMessage(
      "The user name or login",
    ),
    "importCsvExampleTitle": MessageLookupByLibrary.simpleMessage("Example"),
    "importCsvNo": MessageLookupByLibrary.simpleMessage("No"),
    "importCsvRules": MessageLookupByLibrary.simpleMessage(
      "The first line must be the header line.\nColumn order does not matter, and header names are not case-sensitive.\nCommas, semicolons or tabs are accepted as separators.\nA value that contains a comma, a double quote or a line break must be in double quotes, and a double quote inside it is written as two double quotes (\"\").\nUTF-8 is preferred.",
    ),
    "importCsvSpreadsheetTip": MessageLookupByLibrary.simpleMessage(
      "Most spreadsheet apps can save in this format: choose CSV UTF-8.",
    ),
    "importCsvTableAlternatives": MessageLookupByLibrary.simpleMessage(
      "Also accepted",
    ),
    "importCsvTableBecomes": MessageLookupByLibrary.simpleMessage("Becomes"),
    "importCsvTableColumn": MessageLookupByLibrary.simpleMessage("Column"),
    "importCsvTableRequired": MessageLookupByLibrary.simpleMessage("Required"),
    "importCsvYes": MessageLookupByLibrary.simpleMessage("Yes"),
    "importDashlaneInstructions1": MessageLookupByLibrary.simpleMessage(
      "In the Dashlane app, open Settings, then choose Export data.",
    ),
    "importDashlaneInstructions2": MessageLookupByLibrary.simpleMessage(
      "Choose Export as CSV. This saves a .zip file. Do not use the encrypted .dash option, which Kee Vault cannot read.",
    ),
    "importDashlaneInstructions3": MessageLookupByLibrary.simpleMessage(
      "Confirm with your master password if asked, then save the file.",
    ),
    "importDashlaneInstructions4": MessageLookupByLibrary.simpleMessage(
      "Choose the saved file below.",
    ),
    "importDeleteExportReminder": MessageLookupByLibrary.simpleMessage(
      "The file you exported contains your passwords without any protection. Delete it, and empty the bin, now that the import has finished.",
    ),
    "importError": MessageLookupByLibrary.simpleMessage("Import error"),
    "importErrorBitwardenAccountRestricted":
        MessageLookupByLibrary.simpleMessage(
          "This export is locked to your Bitwarden account. Export again choosing \"Password protected\" or unencrypted JSON.",
        ),
    "importErrorDashlaneEncrypted": MessageLookupByLibrary.simpleMessage(
      "This is Dashlane\'s encrypted archive. Export a CSV zip from Dashlane instead.",
    ),
    "importErrorDetails": MessageLookupByLibrary.simpleMessage(
      "Sorry, we were unable to import this file. Please check that it is a valid KDBX file and that you have enabled the necessary permissions for Kee Vault to access the file. If you still have problems please report it on the community forum along with full details of your device so that we can investigate whether we can add support for your particular device in future.",
    ),
    "importErrorGeneric": MessageLookupByLibrary.simpleMessage(
      "Sorry, this file could not be imported. Check that it is an export from the app you chose. If it keeps happening, ask on the community forum.",
    ),
    "importErrorKdbx": MessageLookupByLibrary.simpleMessage(
      "Sorry, we were unable to import this KDBX file. You probably need to save it in a different way. More details: ",
    ),
    "importErrorMissingColumns": m49,
    "importErrorNoRows": MessageLookupByLibrary.simpleMessage(
      "There are no rows to import in this file.",
    ),
    "importErrorNotZip": MessageLookupByLibrary.simpleMessage(
      "This file should be a zip archive, but it could not be opened. Check that it was not damaged or changed when it was downloaded or copied.",
    ),
    "importErrorTooLarge": MessageLookupByLibrary.simpleMessage(
      "This file is too large to import. Kee Vault can import files up to 100 MB, or zip archives that unpack to 200 MB or less.",
    ),
    "importErrorUnrecognised": MessageLookupByLibrary.simpleMessage(
      "Kee Vault does not recognise this file. Check that you chose the export from the app you expected, or import it as a CSV file.",
    ),
    "importErrorUnsupportedEncoding": MessageLookupByLibrary.simpleMessage(
      "This file uses a text encoding that Kee Vault cannot read. Save it again as CSV UTF-8.",
    ),
    "importErrorUnterminatedQuote": m50,
    "importExport": MessageLookupByLibrary.simpleMessage("Import / Export"),
    "importFirefoxInstructions1": MessageLookupByLibrary.simpleMessage(
      "On a computer, open Firefox and go to about:logins.",
    ),
    "importFirefoxInstructions2": MessageLookupByLibrary.simpleMessage(
      "Choose the More options (...) menu, then Export Logins.",
    ),
    "importFirefoxInstructions3": MessageLookupByLibrary.simpleMessage(
      "Confirm with your computer password if asked, then save the CSV file.",
    ),
    "importFirefoxInstructions4": MessageLookupByLibrary.simpleMessage(
      "Firefox on Android and iOS cannot export passwords. If your passwords are only there, sync them to desktop Firefox first, then export on the computer.",
    ),
    "importFirstTitles": m51,
    "importFormat1Password": MessageLookupByLibrary.simpleMessage("1Password"),
    "importFormat1PasswordSubtitle": MessageLookupByLibrary.simpleMessage(
      ".1pux or .csv",
    ),
    "importFormatApple": MessageLookupByLibrary.simpleMessage(
      "Apple Passwords",
    ),
    "importFormatAppleSubtitle": MessageLookupByLibrary.simpleMessage(".csv"),
    "importFormatBitwarden": MessageLookupByLibrary.simpleMessage("Bitwarden"),
    "importFormatBitwardenSubtitle": MessageLookupByLibrary.simpleMessage(
      ".json or .csv",
    ),
    "importFormatChrome": MessageLookupByLibrary.simpleMessage(
      "Google Password Manager / Chrome",
    ),
    "importFormatChromeSubtitle": MessageLookupByLibrary.simpleMessage(
      "Also Edge, Brave and other Chromium browsers (.csv)",
    ),
    "importFormatCsv": MessageLookupByLibrary.simpleMessage("CSV file"),
    "importFormatCsvSubtitle": MessageLookupByLibrary.simpleMessage(
      "Any app or spreadsheet",
    ),
    "importFormatDashlane": MessageLookupByLibrary.simpleMessage("Dashlane"),
    "importFormatDashlaneSubtitle": MessageLookupByLibrary.simpleMessage(
      ".zip or .csv",
    ),
    "importFormatFirefox": MessageLookupByLibrary.simpleMessage("Firefox"),
    "importFormatFirefoxSubtitle": MessageLookupByLibrary.simpleMessage(
      ".csv from desktop Firefox",
    ),
    "importFormatLastPass": MessageLookupByLibrary.simpleMessage("LastPass"),
    "importFormatLastPassSubtitle": MessageLookupByLibrary.simpleMessage(
      ".csv",
    ),
    "importFromAnotherApp": MessageLookupByLibrary.simpleMessage(
      "Import from another app",
    ),
    "importFromAnotherAppSubtitle": MessageLookupByLibrary.simpleMessage(
      "Passwords exported from another password manager, browser or spreadsheet.",
    ),
    "importGroupName": m52,
    "importIssueControlCharsRemoved": MessageLookupByLibrary.simpleMessage(
      "Some invisible control characters were removed from values.",
    ),
    "importIssueFormFillProfiles": MessageLookupByLibrary.simpleMessage(
      "Form-fill profiles (saved addresses and names) were not imported.",
    ),
    "importIssueHtmlEntitiesDecoded": MessageLookupByLibrary.simpleMessage(
      "Some values contained HTML codes such as &amp;. They were converted back to the characters they stand for.",
    ),
    "importIssueIosAppDropped": MessageLookupByLibrary.simpleMessage(
      "iOS app links were not imported, because Kee Vault only matches Android apps.",
    ),
    "importIssueLargeAttachments": MessageLookupByLibrary.simpleMessage(
      "The attachments add more than 10 MB to your vault, which may slow down syncing.",
    ),
    "importIssueNotUtf8": MessageLookupByLibrary.simpleMessage(
      "This file is not UTF-8 encoded, so it was read as Windows text. Check passwords and names that contain accented or non-English characters.",
    ),
    "importIssueOther": MessageLookupByLibrary.simpleMessage(
      "Some values in this file could not be imported exactly as they are.",
    ),
    "importIssueOtpNotRecognised": MessageLookupByLibrary.simpleMessage(
      "Some one-time codes were not recognised. They were kept unchanged in a field named TOTP (not recognised).",
    ),
    "importIssuePasskeyKept": MessageLookupByLibrary.simpleMessage(
      "Passkeys were kept in their entries as KeePassXC-style attributes. Kee Vault cannot use them yet.",
    ),
    "importIssueRowTooLong": m53,
    "importIssueRowTooShort": m54,
    "importIssueSkippedEmptyRow": MessageLookupByLibrary.simpleMessage(
      "Empty rows were skipped.",
    ),
    "importIssueSkippedFirefoxAccount": MessageLookupByLibrary.simpleMessage(
      "Firefox Account sync records were not imported. They are not saved passwords.",
    ),
    "importIssueSkippedPasskey": MessageLookupByLibrary.simpleMessage(
      "Passkeys were not imported.",
    ),
    "importIssueSkippedTrashed": MessageLookupByLibrary.simpleMessage(
      "Items in the trash or bin were not imported.",
    ),
    "importIssueSkippedUnsupported": MessageLookupByLibrary.simpleMessage(
      "Items of a type that Kee Vault cannot import were skipped.",
    ),
    "importIssueSteamOtp": MessageLookupByLibrary.simpleMessage(
      "Some Steam codes could not be converted to one-time codes, so they were kept as a custom field.",
    ),
    "importIssueUrlNotRecognised": MessageLookupByLibrary.simpleMessage(
      "Some values in the URL column were not web addresses, so they were not imported as links.",
    ),
    "importKdbx": MessageLookupByLibrary.simpleMessage(
      ".kdbx file (Kee Vault, KeePass, etc.)",
    ),
    "importKindBankAccount": m55,
    "importKindCard": m56,
    "importKindDocument": m57,
    "importKindIdentity": m58,
    "importKindLogin": m59,
    "importKindNote": m60,
    "importKindOther": m61,
    "importKindSshKey": m62,
    "importKindWifi": m63,
    "importLastPassInstructions1": MessageLookupByLibrary.simpleMessage(
      "Sign in to the LastPass web vault in a desktop browser.",
    ),
    "importLastPassInstructions2": MessageLookupByLibrary.simpleMessage(
      "Open Advanced Options (the More Options menu), then choose Advanced, then Export.",
    ),
    "importLastPassInstructions3": MessageLookupByLibrary.simpleMessage(
      "Choose the option to export as a CSV file, enter your master password if asked, and save the file.",
    ),
    "importLastPassInstructions4": MessageLookupByLibrary.simpleMessage(
      "Choose the saved file below.",
    ),
    "importLooksLike": m64,
    "importMayTakeAWhile": MessageLookupByLibrary.simpleMessage(
      "Opening your file. This may take a while.",
    ),
    "importNothingToImport": MessageLookupByLibrary.simpleMessage(
      "Nothing to import",
    ),
    "importOtherInstructions1": MessageLookupByLibrary.simpleMessage(
      "Kee Vault can import directly from the password managers listed below.",
    ),
    "importOtherInstructions4": MessageLookupByLibrary.simpleMessage(
      "Your app isn\'t listed? Export a CSV file and use the CSV option, or use KeePass to convert it to KDBX.",
    ),
    "importPasswordLabel": MessageLookupByLibrary.simpleMessage(
      "File password",
    ),
    "importPasswordPrompt": MessageLookupByLibrary.simpleMessage(
      "This file is protected with a password. Enter the password you chose when you exported it.",
    ),
    "importPlaintextWarning": MessageLookupByLibrary.simpleMessage(
      "This file contains your passwords without any protection. Delete it (and empty the bin) once the import has finished.",
    ),
    "importPreviewSummary": m65,
    "importReading": MessageLookupByLibrary.simpleMessage("Reading file…"),
    "importSkippedSummary": m66,
    "importUnlockRequired": MessageLookupByLibrary.simpleMessage(
      "Enter your other password. This may be the old password you used on this device.",
    ),
    "importWarnings": MessageLookupByLibrary.simpleMessage("Warnings"),
    "importWrongPassword": MessageLookupByLibrary.simpleMessage(
      "That password is not correct. Try again.",
    ),
    "importedContinueToVault": MessageLookupByLibrary.simpleMessage(
      "Continue to your Vault",
    ),
    "importedFree1": MessageLookupByLibrary.simpleMessage(
      "Thanks for signing in to a Kee Vault account. You already had a locally stored Vault on this device.",
    ),
    "importedFree2": MessageLookupByLibrary.simpleMessage(
      "We have automatically imported your local passwords to a new Group in your Kee Vault account. You may wish to rename the group or manually remove/edit the entries to resolve any duplication. You can read more about this and find more detailed instructions in ",
    ),
    "importedManual": MessageLookupByLibrary.simpleMessage(
      "We have imported your passwords to a new Group in your Kee Vault. You may wish to rename the group or manually remove/edit the entries to resolve any duplication. You can read more about this and find more detailed instructions in ",
    ),
    "importing": MessageLookupByLibrary.simpleMessage("Importing…"),
    "incorrectFile": MessageLookupByLibrary.simpleMessage("Incorrect file"),
    "integrationSettings": MessageLookupByLibrary.simpleMessage(
      "Integration settings",
    ),
    "integrationSettingsExplainer": MessageLookupByLibrary.simpleMessage(
      "These settings help you to refine when this entry is autofilled into other apps and websites. Some settings apply only to when you use Kee on a desktop computer and others only to specific mobile platforms (such as Android).",
    ),
    "introFilter": MessageLookupByLibrary.simpleMessage(
      "\nFilter by group, label, colour and text",
    ),
    "introSortYourEntries": MessageLookupByLibrary.simpleMessage(
      "\nSort your entries",
    ),
    "introWideEntries": MessageLookupByLibrary.simpleMessage(
      "Your password entries",
    ),
    "introWideFilters": MessageLookupByLibrary.simpleMessage(
      "Filter by group, label, colour and text",
    ),
    "introWideFiltersHidden": MessageLookupByLibrary.simpleMessage(
      "Show the filters to filter by group, label, colour and text",
    ),
    "introWideSearchSort": MessageLookupByLibrary.simpleMessage(
      "Search and sort your entries",
    ),
    "keeBrowserExtensionGroup": MessageLookupByLibrary.simpleMessage(
      "Kee browser extension",
    ),
    "keeEnableDescription": MessageLookupByLibrary.simpleMessage(
      "Let the Kee browser extension connect to Kee Vault on this computer.",
    ),
    "keeEnableTitle": MessageLookupByLibrary.simpleMessage(
      "Connect Kee to Kee Vault",
    ),
    "keeIconConnected": MessageLookupByLibrary.simpleMessage(
      "Connected to Kee",
    ),
    "keeIconFailed": MessageLookupByLibrary.simpleMessage(
      "Kee cannot connect to Kee Vault. Open Settings for details.",
    ),
    "keeIconNeedsUpdate": MessageLookupByLibrary.simpleMessage(
      "Kee needs to be updated",
    ),
    "keeIconNotDetected": MessageLookupByLibrary.simpleMessage(
      "Kee was not found in this browser",
    ),
    "keeIconWaiting": MessageLookupByLibrary.simpleMessage("Waiting for Kee"),
    "keeInstallChromium": MessageLookupByLibrary.simpleMessage(
      "Chrome, Edge, Brave and other Chromium browsers",
    ),
    "keeInstallFirefox": MessageLookupByLibrary.simpleMessage("Firefox"),
    "keeKeepOpenAdvice": MessageLookupByLibrary.simpleMessage(
      "Keep Kee Vault open in a pinned tab or as an installed app. In Chrome you can also add this site to \'Always keep these sites active\'.",
    ),
    "keeNoSecureStorage": MessageLookupByLibrary.simpleMessage(
      "Your system has no secure storage for Kee\'s connection keys, so Kee must be connected again each time Kee Vault starts.",
    ),
    "keeOpenSettings": MessageLookupByLibrary.simpleMessage("Open Settings"),
    "keePairedClientExpiry": m67,
    "keePairedClientsNone": MessageLookupByLibrary.simpleMessage(
      "No Kee client is paired with Kee Vault.",
    ),
    "keePairedClientsTitle": MessageLookupByLibrary.simpleMessage(
      "Paired Kee clients",
    ),
    "keePairingExplanation": MessageLookupByLibrary.simpleMessage(
      "Enter this code in Kee to connect it to Kee Vault. Only do this if you just asked Kee to connect.",
    ),
    "keePairingNoDescription": MessageLookupByLibrary.simpleMessage(
      "The program did not describe itself. Be careful.",
    ),
    "keePairingTitle": MessageLookupByLibrary.simpleMessage("Connect Kee"),
    "keePairingUnnamedClient": MessageLookupByLibrary.simpleMessage(
      "A program that did not give a valid name. Be careful.",
    ),
    "keePortConflictBody": m68,
    "keePortConflictTitle": MessageLookupByLibrary.simpleMessage(
      "Kee cannot connect",
    ),
    "keePortDescription": MessageLookupByLibrary.simpleMessage(
      "Kee must use the same port. The default is 12546.",
    ),
    "keePortInvalid": MessageLookupByLibrary.simpleMessage(
      "Enter a port number from 1024 to 65535.",
    ),
    "keePortTitle": MessageLookupByLibrary.simpleMessage("Port"),
    "keeProblemInvalidConfiguration": m69,
    "keeProblemInvalidRegex": m70,
    "keeRevoke": MessageLookupByLibrary.simpleMessage("Revoke"),
    "keeRevokeConfirm": m71,
    "keeServerFailed": MessageLookupByLibrary.simpleMessage(
      "Kee Vault could not start the connection for Kee.",
    ),
    "keeServerStatusFailed": MessageLookupByLibrary.simpleMessage(
      "Kee Vault could not start the connection for Kee.",
    ),
    "keeServerStatusOff": MessageLookupByLibrary.simpleMessage(
      "Off. Kee cannot connect to Kee Vault.",
    ),
    "keeServerStatusPortConflict": m72,
    "keeServerStatusRunning": m73,
    "keeStatusConnected": MessageLookupByLibrary.simpleMessage(
      "Connected to Kee.",
    ),
    "keeStatusEnabling": MessageLookupByLibrary.simpleMessage(
      "Connecting to Kee.",
    ),
    "keeStatusInactive": MessageLookupByLibrary.simpleMessage(
      "Another Kee Vault tab is connected to Kee. Kee Vault uses Kee in one tab at a time.",
    ),
    "keeStatusNeedsUpdate": MessageLookupByLibrary.simpleMessage(
      "Update Kee to the latest version",
    ),
    "keeStatusNotDetected": MessageLookupByLibrary.simpleMessage(
      "Kee was not found in this browser. Install it from one of these links, then keep this page open.",
    ),
    "keeStatusStarting": MessageLookupByLibrary.simpleMessage(
      "Starting the connection to Kee.",
    ),
    "keeStatusWaiting": MessageLookupByLibrary.simpleMessage(
      "Looking for Kee in this browser.",
    ),
    "keeTutorial": MessageLookupByLibrary.simpleMessage("Tutorial"),
    "keeUnlockBanner": MessageLookupByLibrary.simpleMessage(
      "Kee wants to fill in a form. Unlock Kee Vault to continue.",
    ),
    "keeVaultFormatExplainer": MessageLookupByLibrary.simpleMessage(
      "Kee Vault uses a standard format to securely store your passwords. You are free to export your passwords in this format to create a backup of your data. You can also import additional passwords to your vault from this screen.",
    ),
    "keep": MessageLookupByLibrary.simpleMessage("Keep"),
    "keep_your_changes_question": MessageLookupByLibrary.simpleMessage(
      "Do you want to keep your changes?",
    ),
    "kv1RecoveredChanges": MessageLookupByLibrary.simpleMessage(
      "Recovered changes from the previous version of Kee Vault",
    ),
    "kv1RecoveryDownloadFile": MessageLookupByLibrary.simpleMessage(
      "Download file",
    ),
    "kv1RecoveryEnterOldPassword": MessageLookupByLibrary.simpleMessage(
      "Enter old password",
    ),
    "kv1RecoveryInProgress": MessageLookupByLibrary.simpleMessage(
      "Recovering changes from the previous version of Kee Vault...",
    ),
    "kv1RecoveryPasswordRequired": MessageLookupByLibrary.simpleMessage(
      "Some changes you made in the previous version of Kee Vault were never uploaded. Your password has changed since then, so enter the password you used at the time to recover them.",
    ),
    "kv1RecoveryRecover": MessageLookupByLibrary.simpleMessage("Recover"),
    "kv1RecoverySkip": MessageLookupByLibrary.simpleMessage("Skip"),
    "kv1RecoveryUnmergeable": MessageLookupByLibrary.simpleMessage(
      "Some changes you made in the previous version of Kee Vault were never uploaded and could not be merged into your vault. You can download them as a file and open it with any KeePass compatible app, using the password you had at the time.",
    ),
    "kv1RecoveryWrongPassword": MessageLookupByLibrary.simpleMessage(
      "That password did not open the saved changes. Please try again.",
    ),
    "kv1WelcomeMenuCompact": MessageLookupByLibrary.simpleMessage(
      "Settings, import and export, the password generator, help and sign out are now in the main menu, the button at the bottom left.",
    ),
    "kv1WelcomeMenuWide": MessageLookupByLibrary.simpleMessage(
      "Settings, import and export, the password generator, help and sign out are now in the main menu, the button at the top left.",
    ),
    "kv1WelcomeSameAccount": MessageLookupByLibrary.simpleMessage(
      "It is the same account, the same password and the same vault, and the Kee browser extension works as before.",
    ),
    "kv1WelcomeTitle": MessageLookupByLibrary.simpleMessage(
      "Kee Vault has been updated",
    ),
    "label": MessageLookupByLibrary.simpleMessage("Label"),
    "labelAssignmentExplanation": MessageLookupByLibrary.simpleMessage(
      "Add new or existing labels to entries by editing the entry.",
    ),
    "labelFilteringHint": MessageLookupByLibrary.simpleMessage(
      "Select labels above to display only entries with a matching label.",
    ),
    "labels": MessageLookupByLibrary.simpleMessage("Labels"),
    "labelsExplanation": MessageLookupByLibrary.simpleMessage(
      "Labels allow you to categorise your entries.",
    ),
    "labelsExplanation2": MessageLookupByLibrary.simpleMessage(
      "Unlike Groups, each entry can be assigned more than one label.",
    ),
    "loading": MessageLookupByLibrary.simpleMessage("Loading"),
    "localOnlyAgree1": MessageLookupByLibrary.simpleMessage(
      "You need to agree to the ",
    ),
    "localOnlyAgree2": MessageLookupByLibrary.simpleMessage(
      "Terms of Service and Privacy Statement",
    ),
    "localOnlyAgree3": MessageLookupByLibrary.simpleMessage(
      ". We\'ll remember this until you uninstall the app or clear the app data. You MUST avoid clearing stored App data or you will also delete the passwords, usernames and other data you store in the app!",
    ),
    "localOnlyAgree3Desktop": MessageLookupByLibrary.simpleMessage(
      ". We\'ll remember this until you uninstall the app or delete its data folder. You MUST avoid deleting that data or you will also delete the passwords, usernames and other data you store in the app!",
    ),
    "localOnlyAgree3Web": MessageLookupByLibrary.simpleMessage(
      ". We\'ll remember this until you clear the data that this website has stored in your browser. Your browser may also delete it on its own, for example in a private window or after a long time without a visit. You MUST avoid clearing site data or you will also delete the passwords, usernames and other data you store in the app!",
    ),
    "localOnlyAgree4": MessageLookupByLibrary.simpleMessage(
      "I understand and agree to the above",
    ),
    "localOnlyIntro": MessageLookupByLibrary.simpleMessage(
      "Kee Vault supports one free user on your device. The passwords you store into your Vault will be held securely on only this device so you should ensure that you do not delete the App\'s Data and that you take regular backups.",
    ),
    "localOnlyIntroDesktop": MessageLookupByLibrary.simpleMessage(
      "Kee Vault supports one free user on your computer. The passwords you store into your Vault will be held securely on only this computer so you should ensure that you do not delete the app\'s data and that you take regular backups.",
    ),
    "localOnlyIntroWeb": MessageLookupByLibrary.simpleMessage(
      "Kee Vault supports one free user in this browser. The passwords you store into your Vault will be held securely in only this browser, so you should ensure that you do not clear this website\'s data and that you take regular backups by exporting your Vault.",
    ),
    "lock": MessageLookupByLibrary.simpleMessage("Lock"),
    "longPressGroupExplanation": MessageLookupByLibrary.simpleMessage(
      "Long-press on a group to rename, move or delete it, or to create a new subgroup.",
    ),
    "mainMenu": MessageLookupByLibrary.simpleMessage("Main menu"),
    "makeMoreChangesOrSave1": MessageLookupByLibrary.simpleMessage(
      "Entry updated. Don\'t forget to Save your Vault when you have finished creating and changing entries.",
    ),
    "makeMoreChangesOrSave2": MessageLookupByLibrary.simpleMessage(
      "You don\'t need to save after every change you make but make sure you save before closing the app or locking your Vault.",
    ),
    "makeMoreChangesOrSave3": MessageLookupByLibrary.simpleMessage(
      "Beware that some devices will randomly delete unsaved data if you switch to using a different app for a little while.",
    ),
    "manageAccount": MessageLookupByLibrary.simpleMessage("Manage account"),
    "manageAccountDetail": MessageLookupByLibrary.simpleMessage(
      "Manage your Kee Vault account",
    ),
    "manageAccountSettingsDetail": MessageLookupByLibrary.simpleMessage(
      "Edit your subscription, payment details or email contact preferences from the Kee Vault Account website.",
    ),
    "managePasswordPresets": MessageLookupByLibrary.simpleMessage(
      "Manage password presets",
    ),
    "managePresets": MessageLookupByLibrary.simpleMessage("Manage presets"),
    "menuEmptyTrash": MessageLookupByLibrary.simpleMessage("Empty Bin"),
    "menuEmptyTrashAlert": MessageLookupByLibrary.simpleMessage("Empty Bin?"),
    "menuEmptyTrashAlertBody": MessageLookupByLibrary.simpleMessage(
      "You will not be able to get the entries back",
    ),
    "menuEntry": MessageLookupByLibrary.simpleMessage("Entry"),
    "menuSetGeneral": MessageLookupByLibrary.simpleMessage("General"),
    "menuTrash": MessageLookupByLibrary.simpleMessage("Bin"),
    "menuVault": MessageLookupByLibrary.simpleMessage("Vault"),
    "menuWindow": MessageLookupByLibrary.simpleMessage("Window"),
    "merging": MessageLookupByLibrary.simpleMessage("Merging"),
    "minURLMatchAccuracy": MessageLookupByLibrary.simpleMessage(
      "Minimum accuracy for a URL match",
    ),
    "minURLMatchAccuracyExactWarning": MessageLookupByLibrary.simpleMessage(
      "If you select Exact (for use on desktop web browsers) we\'ll use Hostname matching on mobile instead because Android and iOS do not permit Exact matching.",
    ),
    "minimumMatchAccuracyDomainExplainer": MessageLookupByLibrary.simpleMessage(
      "The URL only needs to be part of the same domain to match.",
    ),
    "minimumMatchAccuracyExactExplainer": MessageLookupByLibrary.simpleMessage(
      "The URL must match exactly including full path and query string.",
    ),
    "minimumMatchAccuracyHostnameExplainer":
        MessageLookupByLibrary.simpleMessage(
          "The URL must match the hostname (domain and subdomains) and port.",
        ),
    "move": MessageLookupByLibrary.simpleMessage("Move"),
    "name": MessageLookupByLibrary.simpleMessage("name"),
    "needsInternetConnection": MessageLookupByLibrary.simpleMessage(
      "This needs an internet connection. Please check your connection and try again.",
    ),
    "newEmailAddress": MessageLookupByLibrary.simpleMessage(
      "New email address",
    ),
    "newEntryShort": MessageLookupByLibrary.simpleMessage("Entry"),
    "newGroup": MessageLookupByLibrary.simpleMessage("New Group"),
    "newPassword": MessageLookupByLibrary.simpleMessage("New password"),
    "newPasswordRepeat": MessageLookupByLibrary.simpleMessage(
      "New password (please repeat)",
    ),
    "newProfile": MessageLookupByLibrary.simpleMessage("New profile"),
    "newUser": MessageLookupByLibrary.simpleMessage("New User"),
    "noEntriesCreateNewInstruction": MessageLookupByLibrary.simpleMessage(
      "You have no password entries yet. Create one using the + button below. If you have passwords already stored in the standard KDBX (KeePass) format you can import them.",
    ),
    "noLongerHaveAccessToUnverifiedEmail": MessageLookupByLibrary.simpleMessage(
      "No longer have access to your email address?",
    ),
    "notSignedIn": MessageLookupByLibrary.simpleMessage("Not signed in"),
    "notes": MessageLookupByLibrary.simpleMessage("Notes"),
    "nothingToCopy": MessageLookupByLibrary.simpleMessage(
      "There is nothing to copy",
    ),
    "occasionalNotifications": MessageLookupByLibrary.simpleMessage(
      "Please send me occasional emails including new feature announcements and tips/advice on how to stay secure and get the most out of your Kee Vault account.",
    ),
    "offerToSave": MessageLookupByLibrary.simpleMessage(
      "Offer to save passwords",
    ),
    "offlineIndicator": MessageLookupByLibrary.simpleMessage(
      "Offline. Changes are saved on this device and will sync when you reconnect.",
    ),
    "openError": MessageLookupByLibrary.simpleMessage("Error"),
    "openInBrowser": MessageLookupByLibrary.simpleMessage("Open in browser"),
    "openLogConsole": MessageLookupByLibrary.simpleMessage("Share/view logs"),
    "openSettings": MessageLookupByLibrary.simpleMessage("Open settings"),
    "openUrl": MessageLookupByLibrary.simpleMessage("URL"),
    "openWebApp": MessageLookupByLibrary.simpleMessage(
      "Open Kee Vault in your browser",
    ),
    "openWithDefaultApp": MessageLookupByLibrary.simpleMessage(
      "Open with default app",
    ),
    "openWithDefaultAppError": MessageLookupByLibrary.simpleMessage(
      "Sorry, we could not find an app to open this file with. Use Export to save it instead.",
    ),
    "opening": MessageLookupByLibrary.simpleMessage("Opening"),
    "otherTabBody": MessageLookupByLibrary.simpleMessage(
      "Only one tab can work with your vault at a time, so that changes made in different tabs cannot overwrite each other.",
    ),
    "otherTabTitle": MessageLookupByLibrary.simpleMessage(
      "Kee Vault is open in another tab",
    ),
    "otp": MessageLookupByLibrary.simpleMessage("OTP"),
    "otpCodeLabel": MessageLookupByLibrary.simpleMessage(
      "TOTP code (base32 format)",
    ),
    "otpExplainer1": MessageLookupByLibrary.simpleMessage(
      "\"One Time Passwords\" (OTP) are a feature some websites offer to improve security. It is a type of Two/Multi Factor Authentication (2FA/MFA).",
    ),
    "otpImportQrFromImage": MessageLookupByLibrary.simpleMessage(
      "Import QR code from image...",
    ),
    "otpManualError": MessageLookupByLibrary.simpleMessage("Invalid TOTP code"),
    "otpManualErrorBody": MessageLookupByLibrary.simpleMessage(
      "You did not enter a valid TOTP base32 code. Please try again.",
    ),
    "otpManualTitle": MessageLookupByLibrary.simpleMessage(
      "Time-based One Time Password",
    ),
    "otpPasteExplainer": MessageLookupByLibrary.simpleMessage(
      "Paste the secret key (base32 text) or the full otpauth:// link that the website shows. If you only have a QR code, import it from an image file such as a screenshot.",
    ),
    "otpPasteQrFromClipboard": MessageLookupByLibrary.simpleMessage(
      "Paste QR code image",
    ),
    "otpQrImageNotFound": MessageLookupByLibrary.simpleMessage(
      "We could not find a QR code in that image. Try a clearer or larger image that contains only the QR code.",
    ),
    "password": MessageLookupByLibrary.simpleMessage("Password"),
    "passwordChanged": MessageLookupByLibrary.simpleMessage(
      "Password changed. Use it when you next unlock Kee Vault.",
    ),
    "passwordRepeat": MessageLookupByLibrary.simpleMessage(
      "Password (please repeat)",
    ),
    "passwordStrength": MessageLookupByLibrary.simpleMessage(
      "Password strength",
    ),
    "permanentlyDeleteGroupConfirm": MessageLookupByLibrary.simpleMessage(
      "Permanently delete the group and all entries within it?",
    ),
    "permissionDeniedError": m74,
    "permissionDeniedPermanentlyError": m75,
    "permissionError": MessageLookupByLibrary.simpleMessage("Permission error"),
    "permissionReasonAttachFile": MessageLookupByLibrary.simpleMessage(
      "attach a file",
    ),
    "permissionReasonScanBarcodes": MessageLookupByLibrary.simpleMessage(
      "quickly scan QR codes (barcodes)",
    ),
    "permissionSettingsOpenError": MessageLookupByLibrary.simpleMessage(
      "Sorry, your device did not allow us to open the settings for this app. Please use your device settings app to find and change the permissions settings for Kee Vault and then return here to try again.",
    ),
    "prcRegistrationError": MessageLookupByLibrary.simpleMessage(
      "Sorry, we weren\'t able to register your email address now. Please check that you have a good network connection and try again or ask for help on the community forum if the problem continues.",
    ),
    "prcRegistrationPrivacy1": MessageLookupByLibrary.simpleMessage(
      "The same privacy policy applies as when you started using the app. In brief, we\'ll protect (encrypt) your email address when we store it and will never share it or use it for anything you haven\'t agreed to. You can unsubscribe easily from each email we send to you.",
    ),
    "prcRegistrationPrivacy2": MessageLookupByLibrary.simpleMessage(
      "You can review the full policy here:",
    ),
    "prcRegistrationSignUpButton": MessageLookupByLibrary.simpleMessage(
      "Sign up to receive emails",
    ),
    "prcRegistrationSuccess": MessageLookupByLibrary.simpleMessage(
      "Success! Please check your emails soon to confirm that you want to receive updates from us.",
    ),
    "prcSignupOrAccountStatusCheck": m76,
    "preset": MessageLookupByLibrary.simpleMessage("Preset"),
    "presetNameReserved": MessageLookupByLibrary.simpleMessage(
      "This name is used by a built-in preset. Please choose a different name.",
    ),
    "privacyStatement": MessageLookupByLibrary.simpleMessage(
      "Privacy Statement",
    ),
    "privacySummaryExplainer": MessageLookupByLibrary.simpleMessage(
      "We take pride in how we protect your privacy and security, particularly in comparison to other password management services, so we highlight the most important information right here.",
    ),
    "protectField": MessageLookupByLibrary.simpleMessage("Protect field"),
    "protectedClickToReveal": MessageLookupByLibrary.simpleMessage(
      "Protected field. Click to reveal.",
    ),
    "quickSignIn": MessageLookupByLibrary.simpleMessage("Quick sign-in"),
    "quickSignInExplainer": m77,
    "quitAnywayConfirm": MessageLookupByLibrary.simpleMessage(
      "Quit and discard",
    ),
    "quitAnywayContent": MessageLookupByLibrary.simpleMessage(
      "Kee Vault could not save your latest changes to this computer. Quit anyway (discard changes)?",
    ),
    "quitAnywayKeepOpen": MessageLookupByLibrary.simpleMessage("Keep open"),
    "quitAnywayTitle": MessageLookupByLibrary.simpleMessage(
      "Your changes could not be saved",
    ),
    "reactivateSubscription": MessageLookupByLibrary.simpleMessage(
      "Reactivate subscription",
    ),
    "reenterYourPassword": MessageLookupByLibrary.simpleMessage(
      "Please re-enter your password",
    ),
    "refreshSubscriptionStatus": MessageLookupByLibrary.simpleMessage(
      "Refresh subscription status",
    ),
    "register": MessageLookupByLibrary.simpleMessage("Register"),
    "registrationBlurb1": MessageLookupByLibrary.simpleMessage(
      "Choose a secure password to protect your Kee Vault. There are no \"requirements\" so just make it as strong as you can. Only you will know this password - it never leaves your device. It can not be reset so you must not forget it, but you can change it when you\'re signed in to Kee Vault.",
    ),
    "registrationBlurb2": MessageLookupByLibrary.simpleMessage(
      "Your email address is securely sent to a Kee Vault server (a computer on the internet) and immediately encrypted so that no-one can view it, even if the Kee Vault account database is illegally accessed. Our advanced personal data protection solution means that even when you next sign in to Kee Vault, your email address is not transmitted.",
    ),
    "registrationBlurb3": MessageLookupByLibrary.simpleMessage(
      "We will share your email address only with 3rd parties that are essential to the operation of the Kee Vault service. For example, for payment processing. We demand the highest level of security and privacy from these recipients of your personal data.",
    ),
    "registrationBlurb4": MessageLookupByLibrary.simpleMessage(
      "Potentially personally identifiable information is only kept for as long as is needed for us to deliver the service to you and meet our legal obligations. For example, the server logs IP addresses as part of protecting your account from unauthorised access attempts.",
    ),
    "registrationBlurb4old": MessageLookupByLibrary.simpleMessage(
      "The Kee Vault servers are connected to the internet so various internet infrastructure companies may be in a position to view your email address. As explained above, we will encrypt it during transfer and storage, and follow all other best practice to minimise this risk.",
    ),
    "registrationBlurb5": MessageLookupByLibrary.simpleMessage(
      "To improve Kee Vault for you, we may record anonymous usage data across our apps, keevault.pm and our associated websites. This never includes personally identifiable information (or passwords!) and is never shared.",
    ),
    "registrationBlurb7": MessageLookupByLibrary.simpleMessage(
      "The security of your information depends upon the security of the devices that you use to access Kee Vault. This is no different to every other online or offline app but we want to re-iterate that point here: any software or service that claims to protect you from a security breach on a local device is misleading you - it is your responsibility to keep your local device secure.",
    ),
    "registrationEmailUsage1": MessageLookupByLibrary.simpleMessage(
      "We and/or our essential 3rd party partners will send you emails that relate to critical service or security issues as necessary. We\'ll send a handful of introductory emails with usage instructions and tips which are legitimately in your interest but you can unsubscribe any time from the emails themselves. Receiving marketing emails is optional. We recommend opting in to evaluate whether the frequency and content of emails is suitable for you because it\'s easy to unsubscribe at any time.",
    ),
    "registrationPrivacyOverview1": MessageLookupByLibrary.simpleMessage(
      "The information above is intended as simple guide to what we think are the most critical privacy and security concerns relating to your use of the Kee Vault service but they are not a substitute for our full Terms of Service and Privacy Statement. Also note that your Subscription (payment) agreement may be with a 3rd party and they will show you those additional terms and conditions at the appropriate point of your subscription sign-up.",
    ),
    "rememberExportsDoNotUpdate": MessageLookupByLibrary.simpleMessage(
      "Remember that Exports do not automatically update. The information stored within and the password required to unlock it does not change after you create the export.",
    ),
    "rememberFilterGroup": MessageLookupByLibrary.simpleMessage(
      "Remember chosen filter group",
    ),
    "rememberVaultPassword": MessageLookupByLibrary.simpleMessage(
      "Remember your Vault password?",
    ),
    "renameFieldEnterNewName": MessageLookupByLibrary.simpleMessage(
      "Enter the new name for the field",
    ),
    "renamingField": MessageLookupByLibrary.simpleMessage("Renaming field"),
    "renamingPreset": MessageLookupByLibrary.simpleMessage("Renaming preset"),
    "requireFullPasswordEvery": MessageLookupByLibrary.simpleMessage(
      "Require full password every (days)",
    ),
    "resendVerification": MessageLookupByLibrary.simpleMessage(
      "Resend the verification link",
    ),
    "resetEntryToThis": MessageLookupByLibrary.simpleMessage(
      "Reset entry to this state",
    ),
    "resetPasswordInstructions": MessageLookupByLibrary.simpleMessage(
      "If you have forgotten your password, you can reset your account to a new, empty Vault. We will email a link to the address of your account to confirm that it is you.",
    ),
    "restartSubscription": MessageLookupByLibrary.simpleMessage(
      "Restart subscription",
    ),
    "restore": MessageLookupByLibrary.simpleMessage("Restore"),
    "revertUnsavedWarning": MessageLookupByLibrary.simpleMessage(
      "Your unsaved changes will be permanently lost if you change to this older version now. Do you want to discard your changes?",
    ),
    "rightClickGroupExplanation": MessageLookupByLibrary.simpleMessage(
      "Right-click on a group to rename, move or delete it, or to create a new subgroup.",
    ),
    "save": MessageLookupByLibrary.simpleMessage("Save"),
    "saveChanges": MessageLookupByLibrary.simpleMessage("Confirm changes"),
    "saveExplainerAlertTitle": MessageLookupByLibrary.simpleMessage(
      "Saving...",
    ),
    "saveVault": MessageLookupByLibrary.simpleMessage("Save Vault"),
    "savedDuringLockLabel": MessageLookupByLibrary.simpleMessage(
      "Saved during lock",
    ),
    "screenLoadFailed": MessageLookupByLibrary.simpleMessage(
      "This screen could not be loaded.",
    ),
    "search": MessageLookupByLibrary.simpleMessage("Search"),
    "searchCase": MessageLookupByLibrary.simpleMessage("Match case"),
    "searchHistory": MessageLookupByLibrary.simpleMessage(
      "Include entry history",
    ),
    "searchOtherSecure": MessageLookupByLibrary.simpleMessage(
      "Other protected fields",
    ),
    "searchOtherStandard": MessageLookupByLibrary.simpleMessage(
      "Other standard fields",
    ),
    "searchRegex": MessageLookupByLibrary.simpleMessage("RegEx"),
    "searchSearchIn": MessageLookupByLibrary.simpleMessage(
      "Search in these entry fields:",
    ),
    "selectAnEntry": MessageLookupByLibrary.simpleMessage("Select an entry"),
    "selectAnEntryHint": MessageLookupByLibrary.simpleMessage(
      "Choose an entry from the list to view or edit it, or create a new one.",
    ),
    "selectKdbxFile": MessageLookupByLibrary.simpleMessage(
      "Please select a KDBX file.",
    ),
    "serverMITMWarning": MessageLookupByLibrary.simpleMessage(
      "Sign in failed because the response we received from the server indicates that it may be compromised. The most likely explanation is that someone near you or at your internet service provider is attempting to interfere with the secure connection and connect you to a malicious server (A Miscreant In The Middle attack). Find a different internet connection immediately, shut down the Kee Vault app and try again. If it keeps happening, your local device may be compromised. The security of your Kee Vault remains intact so you need not panic. More information about the error is available at https://forum.kee.pm/",
    ),
    "setDefault": MessageLookupByLibrary.simpleMessage("Set as default"),
    "setFilePassNotMatch": MessageLookupByLibrary.simpleMessage(
      "Passwords don\'t match, please type them again",
    ),
    "setGenShowSubgroups": MessageLookupByLibrary.simpleMessage(
      "Show entries from all subgroups",
    ),
    "setGenTheme": MessageLookupByLibrary.simpleMessage("Theme"),
    "setGenThemeDk": MessageLookupByLibrary.simpleMessage("Dark"),
    "setGenThemeLt": MessageLookupByLibrary.simpleMessage("Light"),
    "setGenTitlebarStyleDefault": MessageLookupByLibrary.simpleMessage(
      "Default",
    ),
    "settings": MessageLookupByLibrary.simpleMessage("Settings"),
    "settingsNotSignedInError": MessageLookupByLibrary.simpleMessage(
      "You are not signed in so we cannot proceed. Try returning to the app home page or kill and re-open the app if you are having trouble reaching the sign-in screen again.",
    ),
    "share": MessageLookupByLibrary.simpleMessage("Share"),
    "show": MessageLookupByLibrary.simpleMessage("Show"),
    "showEntryInBrowsersAndApps": MessageLookupByLibrary.simpleMessage(
      "Offer this entry for autofill in the Kee browser extension on desktop, and in apps and browsers on mobile",
    ),
    "showFilters": MessageLookupByLibrary.simpleMessage("Show filters"),
    "showProtectedField": MessageLookupByLibrary.simpleMessage(
      "Show protected field",
    ),
    "showing_all_entries": MessageLookupByLibrary.simpleMessage(
      "Showing all entries",
    ),
    "signInAgainWhenVerified": MessageLookupByLibrary.simpleMessage(
      "When your email address is successfully verified you can click the button below to continue your sign-in.",
    ),
    "signin": MessageLookupByLibrary.simpleMessage("Sign in"),
    "signout": MessageLookupByLibrary.simpleMessage("Sign out"),
    "sizeBytes": m78,
    "sortCreated": MessageLookupByLibrary.simpleMessage("Newest"),
    "sortCreatedReversed": MessageLookupByLibrary.simpleMessage("Oldest"),
    "sortEntries": MessageLookupByLibrary.simpleMessage("Sort entries"),
    "sortModified": MessageLookupByLibrary.simpleMessage("Recently updated"),
    "sortModifiedReversed": MessageLookupByLibrary.simpleMessage(
      "Least recently updated",
    ),
    "sortTitle": MessageLookupByLibrary.simpleMessage("Title"),
    "sortTitleReversed": MessageLookupByLibrary.simpleMessage(
      "Title - reversed",
    ),
    "startAccountReset": MessageLookupByLibrary.simpleMessage(
      "Start account reset",
    ),
    "startFreeTrial": MessageLookupByLibrary.simpleMessage("Start free trial"),
    "startNewTrialError": MessageLookupByLibrary.simpleMessage(
      "Sorry, we weren\'t able to restart your trial now. Please try again later and ask for help on the community forum if the problem continues.",
    ),
    "startNewTrialSuccess": MessageLookupByLibrary.simpleMessage("All done!"),
    "startupLinkDemoUnavailable": MessageLookupByLibrary.simpleMessage(
      "The demo Vault is not available in this version yet.",
    ),
    "startupLinkPleaseSignIn": MessageLookupByLibrary.simpleMessage(
      "Please sign in to continue.",
    ),
    "startupLinkVerificationFailure": MessageLookupByLibrary.simpleMessage(
      "Email verification did not work. Please ensure the link you click on or copy/paste is not cut off and does not contain extra characters after the end.",
    ),
    "startupLinkVerificationSuccess": MessageLookupByLibrary.simpleMessage(
      "Thanks! Email verification was successful",
    ),
    "subscriptionAssociatingDescription": MessageLookupByLibrary.simpleMessage(
      "Nearly there. Your subscription is being processed and we are setting up your account. This usually takes a few seconds but can take longer at busy times. We\'ll keep trying for a minute so don\'t close the app or lock your phone before then.",
    ),
    "subscriptionCancellationNotes": MessageLookupByLibrary.simpleMessage(
      "Cancellation notes: If you cancel your subscription, once your current subscription term ends, we will delete your account in a way that protects your data at all times. After some time, your Kee Vault data will be permanently deleted so you must make sure that you have exported the latest copy of your data before you cancel your subscription. To continue using the app as a free user, you must first export your data to a KDBX file, then uninstall and reinstall the app. You can then import the exported KDBX file once you start using the app again as a free user. We recommend you plan carefully to minimise your risk of data loss.",
    ),
    "subscriptionExpired": MessageLookupByLibrary.simpleMessage(
      "Subscription expired",
    ),
    "subscriptionExpiredDetails": MessageLookupByLibrary.simpleMessage(
      "Your subscription or trial period has ended. Provide up to date payment details and re-enable your subscription on the Kee Vault Account Management web site.",
    ),
    "subscriptionExpiredIapDetails": MessageLookupByLibrary.simpleMessage(
      "Your subscription or trial period has ended. Please restart your subscription to continue.",
    ),
    "subscriptionExpiredNoAction": MessageLookupByLibrary.simpleMessage(
      "Your subscription or trial period has ended. Please contact us to discuss options for renewal.",
    ),
    "subscriptionExpiredTrialAvailable": MessageLookupByLibrary.simpleMessage(
      "Welcome back to Kee Vault. You can enable a new 30 day free trial to see what has improved since you first created your Kee Vault account.",
    ),
    "subscriptionStatusRefreshed": MessageLookupByLibrary.simpleMessage(
      "Subscription status updated",
    ),
    "supportAccountCreatedTitle": MessageLookupByLibrary.simpleMessage(
      "Message sent",
    ),
    "supportCommsError": MessageLookupByLibrary.simpleMessage(
      "Something went wrong. Please try again in a moment, check your emails for confirmation if applicable, or ask for help on the community forum.",
    ),
    "supportDetailsSaved": MessageLookupByLibrary.simpleMessage(
      "Your details have been saved.",
    ),
    "supportEnableEmails": MessageLookupByLibrary.simpleMessage(
      "Email me when you reply",
    ),
    "supportFirstName": MessageLookupByLibrary.simpleMessage("First name"),
    "supportGateContinue": MessageLookupByLibrary.simpleMessage(
      "Continue to private messages",
    ),
    "supportGateForum": MessageLookupByLibrary.simpleMessage(
      "The community forum is the right place for help, bug reports, feedback and feature requests. Many questions are already answered there and everyone benefits from the answers.",
    ),
    "supportGateManageSubscription": MessageLookupByLibrary.simpleMessage(
      "Manage subscription",
    ),
    "supportGatePrivate": MessageLookupByLibrary.simpleMessage(
      "Only send a private message if your issue involves information that you can\'t share in public. We may not be able to reply to every message.",
    ),
    "supportGateSubscription": MessageLookupByLibrary.simpleMessage(
      "You don\'t need to contact us to change or cancel your subscription. You can do that yourself in Settings → Change or Cancel Subscription.",
    ),
    "supportGateTitle": MessageLookupByLibrary.simpleMessage(
      "Before you send a private message",
    ),
    "supportLastName": MessageLookupByLibrary.simpleMessage("Last name"),
    "supportLoadError": MessageLookupByLibrary.simpleMessage(
      "Sorry, we couldn\'t load your messages. Please try again later or use the community forum.",
    ),
    "supportMessageUnavailable": MessageLookupByLibrary.simpleMessage(
      "There\'s a message here but we can\'t display it right now. Please use the community forum for assistance.",
    ),
    "supportMessages": MessageLookupByLibrary.simpleMessage("Messages"),
    "supportMessagesExplainer": MessageLookupByLibrary.simpleMessage(
      "You can send the Kee Vault team a secure private message here. We may not be able to respond to all messages but will try to do so for anything that we decide could not reasonably be addressed on the community forum. If we reply you will see the message here, and receive an email notification if you have enabled it.",
    ),
    "supportMessagesHelpIntro": MessageLookupByLibrary.simpleMessage(
      "If you need to contact the Kee Vault team about something that can\'t be discussed in public, you can send us a private message.",
    ),
    "supportMessagesOpen": MessageLookupByLibrary.simpleMessage(
      "Private messages",
    ),
    "supportMessagesTitle": MessageLookupByLibrary.simpleMessage(
      "Private message to the Kee Vault team",
    ),
    "supportNewMessage": MessageLookupByLibrary.simpleMessage("New message"),
    "supportNoMessagesYet": MessageLookupByLibrary.simpleMessage(
      "You haven\'t sent us any messages yet.",
    ),
    "supportSaveDetails": MessageLookupByLibrary.simpleMessage(
      "Update details",
    ),
    "supportSendMessage": MessageLookupByLibrary.simpleMessage("Send message"),
    "supportSenderMe": MessageLookupByLibrary.simpleMessage("Me"),
    "supportSenderTeam": MessageLookupByLibrary.simpleMessage(
      "Kee Vault Support",
    ),
    "supportYourDetails": MessageLookupByLibrary.simpleMessage("Your details"),
    "tagRename": MessageLookupByLibrary.simpleMessage("Rename"),
    "text": MessageLookupByLibrary.simpleMessage("Text"),
    "textFilteringHint": MessageLookupByLibrary.simpleMessage(
      "These options change how Search uses your text input to find entries.",
    ),
    "thisCommunityForumTopic": MessageLookupByLibrary.simpleMessage(
      "this community forum topic",
    ),
    "this_field_required": MessageLookupByLibrary.simpleMessage(
      "This field is required",
    ),
    "title": MessageLookupByLibrary.simpleMessage("title"),
    "trialRegistrationPricing": MessageLookupByLibrary.simpleMessage(
      "The Kee Vault service does cost us money to run so after a free trial we request a small yearly contribution. You can add your payment details at any time during the trial.",
    ),
    "trialRegistrationWelcome": m79,
    "tryAgain": MessageLookupByLibrary.simpleMessage("Try again"),
    "unexpected_error": m80,
    "unlock": MessageLookupByLibrary.simpleMessage("Unlock"),
    "unlockRequired": MessageLookupByLibrary.simpleMessage("Unlock your Vault"),
    "unlockRequiredForAccount": m81,
    "unlock_with_biometrics": MessageLookupByLibrary.simpleMessage(
      "Use biometrics",
    ),
    "unprotectField": MessageLookupByLibrary.simpleMessage("Unprotect field"),
    "updateNotApplied": MessageLookupByLibrary.simpleMessage(
      "Your vault could not be saved and locked, so the update was not applied. Please save your changes and try again.",
    ),
    "updateReadyBanner": MessageLookupByLibrary.simpleMessage(
      "An update is ready. Restart Kee Vault to apply it.",
    ),
    "updateRestart": MessageLookupByLibrary.simpleMessage("Restart"),
    "urlOpenFailed": MessageLookupByLibrary.simpleMessage(
      "Your device stopped us opening that resource",
    ),
    "useHereInstead": MessageLookupByLibrary.simpleMessage("Use here instead"),
    "useWebAppForOtherSettings": MessageLookupByLibrary.simpleMessage(
      "You can change some additional settings from the Kee Vault web app by using your web browser to sign in to Kee Vault.",
    ),
    "user": MessageLookupByLibrary.simpleMessage("user"),
    "userEmail": MessageLookupByLibrary.simpleMessage("User/Email"),
    "vaultStatusActionNeeded": MessageLookupByLibrary.simpleMessage(
      "Action needed",
    ),
    "vaultStatusDescLoaded": MessageLookupByLibrary.simpleMessage(
      "Your Vault is loaded and ready for use.",
    ),
    "vaultStatusDescMerging": MessageLookupByLibrary.simpleMessage(
      "Merging your changes from your other devices",
    ),
    "vaultStatusDescPasswordChanged": MessageLookupByLibrary.simpleMessage(
      "Your password has changed",
    ),
    "vaultStatusDescRefreshing": MessageLookupByLibrary.simpleMessage(
      "Checking for changes from your other devices",
    ),
    "vaultStatusDescSaveNeeded": MessageLookupByLibrary.simpleMessage(
      "There are changes from other devices which will be merged with this device when you next save.",
    ),
    "vaultStatusDescSaving": MessageLookupByLibrary.simpleMessage(
      "Saving your changes",
    ),
    "vaultStatusDescUnknown": MessageLookupByLibrary.simpleMessage(
      "If this situation does not automatically resolve itself within a minute, please check the Console Log in the Help section, report the problem and restart the app.",
    ),
    "vaultStatusDescUploading": MessageLookupByLibrary.simpleMessage(
      "Uploading your changes",
    ),
    "vaultStatusError": MessageLookupByLibrary.simpleMessage("Error"),
    "vaultStatusLoaded": MessageLookupByLibrary.simpleMessage("Loaded"),
    "vaultStatusRefreshing": MessageLookupByLibrary.simpleMessage("Refreshing"),
    "vaultStatusSaveNeeded": MessageLookupByLibrary.simpleMessage(
      "Save needed",
    ),
    "vaultStatusSaving": MessageLookupByLibrary.simpleMessage("Saving"),
    "vaultStatusUnknownState": MessageLookupByLibrary.simpleMessage(
      "Unknown state",
    ),
    "vaultStatusUploading": MessageLookupByLibrary.simpleMessage("Uploading"),
    "vaultTooLarge": MessageLookupByLibrary.simpleMessage(
      "Your Kee Vault is too large to save and sync to other devices. Delete some large file attachments, empty the bin, etc. and then try again.",
    ),
    "verificationRequest": m82,
    "viewDocumentation": MessageLookupByLibrary.simpleMessage(
      "View documentation",
    ),
    "viewEntries": MessageLookupByLibrary.simpleMessage("View Entries"),
    "visitTheForum": MessageLookupByLibrary.simpleMessage("Visit the forum"),
    "webFreeVaultAck": MessageLookupByLibrary.simpleMessage(
      "I understand that this vault could be lost",
    ),
    "webFreeVaultPersistenceDenied": MessageLookupByLibrary.simpleMessage(
      "Your browser refused to protect this vault from automatic deletion, so the risk is higher than usual.",
    ),
    "webFreeVaultPersistenceGranted": MessageLookupByLibrary.simpleMessage(
      "Your browser has agreed not to delete this site\'s data automatically. You can still lose the vault by clearing site data.",
    ),
    "webFreeVaultWarning1": MessageLookupByLibrary.simpleMessage(
      "The vault will exist only in this browser on this device.",
    ),
    "webFreeVaultWarning2": MessageLookupByLibrary.simpleMessage(
      "Your browser may delete it, for example if you clear site data, use a private window, or (in Safari) do not visit for seven days.",
    ),
    "webFreeVaultWarning3": MessageLookupByLibrary.simpleMessage(
      "Kee Vault cannot recover a vault that has been deleted.",
    ),
    "webFreeVaultWarning4": MessageLookupByLibrary.simpleMessage(
      "Create a Kee Vault account, or export a backup regularly, to stay safe.",
    ),
    "webFreeVaultWarningTitle": MessageLookupByLibrary.simpleMessage(
      "Please read: this vault lives only in this browser",
    ),
    "webStorageGroup": MessageLookupByLibrary.simpleMessage(
      "Storage in this browser",
    ),
    "webStorageNotPersistent": MessageLookupByLibrary.simpleMessage(
      "Not protected. Your browser may delete this site\'s data without asking, for example when it is short of space.",
    ),
    "webStoragePartlyProtectedFree": MessageLookupByLibrary.simpleMessage(
      "Partly protected. Your browser has agreed not to delete this site\'s data automatically, but it can still be lost, for example if you clear site data or lose this device. Export a backup regularly.",
    ),
    "webStoragePersistent": MessageLookupByLibrary.simpleMessage(
      "Protected. Your browser has agreed not to delete this site\'s data automatically.",
    ),
    "webStorageUnknown": MessageLookupByLibrary.simpleMessage(
      "Checking whether your browser protects this site\'s data.",
    ),
    "website": MessageLookupByLibrary.simpleMessage("Website"),
    "welcomeToKeeVault": MessageLookupByLibrary.simpleMessage(
      "Welcome to Kee Vault",
    ),
    "welcome_message": m83,
    "willTrySamePasswordFirst": MessageLookupByLibrary.simpleMessage(
      "We\'ll try using the same password you have used to open your current Kee Vault. If that doesn\'t work, you can type in the correct password in a moment.",
    ),
    "yourPasswordEntries": MessageLookupByLibrary.simpleMessage(
      "Your password entries",
    ),
    "yourSubscription": MessageLookupByLibrary.simpleMessage(
      "Your Subscription",
    ),
  };
}
