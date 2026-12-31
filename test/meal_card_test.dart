import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meal_client/domain/meal.dart';
import 'package:meal_client/features/home/meal_card.dart';
import 'package:meal_client/l10n/app_localizations.dart';

// 실제 잉크 애니메이션이 제거되는지를 관찰한다.
class _TrackingSplashFactory extends InteractiveInkFeatureFactory {
  _TrackingSplashFactory(this.delegate);

  final InteractiveInkFeatureFactory delegate;
  int activeCount = 0;

  @override
  InteractiveInkFeature create({
    required MaterialInkController controller,
    required RenderBox referenceBox,
    required Offset position,
    required Color color,
    required TextDirection textDirection,
    bool containedInkWell = false,
    RectCallback? rectCallback,
    BorderRadius? borderRadius,
    ShapeBorder? customBorder,
    double? radius,
    VoidCallback? onRemoved,
  }) {
    activeCount++;
    return delegate.create(
      controller: controller,
      referenceBox: referenceBox,
      position: position,
      color: color,
      textDirection: textDirection,
      containedInkWell: containedInkWell,
      rectCallback: rectCallback,
      borderRadius: borderRadius,
      customBorder: customBorder,
      radius: radius,
      onRemoved: () {
        activeCount--;
        onRemoved?.call();
      },
    );
  }
}

void main() {
  testWidgets('마우스가 카드를 벗어나도 키보드 포커스가 있는 복사 버튼은 계속 표시한다', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 180,
            child: MealCard(
              title: 'Dormitory (Korean)',
              meal: Meal.regular(menu: const [MealMenuItem(ko: '쌀밥')]),
              copyText: () => '- 쌀밥',
            ),
          ),
        ),
      ),
    );
    final button = find.byType(IconButton).hitTestable();
    expect(button, findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(find.byType(MealCard)));
    await tester.pump();
    expect(button, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await mouse.removePointer();
    await tester.pump();
    expect(button, findsOneWidget);
  });

  testWidgets('롱프레스 공유와 햅틱 순서를 유지하고 종료 이벤트 없이 잉크를 제거한다', (tester) async {
    final events = <String>[];
    final factory = _TrackingSplashFactory(InkRipple.splashFactory);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          events.add('haptic');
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

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: factory),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MealCard(
            title: '기숙사 식당',
            meal: Meal.regular(menu: const [MealMenuItem(ko: '쌀밥')]),
            onLongPress: (_) => events.add('share'),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(MealCard)),
    );
    await tester.pump(const Duration(milliseconds: 500));

    expect(events, ['share', 'haptic']);
    expect(factory.activeCount, 1);
    await tester.pumpAndSettle();
    expect(factory.activeCount, 0);

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('잉크 애니메이션 도중 카드를 제거해도 남은 효과와 ticker를 정리한다', (tester) async {
    for (final delegate in [InkRipple.splashFactory, InkSplash.splashFactory]) {
      final factory = _TrackingSplashFactory(delegate);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(splashFactory: factory),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MealCard(
              title: '기숙사 식당',
              meal: Meal.regular(menu: const [MealMenuItem(ko: '쌀밥')]),
              onLongPress: (_) {},
            ),
          ),
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(MealCard)),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(factory.activeCount, 1);
      await tester.pumpWidget(const SizedBox());
      expect(factory.activeCount, 0);
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('영어 locale에서는 영어 메뉴명을 표시한다', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MealCard(
            title: 'Dormitory',
            meal: Meal.regular(
              menu: const [MealMenuItem(ko: '쌀밥', en: 'Rice')],
              kcal: 935,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Rice'), findsOneWidget);
    expect(find.text('쌀밥'), findsNothing);
  });

  testWidgets('영어 locale에서 영어 메뉴명이 없으면 한국어 메뉴명을 표시한다', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MealCard(
            title: 'Student',
            meal: Meal.regular(menu: const [MealMenuItem(ko: '된장찌개')]),
          ),
        ),
      ),
    );

    expect(find.text('된장찌개'), findsOneWidget);
  });

  testWidgets('서버의 섹션 제목과 제목 없는 섹션의 기본 제목을 표시한다', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ko'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MealCard(
            title: '기숙사 식당',
            meal: const Meal(
              sections: [
                MealSection(
                  type: MealSectionType.regular,
                  title: MealSectionTitle(ko: '천원의 아침밥'),
                  menu: [MealMenuItem(ko: '쌀밥')],
                ),
                MealSection(
                  type: MealSectionType.convenience,
                  menu: [MealMenuItem(ko: '삼각김밥')],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('천원의 아침밥'), findsOneWidget);
    final l10n = lookupAppLocalizations(const Locale('ko'));
    expect(find.text(l10n.menuSectionConvenience), findsOneWidget);
    expect(find.text('쌀밥'), findsOneWidget);
    expect(find.text('삼각김밥'), findsOneWidget);
  });

  Future<void> pumpCard(
    WidgetTester tester, {
    required String menu,
    double width = 200,
    int? inlineKcal = 700,
    double? scale,
    double textScale = 1,
    Locale locale = const Locale('ko'),
    MediaQueryData? mediaQuery,
    bool isOperating = false,
  }) async {
    Widget card = SizedBox(
      width: width,
      child: MealCard(
        title: '기숙사 식당',
        operatingTimeLabel: '08:00 - 09:20',
        isOperating: isOperating,
        meal: Meal(
          sections: [
            MealSection(
              type: MealSectionType.regular,
              menu: [MealMenuItem(ko: menu, en: menu)],
              kcal: inlineKcal,
            ),
            const MealSection(
              type: MealSectionType.convenience,
              menu: [MealMenuItem(ko: '삼각김밥')],
              kcal: 300,
            ),
          ],
        ),
      ),
    );
    if (scale != null) {
      card = MealCardMetadataScaleScope(scale: scale, child: card);
    }
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data:
              mediaQuery ??
              MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: Align(alignment: Alignment.topLeft, child: card),
          ),
        ),
      ),
    );
  }

  TextPainter measure(WidgetTester tester, String text) {
    final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
    return TextPainter(
      text: paragraph.text,
      textDirection: paragraph.textDirection,
      textScaler: paragraph.textScaler,
      locale: paragraph.locale,
      textHeightBehavior: paragraph.textHeightBehavior,
      strutStyle: paragraph.strutStyle,
    )..layout(minWidth: paragraph.size.width, maxWidth: paragraph.size.width);
  }

  testWidgets('여러 줄 메뉴의 마지막 baseline에 칼로리를 오른쪽 정렬한다', (tester) async {
    const menu = '긴 메뉴 이름입니다\n밥';
    await pumpCard(tester, menu: menu, width: 240);
    final menuRect = tester.getRect(find.text(menu));
    final kcalRect = tester.getRect(find.text('700 kcal'));
    final menuPainter = measure(tester, menu);
    final kcalPainter = measure(tester, '700 kcal');
    try {
      expect(menuPainter.computeLineMetrics(), hasLength(2));
      expect(kcalRect.right, closeTo(menuRect.right, 0.01));
      expect(
        kcalRect.top + kcalPainter.computeLineMetrics().single.baseline,
        closeTo(
          menuRect.top + menuPainter.computeLineMetrics().last.baseline,
          0.01,
        ),
      );
      expect(kcalRect.bottom, lessThan(tester.getRect(find.text('삼각김밥')).top));
      expect(find.text('300 kcal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      menuPainter.dispose();
      kcalPainter.dispose();
    }
  });

  testWidgets('칼로리 유무와 관계없이 메뉴의 전체 폭과 줄바꿈을 유지한다', (tester) async {
    const menu = '아주 아주 아주 긴 메뉴 이름이 여기 들어갑니다 정말로 깁니다';
    await pumpCard(tester, menu: menu, inlineKcal: null);
    final originalSize = tester.getSize(find.text(menu));
    final originalPainter = measure(tester, menu);
    final originalWidths = originalPainter
        .computeLineMetrics()
        .map((line) => line.width)
        .toList();
    originalPainter.dispose();
    await pumpCard(tester, menu: menu);
    expect(tester.getSize(find.text(menu)), originalSize);
    final painter = measure(tester, menu);
    try {
      expect(
        painter.computeLineMetrics().map((line) => line.width).toList(),
        originalWidths,
      );
      expect(tester.takeException(), isNull);
    } finally {
      painter.dispose();
    }
  });

  testWidgets('마지막 줄에 공간이 부족하면 칼로리를 별도 줄 오른쪽에 표시한다', (tester) async {
    const menu = 'abcdefghij';
    await pumpCard(tester, menu: menu, width: 200);
    final menuRect = tester.getRect(find.text(menu));
    final kcalRect = tester.getRect(find.text('700 kcal'));
    expect(kcalRect.top, closeTo(menuRect.bottom, 0.01));
    expect(kcalRect.right, closeTo(menuRect.right, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('공통 배율과 시스템 글자 크기를 반영하고 의미를 한 번만 노출한다', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      for (final locale in [const Locale('ko'), const Locale('en')]) {
        for (final scale in [null, 0.5]) {
          await pumpCard(
            tester,
            menu: '밥',
            scale: scale,
            textScale: 2,
            locale: locale,
          );
          final inline = tester.widget<Text>(find.text('700 kcal'));
          final footer = tester.widget<Text>(find.text('300 kcal'));
          expect(inline.style!.fontSize, footer.style!.fontSize);
          expect(find.bySemanticsLabel('밥, 700 kcal'), findsOneWidget);
          expect(find.bySemanticsLabel('700 kcal'), findsNothing);
          expect(tester.takeException(), isNull);
        }
      }
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('배율 변경에 따라 마지막 줄 배치를 다시 계산한다', (tester) async {
    const menu = 'abcdef';
    await pumpCard(tester, menu: menu, width: 200, scale: 1);
    final menuRect = tester.getRect(find.text(menu));
    expect(
      tester.getRect(find.text('700 kcal')).top,
      closeTo(menuRect.bottom, 0.01),
    );
    await pumpCard(tester, menu: menu, width: 200, scale: 0.5);
    expect(
      tester.getRect(find.text('700 kcal')).top,
      lessThan(menuRect.bottom),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('접근성 굵기와 간격 설정에서도 마지막 줄 배치와 메뉴 높이가 일치한다', (tester) async {
    const menu = '긴 메뉴 이름입니다\n밥';
    for (final data in [
      const MediaQueryData(boldText: true),
      const MediaQueryData(lineHeightScaleFactorOverride: 2),
      const MediaQueryData(letterSpacingOverride: 3, wordSpacingOverride: 5),
      const MediaQueryData(
        boldText: true,
        lineHeightScaleFactorOverride: 2,
        letterSpacingOverride: 3,
        wordSpacingOverride: 5,
      ),
    ]) {
      await pumpCard(tester, menu: menu, width: 300, mediaQuery: data);
      final menuRect = tester.getRect(find.text(menu));
      final kcalRect = tester.getRect(find.text('700 kcal'));
      final menuPainter = measure(tester, menu);
      final kcalPainter = measure(tester, '700 kcal');
      try {
        expect(kcalRect.right, closeTo(menuRect.right, 0.01));
        expect(
          kcalRect.top + kcalPainter.computeLineMetrics().single.baseline,
          closeTo(
            menuRect.top + menuPainter.computeLineMetrics().last.baseline,
            0.01,
          ),
        );
        expect(
          menuRect.bottom,
          lessThan(tester.getRect(find.text('삼각김밥')).top),
        );
        final inlineHeight = menuRect.height;
        final inlineWidths = menuPainter
            .computeLineMetrics()
            .map((line) => line.width)
            .toList();
        await pumpCard(
          tester,
          menu: menu,
          width: 300,
          mediaQuery: data,
          inlineKcal: null,
        );
        expect(tester.getSize(find.text(menu)).height, inlineHeight);
        final plainPainter = measure(tester, menu);
        try {
          expect(
            plainPainter
                .computeLineMetrics()
                .map((line) => line.width)
                .toList(),
            inlineWidths,
          );
        } finally {
          plainPainter.dispose();
        }
        expect(tester.takeException(), isNull);
      } finally {
        menuPainter.dispose();
        kcalPainter.dispose();
      }
    }
  });

  testWidgets('운영시간 의미에 현지화된 운영 상태를 포함한다', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      for (final locale in [const Locale('ko'), const Locale('en')]) {
        final l10n = lookupAppLocalizations(locale);
        for (final isOperating in [false, true]) {
          await pumpCard(
            tester,
            menu: '밥',
            locale: locale,
            isOperating: isOperating,
          );
          final status = isOperating
              ? l10n.cafeteriaOperating
              : l10n.cafeteriaNotOperating;
          expect(
            find.bySemanticsLabel('08:00 - 09:20, $status'),
            findsOneWidget,
          );
          expect(find.bySemanticsLabel('08:00 - 09:20'), findsNothing);
        }
      }
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('systemFonts 변경 통지 시 메타데이터 폭 캐시를 무효화한다', (tester) async {
    clearMealCardMetadataWidthCacheForTest();
    addTearDown(clearMealCardMetadataWidthCacheForTest);

    late BuildContext cardContext;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) {
              cardContext = context;
              return const SizedBox();
            },
          ),
        ),
      ),
    );

    Future<void> dispatchFontsChange() async {
      final encoded = SystemChannels.system.codec.encodeMessage(
        const <String, Object>{'type': 'fontsChange'},
      );
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.system.name,
        encoded,
        null,
      );
    }

    // 최초 계산 시 캐시에 1건이 적재되고 systemFonts 리스너가 등록된다.
    calculateMealCardMetadataScale(cardContext, cardWidth: 160);
    expect(mealCardMetadataWidthCacheLengthForTest, 1);

    // Flutter 시스템 채널의 fontsChange 통지가 오면 캐시가 비워진다.
    await dispatchFontsChange();
    expect(mealCardMetadataWidthCacheLengthForTest, 0);

    // 재계산 시 다시 적재되고, 이후 fontsChange에서도 리스너가 유지돼 비워진다.
    calculateMealCardMetadataScale(cardContext, cardWidth: 160);
    expect(mealCardMetadataWidthCacheLengthForTest, 1);

    await dispatchFontsChange();
    expect(mealCardMetadataWidthCacheLengthForTest, 0);
  });

  group('알레르기 표시', () {
    Future<void> pumpAllergyCard(
      WidgetTester tester, {
      required Meal meal,
      Set<int> selectedAllergens = const <int>{},
      double width = 240,
      MediaQueryData? mediaQuery,
      ValueChanged<Rect>? onLongPress,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ko'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            data: mediaQuery ?? const MediaQueryData(),
            child: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  child: MealCard(
                    title: '기숙사 식당',
                    meal: meal,
                    selectedAllergens: selectedAllergens,
                    onLongPress: onLongPress,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('알레르기 일치·미제공·제외 조건에 따라 표시와 툴팁·시맨틱을 구분한다', (tester) async {
      final l10n = lookupAppLocalizations(const Locale('ko'));
      final dishWarning = l10n.allergenWarningLabel(
        '${l10n.allergenEgg}, ${l10n.allergenSoybean}',
      );
      final sectionWarning = l10n.allergenSectionWarningLabel(
        l10n.allergenPork,
      );
      final unavailable = l10n.allergenInfoUnavailable;
      final semantics = tester.ensureSemantics();
      try {
        await pumpAllergyCard(
          tester,
          selectedAllergens: const {10, 5, 1},
          meal: Meal.regular(
            menu: const [
              MealMenuItem(ko: '황태해장국', allergens: {18, 1, 5}),
              MealMenuItem(
                ko: '망고주스',
                allergens: {10},
                isSectionAllergens: true,
              ),
              MealMenuItem(ko: '된장찌개', allergens: null),
              MealMenuItem(ko: '쌀밥', allergens: {}),
            ],
          ),
        );

        expect(find.byIcon(Icons.warning_amber_rounded), findsNWidgets(2));
        expect(find.byIcon(Icons.help_outline), findsOneWidget);
        expect(find.bySemanticsLabel('황태해장국, $dishWarning'), findsOneWidget);
        expect(find.bySemanticsLabel('망고주스, $sectionWarning'), findsOneWidget);
        expect(find.bySemanticsLabel('된장찌개, $unavailable'), findsOneWidget);

        await tester.tap(find.textContaining('황태해장국'));
        await tester.pump();
        expect(find.text(dishWarning), findsOneWidget);
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();

        await tester.tap(find.textContaining('망고주스'));
        await tester.pump();
        expect(find.text(sectionWarning), findsOneWidget);
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();

        await tester.tap(find.textContaining('된장찌개'));
        await tester.pump();
        expect(find.text(unavailable), findsOneWidget);
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();

        await pumpAllergyCard(
          tester,
          selectedAllergens: const {1},
          meal: const Meal(
            isClosed: true,
            sections: [
              MealSection(
                type: MealSectionType.regular,
                menu: [
                  MealMenuItem(ko: '휴무 안내', allergens: {1}),
                  MealMenuItem(ko: '방학 중', allergens: null),
                ],
              ),
            ],
          ),
        );
        expect(find.byType(Tooltip), findsNothing);
        expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
        expect(find.byIcon(Icons.help_outline), findsNothing);
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('표시된 마지막 메뉴와 인라인 칼로리가 큰 글씨에서도 같은 줄에 정렬된다', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        const scaleFactor = 2.0;
        await pumpAllergyCard(
          tester,
          width: 240 * scaleFactor,
          mediaQuery: const MediaQueryData(
            textScaler: TextScaler.linear(scaleFactor),
          ),
          selectedAllergens: const {1},
          meal: const Meal(
            sections: [
              MealSection(
                type: MealSectionType.regular,
                menu: [
                  MealMenuItem(ko: '황태해장국', allergens: {1}),
                ],
                kcal: 700,
              ),
              MealSection(
                type: MealSectionType.convenience,
                menu: [MealMenuItem(ko: '삼각김밥', allergens: {})],
                kcal: 300,
              ),
            ],
          ),
        );

        final menuFinder = find.textContaining('황태해장국');
        final menuRect = tester.getRect(menuFinder);
        final kcalRect = tester.getRect(find.text('700 kcal'));
        final menuParagraph = tester.renderObject<RenderParagraph>(menuFinder);
        final kcalParagraph = tester.renderObject<RenderParagraph>(
          find.text('700 kcal'),
        );
        final iconFinder = find.byIcon(Icons.warning_amber_rounded);
        final renderedIconSize = tester.getRect(iconFinder).size;
        expect(renderedIconSize.width, closeTo(28.0, 0.01));
        expect(renderedIconSize.height, closeTo(28.0, 0.01));
        final iconChildSize = tester
            .getRect(
              find
                  .ancestor(of: iconFinder, matching: find.byType(Padding))
                  .first,
            )
            .size;
        final menuPainter =
            TextPainter(
                text: menuParagraph.text,
                textDirection: menuParagraph.textDirection,
                textScaler: menuParagraph.textScaler,
                locale: menuParagraph.locale,
                textHeightBehavior: menuParagraph.textHeightBehavior,
                strutStyle: menuParagraph.strutStyle,
              )
              ..setPlaceholderDimensions([
                PlaceholderDimensions(
                  size: iconChildSize,
                  alignment: PlaceholderAlignment.middle,
                ),
              ])
              ..layout(
                minWidth: menuParagraph.size.width,
                maxWidth: menuParagraph.size.width,
              );
        final kcalPainter =
            TextPainter(
              text: kcalParagraph.text,
              textDirection: kcalParagraph.textDirection,
              textScaler: kcalParagraph.textScaler,
              locale: kcalParagraph.locale,
              textHeightBehavior: kcalParagraph.textHeightBehavior,
              strutStyle: kcalParagraph.strutStyle,
            )..layout(
              minWidth: kcalParagraph.size.width,
              maxWidth: kcalParagraph.size.width,
            );
        try {
          expect(kcalRect.right, closeTo(menuRect.right, 0.01));
          expect(
            kcalRect.top + kcalPainter.computeLineMetrics().single.baseline,
            closeTo(
              menuRect.top + menuPainter.computeLineMetrics().last.baseline,
              0.01,
            ),
          );
          final l10n = lookupAppLocalizations(const Locale('ko'));
          expect(
            find.bySemanticsLabel(
              '황태해장국, ${l10n.allergenWarningLabel(l10n.allergenEgg)}, 700 kcal',
            ),
            findsOneWidget,
          );
        } finally {
          menuPainter.dispose();
          kcalPainter.dispose();
        }
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('표시된 메뉴 행을 길게 눌러도 카드 공유가 한 번 호출된다', (tester) async {
      var shareCount = 0;
      await pumpAllergyCard(
        tester,
        selectedAllergens: const {1},
        meal: Meal.regular(
          menu: const [
            MealMenuItem(ko: '황태해장국', allergens: {1}),
          ],
        ),
        onLongPress: (_) => shareCount++,
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.textContaining('황태해장국')),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(shareCount, 1);

      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('카드 헤더의 커스텀 시맨틱 액션이 메뉴·알레르기 시맨틱과 충돌 없이 공유를 호출한다', (
      tester,
    ) async {
      final l10n = lookupAppLocalizations(const Locale('ko'));
      final shareAction = CustomSemanticsAction(label: l10n.shareMenu);
      final shareActionId = CustomSemanticsAction.getIdentifier(shareAction);
      final dishWarning = l10n.allergenWarningLabel(l10n.allergenEgg);
      const realisticMeal = Meal(
        sections: [
          MealSection(
            type: MealSectionType.regular,
            menu: [
              MealMenuItem(ko: '쌀밥', allergens: {}),
              MealMenuItem(ko: '황태해장국', allergens: {1}),
              MealMenuItem(ko: '배추김치', allergens: {}),
            ],
            kcal: 700,
          ),
        ],
      );
      List<String> collectLabelsInOrder(SemanticsNode node) {
        final labels = <String>[];
        node.visitChildren((child) {
          final label = child.getSemanticsData().label;
          if (label.isNotEmpty) {
            labels.add(label);
          } else {
            labels.addAll(collectLabelsInOrder(child));
          }
          return true;
        });
        return labels;
      }

      final semantics = tester.ensureSemantics();
      try {
        final origins = <Rect>[];
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('ko'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 240,
                  child: MealCard(
                    title: '기숙사 식당',
                    meal: realisticMeal,
                    selectedAllergens: const {1},
                    operatingTimeLabel: '08:00 - 09:20',
                    isOperating: true,
                    onLongPress: origins.add,
                  ),
                ),
              ),
            ),
          ),
        );

        final cardNode = tester.getSemantics(find.byType(Card));
        final cardData = cardNode.getSemanticsData();
        expect(cardData.label, isEmpty);
        expect(cardData.hasAction(SemanticsAction.longPress), isFalse);
        expect(collectLabelsInOrder(cardNode), [
          '기숙사 식당',
          '쌀밥',
          '황태해장국, $dishWarning',
          '배추김치',
          '08:00 - 09:20, ${l10n.cafeteriaOperating}',
          '700 kcal',
        ]);

        final headerNode = tester.getSemantics(find.text('기숙사 식당'));
        final headerData = headerNode.getSemanticsData();
        expect(headerData.flagsCollection.isHeader, isTrue);
        expect(headerData.customSemanticsActionIds, contains(shareActionId));
        expect(find.bySemanticsLabel('황태해장국, $dishWarning'), findsOneWidget);

        tester
            .renderObject(find.text('기숙사 식당'))
            .owner!
            .semanticsOwner!
            .performAction(
              headerNode.id,
              SemanticsAction.customAction,
              shareActionId,
            );
        await tester.pump();
        expect(origins, hasLength(1));
        expect(
          origins.single.width,
          closeTo(tester.getSize(find.byType(Ink)).width, 0.01),
        );

        // onLongPress가 없으면 공유 커스텀 액션을 노출하지 않는다.
        await pumpAllergyCard(
          tester,
          selectedAllergens: const {1},
          meal: realisticMeal,
        );
        expect(
          tester
              .getSemantics(find.text('기숙사 식당'))
              .getSemanticsData()
              .customSemanticsActionIds,
          isNot(contains(shareActionId)),
        );

        // copyText가 있는 경로(웹)에서는 onLongPress가 있어도 공유 커스텀 액션을 노출하지 않는다.
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('ko'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 240,
                  child: MealCard(
                    title: '기숙사 식당',
                    meal: realisticMeal,
                    selectedAllergens: const {1},
                    onLongPress: origins.add,
                    copyText: () => '공유 테스트',
                  ),
                ),
              ),
            ),
          ),
        );
        expect(
          tester
              .getSemantics(find.text('기숙사 식당'))
              .getSemanticsData()
              .customSemanticsActionIds,
          isNot(contains(shareActionId)),
        );
      } finally {
        semantics.dispose();
      }
    });
  });
}
