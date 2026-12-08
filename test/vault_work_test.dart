import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/vault_body/vault_body_transformer_io.dart';
import 'package:keevault/vault_work/vault_work.dart';
import 'package:keevault/widgets/vault_work_indicator.dart';
import 'package:material_ui/material_ui.dart';

import 'benchmark/src/vault_generator.dart';
import 'benchmark/src/vault_shape.dart';

/// Vault operations in slices ([VaultWork]), their progress, and the indicators that show it. Other tests run with
/// slicing off (test/flutter_test_config.dart), so these turn it on.
void main() {
  final credentials = Credentials(ProtectedValue.fromString('slices'));

  setUp(() {
    VaultWork.slicing = true;
    VaultWork.progress.value = null;
  });
  tearDown(() {
    VaultWork.slicing = false;
    VaultWork.progress.value = null;
  });

  KdbxFile makeVault(KdbxFormat format, String shape) {
    final file = format.create(credentials, 'Slices');
    fillVault(file, VaultShape.parse(shape));
    return file;
  }

  group('VaultWork', () {
    test('saving and opening report their progress, which is cleared when they finish', () async {
      final format = VaultWork.configureKdbxFormat(KdbxFormat(), const DartKdbxBodyTransformer());
      final file = makeVault(format, 'typical');
      final seen = <VaultWorkProgress>[];
      void record() {
        final value = VaultWork.progress.value;
        if (value != null) seen.add(value);
      }

      VaultWork.progress.addListener(record);
      addTearDown(() => VaultWork.progress.removeListener(record));

      final bytes = await format.save(file);
      expect(VaultWork.progress.value, isNull);
      final saving = seen.where((p) => p.kind == VaultWorkKind.saving).map((p) => p.fraction).toList();
      expect(saving.first, 0);
      expect(saving.last, 1);
      expect(saving, orderedEquals([...saving]..sort()));
      expect(saving.length, greaterThan(2), reason: 'a vault of this size takes several slices');

      seen.clear();
      final read = await format.read(bytes, credentials);
      expect(VaultWork.progress.value, isNull);
      expect(seen.where((p) => p.kind == VaultWorkKind.opening).map((p) => p.fraction).last, 1);
      expect(read.body.rootGroup.getAllEntries().length, file.body.rootGroup.getAllEntries().length);
    });

    test('merging and importing report their progress as such, and give the same result', () async {
      final format = VaultWork.configureKdbxFormat(KdbxFormat(), const DartKdbxBodyTransformer());
      final source = makeVault(format, 'typical');
      final kinds = <VaultWorkKind>{};
      void record() {
        final value = VaultWork.progress.value;
        if (value != null) kinds.add(value.kind);
      }

      VaultWork.progress.addListener(record);
      addTearDown(() => VaultWork.progress.removeListener(record));

      final destination = format.create(credentials, 'Destination');
      await destination.importInSlices(source, groupName: 'Imported');
      expect(kinds, {VaultWorkKind.importing});
      expect(VaultWork.progress.value, isNull);
      expect(destination.body.rootGroup.getAllEntries().length, source.body.rootGroup.getAllEntries().length);

      kinds.clear();
      final bytes = await format.save(source);
      final other = await format.read(bytes, credentials);
      final changed = other.body.rootGroup.getAllEntries().values.first
        ..setString(KdbxKeyCommon.TITLE, PlainValue('Changed elsewhere'));
      // KDBX times are to the second, so an edit in the same second as the save is not newer (and a merge keeps the
      // target's version): this test failed now and then until the edit was made a minute later
      changed.times.lastModificationTime.set(DateTime.now().toUtc().add(const Duration(minutes: 1)));
      final target = await format.read(bytes, credentials);
      kinds.clear();
      final context = await target.mergeInSlices(other);
      expect(kinds, {VaultWorkKind.merging});
      expect(context.changes, isNotEmpty);
      expect(
        target.body.rootGroup.getAllEntries().values.map((e) => e.getString(KdbxKeyCommon.TITLE)?.getText()),
        contains('Changed elsewhere'),
      );
    });

    test('lets other work run while it saves', () async {
      final format = VaultWork.configureKdbxFormat(KdbxFormat(), const DartKdbxBodyTransformer());
      final file = makeVault(format, 'typical');
      var ticks = 0;
      var saved = false;
      final saving = format.save(file).whenComplete(() => saved = true);
      // A timer is what the UI needs to draw a frame or react to input
      while (!saved) {
        await Future<void>.delayed(Duration.zero);
        if (!saved) ticks++;
      }
      await saving;
      expect(ticks, greaterThan(2));
    });

    test('works in one piece when slicing is off', () async {
      VaultWork.slicing = false;
      final format = VaultWork.configureKdbxFormat(KdbxFormat(), const DartKdbxBodyTransformer());
      final file = makeVault(format, 'small');
      var ticked = false;
      Timer.run(() => ticked = true);
      final bytes = format.save(file);
      // Nothing in the save waits for the event loop (with the Dart transformer and no key derivation to wait for)
      await bytes;
      expect(ticked, isFalse);
    });

    test('an operation that finishes while a later one runs does not clear the later one\'s progress', () {
      final first = VaultWork.progressFor(KdbxOperation.save)..start();
      final second = VaultWork.progressFor(KdbxOperation.read)..start();
      second.report(0.5);
      first.done(success: true);
      expect(VaultWork.progress.value?.kind, VaultWorkKind.opening);
      second.done(success: true);
      expect(VaultWork.progress.value, isNull);
    });
  });

  group('IsolateBodyTransformer', () {
    final params = KdbxBodyParams(
      cipher: Cipher.aes,
      cipherKey: Uint8List.fromList(List.generate(32, (i) => i)),
      iv: Uint8List.fromList(List.generate(16, (i) => 50 + i)),
      hmacKey: Uint8List.fromList(List.generate(64, (i) => 255 - i)),
      compressed: true,
    );

    for (final size in [1000, 3 << 20]) {
      test('gives what the Dart transformer reads, and reads what it writes ($size bytes)', () async {
        final content = Uint8List.fromList(List.generate(size, (i) => (i * 31) % 253));
        const isolate = IsolateBodyTransformer();
        const dart = DartKdbxBodyTransformer();
        expect(await dart.decode(await isolate.encode(content, params), params), content);
        expect(await isolate.decode(await dart.encode(content, params), params), content);
      });
    }

    test('reports a changed block as a corrupted file from the other isolate too', () async {
      // Random, so it does not compress, and stays big enough to be decoded in another isolate
      final random = Random(1);
      final content = Uint8List.fromList(List.generate(1 << 20, (_) => random.nextInt(256)));
      final encoded = await const DartKdbxBodyTransformer().encode(content, params);
      expect(encoded.length, greaterThan(const IsolateBodyTransformer().minimumBytes));
      encoded[5000] ^= 1;
      await expectLater(
        const IsolateBodyTransformer().decode(encoded, params),
        throwsA(isA<KdbxCorruptedFileException>()),
      );
    });
  });

  group('indicators', () {
    Widget app(Widget child) => MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.supportedLocales,
      home: Scaffold(body: Center(child: child)),
    );

    CircularProgressIndicator ring(WidgetTester tester) =>
        tester.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator));

    testWidgets('the saving indicator fills as the vault is saved, and turns while it is uploaded', (tester) async {
      final progress = ValueNotifier<VaultWorkProgress?>(const VaultWorkProgress(VaultWorkKind.saving, 0.45));
      await tester.pumpWidget(app(VaultSavingIndicator(busyLabel: 'Uploading', progress: progress)));
      expect(ring(tester).value, 0.45);
      expect(find.bySemanticsLabel('Saving: 45%'), findsOneWidget);

      progress.value = null;
      await tester.pump();
      expect(ring(tester).value, isNull);
      expect(find.bySemanticsLabel('Uploading'), findsOneWidget);

      // Merging changes from elsewhere fills it too
      progress.value = const VaultWorkProgress(VaultWorkKind.merging, 0.3);
      await tester.pump();
      expect(ring(tester).value, 0.3);
      expect(find.bySemanticsLabel('Merging: 30%'), findsOneWidget);

      // Opening is not saving
      progress.value = const VaultWorkProgress(VaultWorkKind.opening, 0.3);
      await tester.pump();
      expect(ring(tester).value, isNull);
    });

    testWidgets('the opening indicator fills as the vault is read', (tester) async {
      final progress = ValueNotifier<VaultWorkProgress?>(null);
      await tester.pumpWidget(app(VaultOpeningIndicator(progress: progress)));
      expect(ring(tester).value, isNull);
      expect(find.bySemanticsLabel('Opening'), findsOneWidget);

      progress.value = const VaultWorkProgress(VaultWorkKind.opening, 0.7);
      await tester.pump();
      expect(ring(tester).value, 0.7);
      expect(find.bySemanticsLabel('Opening: 70%'), findsOneWidget);

      progress.value = const VaultWorkProgress(VaultWorkKind.importing, 0.2);
      await tester.pump();
      expect(ring(tester).value, 0.2);
      expect(find.bySemanticsLabel('Importing: 20%'), findsOneWidget);
    });
  });
}
