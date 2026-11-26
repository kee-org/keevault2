import 'package:flutter/services.dart';
import 'package:flutter_autofill_service/flutter_autofill_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/autofill_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';

class _TestAutofillCubit extends AutofillCubit {
  void setState(AutofillState s) => emit(s);
}

/// Only records what the cubit queues
class _FakeVaultCubit implements VaultCubit {
  final queued = <dynamic>[];

  @override
  Future<void> addAutofillPersistentQueueItem(dynamic item) async => queued.add(item);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

AutofillMetadata _metadata() =>
    AutofillMetadata(appId: 'com.example.app', appIdSource: AppIdSource.component, webDomains: {}, saveInfo: null);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.keevault/flutter_autofill_service');
  late List<String> calls;
  late bool replyResult;
  late _TestAutofillCubit cubit;
  late _FakeVaultCubit vault;
  late KdbxEntry entry;

  setUp(() {
    calls = [];
    replyResult = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return call.method == 'resultWithDataset' ? replyResult : null;
    });
    cubit = _TestAutofillCubit()..ownPackageNameForTesting = 'com.keevault.keevault';
    vault = _FakeVaultCubit();
    final file = KdbxFormat().create(Credentials(ProtectedValue.fromString('test')), 'test');
    entry = KdbxEntry.create(file, file.body.rootGroup);
    entry.setString(KdbxKeyCommon.TITLE, PlainValue('title'));
    file.body.rootGroup.addEntry(entry);
    final metadata = _metadata();
    cubit.setState(AutofillRequested(cubit.assessTarget(metadata), metadata));
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    await cubit.close();
  });

  test('an accepted reply queues the association afterwards', () async {
    final filled = await cubit.fillWithEntry(entry, vault, linkUnverifiedDomain: false);

    expect(filled, true);
    expect(calls, ['resultWithDataset']);
    expect(vault.queued, hasLength(1));
    expect(vault.queued.single['entry'], entry.uuid.uuid);
    expect(vault.queued.single['appId'], 'com.example.app');
    expect((cubit.state as AutofillRequested).replyRefused, false);
  });

  test('a refused reply queues nothing and emits the refused state', () async {
    replyResult = false;
    final states = <AutofillState>[];
    final sub = cubit.stream.listen(states.add);

    final filled = await cubit.fillWithEntry(entry, vault, linkUnverifiedDomain: false);
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(filled, false);
    expect(calls, ['resultWithDataset']);
    expect(vault.queued, isEmpty);
    final s = cubit.state as AutofillRequested;
    expect(s.replyRefused, true);
    expect(states.last, same(s));
  });

  test('trying again after a refusal clears the error and queues once the reply is accepted', () async {
    replyResult = false;
    await cubit.fillWithEntry(entry, vault, linkUnverifiedDomain: false);
    expect((cubit.state as AutofillRequested).replyRefused, true);

    replyResult = true;
    final filled = await cubit.fillWithEntry(entry, vault, linkUnverifiedDomain: false);

    expect(filled, true);
    expect((cubit.state as AutofillRequested).replyRefused, false);
    expect(vault.queued, hasLength(1));
  });

  test('other state changes keep the refused flag', () async {
    replyResult = false;
    await cubit.fillWithEntry(entry, vault, linkUnverifiedDomain: false);

    cubit.setLinkUnverifiedDomain(true);

    expect((cubit.state as AutofillRequested).replyRefused, true);
  });
}
