import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Android Intent trust (Flutter 3.50 ignores route, dart_entrypoint, dart_entrypoint_args, cached_engine_id and cached_engine_group_id extras and a VIEW data route from untrusted senders in release builds)', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

    String activity(String name) {
      final match = RegExp('<activity\\b[^>]*android:name="\\.$name"[\\s\\S]*?</activity>').firstMatch(manifest);
      expect(match, isNotNull, reason: '$name is declared in the manifest');
      return match!.group(0)!;
    }

    test('AutofillActivity is not exported, so Flutter always trusts the Intent that starts it', () {
      expect(activity('AutofillActivity'), contains('android:exported="false"'));
    });

    test('MainActivity is exported, so it must not depend on any of the extras Flutter gates', () {
      expect(activity('MainActivity'), contains('android:exported="true"'));
      final kotlin = Directory('android/app/src/main/kotlin')
          .listSync(recursive: true)
          .whereType<File>()
          .map((f) => f.readAsStringSync())
          .join('\n');
      for (final key in [
        'route',
        'dart_entrypoint',
        'dart_entrypoint_args',
        'cached_engine_id',
        'cached_engine_group_id',
      ]) {
        expect(kotlin, isNot(contains('"$key"')), reason: 'the app must not rely on the "$key" Intent extra');
      }
    });

    test(
      'MainActivity has only the launcher intent filter: no VIEW or data filters that could set an initial route',
      () {
        final main = activity('MainActivity');
        expect(RegExp('<intent-filter').allMatches(main).length, 1);
        expect(main, contains('android.intent.action.MAIN'));
        expect(main, isNot(contains('android.intent.action.VIEW')));
        expect(main, isNot(contains('<data')));
      },
    );

    test('the Dart side reads the autofill mode from its own extra', () {
      expect(File('lib/widgets/kee_vault_app.dart').readAsStringSync(), contains("extra?['autofill_mode']"));
    });
  });

  group('iOS Xcode build configuration (Flutter 3.50 stops the build when the generated xcconfig is not included)', () {
    test('every Flutter xcconfig includes Generated.xcconfig, which defines the settings xcode_backend requires', () {
      final xcconfigs = Directory('ios/Flutter')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.xcconfig'))
          // Generated.xcconfig itself, and the shared defaults that the others include
          .where((f) => !f.path.endsWith('Generated.xcconfig') && !f.path.endsWith('KeeVault-defaults.xcconfig'))
          .toList();
      expect(xcconfigs, isNotEmpty);
      for (final file in xcconfigs) {
        expect(file.readAsStringSync(), contains('#include "Generated.xcconfig"'), reason: file.path);
      }
    });

    test('the targets that run xcode_backend use only those xcconfigs', () {
      final project = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
      // Debug.xcconfig / Release.xcconfig (Runner and RunnerUITests, all three configurations) and the extension's own
      // -autofill files, which run no xcode_backend phase.
      final used = RegExp(r'baseConfigurationReference = \w{24} /\* ([^*]+?) \*/;')
          .allMatches(project)
          .map((m) => m.group(1)!)
          .toSet();
      expect(used, {'Debug.xcconfig', 'Release.xcconfig', 'Debug-autofill.xcconfig', 'Release-autofill.xcconfig'});
    });
  });
}
