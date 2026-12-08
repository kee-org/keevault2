import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/flatpak/generate.dart';

void main() {
  final root = Directory.current;
  final base = readAppIdBase(root);

  test('every stage has its own application id, with the stage suffix', () {
    final ids = {
      for (final stage in stages)
        stage.name: filesFor(stage, appIdBase: base, version: '1.0.0', releaseDate: '2026-01-01').first.name,
    };
    expect(ids['prod'], '$base.yml');
    expect(ids['beta'], '$base.beta.yml');
    expect(ids['dev'], '$base.dev.yml');
  });

  test('the sandbox permissions are exactly the planned list, and nothing broad is added', () {
    expect(finishArgs, [
      '--share=network',
      '--socket=wayland',
      '--socket=fallback-x11',
      '--share=ipc',
      '--device=dri',
      '--talk-name=org.freedesktop.ScreenSaver',
      '--talk-name=org.gnome.ScreenSaver',
      '--talk-name=org.kde.StatusNotifierWatcher',
      '--system-talk-name=org.freedesktop.login1',
      // Quick unlock on Linux asks polkit to confirm it's the user (lib/credentials/quick_unlock/polkit_platform_io.dart)
      '--system-talk-name=org.freedesktop.PolicyKit1',
    ]);
    for (final stage in stages) {
      final manifest = filesFor(stage, appIdBase: base, version: '1.0.0', releaseDate: '2026-01-01').first.content;
      final args = RegExp(r'^  - (--\S+)$', multiLine: true).allMatches(manifest).map((m) => m.group(1)).toList();
      expect(args, finishArgs, reason: stage.name);
      expect(manifest, isNot(contains('--filesystem')));
      expect(manifest, isNot(contains('--socket=x11')));
    }
  });

  test(
    'the whole bundle is kept together so that lib/ (Argon2 and the other plugins) is found next to the executable',
    () {
      final manifest = filesFor(
        stages.first,
        appIdBase: base,
        version: '1.0.0',
        releaseDate: '2026-01-01',
      ).first.content;
      expect(manifest, contains('cp -a bundle/. /app/lib/keevault/'));
      expect(manifest, contains('exec /app/lib/keevault/keevault'));
    },
  );

  test(
    'the committed files are what the generator writes (run `dart run tool/flatpak/generate.dart` after changing it)',
    () {
      final version = readVersion(root);
      for (final stage in stages) {
        // The release date is fixed in the generator's main
        for (final file in filesFor(stage, appIdBase: base, version: version, releaseDate: '2026-11-02')) {
          final committed = File('${root.path}/flatpak/${stage.name}/${file.name}');
          expect(committed.existsSync(), isTrue, reason: file.name);
          expect(committed.readAsStringSync(), file.content, reason: file.name);
        }
      }
    },
  );

  test('the application id file is a plain reverse-DNS id (it is also read by linux/CMakeLists.txt)', () {
    expect(base, matches(RegExp(r'^[a-z][a-z0-9]*(\.[a-z][a-z0-9]*)+$')));
  });
}
