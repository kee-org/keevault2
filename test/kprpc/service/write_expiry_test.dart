import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/kprpc/service/kprpc_service.dart';

import '../matching/test_suffix_rules.dart';
import 'fake_vault_port.dart';

// AddEntry and UpdateEntry honour the `expiryTime` member of the incoming Entry2 (`EntryExpiry.ParseDtoValue` before
// anything is created or changed, `EntryExpiry.ApplyToEntry` after the merge has taken its history backup).

const _malformedMessage =
    'expiryTime must be an ISO 8601 UTC time such as 2026-12-31T23:59:58Z, '
    'or an empty string to clear the expiry. Received: ';

final _oldExpiry = DateTime.utc(2030, 1, 2, 3, 4, 5);
final _oldModified = DateTime.utc(2020, 1, 2, 3, 4, 5);

KdbxFile _newVault() {
  return KdbxFormat(
    null,
    null,
  ).create(Credentials(ProtectedValue.fromString('pw')), 'expiry test', header: KdbxHeader.createV3());
}

/// An entry in the root group, with [expiry] as its expiry (none when null) and an old modification time.
KdbxEntry _entryIn(KdbxFile file, {DateTime? expiry}) {
  final entry = KdbxEntry.create(file, file.body.rootGroup);
  entry.setString(KdbxKeyCommon.TITLE, PlainValue('before'));
  entry.setString(KdbxKeyCommon.URL, PlainValue('https://example.com/login'));
  if (expiry != null) {
    entry.times.expires.set(true);
    entry.times.expiryTime.set(expiry);
  }
  file.body.rootGroup.addEntry(entry);
  file.onSaved();
  entry.times.lastModificationTime.set(_oldModified);
  return entry;
}

String _hex(KdbxObject object) => kprpcUuidHex(object.uuid);

class _Harness {
  _Harness(this.file) {
    final service = KprpcService(
      FakeKprpcVaultPort(openFile: file),
      standardIconsBase64: const [],
      suffixRules: kTestSuffixRules,
      uuidGenerator: () => 'RND-${++_counter}',
    );
    service.registerOn(dispatcher);
  }

  final KdbxFile file;
  final KprpcDispatcher dispatcher = KprpcDispatcher();
  int _counter = 0;

  Future<Map<String, dynamic>> send(String method, List<Object?> params) async {
    final text = await dispatcher.handle(
      jsonEncode({'id': 1, 'method': method, 'params': params}),
      const KprpcCallContext(features: ['KPRPC_FEATURE_DTO_V2'], sessionKind: KprpcSessionKind.websocket),
    );
    return jsonDecode(text!) as Map<String, dynamic>;
  }

  /// The `Entry2` result of a request that must have worked.
  Future<Map<String, dynamic>> resultOf(String method, List<Object?> params) async {
    final reply = await send(method, params);
    expect(reply.containsKey('error'), isFalse, reason: jsonEncode(reply));
    return reply['result'] as Map<String, dynamic>;
  }

  /// The first entry of the `errors` member of the reply to a request that must have failed.
  Future<Map<String, dynamic>> errorOf(String method, List<Object?> params) async {
    final reply = await send(method, params);
    expect(reply.containsKey('error'), isTrue, reason: 'expected an error, got ${jsonEncode(reply)}');
    return ((reply['error'] as Map<String, dynamic>)['errors'] as List).first as Map<String, dynamic>;
  }
}

/// The incoming entry. [expiryTime] is left out of the JSON altogether unless [withExpiry] is set, which is how an old
/// client that never sends the member looks. A null [expiryTime] with [withExpiry] is an explicit JSON null.
Map<String, dynamic> _entry2({String title = 'after', bool withExpiry = false, String? expiryTime}) {
  return {
    'title': title,
    'urls': ['https://example.com/login'],
    if (withExpiry) 'expiryTime': expiryTime,
  };
}

/// Everything an update or a refused request could change in an entry, to compare before and after.
Map<String, Object?> _state(KdbxEntry entry) => {
  'title': entry.getString(KdbxKeyCommon.TITLE)?.getText(),
  'url': entry.getString(KdbxKeyCommon.URL)?.getText(),
  'custom': entry.getCustomData('KPRPC JSON'),
  'expires': entry.times.expires.get(),
  'expiryTime': entry.times.expiryTime.get(),
  'modified': entry.times.lastModificationTime.get(),
  'history': entry.history.length,
};

void main() {
  setUpAll(() => KdbxFormat.dartWebWorkaround = kIsWeb);

  group('AddEntry expiryTime', () {
    test('a time sets the expiry, and the returned entry shows it', () async {
      final file = _newVault();
      final h = _Harness(file);
      final result = await h.resultOf('AddEntry', [
        _entry2(withExpiry: true, expiryTime: '2026-12-31T23:59:58Z'),
        null,
        '',
      ]);
      expect(result['expiryTime'], '2026-12-31T23:59:58Z');
      final added = file.body.rootGroup.entries.values.single;
      expect(added.times.expires.get(), isTrue);
      expect(added.times.expiryTime.get(), DateTime.utc(2026, 12, 31, 23, 59, 58));
      expect(added.history, isEmpty);
    });

    test('a fraction of a second is accepted, and the returned time is to the second', () async {
      final h = _Harness(_newVault());
      final result = await h.resultOf('AddEntry', [
        _entry2(withExpiry: true, expiryTime: '2026-12-31T23:59:58.250Z'),
        null,
        '',
      ]);
      expect(result['expiryTime'], '2026-12-31T23:59:58Z');
    });

    for (final (name, entry) in [
      ('absent', _entry2()),
      ('JSON null', _entry2(withExpiry: true)),
      ('the empty string', _entry2(withExpiry: true, expiryTime: '')),
    ]) {
      test('$name gives a new entry that does not expire', () async {
        final file = _newVault();
        final h = _Harness(file);
        final result = await h.resultOf('AddEntry', [entry, null, '']);
        expect(result.containsKey('expiryTime'), isFalse);
        final added = file.body.rootGroup.entries.values.single;
        expect(added.times.expires.get(), isFalse);
      });
    }

    test('a malformed value is an ArgumentException error, and no entry is created', () async {
      final file = _newVault();
      final h = _Harness(file);
      final error = await h.errorOf('AddEntry', [_entry2(withExpiry: true, expiryTime: 'next week'), null, '']);
      expect(error['name'], 'ArgumentException');
      expect(error['message'], '${_malformedMessage}next week');
      expect(file.body.rootGroup.entries, isEmpty);
    });

    test('an out of range date is refused, not normalised', () async {
      final file = _newVault();
      final h = _Harness(file);
      final error = await h.errorOf('AddEntry', [
        _entry2(withExpiry: true, expiryTime: '2026-02-30T00:00:00Z'),
        null,
        '',
      ]);
      expect(error['message'], '${_malformedMessage}2026-02-30T00:00:00Z');
      expect(file.body.rootGroup.entries, isEmpty);
    });
  });

  group('UpdateEntry expiryTime', () {
    for (final (name, incoming) in [('absent', _entry2()), ('JSON null', _entry2(withExpiry: true))]) {
      test('$name leaves an existing expiry untouched', () async {
        final file = _newVault();
        final entry = _entryIn(file, expiry: _oldExpiry);
        final h = _Harness(file);
        final result = await h.resultOf('UpdateEntry', [incoming, _hex(entry), 4, '/x']);
        expect(result['expiryTime'], '2030-01-02T03:04:05Z');
        expect(entry.times.expires.get(), isTrue);
        expect(entry.times.expiryTime.get(), _oldExpiry);
        expect(entry.getString(KdbxKeyCommon.TITLE)!.getText(), 'after');
      });
    }

    test('absent leaves an entry with no expiry without one', () async {
      final file = _newVault();
      final entry = _entryIn(file);
      final h = _Harness(file);
      final result = await h.resultOf('UpdateEntry', [_entry2(), _hex(entry), 4, '/x']);
      expect(result.containsKey('expiryTime'), isFalse);
      expect(entry.times.expires.get(), isFalse);
    });

    test('the empty string clears the expiry', () async {
      final file = _newVault();
      final entry = _entryIn(file, expiry: _oldExpiry);
      final h = _Harness(file);
      final result = await h.resultOf('UpdateEntry', [_entry2(withExpiry: true, expiryTime: ''), _hex(entry), 4, '/x']);
      expect(result.containsKey('expiryTime'), isFalse);
      expect(entry.times.expires.get(), isFalse);
    });

    test('a time sets an expiry on an entry that had none, and changes an existing one', () async {
      final file = _newVault();
      final entry = _entryIn(file);
      final h = _Harness(file);
      final first = await h.resultOf('UpdateEntry', [
        _entry2(withExpiry: true, expiryTime: '2026-12-31T23:59:58Z'),
        _hex(entry),
        4,
        '/x',
      ]);
      expect(first['expiryTime'], '2026-12-31T23:59:58Z');
      expect(entry.times.expires.get(), isTrue);
      expect(entry.times.expiryTime.get(), DateTime.utc(2026, 12, 31, 23, 59, 58));

      final second = await h.resultOf('UpdateEntry', [
        _entry2(withExpiry: true, expiryTime: '2031-06-07T08:09:10Z'),
        _hex(entry),
        4,
        '/x',
      ]);
      expect(second['expiryTime'], '2031-06-07T08:09:10Z');
      expect(entry.times.expiryTime.get(), DateTime.utc(2031, 6, 7, 8, 9, 10));
    });

    test('the modification time is touched by a change to the expiry', () async {
      final file = _newVault();
      final entry = _entryIn(file, expiry: _oldExpiry);
      final h = _Harness(file);
      await h.resultOf('UpdateEntry', [_entry2(withExpiry: true, expiryTime: ''), _hex(entry), 4, '/x']);
      expect(entry.times.lastModificationTime.get()!.isAfter(_oldModified), isTrue);
    });

    test('the newest history entry keeps the previous expiry', () async {
      final file = _newVault();
      final entry = _entryIn(file, expiry: _oldExpiry);
      final h = _Harness(file);

      await h.resultOf('UpdateEntry', [
        _entry2(withExpiry: true, expiryTime: '2026-12-31T23:59:58Z'),
        _hex(entry),
        4,
        '/x',
      ]);
      expect(entry.history.length, 1);
      expect(entry.history.last.times.expires.get(), isTrue);
      expect(entry.history.last.times.expiryTime.get(), _oldExpiry);
      expect(entry.times.expiryTime.get(), DateTime.utc(2026, 12, 31, 23, 59, 58));

      await h.resultOf('UpdateEntry', [_entry2(withExpiry: true, expiryTime: ''), _hex(entry), 4, '/x']);
      expect(entry.history.length, 2);
      expect(entry.history.last.times.expires.get(), isTrue);
      expect(entry.history.last.times.expiryTime.get(), DateTime.utc(2026, 12, 31, 23, 59, 58));
      expect(entry.times.expires.get(), isFalse);
    });

    test('a malformed value is an ArgumentException error and changes nothing', () async {
      final file = _newVault();
      final entry = _entryIn(file, expiry: _oldExpiry);
      final h = _Harness(file);
      final before = _state(entry);
      final error = await h.errorOf('UpdateEntry', [
        _entry2(withExpiry: true, expiryTime: '2026-12-31'),
        _hex(entry),
        4,
        '/x',
      ]);
      expect(error['name'], 'ArgumentException');
      expect(error['message'], '${_malformedMessage}2026-12-31');
      expect(_state(entry), before);
      expect(entry.history, isEmpty);
    });

    test('a malformed value is refused before the entry is looked up', () async {
      final file = _newVault();
      _entryIn(file);
      final h = _Harness(file);
      final error = await h.errorOf('UpdateEntry', [
        _entry2(withExpiry: true, expiryTime: ' '),
        '00000000000000000000000000000001',
        4,
        '/x',
      ]);
      expect(error['name'], 'ArgumentException');
    });
  });
}
