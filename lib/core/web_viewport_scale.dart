import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

// 840dp 넓은 레이아웃 분기와 4열 식단 카드(208dp × 4 = 832dp) 여백을 함께 보장한다.
const _webMinLogicalWidth = 960.0;
const _webMinLogicalHeight = 560.0;
const _webMaxViewportScale = 1.25;
// 창 크기를 조절할 때 devicePixelRatio가 매 픽셀마다 바뀌지 않도록 0.01 단위로 내린다.
const _webScaleStepsPerUnit = 100;

/// 웹 뷰포트 크기에 맞는 앱 전체 확대 배율을 계산한다.
double resolveWebViewportScale(Size viewportSize) {
  final width = viewportSize.width;
  final height = viewportSize.height;
  if (!width.isFinite || !height.isFinite || width <= 0 || height <= 0) {
    return 1.0;
  }

  final ratio = math.min(
    width / _webMinLogicalWidth,
    height / _webMinLogicalHeight,
  );
  if (ratio <= 1.0) {
    return 1.0;
  }

  // 브라우저 확대 효과가 상쇄되는 정도를 줄이기 위해 배율을 완만하게 높인다.
  final clamped = math.min(math.sqrt(ratio), _webMaxViewportScale);
  // 부동소수점 오차로 경계에서 한 단계 덜 잡히지 않게 보정한다.
  final steps = (clamped * _webScaleStepsPerUnit + 1e-9).floor();
  return (steps / _webScaleStepsPerUnit).clamp(1.0, _webMaxViewportScale);
}

/// 배율 [scale]에 맞춰 내부 위젯이 볼 논리 좌표계 [MediaQueryData]를 보정한다.
///
/// `textScaler`는 이중 확대를 피하고 OS·브라우저 글자 크기 설정이 그대로
/// 합성되도록 건드리지 않는다.
MediaQueryData scaleMediaQueryData(MediaQueryData data, double scale) {
  if (scale == 1.0) {
    return data;
  }
  return data.copyWith(
    size: data.size / scale,
    devicePixelRatio: data.devicePixelRatio * scale,
    padding: data.padding / scale,
    viewPadding: data.viewPadding / scale,
    viewInsets: data.viewInsets / scale,
    systemGestureInsets: data.systemGestureInsets / scale,
  );
}

/// 웹 환경에서 뷰포트 공간이 충분할 때 앱 전체 논리 배율을 비례 확대한다.
class WebViewportScaler extends StatelessWidget {
  const WebViewportScaler({
    super.key,
    required this.child,
    this.enabled = kIsWeb,
  });

  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) {
      return child;
    }

    final mediaQuery = MediaQuery.of(context);
    final scale = resolveWebViewportScale(mediaQuery.size);
    final scaledMediaQuery = scaleMediaQueryData(mediaQuery, scale);

    // scale == 1.0에서도 같은 위젯 트리 구조를 유지해 창 크기 변경 시
    // Navigator 등 하위 상태가 재생성되지 않게 한다.
    return MediaQuery(
      data: scaledMediaQuery,
      child: FractionallySizedBox(
        alignment: Alignment.topLeft,
        widthFactor: 1 / scale,
        heightFactor: 1 / scale,
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.topLeft,
          child: child,
        ),
      ),
    );
  }
}
