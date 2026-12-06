import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';

void main() {
  group('defaults', () {
    test('match the stage brief: inherit, both, false, false, 0, no hosts', () {
      const policy = KeeVaultSshPolicy.defaults;
      expect(policy.approval, SshApprovalMode.inherit);
      expect(policy.use, SshKeyUse.both);
      expect(policy.allowForwarded, isFalse);
      expect(policy.allowOther, isFalse);
      expect(policy.order, 0);
      expect(policy.hosts, isEmpty);
    });

    test('storage key and version', () {
      expect(KeeVaultSshPolicy.customDataKey, 'KeeVault.SshAgent');
      expect(KeeVaultSshPolicy.version, 1);
    });
  });

  group('parse', () {
    test('null and blank give the defaults without the malformed flag', () {
      for (final json in [null, '', '   ']) {
        final result = KeeVaultSshPolicy.parse(json);
        expect(result.policy, KeeVaultSshPolicy.defaults);
        expect(result.malformed, isFalse);
      }
    });

    test('reads every field', () {
      final result = KeeVaultSshPolicy.parse(
        '{"v":1,"approval":"remember","use":"sign","allowForwarded":true,"allowOther":true,'
        '"order":7,"hosts":["a.example","b.example"]}',
      );
      expect(result.malformed, isFalse);
      expect(result.policy.approval, SshApprovalMode.remember);
      expect(result.policy.use, SshKeyUse.sign);
      expect(result.policy.allowForwarded, isTrue);
      expect(result.policy.allowOther, isTrue);
      expect(result.policy.order, 7);
      expect(result.policy.hosts, ['a.example', 'b.example']);
    });

    test('unknown keys are kept', () {
      final result = KeeVaultSshPolicy.parse('{"v":1,"future":{"x":[1,2]}}');
      expect(result.policy.unknownKeys, {
        'future': {
          'x': [1, 2],
        },
      });
    });

    test('bad JSON, a non-object, or another version give the defaults and the malformed flag', () {
      for (final json in ['{', '[1]', '"text"', '{"v":2,"approval":"ask"}', '{"approval":"ask"}']) {
        final result = KeeVaultSshPolicy.parse(json);
        expect(result.malformed, isTrue, reason: json);
        expect(result.policy, KeeVaultSshPolicy.defaults, reason: json);
      }
    });

    test('an invalid field takes its default without the malformed flag', () {
      final result = KeeVaultSshPolicy.parse(
        '{"v":1,"approval":"always","use":"everything","allowForwarded":"yes","order":1.5,"hosts":"x"}',
      );
      expect(result.malformed, isFalse);
      expect(result.policy.approval, SshApprovalMode.inherit);
      expect(result.policy.use, SshKeyUse.both);
      expect(result.policy.allowForwarded, isFalse);
      expect(result.policy.order, 0);
      expect(result.policy.hosts, isEmpty);
    });

    test('non-string hosts are dropped', () {
      final result = KeeVaultSshPolicy.parse('{"v":1,"hosts":["a",2,null,"b"]}');
      expect(result.policy.hosts, ['a', 'b']);
    });
  });

  group('toJson', () {
    test('writes the version and every known key, then unknown keys', () {
      const policy = KeeVaultSshPolicy(
        approval: SshApprovalMode.ask,
        use: SshKeyUse.auth,
        order: 2,
        hosts: ['h'],
        unknownKeys: {'zeta': true},
      );
      expect(
        policy.toJson(),
        '{"v":1,"approval":"ask","use":"auth","allowForwarded":false,"allowOther":false,"order":2,'
        '"hosts":["h"],"zeta":true}',
      );
    });

    test('round trips through parse', () {
      const policy = KeeVaultSshPolicy(
        approval: SshApprovalMode.remember,
        use: SshKeyUse.sign,
        allowOther: true,
        order: -3,
        hosts: ['x', 'y'],
        unknownKeys: {'k': 'v'},
      );
      final result = KeeVaultSshPolicy.parse(policy.toJson());
      expect(result.malformed, isFalse);
      expect(result.policy, policy);
      expect(result.policy.hashCode, policy.hashCode);
    });
  });

  group('encodeIfChanged', () {
    test('absent and default gives nothing to write', () {
      expect(KeeVaultSshPolicy.defaults.encodeIfChanged(null), isNull);
      expect(KeeVaultSshPolicy.defaults.encodeIfChanged(''), isNull);
    });

    test('absent and not default gives the JSON', () {
      const policy = KeeVaultSshPolicy(order: 1);
      expect(policy.encodeIfChanged(null), policy.toJson());
    });

    test('the same policy in a differently ordered JSON is not a change', () {
      const policy = KeeVaultSshPolicy(unknownKeys: {'a': 1, 'b': 2});
      expect(policy.encodeIfChanged('{"b":2,"v":1,"a":1}'), isNull);
    });

    test('a changed policy gives the JSON', () {
      const policy = KeeVaultSshPolicy(approval: SshApprovalMode.ask);
      expect(policy.encodeIfChanged(KeeVaultSshPolicy.defaults.toJson()), policy.toJson());
    });

    test('a malformed stored value is always replaced, even by the defaults', () {
      expect(KeeVaultSshPolicy.defaults.encodeIfChanged('{not json'), KeeVaultSshPolicy.defaults.toJson());
    });
  });
}
