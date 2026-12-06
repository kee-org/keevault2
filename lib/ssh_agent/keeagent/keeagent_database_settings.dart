// KeeAgent's database-level setting: the Meta CustomData key `KeeAgent.Settings`, read only.
//
// Source: https://raw.githubusercontent.com/dlech/KeeAgent/master/KeeAgent/DatabaseSettings.cs (the XmlSerializer type
// has one property, AllowAutoLoadExpiredEntryKey, so the root element is DatabaseSettings). The other KeeAgent options
// live in the KeePass installation, not in the database. Kee Vault never writes this key.
import 'package:kdbx/kdbx.dart';
import 'package:xml/xml.dart';

class KeeAgentDatabaseSettings {
  const KeeAgentDatabaseSettings({this.allowAutoLoadExpiredEntryKey = false});

  /// The Meta CustomData key.
  static const metaKey = 'KeeAgent.Settings';

  /// When true, KeeAgent loads keys from expired entries when the database opens.
  final bool allowAutoLoadExpiredEntryKey;

  /// Reads the setting from the vault's Meta custom data. A missing or unreadable value gives the defaults, as KeeAgent
  /// does. Nothing is written.
  static KeeAgentDatabaseSettings read(KdbxFile file) => fromXml(file.body.meta.customData[metaKey]?.value);

  /// Reads the XML text of the setting. Null, malformed or differently rooted XML gives the defaults.
  static KeeAgentDatabaseSettings fromXml(String? xml) {
    if (xml == null || xml.trim().isEmpty) {
      return const KeeAgentDatabaseSettings();
    }
    final XmlDocument document;
    try {
      document = XmlDocument.parse(xml);
    } on XmlException {
      return const KeeAgentDatabaseSettings();
    }
    final root = document.rootElement;
    if (root.name.prefix != null || root.name.local != 'DatabaseSettings') {
      return const KeeAgentDatabaseSettings();
    }
    for (final child in root.childElements) {
      if (child.name.prefix == null && child.name.local == 'AllowAutoLoadExpiredEntryKey') {
        switch (child.innerText.trim()) {
          case 'true':
          case '1':
            return const KeeAgentDatabaseSettings(allowAutoLoadExpiredEntryKey: true);
          default:
            return const KeeAgentDatabaseSettings();
        }
      }
    }
    return const KeeAgentDatabaseSettings();
  }

  @override
  bool operator ==(Object other) =>
      other is KeeAgentDatabaseSettings && other.allowAutoLoadExpiredEntryKey == allowAutoLoadExpiredEntryKey;

  @override
  int get hashCode => allowAutoLoadExpiredEntryKey.hashCode;
}
