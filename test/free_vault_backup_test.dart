import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/app_settings_cubit.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/web/free_vault_backup.dart';
import 'package:keevault/widgets/free_vault_backup_reminder.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestAccountCubit extends AccountCubit {
  _TestAccountCubit() : super(_Repo());
  void setState(AccountState state) => emit(state);
}

class _Repo implements UserRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final t0 = DateTime.utc(2026, 11, 2, 12);

  group('FreeVaultBackupPolicy', () {
    bool due({
      required Duration sinceExport,
      bool modified = true,
      bool denied = false,
      DateTime? remindAfter,
      bool exported = true,
    }) => FreeVaultBackupPolicy.isDue(
      now: t0,
      modifiedSinceExport: modified,
      persistenceDenied: denied,
      lastExportedAt: exported ? t0.subtract(sinceExport) : null,
      firstUnexportedChangeAt: exported ? null : t0.subtract(sinceExport),
      remindAfter: remindAfter,
    );

    test('nothing to back up when the vault has not changed since the last export', () {
      expect(due(sinceExport: const Duration(days: 100), modified: false), isFalse);
    });

    test('seven days after the last export when storage is protected or unknown', () {
      expect(due(sinceExport: const Duration(days: 6, hours: 23)), isFalse);
      expect(due(sinceExport: const Duration(days: 7)), isTrue);
    });

    test('three days when the browser refused to protect the storage', () {
      expect(due(sinceExport: const Duration(days: 2, hours: 23), denied: true), isFalse);
      expect(due(sinceExport: const Duration(days: 3), denied: true), isTrue);
    });

    test('a vault that was never exported counts from its first change, so a new vault does not nag at once', () {
      expect(due(sinceExport: const Duration(minutes: 5), exported: false), isFalse);
      expect(due(sinceExport: const Duration(days: 7), exported: false), isTrue);
    });

    test('remind me tomorrow suppresses the reminder until the snooze ends', () {
      final snooze = t0.add(const Duration(hours: 5));
      expect(due(sinceExport: const Duration(days: 30), remindAfter: snooze), isFalse);
      expect(due(sinceExport: const Duration(days: 30), remindAfter: t0.subtract(const Duration(seconds: 1))), isTrue);
    });

    test('no date to measure from means no reminder', () {
      expect(FreeVaultBackupPolicy.isDue(now: t0, modifiedSinceExport: true, persistenceDenied: false), isFalse);
    });
  });

  group('AppSettingsCubit free vault tracking', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await Settings.init(cacheProvider: SharePreferenceCache());
    });

    AppSettingsBasic basic(AppSettingsCubit c) => c.state as AppSettingsBasic;

    test('saving marks the vault as changed once, keeping the time of the first change', () async {
      final cubit = AppSettingsCubit();
      expect(basic(cubit).freeVaultModifiedSinceExport, isFalse);
      await cubit.freeVaultModified(now: t0);
      await cubit.freeVaultModified(now: t0.add(const Duration(days: 2)));
      expect(basic(cubit).freeVaultModifiedSinceExport, isTrue);
      expect(basic(cubit).freeVaultFirstUnexportedChangeAt, t0);
    });

    test('exporting clears the flag and the snooze, records the time, and survives a restart', () async {
      final cubit = AppSettingsCubit();
      await cubit.freeVaultModified(now: t0);
      await cubit.freeVaultRemindTomorrow(now: t0);
      expect(basic(cubit).freeVaultRemindAfter, t0.add(const Duration(days: 1)));
      await cubit.freeVaultExported(now: t0.add(const Duration(hours: 1)));
      expect(basic(cubit).freeVaultModifiedSinceExport, isFalse);
      expect(basic(cubit).freeVaultRemindAfter, isNull);
      expect(basic(cubit).freeVaultFirstUnexportedChangeAt, isNull);

      final restarted = AppSettingsCubit();
      expect(basic(restarted).freeVaultLastExportedAt, t0.add(const Duration(hours: 1)));
      expect(basic(restarted).freeVaultModifiedSinceExport, isFalse);
      expect(basic(restarted).freeVaultRemindAfter, isNull);
    });

    test('the browser storage answer is remembered', () async {
      final cubit = AppSettingsCubit();
      expect(basic(cubit).webStoragePersistent, isNull);
      await cubit.recordWebStoragePersistence(false);
      expect(basic(AppSettingsCubit()).webStoragePersistent, isFalse);
    });
  });

  group('FreeVaultBackupReminder', () {
    late AppSettingsCubit settings;
    late _TestAccountCubit account;

    setUp(() async {
      await CurrentStrings.load(const Locale('en'));
      SharedPreferences.setMockInitialValues({});
      await Settings.init(cacheProvider: SharePreferenceCache());
      settings = AppSettingsCubit();
      account = _TestAccountCubit();
    });

    Future<void> pump(WidgetTester tester, {DateTime? now}) async {
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<AppSettingsCubit>.value(value: settings),
            BlocProvider<AccountCubit>.value(value: account),
          ],
          child: MaterialApp(
            localizationsDelegates: const [S.delegate],
            supportedLocales: S.supportedLocales,
            home: Scaffold(body: FreeVaultBackupReminder(clock: () => now ?? t0)),
          ),
        ),
      );
    }

    testWidgets('appears for a free user with an old unexported change and can be snoozed', (tester) async {
      account.setState(AccountLocalOnly());
      await settings.freeVaultModified(now: t0.subtract(const Duration(days: 8)));
      await pump(tester);
      expect(find.byType(MaterialBanner), findsOneWidget);
      expect(find.textContaining('create a Kee Vault account'), findsOneWidget);
      expect(find.text('Export backup now'), findsOneWidget);

      await tester.tap(find.text('Remind me tomorrow'));
      await tester.pumpAndSettle();
      expect(find.byType(MaterialBanner), findsNothing);
    });

    testWidgets('uses the stronger wording and the shorter interval when the browser refused persistence', (
      tester,
    ) async {
      account.setState(AccountLocalOnly());
      await settings.recordWebStoragePersistence(false);
      await settings.freeVaultModified(now: t0.subtract(const Duration(days: 4)));
      await pump(tester);
      expect(find.textContaining('has not promised to keep it'), findsOneWidget);
    });

    testWidgets('stays hidden for a recent change, and for people with an account', (tester) async {
      account.setState(AccountLocalOnly());
      await settings.freeVaultModified(now: t0.subtract(const Duration(days: 1)));
      await pump(tester);
      expect(find.byType(MaterialBanner), findsNothing);

      account.setState(AccountUnknown());
      await settings.freeVaultModified(now: t0.subtract(const Duration(days: 30)));
      await pump(tester);
      expect(find.byType(MaterialBanner), findsNothing);
    });
  });
}
