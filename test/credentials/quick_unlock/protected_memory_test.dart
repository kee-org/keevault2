@TestOn('linux')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/credentials/quick_unlock/protected_memory_io.dart';

/// The flags of the mapping that starts at a page of its own, from /proc/self/smaps.
Set<String> _newMappingFlags(Set<String> before) {
  final flags = <String>{};
  for (final entry in _mappings().entries) {
    if (!before.contains(entry.key)) flags.addAll(entry.value);
  }
  return flags;
}

Map<String, Set<String>> _mappings() {
  final result = <String, Set<String>>{};
  var current = '';
  for (final line in File('/proc/self/smaps').readAsLinesSync()) {
    if (RegExp('^[0-9a-f]+-[0-9a-f]+ ').hasMatch(line)) current = line.split(' ').first;
    if (line.startsWith('VmFlags:')) result[current] = line.substring(8).trim().split(' ').toSet();
  }
  return result;
}

void main() {
  test('a secret is kept outside the heap until it is wiped', () {
    final secret = List.generate(5000, (i) => i & 0xff); // more than a page
    final buffer = SecretBuffer.of(secret);
    expect(buffer.read(), secret);
    buffer.read().fillRange(0, 10, 0);
    expect(buffer.read(), secret, reason: 'what is read is a copy');
    buffer.dispose();
    buffer.dispose();
    expect(buffer.read, throwsStateError);
  });

  test('an empty secret is allowed', () {
    final buffer = SecretBuffer.of([]);
    expect(buffer.read(), isEmpty);
    buffer.dispose();
  });

  test('its memory is locked, and left out of core dumps and child processes', () {
    final before = _mappings().keys.toSet();
    final buffer = SecretBuffer.of([1, 2, 3]);
    expect(_newMappingFlags(before), containsAll(['lo', 'dd', 'dc']));
    buffer.dispose();
  });

  test('this test process is not protected, and that is noticed', () {
    expect(isProcessMemoryProtected(), isFalse);
  });
}
