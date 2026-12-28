import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

/// Android Predictive Back 제스처를 Cupertino 슬라이드 전환과 연동하는 [PageTransitionsBuilder].
///
/// 기본 [CupertinoPageTransitionsBuilder]는 Android 시스템의 `backGesture` 채널을
/// 구독하지 않아 제스처 진행도에 따른 미리보기가 동작하지 않고,
/// [PredictiveBackPageTransitionsBuilder]는 fallback 전환이 Material로 고정되어 있다.
/// 이 빌더는 평소 전환과 제스처 드래그·취소·커밋 모두에 [CupertinoPageTransition]을 사용한다.
class PredictiveBackCupertinoPageTransitionsBuilder
    extends PageTransitionsBuilder {
  const PredictiveBackCupertinoPageTransitionsBuilder();

  // 기본 Cupertino 전환(500ms)은 감속 꼬리가 길고 Predictive Back 커밋의 선형 이동도
  // 느리게 체감되어, iOS 스와이프 마무리 시간과 같은 350ms로 줄인다.
  static const Duration _kTransitionDuration = Duration(milliseconds: 350);

  @override
  Duration get transitionDuration => _kTransitionDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return _PredictiveBackCupertinoTransition<T>(
      route: route,
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      child: child,
    );
  }
}

class _PredictiveBackCupertinoTransition<T> extends StatefulWidget {
  const _PredictiveBackCupertinoTransition({
    required this.route,
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  final PageRoute<T> route;
  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  @override
  State<_PredictiveBackCupertinoTransition<T>> createState() =>
      _PredictiveBackCupertinoTransitionState<T>();
}

class _PredictiveBackCupertinoTransitionState<T>
    extends State<_PredictiveBackCupertinoTransition<T>>
    with WidgetsBindingObserver {
  bool _gestureInProgress = false;
  NavigatorState? _gestureNavigator;
  Animation<double>? _commitAnimation;
  AnimationStatusListener? _commitStatusListener;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    // 하위 화면이 아직 pop 애니메이션 중일 때는 현재 라우트의 popGestureEnabled가 true여도
    // secondaryAnimation이 dismissed가 아니다. 이때 제스처를 수락하면 퇴장 중인 전환이
    // 선형 보간으로 바뀌어 화면이 튈 수 있으므로 완료될 때까지 거부한다.
    if (backEvent.isButtonEvent ||
        !widget.route.isCurrent ||
        !widget.route.popGestureEnabled ||
        !widget.secondaryAnimation.isDismissed ||
        _gestureInProgress) {
      return false;
    }

    _gestureNavigator = widget.route.navigator;
    _gestureInProgress = true;
    widget.route.handleStartBackGesture(
      progress: (1.0 - backEvent.progress).clamp(0.0, 1.0),
    );
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    if (!_gestureInProgress) {
      return;
    }

    widget.route.handleUpdateBackGestureProgress(
      progress: (1.0 - backEvent.progress).clamp(0.0, 1.0),
    );
  }

  @override
  void handleCancelBackGesture() {
    if (!_gestureInProgress) {
      return;
    }

    // 취소 이후의 didStopUserGesture() 정리는 TransitionRoute.handleCancelBackGesture()가 담당한다.
    _gestureInProgress = false;
    _gestureNavigator = null;
    widget.route.handleCancelBackGesture();
  }

  @override
  void handleCommitBackGesture() {
    if (!_gestureInProgress) {
      return;
    }

    final navigator = _gestureNavigator ?? widget.route.navigator;
    final animation = widget.route.animation;

    // TransitionRoute.handleCommitBackGesture()는 pop 직후 reverse(from: upperBound)로
    // 값을 1.0에 되돌리므로 절반쯤 밀린 Cupertino 화면이 시작 위치로 튀는 문제가 생긴다.
    // navigator.pop()만 호출하면 didPop이 현재 드래그 위치에서 그대로 0.0까지 슬라이드를 잇는다.
    if (widget.route.isCurrent) {
      navigator?.pop();
    }

    if (animation != null && animation.isAnimating) {
      _detachCommitListener();
      _commitAnimation = animation;
      _commitStatusListener = (AnimationStatus status) {
        if (!status.isAnimating) {
          _detachCommitListener();
          _finishUserGesture(navigator);
        }
      };
      animation.addStatusListener(_commitStatusListener!);
    } else {
      _finishUserGesture(navigator);
    }
  }

  void _detachCommitListener() {
    if (_commitAnimation != null && _commitStatusListener != null) {
      _commitAnimation!.removeStatusListener(_commitStatusListener!);
    }
    _commitAnimation = null;
    _commitStatusListener = null;
  }

  void _finishUserGesture([NavigatorState? navigator]) {
    if (!_gestureInProgress) {
      return;
    }

    _gestureInProgress = false;
    final targetNavigator =
        navigator ?? _gestureNavigator ?? widget.route.navigator;
    _gestureNavigator = null;
    if (targetNavigator != null &&
        targetNavigator.mounted &&
        targetNavigator.userGestureInProgress) {
      targetNavigator.didStopUserGesture();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _detachCommitListener();
    final pendingNavigator = _gestureInProgress ? _gestureNavigator : null;
    _gestureInProgress = false;
    _gestureNavigator = null;
    if (pendingNavigator != null) {
      // 위젯 트리 해제 중 userGestureInProgressNotifier를 동기 알림하지 않도록 다음 프레임으로 미룬다.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (pendingNavigator.mounted &&
            pendingNavigator.userGestureInProgress) {
          pendingNavigator.didStopUserGesture();
        }
      });
    }
    super.dispose();
  }

  Widget _buildTransition(bool linearTransition, Widget child) {
    if (widget.route.fullscreenDialog) {
      return CupertinoFullscreenDialogTransition(
        primaryRouteAnimation: widget.animation,
        secondaryRouteAnimation: widget.secondaryAnimation,
        linearTransition: linearTransition,
        child: child,
      );
    }
    // Android에서는 시스템 가장자리 스와이프가 Predictive Back 이벤트를 전달하므로
    // 가로 스크롤 화면과 충돌할 수 있는 _CupertinoBackGestureDetector를 감싸지 않는다.
    return CupertinoPageTransition(
      primaryRouteAnimation: widget.animation,
      secondaryRouteAnimation: widget.secondaryAnimation,
      linearTransition: linearTransition,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final notifier = widget.route.navigator?.userGestureInProgressNotifier;
    if (notifier == null) {
      return _buildTransition(widget.route.popGestureInProgress, widget.child);
    }

    return ValueListenableBuilder<bool>(
      valueListenable: notifier,
      child: widget.child,
      builder: (context, inProgress, child) =>
          _buildTransition(inProgress, child!),
    );
  }
}
