import 'dart:typed_data';

import 'package:bloc/bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/autofill_save_draft.dart';
import 'package:keevault/extension_methods.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/model/entry.dart';
import 'package:keevault/model/field.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';

import '../colors.dart';
part 'entry_state.dart';

class EntryCubit extends Cubit<EntryState> {
  EntryCubit() : super(EntryInitial());

  /// See [EntryLoaded.generation]
  int _generation = 0;

  void _emitLoaded(EditEntryViewModel entry) => emit(EntryLoaded(entry, _generation));

  /// Shows [entry] as it now is in the vault, with new editor widgets (see [EntryLoaded.generation])
  void _reload(KdbxEntry entry) {
    _generation++;
    _emitLoaded(EditEntryViewModel.fromKdbxEntry(entry));
  }

  /// Keeps the entry being edited attached to [file], the vault that is open now. A save that merged in changes from
  /// another device continues with the merged copy of the vault, and the editor still refers to objects (its group,
  /// attachments, custom icon) in the copy before: committed there, the entry would be moved out of the vault.
  ///
  /// An entry without changes is loaded again, so it shows what the merge brought (committing what it showed before
  /// would undo that). One with changes keeps them, now attached to [file]. An entry in a different vault, or one with
  /// no changes that the merge deleted, is closed.
  void followVault(KdbxFile file) {
    final s = state;
    if (s is! EntryLoaded) return;
    final editing = s.entry;
    final before = editing.group.file;
    if (identical(before, file)) return;
    if (before == null || before.body.rootGroup.uuid != file.body.rootGroup.uuid) {
      l.w('The open entry belongs to another vault, so it is closed');
      clear();
      return;
    }
    final uuid = editing.uuid;
    final existing = uuid == null ? null : file.body.rootGroup.getAllEntries()[uuid.uuid];
    if (uuid != null && existing == null) {
      // Deleted on another device. Its changes would be lost when it is closed anyway, as they are when the editor
      // of an entry that is no longer in the vault closes.
      l.w('The open entry is no longer in the vault, so it is closed');
      clear();
      return;
    }
    if (existing != null && !editing.isDirty) {
      _reload(existing);
      return;
    }
    _emitLoaded(editing.rebasedOnto(file, existing));
  }

  void startEditing(KdbxEntry entry, {bool startDirty = false}) {
    l.t('EntryCubit.startEditing');
    final newEntry = EditEntryViewModel.fromKdbxEntry(entry).let((it) => startDirty ? it.copyWith(isDirty: true) : it);
    _emitLoaded(newEntry);
  }

  void endEditing(KdbxEntry? entry) {
    l.t('EntryCubit.endEditing');
    if (entry != null) {
      (state as EntryLoaded).entry.commit(entry);
    }
    emit(EntryInitial());
  }

  /// Forgets the entry being edited, and any changes to it, whatever state it is in. For when the vault it belongs to
  /// is closed: nothing from one unlocked vault may be shown in, or committed to, the next.
  void clear() {
    if (state is EntryInitial) return;
    l.t('EntryCubit.clear');
    emit(EntryInitial());
  }

  void startCreating(KdbxFile file) {
    _emitLoaded(EditEntryViewModel.create(file.body.rootGroup));
  }

  /// Like [startCreating] but with the values that Android supplied when asking us to save a password. Nothing is added
  /// to the vault until [endCreating] is called with a file.
  void startCreatingFromAutofill(KdbxFile file, AutofillSaveDraft draft) {
    final vm = EditEntryViewModel.create(file.body.rootGroup);
    final values = <KdbxKey, StringValue>{
      KdbxKeyCommon.TITLE: PlainValue(draft.title),
      // Only a username Android captured replaces the vault's default username that a new entry starts with
      if (draft.username.isNotEmpty) KdbxKeyCommon.USER_NAME: PlainValue(draft.username),
      KdbxKeyCommon.PASSWORD: draft.password,
      if (draft.url != null) KdbxKeyCommon.URL: PlainValue(draft.url!),
    };
    _emitLoaded(
      vm.copyWith(
        fields: vm.fields.map((f) => values.containsKey(f.key) ? f.copyWith(value: values[f.key]) : f).toList(),
        androidPackageNames: [if (draft.androidPackageName != null) draft.androidPackageName!],
        // The user has not agreed to anything yet so there is always something to confirm
        isDirty: true,
      ),
    );
  }

  /// Adds the entry being created to [file] (or discards it if [file] is null). Returns the new entry, if there is one.
  KdbxEntry? endCreating(KdbxFile? file) {
    KdbxEntry? entry;
    if (file != null) {
      final vmEntry = (state as EntryLoaded).entry;
      final group = vmEntry.groupIn(file);
      entry = KdbxEntry.create(file, group);
      group.addEntry(entry);
      vmEntry.commit(entry);
    }
    emit(EntryInitial());
    return entry;
  }

  void revertToHistoryEntry(KdbxEntry entry, int historyIndex) {
    entry.revertToHistoryEntry(historyIndex);
    entry.file!.clearTagsCache();
    _reload(entry);
  }

  void removeHistoryEntry(KdbxEntry entry, int historyIndex) {
    throw Exception(
      "Not implemented. Because of the challenge of synchronising adjustments to the list of history items, we can't support targetted history deletion at the moment.",
    );
  }

  void update({
    KdbxUuid? uuid,
    bool isDirty = true,
    KdbxGroup? group,
    String? label,
    EntryColor? color,
    BrowserEntrySettings? browserSettings,
    List<Tag>? tags,
    List<String>? androidPackageNames,
  }) {
    final entry = (state as EntryLoaded).entry;
    final updated = entry.copyWith(
      color: color,
      group: group,
      isDirty: isDirty,
      label: label,
      browserSettings: browserSettings,
      uuid: uuid,
      tags: tags,
      androidPackageNames: androidPackageNames,
    );
    _emitLoaded(updated);
  }

  void updateGroupByUUID({required String uuid}) {
    final entry = (state as EntryLoaded).entry;
    try {
      final newGroup = entry.group.file!.findGroupByUuid(KdbxUuid(uuid));
      _emitLoaded(entry.copyWith(group: newGroup, isDirty: true));
    } on StateError {
      l.w('Selected group was deleted before user selected it');
    }
  }

  void changeIcon(KdbxIcon? standard, KdbxCustomIcon? custom) {
    final entry = (state as EntryLoaded).entry;
    final updated = entry.copyWith(isDirty: true);
    if (standard != null) updated.icon = standard;
    updated.customIcon = custom;
    _emitLoaded(updated);
  }

  void addField(FieldViewModel field) {
    if (field.fieldKey == null) {
      throw Exception('Invalid field parameter supplied to addField.');
    }
    final entry = (state as EntryLoaded).entry;
    final newList = entry.fields.toList();
    final uniqueName = findUniqueFieldName(newList, field.fieldKey!);
    field = uniqueName == field.fieldKey!
        ? field
        : field.copyWith(browserModel: field.browserModel!.copyWith(name: uniqueName));
    newList.add(field);
    final updated = entry.copyWith(fields: newList, isDirty: true);
    _emitLoaded(updated);
  }

  String findUniqueFieldName(List<FieldViewModel> currentFields, String proposedName) {
    var dedupNumber = 0;
    var newName = proposedName;
    while (currentFields.any((f) => f.fieldKey == newName)) {
      dedupNumber++;
      if (dedupNumber > 1000) {
        throw Exception('Failed to find a safe deduplication for a field name. Please choose a different name!');
      }
      newName = '$proposedName ($dedupNumber)';
    }
    return newName;
  }

  void removeField(FieldViewModel field) {
    final entry = (state as EntryLoaded).entry;
    final newList = entry.fields.toList();
    newList.remove(field);
    final updated = entry.copyWith(fields: newList, isDirty: true);
    _emitLoaded(updated);
  }

  void renameField(KdbxKey? key, String? oldBrowserDisplayName, String newName) {
    final entry = (state as EntryLoaded).entry;
    int fieldIndex;

    if (key == null && (oldBrowserDisplayName?.isEmpty ?? true)) {
      throw Exception('Missing key and oldDisplayName');
    } else if (key != null) {
      fieldIndex = entry.fields.indexWhere((f) => f.key == key);
      if (fieldIndex == -1) {
        l.e('Field missing: ${key.key} (Custom/Both)');
        return;
      }
    } else {
      fieldIndex = entry.fields.indexWhere((f) => f.browserModel?.name == oldBrowserDisplayName);
      if (fieldIndex == -1) {
        l.e('Field missing: $oldBrowserDisplayName (Json)');
        return;
      }
    }
    final newList = entry.fields.toList();
    final currentField = entry.fields[fieldIndex];

    final updatedFieldName = findUniqueFieldName(newList, newName);
    final updatedField = currentField.fieldStorage == FieldStorage.JSON
        ? currentField.copyWith(browserModel: currentField.browserModel!.copyWith(name: updatedFieldName))
        : currentField.copyWith(key: KdbxKey(updatedFieldName), name: updatedFieldName);

    newList.replaceRange(fieldIndex, fieldIndex + 1, [updatedField]);
    final updated = entry.copyWith(fields: newList, isDirty: true);
    _emitLoaded(updated);
  }

  void updateField(
    KdbxKey? key,
    String? oldBrowserDisplayName, {
    bool isDirty = true,
    String? localisedCommonName,
    bool? protect,
    TextInputType? keyboardType,
    bool? autocorrect,
    bool? enableSuggestions,
    TextCapitalization? textCapitalization,
    IconData? icon,
    bool? showIfEmpty,
    Field? browserModel,
    StringValue? value,
    String? newCustomFieldName,
  }) {
    final entry = (state as EntryLoaded).entry;
    int fieldIndex;

    if (key == null && (oldBrowserDisplayName?.isEmpty ?? true)) {
      throw Exception('Missing key and oldDisplayName');
    } else if (key != null) {
      fieldIndex = entry.fields.indexWhere((f) => f.key == key);
      if (fieldIndex == -1) {
        l.e('Field missing: ${key.key} (Custom/Both)');
        return;
      }
    } else {
      fieldIndex = entry.fields.indexWhere((f) => f.browserModel?.name == oldBrowserDisplayName);
      if (fieldIndex == -1) {
        l.e('Field missing: $oldBrowserDisplayName (Json)');
        return;
      }
    }
    final newList = entry.fields.toList();

    final updatedField = entry.fields[fieldIndex].copyWith(
      key: newCustomFieldName != null ? KdbxKey(newCustomFieldName) : key,
      autocorrect: autocorrect,
      browserModel: browserModel,
      enableSuggestions: enableSuggestions,
      icon: icon,
      isDirty: isDirty,
      keyboardType: keyboardType,
      localisedCommonName: localisedCommonName,
      name: newCustomFieldName,
      protect: protect,
      showIfEmpty: showIfEmpty,
      textCapitalization: textCapitalization,
      value: value,
    );
    newList.replaceRange(fieldIndex, fieldIndex + 1, [updatedField]);
    final updated = entry.copyWith(fields: newList, isDirty: true);
    _emitLoaded(updated);
  }

  void changeColor(EntryColor color) {
    final entry = (state as EntryLoaded).entry;
    final updated = entry.copyWith(isDirty: true);
    if (updated.color == color) {
      updated.color = null;
    } else {
      updated.color = color;
    }
    _emitLoaded(updated);
  }

  /// Removes the passkey of the entry being edited. Written on commit: every `KPEX_PASSKEY*` string is deleted (the
  /// history is kept, as for any edit), and "passkey" leaves the authentication methods, which becomes ["password"] if
  /// nothing else is left.
  void removePasskey() {
    final entry = (state as EntryLoaded).entry;
    if (entry.passkey == null) return;
    var methods = entry.browserSettings.authenticationMethods;
    if (methods != null && methods.contains('passkey')) {
      methods = methods.where((m) => m != 'passkey').toList();
      if (methods.isEmpty) methods = ['password'];
    }
    final updated = entry.copyWith(
      isDirty: true,
      browserSettings: entry.browserSettings.copyWith(authenticationMethods: methods),
      clearPasskey: true,
      passkeyRemoved: true,
    );
    emit(EntryLoaded(updated));
  }

  /// Restores a passkey the site said was unknown (the "Restore" action). Written on commit: the site-unknown marker string
  /// is deleted, so the passkey is offered for sign-in again. Nothing else changes.
  void restorePasskeySiteMarker() {
    final entry = (state as EntryLoaded).entry;
    final passkey = entry.passkey;
    if (passkey == null || !passkey.siteUnknown) return;
    final restored = PasskeySummary(rpId: passkey.rpId, userName: passkey.userName, created: passkey.created);
    final updated = entry.copyWith(isDirty: true, passkey: restored, passkeySiteMarkerRestored: true);
    emit(EntryLoaded(updated));
  }

  /// Sets the expiry instant (UTC) and turns expiry on, or turns expiry off when [expiryTime] is null.
  void changeExpiry(DateTime? expiryTime) {
    final entry = (state as EntryLoaded).entry;
    final updated = entry.copyWith(isDirty: true, expires: expiryTime != null, expiryTime: expiryTime?.toUtc());
    _emitLoaded(updated);
  }

  /// Adds an attachment and returns the name it was given (made unique within the entry).
  KdbxKey attachFile({required String fileName, required Uint8List bytes, bool isProtected = false}) {
    final entry = (state as EntryLoaded).entry;
    final binary = entry.createBinaryForCopy(name: fileName, bytes: bytes, isProtected: isProtected);
    final updated = entry.copyWith(isDirty: true, binaryMapEntries: [...entry.binaryMapEntries, binary]);
    _emitLoaded(updated);
    return binary.key;
  }

  /// Sets the KeeAgent settings of the entry being edited. Written to the entry on commit.
  void setSshSettings(KeeAgentSettings settings) {
    final entry = (state as EntryLoaded).entry;
    final updated = entry.copyWith(isDirty: true, ssh: entry.ssh.withSettings(settings));
    _emitLoaded(updated);
  }

  /// Sets the Kee Vault SSH policy of the entry being edited. Written to the entry on commit.
  void setSshPolicy(KeeVaultSshPolicy policy) {
    final entry = (state as EntryLoaded).entry;
    final updated = entry.copyWith(isDirty: true, ssh: entry.ssh.withPolicy(policy));
    _emitLoaded(updated);
  }

  void removeFile({required KdbxKey key}) {
    final entry = (state as EntryLoaded).entry;
    final updated = entry.copyWith(
      isDirty: true,
      binaryMapEntries: entry.binaryMapEntries.where((b) => b.key != key).toList(),
    );
    _emitLoaded(updated);
  }
}
