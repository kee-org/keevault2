import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';

void main() {
  group('SshKeyType', () {
    test('wire names round-trip through fromWireName', () {
      for (final type in SshKeyType.values) {
        expect(SshKeyType.fromWireName(type.wireName), same(type), reason: type.name);
      }
    });

    test('unknown names are not types', () {
      expect(SshKeyType.fromWireName('ssh-foo'), isNull);
      expect(SshKeyType.fromWireName(''), isNull);
      expect(SshKeyType.fromWireName('ssh-ed25519 '), isNull);
    });

    test('supported types are exactly ed25519, ecdsa, rsa and their certificate forms', () {
      final supported = SshKeyType.values.where((t) => t.supported).map((t) => t.wireName).toSet();
      expect(supported, {
        'ssh-ed25519',
        'ecdsa-sha2-nistp256',
        'ecdsa-sha2-nistp384',
        'ecdsa-sha2-nistp521',
        'ssh-rsa',
        'ssh-ed25519-cert-v01@openssh.com',
        'ecdsa-sha2-nistp256-cert-v01@openssh.com',
        'ecdsa-sha2-nistp384-cert-v01@openssh.com',
        'ecdsa-sha2-nistp521-cert-v01@openssh.com',
        'ssh-rsa-cert-v01@openssh.com',
      });
    });

    test('recognised but unsupported types are named', () {
      for (final name in [
        'ssh-dss',
        'ssh-dss-cert-v01@openssh.com',
        'sk-ssh-ed25519@openssh.com',
        'sk-ssh-ed25519-cert-v01@openssh.com',
        'sk-ecdsa-sha2-nistp256@openssh.com',
        'sk-ecdsa-sha2-nistp256-cert-v01@openssh.com',
        'ssh-mldsa44-ed25519',
        'ssh-mldsa44-ed25519-cert-v01@openssh.com',
      ]) {
        final type = SshKeyType.fromWireName(name);
        expect(type, isNotNull, reason: name);
        expect(type!.supported, isFalse, reason: name);
      }
    });

    test('plainType and certificateType map between plain and certificate forms', () {
      expect(SshKeyType.ed25519.certificateType, SshKeyType.ed25519Cert);
      expect(SshKeyType.ed25519Cert.plainType, SshKeyType.ed25519);
      expect(SshKeyType.ecdsaP384Cert.plainType, SshKeyType.ecdsaP384);
      expect(SshKeyType.rsaCert.plainType, SshKeyType.rsa);
      expect(SshKeyType.rsa.certificate, isFalse);
      expect(SshKeyType.rsaCert.certificate, isTrue);
      expect(SshKeyType.dssCert.plainType, isNull);
      expect(SshKeyType.skEd25519.certificateType, isNull);
      expect(SshKeyType.dss.plainType, SshKeyType.dss);
    });

    test('unsupported exception names the type and is not an invalid-data error', () {
      const e = SshUnsupportedKeyTypeException('ssh-dss');
      expect(e.toString(), contains('ssh-dss'));
      expect(e, isNot(isA<Error>()));
    });
  });
}
