import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/web/pwa_analytics.dart';

void main() {
  test('browser install events become PWA events', () {
    for (final entry in {
      'installable': 'Installable',
      'accepted': 'Accepted',
      'dismissed': 'Dismissed',
      'installed': 'Installed',
    }.entries) {
      final info = pwaInstallEventInfo(entry.key)!;
      expect(info.category, 'PWA');
      expect(info.action, entry.value);
      expect(info.name, isNull);
    }
  });

  test('unknown browser install events are ignored', () {
    expect(pwaInstallEventInfo('prompted'), isNull);
    expect(pwaInstallEventInfo(''), isNull);
  });

  test('a start in a browser tab sends nothing', () {
    expect(pwaLaunchEventInfo(null), isNull);
  });

  test('a start as an installed app names its display mode', () {
    final info = pwaLaunchEventInfo('standalone')!;
    expect(info.category, 'PWA');
    expect(info.action, 'Launched');
    expect(info.name, 'standalone');
  });
}
