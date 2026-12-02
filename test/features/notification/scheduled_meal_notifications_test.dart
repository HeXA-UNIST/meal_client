import 'package:material_ui/material_ui.dart' show TimeOfDay;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:meal_client/core/constants.dart';
import 'package:meal_client/domain/meal.dart';
import 'package:meal_client/features/notification/scheduled_meal_notifications.dart';
import 'package:meal_client/features/notification/meal_notification_period.dart';
import 'package:meal_client/features/notification/notification_scheduler.dart';
import 'package:meal_client/features/notification/notification_service.dart';
import 'package:meal_client/features/settings/notification/notification_settings.dart';
import 'package:meal_client/l10n/app_localizations_ko.dart';
import 'package:meal_client/l10n/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('기기 시간대와 day/night 경계에서 KST 대상 날짜를 보존한다', () {
    final targetDate = DateTime.utc(2026, 3, 30);
    for (final offsetHours in [-8, 0, 9, 13]) {
      for (final period in MealNotificationPeriod.values) {
        final fireInstant = fireInstantForTarget(
          period: period,
          targetKstDate: targetDate,
          alertTime: period.defaultSlot,
          localDateTimeFactory: (year, month, day, hour, minute) =>
              DateTime.utc(
                year,
                month,
                day,
                hour,
                minute,
              ).subtract(Duration(hours: offsetHours)),
        );

        expect(notificationTargetDateFor(period, fireInstant), targetDate);
      }
    }
  });

  test('고유 ID로 시간순 전체 슬롯만 예약 한도에 담는다', () {
    final currentWeek = _fullWeekWithMenus();
    final settings = NotificationSettings(
      enabled: true,
      alertTimes: const {
        MealNotificationPeriod.morning: TimeOfDay(hour: 8, minute: 0),
        MealNotificationPeriod.lunch: TimeOfDay(hour: 11, minute: 0),
      },
      cafeterias: Cafeteria.values.toSet(),
      dormMenuTypes: DormMenuType.values.toSet(),
      days: DayOfWeek.values.toSet(),
    );

    List<ScheduledMealNotification> build() => buildMealNotificationBatch(
      settings: settings,
      l10n: AppLocalizationsKo(),
      now: DateTime(2026, 7, 19, 10),
      currentWeek: (
        startDate: DateTime.utc(2026, 7, 20),
        weekMeal: currentWeek,
      ),
      maxNotifications: 5,
    );

    final first = build();
    final second = build();
    expect(first, hasLength(4));
    expect(first.map((item) => item.id).toSet(), hasLength(4));
    expect(
      first.every((item) => isScheduledMealNotificationId(item.id)),
      isTrue,
    );
    final requestsPerSlot = <DateTime, int>{};
    for (final item in first) {
      requestsPerSlot.update(
        item.fireInstant,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    expect(requestsPerSlot.values, everyElement(4));
    expect(
      first.map((item) => item.fireInstant),
      orderedEquals(first.map((item) => item.fireInstant).toList()..sort()),
    );
    expect(second.map((item) => item.id), first.map((item) => item.id));
  });

  test('두 플랫폼이 공유하는 64개 한도에서 전체 슬롯만 유지한다', () {
    final week = _fullWeekWithMenus();
    final settings = NotificationSettings(
      enabled: true,
      alertTimes: const {
        MealNotificationPeriod.morning: TimeOfDay(hour: 8, minute: 0),
        MealNotificationPeriod.lunch: TimeOfDay(hour: 11, minute: 0),
      },
      cafeterias: Cafeteria.values.toSet(),
      dormMenuTypes: DormMenuType.values.toSet(),
      days: DayOfWeek.values.toSet(),
    );
    final current = (startDate: DateTime.utc(2026, 7, 20), weekMeal: week);
    final next = (startDate: DateTime.utc(2026, 7, 27), weekMeal: week);

    final batch = buildMealNotificationBatch(
      settings: settings,
      l10n: AppLocalizationsKo(),
      now: DateTime(2026, 7, 19, 10),
      currentWeek: current,
      nextWeek: next,
    );

    expect(batch, hasLength(kMaxScheduledMealNotifications));
    final requestsPerSlot = <DateTime, int>{};
    for (final notification in batch) {
      requestsPerSlot.update(
        notification.fireInstant,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    expect(requestsPerSlot.values, everyElement(4));
  });

  group('예약 알림 pending reconciliation', () {
    final enabledSettings = NotificationSettings(
      enabled: true,
      alertTimes: const {
        MealNotificationPeriod.lunch: TimeOfDay(hour: 11, minute: 0),
      },
      cafeterias: const {Cafeteria.student},
      dormMenuTypes: const {},
      days: const {DayOfWeek.mon},
    );

    test('같은 Android 예약은 유지하고 누락·본문 변경·재부팅 예약만 다시 등록한다', () async {
      SharedPreferences.setMockInitialValues({});
      final current = (
        startDate: DateTime.utc(2026, 7, 20),
        weekMeal: _fullWeekWithMenus(),
      );
      final now = DateTime.utc(2026, 7, 19);
      final l10n = AppLocalizationsKo();
      final expected = buildMealNotificationBatch(
        settings: enabledSettings,
        l10n: l10n,
        now: now,
        currentWeek: current,
      ).single;
      PendingNotificationRequest request({String? body, String? payload}) =>
          PendingNotificationRequest(
            expected.id,
            expected.title,
            body ?? expected.body,
            payload ??
                androidMealNotificationSchedulePayload(
                  fireInstant: expected.fireInstant,
                  channelName: l10n.mealNotifications,
                  alarmGeneration: '',
                ),
          );
      var pending = [request()];
      final upserted = <ScheduledMealNotification>[];
      Future<void> reconcile({bool force = false}) =>
          reconcileScheduledMealNotifications(
            settings: enabledSettings,
            forceReschedule: force,
            currentWeek: current,
            nowProvider: () => now,
            loadNextWeek: () async => null,
            l10n: l10n,
            readAuthorizationStatus: () async =>
                MealNotificationAuthorizationStatus.enabled,
            readAndroidPendingRequests: () async => pending,
            cancelPending: (_) async => fail('현재 예약을 취소하면 안 된다'),
            upsertNotification: (item) async => upserted.add(item),
          );
      await reconcile();
      expect(upserted, isEmpty);

      await reconcile(force: true);
      expect(upserted, [expected]);
      upserted.clear();

      pending = [];
      await reconcile();
      expect(upserted, [expected]);
      upserted.clear();

      for (final changed in [
        request(body: '이전 식단'),
        request(payload: '이전 예약 모드'),
        request(
          payload: androidMealNotificationSchedulePayload(
            fireInstant: expected.fireInstant.add(const Duration(hours: 1)),
            channelName: l10n.mealNotifications,
            alarmGeneration: '',
          ),
        ),
      ]) {
        pending = [changed];
        await reconcile();
        expect(upserted, [expected]);
        upserted.clear();
      }

      pending = [request()];
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        StorageKeys.androidMealAlarmGeneration,
        '재부팅 또는 권한 재허용',
      );
      await reconcile();
      expect(upserted, [expected]);
    });

    test('예약된 알림의 끼니가 휴무로 바뀌면 재조정에서 취소하고 다시 예약하지 않는다', () async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime.utc(2026, 7, 19);
      final l10n = AppLocalizationsKo();
      final openWeek = (
        startDate: DateTime.utc(2026, 7, 20),
        weekMeal: _weekWithLunchMenus({DayOfWeek.mon}),
      );
      final scheduled = buildMealNotificationBatch(
        settings: enabledSettings,
        l10n: l10n,
        now: now,
        currentWeek: openWeek,
      ).single;

      final closedWeekMeal = _weekWithLunchMenus({DayOfWeek.mon});
      closedWeekMeal[DayOfWeek.mon][MealOfDay.lunch][Cafeteria.student]
        ..clear()
        ..add(
          Meal(
            sections: const [
              MealSection(
                type: MealSectionType.regular,
                menu: [MealMenuItem(ko: '개천절')],
              ),
            ],
            isClosed: true,
          ),
        );
      final canceled = <int>[];
      final upserted = <ScheduledMealNotification>[];
      await reconcileScheduledMealNotifications(
        settings: enabledSettings,
        currentWeek: (
          startDate: DateTime.utc(2026, 7, 20),
          weekMeal: closedWeekMeal,
        ),
        nowProvider: () => now,
        loadNextWeek: () async => null,
        l10n: l10n,
        readAuthorizationStatus: () async =>
            MealNotificationAuthorizationStatus.enabled,
        readPendingIds: () async => [scheduled.id],
        cancelPending: (id) async => canceled.add(id),
        upsertNotification: (item) async => upserted.add(item),
      );

      expect(canceled, [scheduled.id]);
      expect(upserted, isEmpty);
    });

    test('같은 식단도 시간이 지나면 기존 예약을 유지하면서 64개 예약 범위를 보충한다', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = enabledSettings.copyWith(
        alertTimes: {
          for (final period in MealNotificationPeriod.values)
            period: period.defaultSlot,
        },
        cafeterias: Cafeteria.values.toSet(),
        dormMenuTypes: DormMenuType.values.toSet(),
        days: DayOfWeek.values.toSet(),
      );
      final current = (
        startDate: DateTime.utc(2026, 7, 20),
        weekMeal: _fullWeekWithMenus(),
      );
      final next = (
        startDate: DateTime.utc(2026, 7, 27),
        weekMeal: _fullWeekWithMenus(),
      );
      final l10n = AppLocalizationsKo();
      List<ScheduledMealNotification> batch(DateTime now) =>
          buildMealNotificationBatch(
            settings: settings,
            l10n: l10n,
            now: now,
            currentWeek: current,
            nextWeek: next,
          );
      final before = batch(DateTime.utc(2026, 7, 19));
      final now = DateTime.utc(2026, 7, 21, 6);
      final remaining = before
          .where((item) => item.fireInstant.isAfter(now))
          .toList();
      final remainingIds = remaining.map((item) => item.id).toSet();
      final added = <ScheduledMealNotification>[];
      expect(before, hasLength(64));
      expect(remaining.length, lessThan(64));
      await reconcileScheduledMealNotifications(
        settings: settings,
        currentWeek: current,
        nextWeek: next,
        nowProvider: () => now,
        l10n: l10n,
        readAuthorizationStatus: () async =>
            MealNotificationAuthorizationStatus.enabled,
        readAndroidPendingRequests: () async => [
          for (final item in remaining)
            PendingNotificationRequest(
              item.id,
              item.title,
              item.body,
              androidMealNotificationSchedulePayload(
                fireInstant: item.fireInstant,
                channelName: l10n.mealNotifications,
                alarmGeneration: '',
              ),
            ),
        ],
        cancelPending: (_) async => fail('남은 예약을 취소하면 안 된다'),
        upsertNotification: (item) async => added.add(item),
      );
      expect(added, isNotEmpty);
      final addedIds = added.map((item) => item.id).toSet();
      expect(addedIds.intersection(remainingIds), isEmpty);
      expect({...remainingIds, ...addedIds}, hasLength(64));
      expect(
        added.every(
          (item) => item.fireInstant.isAfter(before.last.fireInstant),
        ),
        isTrue,
      );
    });

    test('저장 언어가 잘못되면 기존 예약을 변경하지 않고 실패한다', () async {
      SharedPreferences.setMockInitialValues({StorageKeys.locale: 'ja'});
      final canceled = <int>[];
      final upserted = <int>[];
      await expectLater(
        reconcileScheduledMealNotifications(
          settings: enabledSettings,
          currentWeek: (
            startDate: DateTime.utc(2026, 7, 20),
            weekMeal: WeekMeal.empty(),
          ),
          nowProvider: () => DateTime.utc(2026, 7, 19),
          loadNextWeek: () async => null,
          readAuthorizationStatus: () async =>
              MealNotificationAuthorizationStatus.enabled,
          readPendingIds: () async => [_ownedId(DateTime.utc(2026, 7, 20))],
          cancelPending: (id) async => canceled.add(id),
          upsertNotification: (item) async => upserted.add(item.id),
        ),
        throwsStateError,
      );
      expect(canceled, isEmpty);
      expect(upserted, isEmpty);
    });

    test('업데이트 후 첫 실행 전에도 언어를 저장하지 않고 알림을 예약한다', () async {
      SharedPreferences.setMockInitialValues({});
      final upserted = <int>[];
      await reconcileScheduledMealNotifications(
        settings: enabledSettings,
        currentWeek: (
          startDate: DateTime.utc(2026, 7, 20),
          weekMeal: _weekWithLunchMenus({DayOfWeek.mon}),
        ),
        nowProvider: () => DateTime.utc(2026, 7, 19),
        loadNextWeek: () async => null,
        readAuthorizationStatus: () async =>
            MealNotificationAuthorizationStatus.enabled,
        readPendingIds: () async => [],
        cancelPending: (_) async {},
        upsertNotification: (item) async => upserted.add(item.id),
      );
      expect(upserted, [_ownedId(DateTime.utc(2026, 7, 20))]);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(StorageKeys.locale), isFalse);
    });

    test('정확한 알람 권한이 없으면 식단 캐시 조회 없이 기존 식단 예약만 취소한다', () async {
      final owned = _ownedId(DateTime.utc(2026, 7, 20));
      final canceled = <int>[];
      await reconcileScheduledMealNotifications(
        settings: enabledSettings,
        readAuthorizationStatus: () async =>
            MealNotificationAuthorizationStatus.exactAlarmNotAuthorized,
        readPendingIds: () async => [owned, 99],
        cancelPending: (id) async => canceled.add(id),
        loadCurrentWeek: () async => throw StateError('캐시를 조회하면 안 된다'),
        upsertNotification: (_) async => throw StateError('예약하면 안 된다'),
      );
      expect(canceled, [owned]);
    });

    test('권한 또는 현재 주 데이터가 없으면 기존 pending을 보존한다', () async {
      var touchedData = false;
      await reconcileScheduledMealNotifications(
        settings: enabledSettings,
        readAuthorizationStatus: () async =>
            MealNotificationAuthorizationStatus.notAuthorized,
        loadCurrentWeek: () async {
          touchedData = true;
          return null;
        },
        readPendingIds: () async {
          touchedData = true;
          return const [];
        },
      );
      expect(touchedData, isFalse);

      final canceled = <int>[];
      await reconcileScheduledMealNotifications(
        settings: enabledSettings,
        readAuthorizationStatus: () async =>
            MealNotificationAuthorizationStatus.enabled,
        readPendingIds: () async => [_ownedId(DateTime.utc(2026, 7, 20))],
        cancelPending: (id) async => canceled.add(id),
        loadCurrentWeek: () async => null,
      );
      expect(canceled, isEmpty);
    });

    test('현재 주를 읽지 못해도 설정에서 해제한 식당 예약은 취소한다', () async {
      final date = DateTime.utc(2026, 7, 20);
      final student = _ownedId(date);
      final faculty = scheduledMealNotificationId(
        period: MealNotificationPeriod.lunch,
        contentId: 4,
        targetDate: date,
        alertTime: const TimeOfDay(hour: 11, minute: 0),
      );
      final canceled = <int>[];
      await reconcileScheduledMealNotifications(
        settings: NotificationSettings(
          enabled: true,
          alertTimes: const {
            MealNotificationPeriod.lunch: TimeOfDay(hour: 11, minute: 0),
          },
          cafeterias: const {Cafeteria.faculty},
          dormMenuTypes: const {},
          days: DayOfWeek.values.toSet(),
        ),
        readAuthorizationStatus: () async =>
            MealNotificationAuthorizationStatus.enabled,
        readPendingIds: () async => [student, faculty, 99],
        loadCurrentWeek: () async => null,
        cancelPending: (id) async => canceled.add(id),
        upsertNotification: (_) async => fail('본문 없이 새 예약을 만들면 안 된다'),
      );
      expect(canceled, [student]);
    });

    test('다음 주 실패 시 그 범위는 보존하고 다른 stale ID만 제거한다', () async {
      final nextWeekId = _ownedId(DateTime.utc(2026, 7, 27));
      final orphanedId = _ownedId(DateTime.utc(2026, 8, 3));
      final canceled = <int>[];

      await reconcileScheduledMealNotifications(
        settings: enabledSettings,
        currentWeek: (
          startDate: DateTime.utc(2026, 7, 20),
          weekMeal: WeekMeal.empty(),
        ),
        nowProvider: () => DateTime(2026, 7, 19, 10),
        readAuthorizationStatus: () async =>
            MealNotificationAuthorizationStatus.enabled,
        readPendingIds: () async => [nextWeekId, orphanedId, 42],
        cancelPending: (id) async => canceled.add(id),
        loadNextWeek: () async => null,
        upsertNotification: (_) async {},
        l10n: AppLocalizationsKo(),
      );

      expect(canceled, [orphanedId]);
    });

    test('다음 주 데이터가 없어도 현재 설정에서 해제한 pending은 취소한다', () async {
      final nextWeekId = _ownedId(DateTime.utc(2026, 7, 27));
      final canceled = <int>[];

      await reconcileScheduledMealNotifications(
        settings: enabledSettings.copyWith(
          cafeterias: const {Cafeteria.faculty},
        ),
        currentWeek: (
          startDate: DateTime.utc(2026, 7, 20),
          weekMeal: WeekMeal.empty(),
        ),
        nowProvider: () => DateTime(2026, 7, 19, 10),
        readAuthorizationStatus: () async =>
            MealNotificationAuthorizationStatus.enabled,
        readPendingIds: () async => [nextWeekId],
        cancelPending: (id) async => canceled.add(id),
        loadNextWeek: () async => null,
        upsertNotification: (_) async {},
        l10n: AppLocalizationsKo(),
      );

      expect(canceled, [nextWeekId]);
    });

    group('배달 대기 유예', () {
      final mondayLunchId = _ownedId(DateTime.utc(2026, 7, 20));
      final mondayLunchFireInstant = fireInstantForTarget(
        period: MealNotificationPeriod.lunch,
        targetKstDate: DateTime.utc(2026, 7, 20),
        alertTime: const TimeOfDay(hour: 11, minute: 0),
      );

      final dormKoreanLunchId = scheduledMealNotificationId(
        period: MealNotificationPeriod.lunch,
        contentId: 1,
        targetDate: DateTime.utc(2026, 7, 20),
        alertTime: const TimeOfDay(hour: 11, minute: 0),
      );

      Future<List<int>> reconcileAt(
        DateTime now, {
        NotificationSettings? settings,
        List<int>? pending,
      }) async {
        final canceled = <int>[];
        await reconcileScheduledMealNotifications(
          settings: settings ?? enabledSettings,
          currentWeek: (
            startDate: DateTime.utc(2026, 7, 20),
            weekMeal: _weekWithLunchMenus({DayOfWeek.mon}),
          ),
          nowProvider: () => now,
          readAuthorizationStatus: () async =>
              MealNotificationAuthorizationStatus.enabled,
          readPendingIds: () async => pending ?? [mondayLunchId],
          cancelPending: (id) async => canceled.add(id),
          loadNextWeek: () async => null,
          upsertNotification: (_) async {},
          l10n: AppLocalizationsKo(),
        );
        return canceled;
      }

      test('예약 시각 직후 재조정은 아직 배달되지 않은 pending을 남긴다', () async {
        expect(
          await reconcileAt(
            mondayLunchFireInstant.add(const Duration(seconds: 22)),
          ),
          isEmpty,
        );
      });

      test('임박한 pending은 새 언어로 갱신하고 지난 pending은 재예약하지 않는다', () async {
        final week = (
          startDate: DateTime.utc(2026, 7, 20),
          weekMeal: _weekWithLunchMenus({DayOfWeek.mon}),
        );
        final original = buildMealNotificationBatch(
          settings: enabledSettings,
          l10n: AppLocalizationsKo(),
          now: mondayLunchFireInstant.subtract(const Duration(minutes: 1)),
          currentWeek: week,
        ).single;
        final expected = buildMealNotificationBatch(
          settings: enabledSettings,
          l10n: AppLocalizationsEn(),
          now: mondayLunchFireInstant.subtract(const Duration(minutes: 1)),
          currentWeek: week,
        ).single;
        expect(expected.id, original.id);
        expect(expected.title, isNot(original.title));

        for (final seconds in [-20, 22]) {
          final canceled = <int>[];
          final scheduled = <ScheduledMealNotification>[];
          await reconcileScheduledMealNotifications(
            settings: enabledSettings,
            currentWeek: week,
            nowProvider: () =>
                mondayLunchFireInstant.add(Duration(seconds: seconds)),
            readAuthorizationStatus: () async =>
                MealNotificationAuthorizationStatus.enabled,
            readPendingIds: () async => [original.id],
            cancelPending: (id) async => canceled.add(id),
            loadNextWeek: () async => null,
            upsertNotification: (item) async => scheduled.add(item),
            maxNotifications: 1,
            l10n: AppLocalizationsEn(),
          );
          expect(canceled, isEmpty);
          expect(scheduled, seconds < 0 ? [expected] : isEmpty);
        }
      });

      test('유예가 끝나면 배달되지 않은 pending을 정리한다', () async {
        expect(
          await reconcileAt(
            mondayLunchFireInstant.add(
              kMealNotificationDeliveryGrace + const Duration(minutes: 1),
            ),
          ),
          [mondayLunchId],
        );
      });

      test('사용자가 끈 시간대는 유예 없이 취소한다', () async {
        expect(
          await reconcileAt(
            mondayLunchFireInstant.add(const Duration(seconds: 22)),
            settings: enabledSettings.copyWith(alertTimes: const {}),
          ),
          [mondayLunchId],
        );
      });

      test('사용자가 뺀 요일은 유예 없이 취소한다', () async {
        expect(
          await reconcileAt(
            mondayLunchFireInstant.add(const Duration(seconds: 22)),
            settings: enabledSettings.copyWith(days: const {DayOfWeek.tue}),
          ),
          [mondayLunchId],
        );
      });

      test('사용자가 해제한 식당은 유예 없이 취소한다', () async {
        expect(
          await reconcileAt(
            mondayLunchFireInstant.add(const Duration(seconds: 22)),
            settings: enabledSettings.copyWith(
              cafeterias: const {Cafeteria.faculty},
            ),
          ),
          [mondayLunchId],
        );
      });

      test('기숙사 메뉴 종류를 유지하면 유예 중 보존한다', () async {
        expect(
          await reconcileAt(
            mondayLunchFireInstant.add(const Duration(seconds: 22)),
            settings: enabledSettings.copyWith(
              dormMenuTypes: const {DormMenuType.korean},
            ),
            pending: [dormKoreanLunchId],
          ),
          isEmpty,
        );
      });

      test('사용자가 해제한 기숙사 메뉴 종류는 유예 없이 취소한다', () async {
        expect(
          await reconcileAt(
            mondayLunchFireInstant.add(const Duration(seconds: 22)),
            settings: enabledSettings.copyWith(
              dormMenuTypes: const {DormMenuType.halal},
            ),
            pending: [dormKoreanLunchId],
          ),
          [dormKoreanLunchId],
        );
      });

      test('더 이른 시각으로 변경하면 기존 시각의 pending을 보존하지 않는다', () async {
        final oldTimeId = scheduledMealNotificationId(
          period: MealNotificationPeriod.lunch,
          contentId: 3,
          targetDate: DateTime.utc(2026, 7, 20),
          alertTime: const TimeOfDay(hour: 11, minute: 30),
        );

        expect(
          await reconcileAt(
            mondayLunchFireInstant.subtract(const Duration(seconds: 20)),
            pending: [oldTimeId],
          ),
          [oldTimeId],
        );
      });
    });

    test('개별 cancel과 upsert 실패 뒤에도 안전한 나머지를 모두 시도한다', () async {
      final staleId = _ownedId(DateTime.utc(2026, 8, 3));
      final upserted = <int>[];

      await expectLater(
        reconcileScheduledMealNotifications(
          settings: enabledSettings.copyWith(
            days: {DayOfWeek.mon, DayOfWeek.tue},
          ),
          currentWeek: (
            startDate: DateTime.utc(2026, 7, 20),
            weekMeal: _weekWithLunchMenus({DayOfWeek.mon, DayOfWeek.tue}),
          ),
          nowProvider: () => DateTime(2026, 7, 19, 10),
          readAuthorizationStatus: () async =>
              MealNotificationAuthorizationStatus.enabled,
          readPendingIds: () async => [staleId],
          cancelPending: (_) async => throw StateError('cancel failed'),
          loadNextWeek: () async => null,
          upsertNotification: (notification) async {
            upserted.add(notification.id);
            if (upserted.length == 1) throw ArgumentError('upsert failed');
          },
          l10n: AppLocalizationsKo(),
        ),
        throwsStateError,
      );

      expect(upserted, hasLength(2));
    });
  });

  test('owned pending 취소는 개별 실패 뒤에도 나머지를 시도한다', () async {
    final canceled = <int>[];
    final first = _ownedId(DateTime.utc(2026, 7, 20));
    final second = _ownedId(DateTime.utc(2026, 7, 21));

    await expectLater(
      cancelAllPendingMealNotifications(
        readPendingIds: () async => [first, 42, second],
        cancelPending: (id) async {
          canceled.add(id);
          if (id == first) throw StateError('cancel failed');
        },
      ),
      throwsStateError,
    );
    expect(canceled, [first, second]);
  });
}

int _ownedId(DateTime targetDate) => scheduledMealNotificationId(
  period: MealNotificationPeriod.lunch,
  contentId: 3,
  targetDate: targetDate,
  alertTime: const TimeOfDay(hour: 11, minute: 0),
);

WeekMeal _weekWithLunchMenus(Set<DayOfWeek> days) {
  final week = WeekMeal.empty();
  for (final day in days) {
    final meals = week[day][MealOfDay.lunch];
    meals[Cafeteria.dormitory].addAll([_koreanMeal('한식'), _halalMeal('할랄')]);
    meals[Cafeteria.student].add(_meal('학생식'));
    meals[Cafeteria.faculty].add(_meal('교직원식'));
  }
  return week;
}

WeekMeal _fullWeekWithMenus() {
  final week = WeekMeal.empty();
  for (final day in DayOfWeek.values) {
    for (final mealOfDay in [MealOfDay.breakfast, MealOfDay.lunch]) {
      final meals = week[day][mealOfDay];
      meals[Cafeteria.dormitory].addAll([_koreanMeal('한식'), _halalMeal('할랄')]);
      meals[Cafeteria.student].add(_meal('학생식'));
      meals[Cafeteria.faculty].add(_meal('교직원식'));
    }
  }
  return week;
}

Meal _meal(String menu) => Meal.regular(menu: [MealMenuItem(ko: menu)]);

KoreanMeal _koreanMeal(String menu) => KoreanMeal(
  sections: [
    MealSection(
      type: MealSectionType.regular,
      menu: [MealMenuItem(ko: menu)],
    ),
  ],
);

HalalMeal _halalMeal(String menu) => HalalMeal(
  sections: [
    MealSection(
      type: MealSectionType.regular,
      menu: [MealMenuItem(ko: menu)],
    ),
  ],
);
