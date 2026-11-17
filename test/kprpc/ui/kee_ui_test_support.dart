import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/kprpc/kprpc_controller.dart';
import 'package:keevault/kprpc/transport/event_session.dart';
import 'package:keevault/widgets/kee/kee_scope.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A controller for the widgets: the states are set by the test, and the calls are recorded. The real controller needs
/// the whole app, so the widgets are tested against this one.
class FakeKeeController implements KprpcController {
  FakeKeeController({
    KeeConnectionState connection = KeeConnectionState.inactive,
    KprpcServerState? server,
    List<KprpcPairedClient> clients = const [],
  }) : connectionState = ValueNotifier(connection),
       serverState = ValueNotifier(server ?? stoppedServer),
       clients = List.of(clients);

  static const stoppedServer = KprpcServerState(
    status: KprpcServerStatus.stopped,
    port: 12546,
    authorisedSessions: 0,
    keyStore: KprpcKeyStorePersistence.memoryOnly,
  );

  @override
  final ValueNotifier<KeeConnectionState> connectionState;

  @override
  final ValueNotifier<KprpcServerState> serverState;

  final List<KprpcPairedClient> clients;
  int restarts = 0;
  final List<String> revoked = [];

  @override
  Future<void> restartServer() async => restarts++;

  @override
  Future<List<KprpcPairedClient>> pairedClients() async => List.of(clients);

  @override
  Future<void> revokePairedClient(String username) async {
    revoked.add(username);
    clients.removeWhere((client) => client.username == username);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

KprpcPairedClient pairedClient({String username = 'user-1', String name = 'Kee in Chrome'}) => KprpcPairedClient(
  username: username,
  clientName: name,
  clientDescription: 'Kee browser extension',
  expiry: DateTime.utc(2031, 3, 4),
  securityLevel: 2,
);

/// Sets up the settings store and the localisations, as the app does before its first screen.
Future<void> setUpKeeUi() async {
  await CurrentStrings.load(const Locale('en'));
  SharedPreferences.setMockInitialValues({});
  await Settings.init(cacheProvider: SharePreferenceCache());
}

/// Puts [controller] into the scope, as the app does once the controller has started.
Widget withKee(KprpcController? controller, Widget child) {
  final holder = ValueNotifier<KprpcController?>(controller);
  return KeeControllerScope(
    holder: holder,
    child: MaterialApp(
      localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: S.supportedLocales,
      home: child,
    ),
  );
}
