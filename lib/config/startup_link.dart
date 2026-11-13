import 'package:email_validator/email_validator.dart';

import 'startup_link_stub.dart' if (dart.library.js_interop) 'startup_link_web.dart' as impl;

/// What a link into the web app asks for. The same links are sent by backend emails, by the mobile apps (including old
/// versions) and by account.kee.pm, and have always been handled by the Kee Vault 1 web app.
enum StartupDestination {
  /// Ask for the email address of the account to reset, then email a link
  resetPassword,

  /// The link from that email: choose a new password
  resetPasswordConfirm,

  /// Registration
  register,

  /// The demo vault
  demo,

  /// Go to the account management site (the Chargebee portal)
  manageAccount,
  managePayment,

  /// Sign in, with the email address filled in if the link has one
  signin,

  /// Use Kee Vault without an account, on this device only (the web start page's "Use for free")
  useWithoutAccount,

  /// The email address was verified (or not) by following the link in the verification email
  verificationSuccess,
  verificationFailure,
}

class StartupLink {
  const StartupLink({this.destination, this.prefillEmail, this.resetEmail, this.resetAuthToken, this.couponCode});

  final StartupDestination? destination;
  final String? prefillEmail;
  final String? resetEmail;

  /// A secret: a token that authorises an account reset. Never log it.
  final String? resetAuthToken;
  final String? couponCode;

  /// Nothing recognised in the link
  bool get isEmpty =>
      destination == null && prefillEmail == null && resetEmail == null && resetAuthToken == null && couponCode == null;

  @override
  String toString() =>
      'StartupLink(destination: $destination, prefillEmail: ${prefillEmail != null}, resetEmail: ${resetEmail != null}, '
      'resetAuthToken: ${resetAuthToken != null}, couponCode: $couponCode)';

  static const _destinationNames = {
    'resetPassword': StartupDestination.resetPassword,
    // The reminder email sent to an existing user says "start an account reset procedure here" with this link, and
    // Kee Vault 1 had no special handling for it (it showed the sign-in page, from which the reset is started). The
    // email's intention is the reset, so it is treated the same as resetPassword.
    'reset': StartupDestination.resetPassword,
    'resetPasswordConfirm': StartupDestination.resetPasswordConfirm,
    'register': StartupDestination.register,
    'demo': StartupDestination.demo,
    'manageAccount': StartupDestination.manageAccount,
    'managePayment': StartupDestination.managePayment,
    'signin': StartupDestination.signin,
    'free': StartupDestination.useWithoutAccount,
    'verificationSuccess': StartupDestination.verificationSuccess,
    'verificationFailure': StartupDestination.verificationFailure,
  };

  /// Parses the fragment of the page URL, for example `#dest=resetPasswordConfirm,resetAuthToken=abc,resetEmail=a@b.c`.
  /// Like Kee Vault 1, items are separated by commas, each is `key=value` with exactly one `=`, and anything not
  /// understood or not valid is ignored. Returns null if nothing in the fragment is understood.
  static StartupLink? parse(String? fragment) {
    if (fragment == null) return null;
    final text = fragment.startsWith('#') ? fragment.substring(1) : fragment;
    if (text.isEmpty) return null;
    StartupDestination? destination;
    String? prefillEmail;
    String? resetEmail;
    String? resetAuthToken;
    String? couponCode;
    for (final item in text.split(',')) {
      final parts = item.split('=');
      if (parts.length != 2) continue;
      final key = parts[0];
      final value = parts[1];
      switch (key) {
        case 'dest':
          destination = _destinationNames[value] ?? destination;
        case 'pfEmail':
          final email = _validEmail(value);
          if (email != null) prefillEmail = email;
        case 'resetEmail':
          final email = _validEmail(value);
          if (email != null) resetEmail = email;
        case 'resetAuthToken':
          if (value.isNotEmpty) resetAuthToken = value;
        case 'couponCode':
          if (RegExp(r'^[a-zA-Z0-9]{3,60}$').hasMatch(value)) couponCode = value;
      }
    }
    final link = StartupLink(
      destination: destination,
      prefillEmail: prefillEmail,
      resetEmail: resetEmail,
      resetAuthToken: resetAuthToken,
      couponCode: couponCode,
    );
    return link.isEmpty ? null : link;
  }

  static String? _validEmail(String value) {
    // Links in emails percent-encode '@' in some mail clients
    try {
      final decoded = Uri.decodeComponent(value);
      return EmailValidator.validate(decoded) ? decoded : null;
    } on ArgumentError {
      return null;
    }
  }
}

/// Reads the link that the page was opened with, then removes it from the address bar and history so that tokens do not
/// linger there. Returns null on platforms other than the web, or when there was nothing recognisable.
StartupLink? takeStartupLink() => StartupLink.parse(impl.takeWindowFragment());
