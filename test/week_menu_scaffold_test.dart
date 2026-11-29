import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meal_client/domain/meal.dart';
import 'package:meal_client/features/home/home_app_bar.dart';
import 'package:meal_client/features/home/week_menu_scaffold.dart';
import 'package:meal_client/features/info/app_info.dart';
import 'package:meal_client/l10n/app_localizations.dart';

AppInfo _emptyAppInfo() => AppInfo.fromJson({
  'announcement': null,
  'operatingHours': {
    'weekday': <String, dynamic>{},
    'weekend': <String, dynamic>{},
  },
});

void main() {
  testWidgets('로딩 중 선택한 끼니를 데이터 도착 후에도 유지한다', (tester) async {
    final response = Completer<WeekMeal>();
    final week = WeekMeal.empty();
    for (final (meal, text) in [
      (MealOfDay.breakfast, '아침 데이터'),
      (MealOfDay.lunch, '점심 데이터'),
    ]) {
      week[DayOfWeek.mon][meal][Cafeteria.dormitory].add(
        Meal.regular(menu: [MealMenuItem(ko: text)]),
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ko'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: WeekMenuScaffold(
          mondayOfWeek: DateTime(2026, 6, 22),
          initialDayOfWeek: DayOfWeek.mon,
          initialMealOfDay: MealOfDay.breakfast,
          mealFuture: response.future,
          appInfo: Future.value(_emptyAppInfo()),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('아침'));
    await tester.pump();
    response.complete(week);
    await tester.pumpAndSettle();
    expect(find.text('점심'), findsOneWidget);
    expect(find.text('점심 데이터'), findsOneWidget);
    expect(find.text('아침 데이터'), findsNothing);
  });

  testWidgets('cachedMealFuture 데이터를 먼저 보여주고 mealFuture 완료 후 교체한다', (
    tester,
  ) async {
    final cachedWeekMeal = WeekMeal.empty();
    cachedWeekMeal[DayOfWeek.mon][MealOfDay.breakfast][Cafeteria.dormitory].add(
      Meal.regular(menu: const [MealMenuItem(ko: '캐시된 메뉴')], kcal: 100),
    );
    final downloadedWeekMeal = WeekMeal.empty();
    downloadedWeekMeal[DayOfWeek.mon][MealOfDay.breakfast][Cafeteria.dormitory]
        .add(Meal.regular(menu: const [MealMenuItem(ko: '새 메뉴')], kcal: 200));
    final downloadCompleter = Completer<WeekMeal>();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: WeekMenuScaffold(
          mondayOfWeek: DateTime(2026, 6, 22),
          initialDayOfWeek: DayOfWeek.mon,
          initialMealOfDay: MealOfDay.breakfast,
          cachedMealFuture: Future.value(cachedWeekMeal),
          mealFuture: downloadCompleter.future,
          appInfo: Future.value(_emptyAppInfo()),
        ),
      ),
    );

    // downloadCompleter는 아직 완료되지 않았지만, 이 시점엔 cachedMealFuture가
    // 이미 해소되어 TabBarView가 표시되므로 화면에 무한 반복 애니메이션(예:
    // CircularProgressIndicator) 위젯이 없다. 따라서 pumpAndSettle을 써도
    // 안전하게(타임아웃 없이) 안정 상태에 도달한다.
    await tester.pumpAndSettle();
    expect(find.text('캐시된 메뉴'), findsOneWidget);
    expect(find.text('새 메뉴'), findsNothing);

    downloadCompleter.complete(downloadedWeekMeal);
    await tester.pumpAndSettle();

    expect(find.text('새 메뉴'), findsOneWidget);
    expect(find.text('캐시된 메뉴'), findsNothing);
  });

  testWidgets('cachedMealFuture가 실패해도 mealFuture 데이터로 정상 렌더링한다', (
    tester,
  ) async {
    final downloadedWeekMeal = WeekMeal.empty();
    downloadedWeekMeal[DayOfWeek.mon][MealOfDay.breakfast][Cafeteria.dormitory]
        .add(Meal.regular(menu: const [MealMenuItem(ko: '새 메뉴')], kcal: 200));

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: WeekMenuScaffold(
          mondayOfWeek: DateTime(2026, 6, 22),
          initialDayOfWeek: DayOfWeek.mon,
          initialMealOfDay: MealOfDay.breakfast,
          cachedMealFuture: Future<WeekMeal>.error(Exception('no cache'))
            ..ignore(),
          mealFuture: Future.value(downloadedWeekMeal),
          appInfo: Future.value(_emptyAppInfo()),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('새 메뉴'), findsOneWidget);
  });

  testWidgets('cachedMealFuture와 mealFuture 모두 실패하면 에러 메시지를 보여준다', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: WeekMenuScaffold(
          mondayOfWeek: DateTime(2026, 6, 22),
          initialDayOfWeek: DayOfWeek.mon,
          initialMealOfDay: MealOfDay.breakfast,
          cachedMealFuture: Future<WeekMeal>.error(Exception('no cache'))
            ..ignore(),
          mealFuture: Future<WeekMeal>.error(Exception('network error'))
            ..ignore(),
          appInfo: Future.value(_emptyAppInfo()),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Cannot load meal information.'), findsOneWidget);
  });

  testWidgets('DefaultTabController 길이 변경 후 AnimatedDateTitle이 해제되어도 예외가 없다', (
    tester,
  ) async {
    final tabLength = ValueNotifier<int>(7);
    final showTitle = ValueNotifier<bool>(true);
    addTearDown(tabLength.dispose);
    addTearDown(showTitle.dispose);
    late TabController activeController;

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ko'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: ValueListenableBuilder<int>(
          valueListenable: tabLength,
          builder: (context, length, _) => DefaultTabController(
            length: length,
            child: Builder(
              builder: (context) {
                activeController = DefaultTabController.of(context);
                return Scaffold(
                  appBar: AppBar(
                    title: ValueListenableBuilder<bool>(
                      valueListenable: showTitle,
                      builder: (context, visible, _) => visible
                          ? AnimatedDateTitle(
                              tabController: activeController,
                              mondayOfWeek: DateTime(2026, 6, 15),
                            )
                          : const Text('숨김'),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );

    expect(find.text('6월 15일'), findsOneWidget);

    // DefaultTabController가 _copyWithAndDispose로 AnimationController를 이관한다.
    tabLength.value = 6;
    await tester.pump();

    // 제목 위젯만 제거한 뒤 살아 있는 컨트롤러를 애니메이션해도 리스너가 남지 않아야 한다.
    showTitle.value = false;
    await tester.pump();

    activeController.animateTo(2);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('루트 화면에서 드로어가 열리면 뒤로가기 처리 가능 상태를 알리고 뒤로가기 시 드로어만 닫는다', (
    tester,
  ) async {
    final notifications = <bool>[];

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ko'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        onNavigationNotification: (notification) {
          notifications.add(notification.canHandlePop);
          return true;
        },
        home: WeekMenuScaffold(
          mondayOfWeek: DateTime(2026, 6, 22),
          initialDayOfWeek: DayOfWeek.mon,
          initialMealOfDay: MealOfDay.breakfast,
          mealFuture: Future.value(WeekMeal.empty()),
          appInfo: Future.value(_emptyAppInfo()),
          drawer: const Drawer(child: Text('메뉴 드로어')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(notifications, isNotEmpty);
    expect(notifications.last, isFalse);

    tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
    await tester.pumpAndSettle();

    expect(find.text('메뉴 드로어'), findsOneWidget);
    expect(notifications.last, isTrue);

    final handled = await Navigator.of(tester.element(find.byType(Scaffold)))
        .maybePop();
    await tester.pumpAndSettle();

    expect(handled, isTrue);
    expect(
      tester.state<ScaffoldState>(find.byType(Scaffold)).isDrawerOpen,
      isFalse,
    );
    expect(notifications.last, isFalse);
  });
}
