// File dialogs of a protected process (lib/desktop/portal_relay_io.dart). Needs a desktop portal on a private session, so it
// is run by tool/e2e_linux/portal_relay.sh, which sets KV_PORTAL_RELAY and KV_XTOOL.
@TestOn('linux')
@Tags(['e2e'])
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:dbus/dbus.dart';
import 'package:file_picker_linux/file_picker_linux.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/credentials/quick_unlock/protected_memory_io.dart';
import 'package:keevault/desktop/portal_relay_io.dart';

final _relayPath = Platform.environment['KV_PORTAL_RELAY'];
final _xtool = Platform.environment['KV_XTOOL'] ?? '';

/// What linux/runner/process_hardening.cc does.
void _protect(bool on) {
  final prctl = DynamicLibrary.process()
      .lookupFunction<Int32 Function(Int32, VarArgs<(UnsignedLong,)>), int Function(int, int)>('prctl');
  expect(prctl(4, on ? 0 : 1), 0);
}

/// Waits for the dialog titled [title] and closes it, as the user does to cancel.
Future<void> _cancelDialog(String title) async {
  for (var i = 0; i < 50; i++) {
    final found = await Process.run(_xtool, ['find', title]);
    if (found.exitCode == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await Process.run(_xtool, ['close', (found.stdout as String).trim()]);
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  fail('the dialog "$title" did not appear');
}

void main() {
  late Process relay;
  late String address;

  setUp(() async {
    _protect(true);
    relay = await Process.start(_relayPath!, const []);
    address = await relay.stdout.transform(utf8.decoder).transform(const LineSplitter()).first;
  });

  tearDown(() async {
    _protect(false);
    await relay.stdin.close();
    expect(await relay.exitCode.timeout(const Duration(seconds: 5)), 0, reason: 'the relay ends with its input');
  });

  group('file dialogs', () {
    test('are refused to a protected process without the relay', () async {
      expect(isProcessMemoryProtected(), isTrue);
      await expectLater(
        FilePickerLinux().pickFile(dialogTitle: 'KV direct'),
        throwsA(isA<DBusAccessDeniedException>()),
      );
    });

    test('open and save work through the relay', () async {
      final picker = filePickerThrough(address);
      final picked = picker.pickFile(dialogTitle: 'KV open');
      await _cancelDialog('KV open');
      expect(await picked, isNull);

      final saved = picker.saveFile(
        dialogTitle: 'KV save',
        fileName: 'export.txt',
        bytes: Uint8List(3),
        mimeType: 'text/plain',
      );
      await _cancelDialog('KV save');
      expect(await saved, isNull);
      expect(isProcessMemoryProtected(), isTrue, reason: 'it was never lifted');
    });

    test('the relay serves only the process that started it', () async {
      final name = address.substring('unix:abstract='.length);
      const connect =
          'import socket,sys; s=socket.socket(socket.AF_UNIX); s.settimeout(5); s.connect("\\0"+sys.argv[1]); '
          'print(len(s.recv(1)))';
      final other = await Process.run('python3', ['-c', connect, name]);
      expect((other.stdout as String).trim(), '0', reason: 'closed at once: ${other.stderr}');
    });
  }, skip: _relayPath == null ? 'run by tool/e2e_linux/portal_relay.sh' : false);
}
