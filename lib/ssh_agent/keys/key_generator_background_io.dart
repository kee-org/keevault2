// Native platforms: generates the key in a separate isolate so that a slow RSA generation does not stall the UI.
import 'dart:isolate';

import 'package:keevault/ssh_agent/keys/key_generator.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';

/// Generates a key in a new isolate. The isolate uses its own secure random source (the [Random] argument of
/// [generateSshKey] cannot cross the isolate boundary). The returned key is a copy owned by the caller.
Future<SshPrivateKey> generateSshKeyInBackground(SshKeyGenerationType type, {String comment = ''}) =>
    Isolate.run(() => generateSshKey(type, comment: comment));
