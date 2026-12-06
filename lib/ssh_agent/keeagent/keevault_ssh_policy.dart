// Kee Vault's own per-key SSH agent policy, kept as JSON in the entry custom data `KeeVault.SshAgent`.
//
// KeeAgent's XML has no place for these settings, and KeePassXC drops unknown XML elements when it saves an entry, so
// they live beside it. Format: {"v":1, "approval":"inherit|ask|remember", "use":"auth|sign|both",
// "allowForwarded":bool, "allowOther":bool, "order":int, "hosts":[...]}. Keys this version does not know are kept.
import 'dart:convert';

/// When the user is asked before this key is used.
enum SshApprovalMode {
  /// Use the vault-wide default (the "require confirmation for every key" setting, and the default approval mode).
  inherit('inherit'),

  /// Ask every time.
  ask('ask'),

  /// Ask once, then remember the approval for a while.
  remember('remember');

  const SshApprovalMode(this.jsonName);
  final String jsonName;
}

/// What the key may be used for.
enum SshKeyUse {
  /// SSH user authentication only.
  auth('auth'),

  /// SSHSIG signing only (git, `ssh-keygen -Y`).
  sign('sign'),

  /// Both.
  both('both');

  const SshKeyUse(this.jsonName);
  final String jsonName;
}

class KeeVaultSshPolicy {
  const KeeVaultSshPolicy({
    this.approval = SshApprovalMode.inherit,
    this.use = SshKeyUse.both,
    this.allowForwarded = false,
    this.allowOther = false,
    this.order = 0,
    this.hosts = const [],
    this.unknownKeys = const {},
  });

  /// The custom data key this is stored under.
  static const customDataKey = 'KeeVault.SshAgent';

  /// The only version this code reads and writes.
  static const version = 1;

  static const _knownKeys = {'v', 'approval', 'use', 'allowForwarded', 'allowOther', 'order', 'hosts'};

  static const KeeVaultSshPolicy defaults = KeeVaultSshPolicy();

  final SshApprovalMode approval;
  final SshKeyUse use;
  final bool allowForwarded;
  final bool allowOther;

  /// The offer order when several keys are loaded (lower first).
  final int order;

  /// Host names for generating `~/.ssh/config` snippets.
  final List<String> hosts;

  /// Keys this version does not know, kept as they were read.
  final Map<String, Object?> unknownKeys;

  /// Reads the stored JSON. Null or blank gives the defaults. Malformed JSON, a value that is not an object, or a version
  /// other than 1 gives the defaults and sets [malformed]. A field with an invalid value takes its default without
  /// setting [malformed].
  static ({KeeVaultSshPolicy policy, bool malformed}) parse(String? json) {
    if (json == null || json.trim().isEmpty) {
      return (policy: defaults, malformed: false);
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      return (policy: defaults, malformed: true);
    }
    if (decoded is! Map<String, Object?> || decoded['v'] != version) {
      return (policy: defaults, malformed: true);
    }
    final approvalName = decoded['approval'];
    final useName = decoded['use'];
    final hostsValue = decoded['hosts'];
    final order = decoded['order'];
    return (
      policy: KeeVaultSshPolicy(
        approval: _approvalFromJson(approvalName),
        use: _useFromJson(useName),
        allowForwarded: decoded['allowForwarded'] == true,
        allowOther: decoded['allowOther'] == true,
        order: order is int ? order : defaults.order,
        hosts: hostsValue is List
            ? [
                for (final host in hostsValue)
                  if (host is String) host,
              ]
            : const [],
        unknownKeys: {
          for (final entry in decoded.entries)
            if (!_knownKeys.contains(entry.key)) entry.key: entry.value,
        },
      ),
      malformed: false,
    );
  }

  /// The JSON to store.
  String toJson() {
    final map = <String, Object?>{
      'v': version,
      'approval': approval.jsonName,
      'use': use.jsonName,
      'allowForwarded': allowForwarded,
      'allowOther': allowOther,
      'order': order,
      'hosts': hosts,
      for (final entry in unknownKeys.entries)
        if (!_knownKeys.contains(entry.key)) entry.key: entry.value,
    };
    return jsonEncode(map);
  }

  /// The JSON to store, or null when [previousJson] already holds this policy. Absent or blank [previousJson] means the
  /// defaults, so this is null for the defaults too. A malformed previous value is always replaced.
  String? encodeIfChanged(String? previousJson) {
    if (previousJson == null || previousJson.trim().isEmpty) {
      return this == defaults ? null : toJson();
    }
    final previous = parse(previousJson);
    if (!previous.malformed && previous.policy == this) {
      return null;
    }
    return toJson();
  }

  @override
  bool operator ==(Object other) =>
      other is KeeVaultSshPolicy &&
      other.approval == approval &&
      other.use == use &&
      other.allowForwarded == allowForwarded &&
      other.allowOther == allowOther &&
      other.order == order &&
      _sameStrings(other.hosts, hosts) &&
      _canonicalJson(other.unknownKeys) == _canonicalJson(unknownKeys);

  @override
  int get hashCode =>
      Object.hash(approval, use, allowForwarded, allowOther, order, Object.hashAll(hosts), _canonicalJson(unknownKeys));
}

SshApprovalMode _approvalFromJson(Object? name) {
  for (final mode in SshApprovalMode.values) {
    if (mode.jsonName == name) {
      return mode;
    }
  }
  return KeeVaultSshPolicy.defaults.approval;
}

SshKeyUse _useFromJson(Object? name) {
  for (final use in SshKeyUse.values) {
    if (use.jsonName == name) {
      return use;
    }
  }
  return KeeVaultSshPolicy.defaults.use;
}

bool _sameStrings(List<String> a, List<String> b) {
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

/// JSON with object keys sorted at every level, so that equal values give equal strings.
String _canonicalJson(Object? value) => jsonEncode(_sortKeys(value));

Object? _sortKeys(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((key) => key.toString()).toList()..sort();
    return {for (final key in keys) key: _sortKeys(value[key])};
  }
  if (value is List) {
    return [for (final item in value) _sortKeys(item)];
  }
  return value;
}
