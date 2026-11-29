import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meal_client/domain/meal.dart';
import 'package:meal_client/features/home/meal_card.dart';
import 'package:meal_client/features/home/nested_page_scroll.dart';
import 'package:meal_client/features/home/week_meal_view.dart';
import 'package:meal_client/features/home/week_menu_scaffold.dart';
import 'package:meal_client/features/info/app_info.dart';
import 'package:meal_client/l10n/app_localizations.dart';

void main() {
  test('공유 텍스트는 날짜와 끼니를 포함하고 섹션별 제목과 칼로리를 순서대로 표시한다', () {
    const meal = Meal(
      sections: [
        MealSection(
          type: MealSectionType.regular,
          title: MealSectionTitle(ko: '천원의 아침밥'),
          menu: [MealMenuItem(ko: '쌀밥')],
          kcal: 700,
        ),
        MealSection(
          type: MealSectionType.convenience,
          menu: [MealMenuItem(ko: '삼각김밥')],
          kcal: 300,
        ),
      ],
    );

    expect(
      buildMealShareText(
        cardTitle: '기숙사 식당 한식',
        targetDate: DateTime(2026, 10, 19),
        mealOfDayLabel: '저녁',
        meal: meal,
        languageCode: 'ko',
        convenienceLabel: '간편식',
        specialLabel: '특별식',
      ),
      '[10/19 기숙사 식당 한식 저녁]\n\n〈천원의 아침밥〉\n- 쌀밥\n\n700 kcal\n\n〈간편식〉\n- 삼각김밥\n\n300 kcal',
    );
  });

  for (final width in [200.0, 208.0, 800.0, 900.0]) {
    testWidgets('가용 폭 $width에서도 식단과 운영시간을 표시한다', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final weekMeal = WeekMeal.empty();
      weekMeal[DayOfWeek.mon][MealOfDay.breakfast][Cafeteria.dormitory].add(
        Meal.regular(menu: const [MealMenuItem(ko: '쌀밥')], kcal: 935),
      );

      final tabController = TabController(length: 7, vsync: tester);
      final pageControllerGroup = NestedPageScrollControllerGroup(
        count: DayOfWeek.values.length,
        pageCount: MealOfDay.values.length,
      );
      addTearDown(tabController.dispose);
      addTearDown(pageControllerGroup.dispose);

      final appInfo = AppInfo.fromJson(
        jsonDecode(
          jsonEncode({
            'announcement': null,
            'operatingHours': {
              'weekday': {
                'dormitory': {
                  'breakfast': {'start': '08:00', 'end': '09:20'},
                },
              },
              'weekend': {},
            },
          }),
        ) as Map<String, dynamic>,
      );

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: WeekMealTabBarView(
              weekMeal: weekMeal,
              tabController: tabController,
              pageControllerGroup: pageControllerGroup,
              pageCount: MealOfDay.values.length,
              onPageChanged: (_) {},
              appInfo: Future.value(appInfo),
              mondayOfWeek: DateTime(2026, 6, 15),
              currentKstDateTime: DateTime(2026, 6, 15, 8, 30),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is RichText &&
              widget.text.toPlainText().contains('08:00 - 09:20'),
        ),
        findsOneWidget,
      );
      final table = find.byType(Table).first;
      final body = find
          .ancestor(of: table, matching: find.byType(SingleChildScrollView))
          .first;
      final inner = tester.widget<SingleChildScrollView>(body).controller!;
      expect(inner.position.maxScrollExtent, 0);
      expect(
        tester.getTopLeft(table).dy - tester.getTopLeft(body).dy,
        width < 840 ? 2 : 10,
      );

      // 본문이 화면보다 길면 마지막 카드까지 스크롤할 수 있어야 한다.
      tester.view.physicalSize = Size(width, 60);
      await tester.pumpAndSettle();
      expect(inner.position.maxScrollExtent, greaterThan(0));
      inner.jumpTo(inner.position.maxScrollExtent);
      await tester.pump();
      expect(
        tester.getBottomLeft(table).dy,
        closeTo(tester.getBottomLeft(body).dy, 0.01),
      );
    });
  }

  testWidgets('운영시간과 칼로리 유무가 달라도 모든 카드에 같은 메타데이터 배율을 적용한다', (tester) async {
    tester.view.physicalSize = const Size(330, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final weekMeal = WeekMeal.empty();
    weekMeal[DayOfWeek.mon][MealOfDay.breakfast][Cafeteria.dormitory]
      ..add(Meal.regular(menu: const [MealMenuItem(ko: '쌀밥')], kcal: 935))
      ..add(Meal.regular(menu: const [MealMenuItem(ko: '죽')]));

    final tabController = TabController(length: 7, vsync: tester);
    final pageControllerGroup = NestedPageScrollControllerGroup(
      count: DayOfWeek.values.length,
      pageCount: MealOfDay.values.length,
    );
    addTearDown(tabController.dispose);
    addTearDown(pageControllerGroup.dispose);

    final appInfo = AppInfo.fromJson({
      'announcement': null,
      'operatingHours': {
        'weekday': {
          'dormitory': {
            'breakfast': {'start': '06:00', 'end': '08:00'},
          },
        },
        'weekend': <String, dynamic>{},
      },
    });

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: WeekMealTabBarView(
            weekMeal: weekMeal,
            tabController: tabController,
            pageControllerGroup: pageControllerGroup,
            pageCount: MealOfDay.values.length,
            onPageChanged: (_) {},
            appInfo: Future.value(appInfo),
            mondayOfWeek: DateTime(2026, 6, 15),
            currentKstDateTime: DateTime(2026, 6, 15, 7),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final timeTexts = tester.widgetList<RichText>(
      find.byWidgetPredicate(
        (widget) =>
            widget is RichText &&
            widget.text.toPlainText().contains('06:00 - 08:00'),
      ),
    );
    final fontSizes = timeTexts
        .map((text) => (text.text as TextSpan).style!.fontSize)
        .toList(growable: false);

    expect(fontSizes, hasLength(2));
    expect(fontSizes[0], fontSizes[1]);
    expect(fontSizes[0], lessThan(11));
  });

  testWidgets('그리드 열 수와 카드 폭이 같으면 리사이즈에서 MealCard를 재빌드하지 않고 실제 변경 시에만 갱신한다', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    WeekMeal buildWeek(String menuName) {
      final week = WeekMeal.empty();
      week[DayOfWeek.mon][MealOfDay.breakfast][Cafeteria.dormitory].add(
        Meal.regular(menu: [MealMenuItem(ko: menuName)], kcal: 700),
      );
      week[DayOfWeek.mon][MealOfDay.breakfast][Cafeteria.student].add(
        Meal.regular(menu: const [MealMenuItem(ko: '된장찌개')], kcal: 650),
      );
      return week;
    }

    final brightness = ValueNotifier<Brightness>(Brightness.light);
    final mealFuture = ValueNotifier<Future<WeekMeal>>(
      Future.value(buildWeek('쌀밥')),
    );
    addTearDown(brightness.dispose);
    addTearDown(mealFuture.dispose);

    final appInfo = AppInfo.fromJson({
      'announcement': null,
      'operatingHours': {
        'weekday': {
          'dormitory': {
            'breakfast': {'start': '08:00', 'end': '09:20'},
          },
        },
        'weekend': <String, dynamic>{},
      },
    });

    await tester.pumpWidget(
      ValueListenableBuilder<Brightness>(
        valueListenable: brightness,
        builder: (context, currentBrightness, _) => MaterialApp(
          locale: const Locale('ko'),
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF00CD80),
              brightness: currentBrightness,
            ),
          ),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: ValueListenableBuilder<Future<WeekMeal>>(
            valueListenable: mealFuture,
            builder: (context, future, _) => WeekMenuScaffold(
              mondayOfWeek: DateTime(2026, 6, 15),
              initialDayOfWeek: DayOfWeek.mon,
              initialMealOfDay: MealOfDay.breakfast,
              mealFuture: future,
              appInfo: Future.value(appInfo),
              currentKstDateTime: DateTime(2026, 6, 15, 8, 30),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    List<Card> currentCards() =>
        tester.widgetList<Card>(find.byType(Card)).toList(growable: false);

    final initialCards = currentCards();
    expect(initialCards, hasLength(2));
    expect(tester.getSize(find.byType(MealCard).first).width, 208.0);

    // 높이만 변할 때(800×800 → 800×799): MealCard 재빌드 0회.
    tester.view.physicalSize = const Size(800, 799);
    await tester.pump();
    final afterHeightCards = currentCards();
    expect(afterHeightCards[0], same(initialCards[0]));
    expect(afterHeightCards[1], same(initialCards[1]));

    // cardWidth와 columns가 유지되는 폭 변경(800×799 → 799×800): MealCard 재빌드 0회.
    tester.view.physicalSize = const Size(799, 800);
    await tester.pump();
    final afterSameWidthCards = currentCards();
    expect(afterSameWidthCards[0], same(initialCards[0]));
    expect(afterSameWidthCards[1], same(initialCards[1]));
    expect(tester.getSize(find.byType(MealCard).first).width, 208.0);

    // cardWidth가 달라지는 폭 변경(799×800 → 360×800, 2열 폭 180dp): 정상 재빌드 및 폭 반영.
    tester.view.physicalSize = const Size(360, 800);
    await tester.pump();
    final resizedCards = currentCards();
    expect(resizedCards[0], isNot(same(initialCards[0])));
    expect(tester.getSize(find.byType(MealCard).first).width, 180.0);

    // 열 수가 달라지는 폭 변경(360×800 → 300×800, 2열 → 1열): 정상 재빌드 및 1열 세로 배치.
    tester.view.physicalSize = const Size(300, 800);
    await tester.pump();
    final oneColCards = currentCards();
    expect(oneColCards[0], isNot(same(resizedCards[0])));
    expect(
      tester.widget<Table>(find.byType(Table).first).defaultVerticalAlignment,
      TableCellVerticalAlignment.top,
    );
    expect(
      tester.getTopLeft(find.byType(MealCard).at(1)).dy,
      greaterThanOrEqualTo(
        tester.getBottomLeft(find.byType(MealCard).at(0)).dy,
      ),
    );

    // 테마 변경 시 정상 재빌드 및 색상 반영.
    brightness.value = Brightness.dark;
    await tester.pumpAndSettle();
    final darkCards = currentCards();
    expect(darkCards[0], isNot(same(oneColCards[0])));
    expect(darkCards[0].color, isNot(equals(oneColCards[0].color)));

    // 데이터 변경 시 정상 재빌드 및 새 메뉴 표시.
    mealFuture.value = Future.value(buildWeek('김치찌개'));
    await tester.pumpAndSettle();
    expect(find.text('김치찌개'), findsOneWidget);
    expect(find.text('쌀밥'), findsNothing);
  });
}
