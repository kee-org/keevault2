import 'dart:convert';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/widgets/entry_integration_settings.dart';
import 'package:material_ui/material_ui.dart';

// The per-entry Kee browser extension behaviour (autofill and autosubmit) in the entry's Integration settings.
// Run with: flutter test test/entry_browser_behaviour_test.dart

KdbxEntry _newEntry() {
  final file = KdbxFormat(
    null,
    null,
  ).create(Credentials(ProtectedValue.fromString('pw')), 'test', header: KdbxHeader.createV3());
  final entry = KdbxEntry.create(file, file.body.rootGroup);
  file.body.rootGroup.addEntry(entry);
  entry.setString(KdbxKeyCommon.TITLE, PlainValue('Example'));
  return entry;
}

String? _storedBehaviour(KdbxEntry entry) {
  final json = entry.getCustomData('KPRPC JSON');
  if (json == null) return null;
  return (jsonDecode(json) as Map<String, dynamic>)['behaviour'] as String?;
}

Future<void> _pump(WidgetTester tester, EntryCubit cubit) async {
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
      home: Scaffold(
        body: BlocProvider.value(
          value: cubit,
          child: const SingleChildScrollView(child: IntegrationSettingsWidget()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Integration settings'));
  await tester.pumpAndSettle();
}

void main() {
  late PlatformCapabilities original;
  setUp(() => original = PlatformCapabilities.current);
  tearDown(() => PlatformCapabilities.current = original);

  testWidgets('web: choosing a behaviour stores it in the entry', (tester) async {
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
    final entry = _newEntry();
    final cubit = EntryCubit()..startEditing(entry);
    await _pump(tester, cubit);

    expect(find.text('Browser extension autofill and autosubmit'), findsOneWidget);
    final dropdown = find.byType(DropdownMenu<BrowserAutoFillBehaviour>);
    await tester.ensureVisible(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Autofill but never autosubmit').last);
    await tester.pumpAndSettle();

    expect(
      (cubit.state as EntryLoaded).entry.browserSettings.behaviour,
      BrowserAutoFillBehaviour.AlwaysAutoFillNeverAutoSubmit,
    );
    cubit.endEditing(entry);
    expect(_storedBehaviour(entry), 'AlwaysAutoFillNeverAutoSubmit');
  });

  testWidgets('desktop: the control is shown', (tester) async {
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isLinux: true);
    final cubit = EntryCubit()..startEditing(_newEntry());
    await _pump(tester, cubit);
    expect(find.text('Browser extension autofill and autosubmit'), findsOneWidget);
    expect(find.text('No'), findsWidgets);
  });

  testWidgets('mobile: the control is hidden', (tester) async {
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isAndroid: true);
    final cubit = EntryCubit()..startEditing(_newEntry());
    await _pump(tester, cubit);
    expect(find.text('Browser extension autofill and autosubmit'), findsNothing);
    expect(find.byType(DropdownMenu<BrowserAutoFillBehaviour>), findsNothing);
  });

  test('labels: every behaviour is offered, in order, and "No" is the default', () {
    final str = lookupS(const Locale('en'));
    final labels = browserBehaviourLabels(str);
    expect(labels.map((l) => l.$2), [
      'No',
      'Autofill and autosubmit',
      'Autofill, with the usual autosubmit',
      'Autofill but never autosubmit',
      'Never autosubmit',
      'Never autofill',
    ]);
    expect(labels.first.$1, BrowserAutoFillBehaviour.Default);
    expect(labels.map((l) => l.$1).toSet(), BrowserAutoFillBehaviour.values.toSet());
  });
}
