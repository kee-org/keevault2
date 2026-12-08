import 'package:kdbx/kdbx.dart';
import 'package:xml/xml.dart';

/// The KDBX XML of [entry] (including its history), as KeePass writes it in an unencrypted XML export: protected values
/// are in plain text and marked `ProtectInMemory`. The result therefore contains secrets.
///
/// This is the entry as it is in the vault, so changes still being made in the entry editor are not included.
String entryToXmlString(KdbxEntry entry) {
  // kdbx's toXml marks the entry object (not the file, which still knows it needs saving) as clean, the same as a save
  // does. The only effect on an entry with unsaved changes is an extra history item at its next change.
  final element = entry.toXml();
  for (final value in element.findAllElements('Value')) {
    final protected = KdbxFile.protectedValueForNode(value);
    if (protected == null) continue;
    value.removeAttribute('Protected');
    value.setAttribute('ProtectInMemory', 'True');
    value.innerText = protected.getText();
  }
  return element.toXmlString(
    pretty: true,
    preserveWhitespace: (node) => node is XmlElement && node.name.local == 'Value',
  );
}
