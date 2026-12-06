import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_text_encoding.dart';
import 'package:xml/xml.dart';

const _fixtures = 'test/ssh_agent/fixtures/keeagent';

Uint8List _fixture(String name) => Uint8List.fromList(File('$_fixtures/$name').readAsBytesSync());

Uint8List _utf16(String text) => KeeAgentTextEncoding.encodeUtf16LeNoBom(text);

/// A UTF-16LE document with the given body, in KeeAgent's declaration and namespaces.
Uint8List _document(String body) => _utf16(
  '<?xml version="1.0" encoding="utf-16"?>'
  '<EntrySettings xmlns:xsd="http://www.w3.org/2001/XMLSchema" '
  'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">$body</EntrySettings>',
);

String _text(Uint8List bytes) => KeeAgentTextEncoding.decode(bytes).text;

void main() {
  group('defaults', () {
    test('match KeeAgent EntrySettings() constructor', () {
      const settings = KeeAgentSettings();
      expect(settings.allowUseOfSshKey, isFalse);
      expect(settings.addAtDatabaseOpen, isTrue);
      expect(settings.removeAtDatabaseClose, isTrue);
      expect(settings.useConfirmConstraintWhenAdding, isFalse);
      expect(settings.useLifetimeConstraintWhenAdding, isFalse);
      expect(settings.lifetimeConstraintDuration, 600);
      expect(settings.useDestinationConstraintWhenAdding, isFalse);
      expect(settings.destinationConstraints, isEmpty);
      expect(settings.location.selectedType, isNull);
      expect(settings.location.attachmentName, '');
      expect(settings.location.saveAttachmentToTempFile, isFalse);
      expect(settings.location.fileName, '');
    });

    test('a missing element takes the default, not the KeePassXC default', () {
      // KeePassXC 2.8 defaults AddAtDatabaseOpen and RemoveAtDatabaseClose to false; KeeAgent to true.
      final settings = KeeAgentSettings.fromBytes(_fixture('minimal_utf16le.bin'));
      expect(settings.allowUseOfSshKey, isTrue);
      expect(settings.addAtDatabaseOpen, isTrue);
      expect(settings.removeAtDatabaseClose, isTrue);
      expect(settings.lifetimeConstraintDuration, 600);
      expect(settings.location.selectedType, isNull);
    });

    test('the minimal document equals the explicit model', () {
      expect(
        KeeAgentSettings.fromBytes(_fixture('minimal_utf16le.bin')),
        const KeeAgentSettings(allowUseOfSshKey: true),
      );
    });
  });

  group('reading', () {
    test('KeeAgent UTF-16LE with destination constraints and an unknown element', () {
      final settings = KeeAgentSettings.fromBytes(_fixture('keeagent_utf16le_constraints.bin'));

      expect(settings.sourceEncoding, KeeAgentEncoding.utf16LeNoBom);
      expect(settings.allowUseOfSshKey, isTrue);
      expect(settings.removeAtDatabaseClose, isFalse);
      expect(settings.useConfirmConstraintWhenAdding, isTrue);
      expect(settings.lifetimeConstraintDuration, 3600);
      expect(settings.useDestinationConstraintWhenAdding, isTrue);

      expect(settings.destinationConstraints, hasLength(1));
      final constraint = settings.destinationConstraints.single;
      expect(constraint.fromHost, 'bastion.example.com');
      expect(constraint.fromHostKeys.single.hostKey, startsWith('ssh-ed25519 '));
      expect(constraint.fromHostKeys.single.isCA, isFalse);
      expect(constraint.toUser, 'deploy');
      expect(constraint.toHost, 'app.example.com');
      expect(constraint.toHostKeys.single.isCA, isTrue);

      expect(settings.location.selectedType, KeeAgentLocationType.attachment);
      expect(settings.location.attachmentName, 'id_ed25519');
      expect(settings.location.fileName, '');

      // The Note element is inside Location, so it is kept by the location, not the root.
      expect(settings.unknownElements, isEmpty);
      expect(settings.location.unknownElements, hasLength(1));
      final note = settings.location.unknownElements.single;
      expect(note.after, 'FileName');
      expect(note.element.innerText, 'Kept by Kee Vault \u{1F600}');
    });

    test('KeePassXC 2.7 style UTF-16LE with a BOM and 0.11-era fields', () {
      final settings = KeeAgentSettings.fromBytes(_fixture('keepassxc27_utf16le_bom.bin'));
      expect(settings.sourceEncoding, KeeAgentEncoding.utf16LeBom);
      expect(settings.location.selectedType, KeeAgentLocationType.attachment);
      expect(settings.location.attachmentName, 'github_rsa');
      expect(settings.destinationConstraints, isEmpty);
      expect(settings.unknownElements, isEmpty);
    });

    test('KeePassXC 2.8 style UTF-8 with explicit false defaults', () {
      final settings = KeeAgentSettings.fromBytes(_fixture('keepassxc28_utf8.xml'));
      expect(settings.sourceEncoding, KeeAgentEncoding.utf8);
      expect(settings.addAtDatabaseOpen, isFalse);
      expect(settings.removeAtDatabaseClose, isFalse);
      expect(settings.location.attachmentName, 'work_ecdsa');
    });

    test('xsi:nil is treated as missing, and unknown elements are kept where they were', () {
      final settings = KeeAgentSettings.fromBytes(_fixture('nil_unknown_utf8_bom.xml'));
      expect(settings.sourceEncoding, KeeAgentEncoding.utf8Bom);
      expect(settings.lifetimeConstraintDuration, 600);
      expect(settings.location.selectedType, isNull);
      expect(settings.location.attachmentName, '');
      expect(settings.location.fileName, r'%USERPROFILE%\.ssh\id_rsa');
      expect(settings.destinationConstraints.single.fromHost, isNull);
      expect(settings.destinationConstraints.single.toUser, 'ops');

      // Vendor came before the first known element; Extra came after Location. Hint is inside a constraint's wrapper,
      // so it is kept by that constraint, not here.
      final unknown = settings.unknownElements.map((e) => (e.within, e.after, e.element.name.local)).toList();
      expect(unknown, [(null, null, 'Vendor'), (null, 'Location', 'Extra')]);
      expect(settings.destinationConstraints.single.toHostKeys.single.hostKey, 'ssh-rsa AAAAB3NzaFixtureRsa');
      expect(settings.destinationConstraints.single.unknownElements.single.within, 'ToHostKeys');
    });

    test('element order does not matter', () {
      final reordered = _document(
        '<Location><FileName /><SaveAttachmentToTempFile>false</SaveAttachmentToTempFile>'
        '<AttachmentName>k</AttachmentName><SelectedType>attachment</SelectedType></Location>'
        '<AllowUseOfSshKey>true</AllowUseOfSshKey>',
      );
      final expected = KeeAgentSettings(
        allowUseOfSshKey: true,
        location: const KeeAgentLocation(selectedType: KeeAgentLocationType.attachment, attachmentName: 'k'),
      );
      expect(KeeAgentSettings.fromBytes(reordered), expected);
    });

    test('a boolean may be written as 1 and 0', () {
      final settings = KeeAgentSettings.fromBytes(
        _document('<AllowUseOfSshKey>1</AllowUseOfSshKey><RemoveAtDatabaseClose>0</RemoveAtDatabaseClose>'),
      );
      expect(settings.allowUseOfSshKey, isTrue);
      expect(settings.removeAtDatabaseClose, isFalse);
    });
  });

  group('reading refuses', () {
    void expectRefused(String name) {
      expect(() => KeeAgentSettings.fromBytes(_fixture(name)), throwsA(isA<KeeAgentFormatException>()), reason: name);
    }

    test('truncated XML', () => expectRefused('malformed_truncated_utf16le.bin'));
    test('an odd number of UTF-16 bytes', () => expectRefused('malformed_odd_length.bin'));
    test('a non-boolean value', () => expectRefused('malformed_bad_boolean_utf8.xml'));
    test('a root element other than EntrySettings', () => expectRefused('malformed_wrong_root.xml'));
    test('a DOCTYPE, which could carry entity expansion', () => expectRefused('malformed_doctype.xml'));

    test('an unknown SelectedType', () {
      expect(
        () => KeeAgentSettings.fromBytes(_document('<Location><SelectedType>cloud</SelectedType></Location>')),
        throwsA(isA<KeeAgentFormatException>()),
      );
    });

    test('a duplicate known element', () {
      expect(
        () => KeeAgentSettings.fromBytes(_document('<AllowUseOfSshKey>true</AllowUseOfSshKey><AllowUseOfSshKey/>')),
        throwsA(isA<KeeAgentFormatException>()),
      );
    });

    test('a lifetime outside the uint range', () {
      expect(
        () => KeeAgentSettings.fromBytes(
          _document('<LifetimeConstraintDuration>4294967296</LifetimeConstraintDuration>'),
        ),
        throwsA(isA<KeeAgentFormatException>()),
      );
      expect(
        () => KeeAgentSettings.fromBytes(_document('<LifetimeConstraintDuration>-1</LifetimeConstraintDuration>')),
        throwsA(isA<KeeAgentFormatException>()),
      );
    });

    test('empty input and anything too large', () {
      expect(() => KeeAgentSettings.fromBytes(Uint8List(0)), throwsA(isA<KeeAgentFormatException>()));
      expect(
        () => KeeAgentSettings.fromBytes(Uint8List(keeAgentMaxSettingsBytes + 1)),
        throwsA(isA<KeeAgentFormatException>()),
      );
    });
  });

  group('writing', () {
    test('writes UTF-16LE with no BOM and KeeAgent\'s declaration and namespaces', () {
      final bytes = const KeeAgentSettings(allowUseOfSshKey: true).toBytes();
      expect(bytes.sublist(0, 4), [0x3C, 0x00, 0x3F, 0x00], reason: 'no BOM, starts with "<?"');
      final text = _text(bytes);
      expect(text, startsWith('<?xml version="1.0" encoding="utf-16"?><EntrySettings'));
      expect(text, contains('xmlns:xsd="http://www.w3.org/2001/XMLSchema"'));
      expect(text, contains('xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"'));
    });

    test('writes every known element explicitly, with KeeAgent\'s names', () {
      final text = _text(const KeeAgentSettings().toBytes());
      for (final name in [
        'AllowUseOfSshKey',
        'AddAtDatabaseOpen',
        'RemoveAtDatabaseClose',
        'UseConfirmConstraintWhenAdding',
        'UseLifetimeConstraintWhenAdding',
        'LifetimeConstraintDuration',
        'UseDestinationConstraintWhenAdding',
        'DestinationConstraints',
        'Location',
      ]) {
        expect(text, contains('<$name'), reason: name);
      }
      expect(text, contains('<LifetimeConstraintDuration>600</LifetimeConstraintDuration>'));
      expect(text, contains('<SelectedType xsi:nil="true"/>'));
      expect(text, contains('<DestinationConstraints/>'));
    });

    test('writes a constraint with KeeAgent\'s Constraint and KeySpec names, and xsi:nil for null strings', () {
      const settings = KeeAgentSettings(
        useDestinationConstraintWhenAdding: true,
        destinationConstraints: [
          KeeAgentDestinationConstraint(
            fromHost: 'a',
            fromHostKeys: [KeeAgentHostKey(hostKey: 'k1', isCA: true)],
          ),
        ],
      );
      final text = _text(settings.toBytes());
      expect(
        text,
        contains(
          '<DestinationConstraints><Constraint><FromHost>a</FromHost>'
          '<FromHostKeys><KeySpec><HostKey>k1</HostKey><IsCA>true</IsCA></KeySpec></FromHostKeys>'
          '<ToUser xsi:nil="true"/><ToHost xsi:nil="true"/><ToHostKeys/>'
          '</Constraint></DestinationConstraints>',
        ),
      );
    });

    test('a value that cannot be stored is refused rather than truncated', () {
      expect(
        () => const KeeAgentSettings(lifetimeConstraintDuration: 0xFFFFFFFF + 1).toBytes(),
        throwsA(isA<RangeError>()),
      );
    });

    test('the output reads back equal, including constraints, location and unknown elements', () {
      final original = KeeAgentSettings.fromBytes(_fixture('keeagent_utf16le_constraints.bin'));
      final again = KeeAgentSettings.fromBytes(original.toBytes());
      expect(again, original);
      expect(again.hashCode, original.hashCode);
      expect(again.sourceEncoding, KeeAgentEncoding.utf16LeNoBom);
    });

    test('the nil document with unknown elements round trips, keeping each unknown element in place', () {
      final original = KeeAgentSettings.fromBytes(_fixture('nil_unknown_utf8_bom.xml'));
      final text = _text(original.toBytes());
      expect(text, contains('<Vendor>unknown root element</Vendor><AllowUseOfSshKey>'));
      expect(text, contains('<Location>'));
      expect(text.indexOf('<Extra>'), greaterThan(text.indexOf('</Location>')));
      expect(text, contains('<ToHostKeys><KeySpec>'));
      expect(text, contains('<Hint>kept inside the array</Hint></ToHostKeys>'));
      expect(KeeAgentSettings.fromBytes(original.toBytes()), original);
    });

    test('an unknown element that uses a prefix declared on the root keeps its declaration', () {
      final bytes = _utf16(
        '<?xml version="1.0" encoding="utf-16"?>'
        '<EntrySettings xmlns:xsd="http://www.w3.org/2001/XMLSchema" '
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:x="urn:example:x">'
        '<AllowUseOfSshKey>true</AllowUseOfSshKey><x:Custom xsi:nil="true">1</x:Custom></EntrySettings>',
      );
      final original = KeeAgentSettings.fromBytes(bytes);
      final text = _text(original.toBytes());
      expect(text, contains('<x:Custom '));
      expect(text, contains('xmlns:x="urn:example:x"'));
      final again = KeeAgentSettings.fromBytes(original.toBytes());
      expect(again, original);
      expect(again.unknownElements.single.element.name.qualified, 'x:Custom');
    });

    test('a KeePassXC document that drops constraints still reads back as the same content', () {
      final original = KeeAgentSettings.fromBytes(_fixture('keepassxc28_utf8.xml'));
      expect(KeeAgentSettings.fromBytes(original.toBytes()), original);
    });
  });

  group('encodeIfChanged', () {
    test('returns null when the stored bytes already hold the same content, in any encoding', () {
      final settings = KeeAgentSettings.fromBytes(_fixture('keepassxc28_utf8.xml'));
      expect(settings.encodeIfChanged(_fixture('keepassxc28_utf8.xml')), isNull);

      // The same content written in UTF-16 with the KeeAgent declaration is equal too.
      expect(settings.encodeIfChanged(settings.toBytes()), isNull);
    });

    test('returns the new bytes when the content differs', () {
      final stored = _fixture('keepassxc28_utf8.xml');
      final changed = const KeeAgentSettings(allowUseOfSshKey: true).encodeIfChanged(stored);
      expect(changed, isNotNull);
      expect(KeeAgentSettings.fromBytes(changed!), const KeeAgentSettings(allowUseOfSshKey: true));
    });

    test('returns the bytes when there is no stored value, or it cannot be read', () {
      const settings = KeeAgentSettings(allowUseOfSshKey: true);
      expect(settings.encodeIfChanged(null), isNotNull);
      expect(settings.encodeIfChanged(_fixture('malformed_truncated_utf16le.bin')), isNotNull);
    });

    test('a semantic difference in an unknown element counts as a change', () {
      final stored = _document('<AllowUseOfSshKey>true</AllowUseOfSshKey><Vendor>one</Vendor>');
      final same = KeeAgentSettings.fromBytes(
        _document('<AllowUseOfSshKey>true</AllowUseOfSshKey><Vendor>one</Vendor>'),
      );
      final other = KeeAgentSettings.fromBytes(
        _document('<AllowUseOfSshKey>true</AllowUseOfSshKey><Vendor>two</Vendor>'),
      );
      expect(same.encodeIfChanged(stored), isNull);
      expect(other.encodeIfChanged(stored), isNotNull);
    });

    test('a document with unknown elements written again reads back equal and does not churn', () {
      final original = KeeAgentSettings.fromBytes(_fixture('nil_unknown_utf8_bom.xml'));
      final written = original.toBytes();
      expect(original.encodeIfChanged(written), isNull);
    });
  });

  group('equality', () {
    test('ignores the source encoding', () {
      final utf8 = KeeAgentSettings.fromBytes(_fixture('keepassxc28_utf8.xml'));
      final utf16 = KeeAgentSettings.fromBytes(utf8.toBytes());
      expect(utf16.sourceEncoding, isNot(utf8.sourceEncoding));
      expect(utf16, utf8);
    });

    test('differs when a constraint differs', () {
      final a = KeeAgentSettings.fromBytes(_fixture('keeagent_utf16le_constraints.bin'));
      const b = KeeAgentSettings(
        allowUseOfSshKey: true,
        removeAtDatabaseClose: false,
        useConfirmConstraintWhenAdding: true,
        useLifetimeConstraintWhenAdding: true,
        lifetimeConstraintDuration: 3600,
        useDestinationConstraintWhenAdding: true,
      );
      expect(a == b, isFalse);
    });
  });
}
