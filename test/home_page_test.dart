import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meal_client/core/constants.dart';
import 'package:meal_client/features/notification/notification_platform.dart';
import 'package:meal_client/features/notification/notification_scheduler.dart';
import 'package:meal_client/features/notification/notification_service.dart';
import 'package:meal_client/features/settings/bapu_settings.dart';
import 'package:meal_client/domain/meal.dart';
import 'package:meal_client/features/home/home_drawer.dart';
import 'package:meal_client/features/home/home_app_bar.dart';
import 'package:meal_client/features/home/home_page.dart';
import 'package:meal_client/features/home/next_week_preview_page.dart';
import 'package:meal_client/features/home/meal_card.dart';
import 'package:meal_client/features/home/week_menu_scaffold.dart';
import 'package:meal_client/features/info/announcement_state.dart';
import 'package:meal_client/features/info/app_info.dart';
import 'package:meal_client/features/meal/meal_data_source.dart';
import 'package:meal_client/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  for (final priorSuccess in [false, true]) {
    testWidgets('${priorSuccess ? '미준비 응답 후 갱신' : '최초 갱신'} 실패의 미리보기 안내를 구분한다', (
      tester,
    ) async {
      final calls = <MethodCall>[];
      const channel = MethodChannel('PonnamKarthik/fluttertoast');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call);
        return true;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      var now = DateTime.utc(2026, 8, 10, 3);
      var downloads = 0;
      final failure = Completer<MealResponse>();
      await tester.pumpWidget(
        _buildHomePage(
          () => now,
          refreshMeal: () async {
            downloads++;
            if (priorSuccess && downloads == 1) {
              return _mealResponse(DateTime.utc(2026, 8, 10));
            }
            return failure.future;
          },
        ),
      );
      await tester.pumpAndSettle();
      if (priorSuccess) {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        now = now.add(const Duration(hours: 2));
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
      }
      failure.completeError(StateError('offline'));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(WeekMenuScaffold));
      final l10n = AppLocalizations.of(context)!;
      final scaffold = tester.widget<WeekMenuScaffold>(
        find.byType(WeekMenuScaffold),
      );
      final message = priorSuccess
          ? l10n.nextWeekNotReady
          : l10n.cannotLoadMeal;
      final before = find.text(message).evaluate().length;
      await scaffold.onNextWeekRequested!();
      await tester.pumpAndSettle();
      if (kIsWeb) {
        expect(find.text(message), findsNWidgets(before + 1));
      } else {
        expect(calls.last.arguments['msg'], message);
      }
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('홈 일요일 경계 입력은 기존 다음 주 미리보기 화면을 한 번 연다', (tester) async {
    final refresh = Completer<MealResponse>();
    await tester.pumpWidget(
      _buildHomePage(
        () => DateTime.utc(2026, 8, 16, 3),
        refreshMeal: () => refresh.future,
      ),
    );
    await tester.pump();
    await tester.pump();
    final home = tester.widget<WeekMenuScaffold>(find.byType(WeekMenuScaffold));
    await tester.tap(find.byType(MealOfDaySwitchButton));
    await tester.pumpAndSettle();
    final target = tester.getCenter(find.byType(TabBarView));
    await tester.sendEventToBinding(
      PointerScrollEvent(position: target, scrollDelta: const Offset(150, 0)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NextWeekPreviewPage), findsNothing);
    refresh.complete((
      weekMeal: WeekMeal.empty(),
      weekMeta: WeekMeta(
        startDate: DateTime.utc(2026, 8, 10),
        isCurrentWeek: true,
        nextWeekStart: '2026-08-17',
      ),
    ));
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 400));
    final preview = tester.widget<NextWeekPreviewPage>(
      find.byType(NextWeekPreviewPage),
    );
    final previewScaffold = tester.widget<WeekMenuScaffold>(
      find.descendant(
        of: find.byType(NextWeekPreviewPage),
        matching: find.byType(WeekMenuScaffold),
      ),
    );
    expect(preview.nextWeekStart, '2026-08-17');
    expect(preview.appInfo, same(home.appInfo));
    expect(previewScaffold.initialDayOfWeek, DayOfWeek.mon);
    expect(previewScaffold.initialMealOfDay, MealOfDay.breakfast);
    Navigator.of(tester.element(find.byType(NextWeekPreviewPage))).pop();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('새 주 첫 갱신과 복귀 재시도가 실패해도 새 주 캐시를 유지한다', (tester) async {
    var now = DateTime.utc(2026, 8, 16, 14, 59);
    final oldMeal = _mealResponse(DateTime.utc(2026, 8, 10));
    final newMeal = _mealResponse(DateTime.utc(2026, 8, 17));
    final firstFailure = Completer<MealResponse>();
    final retry = Completer<MealResponse>();
    var downloads = 0;
    await tester.pumpWidget(
      _buildHomePage(
        () => now,
        loadCachedMeal: () async => downloads == 0 ? oldMeal : newMeal,
        refreshMeal: () {
          downloads++;
          if (downloads == 1) return Future.value(oldMeal);
          if (downloads == 2) return firstFailure.future;
          return retry.future;
        },
      ),
    );
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = DateTime.utc(2026, 8, 16, 15, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    firstFailure.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    WeekMenuScaffold scaffold() =>
        tester.widget<WeekMenuScaffold>(find.byType(WeekMenuScaffold));
    expect(await scaffold().cachedMealFuture, same(newMeal.weekMeal));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = now.add(const Duration(hours: 1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(downloads, 3);
    expect(await scaffold().cachedMealFuture, same(newMeal.weekMeal));
    retry.completeError(StateError('still offline'));
    await tester.pumpAndSettle();
    expect(await scaffold().cachedMealFuture, same(newMeal.weekMeal));
    expect(find.byType(MealOfDaySwitchButton), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('게시 정보 대기 중 드로어와 경계 요청은 미리보기를 한 번만 연다', (tester) async {
    final refresh = Completer<MealResponse>();
    await tester.pumpWidget(
      _buildHomePage(
        () => DateTime.utc(2026, 8, 16, 3),
        refreshMeal: () => refresh.future,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MealOfDaySwitchButton));
    await tester.pumpAndSettle();
    tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(HomePageDrawer)),
    )!;
    await tester.tap(find.text(l10n.nextWeekPreview));
    await tester.tap(find.text(l10n.nextWeekPreview));
    await tester.pumpAndSettle();
    expect(find.byType(NextWeekPreviewPage), findsNothing);
    final home = tester.widget<WeekMenuScaffold>(find.byType(WeekMenuScaffold));
    final boundaryRequest = home.onNextWeekRequested!();
    refresh.complete(
      _mealResponse(DateTime.utc(2026, 8, 10), nextWeekStart: '2026-08-17'),
    );
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byType(NextWeekPreviewPage, skipOffstage: false),
      findsOneWidget,
    );
    final preview = tester.widget<WeekMenuScaffold>(
      find.descendant(
        of: find.byType(NextWeekPreviewPage),
        matching: find.byType(WeekMenuScaffold),
      ),
    );
    expect(preview.initialDayOfWeek, DayOfWeek.mon);
    expect(preview.initialMealOfDay, MealOfDay.breakfast);
    final context = tester.element(find.byType(NextWeekPreviewPage));
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    await boundaryRequest;
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('다른 화면에서 게시 정보가 도착해도 미리보기가 덮어 열리지 않는다', (tester) async {
    final refresh = Completer<MealResponse>();
    await tester.pumpWidget(
      _buildHomePage(
        () => DateTime.utc(2026, 8, 16, 3),
        refreshMeal: () => refresh.future,
      ),
    );
    await tester.pumpAndSettle();
    final home = tester.widget<WeekMenuScaffold>(find.byType(WeekMenuScaffold));
    final request = (home.drawer! as HomePageDrawer).onNextWeekRequested();
    unawaited(
      Navigator.of(tester.element(find.byType(HomePage))).push<void>(
        MaterialPageRoute(builder: (_) => const Scaffold(body: Text('다른 화면'))),
      ),
    );
    await tester.pumpAndSettle();
    refresh.complete(
      _mealResponse(DateTime.utc(2026, 8, 10), nextWeekStart: '2026-08-17'),
    );
    await tester.pumpAndSettle();
    await request;
    expect(find.text('다른 화면'), findsOneWidget);
    expect(find.byType(NextWeekPreviewPage, skipOffstage: false), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('같은 주 복귀는 성공 후 1시간에 갱신하고 진행 중 요청을 중복하지 않는다', (tester) async {
    var now = DateTime.utc(2026, 8, 10, 3);
    var downloads = 0;
    final refresh = Completer<MealResponse>();
    final updated = _mealResponse(
      DateTime.utc(2026, 8, 10),
      nextWeekStart: '2026-08-17',
    );
    await tester.pumpWidget(
      _buildHomePage(
        () => now,
        refreshMeal: () {
          downloads++;
          return downloads == 1
              ? Future.value(_mealResponse(DateTime.utc(2026, 8, 10)))
              : refresh.future;
        },
      ),
    );
    await tester.pumpAndSettle();
    WeekMenuScaffold scaffold() =>
        tester.widget<WeekMenuScaffold>(find.byType(WeekMenuScaffold));
    final before = scaffold();
    Future<void> resumeAfter(Duration duration) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = now.add(duration);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
    }

    await resumeAfter(const Duration(minutes: 59));
    expect(downloads, 1);
    expect(scaffold().mealFuture, same(before.mealFuture));
    await resumeAfter(const Duration(minutes: 1));
    expect(downloads, 2);
    await resumeAfter(const Duration(minutes: 2));
    expect(downloads, 2);
    refresh.complete(updated);
    await tester.pumpAndSettle();
    expect(await scaffold().mealFuture, same(updated.weekMeal));
    expect(scaffold().key, before.key);
    await resumeAfter(const Duration(minutes: 59));
    expect(downloads, 2);
    final request = (scaffold().drawer! as HomePageDrawer)
        .onNextWeekRequested();
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester
          .widget<NextWeekPreviewPage>(find.byType(NextWeekPreviewPage))
          .nextWeekStart,
      '2026-08-17',
    );
    Navigator.of(tester.element(find.byType(NextWeekPreviewPage))).pop();
    await tester.pumpAndSettle();
    await request;
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('안내 정보가 실패해도 화면을 켜 둔 채 월요일을 지나면 새 주를 읽는다', (tester) async {
    var now = DateTime.utc(2026, 8, 16, 14, 59, 59);
    var downloads = 0;
    await tester.pumpWidget(
      _buildHomePage(
        () => now,
        loadAppInfo: () async => throw StateError('offline'),
        loadCachedMeal: () async => _mealResponse(DateTime.utc(2026, 8, 10)),
        refreshMeal: () async {
          downloads++;
          return _mealResponse(DateTime.utc(2026, 8, downloads == 1 ? 10 : 17));
        },
      ),
    );
    await tester.pumpAndSettle();
    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    final scaffold = tester.widget<WeekMenuScaffold>(
      find.byType(WeekMenuScaffold),
    );
    expect(scaffold.mondayOfWeek, DateTime.utc(2026, 8, 17));
    expect(scaffold.today, DayOfWeek.mon);
    expect(downloads, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('운영시간 경계에서는 표시만 갱신하고 오래 지난 복귀에서는 식단도 갱신한다', (tester) async {
    var now = DateTime.utc(2026, 8, 9, 22, 59, 59);
    final info = AppInfo.fromJson({
      'announcement': null,
      'operatingHours': {
        'weekday': {
          'dormitory': {
            'breakfast': {'start': '08:00', 'end': '08:01'},
          },
        },
        'weekend': <String, dynamic>{},
      },
    });
    final data = _mealResponse(DateTime.utc(2026, 8, 10));
    data.weekMeal[DayOfWeek.mon][MealOfDay.breakfast][Cafeteria.dormitory].add(
      Meal.regular(menu: const [MealMenuItem(ko: '쌀밥')]),
    );
    var downloads = 0;
    await tester.pumpWidget(
      _buildHomePage(
        () => now,
        loadAppInfo: () async => info,
        loadCachedMeal: () async => data,
        refreshMeal: () async {
          downloads++;
          return data;
        },
      ),
    );
    await tester.pumpAndSettle();
    bool operating() =>
        tester.widget<MealCard>(find.byType(MealCard).first).isOperating;
    expect(operating(), isFalse);
    final before = tester.widget<WeekMenuScaffold>(
      find.byType(WeekMenuScaffold),
    );
    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(operating(), isTrue);
    now = now.add(const Duration(minutes: 2));
    await tester.pump(const Duration(minutes: 2));
    expect(operating(), isFalse);

    // 자정을 지나도 사용자가 보고 있던 월요일 아침 식단은 유지한다.
    now = DateTime.utc(2026, 8, 10, 15);
    await tester.pump(const Duration(hours: 16));
    var after = tester.widget<WeekMenuScaffold>(find.byType(WeekMenuScaffold));
    expect(after.today, DayOfWeek.tue);
    expect(after.initialDayOfWeek, DayOfWeek.mon);
    expect(after.mealFuture, same(before.mealFuture));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = DateTime.utc(2026, 8, 11, 15);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    after = tester.widget<WeekMenuScaffold>(find.byType(WeekMenuScaffold));
    expect(after.today, DayOfWeek.wed);
    expect(after.initialDayOfWeek, DayOfWeek.mon);
    expect(after.mealFuture, isNot(same(before.mealFuture)));
    expect(downloads, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final isClosed in [false, true]) {
    testWidgets(isClosed ? '휴무 끼니는 운영시간을 표시하지 않는다' : '휴무가 아닌 끼니는 운영시간을 표시한다', (
      tester,
    ) async {
      // KST 2026-08-10(월) 08:00:30 — 기숙사 조식 운영 시간 안이다.
      final now = DateTime.utc(2026, 8, 9, 23, 0, 30);
      final info = AppInfo.fromJson({
        'announcement': null,
        'operatingHours': {
          'weekday': {
            'dormitory': {
              'breakfast': {'start': '08:00', 'end': '09:00'},
            },
          },
          'weekend': <String, dynamic>{},
        },
      });
      final data = _mealResponse(DateTime.utc(2026, 8, 10));
      data.weekMeal[DayOfWeek.mon][MealOfDay.breakfast][Cafeteria.dormitory]
          .add(
            Meal(
              sections: const [
                MealSection(
                  type: MealSectionType.regular,
                  menu: [MealMenuItem(ko: '개천절')],
                ),
              ],
              isClosed: isClosed,
            ),
          );
      await tester.pumpWidget(
        _buildHomePage(
          () => now,
          loadAppInfo: () async => info,
          loadCachedMeal: () async => data,
          refreshMeal: () async => data,
        ),
      );
      await tester.pumpAndSettle();

      final card = tester.widget<MealCard>(find.byType(MealCard).first);
      expect(card.operatingTimeLabel, isClosed ? isNull : '08:00 - 09:00');
      expect(card.isOperating, !isClosed);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('기숙사 할랄만 휴무이면 할랄 카드만 운영시간을 표시하지 않는다', (tester) async {
    // KST 2026-08-10(월) 08:00:30 — 기숙사 조식 운영 시간 안이다.
    final now = DateTime.utc(2026, 8, 9, 23, 0, 30);
    final info = AppInfo.fromJson({
      'announcement': null,
      'operatingHours': {
        'weekday': {
          'dormitory': {
            'breakfast': {'start': '08:00', 'end': '09:00'},
          },
        },
        'weekend': <String, dynamic>{},
      },
    });
    final data = _mealResponse(DateTime.utc(2026, 8, 10));
    const sections = [
      MealSection(
        type: MealSectionType.regular,
        menu: [MealMenuItem(ko: '메뉴')],
      ),
    ];
    data.weekMeal[DayOfWeek.mon][MealOfDay.breakfast][Cafeteria.dormitory]
        .addAll(const [
          KoreanMeal(sections: sections),
          HalalMeal(sections: sections, isClosed: true),
        ]);
    await tester.pumpWidget(
      _buildHomePage(
        () => now,
        loadAppInfo: () async => info,
        loadCachedMeal: () async => data,
        refreshMeal: () async => data,
      ),
    );
    await tester.pumpAndSettle();

    final cards = tester.widgetList<MealCard>(find.byType(MealCard)).toList();
    expect(cards, hasLength(2));
    expect(cards[0].meal, isA<KoreanMeal>());
    expect(cards[0].operatingTimeLabel, '08:00 - 09:00');
    expect(cards[0].isOperating, isTrue);
    expect(cards[1].meal, isA<HalalMeal>());
    expect(cards[1].operatingTimeLabel, isNull);
    expect(cards[1].isOperating, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final platform in [
    MealNotificationPlatform.android,
    MealNotificationPlatform.ios,
  ]) {
    for (final openSettings in [false, true]) {
      testWidgets(
        '${platform.name} 홈 권한 팝업에서 ${openSettings ? '설정을 열어 복구한다' : '나중에를 선택해도 다음 실행에 다시 안내한다'}',
        (tester) async {
          SharedPreferences.setMockInitialValues({
            StorageKeys.notificationEnabled: true,
          });
          var authorization = platform == MealNotificationPlatform.android
              ? MealNotificationAuthorizationStatus.exactAlarmNotAuthorized
              : MealNotificationAuthorizationStatus.notAuthorized;
          var exactRequests = 0;
          var settingsOpened = 0;
          final settings = BapuSettings(
            await SharedPreferences.getInstance(),
            notificationPlatform: platform,
            resumeListenerRegistrar: (_) => () {},
            mealCacheRevisionSnapshotReader: () async =>
                (current: null, next: null),
            notificationAuthorizationStatusReader: () async => authorization,
            notificationPermissionRequester: () async =>
                platform == MealNotificationPlatform.android,
            exactAlarmPermissionRequester: () async {
              exactRequests++;
              authorization = MealNotificationAuthorizationStatus.enabled;
              return true;
            },
            notificationSettingsOpener: () async {
              settingsOpened++;
              authorization = MealNotificationAuthorizationStatus.enabled;
            },
            notificationScheduleCoordinator: NotificationScheduleCoordinator(
              schedule: (_, {required isCurrent}) async {},
              cancel: () async {},
            ),
          );
          addTearDown(settings.dispose);
          Widget home({bool announcement = false}) =>
              ChangeNotifierProvider.value(
                value: settings,
                child: _buildHomePage(
                  () => DateTime.utc(2026, 8, 10),
                  loadAppInfo: announcement
                      ? () async => _appInfoWithAnnouncement('새 공지')
                      : null,
                ),
              );
          await tester.pumpWidget(home(announcement: true));
          await tester.pumpAndSettle();
          final l10n = AppLocalizations.of(
            tester.element(find.byType(HomePage)),
          )!;
          expect(
            find.widgetWithText(
              AlertDialog,
              l10n.mealNotificationPermissionTitle,
            ),
            findsOneWidget,
          );
          expect(find.text(l10n.exactAlarmNotificationsPaused), findsNothing);
          expect(
            find.text(l10n.notificationPermissionRequired),
            findsOneWidget,
          );
          expect(find.text('새 공지'), findsNothing);
          await tester.tap(
            find.widgetWithText(
              TextButton,
              openSettings ? l10n.openSystemAppSettings : l10n.later,
            ),
          );
          await tester.pumpAndSettle();
          expect(
            exactRequests,
            openSettings && platform == MealNotificationPlatform.android
                ? 1
                : 0,
          );
          expect(
            settingsOpened,
            openSettings && platform == MealNotificationPlatform.ios ? 1 : 0,
          );
          expect(settings.notification.enabled, isTrue);
          expect(find.text('새 공지'), findsOneWidget);
          await tester.tap(find.text(l10n.close));
          await tester.pumpAndSettle();
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpWidget(home());
          await tester.pumpAndSettle();
          expect(
            find.byType(AlertDialog),
            openSettings ? findsNothing : findsOneWidget,
          );
          if (!openSettings) {
            await tester.tap(find.text(l10n.later));
            await tester.pumpAndSettle();
            await settings.setNotificationEnabled(false);
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpWidget(home());
            await tester.pumpAndSettle();
            expect(find.byType(AlertDialog), findsNothing);
          }
        },
      );
    }
  }

  testWidgets('일요일 세션이 월요일에 재개되면 주간 화면 상태와 Future를 새로 만든다', (tester) async {
    var now = DateTime.utc(2026, 8, 16, 14, 30); // KST 일요일 23:30
    var downloads = 0;

    await tester.pumpWidget(
      _buildHomePage(
        () => now,
        refreshMeal: () async {
          downloads++;
          return _mealResponse(
            DateTime.utc(2026, 8, downloads == 1 ? 10 : 17),
            nextWeekStart: downloads == 1 ? '2026-08-17' : '2026-08-24',
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    final beforeResume = tester.widget<WeekMenuScaffold>(
      find.byType(WeekMenuScaffold),
    );

    now = DateTime.utc(2026, 8, 16, 15, 5); // KST 월요일 00:05
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    final afterResume = tester.widget<WeekMenuScaffold>(
      find.byType(WeekMenuScaffold),
    );
    expect(afterResume.mondayOfWeek, DateTime.utc(2026, 8, 17));
    expect(afterResume.initialDayOfWeek, DayOfWeek.mon);
    expect(afterResume.initialMealOfDay, MealOfDay.breakfast);
    expect(afterResume.key, isNot(beforeResume.key));
    expect(
      afterResume.cachedMealFuture,
      isNot(same(beforeResume.cachedMealFuture)),
    );
    expect(afterResume.mealFuture, isNot(same(beforeResume.mealFuture)));
    await tester.pumpAndSettle();
    final request = (afterResume.drawer! as HomePageDrawer)
        .onNextWeekRequested();
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester
          .widget<NextWeekPreviewPage>(find.byType(NextWeekPreviewPage))
          .nextWeekStart,
      '2026-08-24',
    );
    Navigator.of(tester.element(find.byType(NextWeekPreviewPage))).pop();
    await tester.pumpAndSettle();
    await request;
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('월요일 갱신은 지연된 일요일 갱신 뒤에도 새 주 결과를 유지한다', (tester) async {
    var now = DateTime.utc(2026, 8, 16, 14, 30); // KST 일요일 23:30
    final sundayCache = Completer<MealResponse>();
    final sundayRefresh = Completer<MealResponse>();
    final mondayRefresh = Completer<MealResponse>();
    final sundayWidgetRefresh = Completer<void>();
    final sundayResponse = _mealResponse(DateTime.utc(2026, 8, 10));
    final mondayResponse = _mealResponse(DateTime.utc(2026, 8, 17));
    var firstCacheLoad = true;
    var firstRefresh = true;
    final sundayRefreshStarted = Completer<void>();
    final mondayRefreshStarted = Completer<void>();
    final sundayWidgetRefreshStarted = Completer<void>();
    var sundayMealReady = false;

    await tester.pumpWidget(
      _buildHomePage(
        () => now,
        loadCachedMeal: () {
          if (firstCacheLoad) {
            firstCacheLoad = false;
            return sundayCache.future;
          }
          return Future.value(mondayResponse);
        },
        refreshMeal: () {
          if (firstRefresh) {
            firstRefresh = false;
            sundayRefreshStarted.complete();
            return sundayRefresh.future;
          }
          mondayRefreshStarted.complete();
          return mondayRefresh.future;
        },
        refreshHomeWidgets: () {
          if (sundayMealReady && !sundayWidgetRefreshStarted.isCompleted) {
            sundayWidgetRefreshStarted.complete();
            return sundayWidgetRefresh.future;
          }
          return Future.value();
        },
      ),
    );

    now = DateTime.utc(2026, 8, 16, 15, 5); // KST 월요일 00:05
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    final mondayScaffold = tester.widget<WeekMenuScaffold>(
      find.byType(WeekMenuScaffold),
    );

    sundayCache.complete(sundayResponse);
    await sundayRefreshStarted.future;

    sundayMealReady = true;
    sundayRefresh.complete(sundayResponse);
    await sundayWidgetRefreshStarted.future;

    sundayWidgetRefresh.complete();
    await mondayRefreshStarted.future;

    mondayRefresh.complete(mondayResponse);
    await tester.pumpAndSettle();
    expect(await mondayScaffold.mealFuture, same(mondayResponse.weekMeal));
  });

  testWidgets('캐시된 info가 있으면 네트워크 응답을 기다리지 않고 먼저 반영한다', (tester) async {
    final cached = await _loadEmptyAppInfo();
    final fresh = Completer<AppInfo>();

    await tester.pumpWidget(
      _buildHomePage(
        () => DateTime.utc(2026, 8, 10),
        loadAppInfo: () => fresh.future,
        loadCachedAppInfo: () async => cached,
      ),
    );
    await tester.pump();

    final scaffold = tester.widget<WeekMenuScaffold>(
      find.byType(WeekMenuScaffold),
    );
    expect(await scaffold.appInfo, same(cached));

    // 네트워크 응답이 도착하면 최신 값으로 교체된다.
    final freshInfo = await _loadEmptyAppInfo();
    fresh.complete(freshInfo);
    await tester.pumpAndSettle();

    final refreshed = tester.widget<WeekMenuScaffold>(
      find.byType(WeekMenuScaffold),
    );
    expect(await refreshed.appInfo, same(freshInfo));
  });

  testWidgets('네트워크 info 갱신이 실패해도 캐시된 info를 유지한다', (tester) async {
    final cached = await _loadEmptyAppInfo();

    await tester.pumpWidget(
      _buildHomePage(
        () => DateTime.utc(2026, 8, 10),
        loadAppInfo: () async => throw Exception('info failed'),
        loadCachedAppInfo: () async => cached,
      ),
    );
    await tester.pumpAndSettle();

    final scaffold = tester.widget<WeekMenuScaffold>(
      find.byType(WeekMenuScaffold),
    );
    expect(await scaffold.appInfo, same(cached));
  });

  testWidgets('다른 화면에 있어 표시하지 못한 공지는 다음 실행에서 다시 안내한다', (tester) async {
    final fresh = Completer<AppInfo>();
    final info = _appInfoWithAnnouncement('표시하지 못한 새 공지');
    await tester.pumpWidget(
      _buildHomePage(
        () => DateTime.utc(2026, 8, 10),
        loadAppInfo: () => fresh.future,
        loadCachedAppInfo: _loadEmptyAppInfo,
      ),
    );
    await tester.pumpAndSettle();
    final navigator = Navigator.of(tester.element(find.byType(HomePage)));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('다른 화면')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    fresh.complete(info);
    await tester.pumpAndSettle();
    expect(find.text('표시하지 못한 새 공지'), findsNothing);
    expect(await getStoredAnnouncement(), isNull);

    navigator.pop();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      _buildHomePage(
        () => DateTime.utc(2026, 8, 10),
        loadAppInfo: () async => info,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('표시하지 못한 새 공지'), findsOneWidget);
    expect(
      (await getStoredAnnouncement())?.contentFingerprint,
      info.announcement!.contentFingerprint,
    );
  });

  testWidgets('공지는 캐시가 아니라 최신 info로 검사한다', (tester) async {
    final cached = _appInfoWithAnnouncement('캐시에 남아 있는 지난 공지');
    final freshInfo = _appInfoWithAnnouncement('서버에 새로 올라온 공지');

    await tester.pumpWidget(
      _buildHomePage(
        () => DateTime.utc(2026, 8, 10),
        loadAppInfo: () async => freshInfo,
        loadCachedAppInfo: () async => cached,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('서버에 새로 올라온 공지'), findsOneWidget);
    expect(find.text('캐시에 남아 있는 지난 공지'), findsNothing);

    // 캐시 공지의 fingerprint가 저장돼 다음 실행에서 최신 공지가 묻히면 안 된다.
    final stored = await getStoredAnnouncement();
    expect(
      stored?.contentFingerprint,
      freshInfo.announcement!.contentFingerprint,
    );
  });
}

AppInfo _appInfoWithAnnouncement(String content) {
  return AppInfo.fromJson({
    'announcement': {
      'title': null,
      'content': {'ko': content, 'en': content},
      'showAnnouncementEveryTime': false,
    },
    'operatingHours': {
      'weekday': <String, dynamic>{},
      'weekend': <String, dynamic>{},
    },
  });
}

Widget _buildHomePage(
  DateTime Function() now, {
  Future<AppInfo> Function()? loadAppInfo,
  Future<AppInfo?> Function()? loadCachedAppInfo,
  Future<MealResponse> Function()? loadCachedMeal,
  Future<MealResponse> Function()? refreshMeal,
  Future<void> Function()? refreshHomeWidgets,
}) {
  return MaterialApp(
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: HomePage(
      now: now,
      loadAppInfo: loadAppInfo ?? _loadEmptyAppInfo,
      loadCachedAppInfo: loadCachedAppInfo ?? () async => null,
      loadCachedMeal:
          loadCachedMeal ??
          () async => _mealResponse(DateTime.utc(2026, 8, 10)),
      refreshMeal:
          refreshMeal ?? () async => _mealResponse(DateTime.utc(2026, 8, 10)),
      refreshHomeWidgets: refreshHomeWidgets ?? () async {},
    ),
  );
}

Future<AppInfo> _loadEmptyAppInfo() async {
  return AppInfo.fromJson({
    'announcement': null,
    'operatingHours': {
      'weekday': <String, dynamic>{},
      'weekend': <String, dynamic>{},
    },
  });
}

MealResponse _mealResponse(DateTime startDate, {String? nextWeekStart}) {
  return (
    weekMeal: WeekMeal.empty(),
    weekMeta: WeekMeta(
      startDate: startDate,
      isCurrentWeek: true,
      nextWeekStart: nextWeekStart,
    ),
  );
}
