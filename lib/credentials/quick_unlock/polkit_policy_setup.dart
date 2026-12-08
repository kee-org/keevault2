// Installing the polkit policy from the settings screen, web-safe: the io implementation (which runs pkexec) is only
// reached on platforms with dart:io, and the stub answers "no" everywhere else. Only Linux ever needs it.

import 'polkit_policy_setup_stub.dart' if (dart.library.io) 'polkit_policy_setup_io.dart' as impl;

/// Whether this process can ask for the polkit policy to be installed (pkexec is present, and not inside Flatpak).
Future<bool> canInstallPolkitPolicy() => impl.canInstallPolkitPolicy();

/// Asks for administrator rights (pkexec shows its own prompt) and installs the policy. True when it was installed.
Future<bool> installPolkitPolicy() => impl.installPolkitPolicy();

/// Where the policy belongs on the system (for the Flatpak instructions). Empty where it never applies.
String get polkitPolicyDestination => impl.polkitPolicyDestination;

/// The policy file's text (for copying it out of a Flatpak). Empty where it never applies.
String get polkitPolicyXml => impl.polkitPolicyXml;
