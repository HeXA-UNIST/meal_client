import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meal_client/core/constants.dart';
import 'package:meal_client/features/notification/meal_notification_period.dart';
import 'package:meal_client/features/notification/notification_platform.dart';
import 'package:meal_client/features/notification/notification_scheduler.dart';
import 'package:meal_client/features/notification/notification_service.dart';
import 'package:meal_client/features/settings/bapu_settings.dart';
import 'package:meal_client/features/settings/notification/notification_settings_page.dart';
import 'package:meal_client/l10n/app_localizations.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Android 요일 선택 의미를 노출한다', (tester) async {
    final settings = await _pumpPage(
      tester,
      platform: MealNotificationPlatform.android,
      initialValues: {StorageKeys.notificationEnabled: true},
    );
    addTearDown(settings.dispose);

    expect(
      tester.getSemantics(find.bySemanticsLabel('월')),
      matchesSemantics(
        label: '월',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
      ),
    );

    await tester.tap(find.bySemanticsLabel('월'));
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.bySemanticsLabel('월')),
      matchesSemantics(
        label: '월',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasSelectedState: true,
        isSelected: false,
        hasTapAction: true,
      ),
    );
  });

  testWidgets('정확한 알람 권한을 거부하면 스위치를 끈 채 설정 이동 안내를 표시한다', (tester) async {
    final settings = await _pumpPage(
      tester,
      platform: MealNotificationPlatform.android,
      authorization:
          MealNotificationAuthorizationStatus.exactAlarmNotAuthorized,
    );
    addTearDown(settings.dispose);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    final l10n = lookupAppLocalizations(const Locale('ko'));
    expect(settings.notification.enabled, isFalse);
    expect(
      find.widgetWithText(SnackBar, l10n.exactAlarmPermissionRequired),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(SnackBarAction, l10n.openExactAlarmSettings),
      findsOneWidget,
    );
    expect(find.text(l10n.notificationPermissionDenied), findsNothing);
  });

  testWidgets('권한 복구 후 예약이 실패해도 공통 재시도 성공 시 실패 안내가 모두 사라진다', (tester) async {
    var authorization =
        MealNotificationAuthorizationStatus.exactAlarmNotAuthorized;
    var failSchedule = true;
    final settings = await _pumpPage(
      tester,
      platform: MealNotificationPlatform.android,
      initialValues: {StorageKeys.notificationEnabled: true},
      authorizationReader: () async => authorization,
      exactAlarmRequester: () async {
        authorization = MealNotificationAuthorizationStatus.enabled;
        return true;
      },
      schedule: (_, {required isCurrent}) async {
        if (failSchedule) throw StateError('일시적인 예약 실패');
      },
    );
    addTearDown(settings.dispose);
    await tester.pumpAndSettle();
    final l10n = lookupAppLocalizations(const Locale('ko'));
    await tester.tap(
      find.widgetWithText(TextButton, l10n.openExactAlarmSettings),
    );
    await tester.pumpAndSettle();
    expect(settings.notificationSyncFailed, isTrue);
    expect(find.text(l10n.notificationSyncFailed), findsOneWidget);

    failSchedule = false;
    final retryRow = find.widgetWithText(ListTile, l10n.notificationSyncFailed);
    await tester.tap(
      find.descendant(
        of: retryRow,
        matching: find.widgetWithText(TextButton, l10n.retry),
      ),
    );
    await tester.pumpAndSettle();
    expect(settings.notification.enabled, isTrue);
    expect(
      settings.notificationAuthorizationStatus,
      MealNotificationAuthorizationStatus.enabled,
    );
    expect(settings.notificationSyncFailed, isFalse);
    expect(find.text(l10n.notificationSyncFailed), findsNothing);
    expect(find.text(l10n.exactAlarmNotificationsPaused), findsNothing);
  });

  testWidgets('마스터 스위치가 꺼지면 종속 컨트롤이 선택 상태는 유지한 채 모두 비활성이 된다', (tester) async {
    final settings = await _pumpPage(
      tester,
      platform: MealNotificationPlatform.android,
      initialValues: {
        // 알림은 꺼진 상태지만 아침 시간대는 선택해 둔 이력이 있다.
        '${StorageKeys.notificationPeriodTimePrefix}'
                '${MealNotificationPeriod.morning.name}':
            '7:30',
      },
    );
    addTearDown(settings.dispose);

    expect(settings.notification.enabled, isFalse);
    final l10n = lookupAppLocalizations(const Locale('ko'));

    // 요일 토글: 선택 상태는 남기고 탭 액션은 노출하지 않는다.
    expect(
      tester.getSemantics(find.bySemanticsLabel('월')),
      matchesSemantics(
        label: '월',
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
        hasSelectedState: true,
        isSelected: true,
      ),
    );

    // 선택해 둔 시간대 스위치는 켜진 상태로 보이되 조작할 수 없다.
    final morningRow = find.ancestor(
      of: find.text(l10n.breakfast),
      matching: find.byType(ListTile),
    );
    final morningSwitch = tester.widget<Switch>(
      find.descendant(of: morningRow, matching: find.byType(Switch)),
    );
    expect(morningSwitch.value, isTrue);
    expect(morningSwitch.onChanged, isNull);
    // activeTrackColor를 넘기면 disabled 기본색을 덮어써 켜진 색이 그대로 남는다.
    expect(morningSwitch.activeTrackColor, isNull);

    final morningDropdown = tester.widget<DropdownButton<TimeOfDay>>(
      find.descendant(
        of: morningRow,
        matching: find.byType(DropdownButton<TimeOfDay>),
      ),
    );
    expect(morningDropdown.onChanged, isNull);

    // 식당 칩은 전부 비활성이지만 선택 상태는 그대로다.
    final chips = tester.widgetList<FilterChip>(find.byType(FilterChip));
    expect(chips, isNotEmpty);
    for (final chip in chips) {
      expect(chip.onSelected, isNull);
    }
    expect(chips.where((chip) => chip.selected), isNotEmpty);

    // 상위 알림 스위치 자체는 계속 조작할 수 있어야 한다.
    final masterSwitch = tester.widget<Switch>(find.byType(Switch).first);
    expect(masterSwitch.onChanged, isNotNull);
    expect(masterSwitch.activeTrackColor, isNotNull);

    // 비활성 컨트롤을 탭해도 설정이 바뀌지 않는다.
    final daysBefore = settings.notification.days;
    final dormTypesBefore = settings.notification.dormMenuTypes;
    final alertTimesBefore = Map.of(settings.notification.alertTimes);

    await tester.tap(find.bySemanticsLabel('월'), warnIfMissed: false);
    await tester.tap(find.byType(FilterChip).first, warnIfMissed: false);
    await tester.tap(
      find.descendant(of: morningRow, matching: find.byType(Switch)),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();

    expect(settings.notification.days, daysBefore);
    expect(settings.notification.dormMenuTypes, dormTypesBefore);
    expect(settings.notification.alertTimes, alertTimesBefore);
    expect(settings.notification.enabled, isFalse);
  });

  testWidgets('알림을 켜둔 상태에서 시스템 권한이 꺼져 있으면 복구 경로가 노출된다', (tester) async {
    final settings = await _pumpPage(
      tester,
      platform: MealNotificationPlatform.android,
      initialValues: {StorageKeys.notificationEnabled: true},
      authorization: MealNotificationAuthorizationStatus.notAuthorized,
      permissionGranted: false,
    );
    addTearDown(settings.dispose);
    await tester.pump();

    final l10n = lookupAppLocalizations(const Locale('ko'));
    final recoveryTile = find.widgetWithIcon(
      ListTile,
      Icons.notifications_off_outlined,
    );
    expect(recoveryTile, findsOneWidget);
    expect(
      find.descendant(
        of: recoveryTile,
        matching: find.text(l10n.notificationPermissionUnavailable),
      ),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(TextButton, l10n.openSystemAppSettings),
      findsOneWidget,
    );
  });

  testWidgets('알림을 켜지 않았으면 권한 안내 섹션이 없고 토글 시 SnackBar로 안내한다', (tester) async {
    final settings = await _pumpPage(
      tester,
      platform: MealNotificationPlatform.android,
      authorization: MealNotificationAuthorizationStatus.notAuthorized,
      permissionGranted: false,
    );
    addTearDown(settings.dispose);
    await tester.pump();

    expect(
      find.widgetWithIcon(ListTile, Icons.notifications_off_outlined),
      findsNothing,
    );

    final l10n = lookupAppLocalizations(const Locale('ko'));
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();

    expect(settings.notification.enabled, isFalse);
    expect(
      find.widgetWithIcon(ListTile, Icons.notifications_off_outlined),
      findsNothing,
    );
    expect(find.text(l10n.notificationPermissionDenied), findsOneWidget);
    expect(
      find.widgetWithText(SnackBarAction, l10n.openSystemAppSettings),
      findsOneWidget,
    );
  });

  testWidgets('예약 실패를 권한 거부와 구분하고 다시 시도할 수 있다', (tester) async {
    var shouldFail = true;
    final settings = await _pumpPage(
      tester,
      platform: MealNotificationPlatform.android,
      schedule: (settings, {required isCurrent}) async {
        if (shouldFail) throw StateError('schedule failed');
      },
    );
    addTearDown(settings.dispose);

    final l10n = lookupAppLocalizations(const Locale('ko'));
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();

    expect(settings.notification.enabled, isFalse);
    expect(find.text(l10n.notificationSyncFailed), findsWidgets);
    expect(find.text(l10n.notificationPermissionDenied), findsNothing);

    final retryRow = find.ancestor(
      of: find.text(l10n.notificationSyncFailed),
      matching: find.byType(ListTile),
    );
    final retryButton = find.widgetWithText(SnackBarAction, l10n.retry);
    shouldFail = false;
    await tester.tap(retryButton);
    await tester.pumpAndSettle();

    expect(settings.notification.enabled, isTrue);
    expect(settings.notificationSyncFailed, isFalse);
    expect(retryRow, findsNothing);
  });

  testWidgets('알림 설정 스위치·드롭다운·헤더·동적 경고의 시맨틱을 노출한다', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final settings = await _pumpPage(
        tester,
        platform: MealNotificationPlatform.android,
        initialValues: {
          StorageKeys.notificationEnabled: true,
          '${StorageKeys.notificationPeriodTimePrefix}'
                  '${MealNotificationPeriod.morning.name}':
              '7:30',
        },
      );
      addTearDown(settings.dispose);
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('ko'));

      // 상단 "식단 알림" 행은 단일 토글 노드로 병합된다.
      final masterTile = find.widgetWithText(ListTile, l10n.mealNotifications);
      final masterData = tester.getSemantics(masterTile).getSemanticsData();
      expect(masterData.flagsCollection.isToggled.toBoolOrNull(), isTrue);
      expect(masterData.label, contains(l10n.mealNotifications));

      // 시간대별 스위치와 드롭다운은 시간대 라벨을 노출한다.
      final morningRow = find.ancestor(
        of: find.text(l10n.breakfast),
        matching: find.byType(ListTile),
      );
      final morningSwitchData = tester
          .getSemantics(
            find.descendant(of: morningRow, matching: find.byType(Switch)),
          )
          .getSemanticsData();
      expect(morningSwitchData.label, l10n.breakfast);
      expect(
        morningSwitchData.flagsCollection.isToggled.toBoolOrNull(),
        isTrue,
      );

      final morningDropdownData = tester
          .getSemantics(
            find.descendant(
              of: morningRow,
              matching: find.byType(DropdownButton<TimeOfDay>),
            ),
          )
          .getSemanticsData();
      expect(
        morningDropdownData.label,
        '${l10n.notificationPeriodTimeLabel(l10n.breakfast)}\n07:30',
      );
      expect(
        morningDropdownData.flagsCollection.isEnabled.toBoolOrNull(),
        isTrue,
      );

      // 섹션 소제목은 header 플래그를 가진다.
      final timesHeaderData = tester
          .getSemantics(find.text(l10n.notificationTimesLabel))
          .getSemanticsData();
      expect(timesHeaderData.flagsCollection.isHeader, isTrue);

      // 모든 시간대를 끄면 경고 문구가 liveRegion으로 노출되고 드롭다운은 비활성이 된다.
      await tester.tap(
        find.descendant(of: morningRow, matching: find.byType(Switch)),
      );
      await tester.pumpAndSettle();
      final disabledDropdownData = tester
          .getSemantics(
            find.descendant(
              of: morningRow,
              matching: find.byType(DropdownButton<TimeOfDay>),
            ),
          )
          .getSemanticsData();
      expect(
        disabledDropdownData.flagsCollection.isEnabled.toBoolOrNull(),
        isFalse,
      );
      final warningData = tester
          .getSemantics(find.text(l10n.notificationTimeSelectionRequired))
          .getSemanticsData();
      expect(warningData.flagsCollection.isLiveRegion, isTrue);
    } finally {
      semantics.dispose();
    }
  });
}

Future<BapuSettings> _pumpPage(
  WidgetTester tester, {
  required MealNotificationPlatform platform,
  Map<String, Object> initialValues = const {},
  MealNotificationAuthorizationStatus authorization =
      MealNotificationAuthorizationStatus.enabled,
  bool permissionGranted = true,
  NotificationAuthorizationStatusReader? authorizationReader,
  Future<bool> Function()? exactAlarmRequester,
  MealNotificationScheduler? schedule,
}) async {
  SharedPreferences.setMockInitialValues(initialValues);
  final prefs = await SharedPreferences.getInstance();
  final settings = BapuSettings(
    prefs,
    notificationPlatform: platform,
    resumeListenerRegistrar: (_) => () {},
    notificationScheduleCoordinator: NotificationScheduleCoordinator(
      debounce: Duration.zero,
      schedule: schedule ?? (settings, {required isCurrent}) async {},
      cancel: () async {},
    ),
    notificationPermissionRequester: () async => permissionGranted,
    exactAlarmPermissionRequester: exactAlarmRequester ?? () async => false,
    notificationAuthorizationStatusReader:
        authorizationReader ?? () async => authorization,
  );

  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: settings,
      child: const MaterialApp(
        locale: Locale('ko'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: MealNotificationPage(),
      ),
    ),
  );
  return settings;
}
