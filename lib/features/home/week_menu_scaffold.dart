import 'package:material_ui/material_ui.dart';

import 'package:meal_client/core/telemetry/analytics.dart';
import 'package:meal_client/domain/meal.dart';
import 'package:meal_client/features/info/app_info.dart';
import 'package:meal_client/l10n/app_localizations.dart';

import 'home_app_bar.dart';
import 'model.dart';
import 'nested_page_scroll.dart';
import 'pointer_scroll_session.dart';
import 'snowfall.dart';
import 'week_meal_view.dart';

class _MealTransitionTabController extends TabController {
  _MealTransitionTabController({
    required super.length,
    required super.vsync,
    required super.initialIndex,
    required this.isMealTransitionActive,
  });

  final bool Function() isMealTransitionActive;

  @override
  void animateTo(int value, {Duration? duration, Curve curve = Curves.ease}) {
    if (isMealTransitionActive()) return;
    super.animateTo(value, duration: duration, curve: curve);
  }
}

/// [HomePage]와 다음 주 미리보기 화면이 공유하는 화면 뼈대.
/// AppBar(요일 탭 + 끼니 전환 버튼), 데이터 로딩 FutureBuilder 체인,
/// TabController/PageController 생명주기를 소유한다.
class WeekMenuScaffold extends StatefulWidget {
  const WeekMenuScaffold({
    super.key,
    required this.mondayOfWeek,
    required this.initialDayOfWeek,
    this.today,
    this.currentKstDateTime,
    required this.initialMealOfDay,
    required this.mealFuture,
    this.cachedMealFuture,
    required this.appInfo,
    this.bannerText,
    this.drawer,
    this.onNextWeekRequested,
    this.onPreviousWeekRequested,
    this.analyticsScreen = AnalyticsScreen.home,
  });

  final DateTime mondayOfWeek;
  final DayOfWeek initialDayOfWeek;
  final DayOfWeek? today;
  final DateTime? currentKstDateTime;
  final MealOfDay initialMealOfDay;
  final Future<WeekMeal> mealFuture;
  final Future<WeekMeal>? cachedMealFuture;
  final Future<AppInfo> appInfo;
  final String? bannerText;
  final Widget? drawer;
  final Future<void> Function()? onNextWeekRequested;
  final Future<void> Function()? onPreviousWeekRequested;
  final AnalyticsScreen analyticsScreen;

  @override
  State<WeekMenuScaffold> createState() => _WeekMenuScaffoldState();
}

class _WeekMenuScaffoldState extends State<WeekMenuScaffold>
    with SingleTickerProviderStateMixin {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  late final HomePageModel _model;
  late final TabController _tabController;
  late final NestedPageScrollControllerGroup _mealOfDayPageControllerGroup;

  // 끼니 상태는 ValueNotifier로 관리한다.
  // MealOfDaySwitchButton만 이 값을 구독하므로, 끼니 전환 시
  // Scaffold 전체가 아닌 버튼 하나만 rebuild된다.
  late final ValueNotifier<MealOfDay> _mealOfDayNotifier;

  // 버튼으로 시작한 식사 전환 동안에는 상단 버튼 상태를 유지하고,
  // 중간 onPageChanged가 버튼 상태를 다시 덮어쓰지 않게 한다.
  int _mealTransitionId = 0;
  int? _activeMealTransition;
  final ValueNotifier<bool> _mealTransitionActive = ValueNotifier(false);
  final ValueNotifier<bool> _drawerOpen = ValueNotifier(false);
  bool _horizontalInputActive = false;

  @override
  void initState() {
    super.initState();
    _model = HomePageModel(
      mealOfDay: widget.initialMealOfDay,
      dayOfWeek: widget.initialDayOfWeek,
    );
    _mealOfDayNotifier = ValueNotifier(_model.mealOfDay);

    _tabController = _MealTransitionTabController(
      length: DayOfWeek.values.length,
      vsync: this,
      initialIndex: _model.dayOfWeek.index,
      isMealTransitionActive: () => _activeMealTransition != null,
    );
    _tabController.addListener(_onTabChanged);

    _mealOfDayPageControllerGroup = NestedPageScrollControllerGroup(
      count: DayOfWeek.values.length,
      pageCount: MealOfDay.values.length,
      initialPage: _model.mealOfDay.index,
      activeIndex: _model.dayOfWeek.index,
    );
  }

  void _onTabChanged() {
    final nextDayOfWeek = DayOfWeek.values[_tabController.index];
    if (_model.dayOfWeek == nextDayOfWeek) {
      return;
    }
    // setState 없이 직접 대입한다: _model.dayOfWeek는 build()의 위젯 트리에서
    // 직접 사용되지 않으므로(animateToPage의 activeIndex는 onPressed 콜백에서만
    // 읽힘) rebuild를 발생시킬 이유가 없다.
    _model.dayOfWeek = nextDayOfWeek;
    _mealOfDayPageControllerGroup.setActiveIndex(nextDayOfWeek.index);
  }

  ScrollPosition? _activeMealScrollPosition() {
    if (_activeMealTransition != null ||
        _horizontalInputActive ||
        _tabController.indexIsChanging ||
        (_scaffoldKey.currentState?.isDrawerOpen ?? false)) {
      return null;
    }
    return _mealOfDayPageControllerGroup
        .getController(_tabController.index)
        .activeInnerPosition;
  }

  bool _isMealTransitionActive() => _activeMealTransition != null;

  void _onHorizontalActivityChanged(bool active) {
    _horizontalInputActive = active;
  }

  void _onMealPageChanged(int page) {
    // 버튼으로 시작한 전환 중에는 중간 페이지(예: 점심)를
    // 상단 버튼 상태에 반영하지 않는다.
    if (_activeMealTransition != null) {
      return;
    }
    final nextMealOfDay = MealOfDay.values[page];
    if (_mealOfDayNotifier.value == nextMealOfDay) {
      return;
    }
    // 수동 스와이프 전환은 기존처럼 즉시 버튼 상태에 반영한다.
    // ValueNotifier 갱신으로 MealOfDaySwitchButton만 rebuild된다.
    _mealOfDayNotifier.value = nextMealOfDay;
  }

  @override
  Widget build(BuildContext context) {
    // 840dp 경계를 넘을 때만 레이아웃을 다시 빌드해, 웹 창 크기 조절 중
    // 비활성 탭의 keep-alive 페이지 전체가 매 픽셀마다 재빌드되지 않게 한다.
    return _CompactWidthScope(child: Builder(builder: _buildScaffold));
  }

  Widget _buildScaffold(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isCompact = _CompactWidthScope.isCompactOf(context);
    final mealTopPadding = isCompact ? 2.0 : 10.0;

    final dayOfWeekTabBarContent = DayOfWeekTabBar(
      tabController: _tabController,
      today: widget.today,
      onTap: (index) {
        PointerScrollSession.clearWeekPull(Navigator.maybeOf(context));
        logUiClick(
          UiClickTarget.dayTab,
          screen: widget.analyticsScreen,
          dayOfWeek: DayOfWeek.values[index],
        );
      },
    );
    final dayOfWeekTabBar = PreferredSize(
      preferredSize: dayOfWeekTabBarContent.preferredSize,
      child: ValueListenableBuilder<bool>(
        valueListenable: _mealTransitionActive,
        child: dayOfWeekTabBarContent,
        builder: (context, active, child) =>
            IgnorePointer(ignoring: active, child: child),
      ),
    );
    final PreferredSizeWidget? bottom;
    final Widget? flexibleSpace;
    if (!isCompact) {
      flexibleSpace = SafeArea(
        child: Center(child: SizedBox(width: 420, child: dayOfWeekTabBar)),
      );
      bottom = null;
    } else {
      bottom = dayOfWeekTabBar;
      flexibleSpace = null;
    }

    final colorScheme = Theme.of(context).colorScheme;

    Widget body = _buildBody(l10n, mealTopPadding);
    final bannerText = widget.bannerText;
    if (bannerText != null) {
      body = Column(
        children: [
          _PreviewBanner(text: bannerText),
          Expanded(child: body),
        ],
      );
    }

    final scaffold = Actions(
      actions: <Type, Action<Intent>>{
        ScrollIntent: _ActiveMealScrollAction(
          isDrawerOpen: () => _scaffoldKey.currentState?.isDrawerOpen ?? false,
          positionForScroll: _activeMealScrollPosition,
          onBeforeScroll: () {
            _mealOfDayPageControllerGroup
                .getController(_tabController.index)
                .cancelUserInput();
          },
        ),
      },
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        includeSemantics: false,
        child: Scaffold(
          key: _scaffoldKey,
          drawer: widget.drawer,
          onDrawerChanged: widget.drawer == null
              ? null
              : (isOpened) {
                  _drawerOpen.value = isOpened;
                },
          appBar: SnowfallAppBarOverlay(
            appBar: AppBar(
              toolbarHeight: 52,
              titleSpacing: 0,
              centerTitle: false,
              title: AnimatedDateTitle(
                tabController: _tabController,
                mondayOfWeek: widget.mondayOfWeek,
              ),
              actions: [
                RepaintBoundary(
                  child: ValueListenableBuilder<MealOfDay>(
                    valueListenable: _mealOfDayNotifier,
                    builder: (context, mealOfDay, _) {
                      final (label, icon) = switch (mealOfDay) {
                        MealOfDay.breakfast => (l10n.breakfast, Icons.sunny),
                        MealOfDay.lunch => (l10n.lunch, Icons.restaurant),
                        MealOfDay.dinner => (l10n.dinner, Icons.nightlight),
                      };
                      final nextLabel = switch (mealOfDay.next) {
                        MealOfDay.breakfast => l10n.breakfast,
                        MealOfDay.lunch => l10n.lunch,
                        MealOfDay.dinner => l10n.dinner,
                      };
                      return MealOfDaySwitchButton(
                        onPressed: () async {
                          if (_horizontalInputActive ||
                              _tabController.indexIsChanging) {
                            return;
                          }
                          // _mealOfDayNotifier.value를 직접 읽어 연속 탭 시에도
                          // 클로저에 캡처된 mealOfDay가 아닌 최신 상태를 사용한다.
                          final nextMeal = _mealOfDayNotifier.value.next;
                          logUiClick(
                            UiClickTarget.mealSwitch,
                            screen: widget.analyticsScreen,
                            mealOfDay: nextMeal,
                          );
                          // 버튼은 누르자마자 다음 식사 상태로 바꿔 즉각적인 반응을 준다.
                          _mealOfDayNotifier.value = nextMeal;
                          final transitionId = ++_mealTransitionId;
                          _activeMealTransition = transitionId;
                          _mealTransitionActive.value = true;

                          try {
                            await _mealOfDayPageControllerGroup.animateToPage(
                              nextMeal.index,
                              duration: const Duration(milliseconds: 300),
                              curve: Curves.easeOutCubic,
                              // 현재 선택된 요일 탭만 애니메이션 처리
                              activeIndex: _model.dayOfWeek.index,
                            );
                          } finally {
                            if (_activeMealTransition == transitionId) {
                              _activeMealTransition = null;
                              if (mounted) _mealTransitionActive.value = false;
                            }
                          }
                        },
                        label: label,
                        icon: icon,
                        semanticsHint: l10n.switchMealHint(nextLabel),
                      );
                    },
                  ),
                ),
              ],
              actionsPadding: const EdgeInsets.only(right: 8),
              // 상위 AppBarTheme(예: SnowfallScene)이 배경을 지정하면 따른다.
              backgroundColor:
                  AppBarTheme.of(context).backgroundColor ??
                  colorScheme.surface,
              bottom: bottom,
              flexibleSpace: flexibleSpace,
            ),
          ),
          body: SnowfallOverlay(child: body),
        ),
      ),
    );

    if (widget.drawer == null) {
      return scaffold;
    }

    // Flutter의 LocalHistoryRoute.addLocalHistoryEntry는 NavigationNotification을
    // 발송하지 않아, Android Predictive Back 환경에서 루트 화면의 Drawer가 열린 채
    // 뒤로가기를 누르면 드로어가 닫히지 않고 앱이 종료된다(flutter/flutter#183304).
    // 드로어 열림 상태만 PopScope에 연결해 본문 리빌드 없이 프레임워크 뒤로가기 처리 여부를 동기화한다.
    return ValueListenableBuilder<bool>(
      valueListenable: _drawerOpen,
      child: scaffold,
      builder: (context, isDrawerOpen, child) => PopScope(
        canPop: !isDrawerOpen,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            _scaffoldKey.currentState?.closeDrawer();
          }
        },
        child: child!,
      ),
    );
  }

  Widget _buildBody(AppLocalizations l10n, double mealTopPadding) {
    final cachedMealFuture = widget.cachedMealFuture;

    if (cachedMealFuture == null) {
      return FutureBuilder<WeekMeal>(
        future: widget.mealFuture,
        builder: (context, snapshot) {
          final theme = Theme.of(context);
          if (snapshot.hasData) {
            return _buildTabBarView(snapshot.data!, mealTopPadding);
          } else if (snapshot.hasError) {
            return Center(
              child: Semantics(
                container: true,
                liveRegion: true,
                child: Text(
                  l10n.cannotLoadMeal,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            );
          } else {
            return Center(
              child: CircularProgressIndicator.adaptive(
                // 밝은 surface에서는 더 어두운 primary를 사용해 비텍스트 대비를
                // 확보하고, 다크 surface에서는 브랜드 primaryContainer를 유지한다.
                valueColor: AlwaysStoppedAnimation(
                  theme.brightness == Brightness.light
                      ? theme.colorScheme.primary
                      : theme.colorScheme.primaryContainer,
                ),
              ),
            );
          }
        },
      );
    }

    return FutureBuilder<WeekMeal>(
      future: cachedMealFuture,
      builder: (context, cacheSnapshot) {
        final theme = Theme.of(context);

        if (cacheSnapshot.hasData || cacheSnapshot.hasError) {
          return FutureBuilder<WeekMeal>(
            future: widget.mealFuture,
            builder: (context, downloadSnapshot) {
              if (downloadSnapshot.hasData || cacheSnapshot.hasData) {
                return _buildTabBarView(
                  downloadSnapshot.hasData
                      ? downloadSnapshot.data!
                      : cacheSnapshot.data!,
                  mealTopPadding,
                );
              } else if (!cacheSnapshot.hasError ||
                  !downloadSnapshot.hasError) {
                return Center(
                  child: CircularProgressIndicator.adaptive(
                    // 밝은 surface에서는 더 어두운 primary를 사용해 비텍스트
                    // 대비를 확보한다.
                    valueColor: AlwaysStoppedAnimation(
                      theme.brightness == Brightness.light
                          ? theme.colorScheme.primary
                          : theme.colorScheme.primaryContainer,
                    ),
                  ),
                );
              } else {
                return Center(
                  child: Semantics(
                    container: true,
                    liveRegion: true,
                    child: Text(
                      l10n.cannotLoadMeal,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                );
              }
            },
          );
        } else {
          return Center(
            child: CircularProgressIndicator.adaptive(
              // 밝은 surface에서는 더 어두운 primary를 사용해 비텍스트 대비를
              // 확보한다.
              valueColor: AlwaysStoppedAnimation(
                theme.brightness == Brightness.light
                    ? theme.colorScheme.primary
                    : theme.colorScheme.primaryContainer,
              ),
            ),
          );
        }
      },
    );
  }

  Widget _buildTabBarView(WeekMeal weekMeal, double mealTopPadding) {
    return WeekMealTabBarView(
      isMealTransitionActive: _isMealTransitionActive,
      onHorizontalActivityChanged: _onHorizontalActivityChanged,
      onNextWeekRequested: widget.onNextWeekRequested,
      onPreviousWeekRequested: widget.onPreviousWeekRequested,
      pageCount: MealOfDay.values.length,
      weekMeal: weekMeal,
      tabController: _tabController,
      pageControllerGroup: _mealOfDayPageControllerGroup,
      appInfo: widget.appInfo,
      mondayOfWeek: widget.mondayOfWeek,
      topPadding: mealTopPadding,
      currentKstDateTime: widget.currentKstDateTime,
      onPageChanged: _onMealPageChanged,
    );
  }

  @override
  void didUpdateWidget(WeekMenuScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.drawer == null && _drawerOpen.value) {
      _drawerOpen.value = false;
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _mealOfDayPageControllerGroup.dispose();
    _mealOfDayNotifier.dispose();
    _mealTransitionActive.dispose();
    _drawerOpen.dispose();
    super.dispose();
  }
}

class _ActiveMealScrollAction extends ScrollAction {
  _ActiveMealScrollAction({
    required this.isDrawerOpen,
    required this.positionForScroll,
    required this.onBeforeScroll,
  });

  final bool Function() isDrawerOpen;
  final ScrollPosition? Function() positionForScroll;
  final VoidCallback onBeforeScroll;

  bool _shouldDelegateToDefault(BuildContext? context) {
    if (isDrawerOpen()) return true;
    final focusedScrollable = context == null
        ? null
        : Scrollable.maybeOf(context);
    return focusedScrollable != null &&
        (focusedScrollable.resolvedPhysics?.shouldAcceptUserOffset(
              focusedScrollable.position,
            ) ??
            true);
  }

  @override
  bool isEnabled(ScrollIntent intent, [BuildContext? context]) {
    if (_shouldDelegateToDefault(context)) {
      return super.isEnabled(intent, context);
    }
    if (intent.direction != AxisDirection.up &&
        intent.direction != AxisDirection.down) {
      return false;
    }
    final position = positionForScroll();
    return position != null &&
        position.hasPixels &&
        position.hasContentDimensions &&
        position.maxScrollExtent > position.minScrollExtent;
  }

  @override
  void invoke(ScrollIntent intent, [BuildContext? context]) {
    if (_shouldDelegateToDefault(context)) {
      super.invoke(intent, context);
      return;
    }
    final position = positionForScroll();
    if (position == null ||
        !position.hasPixels ||
        !position.hasContentDimensions) {
      return;
    }
    final step = switch (intent.type) {
      ScrollIncrementType.line => 50.0,
      ScrollIncrementType.page => 0.8 * position.viewportDimension,
    };
    final delta = intent.direction == position.axisDirection ? step : -step;
    final target = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target == position.pixels) return;
    onBeforeScroll();
    position.moveTo(
      target,
      duration: const Duration(milliseconds: 100),
      curve: Curves.easeInOut,
    );
  }
}

class _CompactWidthScope extends StatelessWidget {
  const _CompactWidthScope({required this.child});

  static const _breakpoint = 840.0;

  final Widget child;

  static bool isCompactOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_CompactWidthData>()!
        .isCompact;
  }

  @override
  Widget build(BuildContext context) {
    return _CompactWidthData(
      isCompact: MediaQuery.sizeOf(context).width < _breakpoint,
      child: child,
    );
  }
}

class _CompactWidthData extends InheritedWidget {
  const _CompactWidthData({required this.isCompact, required super.child});

  final bool isCompact;

  @override
  bool updateShouldNotify(_CompactWidthData oldWidget) =>
      isCompact != oldWidget.isCompact;
}

class _PreviewBanner extends StatelessWidget {
  const _PreviewBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: colorScheme.primaryContainer,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          color: colorScheme.onPrimaryContainer,
        ),
      ),
    );
  }
}
