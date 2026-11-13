// Fails when pubspec.yaml refers to something that only exists on a developer's machine: a `path:` dependency, or a `git:` dependency
// whose `url:` is a local path or a file URL. CI cannot resolve those, and `flutter pub get` would fail with a message that does not say
// why. Plain Dart with no packages so that it runs before `flutter pub get`:
//   dart tool/ci/check_pubspec_overrides.dart [pubspec.yaml]
import 'dart:io';

class LocalReference {
  const LocalReference(this.line, this.text);
  final int line;
  final String text;
}

/// Line based on purpose (a YAML parser would need packages). Looks at `path:` and `url:` values anywhere in the file outside comments,
/// except under `flutter:` and the launcher-icon style sections where `path`-like keys mean something else (they use other key names, so
/// only the exact keys `path` and `url` are considered, and only when nested under a dependency block).
List<LocalReference> findLocalReferences(String pubspec) {
  final found = <LocalReference>[];
  final lines = pubspec.split('\n');
  var section = '';
  for (var i = 0; i < lines.length; i++) {
    final raw = lines[i];
    final noComment = raw.contains('#') && !raw.contains('"') && !raw.contains("'")
        ? raw.substring(0, raw.indexOf('#'))
        : raw;
    if (noComment.trim().isEmpty) continue;
    if (!noComment.startsWith(' ') && !noComment.startsWith('\t')) {
      section = noComment.split(':').first.trim();
      continue;
    }
    if (section != 'dependencies' && section != 'dev_dependencies' && section != 'dependency_overrides') continue;
    // Nested at least two levels deep: a top-level dependency can itself be called `path` (the hosted package), which is not a reference
    final match = RegExp(r'^\s{4,}(path|url)\s*:\s*(.+?)\s*$').firstMatch(noComment);
    if (match == null) continue;
    final key = match.group(1)!;
    final value = match.group(2)!.replaceAll('"', '').replaceAll("'", '');
    if (key == 'path') {
      found.add(LocalReference(i + 1, raw.trim()));
    } else if (!RegExp(r'^(https?://|ssh://|git@|git://)').hasMatch(value)) {
      found.add(LocalReference(i + 1, raw.trim()));
    }
  }
  return found;
}

String explain(List<LocalReference> found, String file) {
  final b = StringBuffer()
    ..writeln('$file refers to local checkouts that CI cannot see:')
    ..writeln();
  for (final f in found) {
    b.writeln('  line ${f.line}: ${f.text}');
  }
  b
    ..writeln()
    ..writeln(
      'This is expected while the fork branches (kdbx.dart, argon2_ffi) are only on a developer machine. Push those branches, switch the',
    )
    ..writeln('dependencies to git refs and regenerate pubspec.lock, then re-run.');
  return b.toString();
}

int run(List<String> args) {
  final file = args.isEmpty ? 'pubspec.yaml' : args.first;
  final found = findLocalReferences(File(file).readAsStringSync());
  if (found.isEmpty) {
    stdout.writeln('$file has no local path or git dependencies.');
    return 0;
  }
  stderr.write(explain(found, file));
  return 1;
}

void main(List<String> args) {
  exitCode = run(args);
}
