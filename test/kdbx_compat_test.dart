import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import 'fixtures/kdbx_fixtures.dart';

// Cross-platform KDBX compatibility (spec 13.2): vaults written by other programs (KeePassXC, KeeWeb, KeePass 2) and by the app's own
// code path are opened, edited, saved and opened again, and what comes out must be what went in. Runs on the VM and in Chrome under both
// compilers (`flutter test --platform chrome [--wasm] test/kdbx_compat_test.dart`).
//
// What cannot be done here: a fixture written by a real phone, or by the iOS AutoFill extension's Swift KDBX code. The "keeVault2Created"
// fixture comes from the app's own Dart code path (the same code that runs on Android and iOS) on the Linux VM; a device-made file would
// have to be added by someone with a device.

/// The field ids and lengths of the outer header: its layout. Seeds and IVs are fresh on every save, so values differ but sizes do not.
List<(int, int)> headerLayout(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final major = data.getUint16(10, Endian.little);
  var offset = 12;
  final layout = <(int, int)>[];
  while (offset < bytes.length) {
    final id = bytes[offset];
    offset += 1;
    final length = major >= 4 ? data.getUint32(offset, Endian.little) : data.getUint16(offset, Endian.little);
    offset += major >= 4 ? 4 : 2;
    // The end-of-header marker carries \r\n\r\n (4 bytes) when KeePass writes it and nothing when kdbx.dart does; both are valid, so
    // only its position is part of the layout
    layout.add((id, id == 0 ? 0 : length));
    offset += length;
    if (id == 0) break;
  }
  // Writers order the fields differently (KeePass 2 and kdbx.dart do not agree), which readers do not care about
  layout.sort((a, b) => a.$1.compareTo(b.$1));
  return layout;
}

/// Everything about the vault's content that must survive a save, in a form that can be compared
Map<String, Object?> snapshot(KdbxFile file) {
  Map<String, Object?> group(KdbxGroup g) => {
    'name': g.name.get(),
    'notes': g.notes.get(),
    'entries': [
      for (final e in g.entries.values)
        {
          'uuid': e.uuid.uuid,
          'fields': {for (final k in e.stringEntries) k.key.key: k.value?.getText()},
          'tags': e.tags.get(),
          'history': e.history.length,
          'binaries': {for (final b in e.binaryEntries) b.key.key: base64.encode(b.value.value)},
          'created': e.times.creationTime.get()?.toIso8601String(),
        },
    ],
    'groups': [for (final sub in g.groups.values) group(sub)],
  };
  return {'root': group(file.body.rootGroup), 'meta': file.body.meta.databaseName.get()};
}

void main() {
  // As in lib/main.dart: the browser has no 64 bit integer accessors and no isolates
  setUpAll(() => KdbxFormat.dartWebWorkaround = kIsWeb);

  for (final fixture in kdbxFixtures) {
    group('${fixture.name} (${fixture.description})', () {
      final bytes = base64.decode(fixture.base64);
      final credentials = Credentials(ProtectedValue.fromString(fixture.password));
      // The pure Dart Argon2 relies on 64-bit integer arithmetic that JavaScript does not have. On the web the app uses the
      // Web Worker implementation (covered by argon2_web_test), which this plain test cannot reach.
      final skipOnWeb = kIsWeb && fixture.needsArgon2
          ? 'Argon2 in the browser is the Web Worker, tested by argon2_web_test'
          : null;
      KdbxFormat format() => KdbxFormat(null, null);

      test(
        'reads, edits, saves and reads again without losing or changing anything',
        () async {
          final original = await format().read(bytes, credentials);
          final before = snapshot(original);
          final layout = headerLayout(bytes);

          // An edit like the app makes: a new entry with a secret and an attachment, a changed field, a new group
          final root = original.body.rootGroup;
          final added = KdbxEntry.create(original, root)
            ..setString(KdbxKeyCommon.TITLE, PlainValue('Added by the compatibility test'))
            ..setString(KdbxKeyCommon.USER_NAME, PlainValue('tester'))
            ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('pässwörd \u{1F511}'))
            ..createBinary(
              isProtected: false,
              name: 'note.txt',
              bytes: Uint8List.fromList(utf8.encode('attachment contents')),
            );
          root.addEntry(added);
          final existing = root.entries.values.first;
          existing.setString(KdbxKeyCommon.NOTES, PlainValue('edited notes'));
          root.addGroup(KdbxGroup.create(ctx: original.ctx, parent: root, name: 'New group'));

          final saved = await original.save();
          final reopened = await format().read(saved, Credentials.fromHash(original.credentials.getHash()));
          final after = snapshot(reopened);

          // Format: same version, cipher, compression and header layout
          expect(reopened.header.version, original.header.version);
          expect(reopened.header.cipher, original.header.cipher);
          expect(headerLayout(saved), layout, reason: 'outer header fields and sizes');
          expect(saved.sublist(0, 12), bytes.sublist(0, 12), reason: 'signature and version bytes');

          // Content: everything that was there is still there, unchanged except for the edit; the additions are present
          final rootBefore = before['root']! as Map<String, Object?>;
          final rootAfter = after['root']! as Map<String, Object?>;
          final entriesBefore = (rootBefore['entries']! as List).cast<Map<String, Object?>>();
          final entriesAfter = (rootAfter['entries']! as List).cast<Map<String, Object?>>();
          expect(entriesAfter, hasLength(entriesBefore.length + 1));
          for (var i = 0; i < entriesBefore.length; i++) {
            final b = Map<String, Object?>.of(entriesBefore[i]);
            final a = Map<String, Object?>.of(entriesAfter[i]);
            if (i == 0) {
              // The edited entry: only the notes differ, and the history may have grown
              final bf = Map<String, Object?>.of(b['fields']! as Map<String, Object?>)..remove('Notes');
              final af = Map<String, Object?>.of(a['fields']! as Map<String, Object?>);
              expect(af['Notes'], 'edited notes');
              af.remove('Notes');
              expect(af, bf);
              expect(a['binaries'], b['binaries']);
              expect(a['tags'], b['tags']);
            } else {
              expect(a, b, reason: 'untouched entry $i');
            }
          }
          final newEntry = entriesAfter.last;
          expect((newEntry['fields']! as Map)['Password'], 'pässwörd \u{1F511}');
          expect((newEntry['binaries']! as Map)['note.txt'], base64.encode(utf8.encode('attachment contents')));
          expect((rootAfter['groups']! as List).map((g) => (g as Map)['name']), contains('New group'));
          expect(after['meta'], before['meta']);

          // A second save of the unchanged file reads back identically (nothing drifts)
          final savedAgain = await reopened.save();
          final reopenedAgain = await format().read(savedAgain, Credentials.fromHash(reopened.credentials.getHash()));
          expect(snapshot(reopenedAgain), after);
          expect(headerLayout(savedAgain), layout);
        },
        skip: skipOnWeb,
        timeout: const Timeout(Duration(minutes: 3)),
      );

      test(
        'a wrong password is rejected',
        () async {
          await expectLater(
            format().read(bytes, Credentials(ProtectedValue.fromString('not the password'))),
            throwsA(isA<KdbxInvalidKeyException>()),
          );
        },
        skip: skipOnWeb,
        timeout: const Timeout(Duration(minutes: 3)),
      );
    });
  }
}
