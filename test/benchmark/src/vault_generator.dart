import 'dart:math';
import 'dart:typed_data';

import 'package:kdbx/kdbx.dart';

import 'vault_shape.dart';

/// Fills [file] with the content that [shape] describes. Deterministic: the same shape and [seed] always give the same
/// content, so results can be compared between runs, platforms and branches.
///
/// The content is made to look like a real Kee Vault: titles, user names, passwords (protected), URLs and the Kee
/// browser extension's per-entry settings (`KPRPC JSON`), notes, tags, extra fields, attachments and history.
void fillVault(KdbxFile file, VaultShape shape, {int seed = 1}) {
  final random = Random(seed);
  final root = file.body.rootGroup;
  // History is trimmed to the vault's limits on every save, so allow what the shape asks for
  file.body.meta.historyMaxItems.set(max(10, shape.historyPerEntry));
  file.body.meta.historyMaxSize.set(1024 * 1024 * 1024);

  final groups = <KdbxGroup>[];
  for (var g = 0; g < max(1, shape.groups); g++) {
    // Some nesting, as people organise vaults into a few levels
    final parent = g < 4 || groups.isEmpty ? root : groups[random.nextInt(groups.length)];
    groups.add(file.createGroup(parent: parent, name: 'Group ${g + 1} ${_word(random)}'));
  }

  final baseTime = DateTime.utc(2024, 1, 1);
  for (var i = 0; i < shape.entries; i++) {
    final group = groups[i % groups.length];
    final entry = KdbxEntry.create(file, group);
    group.addEntry(entry);
    final site = '${_word(random)}${_word(random)}';
    _setVersion(entry, random, site, i, version: shape.historyPerEntry);
    if (shape.notesLength > 0) {
      entry.setString(KdbxKeyCommon.NOTES, PlainValue(_text(random, shape.notesLength)));
    }
    for (var f = 0; f < shape.customFieldsPerEntry; f++) {
      final value = _text(random, 12 + random.nextInt(20));
      entry.setString(KdbxKey('Field ${f + 1}'), f.isOdd ? ProtectedValue.fromString(value) : PlainValue(value));
    }
    if (shape.tagsPerEntry > 0) {
      entry.tags.set([for (var t = 0; t < shape.tagsPerEntry; t++) 'tag${random.nextInt(30)}']);
    }
    if (shape.attachmentEvery > 0 && i % shape.attachmentEvery == 0 && shape.attachmentBytes > 0) {
      entry.createBinary(isProtected: false, name: 'attachment-$i.bin', bytes: _bytes(random, shape.attachmentBytes));
    }
    // Writing the browser settings stores the KPRPC JSON custom data that every entry made by Kee Vault has
    entry.browserSettings = entry.browserSettings;

    for (var h = 0; h < shape.historyPerEntry; h++) {
      // (kdbx.dart does not let us give it the entry's own UUID, which makes no difference to the work measured)
      final old = KdbxEntry.create(file, group, isHistoryEntry: true);
      _setVersion(old, random, site, i, version: h);
      old.times.lastModificationTime.set(baseTime.add(Duration(days: h * 30 + i % 30)));
      entry.history.add(old);
    }
  }
}

/// Changes [count] entries spread through the vault, as another device's edits would
void changeEntries(KdbxFile file, int count, {required int seed}) {
  final random = Random(seed);
  final entries = file.body.rootGroup.getAllEntries(enterRecycleBin: false).values.toList();
  if (entries.isEmpty) return;
  final step = max(1, entries.length ~/ max(1, count));
  for (var i = 0, changed = 0; i < entries.length && changed < count; i += step, changed++) {
    entries[i].setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString(_password(random)));
    entries[i].setString(KdbxKeyCommon.TITLE, PlainValue('Changed ${_word(random)} $seed-$changed'));
  }
}

void _setVersion(KdbxEntry entry, Random random, String site, int index, {required int version}) {
  entry.setString(KdbxKeyCommon.TITLE, PlainValue('${_capitalise(site)} $index'));
  entry.setString(KdbxKeyCommon.USER_NAME, PlainValue('user$index.${_word(random)}@example.com'));
  entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString(_password(random)));
  entry.setString(KdbxKeyCommon.URL, PlainValue('https://www.$site.example/login?v=$version'));
}

const _syllables = ['ka', 'lo', 'mi', 'ne', 'ru', 'sa', 'to', 'vi', 'zu', 'pe', 'qua', 'dor', 'fen', 'gil', 'hut'];

String _word(Random random) => List.generate(2 + random.nextInt(2), (_) => _syllables[random.nextInt(15)]).join();

String _capitalise(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String _text(Random random, int length) {
  final buffer = StringBuffer();
  while (buffer.length < length) {
    buffer
      ..write(_word(random))
      ..write(random.nextInt(8) == 0 ? '. ' : ' ');
  }
  return buffer.toString().substring(0, length);
}

const _passwordChars = 'abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789!@#\$%^&*-_=+';

String _password(Random random) =>
    String.fromCharCodes(List.generate(20, (_) => _passwordChars.codeUnitAt(random.nextInt(_passwordChars.length))));

/// Attachments are usually already compressed (images, PDFs), so these are random rather than compressible
Uint8List _bytes(Random random, int length) => Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));
