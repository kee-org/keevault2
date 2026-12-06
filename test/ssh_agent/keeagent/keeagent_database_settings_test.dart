import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_database_settings.dart';

KdbxFile _file() => KdbxFormat().create(
  Credentials(ProtectedValue.fromString('pw')),
  'database settings test',
  header: KdbxHeader.createV3(),
);

void main() {
  test('the Meta custom data key is KeeAgent.Settings', () {
    expect(KeeAgentDatabaseSettings.metaKey, 'KeeAgent.Settings');
  });

  group('fromXml', () {
    test('null, blank and unreadable values give the defaults', () {
      for (final xml in [null, '', '  ', '<DatabaseSettings>', 'plain text']) {
        expect(KeeAgentDatabaseSettings.fromXml(xml).allowAutoLoadExpiredEntryKey, isFalse, reason: '$xml');
      }
    });

    test('a different root element gives the defaults', () {
      final settings = KeeAgentDatabaseSettings.fromXml(
        '<Settings><AllowAutoLoadExpiredEntryKey>true</AllowAutoLoadExpiredEntryKey></Settings>',
      );
      expect(settings.allowAutoLoadExpiredEntryKey, isFalse);
    });

    test('reads AllowAutoLoadExpiredEntryKey', () {
      expect(
        KeeAgentDatabaseSettings.fromXml(
          '<?xml version="1.0"?><DatabaseSettings><AllowAutoLoadExpiredEntryKey>true</AllowAutoLoadExpiredEntryKey>'
          '</DatabaseSettings>',
        ).allowAutoLoadExpiredEntryKey,
        isTrue,
      );
      expect(
        KeeAgentDatabaseSettings.fromXml(
          '<DatabaseSettings><AllowAutoLoadExpiredEntryKey>false</AllowAutoLoadExpiredEntryKey></DatabaseSettings>',
        ).allowAutoLoadExpiredEntryKey,
        isFalse,
      );
    });

    test('a missing element is false', () {
      expect(KeeAgentDatabaseSettings.fromXml('<DatabaseSettings/>').allowAutoLoadExpiredEntryKey, isFalse);
    });
  });

  test('read takes the value from the vault Meta custom data and writes nothing', () {
    final file = _file();
    file.body.meta.customData[KeeAgentDatabaseSettings.metaKey] = (
      value: '<DatabaseSettings><AllowAutoLoadExpiredEntryKey>true</AllowAutoLoadExpiredEntryKey></DatabaseSettings>',
      lastModified: null,
    );
    final before = file.body.meta.customData.entries.map((e) => e.key).toList();

    expect(KeeAgentDatabaseSettings.read(file).allowAutoLoadExpiredEntryKey, isTrue);
    expect(file.body.meta.customData.entries.map((e) => e.key).toList(), before);
  });

  test('read of a vault without the key gives the defaults', () {
    expect(KeeAgentDatabaseSettings.read(_file()).allowAutoLoadExpiredEntryKey, isFalse);
  });
}
