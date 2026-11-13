import 'package:flutter/services.dart';
import 'package:flutter_autofill_service/flutter_autofill_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/cubit/autofill_cubit.dart';

const _header = 'Sign in with Kee Vault';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.keevault/flutter_autofill_service');
  late Map<String, dynamic>? stored;
  late List<Map<String, dynamic>> writes;

  // Plugin-format preferences as the platform would store them.
  Map<String, dynamic> prefs({String? header, bool inApp = false, bool ephemeral = true}) => AutofillPreferences(
    enableDebug: false,
    useInAppSelection: inApp,
    useEphemeralDataset: ephemeral,
    dialogHeaderText: header,
  ).toJson();

  setUp(() {
    stored = null;
    writes = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'getPreferences':
          return stored;
        case 'setPreferences':
          final written = Map<String, dynamic>.from((call.arguments as Map)['preferences'] as Map);
          writes.add(written);
          stored = written;
          return null;
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  test('first call with a header writes the header and in-app flags in one setPreferences', () async {
    final cubit = AutofillCubit();
    addTearDown(cubit.close);

    await cubit.ensureInAppSelectionPreferences(dialogHeaderText: _header);

    expect(writes, hasLength(1));
    expect(writes.single['dialogHeaderText'], _header);
    expect(writes.single['useInAppSelection'], isTrue);
    expect(writes.single['useEphemeralDataset'], isTrue);
  });

  test('second call with the same header does not write again', () async {
    final cubit = AutofillCubit();
    addTearDown(cubit.close);

    await cubit.ensureInAppSelectionPreferences(dialogHeaderText: _header);
    await cubit.ensureInAppSelectionPreferences(dialogHeaderText: _header);

    expect(writes, hasLength(1));
  });

  test('changed header writes exactly once more with the new header', () async {
    final cubit = AutofillCubit();
    addTearDown(cubit.close);

    await cubit.ensureInAppSelectionPreferences(dialogHeaderText: _header);
    await cubit.ensureInAppSelectionPreferences(dialogHeaderText: 'Unlock Kee Vault');

    expect(writes, hasLength(2));
    expect(writes.last['dialogHeaderText'], 'Unlock Kee Vault');
    expect(writes.last['useInAppSelection'], isTrue);
    expect(writes.last['useEphemeralDataset'], isTrue);
  });

  test('null never clears an existing header and does not write when flags are already set', () async {
    stored = prefs(header: 'Existing header', inApp: true, ephemeral: true);
    final cubit = AutofillCubit();
    addTearDown(cubit.close);

    await cubit.ensureInAppSelectionPreferences();

    expect(writes, isEmpty);
    expect(stored!['dialogHeaderText'], 'Existing header');
  });

  test('null keeps an existing header when the flags still need writing', () async {
    stored = prefs(header: 'Existing header', inApp: false, ephemeral: true);
    final cubit = AutofillCubit();
    addTearDown(cubit.close);

    await cubit.ensureInAppSelectionPreferences();

    expect(writes, hasLength(1));
    expect(writes.single['dialogHeaderText'], 'Existing header');
    expect(writes.single['useInAppSelection'], isTrue);
    expect(writes.single['useEphemeralDataset'], isTrue);
  });

  test('cold cubit with the header already stored does not write again', () async {
    stored = prefs(header: _header, inApp: true, ephemeral: true);
    final cubit = AutofillCubit();
    addTearDown(cubit.close);

    await cubit.ensureInAppSelectionPreferences(dialogHeaderText: _header);

    expect(writes, isEmpty);
  });
}
