// Platforms without isolates (the web): generates the key on the calling isolate. Generation yields between steps only
// where the generator is async, so RSA generation blocks the page for its duration.
import 'package:keevault/ssh_agent/keys/key_generator.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';

/// Generates a key on the current isolate (see the library comment for the blocking caveat).
Future<SshPrivateKey> generateSshKeyInBackground(SshKeyGenerationType type, {String comment = ''}) =>
    generateSshKey(type, comment: comment);
