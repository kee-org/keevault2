import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:base32/base32.dart';
import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/passkeys/kpex_fields.dart';
import 'package:keevault/kprpc/passkeys/passkey_removal.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';
import 'package:keevault/ssh_agent/keeagent/ssh_key_entry.dart';
import 'package:keevault/urls.dart';

import '../colors.dart';
import '../extension_methods.dart';
import '../otpauth.dart';
import '../predefined_icons.dart';
import 'field.dart';

/// The Kee browser field that KeePassRPC gives an entry with no config for [valuePath] ('UserName' or 'Password'),
/// with a new uuid. Without these fields the Kee browser addon cannot fill the entry.
Field defaultBrowserField(String valuePath) {
  final field = BrowserEntrySettings.defaultFor(MatchAccuracy.Domain).fields
      ?.firstWhereOrNull((f) => f.valuePath == valuePath);
  if (field == null) {
    throw StateError('No default browser field for $valuePath');
  }
  return field;
}

/// The UserName and Password browser fields to edit. A config with at least one of them is used as stored, so a
/// missing one stays missing (KeePassRPC stores only the fields the Kee addon sent, so a password-only form has no
/// UserName). A config with neither (none at all, or broken data) gets both defaults.
({Field? userName, Field? password}) _browserFieldsFor(BrowserEntrySettings settings) {
  Field? stored(String valuePath) => settings.fields?.firstWhereOrNull((field) => field.valuePath == valuePath);
  final userName = stored('UserName');
  final password = stored('Password');
  if (userName != null || password != null) return (userName: userName, password: password);
  return (userName: defaultBrowserField('UserName'), password: defaultBrowserField('Password'));
}

class EntryListItemViewModel {
  EntryListItemViewModel(this.entry)
    : label = entry.label,
      labelComparable = entry.label.toLowerCase(),
      groupNames = _createGroupNames(entry.parent),
      color = entry.color;

  final KdbxEntry entry;
  KeeVaultURL? _keeVaultUrl;

  String? get website => _url?.publicSuffixUrl.sourceUrl.toString();
  String? get domain => _url?.domain;
  KeeVaultURL? get _url => _keeVaultUrl ??= urls.parse(entry.getString(KdbxKeyCommon.URL)?.getText().trim());
  final String label;
  final String labelComparable;
  final List<String> groupNames;
  final EntryColor? color;

  //TODO:f Look for KeeFormField text items if no username exists
  String get usernameCustom => entry.getString(KdbxKeyCommon.USER_NAME)?.getText().trim() ?? '';
  dynamic get username => usernameCustom;

  static List<String> _createGroupNames(KdbxGroup group) =>
      group.breadcrumbs.map((e) => e.name.get()).nonNulls.toList();

  Widget getIcon(double size, bool isDark) {
    return entry.customIcon != null
        ? Image.memory(entry.customIcon!.data, width: size, height: size, fit: BoxFit.contain)
        : Icon(
            PredefinedIcons.iconFor(entry.icon.get()!),
            color: isDark ? entryColorsContrast[color] : entryColors[color],
            size: size,
          );
  }
}

class EntryViewModel {
  KdbxCustomIcon? customIcon;
  KdbxIcon icon;
  KdbxUuid? uuid;
  List<FieldViewModel> _fields;
  List<FieldViewModel> get fields => _fields;
  BrowserEntrySettings browserSettings;
  String label;
  EntryColor? color;
  List<Tag> tags;
  DateTime createdTime;
  DateTime modifiedTime;
  List<String> androidPackageNames;
  List<MapEntry<KdbxKey, KdbxBinary>> binaryMapEntries;

  /// KDBX `Times/Expires`: whether the entry expires at all. False means it never expires.
  bool expires;

  /// KDBX `Times/ExpiryTime`, always UTC. Only meaningful when [expires] is true, but kept when it is false.
  DateTime? expiryTime;

  EntryViewModel(
    this.customIcon,
    this.icon,
    this.uuid,
    this._fields,
    this.label,
    this.color,
    this.browserSettings,
    this.tags,
    this.createdTime,
    this.modifiedTime,
    this.androidPackageNames,
    this.binaryMapEntries, {
    this.expires = false,
    this.expiryTime,
  });

  factory EntryViewModel.fromKdbxEntry(KdbxEntry entry) {
    return _kdbxEntryToViewModel(entry);
  }

  static EntryViewModel _kdbxEntryToViewModel(KdbxEntry entry) {
    final label = entry.label;
    final icon = entry.icon.get()!;
    final customIcon = entry.customIcon;
    final color = entry.color;
    final uuid = entry.uuid;
    BrowserEntrySettings settings = entry.browserSettings.copyWith();
    final tags = (entry.tags.get() ?? []).map((t) => Tag(t, true)).toList();
    final created = entry.times.creationTime.get() ?? DateTime.now();
    final modified = entry.times.lastModificationTime.get() ?? created;
    final androidPackageNames = entry.androidPackageNames;
    final binaryMapEntries = entry.binaryEntries.toList();
    final expires = entry.times.expires.get() ?? false;
    final expiryTime = entry.times.expiryTime.get()?.toUtc();

    final browserFields = _browserFieldsFor(settings);
    final userBrowserField = browserFields.userName;
    final passBrowserField = browserFields.password;

    final fields = entry.stringEntries
        .where((me) => !['KPRPC JSON', 'TOTP Seed', 'TOTP Settings', 'OTPAuth'].contains(me.key.key))
        // Passkey strings are shown in the passkey section (or not at all), never as custom fields
        .where((me) => !isPasskeyStringName(me.key.key))
        .map((me) {
          if (me.key == KdbxKeyCommon.USER_NAME) {
            return FieldViewModel.fromCustomAndBrowser(me.key, me.value ?? PlainValue(''), userBrowserField);
          } else if (me.key == KdbxKeyCommon.PASSWORD) {
            return FieldViewModel.fromCustomAndBrowser(
              me.key,
              me.value ?? ProtectedValue.fromString(''),
              passBrowserField,
            );
          } else {
            // Any other Kdbx string field does not have any browser config
            // (at least until we add first class support for OTPs)
            return FieldViewModel.fromCustomAndBrowser(me.key, me.value ?? PlainValue(''), null);
          }
        })
        .where((vm) => vm.localisedCommonName.isNotEmpty)
        .toList();

    for (var key in [
      KdbxKeyCommon.TITLE,
      KdbxKeyCommon.USER_NAME,
      KdbxKeyCommon.PASSWORD,
      KdbxKeyCommon.URL,
      KdbxKeyCommon.NOTES,
    ]) {
      if (fields.none((f) => f.key == key)) {
        final browserField = key == KdbxKeyCommon.USER_NAME
            ? userBrowserField
            : key == KdbxKeyCommon.PASSWORD
            ? passBrowserField
            : null;
        // A password starts protected, as the ones read from the vault are: the field keeps the type of its value, so a
        // plain empty value would make the password typed into it unprotected when the entry is saved.
        final empty = key == KdbxKeyCommon.PASSWORD ? ProtectedValue.fromString('') : PlainValue('');
        fields.add(FieldViewModel.fromCustomAndBrowser(key, empty, browserField));
      }
    }

    // If we don't find our OTP config, we can fallback to some formats from other kdbx generators
    if (!entry.stringEntries.any((s) => s.key == KdbxKeyCommon.OTP)) {
      String? otp;
      final otpAuthCompat1 = entry.stringEntries.firstWhereOrNull((s) => s.key.key == 'TOTP Seed')?.value;
      if (otpAuthCompat1 != null) {
        final otpAuthCompat1Settings = entry.stringEntries.firstWhereOrNull((s) => s.key.key == 'TOTP Settings')?.value;
        otp = _normaliseTOTP(otpAuthCompat1.getText(), otpAuthCompat1Settings?.getText());
      } else {
        final otpAuthCompat2 = entry.stringEntries.firstWhereOrNull((s) => s.key.key == 'OTPAuth')?.value;
        otp = _normaliseTOTP(otpAuthCompat2?.getText(), null);
      }
      if (otp != null) {
        fields.add(FieldViewModel.fromCustomAndBrowser(KdbxKeyCommon.OTP, ProtectedValue.fromString(otp), null));
      }
    }

    // We know there are no field key duplicates so far because we've only read from
    // the kdbx Strings dictionary. Now we read from custom JSON field configuration
    // we may hit some duplication, although hopefully only when reading in data
    // from older versions of Kee Vault or other KDBX generators.
    // Since we can't see a situation where there are duplicates within the JSON
    // settings field list, we can keep the deduplication algorithm simple.
    fields.addAll(
      settings.fields
              ?.where((field) => field.valuePath != 'UserName' && field.valuePath != 'Password')
              .map((field) {
                if (fields.any((f) => f.fieldKey == field.name)) {
                  l.w('Duplicated field key found: ${field.name}. Will force deduplication.');
                  field = field.copyWith(
                    name: '${field.name} - deduplicated at ${DateTime.now().millisecondsSinceEpoch}',
                  );
                }
                return FieldViewModel.fromCustomAndBrowser(null, null, field);
              })
              .where((vm) => vm.localisedCommonName.isNotEmpty) ??
          [],
    );

    final fixedSortIndexes = [
      KdbxKeyCommon.TITLE,
      KdbxKeyCommon.USER_NAME,
      KdbxKeyCommon.PASSWORD,
      KdbxKeyCommon.OTP,
      KdbxKeyCommon.URL,
      KdbxKeyCommon.NOTES,
    ];
    fields.sort((a, b) {
      final aIndex = a.key == null ? -1 : fixedSortIndexes.indexOf(a.key!);
      final bIndex = b.key == null ? -1 : fixedSortIndexes.indexOf(b.key!);
      if (aIndex == bIndex) {
        if (aIndex == -1) {
          // Custom fields are sorted alphabetically by name
          return (a.name ?? '').compareTo(b.name ?? '');
        }
      } else {
        // Custom fields always come after standard fields
        if (aIndex == -1) {
          return 1;
        } else if (bIndex == -1) {
          return -1;
        } else {
          return aIndex.compareTo(bIndex);
        }
      }
      return 0;
    });

    if (entry.isHistoryEntry) {
      return EntryViewModel(
        customIcon,
        icon,
        uuid,
        fields,
        label,
        color,
        settings,
        tags,
        created,
        modified,
        androidPackageNames,
        binaryMapEntries,
        expires: expires,
        expiryTime: expiryTime,
      );
    } else {
      return EditEntryViewModel(
        customIcon,
        icon,
        uuid,
        fields,
        false,
        entry.parent,
        label,
        color,
        settings,
        tags,
        created,
        modified,
        androidPackageNames,
        binaryMapEntries,
        entry.history.map((he) => _kdbxEntryToViewModel(he)).toList(),
        expires: expires,
        expiryTime: expiryTime,
        ssh: SshEntryDraft.read(entry),
        passkey: PasskeySummary.read(entry),
      );
    }
  }

  Widget getIcon(double size, bool isDark) {
    return customIcon != null
        ? Image.memory(customIcon!.data, width: size, height: size, fit: BoxFit.contain)
        : Icon(
            PredefinedIcons.iconFor(icon),
            color: isDark ? entryColorsContrast[color] : entryColors[color],
            size: size,
          );
  }

  static String? _addBase32Padding(String? base32data) {
    if (base32data == null) {
      return null;
    }
    final padding = (8 - (base32data.length % 8)) % 8;
    if (padding == 0) {
      return base32data;
    }
    return base32data + ('=' * padding);
  }

  static String? _normaliseTOTP(String? value, String? settings) {
    if (value == null) return null;
    if (value.contains('key=')) {
      // KeeOTP format:key={base32Key}&size=12&step=33&type=Totp&counter=3
      final data = Uri.splitQueryString(value);
      try {
        return OtpAuth(
          secret: base32.decode(_addBase32Padding(data['key'])!),
          period: data['step']?.toInt() ?? OtpAuth.DEFAULT_PERIOD,
          digits: data['size']?.toInt() ?? OtpAuth.DEFAULT_DIGITS,
        ).toUri().toString();
      } on FormatException catch (e, stackTrace) {
        l.d('Error parsing data while normalising OTP value', error: e, stackTrace: stackTrace);
        rethrow;
      }
    }
    // assume base32 encoded secret, with more settings stored in a second field.
    try {
      final binarySecret = base32.decode(value.replaceAll(' ', ''));
      final settingsOptions = (settings?.isEmpty ?? true) ? <String>[] : settings!.split(';');
      return OtpAuth(
        secret: binarySecret,
        period: settingsOptions.optGet(0)?.toInt() ?? OtpAuth.DEFAULT_PERIOD,
        digits: settingsOptions.optGet(1)?.toInt() ?? OtpAuth.DEFAULT_DIGITS,
      ).toUri().toString();
    } on FormatException catch (e, stackTrace) {
      // ignore format exception from base32 decoding.
      l.w('Error decoding base32 secret', error: e, stackTrace: stackTrace);
      return null;
    } catch (e, stackTrace) {
      l.w('Error while parsing OTP format', error: e, stackTrace: stackTrace);
      throw FormatException('Error parsing Tray OTP Format $e');
    }
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is EntryViewModel &&
        other.icon == icon &&
        other.color == color &&
        other.customIcon == customIcon &&
        other.label == label &&
        other.browserSettings == browserSettings &&
        other.uuid == uuid &&
        other.createdTime == createdTime &&
        other.modifiedTime == modifiedTime &&
        other.expires == expires &&
        other.expiryTime == expiryTime &&
        const ListEquality().equals(other._fields, _fields) &&
        const ListEquality().equals(other.tags, tags) &&
        const ListEquality().equals(other.androidPackageNames, androidPackageNames) &&
        const ListEquality().equals(other.binaryMapEntries, binaryMapEntries);
  }

  @override
  int get hashCode =>
      icon.hashCode ^
      color.hashCode ^
      customIcon.hashCode ^
      label.hashCode ^
      browserSettings.hashCode ^
      uuid.hashCode ^
      createdTime.hashCode ^
      modifiedTime.hashCode ^
      expires.hashCode ^
      expiryTime.hashCode ^
      const ListEquality().hash(_fields) ^
      const ListEquality().hash(tags) ^
      const ListEquality().hash(androidPackageNames) ^
      const ListEquality().hash(binaryMapEntries);

  EntryViewModel copyWith({
    KdbxUuid? uuid,
    List<FieldViewModel>? fields,
    String? label,
    EntryColor? color,
    BrowserEntrySettings? browserSettings,
    List<Tag>? tags,
    DateTime? createdTime,
    DateTime? modifiedTime,
    List<String>? androidPackageNames,
    List<MapEntry<KdbxKey, KdbxBinary>>? binaryMapEntries,
  }) {
    return EntryViewModel(
      customIcon,
      icon,
      uuid ?? this.uuid,
      fields ?? _fields,
      label ?? this.label,
      color ?? this.color,
      browserSettings ?? this.browserSettings,
      tags ?? this.tags,
      createdTime ?? this.createdTime,
      modifiedTime ?? this.modifiedTime,
      androidPackageNames ?? this.androidPackageNames,
      binaryMapEntries ?? this.binaryMapEntries,
      expires: expires,
      expiryTime: expiryTime,
    );
  }
}

/// True for the KeePassXC passkey strings (`KPEX_PASSKEY*`, including the private key, and KeePassXC's
/// `KPXC_PASSKEY_USERNAME`) and for the site-unknown marker (section 4, F6). They are owned by the passkey section, so the
/// custom field list, the editor and the search never show them, saving keeps them as they are, and "Remove passkey"
/// removes the KPEX strings.
bool isPasskeyStringName(String name) =>
    name.startsWith(KpexFields.prefix) || name == KpexFields.kpxcUserName || name == kPasskeySiteUnknownKey;

/// What the passkey section shows about an entry's passkey. Read-only and free of the private key: the private key is
/// never copied into this object.
class PasskeySummary {
  const PasskeySummary({required this.rpId, required this.userName, this.created, this.siteUnknown = false});

  /// The relying party ID, or null when the entry has no `KPEX_PASSKEY_RELYING_PARTY`.
  final String? rpId;

  /// The username the passkey signs in with (KeePassXC precedence, see [KpexFields.readUserName]). Empty if none.
  final String userName;

  /// The entry's creation time, which is when Kee stored the passkey. Null if the entry has none.
  final DateTime? created;

  /// True when the site said this passkey no longer exists (the site-unknown marker, section 4 F6). The passkey is not
  /// offered for sign-in until the user restores it.
  final bool siteUnknown;

  /// Null when the entry holds no `KPEX_PASSKEY*` string.
  static PasskeySummary? read(KdbxEntry entry) {
    if (!KpexFields.hasPasskey(entry)) return null;
    return PasskeySummary(
      rpId: KpexFields.readRelyingParty(entry),
      userName: KpexFields.readUserName(entry),
      created: entry.times.creationTime.get()?.toLocal(),
      siteUnknown: isPasskeySiteUnknown(entry),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PasskeySummary &&
      other.rpId == rpId &&
      other.userName == userName &&
      other.created == created &&
      other.siteUnknown == siteUnknown;

  @override
  int get hashCode => Object.hash(rpId, userName, created, siteUnknown);
}

/// The SSH key state of an entry while it is being edited (the section in `lib/widgets/ssh_agent/`). Nothing reaches the
/// entry until commit, and then only what changed is written: the KeeAgent settings when [settingsChanged] is set, and
/// the Kee Vault policy when [policyChanged] is set. Both writers also compare with what is stored (plan D2 and D3).
class SshEntryDraft {
  const SshEntryDraft({
    this.settings,
    this.settingsUnreadable = false,
    this.policy = KeeVaultSshPolicy.defaults,
    this.policyMalformed = false,
    this.settingsChanged = false,
    this.policyChanged = false,
  });

  /// The `KeeAgent.settings` of the entry, as edited. Null when the entry has none, or when the stored one cannot be read
  /// (see [settingsUnreadable]).
  final KeeAgentSettings? settings;

  /// True when the entry has a `KeeAgent.settings` attachment that cannot be read.
  final bool settingsUnreadable;

  /// The Kee Vault policy, as edited (the defaults when none is stored).
  final KeeVaultSshPolicy policy;

  /// True when a stored policy could not be read and the defaults were used.
  final bool policyMalformed;

  final bool settingsChanged;
  final bool policyChanged;

  bool get changed => settingsChanged || policyChanged;

  SshEntryDraft withSettings(KeeAgentSettings value) => SshEntryDraft(
    settings: value,
    policy: policy,
    policyMalformed: policyMalformed,
    settingsChanged: true,
    policyChanged: policyChanged,
  );

  SshEntryDraft withPolicy(KeeVaultSshPolicy value) => SshEntryDraft(
    settings: settings,
    settingsUnreadable: settingsUnreadable,
    policy: value,
    policyMalformed: policyMalformed,
    settingsChanged: settingsChanged,
    policyChanged: true,
  );

  /// Reads the SSH state of a stored entry. Reading never changes the entry.
  static SshEntryDraft read(KdbxEntry entry) {
    final policyRead = KeeVaultSshPolicy.parse(entry.getCustomData(KeeVaultSshPolicy.customDataKey));
    final settingsBinary = entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName));
    KeeAgentSettings? settings;
    var unreadable = false;
    if (settingsBinary != null) {
      try {
        settings = KeeAgentSettings.fromBytes(settingsBinary.value);
      } on KeeAgentFormatException {
        unreadable = true;
      }
    }
    return SshEntryDraft(
      settings: settings,
      settingsUnreadable: unreadable,
      policy: policyRead.policy,
      policyMalformed: policyRead.malformed,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SshEntryDraft &&
      other.settings == settings &&
      other.settingsUnreadable == settingsUnreadable &&
      other.policy == policy &&
      other.policyMalformed == policyMalformed &&
      other.settingsChanged == settingsChanged &&
      other.policyChanged == policyChanged;

  @override
  int get hashCode =>
      Object.hash(settings, settingsUnreadable, policy, policyMalformed, settingsChanged, policyChanged);
}

class EditEntryViewModel extends EntryViewModel {
  final List<EntryViewModel> history;
  bool _isDirty = false;

  /// The SSH key state, written to the entry on commit when it has changed.
  final SshEntryDraft ssh;

  /// The passkey shown in the passkey section, or null when the entry has none (or it was removed in this edit).
  final PasskeySummary? passkey;

  /// True when "Remove passkey" was used in this edit. Commit then deletes every `KPEX_PASSKEY*` string. Without it,
  /// commit never touches those strings.
  final bool passkeyRemoved;

  /// True when "Restore" was used in this edit on a passkey the site said was unknown. Commit then deletes the
  /// site-unknown marker string.
  final bool passkeySiteMarkerRestored;

  bool get isDirty =>
      _isDirty || ssh.changed || passkeyRemoved || passkeySiteMarkerRestored || fields.any((f) => f.isDirty);
  KdbxGroup group;
  List<String> get groupNames => _createGroupNames(group);

  EditEntryViewModel(
    KdbxCustomIcon? customIcon,
    KdbxIcon icon,
    KdbxUuid? uuid,
    List<FieldViewModel> fields,
    this._isDirty,
    this.group,
    String label,
    EntryColor? color,
    BrowserEntrySettings browserSettings,
    List<Tag> tags,
    DateTime createdTime,
    DateTime modifiedTime,
    List<String> androidPackageNames,
    List<MapEntry<KdbxKey, KdbxBinary>> binaryMapEntries,
    this.history, {
    super.expires = false,
    super.expiryTime,
    this.ssh = const SshEntryDraft(),
    this.passkey,
    this.passkeyRemoved = false,
    this.passkeySiteMarkerRestored = false,
  }) : super(
         customIcon,
         icon,
         uuid,
         fields,
         label,
         color,
         browserSettings,
         tags,
         createdTime,
         modifiedTime,
         androidPackageNames,
         binaryMapEntries,
       );

  /// A new, empty entry for [group]. The username starts as the vault's default username (vault settings), if it has one.
  factory EditEntryViewModel.create(KdbxGroup group) {
    const label = '';
    const icon = KdbxIcon.Key;
    const customIcon = null;
    const color = null;
    const uuid = null;
    final BrowserEntrySettings settings = BrowserEntrySettings.defaultFor(
      group.file!.body.meta.browserSettings.defaultMatchAccuracy,
    );
    final browserFields = _browserFieldsFor(settings);
    final tags = <Tag>[];
    final created = DateTime.now();
    final modified = created;
    final androidPackageNames = <String>[];
    final defaultUserName = group.file!.body.meta.defaultUserName.get() ?? '';

    final fields = [
      FieldViewModel.fromCustomAndBrowser(KdbxKeyCommon.TITLE, PlainValue(''), null),
      FieldViewModel.fromCustomAndBrowser(KdbxKeyCommon.USER_NAME, PlainValue(defaultUserName), browserFields.userName),
      FieldViewModel.fromCustomAndBrowser(KdbxKeyCommon.PASSWORD, ProtectedValue(''), browserFields.password),
      FieldViewModel.fromCustomAndBrowser(KdbxKeyCommon.URL, PlainValue(''), null),
      FieldViewModel.fromCustomAndBrowser(KdbxKeyCommon.NOTES, PlainValue(''), null),
    ];

    return EditEntryViewModel(
      customIcon,
      icon,
      uuid,
      fields,
      true,
      group,
      label,
      color,
      settings,
      tags,
      created,
      modified,
      androidPackageNames,
      [],
      [],
    );
  }
  factory EditEntryViewModel.fromKdbxEntry(KdbxEntry entry) {
    final vm = EntryViewModel._kdbxEntryToViewModel(entry);
    if (vm is EditEntryViewModel) {
      return vm;
    }
    throw Exception("History KdbxEntries can't be edited.");
  }

  static List<String> _createGroupNames(KdbxGroup group) =>
      group.breadcrumbs.map((g) => g.name.get()).nonNulls.toList();

  /// [group] as it is in [file], which can be a newer copy of the vault that [group] came from. Falls back to
  /// [fallback], or the root group, when [file] no longer has it.
  KdbxGroup groupIn(KdbxFile file, {KdbxGroup? fallback}) {
    if (identical(group.file, file)) return group;
    return file.body.rootGroup.getAllGroups()[group.uuid.uuid] ?? fallback ?? file.body.rootGroup;
  }

  /// This entry, with its edits, attached to [file]: a newer copy of the vault that it was opened in (a save that
  /// merges in changes from another device continues with the merged copy). Its group, custom icon and attachments are
  /// replaced by the same ones in [file], and its history by that of [existing], the entry as it is in [file] (null for
  /// an entry that is not in the vault yet).
  EditEntryViewModel rebasedOnto(KdbxFile file, KdbxEntry? existing) {
    final icon = customIcon;
    return copyWith(
      group: groupIn(file, fallback: existing?.parent),
      binaryMapEntries: binaryMapEntries
          .map(
            (b) => existing?.binaryEntries.firstWhereOrNull((e) => e.key == b.key && e.value.valueEqual(b.value)) ?? b,
          )
          .toList(),
      history: existing == null ? history : EditEntryViewModel.fromKdbxEntry(existing).history,
    )..customIcon = icon == null ? null : file.body.meta.customIcons[icon.uuid] ?? icon;
  }

  void commit(KdbxEntry entry) {
    final Map<KdbxKey, StringValue> newFields = {};
    final List<Field> jsonFields = [];

    for (var f in fields) {
      // returns a tuple of a kdbxstring keyvalue and a string of JSON for potential addition to KPRPCJSON kdbxstring
      final newField = f.commit();
      if (newField.item1 != null) {
        newFields[newField.item1!.key] = newField.item1!.value;
      }
      if (newField.item2 != null) {
        jsonFields.add(newField.item2!);
      }
    }

    browserSettings.fields = jsonFields;
    entry.browserSettings = browserSettings;

    final browserSettingsKey = KdbxKey('KPRPC JSON');
    newFields.forEach((key, value) {
      entry.setString(key, value);
    });
    // The passkey strings are not in [fields], so they are kept as they are unless the passkey was removed in this edit.
    entry.stringEntries
        .where((e) => newFields[e.key] == null && e.key != browserSettingsKey && !isPasskeyStringName(e.key.key))
        .toList() // create a copy to avoid concurrent modifications
        .forEach((e) => entry.setString(e.key, null));

    // Never [group] itself if it belongs to another copy of the vault: the entry would be moved out of this one
    entry.file!.move(entry, groupIn(entry.file!, fallback: entry.parent));
    entry.icon.set(icon);
    entry.customIcon = customIcon;
    entry.color = color;
    entry.times.expires.set(expires);
    if (expiryTime != null) entry.times.expiryTime.set(expiryTime!.toUtc());
    entry.tags.set(tags.map((t) => t.name).toList());
    entry.file!.clearTagsCache();
    entry.androidPackageNames = androidPackageNames;

    // "Remove passkey" is the same change as RemovePasskey (marker, passkey strings, tag, method and history scrub), so
    // it runs last, after the tags and the browser settings above.
    if (passkeyRemoved) removePasskeyFromEntry(entry);
    if (passkeySiteMarkerRestored) entry.setString(KdbxKey(kPasskeySiteUnknownKey), null);

    // Attachments that are still in the list keep their KdbxBinary (and so their protection flag) and are not recreated.
    // A new one is created with the protection flag it was given when it was added.
    final oldBinaries = entry.binaryEntries;
    final newBinaries = binaryMapEntries
        .where((nb) => !oldBinaries.any((ob) => ob.key == nb.key && ob.value == nb.value))
        .toList();
    final removedBinaries = oldBinaries
        .where((ob) => !binaryMapEntries.any((nb) => nb.key == ob.key && nb.value == ob.value))
        .toList();
    for (var rb in removedBinaries) {
      entry.removeBinary(rb.key);
    }
    for (var nb in newBinaries) {
      entry.createBinary(isProtected: nb.value.isProtected, name: nb.key.key, bytes: nb.value.value);
    }

    // Only what the user changed in the SSH section is written, and each writer compares with the stored value first.
    if (ssh.settingsChanged && ssh.settings != null) {
      SshKeyEntryWriter.setSettings(entry, ssh.settings!);
    }
    if (ssh.policyChanged) {
      SshKeyEntryWriter.setPolicy(entry, ssh.policy);
    }
  }

  KdbxKey _uniqueBinaryName(String fileName) {
    final lastIndex = fileName.lastIndexOf('.');
    final baseName = lastIndex > -1 ? fileName.substring(0, lastIndex) : fileName;
    final ext = lastIndex > -1 ? fileName.substring(lastIndex + 1) : 'ext';
    for (var i = 0; i < 1000; i++) {
      final k = i == 0 ? KdbxKey(fileName) : KdbxKey('$baseName$i.$ext');
      if (!binaryMapEntries.any((b) => b.key == k)) {
        return k;
      }
    }
    throw StateError('Unable to find unique name for $fileName');
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is EditEntryViewModel &&
        super == other &&
        other._isDirty == _isDirty &&
        other.group == group &&
        other.ssh == ssh &&
        other.passkey == passkey &&
        other.passkeyRemoved == passkeyRemoved &&
        other.passkeySiteMarkerRestored == passkeySiteMarkerRestored &&
        ListEquality().equals(other.history, history);
  }

  @override
  int get hashCode =>
      super.hashCode ^
      _isDirty.hashCode ^
      group.hashCode ^
      ssh.hashCode ^
      passkey.hashCode ^
      passkeyRemoved.hashCode ^
      passkeySiteMarkerRestored.hashCode ^
      ListEquality().hash(history);

  @override
  EditEntryViewModel copyWith({
    KdbxUuid? uuid,
    List<FieldViewModel>? fields,
    bool? isDirty,
    KdbxGroup? group,
    String? label,
    EntryColor? color,
    BrowserEntrySettings? browserSettings,
    List<Tag>? tags,
    DateTime? createdTime,
    DateTime? modifiedTime,
    List<String>? androidPackageNames,
    List<MapEntry<KdbxKey, KdbxBinary>>? binaryMapEntries,
    List<EntryViewModel>? history,
    bool? expires,
    DateTime? expiryTime,
    SshEntryDraft? ssh,
    PasskeySummary? passkey,
    bool clearPasskey = false,
    bool? passkeyRemoved,
    bool? passkeySiteMarkerRestored,
  }) {
    return EditEntryViewModel(
      customIcon,
      icon,
      uuid ?? this.uuid,
      fields ?? _fields,
      isDirty ?? _isDirty,
      group ?? this.group,
      label ?? this.label,
      color ?? this.color,
      browserSettings ?? this.browserSettings,
      tags ?? this.tags,
      createdTime ?? this.createdTime,
      modifiedTime ?? this.modifiedTime,
      androidPackageNames ?? this.androidPackageNames,
      binaryMapEntries ?? this.binaryMapEntries,
      history ?? this.history,
      expires: expires ?? this.expires,
      expiryTime: expiryTime ?? this.expiryTime,
      ssh: ssh ?? this.ssh,
      passkey: clearPasskey ? null : (passkey ?? this.passkey),
      passkeyRemoved: passkeyRemoved ?? this.passkeyRemoved,
      passkeySiteMarkerRestored: passkeySiteMarkerRestored ?? this.passkeySiteMarkerRestored,
    );
  }

  /// A new attachment for this entry, not yet stored. [isProtected] is kept when the entry is committed.
  MapEntry<KdbxKey, KdbxBinary> createBinaryForCopy({
    required String name,
    required Uint8List bytes,
    bool isProtected = false,
  }) {
    final key = _uniqueBinaryName(path.basename(name));
    final binary = KdbxBinary(isInline: false, isProtected: isProtected, value: bytes);
    return MapEntry(key, binary);
  }
}

class Tag {
  final String name;
  final String lowercase;
  final bool isStored;

  Tag(this.name, this.isStored) : lowercase = name.toLowerCase();
}
