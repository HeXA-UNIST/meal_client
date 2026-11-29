import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'resistant_page_motion.dart';
import 'pointer_scroll_session.dart';

// Dart VM·dart2js·Wasm 모두에서 pageCount == 32일 때 (1 << 32) 언더플로에
// 의존하지 않도록 전체 페이지 비트마스크를 안전하게 생성한다.
int _allPagesMask(int pageCount) =>
    pageCount == 32 ? 0xFFFFFFFF : (1 << pageCount) - 1;

/// 끼니(아침/점심/저녁) 페이지 전환을 담당하는 PageController.
///
/// 스크롤 방향에 따라 각 페이지의 [reverse] 상태를 관리하여,
/// 위로 스크롤해서 이전 페이지로 갈 때는 해당 페이지의 하단이,
/// 아래로 스크롤해서 다음 페이지로 갈 때는 상단이 먼저 보이도록 한다.
class NestedPageScrollController extends PageController {
  final int pageCount;
  final List<bool> _reverseList;

  // 버튼 이동은 진행 중인 사용자 입력과 별도의 요청이다.
  int navigationRevision = 0;
  WheelScrollTarget? wheelTarget;
  VoidCallback? _cancelWheel;
  ScrollPosition? Function()? _activeInnerPosition;
  bool Function()? _hasActiveInput;

  /// 현재 선택된 끼니 페이지 내부 스크롤 위치. 키보드 스크롤에서 사용한다.
  ScrollPosition? get activeInnerPosition => _activeInnerPosition?.call();

  bool get hasActiveInput =>
      (_hasActiveInput?.call() ?? false) ||
      (hasClients && position.isScrollingNotifier.value);

  void cancelUserInput({bool keepWeekWheel = false}) {
    if (!keepWeekWheel) _cancelWheel?.call();
    navigationRevision++;
    notifyListeners();
  }

  void _resetReverseMask(int mask, {required bool cancelInput}) {
    if (cancelInput) {
      _cancelWheel?.call();
      navigationRevision++;
    }
    var changed = false;
    for (var i = 0; i < pageCount; i++) {
      if ((mask & (1 << i)) != 0 && _reverseList[i]) {
        _reverseList[i] = false;
        changed = true;
      }
    }
    if (cancelInput || changed) {
      notifyListeners();
    }
  }

  void _prepareButtonMove(int targetPage) {
    final currentPage =
        hasClients && position.hasPixels && position.hasViewportDimension
        ? (page?.round() ?? initialPage)
        : initialPage;
    final mask =
        (_allPagesMask(pageCount) & ~(1 << currentPage)) | (1 << targetPage);
    _resetReverseMask(mask, cancelInput: true);
  }

  NestedPageScrollController({
    super.initialPage,
    super.keepPage,
    super.viewportFraction,
    super.onAttach,
    super.onDetach,
    required this.pageCount,
  }) : _reverseList = List.generate(pageCount, (page) => page < initialPage);

  bool pageReversed(int page) => _reverseList[page];

  void outerScrollStart(int pageIndex) {
    var changed = false;
    for (var i = 0; i < pageCount; i++) {
      if (i == pageIndex) continue;
      final next = i < pageIndex;
      if (_reverseList[i] != next) {
        _reverseList[i] = next;
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  Future<void> _animateToPageWithMask(
    int page, {
    required Duration duration,
    required Curve curve,
    required int resetMask,
  }) {
    _resetReverseMask(resetMask, cancelInput: true);
    return super.animateToPage(page, duration: duration, curve: curve);
  }

  @override
  Future<void> animateToPage(
    int page, {
    required Duration duration,
    required Curve curve,
  }) {
    _prepareButtonMove(page);
    return super.animateToPage(page, duration: duration, curve: curve);
  }
}

/// 끼니 페이지와 콘텐츠를 별도로 유지하며 세로 입력을 조정한다.
/// 터치와 pan/zoom 트랙패드는 Flutter 드래그 인식을 사용하고,
/// 포인터 스크롤은 resolver로 가로 요일 스크롤과 소유권을 나눈다.
class NestedPageScrollView extends StatefulWidget {
  const NestedPageScrollView({
    super.key,
    required this.controller,
    required this.onPageChanged,
    required this.builder,
    this.pointerSession,
    this.isHorizontalInputActive,
    this.wheelTargetFor,
    this.onHorizontalDragStart,
    this.onHorizontalDragUpdate,
    this.onHorizontalDragEnd,
    this.onHorizontalDragCancel,
  });

  final PointerScrollSession? pointerSession;
  final bool Function()? isHorizontalInputActive;
  final NestedPageScrollController controller;
  final void Function(int page) onPageChanged;
  final Widget Function(BuildContext context, int pageIndex) builder;
  final WheelScrollTarget? Function(Axis, ScrollPosition?)? wheelTargetFor;

  final void Function(BuildContext, DragStartDetails)? onHorizontalDragStart;
  final GestureDragUpdateCallback? onHorizontalDragUpdate;
  final GestureDragEndCallback? onHorizontalDragEnd;
  final GestureDragCancelCallback? onHorizontalDragCancel;

  @override
  State<NestedPageScrollView> createState() => _NestedPageScrollViewState();
}

class _NestedPageScrollViewState extends State<NestedPageScrollView>
    with AutomaticKeepAliveClientMixin {
  static const _edgeTolerance = 0.01;
  final _pageMotion = ResistantPageMotion();

  @override
  bool get wantKeepAlive => true;
  late final List<ScrollController> scrollControllers;
  Drag? _drag;
  ScrollController? _dragController;
  final _localPointerSession = PointerScrollSession();
  PointerScrollSession get _pointerSession =>
      widget.pointerSession ?? _localPointerSession;
  late int _navigationRevision;
  bool _pointerScrolling = false;
  bool _touchScrolling = false;
  bool _semanticScrolling = false;
  bool _horizontalDragging = false;
  int? _dragPointer;
  double _deferredDy = 0;
  int _inputEpoch = 0;
  bool _deferredUpdateScheduled = false;
  ScrollableState? _horizontalScrollable;
  NavigatorState? _navigator;

  @override
  void initState() {
    super.initState();
    _navigationRevision = widget.controller.navigationRevision;
    widget.controller.addListener(_onControllerChanged);
    widget.controller.wheelTarget = _wheelTarget;
    widget.controller._cancelWheel = _pointerSession.reset;
    widget.controller._activeInnerPosition = _currentInnerPosition;
    widget.controller._hasActiveInput = _hasActiveInput;
    scrollControllers = List.generate(
      widget.controller.pageCount,
      (_) => ScrollController(),
      growable: false,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _horizontalScrollable = Scrollable.maybeOf(context, axis: Axis.horizontal);
    _navigator = Navigator.maybeOf(context);
  }

  ScrollPosition? get _horizontalPosition {
    final scrollable = _horizontalScrollable;
    if (scrollable != null && scrollable.mounted) {
      return scrollable.position;
    }
    _horizontalScrollable = Scrollable.maybeOf(context, axis: Axis.horizontal);
    return _horizontalScrollable?.position;
  }

  NavigatorState? get _currentNavigator {
    final navigator = _navigator;
    if (navigator != null && navigator.mounted) {
      return navigator;
    }
    _navigator = Navigator.maybeOf(context);
    return _navigator;
  }

  bool _hasActiveInput() =>
      _touchScrolling ||
      _pointerScrolling ||
      _pageMotion.isInputActive ||
      _pageMotion.isSettling ||
      _deferredDy != 0 ||
      _drag != null;

  ScrollPosition? _currentInnerPosition() {
    if (!mounted ||
        !widget.controller.hasClients ||
        _touchScrolling ||
        _pointerScrolling ||
        _pageMotion.isInputActive ||
        _pageMotion.isSettling ||
        widget.controller.position.isScrollingNotifier.value) {
      return null;
    }
    final page = widget.controller.page;
    if (page == null) return null;
    final index = page.round().clamp(0, scrollControllers.length - 1);
    if ((page - index).abs() * widget.controller.position.viewportDimension >=
            _edgeTolerance ||
        !_innerReady(index)) {
      return null;
    }
    return scrollControllers[index].position;
  }

  void _onControllerChanged() {
    if (_navigationRevision == widget.controller.navigationRevision) return;
    _navigationRevision = widget.controller.navigationRevision;
    _finish(cancel: true);
  }

  // 진입 방향에 따라 이전 끼니의 하단/다음 끼니의 상단을 준비한다.
  void _preparePages(int page) {
    widget.controller.outerScrollStart(page);
    for (var i = 0; i < scrollControllers.length; i++) {
      final controller = scrollControllers[i];
      if (i != page && controller.hasClients && controller.offset != 0) {
        controller.jumpTo(0);
      }
    }
  }

  // 입력 세션이 끝나도 가로 정렬 활동은 계속될 수 있다.
  // 부모 ScrollPosition의 실제 활동 상태를 확인해 요일 확정 전 세로 이동을 막는다.
  bool get _horizontalScrolling =>
      (widget.isHorizontalInputActive?.call() ?? false) ||
      (_horizontalPosition?.isScrollingNotifier.value ?? false);

  void _start(DragStartDetails details) {
    _pointerSession.reset();
    _finish(cancel: true);
    if (!widget.controller.hasClients || _horizontalScrolling) return;
    PointerScrollSession.clearWeekPull(_currentNavigator);
    _touchScrolling = true;
    // 시맨틱 스크롤 액션은 포인터 종류 없이 한 번에 큰 delta를 전달한다.
    _semanticScrolling = details.kind == null;
    _preparePages(widget.controller.page!.round());
  }

  void _useController(ScrollController controller, DragUpdateDetails details) {
    if (_dragController == controller && _drag != null) return;
    _drag?.cancel();
    _dragController = controller;
    _drag = controller.position.drag(
      DragStartDetails(
        sourceTimeStamp: details.sourceTimeStamp,
        globalPosition: details.globalPosition,
        localPosition: details.localPosition,
        kind: _pointerScrolling ? PointerDeviceKind.trackpad : null,
      ),
      () {
        _drag = null;
        _dragController = null;
      },
    );
  }

  void _move(
    ScrollController controller,
    double dy,
    DragUpdateDetails details,
  ) {
    _useController(controller, details);
    _drag?.update(
      DragUpdateDetails(
        sourceTimeStamp: details.sourceTimeStamp,
        delta: Offset(0, dy),
        primaryDelta: dy,
        globalPosition: details.globalPosition,
        localPosition: details.localPosition,
      ),
    );
  }

  // reverse 변경/인접 페이지 배치가 끝난 다음 프레임에 남은 입력을 전달한다.
  void _defer(double dy, DragUpdateDetails details) {
    _deferredDy += dy;
    if (_deferredUpdateScheduled) return;
    _deferredUpdateScheduled = true;
    final epoch = _inputEpoch;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || epoch != _inputEpoch) return;
      _deferredUpdateScheduled = false;
      final pending = _deferredDy;
      _deferredDy = 0;
      _update(
        DragUpdateDetails(
          kind: details.kind,
          sourceTimeStamp: details.sourceTimeStamp,
          delta: Offset(0, pending),
          primaryDelta: pending,
          globalPosition: details.globalPosition,
          localPosition: details.localPosition,
        ),
      );
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// 남은 입력 거리를 내부 콘텐츠와 페이지 이동에 배분한다.
  void _update(DragUpdateDetails details) {
    if (_horizontalScrolling) {
      _finish(cancel: true);
      return;
    }
    if ((!_touchScrolling && !_pointerScrolling) ||
        !widget.controller.hasClients) {
      return;
    }
    if (_pageMotion.isInputActive) {
      final remaining = _pageMotion.releaseAtOrigin(details);
      if (remaining == null) {
        _pageMotion.update(
          widget.controller.position,
          details,
          pointerScrolling: _pointerScrolling,
        );
        return;
      }
      details = remaining;
    }
    var remaining = details.delta.dy + _deferredDy;
    _deferredDy = 0;
    if (remaining.abs() < _edgeTolerance) return;
    final page = widget.controller.page!;
    final index = page.round().clamp(0, scrollControllers.length - 1);
    final aligned =
        (page - index).abs() <
        _edgeTolerance / widget.controller.position.viewportDimension;
    final inner = scrollControllers[index];
    if (aligned && !_innerReady(index)) {
      _defer(remaining, details);
      return;
    }
    if (aligned && inner.hasClients) {
      final position = inner.position;
      final reversed = widget.controller.pageReversed(index);
      final offsetDirection = reversed ? remaining : -remaining;
      final available = offsetDirection > 0
          ? position.maxScrollExtent - position.pixels
          : position.pixels - position.minScrollExtent;
      if (available > _edgeTolerance) {
        final consumed = remaining.clamp(-available, available).toDouble();
        _move(inner, consumed, details);
        remaining -= consumed;
        // 시맨틱 스크롤이 본문 끝을 넘겨 같은 액션에서 다음 끼니로 건너뛰지 않게 한다.
        if (_semanticScrolling || remaining.abs() < _edgeTolerance) return;
      }
    }

    _drag?.cancel();
    _drag = null;
    _dragController = null;
    _pageMotion.update(
      widget.controller.position,
      DragUpdateDetails(
        kind: details.kind,
        sourceTimeStamp: details.sourceTimeStamp,
        delta: Offset(0, remaining),
        primaryDelta: remaining,
        globalPosition: details.globalPosition,
        localPosition: details.localPosition,
      ),
      pointerScrolling: _pointerScrolling,
    );
    return;
  }

  void _finish({DragEndDetails? details, bool cancel = false}) {
    // 마지막 입력이 레이아웃을 기다리는 중이면 거리를 소비한 뒤 종료한다.
    if (!cancel && _deferredDy != 0) {
      final epoch = _inputEpoch;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && epoch == _inputEpoch) _finish(details: details);
      });
      WidgetsBinding.instance.scheduleFrame();
      return;
    }
    _inputEpoch++;
    _deferredDy = 0;
    _deferredUpdateScheduled = false;
    final drag = _drag;
    _drag = null;
    _dragController = null;
    _pointerScrolling = false;
    _touchScrolling = false;
    _semanticScrolling = false;
    if (cancel) {
      drag?.cancel();
      _pageMotion.cancel();
    } else {
      final velocity = details?.primaryVelocity ?? 0;
      _pageMotion.finish(velocity: velocity);
      // 콘텐츠 내부의 관성은 Flutter에 맡긴다.
      drag?.end(
        DragEndDetails(
          velocity: Velocity(pixelsPerSecond: Offset(0, velocity)),
          primaryVelocity: velocity,
        ),
      );
    }
  }

  late final _wheelTarget = WheelScrollTarget(
    motion: _pageMotion,
    move: (details, _) {
      if (!mounted || !widget.controller.hasClients || _horizontalScrolling) {
        if (_pointerScrolling) _finish(cancel: true);
        return;
      }
      if (!_pointerScrolling) {
        _finish(cancel: true);
        _pointerScrolling = true;
        _preparePages(widget.controller.page!.round());
      }
      _update(details);
    },
    finish: (_) {
      if (mounted && _pointerScrolling) _finish();
    },
    readyForWheel: () {
      if (!mounted || !widget.controller.hasClients) return true;
      final page = widget.controller.page;
      if (page == null) return false;
      final index = page.round();
      if ((page - index).abs() * widget.controller.position.viewportDimension >=
          _edgeTolerance) {
        return true;
      }
      return _innerReady(index);
    },
    canRead: _canRead,
  );

  bool _innerReady(int index) {
    final inner = scrollControllers[index];
    return inner.hasClients &&
        axisDirectionIsReversed(inner.position.axisDirection) ==
            widget.controller.pageReversed(index);
  }

  bool _canRead(double delta) {
    if (!mounted || !widget.controller.hasClients) return false;
    final page = widget.controller.page;
    if (page == null ||
        (page - page.round()).abs() *
                widget.controller.position.viewportDimension >
            _edgeTolerance) {
      return false;
    }
    final inner = scrollControllers[page.round()];
    if (!inner.hasClients || !inner.position.hasContentDimensions) return false;
    final position = inner.position;
    final reversed = widget.controller.pageReversed(page.round());
    if (axisDirectionIsReversed(position.axisDirection) != reversed) {
      return false;
    }
    final next = position.pixels + (reversed ? -delta : delta);
    return next >= position.minScrollExtent && next <= position.maxScrollExtent;
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollInertiaCancelEvent) {
      _pointerSession.reset(clearWeekPullIn: _currentNavigator);
      return;
    }
    if (event is! PointerScrollEvent ||
        _touchScrolling ||
        _horizontalDragging ||
        event.scrollDelta == Offset.zero) {
      return;
    }
    final shifted = HardwareKeyboard.instance.isShiftPressed;
    final horizontal = _horizontalPosition;
    final route = widget.wheelTargetFor;
    final controller = widget.controller;
    final session = _pointerSession;
    WheelScrollTarget? targetFor(Axis axis) {
      if (!mounted ||
          widget.controller != controller ||
          _pointerSession != session) {
        return null;
      }
      if (route != null) return route(axis, horizontal);
      return axis == Axis.vertical ? _wheelTarget : null;
    }

    final axis = _pointerSession.peekAxis(event.scrollDelta, shifted: shifted);
    if (axis == Axis.horizontal &&
        (horizontal == null || !horizontal.hasPixels || route == null)) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (!mounted || !widget.controller.hasClients) return;
      event.respond(allowPlatformDefault: false);
      _pointerSession.accept(
        event,
        shifted: shifted,
        targetFor: targetFor,
        navigator: _currentNavigator,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final view = Listener(
      onPointerSignal: _onPointerSignal,
      onPointerDown: (event) => _dragPointer ??= event.pointer,
      onPointerUp: (event) {
        if (_dragPointer == event.pointer) _dragPointer = null;
      },
      // 인식된 드래그의 PointerCancel도 onEnd로 전달될 수 있어 먼저 취소한다.
      onPointerCancel: (event) {
        if (_dragPointer != event.pointer) return;
        _dragPointer = null;
        if (_horizontalDragging) {
          _horizontalDragging = false;
          widget.onHorizontalDragCancel?.call();
        }
        if (_touchScrolling) _finish();
      },
      child: GestureDetector(
        onHorizontalDragStart: widget.onHorizontalDragStart == null
            ? null
            : (details) {
                _horizontalDragging = true;
                widget.onHorizontalDragStart!(context, details);
              },
        onHorizontalDragUpdate: widget.onHorizontalDragUpdate,
        onHorizontalDragEnd: widget.onHorizontalDragEnd == null
            ? null
            : (details) {
                if (!_horizontalDragging) return;
                _horizontalDragging = false;
                widget.onHorizontalDragEnd?.call(details);
              },
        onHorizontalDragCancel: widget.onHorizontalDragCancel == null
            ? null
            : () {
                if (!_horizontalDragging) return;
                _horizontalDragging = false;
                widget.onHorizontalDragCancel?.call();
              },
        onVerticalDragStart: _start,
        onVerticalDragUpdate: _update,
        onVerticalDragEnd: (details) {
          if (_touchScrolling) _finish(details: details);
        },
        onVerticalDragCancel: () {
          if (_touchScrolling) _finish();
        },
        child: PageView.builder(
          scrollDirection: Axis.vertical,
          itemCount: widget.controller.pageCount,
          controller: widget.controller,
          physics: const NeverScrollableScrollPhysics(),
          onPageChanged: widget.onPageChanged,
          itemBuilder: (context, pageIndex) => _KeptAliveItem(
            scrollController: scrollControllers[pageIndex],
            pageController: widget.controller,
            pageIndex: pageIndex,
            builder: widget.builder,
          ),
        ),
      ),
    );
    if (!kIsWeb ||
        MediaQuery.maybeGestureSettingsOf(context)?.touchSlop == 12) {
      return view;
    }
    // 웹에서 천천히 밀 때 식단이 손가락을 조금 더 일찍 따라오도록 한다.
    return MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(gestureSettings: const DeviceGestureSettings(touchSlop: 12)),
      child: view,
    );
  }

  @override
  void didUpdateWidget(NestedPageScrollView oldWidget) {
    super.didUpdateWidget(oldWidget);
    assert(oldWidget.controller.pageCount == widget.controller.pageCount);
    if (oldWidget.pointerSession != widget.pointerSession ||
        oldWidget.controller != widget.controller) {
      // 세션을 여러 요일이 공유하므로 이전 뷰가 받던 휠 입력만 취소하고 분리한다.
      _finish(cancel: true);
      (oldWidget.pointerSession ?? _localPointerSession).detach(_wheelTarget);
      _unbindWheelTarget(oldWidget.controller);
      widget.controller.wheelTarget = _wheelTarget;
      widget.controller._cancelWheel = _pointerSession.reset;
      widget.controller._activeInnerPosition = _currentInnerPosition;
      widget.controller._hasActiveInput = _hasActiveInput;
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      _navigationRevision = widget.controller.navigationRevision;
      widget.controller.addListener(_onControllerChanged);
    }
  }

  void _unbindWheelTarget(NestedPageScrollController controller) {
    // 같은 컨트롤러에 새 뷰가 먼저 연결될 수 있다. 그때는 새 뷰의 콜백을 남겨 둔다.
    if (controller.wheelTarget != _wheelTarget) return;
    controller.wheelTarget = null;
    controller._cancelWheel = null;
    controller._activeInnerPosition = null;
    controller._hasActiveInput = null;
  }

  @override
  void dispose() {
    // detach가 휠 종료 콜백을 호출할 수 있다. 짧은 당김을 먼저 취소해야 이미
    // 폐기된 자식 ScrollPosition에서 원위치로 돌아가는 애니메이션을 시작하지 않는다.
    _finish(cancel: true);
    _pointerSession.detach(_wheelTarget);
    _localPointerSession.reset();
    _unbindWheelTarget(widget.controller);
    widget.controller.removeListener(_onControllerChanged);
    for (final controller in scrollControllers) {
      controller.dispose();
    }
    super.dispose();
  }
}

/// 끼니(아침/점심/저녁) 페이지 하나를 keep-alive로 유지하는 내부 위젯.
///
/// [AutomaticKeepAliveClientMixin]으로 오프스크린 상태에서도 엘리먼트를 살려두어,
/// 형제 탭의 sibling-sync [jumpToPage] 호출 시 기존 엘리먼트를 재사용한다.
/// 재빌드 없이 뷰포트만 이동하므로 [MealCard] 등 무거운 위젯 빌드 비용이 0이 된다.
///
/// [reverse] 변경([NestedPageScrollController.outerScrollStart] 등)은
/// 컨트롤러 리스너에서 감지해 [setState]로 반영한다.
/// [builder]가 교체되면([weekMeal] 갱신) [didUpdateWidget]에서 rebuild를 유도한다.
class _KeptAliveItem extends StatefulWidget {
  const _KeptAliveItem({
    required this.scrollController,
    required this.pageController,
    required this.pageIndex,
    required this.builder,
  });

  final ScrollController scrollController;
  final NestedPageScrollController pageController;
  final int pageIndex;
  final Widget Function(BuildContext, int) builder;

  @override
  State<_KeptAliveItem> createState() => _KeptAliveItemState();
}

class _KeptAliveItemState extends State<_KeptAliveItem>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  late bool _reverse;
  late Widget _cachedChild;

  @override
  void initState() {
    super.initState();
    _reverse = widget.pageController.pageReversed(widget.pageIndex);
    _cachedChild = _PageContent(
      builder: widget.builder,
      pageIndex: widget.pageIndex,
    );
    widget.pageController.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(_KeptAliveItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 상위 위젯이 리빌드될 때는 메서드 tear-off나 정적 builder도 최신 상태를
    // 반영하도록 자식을 새로 감싼다. _reverse 토글은 setState만 타므로 캐시를 유지한다.
    _cachedChild = _PageContent(
      builder: widget.builder,
      pageIndex: widget.pageIndex,
    );
    if (oldWidget.pageController != widget.pageController) {
      oldWidget.pageController.removeListener(_onControllerChanged);
      widget.pageController.addListener(_onControllerChanged);
      _reverse = widget.pageController.pageReversed(widget.pageIndex);
    } else if (oldWidget.pageIndex != widget.pageIndex) {
      _reverse = widget.pageController.pageReversed(widget.pageIndex);
    }
  }

  void _onControllerChanged() {
    final next = widget.pageController.pageReversed(widget.pageIndex);
    if (next != _reverse) {
      setState(() => _reverse = next);
    }
  }

  @override
  void dispose() {
    widget.pageController.removeListener(_onControllerChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // AutomaticKeepAliveClientMixin 필수
    // reverse만 바뀔 때는 동일한 자식 인스턴스를 재사용해 식단 그리드와 카드
    // 트리가 불필요하게 다시 빌드되지 않도록 한다.
    // 긴 식단 본문을 세로로 스크롤·플링할 때 매 프레임 카드를 다시 기록하지 않도록
    // 내부 콘텐츠를 별도 합성 레이어로 분리한다.
    final child = _cachedChild;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.vertical,
        controller: widget.scrollController,
        reverse: _reverse,
        physics: const _ImplicitOnlyScrollPhysics(),
        child: RepaintBoundary(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _PageContent extends StatelessWidget {
  const _PageContent({required this.builder, required this.pageIndex});

  final Widget Function(BuildContext, int) builder;
  final int pageIndex;

  @override
  Widget build(BuildContext context) => builder(context, pageIndex);
}

/// 포인터 드래그·휠은 상위 [NestedPageScrollView]에 맡기되,
/// 스크린 리더 순차 탐색의 자동 스크롤(`showOnScreen`)은 허용한다.
class _ImplicitOnlyScrollPhysics extends NeverScrollableScrollPhysics {
  const _ImplicitOnlyScrollPhysics({super.parent});

  @override
  _ImplicitOnlyScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _ImplicitOnlyScrollPhysics(parent: buildParent(ancestor));
  }

  @override
  bool get allowImplicitScrolling => true;
}

class NestedPageScrollControllerGroup {
  static const _pixelAlignmentTolerance = 1e-6;

  final int _pageCount;
  late final List<NestedPageScrollController> _controllers;
  late final List<bool> _dirtySiblings;
  // 비활성 요일별로 버튼 이동 시 reverse=false로 초기화할 끼니 페이지 비트마스크.
  // 출발 끼니의 비트는 남기고 도착·경유 끼니만 누적해 기존 읽기 위치를 보존한다.
  late final List<int> _pendingResetMask;
  int _page;
  int _activeIndex;
  // 그룹 주도 jumpToPage/animateToPage 실행 중 리스너 브로드캐스트를 억제한다.
  // 억제하지 않으면 비활성 탭의 jumpToPage가 활성 탭의 애니메이션을 취소한다.
  bool _isSyncing = false;
  ScrollPosition? _watchedActivePosition;
  bool _syncScheduled = false;
  int _animateGeneration = 0;
  int? _buttonTargetPage;
  bool _disposed = false;

  NestedPageScrollControllerGroup({
    required int count,
    required int pageCount,
    int initialPage = 0,
    int? activeIndex,
  }) : assert(pageCount <= 32),
       _pageCount = pageCount,
       _page = initialPage,
       _activeIndex = activeIndex ?? -1 {
    _dirtySiblings = List<bool>.filled(count, false);
    _pendingResetMask = List<int>.filled(count, 0);
    _controllers = List.generate(count, (index) {
      final controller = NestedPageScrollController(
        initialPage: initialPage,
        onAttach: (position) {
          final wasSyncing = _isSyncing;
          _isSyncing = true;
          try {
            final resetMask = _pendingResetMask[index];
            _dirtySiblings[index] = false;
            _pendingResetMask[index] = 0;
            if (resetMask != 0) {
              _controllers[index]._resetReverseMask(
                resetMask,
                cancelInput: false,
              );
            }
            if (!_isPositionAligned(position)) {
              _controllers[index].jumpToPage(_page);
            }
          } finally {
            _isSyncing = wasSyncing;
          }
        },
        pageCount: pageCount,
      );

      // 매 스크롤 픽셀마다 호출되지만, 실제로 rounded 값이
      // 바뀔 때만 대입하여 불필요한 연산을 줄인다.
      controller.addListener(() {
        // 그룹 주도 동기화 중에는 브로드캐스트하지 않는다.
        // 억제하지 않으면 비활성 탭의 jumpToPage가 활성 탭의 애니메이션을 취소한다.
        if (_isSyncing || (_activeIndex >= 0 && index != _activeIndex)) {
          return;
        }
        final page = _readPage(controller);
        if (page == null) return;
        final rounded = page.round();
        if (_page != rounded) {
          _page = rounded;
          _markSiblingsDirty(except: index);
          if (controller.position.isScrollingNotifier.value) {
            // 세로 전환 애니메이션 도중 오프스크린 탭을 한꺼번에 빌드하면
            // 중간 프레임이 크게 끊기므로, 전환이 끝난 뒤 순차 동기화한다.
            _watchActiveScroll(controller.position);
          } else {
            _syncAllAttachedSiblings(except: index);
          }
        }
      });

      return controller;
    }, growable: false);
  }

  double? _readPage(NestedPageScrollController controller) {
    if (!controller.hasClients) return null;
    final position = controller.position;
    if (!position.hasPixels || !position.hasViewportDimension) return null;
    return controller.page;
  }

  bool _isPositionAligned(ScrollPosition position) {
    if (!position.hasPixels ||
        !position.hasViewportDimension ||
        position.viewportDimension <= 0) {
      return false;
    }
    final targetPixels = _page * position.viewportDimension;
    return (position.pixels - targetPixels).abs() < _pixelAlignmentTolerance;
  }

  void _markSiblingsDirty({required int? except, int resetMask = 0}) {
    for (var i = 0; i < _controllers.length; i++) {
      if (i == except) continue;
      _dirtySiblings[i] = true;
      // 버튼 전환 애니메이션의 중간 프레임 리스너가 대기 중인 방향 초기화를
      // 덮어쓰지 않도록 기존 마스크에 OR로 누적한다.
      if (resetMask != 0) _pendingResetMask[i] |= resetMask;
    }
  }

  bool _hasDirtyAttachedSiblings() {
    for (var i = 0; i < _controllers.length; i++) {
      if (_dirtySiblings[i] && _controllers[i].hasClients) return true;
    }
    return false;
  }

  void _syncControllerAt(int index) {
    final controller = _controllers[index];
    if (!controller.hasClients) return;
    final resetMask = _pendingResetMask[index];
    _dirtySiblings[index] = false;
    _pendingResetMask[index] = 0;
    if (resetMask != 0) {
      controller._resetReverseMask(
        resetMask,
        cancelInput: controller.hasActiveInput,
      );
    }
    if (!_isPositionAligned(controller.position)) {
      controller.jumpToPage(_page);
    }
  }

  void _syncAllAttachedSiblings({int? except}) {
    _isSyncing = true;
    try {
      for (var i = 0; i < _controllers.length; i++) {
        if (i == except || !_dirtySiblings[i]) continue;
        _syncControllerAt(i);
      }
    } finally {
      _isSyncing = false;
    }
  }

  void _watchActiveScroll(ScrollPosition position) {
    if (_watchedActivePosition == position) return;
    _unwatchActiveScroll();
    _watchedActivePosition = position;
    position.isScrollingNotifier.addListener(_onWatchedScrollChanged);
  }

  void _unwatchActiveScroll() {
    _watchedActivePosition?.isScrollingNotifier.removeListener(
      _onWatchedScrollChanged,
    );
    _watchedActivePosition = null;
  }

  void _onWatchedScrollChanged() {
    final position = _watchedActivePosition;
    if (position == null || position.isScrollingNotifier.value) return;
    _unwatchActiveScroll();
    _scheduleNextSiblingSync();
  }

  // 비활성 탭을 프레임당 하나씩(인접 요일 우선) 동기화해 단일 프레임 스파이크를 막는다.
  int? _nextDirtyAttachedIndex() {
    final active = _activeIndex;
    if (active >= 0) {
      for (var delta = 1; delta < _controllers.length; delta++) {
        for (final candidate in [active - delta, active + delta]) {
          if (candidate >= 0 &&
              candidate < _controllers.length &&
              _dirtySiblings[candidate] &&
              _controllers[candidate].hasClients) {
            return candidate;
          }
        }
      }
    }
    for (var i = 0; i < _controllers.length; i++) {
      if (_dirtySiblings[i] && _controllers[i].hasClients) return i;
    }
    return null;
  }

  void _scheduleNextSiblingSync() {
    if (_disposed || _syncScheduled || !_hasDirtyAttachedSiblings()) return;
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed) return;
      _syncScheduled = false;
      final active = _activeIndex;
      if (active >= 0 &&
          _controllers[active].hasClients &&
          _controllers[active].position.isScrollingNotifier.value) {
        _watchActiveScroll(_controllers[active].position);
        return;
      }
      final next = _nextDirtyAttachedIndex();
      if (next == null) return;
      _isSyncing = true;
      try {
        _syncControllerAt(next);
      } finally {
        _isSyncing = false;
      }
      _scheduleNextSiblingSync();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// 가로 스크롤 시작 직전에 인접 요일만 즉시 맞춰 화면에 비치는 첫 프레임부터
  /// 같은 끼니를 표시하도록 한다.
  void syncSiblingsAround(int index) {
    _isSyncing = true;
    try {
      for (final neighbor in [index - 1, index, index + 1]) {
        if (neighbor >= 0 &&
            neighbor < _controllers.length &&
            _dirtySiblings[neighbor]) {
          _syncControllerAt(neighbor);
        }
      }
    } finally {
      _isSyncing = false;
    }
  }

  // 요일 변경 뒤 이전 화면의 입력/관성이 새 끼니 상태를 덮어쓰지 않게 한다.
  void setActiveIndex(int index) {
    final previousIndex = _activeIndex;
    _activeIndex = index;
    _buttonTargetPage = null;
    _unwatchActiveScroll();
    _isSyncing = true;
    try {
      for (var i = 0; i < _controllers.length; i++) {
        final controller = _controllers[i];
        if (i == previousIndex || controller.hasActiveInput) {
          // 자동으로 도착한 요일에서 공유 휠 대기열을 이어 받는다.
          controller.cancelUserInput(keepWeekWheel: true);
          if (i != index) _syncControllerAt(i);
        }
      }
      _syncControllerAt(index);
      // 연속 가로 스와이프·플링으로 인접 요일이 바로 진입해도
      // 첫 프레임에 이전 끼니가 노출되지 않도록 좌우 dirty 요일을 즉시 맞춘다.
      for (final neighbor in [index - 1, index + 1]) {
        if (neighbor >= 0 &&
            neighbor < _controllers.length &&
            _dirtySiblings[neighbor]) {
          _syncControllerAt(neighbor);
        }
      }
    } finally {
      _isSyncing = false;
    }
    _scheduleNextSiblingSync();
  }

  NestedPageScrollController getController(int index) => _controllers[index];

  void dispose() {
    _disposed = true;
    _animateGeneration++;
    _buttonTargetPage = null;
    _unwatchActiveScroll();
    for (final controller in _controllers) {
      controller.dispose();
    }
  }

  Future<void> animateToPage(
    int page, {
    required Duration duration,
    required Curve curve,
    // 현재 화면에 보이는 탭의 인덱스.
    // 이 탭의 컨트롤러만 애니메이션으로 이동하고,
    // 나머지 비활성 탭은 전환이 끝난 뒤 순차 동기화하여
    // 버튼 전환 첫 프레임의 빌드 스파이크와 불필요한 ticker 생성을 방지한다.
    int? activeIndex,
  }) async {
    // 로딩 중 아직 연결된 뷰가 없어도 이후 onAttach가 마지막 선택을 복원한다.
    // 연속 버튼 연타 중 첫 프레임 리스너가 _page를 이전 반올림 페이지로 되돌릴 수 있어
    // 진행 중인 버튼 전환의 논리 목표 페이지(_buttonTargetPage)를 우선 사용한다.
    final fromPage = _buttonTargetPage ?? _page;
    final resetMask =
        (_allPagesMask(_pageCount) & ~(1 << fromPage)) | (1 << page);
    _page = page;
    final generation = ++_animateGeneration;
    _unwatchActiveScroll();
    final futures = <Future<void>>[];

    // 비활성 탭 동기화가 리스너를 통해 활성 탭의 애니메이션을
    // 취소하지 않도록 브로드캐스트를 억제한다.
    _isSyncing = true;
    try {
      if (activeIndex != null) {
        final activeController = _controllers[activeIndex];
        if (activeController.hasClients) {
          _markSiblingsDirty(except: activeIndex, resetMask: resetMask);
          _dirtySiblings[activeIndex] = false;
          _pendingResetMask[activeIndex] = 0;
          futures.add(
            activeController._animateToPageWithMask(
              page,
              duration: duration,
              curve: curve,
              resetMask: resetMask,
            ),
          );
        } else {
          // 로딩 중 아직 부착되지 않은 활성 요일도 onAttach에서 방향을 초기화한다.
          _markSiblingsDirty(except: null, resetMask: resetMask);
        }
      } else {
        for (var i = 0; i < _controllers.length; i++) {
          final controller = _controllers[i];
          if (!controller.hasClients) {
            _dirtySiblings[i] = true;
            _pendingResetMask[i] |= resetMask;
            continue;
          }
          _dirtySiblings[i] = false;
          _pendingResetMask[i] = 0;
          futures.add(
            controller._animateToPageWithMask(
              page,
              duration: duration,
              curve: curve,
              resetMask: resetMask,
            ),
          );
        }
      }
    } finally {
      _isSyncing = false;
    }

    if (futures.isEmpty) {
      _buttonTargetPage = null;
      _scheduleNextSiblingSync();
      return;
    }

    _buttonTargetPage = page;
    try {
      await Future.wait(futures);
    } finally {
      if (generation == _animateGeneration) {
        _buttonTargetPage = null;
      }
    }
    if (generation == _animateGeneration) {
      _scheduleNextSiblingSync();
    }
  }
}
