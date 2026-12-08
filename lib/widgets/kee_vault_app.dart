import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show HardwareKeyboard, KeyEvent;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jiffy/jiffy.dart';
import 'package:keevault/analytics/analytics_pings.dart';
import 'package:keevault/cubit/app_settings_cubit.dart';
import 'package:keevault/cubit/autofill_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/filter_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/sort_cubit.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_backends.dart';
import 'package:keevault/config/environment_config.dart';
import 'package:keevault/theme.dart';
import 'package:matomo_tracker/matomo_tracker.dart';

import '../account/account_management_launcher.dart';
import '../account/account_reset_service.dart';
import '../config/startup_link.dart';
import '../config/startup_link_handler.dart';
import '../cubit/kv1_recovery_cubit.dart';
import '../cubit/kv1_welcome_cubit.dart';
import '../web/kv1_cleanup.dart';
import '../web/kv1_data.dart';
import '../web/kv1_recovery.dart';
import '../web/kv1_welcome.dart';
import '../web/returning_visitor_flag.dart';
import 'account_wrapper.dart' show requestLocalOnlyUse;
import 'account_management_ui.dart';
import '../config/platform.dart';
import '../config/platform_capabilities.dart';
import '../lock/idle_lock_controller.dart';
import '../web/app_update_controller.dart';
import '../web/app_update_platform.dart';
import '../web/connectivity_monitor.dart';
import '../web/tab_coordinator.dart';
import '../web/tab_lock_platform.dart';
import 'web_status_overlay.dart';
import 'layout/toast_width.dart';
import '../lock/os_lock_signal.dart';
import '../web/unload_guard.dart';
import '../cubit/app_rating_cubit.dart';
import '../cubit/interaction_cubit.dart';
import '../remote_vault_repository.dart';
import '../user_repository.dart';
import '../vault_backend/messages_service.dart';
import '../vault_backend/storage_service.dart';
import '../vault_backend/subscription_service.dart';
import '../vault_backend/user.dart';
import '../vault_backend/user_service.dart';
import '../cubit/account_cubit.dart';
import '../cubit/vault_cubit.dart';
import '../cubit/autocomplete_cubit.dart';
import '../current_strings.dart';
import '../generated/l10n.dart';

import 'package:fluro/fluro.dart';

import '../config/app.dart';
import '../config/router.dart';
import '../config/routes.dart';
import '../desktop/quit_lock.dart';
import '../desktop/tray_controller.dart';
import '../desktop/tray_dialogs.dart';
import '../desktop/tray_platform.dart';
import '../files/attachment_opener.dart';
import '../desktop/window_controller.dart';
import '../desktop/window_platform.dart';
import '../desktop/window_theme.dart';
import '../kee_clipboard.dart';
import '../kprpc/app/kprpc_settings.dart';
import '../kprpc/kprpc_controller.dart';
import 'kee/kee_scope.dart';
import '../ssh_agent/app/key_registry.dart';
import '../ssh_agent/app/ssh_agent_notifier.dart';
import '../ssh_agent/app/ssh_agent_notifier_platform.dart';
import '../ssh_agent/app/ssh_agent_settings.dart';
import '../ssh_agent/app/vault_port_adapter.dart';
import '../ssh_agent/crypto/ssh_signer_factory.dart';
import '../ssh_agent/ssh_agent_controller.dart';
import '../ssh_agent/ssh_agent_ui_delegate.dart';
import 'ssh_agent/ssh_agent_scope.dart';
import 'ssh_agent/ssh_agent_ui_delegate_impl.dart';
import 'kee/kee_ui_delegate.dart';
import 'dialog_utils.dart';
import '../web/browser_platform.dart';

import 'package:receive_intent/receive_intent.dart' as ri;

import 'in_app_messenger.dart';

class KeeVaultApp extends StatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;

  /// The link the web page was opened with (see `takeStartupLink`)
  final StartupLink? startupLink;

  const KeeVaultApp({super.key, required this.navigatorKey, this.startupLink});
  @override
  State createState() {
    //TODO:f: Perhaps there is some other place we can assign the AppConfig state
    // rather than in this widget state constructor? Appears to work just fine though.
    // ignore: no_logic_in_create_state
    return KeeVaultAppState(navigatorKey);
  }
}

class KeeVaultAppState extends State<KeeVaultApp> with WidgetsBindingObserver, TraceableClientMixin {
  @override
  String get actionName => widget.toStringShort();

  final entryCubit = EntryCubit();
  final generatorProfilesCubit = GeneratorProfilesCubit();
  final autofillCubit = AutofillCubit();
  final autocompleteCubit = AutocompleteCubit();
  late UserRepository userRepo;
  late AccountCubit accountCubit;

  void onTokensChange(User user) {
    // A lot of background operations can result in updated information about the
    // user's authentication status or subscription status being changed (via requests
    // like refresh which end up changing the authentication tokens and features
    // available).
    try {
      accountCubit.emitAuthenticatedOrExpiredOrUnvalidated(user);
    } on Exception {
      // blah
    }
  }

  KeeVaultAppState(GlobalKey<NavigatorState> navigatorKey) {
    final router = KeeVaultRouter();
    Routes.configureRoutes(router);
    AppConfig.router = router;
    AppConfig.navigatorKey = navigatorKey;
    userService = UserService(EnvironmentConfig.stage.toStage(), onTokensChange);
    storageService = StorageService(EnvironmentConfig.stage.toStage(), userService.refresh);
    subscriptionService = SubscriptionService(EnvironmentConfig.stage.toStage(), userService.refresh);
    messagesService = MessagesService(EnvironmentConfig.stage.toStage(), userService.refresh);
    userRepo = UserRepository(userService, subscriptionService, quickUnlocker);
    accountCubit = AccountCubit(userRepo);
    accountManagementLauncher = AccountManagementLauncher(userService);
    accountResetService = AccountResetService(userService);
  }

  final QuickUnlocker quickUnlocker = QuickUnlocker();
  late UserService userService;
  late StorageService storageService;
  late SubscriptionService subscriptionService;
  late MessagesService messagesService;
  late AccountManagementLauncher accountManagementLauncher;
  late AccountResetService accountResetService;
  StartupLinkHandler? _startupLinkHandler;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async => await Jiffy.setLocale('en_gb'));
    WidgetsBinding.instance.addObserver(this);
    if (KeeVaultPlatform.isAndroid) _initReceiveIntentSubscription();
    if (PlatformCapabilities.current.usesIdleAutoLock) _initIdleLock();
    if (KeeVaultPlatform.isWeb) _initWebServices();
    if (KeeVaultPlatform.isDesktop) _initDesktopWindow();
    _scheduleKprpcInit();
    _scheduleSshAgentInit();
    final startupLink = widget.startupLink;
    if (startupLink != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_handleStartupLink(startupLink)));
    }
  }

  Future<void> _handleStartupLink(StartupLink link) async {
    BuildContext? navContext() => widget.navigatorKey.currentState?.overlay?.context;
    final handler = _startupLinkHandler = StartupLinkHandler(
      accountCubit: accountCubit,
      navigate: (path, {arguments}) async {
        final context = navContext();
        if (context == null || !context.mounted) return;
        await AppConfig.router.navigateTo(
          context,
          path,
          routeSettings: RouteSettings(name: path, arguments: arguments),
          transition: TransitionType.inFromRight,
        );
      },
      showMessage: (message) {
        final context = navContext();
        if (context == null || !context.mounted) return;
        final str = S.of(context);
        final text = switch (message) {
          StartupLinkMessage.demoUnavailable => str.startupLinkDemoUnavailable,
          StartupLinkMessage.verificationSuccess => str.startupLinkVerificationSuccess,
          StartupLinkMessage.verificationFailure => str.startupLinkVerificationFailure,
          StartupLinkMessage.pleaseSignIn => str.startupLinkPleaseSignIn,
        };
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 6)));
      },
      openAccountManagement: (user, destination) async {
        final context = navContext();
        if (context == null || !context.mounted) return;
        // Signing in from the lock screen authenticates the account a moment before the vault opens, so give the vault
        // that moment rather than having the portal refuse
        final vaultCubit = BlocProvider.of<VaultCubit>(context);
        if (vaultCubit.isLocked) {
          try {
            await vaultCubit.stream
                .firstWhere((s) => !VaultCubit.isLockedState(s))
                .timeout(const Duration(seconds: 30));
          } on TimeoutException {
            return;
          } on StateError {
            // The cubit closed
            return;
          }
          if (!context.mounted) return;
        }
        await AccountManagementUi.open(context, user, destination, sameTab: true);
      },
      requestLocalOnly: () async {
        final context = navContext();
        if (context == null || !context.mounted) return;
        await requestLocalOnlyUse(accountCubit, BlocProvider.of<VaultCubit>(context));
      },
    );
    try {
      await handler.handle(link);
    } catch (e, st) {
      l.w('Failed to handle the startup link', error: e, stackTrace: st);
    }
  }

  IdleLockController? _idleLock;

  // Web only (spec 8.6, 8.9)
  AppUpdateController? _updateController;
  TabCoordinator? _tabCoordinator;
  Future<void>? _tabCoordinatorStart;

  void _initWebServices() {
    ConnectivityMonitor.instance.start(onBackOnline: _refreshAfterReconnect);
    // Whether the next visit skips the first-visit page (web/index.html, web/landing_mode.js)
    _returningVisitorSubscription = accountCubit.stream.listen(recordReturningVisitor);

    final updates = _updateController = AppUpdateController(AppUpdatePlatform());
    unawaited(updates.start());

    final tabs = _tabCoordinator = TabCoordinator(TabLockPlatform(), yieldToOtherTab: _autoLock);
    // Only the active tab may run a quick unlock ceremony
    QuickUnlockBackends.isActiveTab = () => tabs.role.value == TabRole.active;
    _tabCoordinatorStart = tabs.start();
    unawaited(_tabCoordinatorStart);

    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_requestPersistentStorage()));
  }

  /// Asks the browser not to delete this site's storage automatically (spec 8.4, and offline use depends on it too) and
  /// records the answer for the settings screen, the free vault warnings and the backup reminder. Browsers decide in
  /// different ways (some ask the user, some use their own heuristics), so this is repeated at each start until it is granted.
  Future<void> _requestPersistentStorage() async {
    try {
      final already = await isStoragePersistent();
      final persistent = already == true ? true : await requestPersistentStorage();
      final context = widget.navigatorKey.currentState?.overlay?.context;
      if (persistent == null || context == null || !context.mounted) return;
      await BlocProvider.of<AppSettingsCubit>(context).recordWebStoragePersistence(persistent);
    } on Exception catch (e) {
      l.w('Could not determine whether browser storage is persistent: $e');
    }
  }

  /// The connection is back: upload anything saved while offline and fetch changes from other devices
  void _refreshAfterReconnect() {
    final context = widget.navigatorKey.currentState?.overlay?.context;
    if (context == null || !context.mounted) return;
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    final user = accountCubit.currentUserIfKnown;
    if (user == null || vaultCubit.state is! VaultLoaded) return;
    unawaited(vaultCubit.refresh(user));
  }

  /// The update bar's Restart button: saves and locks the vault, then reloads into the new version
  Future<void> _applyUpdate() async {
    final applied = await _updateController!.apply(_autoLock);
    final context = widget.navigatorKey.currentState?.overlay?.context;
    if (applied || context == null || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.of(context).updateNotApplied)));
  }

  DesktopWindowController? _desktopWindow;

  /// Title, size, position and close handling of the desktop window (spec 9.1)
  void _initDesktopWindow() {
    final window = createDesktopWindow();
    if (window == null) return;
    final controller = _desktopWindow = DesktopWindowController(
      window: window,
      store: WindowBoundsStore(),
      title: EnvironmentConfig.windowTitle,
      lockAndSave: _lockForQuit,
      confirmQuitAnyway: _confirmQuitAnyway,
      discardSecrets: KeeClipboard.clearIfOurs,
      beforeExit: _beforeExit,
      closeHides: _sshAgentClosesToTray,
      tray: createDesktopTray(),
      trayLabels: _trayLabels,
      showHideNotice: _showTrayHideNotice,
      notSaved: _showTrayNotSaved,
    );
    unawaited(
      controller.start().catchError((Object e, StackTrace st) => l.e('Window setup failed', error: e, stackTrace: st)),
    );
  }

  /// Closing hides the window instead of quitting while the SSH agent is enabled and "closing keeps the agent running" is on
  /// (plan D11). Read at each close.
  bool _sshAgentClosesToTray() {
    if (!PlatformCapabilities.current.supportsSshAgent) return false;
    const settings = FlutterSshAgentSettingsSource();
    return settings.enabled && settings.closeHides;
  }

  TrayLabels _trayLabels() {
    final str = CurrentStrings.current;
    return TrayLabels(tooltip: str.sshAgentTrayTooltip, open: str.trayOpen, lock: str.trayLock, quit: str.trayQuit);
  }

  Future<bool> _showTrayHideNotice() async {
    final context = widget.navigatorKey.currentState?.overlay?.context;
    if (context == null || !context.mounted) return false;
    return showTrayHideNotice(context);
  }

  Future<void> _showTrayNotSaved() async {
    final context = widget.navigatorKey.currentState?.overlay?.context;
    if (context == null || !context.mounted) return;
    await showTrayNotSaved(context);
  }

  /// The KeePassRPC server for the Kee browser extension (plan section 9 K2 and K4). It starts after the first frame,
  /// because it reads the cubits from the widget tree.
  KprpcController? _kprpc;

  /// The Kee connection for the widgets (see [KeeControllerScope]). Filled in once the controller has started, because
  /// the web connection state only exists from then on.
  final ValueNotifier<KprpcController?> _keeController = ValueNotifier(null);

  /// Starts the Kee connection after the first frame that has the navigator. The navigator is not always there after
  /// the very first frame: `Localizations` builds nothing below it until the asynchronous [CurrentStrings.delegate] has
  /// loaded, which on the web takes longer than one frame. So each later frame looks again until it is there. That frame
  /// comes by itself, because the strings finishing loading rebuilds the app.
  void _scheduleKprpcInit() {
    final capabilities = PlatformCapabilities.current;
    if (!capabilities.supportsKeeEventBridge && !capabilities.supportsKeeWebSocketServer) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _kprpc != null) return;
      final context = widget.navigatorKey.currentState?.overlay?.context;
      if (context == null || !context.mounted) {
        _scheduleKprpcInit();
        return;
      }
      unawaited(_initKprpc(context));
    });
  }

  Future<void> _initKprpc(BuildContext context) async {
    final controller = _kprpc = KprpcController(
      vaultCubit: BlocProvider.of<VaultCubit>(context),
      accountCubit: accountCubit,
      entryCubit: entryCubit,
      generatorProfilesCubit: generatorProfilesCubit,
      delegate: KeeUiDelegate(navigatorKey: widget.navigatorKey, window: _desktopWindow?.window),
      settings: const FlutterKprpcSettingsSource(),
      tabCoordinator: _tabCoordinator,
      tabCoordinatorStarted: _tabCoordinatorStart,
    );
    try {
      await controller.start();
    } catch (e, st) {
      l.e('The Kee connection could not start', error: e, stackTrace: st);
    }
    _keeController.value = controller;
  }

  /// The SSH agent (plan "Wiring"). Built like the Kee connection: after the first frame, on platforms that have one. Its
  /// listener starts only when the agent is enabled in the settings.
  SshAgentController? _sshAgent;
  SshAgentNotifier? _sshAgentNotifier;
  SshKeyRegistry? _sshAgentRegistry;
  VaultCubitSshAgentPort? _sshAgentPort;

  /// The agent for the widgets (see [SshAgentScope]). Filled in once the controller has started.
  final ValueNotifier<SshAgentController?> _sshAgentController = ValueNotifier(null);

  /// Starts the SSH agent after the first frame that has the navigator (the same wait as [_scheduleKprpcInit]).
  void _scheduleSshAgentInit() {
    if (!PlatformCapabilities.current.supportsSshAgent) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _sshAgent != null) return;
      final context = widget.navigatorKey.currentState?.overlay?.context;
      if (context == null || !context.mounted) {
        _scheduleSshAgentInit();
        return;
      }
      unawaited(_initSshAgent(context));
    });
  }

  Future<void> _initSshAgent(BuildContext context) async {
    final notifier = _sshAgentNotifier = createSshAgentNotifier(
      focusWindow: () async => _desktopWindow?.window.focus(),
    );
    final delegate = SshAgentUiDelegateImpl(
      navigatorKey: widget.navigatorKey,
      window: _desktopWindow?.window,
      notifier: notifier,
    );
    final port = _sshAgentPort = VaultCubitSshAgentPort(
      vaultCubit: BlocProvider.of<VaultCubit>(context),
      entryCubit: entryCubit,
      ui: SshAgentDelegateActions(delegate),
    );
    // The native signer when its library loads and passes the known-answer self-test, else the Dart one (plan D6).
    final signer = await createSshSigner();
    if (!mounted) {
      port.dispose();
      return;
    }
    final registry = _sshAgentRegistry = SshKeyRegistry(port: port, signer: signer);
    final controller = _sshAgent = SshAgentController(
      port: port,
      registry: registry,
      delegate: delegate,
      settings: const FlutterSshAgentSettingsSource(),
    );
    try {
      await controller.start();
    } catch (e, st) {
      l.e('The SSH agent could not start', error: e, stackTrace: st);
    }
    if (!mounted) return;
    _sshAgentController.value = controller;
  }

  /// Saves any changes locally and locks the vault before the process ends (see [lockForQuit]).
  Future<bool> _lockForQuit() => lockForQuit(
    autoLock: _autoLock,
    state: () {
      final context = widget.navigatorKey.currentState?.overlay?.context;
      if (context == null || !context.mounted) return QuitVaultState.noUi;
      final state = BlocProvider.of<VaultCubit>(context).state;
      final busy = state is VaultSaving || state is VaultRefreshing;
      return busy ? QuitVaultState.busy : QuitVaultState.idle;
    },
  );

  /// Runs once the decision to quit has been made, however the quit goes (see `DesktopWindowController.beforeExit`).
  /// The Kee extension is told that the app is exiting (EXITING, plan K4 step 7), and temporary attachment copies are
  /// removed. A quit that the user cancels never gets here, so the extension is not told of an exit that does not happen.
  Future<void> _beforeExit() async {
    _kprpc?.notifyExiting();
    await _sshAgent?.notifyExiting();
    await AttachmentOpener.instance.deleteTemporaryCopies();
  }

  Future<bool> _confirmQuitAnyway() async {
    final context = widget.navigatorKey.currentState?.overlay?.context;
    // Without a user interface there is nobody to ask and no vault can be open (an open vault needs the screens that
    // unlocked it), so the only sensible answer is to let the close go ahead. [lockForQuit] has already refused to claim
    // that anything was saved, so this is an explicit "quit without saving", not a silent success.
    if (context == null || !context.mounted) return true;
    final str = S.of(context);
    return DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: str.quitAnywayTitle,
        content: str.quitAnywayContent,
        positiveButtonText: str.quitAnywayConfirm,
        negativeButtonText: str.quitAnywayKeepOpen,
      ),
    );
  }

  void _initIdleLock() {
    _idleLock = IdleLockController(
      lock: _autoLock,
      settings: idleLockSettingsFromAppSettings,
      osLockSignal: PlatformCapabilities.current.supportsOsLockSignal ? osLockSignal() : null,
    )..recordActivity();
    IdleActivity.onActivity = _idleLock!.recordActivity;
    HardwareKeyboard.instance.addHandler(_onKeyActivity);
    installUnloadGuard(() {
      final context = widget.navigatorKey.currentState?.overlay?.context;
      return context != null && context.mounted && BlocProvider.of<VaultCubit>(context).hasUnsavedChanges;
    });
  }

  bool _onKeyActivity(KeyEvent event) {
    _idleLock?.recordActivity();
    return false;
  }

  Future<bool> _autoLock() async {
    final navigator = widget.navigatorKey.currentState;
    final context = navigator?.overlay?.context;
    if (navigator == null || context == null || !context.mounted) return true;
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    if (vaultCubit.state is VaultLoaded) {
      // Closes the entry editor and any dialogs. An entry with unsaved changes is kept as it is closed. The pause
      // lets that finish before the vault is locked.
      navigator.popUntil((route) => route.isFirst);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return await vaultCubit.autoLock();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_onKeyActivity);
    IdleActivity.onActivity = null;
    _idleLock?.dispose();
    _updateController?.dispose();
    unawaited(_returningVisitorSubscription?.cancel());
    unawaited(_analyticsPingsSubscription?.cancel());
    _tabCoordinator?.dispose();
    _kprpc?.dispose();
    _keeController.dispose();
    _sshAgent?.dispose();
    _sshAgentRegistry?.dispose();
    _sshAgentPort?.dispose();
    _sshAgentNotifier?.dispose();
    _sshAgentController.dispose();
    _desktopWindow?.dispose();
    _startupLinkHandler?.dispose();
    if (KeeVaultPlatform.isAndroid) unawaited(_receiveIntentSubscription?.cancel());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    l.t('App State: $state');
    _idleLock?.onLifecycleChange(state);
    _analyticsPings.onLifecycleChange(state);
    // The user may have just changed their subscription in the Chargebee portal. On the web, returning to the tab is
    // reported as a resume too.
    if (state == AppLifecycleState.resumed && accountManagementLauncher.portalRecentlyOpened) {
      unawaited(accountCubit.refreshSubscriptionStatus());
    }
  }

  StreamSubscription? _receiveIntentSubscription;
  StreamSubscription<AccountState>? _returningVisitorSubscription;
  final AnalyticsPingGate _analyticsPings = AnalyticsPingGate();
  StreamSubscription<VaultState>? _analyticsPingsSubscription;

  void _initReceiveIntentSubscription() async {
    _receiveIntentSubscription = ri.ReceiveIntent.receivedIntentStream.listen(
      (ri.Intent? intent) {
        l.d('Received intent: $intent');
        _handleAutofillIntent(intent);
      },
      onError: (err) {
        l.e('intent error: $err');
      },
    );

    final initialIntent = await ri.ReceiveIntent.getInitialIntent();
    if (initialIntent != null && initialIntent.isNotNull) {
      l.d('Received initial intent: $initialIntent');
      _handleAutofillIntent(initialIntent);
    }
  }

  void _handleAutofillIntent(ri.Intent? intent) {
    final navigator = widget.navigatorKey.currentState;
    final navContext = navigator?.overlay?.context;
    if (navContext == null) {
      l.e('Nav context unexpectedly missing. Autofill navigation is likely to fail in strange ways.');
      return;
    }
    if (!navContext.mounted) {
      l.e('Nav context unexpectedly unmounted. Autofill navigation is likely to fail in strange ways.');
      return;
    }
    final mode = intent?.extra?['autofill_mode'];
    if (mode?.startsWith('/autofill') ?? false) {
      unawaited(
        BlocProvider.of<AutofillCubit>(navContext).refresh(dialogHeaderText: S.of(navContext).autofillDialogHeader),
      );
    }
  }

  /// Any input counts as the user being present, for the idle auto-lock. Without that setting the tree is unchanged.
  Widget _trackActivity(Widget child) {
    final idleLock = _idleLock;
    if (idleLock == null) return child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => idleLock.recordActivity(),
      onPointerMove: (_) => idleLock.recordActivity(),
      onPointerHover: (_) => idleLock.recordActivity(),
      onPointerSignal: (_) => idleLock.recordActivity(),
      child: child,
    );
  }

  Kv1RecoveryCubit _createKv1RecoveryCubit(VaultCubit vaultCubit) {
    final data = Kv1Data.browser();
    final records = Kv1RecoveryRecords(Kv1RecoveryRecordStore.browser());
    return Kv1RecoveryCubit(
      vault: vaultCubit,
      data: data,
      records: records,
      cleanup: Kv1LegacyCleanup(data: data, records: records),
      resetSignals: vaultCubit.stream.where((s) => s is VaultInitial || s is VaultLocalFileCredentialsRequired),
    );
  }

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => AppSettingsCubit(),
      child: BlocBuilder<AppSettingsCubit, AppSettingsState>(
        builder: (context, appSettingsState) {
          return MultiBlocProvider(
            providers: [
              RepositoryProvider.value(value: accountManagementLauncher),
              RepositoryProvider.value(value: accountResetService),
              RepositoryProvider.value(value: messagesService),
              BlocProvider(
                create: (context) {
                  final vaultCubit = VaultCubit(
                    userRepo,
                    quickUnlocker,
                    RemoteVaultRepository(userService, storageService),
                    LocalVaultRepository(quickUnlocker),
                    entryCubit,
                    () => autofillCubit.isAutofilling() || autofillCubit.isAutofillSaving(),
                    generatorProfilesCubit,
                    accountCubit,
                    autocompleteCubit,
                    onFreeVaultSaved: KeeVaultPlatform.isWeb
                        ? () => unawaited(BlocProvider.of<AppSettingsCubit>(context).freeVaultModified())
                        : null,
                    onVaultSaved: () => _idleLock?.recordActivity(),
                  );
                  // The vault is the source of truth for the password generator presets: edits go into the open vault
                  generatorProfilesCubit.vaultWriter = vaultCubit.storeGeneratorPresets;
                  // Locking leaves the account signed in, so the portal checks the vault itself
                  accountManagementLauncher.isVaultLocked = () => vaultCubit.isLocked;
                  _analyticsPings.vaultOpen = vaultCubit.state is VaultLoaded;
                  unawaited(_analyticsPingsSubscription?.cancel());
                  _analyticsPingsSubscription = vaultCubit.stream.listen(
                    (s) => _analyticsPings.vaultOpen = s is VaultLoaded,
                  );
                  return vaultCubit;
                },
              ),
              BlocProvider(create: (context) => accountCubit),
              BlocProvider(create: (context) => _createKv1RecoveryCubit(context.read<VaultCubit>())),
              BlocProvider(
                create: (context) => Kv1WelcomeCubit(data: Kv1Data.browser(), store: Kv1WelcomeRecordStore.browser()),
              ),
              BlocProvider(create: (context) => entryCubit),
              BlocProvider(create: (context) => FilterCubit()),
              BlocProvider(create: (context) => SortCubit()),
              BlocProvider(create: (context) => autofillCubit),
              BlocProvider(create: (context) => generatorProfilesCubit),
              BlocProvider(create: (context) => InteractionCubit()),
              BlocProvider(create: (context) => AppRatingCubit()),
              BlocProvider(create: (context) => autocompleteCubit),
            ],
            child: InAppMessengerWidget(
              appSettingsState: appSettingsState,
              navigatorKey: widget.navigatorKey,
              child: _trackActivity(
                GestureDetector(
                  onTap: () {
                    // Tapping empty space closes the keyboard. A focus scope holding the focus is left alone because
                    // moving the focus out of the wide vault layout's scope would disable its keyboard shortcuts.
                    final focus = FocusManager.instance.primaryFocus;
                    if (focus != null && focus is! FocusScopeNode) focus.unfocus();
                  },
                  child: MaterialApp(
                    debugShowCheckedModeBanner: false,
                    localizationsDelegates: const [CurrentStrings.delegate, ...GlobalMaterialLocalizations.delegates],
                    navigatorKey: widget.navigatorKey,
                    supportedLocales: S.supportedLocales,
                    title: 'Kee Vault',
                    theme: AppTheme.light,
                    darkTheme: AppTheme.dark,
                    themeMode: (appSettingsState as AppSettingsBasic).themeMode,
                    onGenerateRoute: AppConfig.router.generator,
                    initialRoute: Routes.root,
                    // A browser may be reloaded or opened on any address (the URL fragment follows the visible screen),
                    // but the vault is locked at startup so only the start screen makes sense. Without this the
                    // platform's default route name wins over initialRoute.
                    onGenerateInitialRoutes: KeeVaultPlatform.isWeb
                        ? (String initialRoute) => [AppConfig.router.generator(const RouteSettings(name: '/'))!]
                        : null,
                    navigatorObservers: [matomoLocalObserver],
                    builder: (BuildContext context, Widget? child) {
                      // This prevents third-party dependency runtime crashes. TODO: Review in mid-2027.
                      final bridged = KeeControllerScope(
                        holder: _keeController,
                        child: SshAgentScope(
                          holder: _sshAgentController,
                          child: KeeVaultPlatform.isWindows
                              ? WindowThemeSync(
                                  mode: appSettingsState.themeMode,
                                  child: MaterialUiCompatibilityBridge(child: child!),
                                )
                              : MaterialUiCompatibilityBridge(child: child!),
                        ),
                      );
                      // Toasts are at most 1000 wide. Narrower windows keep the default snack bar layout.
                      // The Theme is there at every width: the tree above the navigator must keep its shape when the
                      // window is resized, or what is below it (the navigator, with every open page) is rebuilt.
                      final capped = Theme(
                        data: withCappedToastWidth(Theme.of(context), MediaQuery.sizeOf(context).width),
                        child: bridged,
                      );
                      final tabs = _tabCoordinator;
                      if (!KeeVaultPlatform.isWeb || tabs == null) return capped;
                      return WebStatusOverlay(
                        connectivity: ConnectivityMonitor.instance,
                        tabRole: tabs.role,
                        onUseHere: tabs.useHere,
                        updateReady: _updateController?.updateReady,
                        onRestart: _applyUpdate,
                        child: capped,
                      );
                    },
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
