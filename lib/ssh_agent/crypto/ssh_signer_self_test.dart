// Stage 4D: the known-answer self-test of the native signer. It is pure Dart (no Flutter, no logging) so that the
// debug script in tool/ssh_agent_spikes/ and the tests can run it without the app.
//
// Fixed data is signed with fixed test keys by the native signer and by DartSshSigner. Ed25519 and RSA signatures
// must be byte-equal to the Dart result (both are deterministic); ECDSA signatures must verify with
// verifySshSignature. The keys below are TEST DATA generated once for this purpose.

import 'dart:convert';
import 'dart:typed_data';

import 'package:keevault/ssh_agent/crypto/bytes.dart';
import 'package:keevault/ssh_agent/crypto/dart_ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signature.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/keys/openssh_key.dart';

/// The native signer disagreed with the reference (or could not run the check). The message has no key material.
class SshSelfTestFailure implements Exception {
  const SshSelfTestFailure(this.message);

  final String message;

  @override
  String toString() => 'SshSelfTestFailure: $message';
}

/// Signs fixed data with each self-test key through [native] and through DartSshSigner, and compares them. Throws
/// [SshSelfTestFailure] on any difference. Does not release [native]'s handles; the caller does.
Future<void> runSshSignerSelfTest(SshSigner native) async {
  final reference = DartSshSigner();
  final data = Uint8List.fromList(utf8.encode(_selfTestData));
  for (final vector in _selfTestVectors) {
    final parsed = parseOpenSshPrivateKey(Uint8List.fromList(utf8.encode(vector.openSshText)));
    final key = parsed.key;
    try {
      final nativeHandle = await native.load(key);
      final referenceHandle = await reference.load(key);
      final publicBlob = key.publicKey.blob;
      for (final flags in vector.flags) {
        final expected = await reference.sign(referenceHandle, data, flags: flags);
        final actual = await native.sign(nativeHandle, data, flags: flags);
        if (vector.deterministic) {
          if (!bytesEqual(actual, expected)) {
            throw SshSelfTestFailure('${vector.name} flags $flags: native signature differs from the Dart signer');
          }
        } else if (!await verifySshSignature(publicBlob, data, actual)) {
          throw SshSelfTestFailure('${vector.name} flags $flags: native signature does not verify');
        }
      }
      native.release(nativeHandle);
      reference.release(referenceHandle);
    } finally {
      key.wipe();
    }
  }

  // An unknown flag bit is refused by NativeSshSigner before the call. The native side refuses it too (its own tests
  // cover that), so this checks the facade's contract only.
  final key = parseOpenSshPrivateKey(Uint8List.fromList(utf8.encode(_selfTestVectors.first.openSshText))).key;
  try {
    final handle = await native.load(key);
    try {
      await native.sign(handle, data, flags: 0x08);
      throw const SshSelfTestFailure('native signer accepted an unknown flag bit');
    } on SshSignFlagsException {
      // expected
    } finally {
      native.release(handle);
    }
  } finally {
    key.wipe();
  }
}

const String _selfTestData = 'Kee Vault native signer self-test';

final class _SelfTestVector {
  const _SelfTestVector(this.name, this.openSshText, this.flags, {required this.deterministic});

  final String name;
  final String openSshText;
  final List<int> flags;

  /// Ed25519 and PKCS#1 v1.5 signatures are byte-equal across implementations; ECDSA is checked by verification.
  final bool deterministic;
}

// THE KEYS BELOW ARE TEST DATA. They were generated once with `ssh-keygen -N ""` (no passphrase) for this self-test,
// have no other use, and protect nothing. Do not replace them with a real key.
const _selfTestVectors = [
  _SelfTestVector('ed25519', _ed25519SelfTestKey, [0], deterministic: true),
  _SelfTestVector('rsa-2048', _rsa2048SelfTestKey, [0, 2, 4], deterministic: true),
  _SelfTestVector('ecdsa-p256', _ecdsaP256SelfTestKey, [0], deterministic: false),
];

const String _ed25519SelfTestKey = r'''
-----BEGIN OPENSSH PRIVATE KEY-----
b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAMwAAAAtzc2gtZW
QyNTUxOQAAACCvtcM7szFBMf9lH831cccdUCm/9f8QeQWA8nNst98qBwAAAJAieHe3Inh3
twAAAAtzc2gtZWQyNTUxOQAAACCvtcM7szFBMf9lH831cccdUCm/9f8QeQWA8nNst98qBw
AAAEBuNvhiVT4sllxVuds0SUngo2PySIVX3m5PbZI4w+TEmq+1wzuzMUEx/2UfzfVxxx1Q
Kb/1/xB5BYDyc2y33yoHAAAAC2t2LXNlbGZ0ZXN0AQI=
-----END OPENSSH PRIVATE KEY-----
''';

const String _rsa2048SelfTestKey = r'''
-----BEGIN OPENSSH PRIVATE KEY-----
b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAABFwAAAAdzc2gtcn
NhAAAAAwEAAQAAAQEA2Qamsgq7+DCuz8G67UqCPydesgBWWhd7Gvwt/y68g4qkkF5p8HVP
zTA9+xbEoVTW01rl/zV3LHTjDGuIjQCwCad6q401TaspEUBPF4Htgk7PFER6lVMhCdEz1M
P+0VsLuRWk7m918zJQelCLtKHyYE6j07JjONfxwLSlhDjOk49zglMw3azaWDTxUsGKKRYw
FdpRs6RHwHRzcWXCwxA1TWCoNpOdWNjig0nXJOK4RksFt3dZj/UnBUL5QnzVIWUxQjGY90
2/qx9xTg9EzkbZ70zXFImKlzpgh7ipvL5bc8zi3rfZ4zmST0+4Qe2IBkeGlRz08Y26yv2u
dcdhc4gc/wAAA8j0+Ydl9PmHZQAAAAdzc2gtcnNhAAABAQDZBqayCrv4MK7PwbrtSoI/J1
6yAFZaF3sa/C3/LryDiqSQXmnwdU/NMD37FsShVNbTWuX/NXcsdOMMa4iNALAJp3qrjTVN
qykRQE8Xge2CTs8URHqVUyEJ0TPUw/7RWwu5FaTub3XzMlB6UIu0ofJgTqPTsmM41/HAtK
WEOM6Tj3OCUzDdrNpYNPFSwYopFjAV2lGzpEfAdHNxZcLDEDVNYKg2k51Y2OKDSdck4rhG
SwW3d1mP9ScFQvlCfNUhZTFCMZj3Tb+rH3FOD0TORtnvTNcUiYqXOmCHuKm8vltzzOLet9
njOZJPT7hB7YgGR4aVHPTxjbrK/a51x2FziBz/AAAAAwEAAQAAAQBYw2AlfL9xnNO61HU0
PV+1HdCcxAeNdIIcwNy9PKvMr0VsaLkyqIB5n0wSaLcGdzEgI9LjBUaXT71XZJnmdcwKPs
4s4SXWfPVggWl352OxgrMuim2KqoPeRIrK8FjF3tOWITSicsMOs1r4E/535C7CVheqa5Eq
fCP8GcaCpEtVTTtB2m7XPKpC49Nx8UKDKwBFtMxH4Ov3YJzssWoPmbo+7OPGG09wd3EY3y
LsdGKSUvaVYpsnWpBIAJIpAxwk892z2WO8ZJgHvVQ51G3EOM6aB0n/DafjZQ3+zzRhwwLa
fyaiRU6MQ+gLmEumM/CXTFgBVl/TUUndetbIF3XkOLnVAAAAgQCaZtubt1YPe5JIiMCmru
j1+HKnQnghaulo0Ogxa2YdD94eNE68m1hKUGveZp1MTElUG7rhf5fZ0LSg8EZjHZN0i9Yw
X9dEa8tADhxaBiduRIZJeNijPXPH+0+jLOLCfG9i/g6Jk2sSG43J8AzXD7OOlBbN17Z4l+
Xd3SER05BhqwAAAIEA9qr7//dB+kvhSqrBuFC6SrzwvKN2R3eG3m/+5XNAdVl71uNBBnzd
QUsFvL/0EvBAVzxbgvopiteGlXxCL2v/iEyCUU5/PRG07jChWSleKbunlUkLmYztQemWhS
mXmB0l1rLCkqL4+U3RDSH/lAa7NdstMKfVABpqOQJcYzxKMiMAAACBAOE8lI1PdcgzHuAy
PicBC2dZPIoKQtoEdDqShncSc2HfanyI9BIsqb30ZGfCIQ8B0bGdbVkF+GMOQO6RceaoNl
0gJ82oKeQwc36vzQoDhYfPFBFpsmAHFod67r6Kecar7OKkOtZbZUsD7Uz5ffvCuIIMgMNP
3ciyrhLsIYF+B7F1AAAAC2t2LXNlbGZ0ZXN0AQIDBAUGBw==
-----END OPENSSH PRIVATE KEY-----
''';

const String _ecdsaP256SelfTestKey = r'''
-----BEGIN OPENSSH PRIVATE KEY-----
b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAaAAAABNlY2RzYS
1zaGEyLW5pc3RwMjU2AAAACG5pc3RwMjU2AAAAQQQEMq1Q5Wquip6N/KXKs3Jrsu2y0TLL
3O+fmoCkzVnZLWHX3bfTAlhN/+VQx3zAp+kQv54ib/81J5xw5ehYQWUgAAAAqD1uoVc9bq
FXAAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBAQyrVDlaq6Kno38
pcqzcmuy7bLRMsvc75+agKTNWdktYdfdt9MCWE3/5VDHfMCn6RC/niJv/zUnnHDl6FhBZS
AAAAAhAJSCjitGcqJlt/xSbsmRcbBVjhTuwuTlHXUadyKMhHdEAAAAC2t2LXNlbGZ0ZXN0
AQIDBA==
-----END OPENSSH PRIVATE KEY-----
''';
