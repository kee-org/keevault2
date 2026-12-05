/// What a generated benchmark vault contains. Every vault of a shape is the same, byte for byte apart from the random
/// salts and IVs of each save, so results from different runs and platforms can be compared.
class VaultShape {
  const VaultShape({
    required this.name,
    required this.entries,
    this.groups = 10,
    this.historyPerEntry = 0,
    this.customFieldsPerEntry = 0,
    this.notesLength = 0,
    this.attachmentEvery = 0,
    this.attachmentBytes = 0,
    this.tagsPerEntry = 0,
    this.description = '',
  });

  final String name;

  /// Entries outside the recycle bin, spread evenly over [groups]
  final int entries;
  final int groups;

  /// Old versions kept for each entry (KeePass keeps up to 10 by default)
  final int historyPerEntry;

  /// Extra string fields per entry, every other one protected
  final int customFieldsPerEntry;

  /// Average length of each entry's notes, in characters
  final int notesLength;

  /// Every nth entry has an attachment (0 for none)
  final int attachmentEvery;
  final int attachmentBytes;
  final int tagsPerEntry;
  final String description;

  /// Presets that stand for real vaults. Kee Vault's server refuses vaults over 10 MB, which `huge` approaches.
  static const presets = <String, VaultShape>{
    'small': VaultShape(name: 'small', entries: 50, groups: 5, notesLength: 40, description: 'A new user'),
    'typical': VaultShape(
      name: 'typical',
      entries: 400,
      groups: 25,
      historyPerEntry: 3,
      customFieldsPerEntry: 1,
      notesLength: 80,
      tagsPerEntry: 1,
      description: 'A few years of use',
    ),
    'large': VaultShape(
      name: 'large',
      entries: 3000,
      groups: 120,
      historyPerEntry: 5,
      customFieldsPerEntry: 2,
      notesLength: 200,
      attachmentEvery: 100,
      attachmentBytes: 20 * 1024,
      tagsPerEntry: 2,
      description: 'A heavy user or a small team',
    ),
    'huge': VaultShape(
      name: 'huge',
      entries: 10000,
      groups: 300,
      historyPerEntry: 5,
      customFieldsPerEntry: 3,
      notesLength: 300,
      attachmentEvery: 100,
      attachmentBytes: 20 * 1024,
      tagsPerEntry: 2,
      description: 'Near the 10 MB server limit',
    ),
  };

  /// A preset name, or a custom shape such as `entries=5000,groups=200,history=10,fields=2,notes=100,attachEvery=20,attachBytes=10000,tags=1`
  /// (a custom shape can be named with `name=...`; unnamed ones are named after their values).
  static VaultShape parse(String spec) {
    final preset = presets[spec.trim()];
    if (preset != null) return preset;
    final values = <String, String>{};
    for (final part in spec.split(',')) {
      final pair = part.split('=');
      if (pair.length != 2) throw FormatException('Not a preset (${presets.keys.join(', ')}) or key=value list', spec);
      values[pair[0].trim()] = pair[1].trim();
    }
    int value(String key, int fallback) => int.tryParse(values[key] ?? '') ?? fallback;
    return VaultShape(
      name: values['name'] ?? spec.replaceAll(',', ' '),
      entries: value('entries', 100),
      groups: value('groups', 10),
      historyPerEntry: value('history', 0),
      customFieldsPerEntry: value('fields', 0),
      notesLength: value('notes', 0),
      attachmentEvery: value('attachEvery', 0),
      attachmentBytes: value('attachBytes', 0),
      tagsPerEntry: value('tags', 0),
      description: 'custom',
    );
  }

  Map<String, Object> toJson() => {
    'name': name,
    'entries': entries,
    'groups': groups,
    'history': historyPerEntry,
    'fields': customFieldsPerEntry,
    'notes': notesLength,
    'attachEvery': attachmentEvery,
    'attachBytes': attachmentBytes,
    'tags': tagsPerEntry,
  };
}
