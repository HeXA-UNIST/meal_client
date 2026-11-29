import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meal_client/domain/meal.dart';
import 'package:meal_client/features/home/home_app_bar.dart';
import 'package:meal_client/features/home/nested_page_scroll.dart';
import 'package:meal_client/features/home/resistant_page_motion.dart';
import 'package:meal_client/features/home/week_menu_scaffold.dart';
import 'package:meal_client/features/info/app_info.dart';
import 'package:meal_client/l10n/app_localizations.dart';

void main() {
  Future<void> mount(
    WidgetTester tester, {
    DayOfWeek initialDay = DayOfWeek.mon,
    MealOfDay initialMeal = MealOfDay.breakfast,
    WeekMeal? weekMeal,
    Future<void> Function()? onNextWeek,
    Future<void> Function()? onPreviousWeek,
  }) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ko'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: WeekMenuScaffold(
          mondayOfWeek: DateTime.utc(2026, 10, 5),
          initialDayOfWeek: initialDay,
          onNextWeekRequested: onNextWeek,
          onPreviousWeekRequested: onPreviousWeek,
          initialMealOfDay: initialMeal,
          mealFuture: Future.value(weekMeal ?? WeekMeal.empty()),
          appInfo: Future.value(
            AppInfo.fromJson({
              'announcement': null,
              'operatingHours': {
                'weekday': <String, dynamic>{},
                'weekend': <String, dynamic>{},
              },
            }),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> wheel(
    WidgetTester tester,
    Offset delta, {
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) async {
    await tester.sendEventToBinding(
      PointerScrollEvent(
        kind: kind,
        timeStamp: tester.binding.clock.now().difference(DateTime.utc(2000)),
        position: const Offset(200, 300),
        scrollDelta: delta,
      ),
    );
    await tester.pump();
  }

  int day(WidgetTester tester) =>
      tester.widget<TabBar>(find.byType(TabBar)).controller!.index;
  String mealLabel(WidgetTester tester) => tester
      .widget<MealOfDaySwitchButton>(find.byType(MealOfDaySwitchButton))
      .label;

  testWidgets('실측 마우스 휠 한 칸으로 끼니를 넘기고 Shift 조합으로 요일을 넘긴다', (tester) async {
    await mount(tester);
    // Windows Edge에서 측정한 물리 휠 한 칸은 50 논리 픽셀이었다.
    await wheel(tester, const Offset(0, 50));
    await tester.pumpAndSettle();
    expect(mealLabel(tester), '점심');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    try {
      await wheel(tester, const Offset(2, 50));
      await tester.pumpAndSettle();
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }
    expect(day(tester), 1);
    expect(mealLabel(tester), '점심');
  });

  for (final (name, tail, expectedMeal, expectedDay) in [
    ('같은 방향 관성', [Offset(0, -50)], '점심', 0),
    ('반전', [Offset(0, 50)], '저녁', 0),
    ('교차 축', [Offset(40, 0), Offset(40, 0)], '점심', 1),
  ]) {
    testWidgets('끼니 배치를 기다리던 휠이 전환을 확정한 뒤에도 $name 입력을 판정한다', (tester) async {
      await mount(tester);
      final controller = tester
          .widget<NestedPageScrollView>(
            find.byType(NestedPageScrollView).hitTestable().first,
          )
          .controller;
      controller.jumpToPage(2);
      // 아직 저녁 본문이 배치되지 않은 프레임에 점심 방향 입력과 후속 입력을 보낸다.
      for (final delta in [const Offset(0, -50), ...tail]) {
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: const Offset(200, 300),
            scrollDelta: delta,
          ),
        );
      }
      await tester.pumpAndSettle();
      expect(mealLabel(tester), expectedMeal);
      expect(day(tester), expectedDay);
    });
  }

  testWidgets('Flutter가 trackpad로 분류한 50px 입력은 원래 페이지로 돌아온다', (tester) async {
    await mount(tester);
    for (final delta in [const Offset(50, 0), const Offset(0, 50)]) {
      await wheel(tester, delta, kind: PointerDeviceKind.trackpad);
      await tester.pump(const Duration(milliseconds: 181));
      await tester.pumpAndSettle();
    }
    expect(day(tester), 0);
    expect(mealLabel(tester), '아침');
  });

  testWidgets('확정되지 않은 세로 휠 입력 중 식단 화면을 닫을 수 있다', (tester) async {
    await mount(tester);
    await wheel(tester, const Offset(0, 20));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  });

  for (final settling in [true, false]) {
    testWidgets(
      '휠 세션 종료 뒤 Shift를 떼면 ${settling ? "정렬 중에도" : "도착 후에도"} 끼니를 넘긴다',
      (tester) async {
        await mount(tester, initialDay: DayOfWeek.tue);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        try {
          for (final delta in [-70.0, -20.0, -10.0]) {
            await wheel(tester, Offset(0, delta));
            await tester.pump(const Duration(milliseconds: 10));
          }
          await tester.pump(Duration(milliseconds: settling ? 170 : 290));
        } finally {
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        }
        await wheel(tester, const Offset(0, 50));
        await tester.pumpAndSettle();
        expect(day(tester), 0);
        expect(mealLabel(tester), '점심');
      },
    );
  }

  testWidgets('세로 휠 세션이 끝난 후 Shift를 누른 한 칸은 요일을 넘긴다', (tester) async {
    await mount(tester);
    for (final delta in [70.0, 20.0, 10.0]) {
      await wheel(tester, Offset(0, delta));
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pump(const Duration(milliseconds: 170));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    try {
      await wheel(tester, const Offset(0, 50));
      await tester.pumpAndSettle();
      expect(day(tester), 1);
      expect(mealLabel(tester), '점심');
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }
  });

  testWidgets('Shift를 뗀 뒤 새로 민 세로 입력은 정렬 대기열에서도 세로로 전달한다', (tester) async {
    await mount(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    try {
      for (final delta in [80.0, 24.0, 12.0, 8.0, 6.0, 4.0]) {
        await wheel(tester, Offset(0, delta));
        await tester.pump(const Duration(milliseconds: 20));
      }
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }
    await wheel(tester, const Offset(2, 40));
    await tester.pump(const Duration(milliseconds: 20));
    await wheel(tester, const Offset(3, 42));
    await tester.pumpAndSettle();
    expect(day(tester), 1);
    expect(mealLabel(tester), '점심');
  });

  testWidgets('220ms 간격 휠 다섯 칸을 정렬이 끝날 때마다 한 칸씩 반영한다', (tester) async {
    await mount(tester);
    for (var i = 0; i < 5; i++) {
      await wheel(tester, const Offset(50, 0));
      await tester.pump(const Duration(milliseconds: 220));
    }
    await tester.pumpAndSettle();
    expect(day(tester), 5);
  });

  testWidgets('끼니 휠의 감속 뒤 두 번째 스와이프를 받아들인다', (tester) async {
    await mount(tester);
    for (final d in <double>[80, 24, 12, 8, 6, 4, 40, 42, 28, 10, 4]) {
      await wheel(tester, Offset(0, d));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    expect(day(tester), 0);
    expect(mealLabel(tester), '저녁');
  });

  testWidgets('첫 정렬이 끝나기 전에 두 번 더 민 입력도 세 요일을 넘긴다', (tester) async {
    await mount(tester);
    for (final d in <double>[
      80,
      22,
      12,
      8,
      3,
      3,
      3,
      40,
      42,
      16,
      9,
      5,
      3,
      3,
      3,
      40,
      42,
    ]) {
      await wheel(tester, Offset(d, 0));
      await tester.pump(const Duration(milliseconds: 18));
    }
    await tester.pumpAndSettle();
    expect(day(tester), 3);
  });

  testWidgets('버스트가 멎은 뒤 늦게 도착한 관성 한 번으로는 다음 요일을 넘기지 않는다', (tester) async {
    await mount(tester);
    for (final d in <double>[100, 24, 8]) {
      await wheel(tester, Offset(d, 0));
      await tester.pump(const Duration(milliseconds: 15));
    }
    await tester.pump(const Duration(milliseconds: 320));
    await wheel(tester, const Offset(85, 0));
    await tester.pumpAndSettle();
    expect(day(tester), 1);
    await tester.pump(const Duration(milliseconds: 380));
  });

  testWidgets('일요일 정렬 전에 받아 둔 휠 한 칸으로 다음 주를 열지 않는다', (tester) async {
    var opened = 0;
    await mount(
      tester,
      initialDay: DayOfWeek.sat,
      onNextWeek: () async {
        opened++;
      },
    );
    await wheel(tester, const Offset(120, 0));
    await tester.pump(const Duration(milliseconds: 220));
    await wheel(tester, const Offset(140, 0));
    await tester.pumpAndSettle();
    expect(day(tester), 6);
    expect(opened, 0);
    await wheel(tester, const Offset(140, 0));
    await tester.pump(const Duration(milliseconds: 181));
    expect(opened, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('정렬 중 탭 선택은 대기 중인 다음 요일 입력을 취소한다', (tester) async {
    await mount(tester);
    await wheel(tester, const Offset(120, 0));
    await tester.pump(const Duration(milliseconds: 220));
    await wheel(tester, const Offset(120, 0));
    await tester.tap(find.text('목'));
    await tester.pumpAndSettle();
    expect(day(tester), 3);
  });

  for (final (first, second, expected) in [
    (15.0, 15.0, 30.0),
    (44.0, 1.0, 0.0),
  ]) {
    testWidgets(
      '요일 정렬 중 들어온 세로 ${first.toInt()}+${second.toInt()}px를 도착 본문에서 판정한다',
      (tester) async {
        final meal = WeekMeal.empty();
        meal[DayOfWeek.tue][MealOfDay.breakfast][Cafeteria.student].add(
          Meal.regular(
            menu: List.generate(55, (i) => MealMenuItem(ko: '화요일 메뉴 $i')),
          ),
        );
        await mount(tester, weekMeal: meal);
        await wheel(tester, const Offset(100, 0));
        await tester.pump(const Duration(milliseconds: 25));
        await wheel(tester, Offset(0, first));
        await tester.pump(const Duration(milliseconds: 15));
        await wheel(tester, Offset(0, second));
        await tester.pumpAndSettle();
        expect(day(tester), 1);
        final content = tester.widget<SingleChildScrollView>(
          find
              .ancestor(
                of: find.text('화요일 메뉴 0'),
                matching: find.byType(SingleChildScrollView),
              )
              .first,
        );
        expect(content.controller!.offset, closeTo(expected, 0.01));
        expect(mealLabel(tester), '아침');
      },
    );
  }

  testWidgets('정렬 중 충분한 반대 축 입력은 도착 요일의 다음 끼니로 전달한다', (tester) async {
    await mount(tester);
    await wheel(tester, const Offset(100, 0));
    await tester.pump(const Duration(milliseconds: 30));
    await wheel(tester, const Offset(2, 36));
    await tester.pump(const Duration(milliseconds: 20));
    await wheel(tester, const Offset(1, 40));
    await tester.pumpAndSettle();
    expect(day(tester), 1);
    expect(mealLabel(tester), '점심');
  });

  testWidgets('도착 요일에 읽을 본문이 없으면 작은 교차 입력으로 끼니를 넘기지 않는다', (tester) async {
    await mount(tester);
    for (final d in <double>[100, 16, 8]) {
      await wheel(tester, Offset(d, 0));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await wheel(tester, const Offset(0, 15));
    await tester.pump(const Duration(milliseconds: 15));
    await wheel(tester, const Offset(0, 15));
    await tester.pump(const Duration(milliseconds: 240));
    await wheel(tester, const Offset(0, 60));
    await tester.pumpAndSettle();
    expect(day(tester), 1);
    expect(mealLabel(tester), '아침');
  });

  List<String> recordHaptics(WidgetTester tester) {
    final events = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          events.add(call.arguments as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    return events;
  }

  testWidgets('주 경계 햅틱은 새로 도달한 단계에서 한 번 울린다', (tester) async {
    var changed = 0;
    Future<void> changeWeek() async {
      changed++;
    }

    await mount(tester, initialDay: DayOfWeek.sun, onNextWeek: changeWeek);
    const start = Offset(350, 300);
    final events = recordHaptics(tester);
    var gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump();
    expect(events, isEmpty);
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump();
    }
    expect(events, [
      'HapticFeedbackType.selectionClick',
      'HapticFeedbackType.selectionClick',
      'HapticFeedbackType.selectionClick',
      'HapticFeedbackType.lightImpact',
    ]);
    // 터치스크린은 게이지가 차도 손을 떼기 전까지 전환하지 않는다.
    await tester.pump(const Duration(seconds: 1));
    expect(changed, 0);
    expect(
      tester
          .widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          )
          .value,
      1,
    );
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-60, 0));
    await tester.pump();
    expect(events, hasLength(4));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(events, hasLength(4));
    expect(changed, 1);

    // 새 터치로 여러 단계를 한 번에 당기면 도착 단계에서만 울린다.
    gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-150, 0));
    await tester.pump();
    expect(events, hasLength(5));
    expect(events.last, 'HapticFeedbackType.lightImpact');
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(events, hasLength(5));
  });

  testWidgets('주 경계 휠과 마우스 드래그에는 햅틱을 주지 않는다', (tester) async {
    await mount(tester, initialDay: DayOfWeek.sun, onNextWeek: () async {});
    final events = recordHaptics(tester);
    await wheel(tester, const Offset(150, 0));
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(
      const Offset(350, 300),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-150, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(events, isEmpty);
  });

  testWidgets('대각선 휠은 세션 중 성분 크기가 바뀌어도 처음 선택한 축을 유지한다', (tester) async {
    await mount(tester);
    final tab = tester.widget<TabBar>(find.byType(TabBar)).controller!;
    await wheel(tester, const Offset(35, 20));
    await tester.pump(const Duration(milliseconds: 20));
    await wheel(tester, const Offset(40, 90));
    await tester.pumpAndSettle();
    expect(tab.index, 1);
    expect(
      tester
          .widget<MealOfDaySwitchButton>(find.byType(MealOfDaySwitchButton))
          .label,
      '아침',
    );
    await wheel(tester, const Offset(20, 35));
    await tester.pump(const Duration(milliseconds: 20));
    await wheel(tester, const Offset(90, 40));
    await tester.pumpAndSettle();
    expect(tab.index, 1);
    expect(
      tester
          .widget<MealOfDaySwitchButton>(find.byType(MealOfDaySwitchButton))
          .label,
      '점심',
    );
  });

  for (final forward in [true, false]) {
    testWidgets(
      '${forward ? '일요일' : '월요일'} 도착 직후 다시 밀면 관성이 끝나기 전에 주 경계 게이지가 시작된다',
      (tester) async {
        var requests = 0;
        Future<void> request() async {
          requests++;
        }

        await mount(
          tester,
          initialDay: forward ? DayOfWeek.sat : DayOfWeek.tue,
          onNextWeek: forward ? request : null,
          onPreviousWeek: forward ? null : request,
        );
        Future<void> swipe(double d) => wheel(
          tester,
          Offset(forward ? d : -d, 0),
          kind: forward ? PointerDeviceKind.mouse : PointerDeviceKind.trackpad,
        );
        await swipe(100);
        for (var i = 0; i < 16; i++) {
          await tester.pump(const Duration(milliseconds: 20));
          await swipe(6);
        }
        expect(day(tester), forward ? 6 : 0);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        await swipe(40);
        await tester.pump(const Duration(milliseconds: 15));
        await swipe(45);
        final gauge = tester.widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator),
        );
        expect(gauge.value, closeTo(85 / 120, 0.001));
        expect(requests, 0);
        await swipe(40);
        await tester.pump(const Duration(milliseconds: 181));
        expect(requests, 1);
        await tester.pumpAndSettle();
      },
    );
  }

  testWidgets('일요일 정렬 전후에 걸친 재가속으로는 주 경계 게이지를 시작하지 않는다', (tester) async {
    var opened = 0;
    await mount(
      tester,
      initialDay: DayOfWeek.sat,
      onNextWeek: () async {
        opened++;
      },
    );
    await wheel(tester, const Offset(100, 0));
    const cadence = Duration(milliseconds: 20);
    final beforeArrival =
        ResistantPageMotion.transitionDuration -
        const Duration(milliseconds: 10);
    var elapsed = Duration.zero;
    while (elapsed + cadence < beforeArrival) {
      await tester.pump(cadence);
      elapsed += cadence;
      await wheel(tester, const Offset(6, 0));
    }
    await tester.pump(beforeArrival - elapsed);
    await wheel(tester, const Offset(65, 0));
    await tester.pump(const Duration(milliseconds: 30));
    expect(day(tester), 6);
    for (var i = 0; i < 3; i++) {
      await wheel(tester, const Offset(65, 0));
      await tester.pump(const Duration(milliseconds: 15));
      expect(find.byType(CircularProgressIndicator), findsNothing);
    }
    await tester.pumpAndSettle();
    expect(opened, 0);
  });

  testWidgets('일요일 도착과 같은 휠 관성은 다음 주를 열지 않고 새 세션만 연다', (tester) async {
    var opened = 0;
    await mount(
      tester,
      initialDay: DayOfWeek.sat,
      onNextWeek: () async {
        opened++;
      },
    );
    for (var i = 0; i < 12; i++) {
      await wheel(tester, const Offset(100, 0));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pumpAndSettle();
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 6);
    expect(opened, 0);
    await wheel(tester, const Offset(80, 0));
    await tester.pump(const Duration(milliseconds: 20));
    await wheel(tester, const Offset(80, 0));
    expect(opened, 0);
    await tester.pump(const Duration(milliseconds: 170));
    expect(opened, 0);
    await tester.pump(const Duration(milliseconds: 20));
    expect(opened, 1);
  });

  for (final forward in [true, false]) {
    testWidgets(
      '${forward ? '일요일' : '월요일'} 정렬 중 새 터치는 경계까지 남은 거리를 제외하고 주를 전환한다',
      (tester) async {
        var changed = 0;
        Future<void> changeWeek() async {
          changed++;
        }

        await mount(
          tester,
          initialDay: forward ? DayOfWeek.sat : DayOfWeek.tue,
          onNextWeek: forward ? changeWeek : null,
          onPreviousWeek: forward ? null : changeWeek,
        );
        final direction = forward ? -1.0 : 1.0;
        ScrollPosition position() => tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byType(TabBarView),
                    matching: find.byWidgetPredicate(
                      (widget) =>
                          widget is Scrollable &&
                          axisDirectionToAxis(widget.axisDirection) ==
                              Axis.horizontal,
                    ),
                  )
                  .first,
            )
            .position;

        var gesture = await tester.startGesture(const Offset(200, 300));
        await gesture.moveBy(Offset(direction * 30, 0));
        await gesture.moveBy(Offset(direction * 240, 0));
        await tester.pump(const Duration(milliseconds: 100));
        await gesture.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(position().isScrollingNotifier.value, isTrue);
        expect(changed, 0);
        final unrelated = await tester.startGesture(
          const Offset(320, 300),
          pointer: 9,
        );
        await unrelated.cancel();

        gesture = await tester.startGesture(const Offset(200, 300));
        await gesture.moveBy(Offset(direction * 30, 0));
        await tester.pump();
        final remaining = forward
            ? position().maxScrollExtent - position().pixels
            : position().pixels - position().minScrollExtent;
        expect(remaining, greaterThan(0));
        expect(remaining, lessThan(180));
        await gesture.moveBy(Offset(direction * 180, 0));
        await tester.pump();
        expect(
          tester
              .widget<CircularProgressIndicator>(
                find.byType(CircularProgressIndicator),
              )
              .value,
          closeTo((180 - remaining) / 120, 0.001),
        );
        await gesture.moveBy(Offset(direction * 130, 0));
        await tester.pump();
        expect(changed, 0);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(changed, 1);
      },
    );
  }

  testWidgets('주 경계에 도착한 첫 터치는 그대로 더 당겨도 다음 주를 열지 않는다', (tester) async {
    var changed = 0;
    await mount(
      tester,
      initialDay: DayOfWeek.sat,
      onNextWeek: () async {
        changed++;
      },
    );
    final gesture = await tester.startGesture(const Offset(350, 300));
    await gesture.moveBy(const Offset(-30, 0));
    await gesture.moveBy(const Offset(-400, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-160, 0));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(changed, 0);
  });

  for (final towardSunday in [true, false]) {
    testWidgets(
      towardSunday
          ? '일요일 정렬 중 새 터치를 반대 방향으로 시작하면 주 진입을 허용하지 않는다'
          : '일요일에서 멀어지는 정렬 중에는 새 터치를 다음 주 방향으로 밀어도 진입하지 않는다',
      (tester) async {
        var requests = 0;
        await mount(
          tester,
          initialDay: towardSunday ? DayOfWeek.sat : DayOfWeek.sun,
          onNextWeek: () async {
            requests++;
          },
        );
        final direction = towardSunday ? -1.0 : 1.0;
        var gesture = await tester.startGesture(const Offset(200, 300));
        await gesture.moveBy(Offset(direction * 30, 0));
        await gesture.moveBy(Offset(direction * 240, 0));
        await tester.pump(const Duration(milliseconds: 100));
        await gesture.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        gesture = await tester.startGesture(const Offset(200, 300));
        await gesture.moveBy(Offset(-direction * 30, 0));
        if (towardSunday) {
          await gesture.moveBy(const Offset(20, 0));
          await tester.pump();
        }
        await gesture.moveBy(const Offset(-500, 0));
        await tester.pump();
        await gesture.moveBy(const Offset(-160, 0));
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsNothing);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(requests, 0);
      },
    );
  }

  for (final forward in [true, false]) {
    testWidgets(
      '${forward ? '다음 주' : '이번 주'} 게이지가 차면 트랙패드 관성 중에도 한 번만 요청하고 복귀한다',
      (tester) async {
        var requests = 0;
        Future<void> request() async {
          requests++;
        }

        await mount(
          tester,
          initialDay: forward ? DayOfWeek.sun : DayOfWeek.mon,
          onNextWeek: forward ? request : null,
          onPreviousWeek: forward ? null : request,
        );
        Future<void> trackpad(double distance) => wheel(
          tester,
          Offset(forward ? distance : -distance, 0),
          kind: forward ? PointerDeviceKind.mouse : PointerDeviceKind.trackpad,
        );
        await trackpad(85);
        await trackpad(55);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 25));
          await trackpad(i < 8 ? 24 : 6);
          if (i == 8) expect(requests, 1);
        }
        await tester.pumpAndSettle();
        expect(requests, 1);
        expect(find.byType(CircularProgressIndicator), findsNothing);
      },
    );
  }

  Future<void> mountWithPreview(WidgetTester tester) async {
    await mount(
      tester,
      initialDay: DayOfWeek.sun,
      onNextWeek: () async {
        final context = tester.element(find.byType(WeekMenuScaffold));
        final home = context.widget as WeekMenuScaffold;
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => WeekMenuScaffold(
              mondayOfWeek: home.mondayOfWeek.add(const Duration(days: 7)),
              initialDayOfWeek: DayOfWeek.mon,
              initialMealOfDay: MealOfDay.breakfast,
              appInfo: home.appInfo,
              mealFuture: Future.value(WeekMeal.empty()),
            ),
          ),
        );
      },
    );
  }

  testWidgets('미리보기로 이어진 관성은 월요일을 유지하고 새 스와이프는 화요일로 넘긴다', (tester) async {
    await mountWithPreview(tester);
    await wheel(tester, const Offset(135, 0));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 25));
      await wheel(tester, const Offset(12, 0));
    }
    expect(day(tester), 0);
    await wheel(tester, const Offset(40, 0));
    await tester.pump(const Duration(milliseconds: 15));
    await wheel(tester, const Offset(45, 0));
    await tester.pumpAndSettle();
    expect(day(tester), 1);
  });

  testWidgets('미리보기에서 220ms 간격의 두 번째 휠 한 칸부터 요일을 넘긴다', (tester) async {
    await mountWithPreview(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    try {
      for (var i = 0; i < 3; i++) {
        if (i > 0) await tester.pump(const Duration(milliseconds: 120));
        await wheel(tester, const Offset(0, 50));
      }
      for (var i = 0; i < 3; i++) {
        // 화면 전환 도중에도 같은 간격으로 계속 굴린다.
        for (var frame = 0; frame < 11; frame++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        await wheel(tester, const Offset(0, 50));
        if (i == 0) {
          expect(
            tester
                .widgetList<TabBar>(find.byType(TabBar))
                .last
                .controller!
                .index,
            0,
          );
        }
      }
      await tester.pumpAndSettle();
      expect(day(tester), 2);
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }
  });

  for (final tab in [true, false]) {
    testWidgets('주 요청 뒤 ${tab ? "요일 탭을 누르면" : "새 드래그를 시작하면"} 다음 휠을 받는다', (
      tester,
    ) async {
      var requests = 0;
      await mount(
        tester,
        initialDay: DayOfWeek.sun,
        onNextWeek: () async {
          requests++;
        },
      );
      for (var i = 0; i < 3; i++) {
        await wheel(tester, const Offset(50, 0));
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pump(const Duration(milliseconds: 181));
      expect(requests, 1);
      if (tab) {
        await tester.tap(find.text('일'));
      } else {
        final touch = await tester.startGesture(const Offset(200, 300));
        await touch.moveBy(const Offset(0, 30));
        await tester.pump();
        await touch.up();
      }
      await tester.pump();
      await wheel(tester, const Offset(150, 0));
      await tester.pump(const Duration(milliseconds: 181));
      expect(requests, 2);
      await tester.pumpAndSettle();
    });
  }

  testWidgets('주 경계에서 짧은 입력과 반대 입력은 다음 주를 열지 않는다', (tester) async {
    var opened = 0;
    await mount(
      tester,
      initialDay: DayOfWeek.sun,
      onNextWeek: () async {
        opened++;
      },
    );
    await wheel(tester, const Offset(60, 0));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(opened, 0);
    await wheel(tester, const Offset(150, 0));
    await wheel(tester, const Offset(-100, 0));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(opened, 0);
  });

  testWidgets('주 경계는 같은 터치에서 되돌렸다 다시 당길 수 있다', (tester) async {
    var changed = 0;
    Future<void> changeWeek() async {
      changed++;
    }

    await mount(tester, initialDay: DayOfWeek.sun, onNextWeek: changeWeek);
    final gesture = await tester.startGesture(const Offset(200, 300));
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-50, 0));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    // 원위치를 조금 지나도 선택 요일이 바뀌기 전이면 재진입할 수 있다.
    await gesture.moveBy(const Offset(80, 0));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await gesture.moveBy(const Offset(-80, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-160, 0));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(changed, 0);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(changed, 1);
  });

  for (final button in [true, false]) {
    testWidgets('주 경계 복귀 중 ${button ? '버튼' : '세로 입력'}으로 끼니를 바꿀 수 있다', (
      tester,
    ) async {
      await mount(tester, initialDay: DayOfWeek.sun, onNextWeek: () async {});
      final origin = tester.getCenter(find.byType(TabBarView)).dx;
      final gesture = await tester.startGesture(const Offset(200, 300));
      await gesture.moveBy(const Offset(-30, 0));
      await gesture.moveBy(const Offset(-80, 0));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.getCenter(find.byType(TabBarView)).dx, lessThan(origin));
      if (button) {
        await tester.tap(find.byType(MealOfDaySwitchButton));
      } else {
        await wheel(tester, const Offset(0, 150));
      }
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<MealOfDaySwitchButton>(find.byType(MealOfDaySwitchButton))
            .label,
        '점심',
      );
    });
  }

  testWidgets('보조 포인터 취소는 진행 중인 주 경계 드래그를 끝내지 않는다', (tester) async {
    var changed = 0;
    await mount(
      tester,
      initialDay: DayOfWeek.sun,
      onNextWeek: () async {
        changed++;
      },
    );
    final gesture = await tester.startGesture(
      const Offset(200, 300),
      pointer: 1,
    );
    await gesture.moveBy(const Offset(-30, 0));
    await gesture.moveBy(const Offset(-80, 0));
    await tester.pump();
    final before = tester.getCenter(find.byType(TabBarView)).dx;
    final secondary = await tester.startGesture(
      const Offset(320, 300),
      pointer: 2,
    );
    await secondary.cancel();
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getCenter(find.byType(TabBarView)).dx, closeTo(before, 0.01));
    await gesture.moveBy(const Offset(-80, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(changed, 1);
  });

  testWidgets('주 경계는 스프링으로 복귀하고 다시 잡으면 현재 위치에서 이어진다', (tester) async {
    var changed = 0;
    await mount(
      tester,
      initialDay: DayOfWeek.sun,
      onNextWeek: () async {
        changed++;
      },
    );
    final events = recordHaptics(tester);
    double centerX() => tester.getCenter(find.byType(TabBarView)).dx;
    final origin = centerX();
    var gesture = await tester.startGesture(const Offset(200, 300));
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-80, 0));
    await tester.pump();
    final pulled = centerX();
    expect(pulled, lessThan(origin));
    // 정지 후 놓아 복귀 속도만 검증한다.
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await tester.pump();
    expect(centerX(), closeTo(pulled, 0.01));
    await tester.pump(const Duration(milliseconds: 80));
    final returning = centerX();
    expect(returning, greaterThan(pulled));
    expect(returning, lessThan(origin));
    gesture = await tester.startGesture(const Offset(200, 300));
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump();
    expect(centerX(), closeTo(returning, 0.01));
    final hapticCount = events.length;
    final distance =
        tester
            .widget<CircularProgressIndicator>(
              find.byType(CircularProgressIndicator),
            )
            .value! *
        120;
    final toNextStep = (distance / 30).floor() * 30 + 30 - distance;
    // 다시 잡은 거리의 단계는 반복하지 않고 다음 단계부터 울린다.
    await gesture.moveBy(Offset(-toNextStep / 2, 0));
    await tester.pump();
    expect(events, hasLength(hapticCount));
    await gesture.moveBy(Offset(-toNextStep / 2 - 1, 0));
    await tester.pump();
    expect(events, hasLength(hapticCount + 1));
    expect(events.last, 'HapticFeedbackType.selectionClick');
    final repulled = centerX();
    expect(repulled, lessThan(returning));
    await tester.pump(const Duration(milliseconds: 100));
    expect(centerX(), closeTo(repulled, 0.01));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(centerX(), closeTo(origin, 0.01));
    expect(changed, 0);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('주 경계 진입 확정 시에도 스프링으로 복귀한다', (tester) async {
    var opened = 0;
    await mount(
      tester,
      initialDay: DayOfWeek.sun,
      onNextWeek: () async {
        opened++;
      },
    );
    final gesture = await tester.startGesture(const Offset(350, 300));
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-160, 0));
    await tester.pump();
    expect(opened, 0);
    final origin = tester.view.physicalSize.width / 2;
    double centerX() => tester.getCenter(find.byType(TabBarView)).dx;
    final pulled = centerX();
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    expect(opened, 1);
    await tester.pump();
    expect(centerX(), closeTo(pulled, 0.01));
    await tester.pump(const Duration(milliseconds: 80));
    expect(centerX(), greaterThan(pulled));
    expect(centerX(), lessThan(origin));
    await tester.pumpAndSettle();
    expect(centerX(), closeTo(origin, 0.01));
    expect(opened, 1);
  });

  testWidgets('게시 정보 대기 중에도 끼니 버튼과 세로·가로 입력을 사용할 수 있다', (tester) async {
    final pending = Completer<void>();
    await mount(
      tester,
      initialDay: DayOfWeek.sun,
      onNextWeek: () => pending.future,
    );
    await wheel(tester, const Offset(150, 0));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    String meal() => tester
        .widget<MealOfDaySwitchButton>(find.byType(MealOfDaySwitchButton))
        .label;
    await tester.tap(find.byType(MealOfDaySwitchButton));
    await tester.pumpAndSettle();
    expect(meal(), '점심');
    await wheel(tester, const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(meal(), '저녁');
    await wheel(tester, const Offset(-35, 0));
    // 이전 요청의 완료가 새 가로 입력 세션의 축을 초기화하면 안 된다.
    pending.complete();
    await tester.pump();
    await wheel(tester, const Offset(-90, 200));
    await tester.pumpAndSettle();
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 5);
    expect(meal(), '저녁');
  });

  testWidgets('주 경계 대기 중 요일 탭을 누르면 진입을 취소한다', (tester) async {
    var opened = 0;
    await mount(
      tester,
      initialDay: DayOfWeek.sun,
      onNextWeek: () async {
        opened++;
      },
    );
    await wheel(tester, const Offset(150, 0));
    await tester.tap(find.text('월'));
    await tester.pumpAndSettle();
    expect(opened, 0);
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 0);
  });

  for (final (horizontalWheel, verticalInput) in [(false, '터치'), (true, '휠')]) {
    testWidgets(
      '가로 ${horizontalWheel ? '휠' : '드래그'} 정렬 중 세로 $verticalInput 입력을 차단한다',
      (tester) async {
        await mount(tester);
        final horizontal = tester
            .widgetList<PageView>(find.byType(PageView))
            .singleWhere((view) => view.scrollDirection == Axis.horizontal)
            .controller!;
        final tab = tester.widget<TabBar>(find.byType(TabBar)).controller!;
        if (horizontalWheel) {
          await tester.sendEventToBinding(
            const PointerScrollEvent(
              position: Offset(200, 300),
              scrollDelta: Offset(100, 0),
            ),
          );
          await tester.pump();
          // 휠 세션의 타이머가 끝나도 300ms 페이지 정렬은 진행 중이다.
          await tester.pump(const Duration(milliseconds: 190));
        } else {
          final gesture = await tester.startGesture(const Offset(200, 300));
          await gesture.moveBy(const Offset(-30, 0));
          await tester.pump(const Duration(milliseconds: 20));
          await gesture.moveBy(const Offset(-240, 0));
          await tester.pump(const Duration(milliseconds: 20));
          await gesture.up();
          await tester.pump();
        }
        expect(horizontal.page, greaterThan(0));
        expect(horizontal.page, lessThan(1));
        const center = Offset(320, 300);
        if (verticalInput == '휠') {
          await tester.sendEventToBinding(
            const PointerScrollEvent(
              position: center,
              scrollDelta: Offset(0, 400),
            ),
          );
        } else {
          final gesture = await tester.startGesture(center);
          await gesture.moveBy(const Offset(0, -30));
          await tester.pump(const Duration(milliseconds: 10));
          await gesture.moveBy(const Offset(0, -280));
          await tester.pump(const Duration(milliseconds: 10));
          await gesture.up();
        }
        await tester.pump();
        expect(
          tester
              .widget<MealOfDaySwitchButton>(find.byType(MealOfDaySwitchButton))
              .label,
          '아침',
        );
        for (final view in tester.widgetList<NestedPageScrollView>(
          find.byType(NestedPageScrollView, skipOffstage: false),
        )) {
          if (view.controller.hasClients) expect(view.controller.page, 0);
        }
        await tester.pumpAndSettle();
        expect(horizontal.page, 1);
        expect(tab.index, 1);
        expect(
          tester
              .widget<MealOfDaySwitchButton>(find.byType(MealOfDaySwitchButton))
              .label,
          '아침',
        );
        // 정렬 완료 후에는 세로 입력이 정상적으로 다시 가능하다.
        await tester.sendEventToBinding(
          const PointerScrollEvent(
            position: center,
            scrollDelta: Offset(0, 400),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<MealOfDaySwitchButton>(find.byType(MealOfDaySwitchButton))
              .label,
          '점심',
        );
      },
    );
  }

  for (final input in ['드래그', '휠']) {
    testWidgets('끼니 이동 중 가로 $input 입력을 무시한다', (tester) async {
      await mount(tester);
      final tab = tester.widget<TabBar>(find.byType(TabBar)).controller!;
      await tester.tap(find.byType(MealOfDaySwitchButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      if (input == '휠') {
        await tester.sendEventToBinding(
          const PointerScrollEvent(
            position: Offset(200, 300),
            scrollDelta: Offset(400, 0),
          ),
        );
      } else {
        final gesture = await tester.startGesture(const Offset(200, 300));
        await gesture.moveBy(const Offset(-30, 0));
        await tester.pump();
        await gesture.moveBy(const Offset(-240, 0));
        await gesture.up();
      }
      await tester.pumpAndSettle();
      expect(tab.index, 0);
      expect(
        tester
            .widget<MealOfDaySwitchButton>(find.byType(MealOfDaySwitchButton))
            .label,
        '점심',
      );

      await wheel(tester, const Offset(400, 0));
      await tester.pumpAndSettle();
      expect(tab.index, 1);
    });
  }

  testWidgets('끼니 버튼을 연속으로 누르면 마지막 이동이 끝날 때까지 요일을 잠근다', (tester) async {
    await mount(tester);
    final tab = tester.widget<TabBar>(find.byType(TabBar)).controller!;
    await tester.tap(find.byType(MealOfDaySwitchButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    await tester.tap(find.byType(MealOfDaySwitchButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    await tester.tap(find.text('화'), warnIfMissed: false);
    await tester.pump();
    expect(tab.index, 0);
    expect(
      tester
          .widget<MealOfDaySwitchButton>(find.byType(MealOfDaySwitchButton))
          .label,
      '저녁',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('화'));
    await tester.pumpAndSettle();
    expect(tab.index, 1);
    for (final view in tester.widgetList<NestedPageScrollView>(
      find.byType(NestedPageScrollView, skipOffstage: false),
    )) {
      if (view.controller.hasClients) expect(view.controller.page, 2);
    }
  });

  for (final useWheel in [false, true]) {
    testWidgets(
      '요일을 ${useWheel ? "휠로" : "탭으로"} 넘기는 동안 끼니 버튼을 잠그고 도착하면 다시 받는다',
      (tester) async {
        await mount(tester);
        if (useWheel) {
          await wheel(tester, const Offset(100, 0));
          // 휠 입력이 끊긴 뒤에도 요일 이동이 끝날 때까지 버튼을 잠근다.
          await tester.pump(const Duration(milliseconds: 190));
        } else {
          await tester.tap(find.text('화'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 30));
        }
        await tester.tap(
          find.byType(MealOfDaySwitchButton),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
        expect(day(tester), 1);
        expect(mealLabel(tester), '아침');
        await tester.tap(find.byType(MealOfDaySwitchButton));
        await tester.pumpAndSettle();
        expect(mealLabel(tester), '점심');
      },
    );
  }

  testWidgets('가로 pan/zoom 트랙패드는 요일을 이동하고 끼니는 유지한다', (tester) async {
    await mount(tester);
    final pointer = TestPointer(1, PointerDeviceKind.trackpad);
    const center = Offset(200, 300);
    await tester.sendEventToBinding(pointer.panZoomStart(center));
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(center, pan: const Offset(-40, 5)),
    );
    await tester.pump();
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(center, pan: const Offset(-300, 10)),
    );
    await tester.pump();
    await tester.sendEventToBinding(pointer.panZoomEnd());
    await tester.pumpAndSettle();
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 1);
    expect(
      tester
          .widget<MealOfDaySwitchButton>(find.byType(MealOfDaySwitchButton))
          .label,
      '아침',
    );
  });

  testWidgets('휠 페이지 이동 중 요일을 바꾸면 이전 요일의 종료 타이머를 취소한다', (tester) async {
    await mount(tester);
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(200, 300),
        scrollDelta: Offset(0, 100),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('토'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 5);
    expect(
      tester
          .widget<MealOfDaySwitchButton>(find.byType(MealOfDaySwitchButton))
          .label,
      '아침',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('작은 화면과 큰 글씨에서 키보드와 스크린 리더 탐색으로 마지막 메뉴까지 접근한다', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      tester.view.physicalSize = const Size(360, 520);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final meal = WeekMeal.empty();
      meal[DayOfWeek.mon][MealOfDay.breakfast][Cafeteria.dormitory].add(
        Meal.regular(
          menu: List.generate(8, (i) => MealMenuItem(ko: '기숙사 메뉴 $i')),
        ),
      );
      meal[DayOfWeek.mon][MealOfDay.breakfast][Cafeteria.student].add(
        Meal.regular(
          menu: List.generate(8, (i) => MealMenuItem(ko: '학생 메뉴 $i')),
        ),
      );
      meal[DayOfWeek.mon][MealOfDay.breakfast][Cafeteria.faculty].add(
        Meal.regular(
          menu: const [
            MealMenuItem(ko: '교직원 메뉴'),
            MealMenuItem(ko: '마지막 메뉴'),
          ],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ko'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          ),
          home: WeekMenuScaffold(
            mondayOfWeek: DateTime.utc(2026, 10, 5),
            initialDayOfWeek: DayOfWeek.mon,
            initialMealOfDay: MealOfDay.breakfast,
            mealFuture: Future.value(meal),
            appInfo: Future.value(
              AppInfo.fromJson({
                'announcement': null,
                'operatingHours': {
                  'weekday': <String, dynamic>{},
                  'weekend': <String, dynamic>{},
                },
              }),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final viewport = tester.getRect(find.byType(TabBarView));
      expect(
        tester.getRect(find.text('마지막 메뉴')).bottom,
        greaterThan(viewport.bottom),
      );

      // 키보드 PageDown으로 마지막 메뉴까지 내려갈 수 있다.
      for (var i = 0; i < 8; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
        await tester.pumpAndSettle();
      }
      expect(mealLabel(tester), '아침');
      expect(
        tester.getRect(find.text('마지막 메뉴')).bottom,
        lessThanOrEqualTo(viewport.bottom + 0.01),
      );

      // PageUp으로 다시 맨 위로 올라간 뒤 showOnScreen으로도 마지막 메뉴 카드에 도달한다.
      for (var i = 0; i < 8; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
        await tester.pumpAndSettle();
      }
      expect(
        tester.getRect(find.text('마지막 메뉴')).bottom,
        greaterThan(viewport.bottom),
      );

      final lastMenuNode = tester.getSemantics(find.text('마지막 메뉴'));
      tester
          .renderObject(find.text('마지막 메뉴'))
          .owner!
          .semanticsOwner!
          .performAction(lastMenuNode.id, SemanticsAction.showOnScreen);
      await tester.pumpAndSettle();
      expect(mealLabel(tester), '아침');
      expect(
        tester.getRect(find.text('마지막 메뉴')).bottom,
        lessThanOrEqualTo(viewport.bottom + 0.01),
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('본문 시맨틱 가로 스크롤로 요일을 전환할 수 있다', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await mount(tester);

      final bodyFinder = find.byType(NestedPageScrollView);
      final bodyNode = tester.getSemantics(bodyFinder);
      final semanticsOwner = tester
          .renderObject(bodyFinder)
          .owner!
          .semanticsOwner!;
      expect(
        bodyNode.getSemanticsData().hasAction(SemanticsAction.scrollLeft),
        isTrue,
      );

      semanticsOwner.performAction(bodyNode.id, SemanticsAction.scrollLeft);
      await tester.pumpAndSettle();
      expect(day(tester), 1);

      final tuesdayNode = tester.getSemantics(bodyFinder);
      semanticsOwner.performAction(tuesdayNode.id, SemanticsAction.scrollRight);
      await tester.pumpAndSettle();
      expect(day(tester), 0);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('휠로 끼니 전환 중 PageDown을 눌러도 페이지 정렬이 중단되지 않는다', (tester) async {
    final meal = WeekMeal.empty();
    meal[DayOfWeek.mon][MealOfDay.breakfast][Cafeteria.student].add(
      Meal.regular(
        menu: List.generate(30, (i) => MealMenuItem(ko: '아침 메뉴 $i')),
      ),
    );
    meal[DayOfWeek.mon][MealOfDay.lunch][Cafeteria.student].add(
      Meal.regular(
        menu: List.generate(30, (i) => MealMenuItem(ko: '점심 메뉴 $i')),
      ),
    );
    await mount(tester, weekMeal: meal);

    // 아침 본문 맨 아래로 이동한 뒤 휠로 점심 전환을 시작한다.
    final breakfastScroll = tester
        .widget<SingleChildScrollView>(
          find
              .ancestor(
                of: find.text('아침 메뉴 0'),
                matching: find.byType(SingleChildScrollView),
              )
              .first,
        )
        .controller!;
    breakfastScroll.jumpTo(breakfastScroll.position.maxScrollExtent);
    await tester.pump();

    await wheel(tester, const Offset(0, 100));
    await tester.pump(const Duration(milliseconds: 150));

    // 전환 중간에 PageDown을 눌러도 두 끼니 사이에 멈추지 않고 점심에 정렬된다.
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();

    final pageController = tester
        .widget<NestedPageScrollView>(find.byType(NestedPageScrollView))
        .controller;
    expect(pageController.page, 1.0);
    expect(mealLabel(tester), '점심');
  });

  testWidgets('드로어가 열려 있을 때 PageDown은 드로어 목록을 스크롤한다', (tester) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final meal = WeekMeal.empty();
    meal[DayOfWeek.mon][MealOfDay.breakfast][Cafeteria.student].add(
      Meal.regular(
        menu: List.generate(30, (i) => MealMenuItem(ko: '아침 메뉴 $i')),
      ),
    );
    final drawerController = ScrollController();
    addTearDown(drawerController.dispose);
    final firstItemFocus = FocusNode();
    addTearDown(firstItemFocus.dispose);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ko'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: WeekMenuScaffold(
          mondayOfWeek: DateTime.utc(2026, 10, 5),
          initialDayOfWeek: DayOfWeek.mon,
          initialMealOfDay: MealOfDay.breakfast,
          mealFuture: Future.value(meal),
          appInfo: Future.value(
            AppInfo.fromJson({
              'announcement': null,
              'operatingHours': {
                'weekday': <String, dynamic>{},
                'weekend': <String, dynamic>{},
              },
            }),
          ),
          drawer: Drawer(
            child: ListView(
              controller: drawerController,
              children: [
                for (var i = 0; i < 30; i++)
                  SizedBox(
                    height: 60,
                    child: TextButton(
                      focusNode: i == 0 ? firstItemFocus : null,
                      onPressed: () {},
                      child: Text('드로어 항목 $i'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final mealScroll = tester
        .widget<SingleChildScrollView>(
          find
              .ancestor(
                of: find.text('아침 메뉴 0'),
                matching: find.byType(SingleChildScrollView),
              )
              .first,
        )
        .controller!;

    tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
    await tester.pumpAndSettle();
    firstItemFocus.requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();

    expect(drawerController.offset, greaterThan(0));
    expect(mealScroll.offset, 0);
  });

  testWidgets('다른 요일에서 끼니 버튼으로 16ms 프레임 전환 후 이전 요일 긴 식단이 상단부터 열린다', (
    tester,
  ) async {
    final meal = WeekMeal.empty();
    for (final (mealOfDay, prefix) in [
      (MealOfDay.breakfast, '아침'),
      (MealOfDay.lunch, '점심'),
      (MealOfDay.dinner, '저녁'),
    ]) {
      meal[DayOfWeek.mon][mealOfDay][Cafeteria.student].add(
        Meal.regular(
          menu: List.generate(30, (i) => MealMenuItem(ko: '월요일 $prefix 메뉴 $i')),
        ),
      );
    }
    await mount(tester, weekMeal: meal);

    Future<void> pump16msFrames([int count = 30]) async {
      for (var i = 0; i < count; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    // 월요일 저녁까지 내려간 뒤 위로 휠을 굴려 점심에 하단 진입(reverse=true)한다.
    await tester.tap(find.byType(MealOfDaySwitchButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MealOfDaySwitchButton));
    await tester.pumpAndSettle();
    expect(mealLabel(tester), '저녁');

    await wheel(tester, const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(mealLabel(tester), '점심');
    final lunchBefore = tester.widget<SingleChildScrollView>(
      find
          .ancestor(
            of: find.text('월요일 점심 메뉴 0'),
            matching: find.byType(SingleChildScrollView),
          )
          .first,
    );
    expect(lunchBefore.reverse, isTrue);

    // 화요일로 이동해 저녁으로 내린 뒤, 16ms 프레임 단위로 끼니 버튼을 눌러 아침으로 전환한다.
    await tester.tap(find.text('화'));
    await tester.pumpAndSettle();
    await wheel(tester, const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(mealLabel(tester), '저녁');

    await tester.tap(find.byType(MealOfDaySwitchButton));
    await pump16msFrames();
    expect(mealLabel(tester), '아침');

    // 월요일로 돌아왔을 때 아침이 하단이 아니라 상단(reverse=false)부터 열려야 한다.
    await tester.tap(find.text('월'));
    await tester.pumpAndSettle();
    final breakfastAfter = tester.widget<SingleChildScrollView>(
      find
          .ancestor(
            of: find.text('월요일 아침 메뉴 0'),
            matching: find.byType(SingleChildScrollView),
          )
          .first,
    );
    expect(breakfastAfter.reverse, isFalse);
    expect(breakfastAfter.controller!.offset, 0);
    expect(find.text('월요일 아침 메뉴 0').hitTestable(), findsOneWidget);

    // 화요일에서 한 번 더 버튼으로 점심으로 이동한 뒤 월요일 점심도 상단부터 열려야 한다.
    await tester.tap(find.text('화'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MealOfDaySwitchButton));
    await pump16msFrames();
    expect(mealLabel(tester), '점심');

    await tester.tap(find.text('월'));
    await tester.pumpAndSettle();
    final lunchAfter = tester.widget<SingleChildScrollView>(
      find
          .ancestor(
            of: find.text('월요일 점심 메뉴 0'),
            matching: find.byType(SingleChildScrollView),
          )
          .first,
    );
    expect(lunchAfter.reverse, isFalse);
    expect(lunchAfter.controller!.offset, 0);
    expect(find.text('월요일 점심 메뉴 0').hitTestable(), findsOneWidget);
  });

  testWidgets('점심에서 끼니 버튼으로 저녁을 선택한 뒤 처음 여는 금요일 탭으로 이동해도 예외가 없다', (
    tester,
  ) async {
    final meal = WeekMeal.empty();
    meal[DayOfWeek.fri][MealOfDay.dinner][Cafeteria.student].add(
      Meal.regular(menu: const [MealMenuItem(ko: '금요일 저녁 메뉴')]),
    );
    await mount(
      tester,
      initialDay: DayOfWeek.mon,
      initialMeal: MealOfDay.lunch,
      weekMeal: meal,
    );

    await tester.tap(find.byType(MealOfDaySwitchButton));
    await tester.pumpAndSettle();
    expect(mealLabel(tester), '저녁');

    await tester.tap(find.text('금'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(day(tester), 4);
    expect(mealLabel(tester), '저녁');
    expect(find.text('금요일 저녁 메뉴'), findsOneWidget);
  });

  testWidgets('휠 전환 직전에 다른 요일을 다녀와도 복귀 후 PageDown과 첫 휠 입력이 본문을 스크롤한다', (
    tester,
  ) async {
    final meal = WeekMeal.empty();
    meal[DayOfWeek.mon][MealOfDay.lunch][Cafeteria.student].add(
      Meal.regular(
        menu: List.generate(50, (i) => MealMenuItem(ko: '월요일 점심 메뉴 $i')),
      ),
    );
    await mount(tester, weekMeal: meal);

    await wheel(tester, const Offset(0, 100));
    await tester.pump(const Duration(milliseconds: 297));
    await tester.tap(find.text('화'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('월'));
    await tester.pumpAndSettle();

    final monPageController = tester
        .widget<NestedPageScrollView>(
          find.byType(NestedPageScrollView).hitTestable().first,
        )
        .controller;
    expect(monPageController.page, closeTo(1.0, 1e-6));

    final lunchInner = tester
        .widget<SingleChildScrollView>(
          find
              .ancestor(
                of: find.text('월요일 점심 메뉴 0'),
                matching: find.byType(SingleChildScrollView),
              )
              .first,
        )
        .controller!;
    expect(lunchInner.offset, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(lunchInner.offset, greaterThan(0));

    lunchInner.jumpTo(0);
    await tester.pump();
    await wheel(tester, const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(mealLabel(tester), '점심');
    expect(lunchInner.offset, closeTo(100, 0.01));
  });

  testWidgets('다른 요일에서 끼니 버튼으로 이동했다가 휠로 돌아와도 이전 요일 출발 끼니의 읽기 위치를 보존한다', (
    tester,
  ) async {
    final meal = WeekMeal.empty();
    meal[DayOfWeek.mon][MealOfDay.lunch][Cafeteria.student].add(
      Meal.regular(
        menu: List.generate(50, (i) => MealMenuItem(ko: '월요일 점심 메뉴 $i')),
      ),
    );
    await mount(tester, weekMeal: meal);

    // 월요일 저녁에서 위로 휠을 굴려 점심 하단으로 진입한 뒤 100px 위로 읽는다.
    await tester.tap(find.byType(MealOfDaySwitchButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MealOfDaySwitchButton));
    await tester.pumpAndSettle();
    await wheel(tester, const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(mealLabel(tester), '점심');

    await wheel(tester, const Offset(0, -100));
    await tester.pumpAndSettle();

    SingleChildScrollView monLunchScroll() =>
        tester.widget<SingleChildScrollView>(
          find
              .ancestor(
                of: find.text('월요일 점심 메뉴 0'),
                matching: find.byType(SingleChildScrollView),
              )
              .first,
        );
    final beforeScroll = monLunchScroll();
    expect(beforeScroll.reverse, isTrue);
    final beforeOffset = beforeScroll.controller!.offset;
    expect(beforeOffset, closeTo(100, 0.01));
    final beforeY = tester.getTopLeft(find.text('월요일 점심 메뉴 40')).dy;

    // 화요일에서 버튼으로 점심→저녁 이동 후 휠로 저녁→점심 복귀.
    await tester.tap(find.text('화'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MealOfDaySwitchButton));
    await tester.pumpAndSettle();
    expect(mealLabel(tester), '저녁');

    await wheel(tester, const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(mealLabel(tester), '점심');

    // 월요일로 돌아와도 출발 끼니(점심)의 방향과 읽던 위치가 그대로 유지되어야 한다.
    await tester.tap(find.text('월'));
    await tester.pumpAndSettle();
    final afterScroll = monLunchScroll();
    expect(afterScroll.reverse, isTrue);
    expect(afterScroll.controller!.offset, closeTo(beforeOffset, 0.01));
    expect(
      tester.getTopLeft(find.text('월요일 점심 메뉴 40')).dy,
      closeTo(beforeY, 0.01),
    );
  });

  testWidgets('경계 1 ULP 오차가 있는 화면에서 저녁·일요일 경계 휠 입력 시 예외가 없다', (tester) async {
    Future<void> mountBoundary({
      required Size physicalSize,
      required double dpr,
    }) async {
      tester.view.physicalSize = physicalSize;
      tester.view.devicePixelRatio = dpr;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ko'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: WeekMenuScaffold(
            key: ValueKey(physicalSize),
            mondayOfWeek: DateTime.utc(2026, 10, 5),
            initialDayOfWeek: DayOfWeek.sun,
            initialMealOfDay: MealOfDay.dinner,
            mealFuture: Future.value(WeekMeal.empty()),
            appInfo: Future.value(
              AppInfo.fromJson({
                'announcement': null,
                'operatingHours': {
                  'weekday': <String, dynamic>{},
                  'weekend': <String, dynamic>{},
                },
              }),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // 1080×1888 @ DPR 3.0에서 세로 maxScrollExtent < 2 * viewportDimension (1 ULP 차이).
    await mountBoundary(physicalSize: const Size(1080, 1888), dpr: 3.0);
    final vPos = tester
        .widget<NestedPageScrollView>(
          find.byType(NestedPageScrollView).hitTestable().first,
        )
        .controller
        .position;
    expect(vPos.maxScrollExtent, lessThan(2 * vPos.viewportDimension));

    await wheel(tester, const Offset(0, 50));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // 1072×1888 @ DPR 3.0에서 가로 maxScrollExtent < 6 * viewportDimension (1 ULP 차이).
    await mountBoundary(physicalSize: const Size(1072, 1888), dpr: 3.0);
    final hPos = tester
        .widgetList<PageView>(find.byType(PageView))
        .singleWhere((v) => v.scrollDirection == Axis.horizontal)
        .controller!
        .position;
    expect(hPos.maxScrollExtent, lessThan(6 * hPos.viewportDimension));

    await wheel(tester, const Offset(50, 0));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final (label, stepDurations) in [
    ('즉시(0ms)', const <Duration>[]),
    ('단일 30ms', const [Duration(milliseconds: 30)]),
    (
      '16ms+14ms 분할',
      const [Duration(milliseconds: 16), Duration(milliseconds: 14)],
    ),
  ]) {
    testWidgets('다른 요일에서 끼니 버튼을 $label 간격으로 연타 후 휠로 복귀하면 이전 요일 점심이 상단부터 열린다', (
      tester,
    ) async {
      final meal = WeekMeal.empty();
      for (final dayOfWeek in [DayOfWeek.mon, DayOfWeek.tue]) {
        for (final mealOfDay in MealOfDay.values) {
          meal[dayOfWeek][mealOfDay][Cafeteria.student].add(
            Meal.regular(
              menu: List.generate(
                40,
                (i) =>
                    MealMenuItem(ko: '${dayOfWeek.name}-${mealOfDay.name}-$i'),
              ),
            ),
          );
        }
      }
      await mount(tester, weekMeal: meal);

      // 월요일 저녁에서 위로 휠을 굴려 점심 하단(reverse=true)으로 진입한 뒤 100px 스크롤.
      await tester.tap(find.byType(MealOfDaySwitchButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(MealOfDaySwitchButton));
      await tester.pumpAndSettle();
      await wheel(tester, const Offset(0, -100));
      await tester.pumpAndSettle();
      await wheel(tester, const Offset(0, -100));
      await tester.pumpAndSettle();

      SingleChildScrollView monLunchScroll() =>
          tester.widget<SingleChildScrollView>(
            find
                .ancestor(
                  of: find.text('mon-lunch-0'),
                  matching: find.byType(SingleChildScrollView),
                )
                .first,
          );
      expect(monLunchScroll().reverse, isTrue);

      // 화요일로 이동해 점심→저녁→아침 버튼을 연타한다.
      await tester.tap(find.text('화'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(MealOfDaySwitchButton));
      await tester.pump();
      for (final step in stepDurations) {
        await tester.pump(step);
      }
      await tester.tap(find.byType(MealOfDaySwitchButton));
      await tester.pumpAndSettle();
      expect(mealLabel(tester), '아침');

      // 화요일 아침 끝에서 아래로 휠을 굴려 점심으로 이동한 뒤 월요일을 확인한다.
      final tueBreakfast = tester
          .widget<SingleChildScrollView>(
            find
                .ancestor(
                  of: find.text('tue-breakfast-0'),
                  matching: find.byType(SingleChildScrollView),
                )
                .first,
          )
          .controller!;
      tueBreakfast.jumpTo(tueBreakfast.position.maxScrollExtent);
      await tester.pump();
      await wheel(tester, const Offset(0, 100));
      await tester.pumpAndSettle();
      expect(mealLabel(tester), '점심');

      await tester.tap(find.text('월'));
      await tester.pumpAndSettle();
      expect(monLunchScroll().reverse, isFalse);
    });
  }

  testWidgets('로딩 중 저녁에서 아침으로 버튼 전환 시 로딩 완료 후 활성·형제 요일 모두 첫 항목이 보인다', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final mealCompleter = Completer<WeekMeal>();

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ko'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: WeekMenuScaffold(
          mondayOfWeek: DateTime.utc(2026, 10, 5),
          initialDayOfWeek: DayOfWeek.mon,
          initialMealOfDay: MealOfDay.dinner,
          mealFuture: mealCompleter.future,
          appInfo: Future.value(
            AppInfo.fromJson({
              'announcement': null,
              'operatingHours': {
                'weekday': <String, dynamic>{},
                'weekend': <String, dynamic>{},
              },
            }),
          ),
        ),
      ),
    );
    await tester.pump();

    // 로딩 중 저녁 → 아침으로 전환한다.
    await tester.tap(find.byType(MealOfDaySwitchButton));
    await tester.pump();
    expect(mealLabel(tester), '아침');

    final meal = WeekMeal.empty();
    for (final (dayOfWeek, prefix) in [
      (DayOfWeek.mon, '월요일'),
      (DayOfWeek.tue, '화요일'),
    ]) {
      meal[dayOfWeek][MealOfDay.breakfast][Cafeteria.student].add(
        Meal.regular(
          menu: List.generate(45, (i) => MealMenuItem(ko: '$prefix 아침 메뉴 $i')),
        ),
      );
    }
    mealCompleter.complete(meal);
    await tester.pumpAndSettle();

    final viewport = tester.getRect(find.byType(TabBarView));
    final monFirst = find.text('월요일 아침 메뉴 0');
    final monScroll = tester.widget<SingleChildScrollView>(
      find
          .ancestor(of: monFirst, matching: find.byType(SingleChildScrollView))
          .first,
    );
    expect(monScroll.reverse, isFalse);
    expect(monFirst.hitTestable(), findsOneWidget);
    final monRect = tester.getRect(monFirst);
    expect(monRect.top, greaterThanOrEqualTo(viewport.top));
    expect(monRect.bottom, lessThanOrEqualTo(viewport.bottom));

    await tester.tap(find.text('화'));
    await tester.pumpAndSettle();
    final tueFirst = find.text('화요일 아침 메뉴 0');
    final tueScroll = tester.widget<SingleChildScrollView>(
      find
          .ancestor(of: tueFirst, matching: find.byType(SingleChildScrollView))
          .first,
    );
    expect(tueScroll.reverse, isFalse);
    expect(tueFirst.hitTestable(), findsOneWidget);
    final tueRect = tester.getRect(tueFirst);
    expect(tueRect.top, greaterThanOrEqualTo(viewport.top));
    expect(tueRect.bottom, lessThanOrEqualTo(viewport.bottom));
  });

  testWidgets('세로 전환 직후 가로 플링으로 2칸 진입한 첫 프레임부터 수요일 현재 끼니 메뉴를 표시한다', (
    tester,
  ) async {
    final meal = WeekMeal.empty();
    for (final (dayOfWeek, prefix) in [
      (DayOfWeek.mon, '월요일'),
      (DayOfWeek.tue, '화요일'),
      (DayOfWeek.wed, '수요일'),
    ]) {
      meal[dayOfWeek][MealOfDay.breakfast][Cafeteria.student].add(
        Meal.regular(menu: [MealMenuItem(ko: '$prefix 아침 호박죽')]),
      );
      meal[dayOfWeek][MealOfDay.lunch][Cafeteria.student].add(
        Meal.regular(menu: [MealMenuItem(ko: '$prefix 점심 닭갈비')]),
      );
    }
    await mount(tester, weekMeal: meal);

    // 월·화·수 모두 아침(0) 상태로 keep-alive 마운트해 둔다.
    await tester.tap(find.text('화'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('수'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('월'));
    await tester.pumpAndSettle();

    // 월요일에서 점심(1)으로 휠 전환 중(아직 수요일 동기화 전) 가로 플링을 시작한다.
    await wheel(tester, const Offset(0, 100));
    await tester.pump(const Duration(milliseconds: 150));

    var gesture = await tester.startGesture(const Offset(350, 300));
    await gesture.moveBy(const Offset(-30, 0));
    await gesture.moveBy(const Offset(-240, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    // 아직 tab.index가 월요일(0)인 정렬 도중 캐치해 수요일(2)로 넘긴다.
    expect(day(tester), 0);
    gesture = await tester.startGesture(const Offset(350, 300));
    await gesture.moveBy(const Offset(-30, 0));
    await gesture.moveBy(const Offset(-320, 0));

    // 첫 프레임 페인트 전에 이미 수요일 컨트롤러가 점심(1)에 정렬돼 있어야 한다.
    final views = tester
        .widgetList<NestedPageScrollView>(
          find.byType(NestedPageScrollView, skipOffstage: false),
        )
        .toList();
    expect(views[2].controller.page, 1.0);

    await tester.pump();
    final viewport = tester.getRect(find.byType(TabBarView));
    final wedLunchRect = tester.getRect(find.text('수요일 점심 닭갈비'));
    expect(wedLunchRect.left, lessThan(viewport.right));
    expect(wedLunchRect.right, greaterThan(viewport.left));
    expect(wedLunchRect.top, greaterThanOrEqualTo(viewport.top));
    expect(wedLunchRect.bottom, lessThanOrEqualTo(viewport.bottom));

    final wedBreakfastFinder = find.text('수요일 아침 호박죽');
    if (wedBreakfastFinder.evaluate().isNotEmpty) {
      final breakfastRect = tester.getRect(wedBreakfastFinder);
      expect(
        breakfastRect.bottom <= viewport.top ||
            breakfastRect.top >= viewport.bottom,
        isTrue,
      );
    }

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('NestedPageScrollView에 메서드 tear-off builder를 넘겨도 부모 리빌드 시 갱신된다', (
    tester,
  ) async {
    final controller = NestedPageScrollController(pageCount: 3);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: _TearOffBuilderHost(label: '이전 메뉴', controller: controller),
      ),
    );
    await tester.pump();
    expect(find.text('이전 메뉴-0'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: _TearOffBuilderHost(label: '갱신 메뉴', controller: controller),
      ),
    );
    await tester.pump();
    expect(find.text('갱신 메뉴-0'), findsOneWidget);
    expect(find.text('이전 메뉴-0'), findsNothing);
  });

  testWidgets('PageStorage 아래 재부착 시 _page == initialPage여도 그룹 페이지를 유지한다', (
    tester,
  ) async {
    final group = NestedPageScrollControllerGroup(
      count: 2,
      pageCount: 3,
      initialPage: 0,
      activeIndex: 0,
    );
    addTearDown(group.dispose);
    final bucket = PageStorageBucket();
    var showSecond = true;
    late StateSetter setHostState;

    await tester.pumpWidget(
      MaterialApp(
        home: PageStorage(
          bucket: bucket,
          child: StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return Row(
                children: [
                  Expanded(
                    child: PageView(
                      key: const PageStorageKey('day-0'),
                      controller: group.getController(0),
                      children: const [Text('0-0'), Text('0-1'), Text('0-2')],
                    ),
                  ),
                  if (showSecond)
                    Expanded(
                      child: PageView(
                        key: const PageStorageKey('day-1'),
                        controller: group.getController(1),
                        children: const [Text('1-0'), Text('1-1'), Text('1-2')],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    unawaited(
      group.animateToPage(
        2,
        duration: const Duration(milliseconds: 50),
        curve: Curves.linear,
        activeIndex: 0,
      ),
    );
    await tester.pumpAndSettle();
    expect(group.getController(1).page, 2.0);

    setHostState(() => showSecond = false);
    await tester.pumpAndSettle();

    unawaited(
      group.animateToPage(
        0,
        duration: const Duration(milliseconds: 50),
        curve: Curves.linear,
        activeIndex: 0,
      ),
    );
    await tester.pumpAndSettle();

    setHostState(() => showSecond = true);
    await tester.pumpAndSettle();
    expect(group.getController(1).page, 0.0);
  });

  testWidgets('형제 뷰 높이가 300에서 0으로 줄어든 사이 전환해도 복원 시 그룹 페이지에 동기화된다', (
    tester,
  ) async {
    final group = NestedPageScrollControllerGroup(
      count: 2,
      pageCount: 3,
      initialPage: 0,
      activeIndex: 0,
    );
    addTearDown(group.dispose);
    var siblingHeight = 300.0;
    late StateSetter setHostState;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            setHostState = setState;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 150,
                  height: 300,
                  child: PageView(
                    scrollDirection: Axis.vertical,
                    controller: group.getController(0),
                    children: const [Text('0-0'), Text('0-1'), Text('0-2')],
                  ),
                ),
                SizedBox(
                  width: 150,
                  height: siblingHeight,
                  child: PageView(
                    scrollDirection: Axis.vertical,
                    controller: group.getController(1),
                    children: const [Text('1-0'), Text('1-1'), Text('1-2')],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    setHostState(() => siblingHeight = 0.0);
    await tester.pumpAndSettle();

    unawaited(
      group.animateToPage(
        2,
        duration: const Duration(milliseconds: 50),
        curve: Curves.linear,
        activeIndex: 0,
      ),
    );
    await tester.pumpAndSettle();

    setHostState(() => siblingHeight = 300.0);
    await tester.pumpAndSettle();
    expect(group.getController(1).page, 2.0);
  });

  testWidgets('같은 요일에서 끼니 버튼을 30ms 간격으로 연타해 돌아오면 출발 끼니가 상단부터 열린다', (
    tester,
  ) async {
    final meal = WeekMeal.empty();
    meal[DayOfWeek.mon][MealOfDay.lunch][Cafeteria.student].add(
      Meal.regular(
        menu: List.generate(45, (i) => MealMenuItem(ko: '월요일 점심 메뉴 $i')),
      ),
    );
    await mount(tester, weekMeal: meal);

    // 월요일 저녁에서 위로 휠을 굴려 긴 점심 하단(reverse=true)으로 진입한다.
    await tester.tap(find.byType(MealOfDaySwitchButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MealOfDaySwitchButton));
    await tester.pumpAndSettle();
    await wheel(tester, const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(mealLabel(tester), '점심');

    SingleChildScrollView monLunchScroll() =>
        tester.widget<SingleChildScrollView>(
          find
              .ancestor(
                of: find.text('월요일 점심 메뉴 0'),
                matching: find.byType(SingleChildScrollView),
              )
              .first,
        );
    final viewport = tester.getRect(find.byType(TabBarView));
    expect(monLunchScroll().reverse, isTrue);
    expect(find.text('월요일 점심 메뉴 44').hitTestable(), findsOneWidget);

    // 요일을 바꾸지 않고 30ms 간격으로 점심 → 저녁 → 아침 → 점심 버튼을 연타한다.
    await tester.tap(find.byType(MealOfDaySwitchButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    await tester.tap(find.byType(MealOfDaySwitchButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    await tester.tap(find.byType(MealOfDaySwitchButton));
    await tester.pumpAndSettle();

    expect(day(tester), 0);
    expect(mealLabel(tester), '점심');
    expect(monLunchScroll().reverse, isFalse);

    final firstItem = find.text('월요일 점심 메뉴 0');
    final lastItem = find.text('월요일 점심 메뉴 44');
    expect(firstItem.hitTestable(), findsOneWidget);
    final firstRect = tester.getRect(firstItem);
    expect(firstRect.top, greaterThanOrEqualTo(viewport.top));
    expect(firstRect.bottom, lessThanOrEqualTo(viewport.bottom));

    final lastRect = tester.getRect(lastItem);
    expect(lastRect.top, greaterThanOrEqualTo(viewport.bottom));
    expect(lastItem.hitTestable(), findsNothing);
  });
}

class _TearOffBuilderHost extends StatefulWidget {
  const _TearOffBuilderHost({required this.label, required this.controller});

  final String label;
  final NestedPageScrollController controller;

  @override
  State<_TearOffBuilderHost> createState() => _TearOffBuilderHostState();
}

class _TearOffBuilderHostState extends State<_TearOffBuilderHost> {
  Widget _buildPage(BuildContext context, int pageIndex) {
    return Text('${widget.label}-$pageIndex');
  }

  @override
  Widget build(BuildContext context) {
    return NestedPageScrollView(
      controller: widget.controller,
      onPageChanged: (_) {},
      builder: _buildPage,
    );
  }
}
