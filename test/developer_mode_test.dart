import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/developer_mode.dart';
import 'package:keevault/entry_xml.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/kdbx_format_factory.dart';
import 'package:keevault/kee_clipboard.dart';
import 'package:keevault/widgets/entry_developer_info.dart';
import 'package:keevault/widgets/help.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xml/xml.dart';

class _FakeClipboard implements ClipboardBackend {
  String? sensitive;

  @override
  Future<String?> readText() async => sensitive;

  @override
  Future<void> writeText(String text) async {}

  @override
  bool get expiresNatively => false;

  @override
  Future<bool?> clearIfUnchanged() async => null;

  @override
  Future<bool> writeSensitive(String text, {Duration? expireAfter}) async {
    sensitive = text;
    return false;
  }

  @override
  Future<void> clear() async => sensitive = null;
}

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
  supportedLocales: S.supportedLocales,
  home: Scaffold(body: child),
);

KdbxEntry _entry() {
  final file = createKdbxFormat().create(Credentials(ProtectedValue.fromString('password')), 'test');
  final entry = KdbxEntry.create(file, file.body.rootGroup);
  file.body.rootGroup.addEntry(entry);
  entry.setString(KdbxKeyCommon.TITLE, PlainValue('  a <title> & more  '));
  entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('secret'));
  return entry;
}

String _stringValue(XmlElement entry, String key) => entry
    .findElements('String')
    .firstWhere((s) => s.getElement('Key')!.innerText == key)
    .getElement('Value')!
    .innerText;

void main() {
  setUp(() => DeveloperMode.enabled.value = false);

  testWidgets('ten taps on the build number turn developer mode on, counting down after the fifth', (tester) async {
    await tester.pumpWidget(_app(const BuildNumberText(buildNumber: '123')));

    Future<void> tap() async {
      await tester.tap(find.text('Build number: 123'));
      await tester.pumpAndSettle();
    }

    for (var i = 1; i <= 5; i++) {
      await tap();
    }
    expect(find.byType(SnackBar), findsNothing);

    for (var remaining = 4; remaining >= 1; remaining--) {
      await tap();
      expect(
        find.text('Tap $remaining more ${remaining == 1 ? 'time' : 'times'} to enter developer mode'),
        findsOneWidget,
      );
      expect(DeveloperMode.enabled.value, isFalse);
    }

    await tap();
    expect(DeveloperMode.enabled.value, isTrue);
    expect(find.text('Developer mode enabled'), findsOneWidget);
  });

  test('the entry XML has the UUID and the protected values in plain text', () {
    final entry = _entry();

    final xml = XmlDocument.parse(entryToXmlString(entry)).rootElement;

    expect(xml.name.local, 'Entry');
    expect(xml.getElement('UUID')!.innerText, entry.uuid.uuid);
    expect(_stringValue(xml, 'Title'), '  a <title> & more  ');
    expect(_stringValue(xml, 'Password'), 'secret');
    expect(entry.file!.isDirty, isTrue, reason: 'copying must not lose the need to save');
  });

  testWidgets('the UUID and Copy XML button only appear in developer mode', (tester) async {
    final clipboard = _FakeClipboard();
    final originalBackend = KeeClipboard.backend;
    final originalDelay = KeeClipboard.clearDelaySeconds;
    KeeClipboard.backend = clipboard;
    KeeClipboard.clearDelaySeconds = () => 0;
    addTearDown(() {
      KeeClipboard.backend = originalBackend;
      KeeClipboard.clearDelaySeconds = originalDelay;
    });
    final entry = _entry();
    await tester.pumpWidget(_app(EntryDeveloperInfo(uuid: entry.uuid, findEntry: () => entry)));
    expect(find.text('Copy XML'), findsNothing);

    DeveloperMode.enabled.value = true;
    await tester.pump();
    expect(find.text(entry.uuid.uuid), findsOneWidget);

    await tester.tap(find.text('Copy XML'));
    await tester.pump();
    expect(clipboard.sensitive, contains(entry.uuid.uuid));
  });
}
