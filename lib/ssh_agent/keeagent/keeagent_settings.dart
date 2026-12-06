// The KeeAgent.settings attachment: the model and a codec that reads and writes it.
//
// Sources, fetched for stage 1G of the SSH agent (the element names, nesting, namespaces and defaults come from these):
//   https://raw.githubusercontent.com/dlech/KeeAgent/master/KeeAgent/EntrySettings.cs
//     The XmlSerializer type. It has no XmlElement, XmlArray or XmlIgnore attributes, so every element is named after
//     its property. The wrapper elements are named after the arrays (DestinationConstraints, FromHostKeys, ToHostKeys),
//     and the items after their types: DestinationConstraint is [XmlType("Constraint")], KeySpec is not renamed.
//     Defaults are in the EntrySettings constructor and in LocationData's constructor. Null reference-type values
//     (the constraint strings) are written by XmlSerializer as xsi:nil="true".
//   https://raw.githubusercontent.com/dlech/KeeAgent/master/KeeAgent/ExtensionMethods.cs
//     The attachment name (KeeAgent.settings), Encoding.Unicode (UTF-16LE, no BOM) in both directions, and the
//     <name>-cert.pub, <name>.pub lookup order.
//   https://raw.githubusercontent.com/keepassxreboot/keepassxc/2.8.0/src/sshagent/KeeAgentSettings.cpp
//     The 0.11-era fields it reads, and the xmlns:xsd / xmlns:xsi declarations on the root. Its defaults differ from
//     KeeAgent's (false for AddAtDatabaseOpen and RemoveAtDatabaseClose, file for SelectedType) and are not used here.
//     It drops everything it does not read, which is why unknown elements are kept.
//   https://raw.githubusercontent.com/dlech/KeeAgent/master/KeeAgent/DatabaseSettings.cs
//     The Meta CustomData KeeAgent.Settings type (see keeagent_database_settings.dart).
//
// Reading is order independent. Missing elements take KeeAgent's defaults, xsi:nil is treated as missing, and any
// element this code does not know is kept (as a detached copy of the XML) and written back. Unknown children of an
// array wrapper are kept with the wrapper's name in `within`.
//
// Writing is always UTF-16LE with no BOM and KeeAgent's declaration, and every known element is written explicitly.
// `encodeIfChanged` returns null when the content is semantically equal to the previous value, so no binary is
// rewritten for no reason. Kee Vault's own policy is not in this file (see keevault_ssh_policy.dart).
import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'keeagent_text_encoding.dart';

export 'keeagent_text_encoding.dart' show KeeAgentEncoding, KeeAgentFormatException;

/// The binary attachment name that KeeAgent uses for the settings of an entry.
const keeAgentSettingsAttachmentName = 'KeeAgent.settings';

const _xsiNamespace = 'http://www.w3.org/2001/XMLSchema-instance';
const _xsdNamespace = 'http://www.w3.org/2001/XMLSchema';

/// Settings larger than this are refused before parsing. KeeAgent settings are normally a few hundred bytes.
const keeAgentMaxSettingsBytes = 1024 * 1024;

const _maxUint32 = 0xFFFFFFFF;

const _entryElementNames = {
  'AllowUseOfSshKey',
  'AddAtDatabaseOpen',
  'RemoveAtDatabaseClose',
  'UseConfirmConstraintWhenAdding',
  'UseLifetimeConstraintWhenAdding',
  'LifetimeConstraintDuration',
  'UseDestinationConstraintWhenAdding',
  'DestinationConstraints',
  'Location',
};

const _locationElementNames = {'SelectedType', 'AttachmentName', 'SaveAttachmentToTempFile', 'FileName'};

const _constraintElementNames = {'FromHost', 'FromHostKeys', 'ToUser', 'ToHost', 'ToHostKeys'};

const _hostKeyElementNames = {'HostKey', 'IsCA'};

/// Where a location points: a key stored in the entry (`attachment`) or in a file on disk (`file`).
enum KeeAgentLocationType {
  attachment('attachment'),
  file('file');

  const KeeAgentLocationType(this.xmlName);

  /// The text of `SelectedType` in the XML.
  final String xmlName;
}

/// An element this version does not understand. It is kept as XML and written back.
class KeeAgentUnknownElement {
  KeeAgentUnknownElement({required XmlElement element, this.after, this.within}) : element = _detachedCopy(element);

  /// A detached copy of the element, with the namespace declarations it uses from its ancestors.
  final XmlElement element;

  /// The name of the known sibling before this element, or null when it came before the first known sibling.
  final String? after;

  /// The name of the array wrapper that held this element, or null when it was a direct child.
  final String? within;

  String get _canonical => '${within ?? ''}\u0000${after ?? ''}\u0000${element.toXmlString()}';

  @override
  bool operator ==(Object other) => other is KeeAgentUnknownElement && other._canonical == _canonical;

  @override
  int get hashCode => _canonical.hashCode;
}

/// A copy of [original] that can be written on its own. A prefix used in the copy and declared on an ancestor (such as
/// the root's xmlns:xsi) is declared on the copy as well, so that the output stays well-formed.
XmlElement _detachedCopy(XmlElement original) {
  final copy = original.copy();

  final inScope = <String, String>{};
  XmlNode? ancestor = original.parent;
  while (ancestor is XmlElement) {
    for (final attribute in ancestor.attributes) {
      if (attribute.name.prefix == 'xmlns') {
        inScope.putIfAbsent(attribute.name.local, () => attribute.value);
      }
    }
    ancestor = ancestor.parent;
  }

  final used = <String>{};
  void visit(XmlElement element) {
    final elementPrefix = element.name.prefix;
    if (elementPrefix != null) {
      used.add(elementPrefix);
    }
    for (final attribute in element.attributes) {
      final attributePrefix = attribute.name.prefix;
      if (attributePrefix != null) {
        used.add(attributePrefix);
      }
    }
    element.childElements.forEach(visit);
  }

  visit(copy);
  for (final prefix in used) {
    if (prefix == 'xmlns' || prefix == 'xml') {
      continue;
    }
    final declaredHere = copy.attributes.any((a) => a.name.prefix == 'xmlns' && a.name.local == prefix);
    final uri = inScope[prefix];
    if (!declaredHere && uri != null) {
      copy.attributes.add(XmlAttribute(XmlName(prefix, 'xmlns'), uri));
    }
  }
  return copy;
}

/// One `KeySpec` in a constraint: a host key and whether it is a certificate authority.
class KeeAgentHostKey {
  const KeeAgentHostKey({this.hostKey = '', this.isCA = false, this.unknownElements = const []});

  /// The public key text as KeeAgent stores it (empty when unset).
  final String hostKey;

  /// Whether the key is a certificate authority key (`IsCA`).
  final bool isCA;

  final List<KeeAgentUnknownElement> unknownElements;

  @override
  bool operator ==(Object other) =>
      other is KeeAgentHostKey &&
      other.hostKey == hostKey &&
      other.isCA == isCA &&
      _unknownEquals(other.unknownElements, unknownElements);

  @override
  int get hashCode => Object.hash(hostKey, isCA, Object.hashAll(_sortedCanonical(unknownElements)));
}

/// One `Constraint`: when a key is used to hop from `from*` to `to*`, the destination must match.
///
/// The strings are nullable because KeeAgent's fields are null until set. Null is written as `xsi:nil="true"`.
class KeeAgentDestinationConstraint {
  const KeeAgentDestinationConstraint({
    this.fromHost,
    this.fromHostKeys = const [],
    this.toUser,
    this.toHost,
    this.toHostKeys = const [],
    this.unknownElements = const [],
  });

  final String? fromHost;
  final List<KeeAgentHostKey> fromHostKeys;
  final String? toUser;
  final String? toHost;
  final List<KeeAgentHostKey> toHostKeys;
  final List<KeeAgentUnknownElement> unknownElements;

  @override
  bool operator ==(Object other) =>
      other is KeeAgentDestinationConstraint &&
      other.fromHost == fromHost &&
      other.toUser == toUser &&
      other.toHost == toHost &&
      _listEquals(other.fromHostKeys, fromHostKeys) &&
      _listEquals(other.toHostKeys, toHostKeys) &&
      _unknownEquals(other.unknownElements, unknownElements);

  @override
  int get hashCode => Object.hash(
    fromHost,
    toUser,
    toHost,
    Object.hashAll(fromHostKeys),
    Object.hashAll(toHostKeys),
    Object.hashAll(_sortedCanonical(unknownElements)),
  );
}

/// The `Location` block. KeeAgent's default for `SelectedType` is null, which is not a valid location.
class KeeAgentLocation {
  const KeeAgentLocation({
    this.selectedType,
    this.attachmentName = '',
    this.saveAttachmentToTempFile = false,
    this.fileName = '',
    this.unknownElements = const [],
  });

  /// Null when the XML has no value (or xsi:nil).
  final KeeAgentLocationType? selectedType;

  /// The entry binary that holds the private key when [selectedType] is `attachment`.
  final String attachmentName;

  final bool saveAttachmentToTempFile;

  /// The key file path when [selectedType] is `file`. May contain environment variables.
  final String fileName;

  final List<KeeAgentUnknownElement> unknownElements;

  @override
  bool operator ==(Object other) =>
      other is KeeAgentLocation &&
      other.selectedType == selectedType &&
      other.attachmentName == attachmentName &&
      other.saveAttachmentToTempFile == saveAttachmentToTempFile &&
      other.fileName == fileName &&
      _unknownEquals(other.unknownElements, unknownElements);

  @override
  int get hashCode => Object.hash(
    selectedType,
    attachmentName,
    saveAttachmentToTempFile,
    fileName,
    Object.hashAll(_sortedCanonical(unknownElements)),
  );
}

/// The whole `EntrySettings` document. The defaults are KeeAgent's.
class KeeAgentSettings {
  const KeeAgentSettings({
    this.allowUseOfSshKey = false,
    this.addAtDatabaseOpen = true,
    this.removeAtDatabaseClose = true,
    this.useConfirmConstraintWhenAdding = false,
    this.useLifetimeConstraintWhenAdding = false,
    this.lifetimeConstraintDuration = 600,
    this.useDestinationConstraintWhenAdding = false,
    this.destinationConstraints = const [],
    this.location = const KeeAgentLocation(),
    this.unknownElements = const [],
    this.sourceEncoding = KeeAgentEncoding.utf16LeNoBom,
  });

  final bool allowUseOfSshKey;
  final bool addAtDatabaseOpen;
  final bool removeAtDatabaseClose;
  final bool useConfirmConstraintWhenAdding;
  final bool useLifetimeConstraintWhenAdding;

  /// Seconds, `uint` in KeeAgent (0 to 4294967295).
  final int lifetimeConstraintDuration;

  final bool useDestinationConstraintWhenAdding;
  final List<KeeAgentDestinationConstraint> destinationConstraints;
  final KeeAgentLocation location;

  /// Unknown direct children of `EntrySettings`, and unknown children of `DestinationConstraints` (with `within`).
  final List<KeeAgentUnknownElement> unknownElements;

  /// The encoding of the bytes this was read from. It does not take part in equality, and writing never uses it.
  final KeeAgentEncoding sourceEncoding;

  /// Reads a `KeeAgent.settings` value.
  ///
  /// Throws [KeeAgentFormatException] when the bytes are not a readable KeeAgent document. Nothing else is thrown.
  static KeeAgentSettings fromBytes(Uint8List bytes) {
    if (bytes.length > keeAgentMaxSettingsBytes) {
      throw const KeeAgentFormatException('settings are too large');
    }
    final decoded = KeeAgentTextEncoding.decode(bytes);
    final XmlDocument document;
    try {
      document = XmlDocument.parse(decoded.text);
    } on XmlException {
      throw const KeeAgentFormatException('settings are not well-formed XML');
    }
    if (document.doctypeElement != null) {
      throw const KeeAgentFormatException('settings must not contain a DOCTYPE');
    }
    final root = document.rootElement;
    if (root.name.prefix != null || root.name.local != 'EntrySettings') {
      throw const KeeAgentFormatException('root element is not EntrySettings');
    }
    return _readEntrySettings(root, decoded.encoding);
  }

  /// Writes this as UTF-16LE with no BOM, KeeAgent's declaration and namespaces, and every element written explicitly.
  Uint8List toBytes() => KeeAgentTextEncoding.encodeUtf16LeNoBom(_toXmlString());

  /// The bytes to store, or null when [previousBytes] already holds the same settings (compared semantically, so the
  /// encoding and the element order of the previous value do not matter). A null or unreadable [previousBytes] always
  /// gives the new bytes.
  Uint8List? encodeIfChanged(Uint8List? previousBytes) {
    if (previousBytes != null) {
      try {
        if (KeeAgentSettings.fromBytes(previousBytes) == this) {
          return null;
        }
      } on KeeAgentFormatException {
        // Unreadable: the new value replaces it.
      }
    }
    return toBytes();
  }

  @override
  bool operator ==(Object other) =>
      other is KeeAgentSettings &&
      other.allowUseOfSshKey == allowUseOfSshKey &&
      other.addAtDatabaseOpen == addAtDatabaseOpen &&
      other.removeAtDatabaseClose == removeAtDatabaseClose &&
      other.useConfirmConstraintWhenAdding == useConfirmConstraintWhenAdding &&
      other.useLifetimeConstraintWhenAdding == useLifetimeConstraintWhenAdding &&
      other.lifetimeConstraintDuration == lifetimeConstraintDuration &&
      other.useDestinationConstraintWhenAdding == useDestinationConstraintWhenAdding &&
      _listEquals(other.destinationConstraints, destinationConstraints) &&
      other.location == location &&
      _unknownEquals(other.unknownElements, unknownElements);

  @override
  int get hashCode => Object.hash(
    allowUseOfSshKey,
    addAtDatabaseOpen,
    removeAtDatabaseClose,
    useConfirmConstraintWhenAdding,
    useLifetimeConstraintWhenAdding,
    lifetimeConstraintDuration,
    useDestinationConstraintWhenAdding,
    Object.hashAll(destinationConstraints),
    location,
    Object.hashAll(_sortedCanonical(unknownElements)),
  );

  // ---- reading ----

  static KeeAgentSettings _readEntrySettings(XmlElement root, KeeAgentEncoding encoding) {
    final scope = _ChildScope.read(root, _entryElementNames);
    final known = scope.known;
    final unknown = [...scope.unknown];
    final constraintElements = _items(known['DestinationConstraints'], 'Constraint', unknown, 'DestinationConstraints');
    return KeeAgentSettings(
      allowUseOfSshKey: _bool(known['AllowUseOfSshKey'], 'AllowUseOfSshKey', false),
      addAtDatabaseOpen: _bool(known['AddAtDatabaseOpen'], 'AddAtDatabaseOpen', true),
      removeAtDatabaseClose: _bool(known['RemoveAtDatabaseClose'], 'RemoveAtDatabaseClose', true),
      useConfirmConstraintWhenAdding: _bool(
        known['UseConfirmConstraintWhenAdding'],
        'UseConfirmConstraintWhenAdding',
        false,
      ),
      useLifetimeConstraintWhenAdding: _bool(
        known['UseLifetimeConstraintWhenAdding'],
        'UseLifetimeConstraintWhenAdding',
        false,
      ),
      lifetimeConstraintDuration: _uint32(known['LifetimeConstraintDuration'], 'LifetimeConstraintDuration', 600),
      useDestinationConstraintWhenAdding: _bool(
        known['UseDestinationConstraintWhenAdding'],
        'UseDestinationConstraintWhenAdding',
        false,
      ),
      destinationConstraints: [for (final element in constraintElements) _readConstraint(element)],
      location: _readLocation(known['Location']),
      unknownElements: unknown,
      sourceEncoding: encoding,
    );
  }

  static KeeAgentLocation _readLocation(XmlElement? element) {
    if (element == null || _isNil(element)) {
      return const KeeAgentLocation();
    }
    final scope = _ChildScope.read(element, _locationElementNames);
    final known = scope.known;
    final selected = _text(known['SelectedType']);
    return KeeAgentLocation(
      selectedType: selected == null ? null : _locationType(selected.trim()),
      attachmentName: _text(known['AttachmentName']) ?? '',
      saveAttachmentToTempFile: _bool(known['SaveAttachmentToTempFile'], 'SaveAttachmentToTempFile', false),
      fileName: _text(known['FileName']) ?? '',
      unknownElements: scope.unknown,
    );
  }

  static KeeAgentDestinationConstraint _readConstraint(XmlElement element) {
    final scope = _ChildScope.read(element, _constraintElementNames);
    final known = scope.known;
    final unknown = [...scope.unknown];
    final fromKeys = _items(known['FromHostKeys'], 'KeySpec', unknown, 'FromHostKeys');
    final toKeys = _items(known['ToHostKeys'], 'KeySpec', unknown, 'ToHostKeys');
    return KeeAgentDestinationConstraint(
      fromHost: _text(known['FromHost']),
      fromHostKeys: [for (final key in fromKeys) _readHostKey(key)],
      toUser: _text(known['ToUser']),
      toHost: _text(known['ToHost']),
      toHostKeys: [for (final key in toKeys) _readHostKey(key)],
      unknownElements: unknown,
    );
  }

  static KeeAgentHostKey _readHostKey(XmlElement element) {
    final scope = _ChildScope.read(element, _hostKeyElementNames);
    final known = scope.known;
    return KeeAgentHostKey(
      hostKey: _text(known['HostKey']) ?? '',
      isCA: _bool(known['IsCA'], 'IsCA', false),
      unknownElements: scope.unknown,
    );
  }

  /// The items of an array wrapper. Unknown children of the wrapper are added to [sink] with `within` set.
  static List<XmlElement> _items(
    XmlElement? wrapper,
    String itemName,
    List<KeeAgentUnknownElement> sink,
    String wrapperName,
  ) {
    if (wrapper == null || _isNil(wrapper)) {
      return const [];
    }
    final items = <XmlElement>[];
    for (final child in wrapper.childElements) {
      if (child.name.prefix == null && child.name.local == itemName) {
        items.add(child);
      } else {
        sink.add(KeeAgentUnknownElement(element: child, within: wrapperName));
      }
    }
    return items;
  }

  static KeeAgentLocationType _locationType(String text) {
    for (final type in KeeAgentLocationType.values) {
      if (type.xmlName == text) {
        return type;
      }
    }
    throw const KeeAgentFormatException('SelectedType is neither attachment nor file');
  }

  static bool _isNil(XmlElement element) => element.attributes.any(
    (attribute) =>
        attribute.name.local == 'nil' &&
        (attribute.name.namespaceUri == _xsiNamespace || attribute.name.prefix == 'xsi') &&
        attribute.value.trim() == 'true',
  );

  /// The text of a known element, or null when it is missing or xsi:nil.
  static String? _text(XmlElement? element) {
    if (element == null || _isNil(element)) {
      return null;
    }
    return element.innerText;
  }

  static bool _bool(XmlElement? element, String name, bool fallback) {
    final text = _text(element);
    if (text == null) {
      return fallback;
    }
    switch (text.trim()) {
      case 'true':
      case '1':
        return true;
      case 'false':
      case '0':
        return false;
    }
    throw KeeAgentFormatException('$name is not a boolean');
  }

  static int _uint32(XmlElement? element, String name, int fallback) {
    final text = _text(element);
    if (text == null) {
      return fallback;
    }
    final value = int.tryParse(text.trim());
    if (value == null || value < 0 || value > _maxUint32) {
      throw KeeAgentFormatException('$name is not an unsigned 32-bit integer');
    }
    return value;
  }

  // ---- writing ----

  String _toXmlString() {
    final root = XmlElement(
      XmlName('EntrySettings'),
      [XmlAttribute(XmlName('xsd', 'xmlns'), _xsdNamespace), XmlAttribute(XmlName('xsi', 'xmlns'), _xsiNamespace)],
      _block([
        ('AllowUseOfSshKey', () => _boolElement('AllowUseOfSshKey', allowUseOfSshKey)),
        ('AddAtDatabaseOpen', () => _boolElement('AddAtDatabaseOpen', addAtDatabaseOpen)),
        ('RemoveAtDatabaseClose', () => _boolElement('RemoveAtDatabaseClose', removeAtDatabaseClose)),
        (
          'UseConfirmConstraintWhenAdding',
          () => _boolElement('UseConfirmConstraintWhenAdding', useConfirmConstraintWhenAdding),
        ),
        (
          'UseLifetimeConstraintWhenAdding',
          () => _boolElement('UseLifetimeConstraintWhenAdding', useLifetimeConstraintWhenAdding),
        ),
        ('LifetimeConstraintDuration', () => _uint32Element('LifetimeConstraintDuration', lifetimeConstraintDuration)),
        (
          'UseDestinationConstraintWhenAdding',
          () => _boolElement('UseDestinationConstraintWhenAdding', useDestinationConstraintWhenAdding),
        ),
        (
          'DestinationConstraints',
          () => _wrapper('DestinationConstraints', [
            for (final constraint in destinationConstraints) _constraintElement(constraint),
          ], unknownElements),
        ),
        ('Location', () => _locationElement(location)),
      ], unknownElements),
    );
    return '<?xml version="1.0" encoding="utf-16"?>${root.toXmlString()}';
  }

  static XmlElement _constraintElement(KeeAgentDestinationConstraint constraint) => XmlElement(
    XmlName('Constraint'),
    [],
    _block([
      ('FromHost', () => _nullableTextElement('FromHost', constraint.fromHost)),
      (
        'FromHostKeys',
        () => _wrapper('FromHostKeys', [
          for (final key in constraint.fromHostKeys) _hostKeyElement(key),
        ], constraint.unknownElements),
      ),
      ('ToUser', () => _nullableTextElement('ToUser', constraint.toUser)),
      ('ToHost', () => _nullableTextElement('ToHost', constraint.toHost)),
      (
        'ToHostKeys',
        () => _wrapper('ToHostKeys', [
          for (final key in constraint.toHostKeys) _hostKeyElement(key),
        ], constraint.unknownElements),
      ),
    ], constraint.unknownElements),
  );

  static XmlElement _hostKeyElement(KeeAgentHostKey key) => XmlElement(
    XmlName('KeySpec'),
    [],
    _block([
      ('HostKey', () => _textElement('HostKey', key.hostKey)),
      ('IsCA', () => _boolElement('IsCA', key.isCA)),
    ], key.unknownElements),
  );

  static XmlElement _locationElement(KeeAgentLocation location) => XmlElement(
    XmlName('Location'),
    [],
    _block([
      ('SelectedType', () => _selectedTypeElement(location.selectedType)),
      ('AttachmentName', () => _textElement('AttachmentName', location.attachmentName)),
      ('SaveAttachmentToTempFile', () => _boolElement('SaveAttachmentToTempFile', location.saveAttachmentToTempFile)),
      ('FileName', () => _textElement('FileName', location.fileName)),
    ], location.unknownElements),
  );

  /// Builds the children of an element in KeeAgent's order. Unknown elements that came directly after a known sibling
  /// go right after it, and those that came before the first one go first.
  static List<XmlNode> _block(List<(String, XmlNode Function())> slots, List<KeeAgentUnknownElement> unknown) {
    final out = <XmlNode>[];
    void addUnknownAfter(String? name) {
      for (final item in unknown) {
        if (item.within == null && item.after == name) {
          out.add(item.element.copy());
        }
      }
    }

    addUnknownAfter(null);
    for (final (name, build) in slots) {
      out.add(build());
      addUnknownAfter(name);
    }
    return out;
  }

  /// An array wrapper: the items, then the unknown children that were inside this wrapper.
  static XmlElement _wrapper(String name, List<XmlElement> items, List<KeeAgentUnknownElement> unknown) =>
      XmlElement(XmlName(name), [], [
        ...items,
        for (final item in unknown)
          if (item.within == name) item.element.copy(),
      ]);

  static XmlElement _boolElement(String name, bool value) =>
      XmlElement(XmlName(name), [], [XmlText(value ? 'true' : 'false')]);

  static XmlElement _uint32Element(String name, int value) {
    if (value < 0 || value > _maxUint32) {
      throw RangeError.range(value, 0, _maxUint32, name);
    }
    return XmlElement(XmlName(name), [], [XmlText(value.toString())]);
  }

  static XmlElement _textElement(String name, String value) =>
      XmlElement(XmlName(name), [], value.isEmpty ? const [] : [XmlText(value)]);

  static XmlElement _nullableTextElement(String name, String? value) =>
      value == null ? _nilElement(name) : _textElement(name, value);

  static XmlElement _selectedTypeElement(KeeAgentLocationType? type) =>
      type == null ? _nilElement('SelectedType') : _textElement('SelectedType', type.xmlName);

  static XmlElement _nilElement(String name) =>
      XmlElement(XmlName(name), [XmlAttribute(XmlName('nil', 'xsi'), 'true')]);
}

/// The direct child elements of one element, split into known ones (by name) and unknown ones.
class _ChildScope {
  _ChildScope._(this.known, this.unknown);

  final Map<String, XmlElement> known;
  final List<KeeAgentUnknownElement> unknown;

  static _ChildScope read(XmlElement parent, Set<String> knownNames) {
    final known = <String, XmlElement>{};
    final unknown = <KeeAgentUnknownElement>[];
    String? last;
    for (final child in parent.childElements) {
      final name = child.name.prefix == null ? child.name.local : child.name.qualified;
      if (knownNames.contains(name)) {
        if (known.containsKey(name)) {
          throw KeeAgentFormatException('$name appears more than once');
        }
        known[name] = child;
        last = name;
      } else {
        unknown.add(KeeAgentUnknownElement(element: child, after: last));
      }
    }
    return _ChildScope._(known, unknown);
  }
}

// Equality. Unknown elements are compared as a multiset of canonical strings: their order within the list depends on
// the document's order, which the writer does not keep across different anchors.

List<String> _sortedCanonical(List<KeeAgentUnknownElement> items) =>
    [for (final item in items) item._canonical]..sort();

bool _unknownEquals(List<KeeAgentUnknownElement> a, List<KeeAgentUnknownElement> b) {
  if (identical(a, b)) {
    return true;
  }
  final left = _sortedCanonical(a);
  final right = _sortedCanonical(b);
  if (left.length != right.length) {
    return false;
  }
  for (var i = 0; i < left.length; i++) {
    if (left[i] != right[i]) {
      return false;
    }
  }
  return true;
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) {
    return true;
  }
  if (a.length != b.length) {
    return false;
  }
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) {
      return false;
    }
  }
  return true;
}
