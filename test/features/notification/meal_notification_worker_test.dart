import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart' show TimeOfDay;
import 'package:flutter_test/flutter_test.dart';
import 'package:meal_client/core/telemetry/telemetry.dart';
import 'package:meal_client/core/widget_shared_storage_io.dart';
import 'package:meal_client/domain/meal.dart';
import 'package:meal_client/features/info/info_refresh_service.dart';
import 'package:meal_client/features/notification/meal_notification_content_builder.dart';
import 'package:meal_client/features/notification/meal_notification_period.dart';
import 'package:meal_client/features/notification/meal_notification_worker.dart';
import 'package:meal_client/features/notification/notification_platform.dart';
import 'package:meal_client/features/settings/notification/notification_settings.dart';
import 'package:meal_client/features/settings/notification/notification_settings_store.dart';
import 'package:meal_client/l10n/app_localizations_en.dart';
import 'package:meal_client/l10n/app_localizations_ko.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('병렬 갱신이 모두 실패해도 원래 오류와 스택을 각각 보고한다', () async {
    final mealError = StateError('meal');
    final infoError = StateError('info');
    final stack = StackTrace.current;
    final reports = <String, (Object, StackTrace)>{};
    final result = await refreshBackgroundMealAndInfoCaches(
      refreshMealCache: () async => Error.throwWithStackTrace(mealError, stack),
      refreshInfoCache: () async => Error.throwWithStackTrace(infoError, stack),
      refreshWidget: () async => fail('실패 뒤 위젯 갱신을 실행하면 안 됩니다'),
      reportError: (stage, error, trace) async {
        reports[stage] = (error, trace);
      },
    );
    expect(result, isFalse);
    expect(reports.keys, unorderedEquals(['meal', 'info']));
    expect(reports['meal']!.$1, same(mealError));
    expect(reports['info']!.$1, same(infoError));
    expect(reports['meal']!.$2.toString(), stack.toString());
  });

  test('선택적 공지 갱신의 보고 실패도 위젯과 알림 갱신을 막지 않는다', () async {
    final operations = <String>[];
    final result = await refreshBackgroundMealAndInfoCaches(
      platform: MealNotificationPlatform.android,
      refreshMealCache: () async {},
      refreshInfoCache: () async => throw StateError('info'),
      refreshWidget: () async => operations.add('widget'),
      reconcileNotifications: () async => operations.add('notification'),
      reportError: (stage, error, stack) async {
        operations.add(stage);
        throw StateError('reporting');
      },
    );
    expect(result, isTrue);
    expect(operations, ['info', 'widget', 'notification']);
  });

  test('권한 복구 작업은 캐시 재조정 실패 시 오류를 보고하고 재시도를 요청한다', () async {
    final reported = <String>[];
    expect(
      await recoverBackgroundMealNotifications(
        reconcileNotifications: () async => throw StateError('캐시 잠금 실패'),
        reportError: (stage, error, stack) async => reported.add(stage),
      ),
      isFalse,
    );
    expect(reported, ['notification permission recovery']);
  });

  test('백그라운드 오류 보고기는 파싱 원문(source)만 제거하고 메시지는 보존하며 보고 직전 동의를 재확인한다', () async {
    final sanitized = sanitizeBackgroundErrorForReporting(
      const FormatException('unexpected token', '{"secret":"body"}'),
    );
    expect((sanitized as FormatException).source, isNull);
    expect(sanitized.toString(), isNot(contains('secret')));
    expect(sanitized.toString(), contains('unexpected token'));

    final wrapped = sanitizeBackgroundErrorForReporting(
      const InfoCacheWriteException(
        FormatException('unexpected token', '{"secret":"body"}'),
      ),
    );
    expect(wrapped, isA<InfoCacheWriteException>());
    final wrappedCause = (wrapped as InfoCacheWriteException).cause;
    expect(wrappedCause.toString(), isNot(contains('secret')));
    expect(wrappedCause.toString(), contains('unexpected token'));

    var allowed = true;
    final recorded = <(String, Object)>[];
    final reporter = createConsentCheckedBackgroundErrorReporter(
      isTelemetryAllowed: () async => allowed,
      recordError: (stage, error, stack) async {
        recorded.add((stage, error));
      },
    );

    allowed = false;
    await reporter('meal', const FormatException('raw'), StackTrace.current);
    expect(recorded, isEmpty);

    allowed = true;
    await reporter(
      'meal',
      const FormatException('raw', '{"secret":"body"}'),
      StackTrace.current,
    );
    expect(recorded, hasLength(1));
    expect(recorded.single.$1, 'meal');
    expect(recorded.single.$2.toString(), isNot(contains('secret')));
    expect(recorded.single.$2.toString(), contains('raw'));
  });

  test('권한 복구 실행 전에 알림을 끄면 저장된 설정을 존중해 예약만 취소한다', () async {
    var canceled = false;
    final result = await recoverBackgroundMealNotifications(
      reconcileNotifications: () => reconcileBackgroundMealNotifications(
        mutationSection: (action) => action(),
        loadSnapshot: () async => (
          settings: NotificationSettings(enabled: false),
          generation: 1,
          currentRevision: null,
          nextRevision: null,
        ),
        reconcile: (_) async => fail('꺼진 알림을 재예약하면 안 된다'),
        cancelPending: () async => canceled = true,
      ),
    );
    expect(result, isTrue);
    expect(canceled, isTrue);
  });

  test('알림 재조정이 실패해도 위젯 갱신은 완료하고 작업은 재시도한다', () async {
    var widgetUpdated = false;
    final result = await refreshBackgroundMealAndInfoCaches(
      platform: MealNotificationPlatform.ios,
      refreshMealCache: () async {},
      refreshInfoCache: () async {},
      refreshWidget: () async => widgetUpdated = true,
      reconcileNotifications: () async => throw StateError('알림 예약 실패'),
    );
    expect(result, isFalse);
    expect(widgetUpdated, isTrue);
  });

  test('background refresh는 필수 단계 실패만 task 실패로 반환한다', () async {
    final cases =
        <
          ({
            Future<void> Function() meal,
            Future<void> Function() info,
            Future<void> Function() widget,
            bool expected,
            String failureStage,
          })
        >[
          (
            meal: () async => throw Exception('meal unavailable'),
            info: () async {},
            widget: () async {},
            expected: false,
            failureStage: 'meal',
          ),
          (
            meal: () async {},
            info: () async => throw Exception('info unavailable'),
            widget: () async {},
            expected: true,
            failureStage: 'info',
          ),
          (
            meal: () async {},
            info: () async =>
                throw InfoCacheWriteException(Exception('disk full')),
            widget: () async {},
            expected: false,
            failureStage: 'info',
          ),
          (
            meal: () async {},
            info: () async {},
            widget: () async => throw Exception('widget unavailable'),
            expected: false,
            failureStage: 'widget',
          ),
        ];

    for (final scenario in cases) {
      final reports = <String>[];
      expect(
        await refreshBackgroundMealAndInfoCaches(
          refreshMealCache: scenario.meal,
          refreshInfoCache: scenario.info,
          refreshWidget: scenario.widget,
          reportError: (stage, error, stack) async => reports.add(stage),
        ),
        scenario.expected,
      );
      expect(reports, [scenario.failureStage]);
    }
  });

  test('background는 설정 세대가 바뀌면 안정된 최신 스냅샷으로 수렴한다', () async {
    var generation = 0;
    var cafeterias = {Cafeteria.student};
    final reconciled = <Set<Cafeteria>>[];

    await reconcileBackgroundMealNotifications(
      mutationSection: (action) => action(),
      loadSnapshot: () async => (
        settings: NotificationSettings(enabled: true, cafeterias: cafeterias),
        generation: generation,
        currentRevision: 'current',
        nextRevision: 'next',
      ),
      reconcile: (settings) async {
        reconciled.add({...settings.cafeterias});
        if (reconciled.length == 1) {
          cafeterias = {Cafeteria.faculty};
          generation++;
        }
      },
    );

    expect(reconciled, [
      {Cafeteria.student},
      {Cafeteria.faculty},
    ]);
  });

  test('긴 cross-isolate lock 뒤에도 persisted disable로 수렴한다', () async {
    final directory = await Directory.systemTemp.createTemp(
      'bapu-notification-lock-',
    );
    final pending = <int>{};
    final backgroundStarted = Completer<void>();
    final releaseBackground = Completer<void>();
    var enabled = true;
    var generation = 0;

    Future<void> mutationSection(Future<void> Function() action) =>
        withSharedWidgetFileLock(
          'meal-notification-pending',
          action,
          directory: directory,
        );

    try {
      final background = reconcileBackgroundMealNotifications(
        mutationSection: mutationSection,
        loadSnapshot: () async => (
          settings: NotificationSettings(enabled: enabled),
          generation: generation,
          currentRevision: 'current',
          nextRevision: 'next',
        ),
        reconcile: (_) async {
          backgroundStarted.complete();
          await releaseBackground.future;
          pending.add(100000001);
        },
        cancelPending: () async => pending.clear(),
      );
      await backgroundStarted.future;

      enabled = false;
      generation++;
      await expectLater(
        mutationSection(() async => pending.clear()),
        throwsA(isA<TimeoutException>()),
      );

      releaseBackground.complete();
      await background;
      expect(pending, isEmpty);
    } finally {
      if (!releaseBackground.isCompleted) releaseBackground.complete();
      await directory.delete(recursive: true);
    }
  });

  test('공유 설정은 Release 키워드 게이트와 현재 기본값을 한 번만 적용한다', () async {
    SharedPreferences.setMockInitialValues({
      'settings_notification_keywords': ['  돈까스  '],
      'settings_notification_period_time_morning': '8:0',
    });
    final prefs = await SharedPreferences.getInstance();
    final settings = loadNotificationSettings(prefs);

    expect(
      settings.alertTimeOf(MealNotificationPeriod.morning),
      const TimeOfDay(hour: 8, minute: 0),
    );
    expect(
      normalizeNotificationDeliverySettings(
        settings,
        keywordFilterEnabled: true,
      ).keywords,
      ['돈까스'],
    );
    final releaseSettings = normalizeNotificationDeliverySettings(
      settings,
      keywordFilterEnabled: false,
    );
    expect(releaseSettings.keywords, isEmpty);
    expect(releaseSettings.cafeterias, {Cafeteria.dormitory});
    expect(releaseSettings.dormMenuTypes, DormMenuType.values.toSet());
  });

  test('식당별 전체 메뉴를 한국어와 영어로 동일한 고유 그룹에 생성한다', () {
    final settings = NotificationDeliverySettings(
      cafeterias: Cafeteria.values.toSet(),
      dormMenuTypes: DormMenuType.values.toSet(),
      keywords: const [],
    );
    final weekMeal = _notificationWeekMeal();

    final korean = buildMealNotificationContents(
      weekMeal: weekMeal,
      targetDate: DateTime.utc(2026, 7, 20),
      period: MealNotificationPeriod.lunch,
      settings: settings,
      l10n: AppLocalizationsKo(),
    );
    final english = buildMealNotificationContents(
      weekMeal: weekMeal,
      targetDate: DateTime.utc(2026, 7, 20),
      period: MealNotificationPeriod.lunch,
      settings: settings,
      l10n: AppLocalizationsEn(),
    );

    expect(korean.map((content) => content.id), [1, 2, 3, 4]);
    expect(korean.map((content) => content.title), [
      '기숙사 식당(한식) 점심 메뉴 알림',
      '기숙사 식당(할랄) 점심 메뉴 알림',
      '학생 식당 점심 메뉴 알림',
      '교직원 식당 점심 메뉴 알림',
    ]);
    expect(korean.map((content) => content.body), [
      '김치찌개 / 공기밥',
      '할랄 치킨',
      '학생 메뉴',
      '교직원 메뉴',
    ]);
    expect(english.map((content) => content.id), [1, 2, 3, 4]);
    expect(english.first.title, 'Dormitory (Korean) Lunch Menu');
    expect(english.first.body, 'Kimchi Stew / 공기밥');
  });

  test('알림 메뉴 단축은 일품) 같은 접두사와 끝의 설명만 제거하고 앞과 중간의 괄호는 유지한다', () {
    final weekMeal = WeekMeal.empty();
    weekMeal[DayOfWeek.mon][MealOfDay.lunch][Cafeteria.student].add(
      const Meal(
        sections: [
          MealSection(
            type: MealSectionType.regular,
            menu: [
              MealMenuItem(ko: '규동(소고기덮밥) (소불고기, 계란, 쯔유, 양파, 대파)'),
              MealMenuItem(ko: '후리가케김가루밥 (꼬지어묵,우동면,쯔유,대파)'),
              MealMenuItem(ko: '일품)돈까스'),
              MealMenuItem(ko: '일품) 카레(순한맛) (감자, 당근)'),
              MealMenuItem(ko: '(특선)비빔밥 (나물, 고추장)'),
              MealMenuItem(ko: '돈까스 (국내산) & 샐러드'),
              MealMenuItem(ko: '  (자율배식)  '),
              MealMenuItem(ko: '   '),
            ],
          ),
        ],
      ),
    );

    final contents = buildMealNotificationContents(
      weekMeal: weekMeal,
      targetDate: DateTime.utc(2026, 7, 20),
      period: MealNotificationPeriod.lunch,
      settings: NotificationDeliverySettings(
        cafeterias: {Cafeteria.student},
        dormMenuTypes: {},
        keywords: [],
      ),
      l10n: AppLocalizationsKo(),
    );

    expect(contents, hasLength(1));
    expect(
      contents.single.body,
      '규동(소고기덮밥) / 후리가케김가루밥 / 돈까스 / 카레(순한맛) / (특선)비빔밥 / 돈까스 (국내산) & 샐러드 / (자율배식)',
    );
  });

  group('휴무(isClosed) 끼니', () {
    List<int> contentIds(
      WeekMeal weekMeal, {
      List<String> keywords = const [],
    }) => buildMealNotificationContents(
      weekMeal: weekMeal,
      targetDate: DateTime.utc(2026, 7, 20),
      period: MealNotificationPeriod.lunch,
      settings: NotificationDeliverySettings(
        cafeterias: Cafeteria.values.toSet(),
        dormMenuTypes: DormMenuType.values.toSet(),
        keywords: keywords,
      ),
      l10n: AppLocalizationsKo(),
    ).map((content) => content.id).toList();

    test('휴무인 식당만 알림 내용에서 제외한다', () {
      final weekMeal = _notificationWeekMeal();
      weekMeal[DayOfWeek.mon][MealOfDay.lunch][Cafeteria.student]
        ..clear()
        ..add(_closedMealWithMenu('개천절'));

      expect(contentIds(weekMeal), [1, 2, 4]);
    });

    test('기숙사가 휴무이면 한식·할랄 알림을 모두 보내지 않는다', () {
      final weekMeal = _notificationWeekMeal();
      weekMeal[DayOfWeek.mon][MealOfDay.lunch][Cafeteria.dormitory]
        ..clear()
        ..addAll([
          const KoreanMeal(
            sections: [
              MealSection(
                type: MealSectionType.regular,
                menu: [MealMenuItem(ko: '개천절')],
              ),
            ],
            isClosed: true,
          ),
          const HalalMeal(
            sections: [
              MealSection(
                type: MealSectionType.regular,
                menu: [MealMenuItem(ko: '개천절')],
              ),
            ],
            isClosed: true,
          ),
        ]);

      expect(contentIds(weekMeal), [3, 4]);
    });

    test('할랄만 휴무이면 한식 알림만 남긴다', () {
      final weekMeal = _notificationWeekMeal();
      _setDormClosed(weekMeal, korean: false, halal: true);

      expect(contentIds(weekMeal), [1, 3, 4]);
    });

    test('한식만 휴무이면 할랄 알림만 남긴다', () {
      final weekMeal = _notificationWeekMeal();
      _setDormClosed(weekMeal, korean: true, halal: false);

      expect(contentIds(weekMeal), [2, 3, 4]);
    });

    test('그룹 단위 isClosed를 파싱한 식단도 같은 그룹만 알림에서 제외한다', () {
      final weekMeal = parseRawMeal(_dormRawMeal(halalClosed: true));

      expect(contentIds(weekMeal), [1]);
    });

    test('휴무 문구는 키워드 알림에도 일치시키지 않는다', () {
      final weekMeal = _notificationWeekMeal();
      expect(contentIds(weekMeal, keywords: ['학생']), [9]);

      weekMeal[DayOfWeek.mon][MealOfDay.lunch][Cafeteria.student]
        ..clear()
        ..add(_closedMealWithMenu('학생 휴무'));

      expect(contentIds(weekMeal, keywords: ['학생']), isEmpty);
    });
  });
}

// 기숙사 점심의 한식·할랄 그룹 휴무 여부를 각각 지정한다.
void _setDormClosed(
  WeekMeal weekMeal, {
  required bool korean,
  required bool halal,
}) {
  weekMeal[DayOfWeek.mon][MealOfDay.lunch][Cafeteria.dormitory]
    ..clear()
    ..addAll([
      KoreanMeal(
        sections: const [
          MealSection(
            type: MealSectionType.regular,
            menu: [MealMenuItem(ko: '김치찌개')],
          ),
        ],
        isClosed: korean,
      ),
      HalalMeal(
        sections: const [
          MealSection(
            type: MealSectionType.regular,
            menu: [MealMenuItem(ko: '할랄 치킨')],
          ),
        ],
        isClosed: halal,
      ),
    ]);
}

// 끼니 단위 isClosed는 false이고 그룹 단위로 할랄만 휴무일 수 있는 서버 응답.
String _dormRawMeal({required bool halalClosed}) => jsonEncode({
  'week': {
    'startDate': '2026-07-20',
    'isCurrentWeek': true,
    'nextWeekStart': null,
  },
  'lastUpdated': '2026-07-20T09:00:00+09:00',
  'data': [
    {
      'cafeteria': 'DORMITORY',
      'meals': [
        {
          'date': '2026-07-20',
          'dayOfWeek': 'MON',
          'timeType': 'LUNCH',
          'isClosed': false,
          'menusByType': [
            for (final (menuType, closed) in [
              ('KOREAN', false),
              ('HALAL', halalClosed),
            ])
              {
                'menuType': menuType,
                'isClosed': closed,
                'sections': [
                  {
                    'sectionType': 'REGULAR',
                    'sectionTitle': null,
                    'calorie': null,
                    'sectionAllergens': null,
                    'menus': [
                      {'ko': closed ? '휴무' : '정상 메뉴', 'en': null},
                    ],
                  },
                ],
              },
          ],
        },
      ],
    },
  ],
});

Meal _closedMealWithMenu(String menu) => Meal(
  sections: [
    MealSection(
      type: MealSectionType.regular,
      menu: [MealMenuItem(ko: menu)],
    ),
  ],
  isClosed: true,
);

Meal _mealWithMenu(String menu) => Meal(
  sections: [
    MealSection(
      type: MealSectionType.regular,
      menu: [MealMenuItem(ko: menu)],
    ),
  ],
);

WeekMeal _notificationWeekMeal() {
  final weekMeal = WeekMeal.empty();
  final lunch = weekMeal[DayOfWeek.mon][MealOfDay.lunch];
  lunch[Cafeteria.dormitory].addAll([
    const KoreanMeal(
      sections: [
        MealSection(
          type: MealSectionType.regular,
          menu: [
            MealMenuItem(ko: '김치찌개', en: 'Kimchi Stew'),
            MealMenuItem(ko: '공기밥'),
          ],
        ),
      ],
    ),
    const HalalMeal(
      sections: [
        MealSection(
          type: MealSectionType.regular,
          menu: [MealMenuItem(ko: '할랄 치킨', en: 'Halal Chicken')],
        ),
      ],
    ),
  ]);
  lunch[Cafeteria.student].add(_mealWithMenu('학생 메뉴'));
  lunch[Cafeteria.faculty].add(_mealWithMenu('교직원 메뉴'));
  return weekMeal;
}
