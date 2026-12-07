// Fakes and builders for the KeePassRPC app tests (controller, port adapter, end to end). The cubits are built as in
// test/vault_cubit_external_change_test.dart; the transports, the key store and the UI are fakes.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as digest;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart' show Locale;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/kprpc/kprpc_controller.dart';
import 'package:keevault/kprpc/kprpc_features.dart';
import 'package:keevault/kprpc/service/standard_icons.dart';
import 'package:keevault/kprpc/kprpc_ui_delegate.dart';
import 'package:keevault/kprpc/service/vault_port.dart';
import 'package:keevault/kprpc/session/channel_crypto.dart';
import 'package:keevault/kprpc/session/paired_key_store.dart';
import 'package:keevault/kprpc/session/paired_key_store_secure.dart';
import 'package:keevault/kprpc/session/secure_session.dart';
import 'package:keevault/kprpc/transport/kee_addon_bridge.dart';
import 'package:keevault/kprpc/transport/websocket_server.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/vault_backend/tokens.dart';
import 'package:keevault/vault_file.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:keevault/kprpc/app/kprpc_settings.dart';
import 'package:keevault/web/tab_lock_platform.dart';

import '../session/session_support.dart' show tsStep1Message;

export 'package:keevault/kprpc/kprpc_controller.dart' show KprpcServerStatus;

/// The features the Kee extension offers on the event bridge (`keeAddonRequiredFeatures`, plus DTO v2).
const List<String> kTestExtensionFeatures = [
  kprpcFeatureBrowserHosted,
  kprpcFeatureVersion16,
  kprpcFeatureDtoV2,
  kprpcFeatureIconReferences,
];

const String kTestEventName = 'evt-test';
const String kTestAckInit = '{"protocol":"ackinit"}';

/// The text the extension gets for a signal on the event session: `{"jsonrpc":"2.0","method":"KPRPCListener",...}`.
int? signalOf(String eventMessage) {
  final decoded = jsonDecode(eventMessage) as Map<String, dynamic>;
  if (decoded['method'] != 'KPRPCListener') return null;
  return (decoded['params'] as List).single as int;
}

/// The messages `sendToAddon` got, as the `message` strings of the `{message: ...}` objects.
Iterable<String> messagesOf(Iterable<Map<String, Object?>> sent) =>
    sent.where((m) => m.containsKey('message')).map((m) => m['message'] as String);

// ---- Transports ---------------------------------------------------------------------------------------------------

class FakeKeeAddonBridge implements KeeAddonBridge {
  void Function(String eventName)? _onEnabled;
  final Map<String, void Function(String)> _listeners = {};

  /// What `window.KeeAddonSupportedFeatures` holds. Null means the extension has not set it.
  List<String>? features = kTestExtensionFeatures;
  final List<Map<String, Object?>> sent = [];
  bool magicSpanPresent = false;
  int insertCount = 0;
  int removeCount = 0;
  bool linkPresent = false;
  bool disposed = false;

  @override
  void listenForAddonEnabled(void Function(String eventName) onEnabled) => _onEnabled = onEnabled;

  @override
  void listenForMessages(String eventName, void Function(String detail) onMessage) => _listeners[eventName] = onMessage;

  @override
  List<String>? readSupportedFeatures() => features;

  @override
  void sendToAddon(Map<String, Object?> message) => sent.add(message);

  @override
  void insertMagicSpan() {
    magicSpanPresent = true;
    insertCount++;
  }

  @override
  void removeMagicSpan() {
    magicSpanPresent = false;
    removeCount++;
  }

  @override
  bool get isLinkPresent => linkPresent;

  @override
  void dispose() => disposed = true;

  /// The extension announces itself (`KeeAddonEnabled`).
  void announce() => _onEnabled?.call(kTestEventName);

  /// The extension sends a string to the page.
  void fromExtension(String detail) => _listeners[kTestEventName]?.call(detail);

  /// Announces the extension and completes the handshake, so the session is connected.
  void connect() {
    announce();
    fromExtension(kTestAckInit);
  }

  /// The JSON-RPC replies and signals the page sent, in order.
  Iterable<String> get messages => messagesOf(sent);
}

/// A fake clock for the controller's periodic work: the test fires the tick when it wants time to have passed.
class FakeTicker {
  Duration? interval;
  void Function()? _onTick;
  bool active = false;
  int cancelled = 0;

  void Function() call(Duration interval, void Function() onTick) {
    this.interval = interval;
    _onTick = onTick;
    active = true;
    return () {
      active = false;
      cancelled++;
    };
  }

  /// One interval has passed.
  void tick() {
    if (active) _onTick?.call();
  }
}

class FakeHeartbeat {
  final StreamController<void> _ticks = StreamController<void>.broadcast();
  Stream<void> get stream => _ticks.stream;
}

class FakeKprpcServer implements KprpcServerHandle {
  FakeKprpcServer(this.port, {this.result = KprpcServerStartResult.started});

  final int port;
  KprpcServerStartResult result;
  int startCalls = 0;
  int stopCalls = 0;

  @override
  Future<KprpcServerStartResult> start() async {
    startCalls++;
    return result;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }
}

/// Records every server the controller makes, and the connection handler it was given.
class FakeServerFactory {
  final List<FakeKprpcServer> servers = [];
  final List<int> ports = [];
  KprpcConnectionHandler? handler;
  KprpcServerStartResult nextResult = KprpcServerStartResult.started;

  KprpcServerHandle call({required int port, required KprpcConnectionHandler onConnection}) {
    handler = onConnection;
    ports.add(port);
    final server = FakeKprpcServer(port, result: nextResult);
    servers.add(server);
    return server;
  }
}

class FakeConnection implements KprpcWebSocketConnection {
  final StreamController<String> _incoming = StreamController<String>();
  final Completer<void> _done = Completer<void>();
  final List<String> frames = [];
  int closeCalls = 0;

  @override
  String get origin => 'chrome-extension://test';

  @override
  String get scheme => 'chrome-extension';

  @override
  void send(String text) {
    if (!_done.isCompleted) frames.add(text);
  }

  @override
  Future<void> close() async {
    closeCalls++;
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Stream<String> get messages => _incoming.stream;

  @override
  Future<void> get done => _done.future;

  /// The client sends a text frame.
  void receive(String text) => _incoming.add(text);

  /// The socket closes from the other end.
  void drop() {
    if (!_done.isCompleted) _done.complete();
  }

  /// The frames sent so far, as JSON maps.
  List<Map<String, dynamic>> get framesJson => frames.map((f) => jsonDecode(f) as Map<String, dynamic>).toList();
}

class FakeTabLockHandle implements TabLockHandle {
  final Completer<void> _lost = Completer<void>();
  bool released = false;

  @override
  void release() {
    released = true;
    if (!_lost.isCompleted) _lost.complete();
  }

  @override
  Future<void> get lost => _lost.future;

  /// Another tab took the lock.
  void takeAway() {
    if (!_lost.isCompleted) _lost.complete();
  }
}

/// A tab lock that is granted or refused, and the gate that decides when `tryAcquire` answers.
class FakeTabLockPlatform implements TabLockPlatform {
  FakeTabLockPlatform({this.granted = true});

  bool granted;
  final Completer<void> gate = Completer<void>();
  final List<FakeTabLockHandle> handles = [];
  final StreamController<String> _messages = StreamController<String>.broadcast();

  @override
  Future<TabLockHandle?> tryAcquire() async {
    await gate.future;
    if (!granted) return null;
    final handle = FakeTabLockHandle();
    handles.add(handle);
    return handle;
  }

  @override
  Future<TabLockHandle> acquire({bool steal = false}) async {
    final handle = FakeTabLockHandle();
    handles.add(handle);
    return handle;
  }

  @override
  void post(String message) {}

  @override
  Stream<String> get messages => _messages.stream;
}

// ---- The UI ------------------------------------------------------------------------------------------------------

class RecordingUiDelegate implements KprpcUiDelegate {
  int unlockRequests = 0;
  int focusRequests = 0;
  final List<KdbxEntry> openedEntries = [];
  final List<KdbxGroup> openedGroups = [];
  final List<(String, KprpcEntryProblem)> problems = [];
  int generatorRequests = 0;
  final List<KprpcPairingRequest> pairings = [];
  final List<int> portConflicts = [];
  int failures = 0;

  @override
  void requestUnlock() => unlockRequests++;

  @override
  void focusApp() => focusRequests++;

  @override
  void openEntry(KdbxEntry entry) => openedEntries.add(entry);

  @override
  void openGroup(KdbxGroup group) => openedGroups.add(group);

  @override
  void notifyEntryProblem(String entryUuid, KprpcEntryProblem problem) => problems.add((entryUuid, problem));

  @override
  void showGenerator() => generatorRequests++;

  @override
  Future<void> showPairing(KprpcPairingRequest request) async => pairings.add(request);

  @override
  void reportPortConflict(int port) => portConflicts.add(port);

  @override
  void reportServerFailure() => failures++;
}

class FakeKprpcSettings implements KprpcSettingsSource {
  FakeKprpcSettings({this.serverEnabled = true, this.serverPort = kprpcServerPortDefault, this.passkeysEnabled = true});

  @override
  bool serverEnabled;

  @override
  int serverPort;

  /// The passkey setting (plan P4.4). Tests turn it off to check the advertisement and PASSKEY_DISABLED.
  @override
  bool passkeysEnabled;
}

// ---- Storage and key store ---------------------------------------------------------------------------------------

class MemoryVaultStorage implements VaultStorage {
  final Map<String, StoredBytes> files = {};
  int writes = 0;

  @override
  Future<StoredBytes?> read(String key) async => files[key];
  @override
  Future<DateTime?> lastModified(String key) async => files[key]?.lastModified;
  @override
  Future<DateTime> write(String key, Uint8List bytes) async {
    writes++;
    final modified = DateTime.now();
    files[key] = StoredBytes(Uint8List.fromList(bytes), modified);
    return modified;
  }

  @override
  Future<bool> exists(String key) async => files.containsKey(key);
  @override
  Future<void> delete(String key) async => files.remove(key);
  @override
  Future<void> copy(String fromKey, String toKey) async => files[toKey] = files[fromKey]!;
  @override
  Future<List<String>> list(String prefix) async => files.keys.where((k) => k.startsWith(prefix)).toList();
}

/// An in-memory secret file, so that the store reports itself as persistent.
class MemorySecretFile implements KprpcSecretFile {
  String? content;

  @override
  Future<String?> read() async => content;

  @override
  Future<void> write(String text) async => content = text;

  @override
  Future<void> delete() async => content = null;
}

/// A paired key for [username] with a session key of [keyHex] that expires far in the future.
PairedKey pairedKeyFor(String username, {String keyHex = _testKeyHex, String clientName = 'Test client'}) => PairedKey(
  username: username,
  keyHex: keyHex,
  expiry: DateTime.now().toUtc().add(const Duration(days: 365)),
  clientName: clientName,
  clientDescription: 'A test client',
  securityLevel: 2,
);

const String _testKeyHex = '4b1f0c0a7e3d9a2b6c5e8f10a1b2c3d4e5f60718293a4b5c6d7e8f9011223344';

/// Authorises a WebSocket [connection] with the stored key of [username], through the key challenge (plan K4): the
/// client sends its username, takes the server challenge `sc`, and answers with `cc` and `cr`.
Future<void> authoriseWithStoredKey(FakeConnection connection, {required String username}) async {
  connection.receive(jsonEncode(tsStep1Message(username)));
  await _settle();
  final sc = connection.framesJson.last['key']['sc'] as String;
  await answerKeyChallenge(connection, username: username, sc: sc);
}

/// Answers the server's challenge [sc] (step 2 of the key challenge) for [username].
Future<void> answerKeyChallenge(FakeConnection connection, {required String username, required String sc}) async {
  const cc = '1234567890';
  final cr = digest.sha256.convert(utf8.encode('1$_testKeyHex$sc$cc')).toString();
  connection.receive(
    jsonEncode({
      'protocol': 'setup',
      'key': {'cc': cc, 'cr': cr, 'securityLevel': 2},
      'version': 131072,
      'features': tsStep1Message(username)['features'],
    }),
  );
  await _settle();
}

/// Lets the queued frames run (the session handles frames on a chain of futures).
Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<void> settle() => _settle();

/// Decrypts one server frame of an authorised session (a `{protocol: jsonrpc, jsonrpc: container}` frame).
String decryptFrame(String frame, {String keyHex = _testKeyHex}) {
  final decoded = jsonDecode(frame) as Map<String, dynamic>;
  final container = KprpcEncryptedContainer.fromJson(decoded['jsonrpc']);
  final plaintext = KprpcChannelCrypto(keyHex: keyHex).decrypt(container!);
  if (plaintext == null) throw StateError('frame did not decrypt');
  return plaintext;
}

/// Polls [condition] until it holds, for work that runs on the write queue.
Future<void> waitUntil(bool Function() condition, {String what = 'condition'}) async {
  for (var i = 0; i < 500; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  throw StateError('timed out waiting for $what');
}

// ---- Cubits --------------------------------------------------------------------------------------------------------

class _FakeUserRepo implements UserRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRemoteRepo implements RemoteVaultRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TestVaultCubit extends VaultCubit {
  TestVaultCubit(
    super.userRepo,
    super.qu,
    super.remote,
    super.local,
    super.entry,
    super.isAutofilling,
    super.gen,
    super.account,
    super.autocomplete,
  );

  void setState(VaultState s) => emit(s);
}

class TestAccountCubit extends AccountCubit {
  TestAccountCubit() : super(_FakeUserRepo());

  void setStateForTest(AccountState s) => emit(s);
}

/// The cubits and storage of one test.
class AppTestHarness {
  AppTestHarness._({
    required this.storage,
    required this.vault,
    required this.account,
    required this.entry,
    required this.generator,
  });

  final MemoryVaultStorage storage;
  final TestVaultCubit vault;
  final TestAccountCubit account;
  final EntryCubit entry;
  final GeneratorProfilesCubit generator;

  static Future<AppTestHarness> create() async {
    // The same setting as main.dart: kdbx avoids 64-bit integer operations in the browser.
    KdbxFormat.dartWebWorkaround = kIsWeb;
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    final storage = MemoryVaultStorage();
    final entry = EntryCubit();
    final account = TestAccountCubit();
    final generator = GeneratorProfilesCubit();
    final vault = TestVaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(),
      _FakeRemoteRepo(),
      LocalVaultRepository(QuickUnlocker(), storage: storage),
      entry,
      () => false,
      generator,
      account,
      AutocompleteCubit(),
    );
    return AppTestHarness._(storage: storage, vault: vault, account: account, entry: entry, generator: generator);
  }

  /// A new vault with one entry titled [title] and a URL. It is saved, so nothing is unsaved.
  KdbxFile newFile({String title = 'Example login', String url = 'https://example.com/login'}) {
    final file = KdbxFormat(
      null,
      null,
    ).create(Credentials(ProtectedValue.fromString('pw')), 'Test vault', header: KdbxHeader.createV3());
    final existing = KdbxEntry.create(file, file.body.rootGroup)
      ..setString(KdbxKeyCommon.TITLE, PlainValue(title))
      ..setString(KdbxKeyCommon.URL, PlainValue(url))
      ..setString(KdbxKeyCommon.USER_NAME, PlainValue('alice'));
    file.body.rootGroup.addEntry(existing);
    file.onSaved();
    return file;
  }

  /// The vault loaded in the cubit, as the app holds it.
  LocalVaultFile vaultFor(KdbxFile f) => LocalVaultFile(
    VaultFileVersions(
      current: f,
      remoteMergeTargetLocked: LockedVaultFile(Uint8List(0), DateTime.now(), f.credentials, null, null),
    ),
    DateTime.now(),
    DateTime.now(),
    f.body.rootGroup.uuid.uuid,
    null,
    null,
  );

  /// Opens [f] as the loaded vault.
  void load(KdbxFile f) => vault.setState(VaultLoaded(vaultFor(f)));

  /// Reads the vault saved in storage.
  Future<KdbxFile> savedFile() async {
    final saved = storage.files['local_user/current.kdbx']!;
    return KdbxFormat(null, null).read(saved.bytes, Credentials(ProtectedValue.fromString('pw')));
  }

  void dispose() {
    unawaited(vault.close());
    unawaited(entry.close());
    unawaited(account.close());
    unawaited(generator.close());
  }
}

/// A signed-in user with a client token.
User signedInUser(String client) => User()
  ..email = 'person@example.com'
  ..tokens = (Tokens()..client = client);

/// A key store with no secret store behind it (keys in memory only, not persistent).
Future<SecurePairedKeyStore> memoryKeyStore() => SecurePairedKeyStore.open(file: null);

/// A key store on an in-memory secret file (persistent).
Future<SecurePairedKeyStore> persistentKeyStore(MemorySecretFile file) => SecurePairedKeyStore.open(file: file);

/// Package information for the controller, as the app reads it.
PackageInfo fakePackageInfo() =>
    PackageInfo(appName: 'Kee Vault', packageName: 'org.keevault.test', version: '9.9.9-test', buildNumber: '1');

/// Standard icons for the controller: the right count of placeholder base64 strings.
Future<List<String>> fakeIcons() async => List<String>.filled(kprpcStandardIconCount, 'AAAA');
