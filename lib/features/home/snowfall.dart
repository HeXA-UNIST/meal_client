import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

/// 눈 효과 기능 전체 스위치. false로 바꾸면 기간과 사용자 설정에 관계없이 눈이
/// 내리지 않고, 설정 화면의 눈 효과 스위치도 숨는다.
const snowfallFeatureEnabled = true;

/// 한국 시간 기준 눈이 내리는 기간(12월~1월)인지. 기간 밖에서는 눈이 내리지 않고
/// 설정 화면의 눈 효과 스위치도 숨는다.
bool isSnowfallSeason(DateTime kstNow) =>
    snowfallFeatureEnabled &&
    (kstNow.month == DateTime.december || kstNow.month == DateTime.january);

/// 눈이 내리는 기간이고 사용자가 눈 효과를 켜 두었으면 홈 화면에 눈을 내린다.
bool shouldShowSnowfall(DateTime kstNow, {required bool userEnabled}) =>
    userEnabled && isSnowfallSeason(kstNow);

/// 사용자가 고른 눈 효과 설정([preference])을 반영한 실제 사용 여부.
///
/// 아직 고르지 않았으면(null) OS의 애니메이션 삭제(Android)나 동작 줄이기(iOS)가
/// 켜져 있을 때 꺼짐, 아니면 켜짐을 기본값으로 쓴다.
bool resolveSnowfallPreference(BuildContext context, bool? preference) =>
    preference ??
    !(MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.reduceMotionOf(context));

// 카드처럼 불투명한 요소 위에 덧그리는 눈의 불투명도 배율.
const _lightOverlayOpacity = 0.65;
const _darkOverlayOpacity = 0.4;

// 라이트 테마의 흰 배경에서는 흰 눈이 보이지 않으므로 옅은 회청색을 쓴다.
// 하늘색(#9AC4E6)의 채도를 절반으로 줄이고 OKLab 명도를 0.80에서 0.84로 올렸다.
const _lightSnowColor = Color(0xFFB9CDDF);
const _darkSnowColor = Color(0xFFCDD6E0);

/// [child] 뒤에 눈을 진하게 깔고, 하위 [SnowfallOverlay]가 같은 눈송이를 같은
/// 좌표에 흐릿하게 덧그리게 한다.
///
/// 불투명한 카드는 뒤쪽 눈을 가려 앞쪽의 흐린 눈만 남기므로, 카드 위치를 추적하지
/// 않아도 카드 위에서만 눈이 흐려진다. 뒤쪽 눈이 보이도록 하위 Scaffold와 AppBar의
/// 배경을 테마로 투명하게 바꾸고, 배경색은 이 위젯이 대신 칠한다.
///
/// [enabled]가 바뀌어도 하위 트리 구조는 그대로 두어 화면 상태가 유지된다.
class SnowfallScene extends StatefulWidget {
  const SnowfallScene({super.key, required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  State<SnowfallScene> createState() => _SnowfallSceneState();
}

class _SnowfallSceneState extends State<SnowfallScene>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  final _field = _SnowField();

  // 투명 배경 테마는 원본 테마가 바뀔 때만 다시 만든다.
  ThemeData? _sourceTheme;
  AppBarThemeData? _sourceAppBarTheme;
  ThemeData? _sceneTheme;
  AppBarThemeData? _sceneAppBarTheme;

  void _onTick(Duration elapsed) {
    _field.advance(
      elapsed.inMicroseconds / Duration.microsecondsPerSecond,
      _sourceTheme?.brightness ?? Brightness.light,
    );
  }

  @override
  void initState() {
    super.initState();
    _syncActive();
  }

  @override
  void didUpdateWidget(SnowfallScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncActive();
  }

  void _syncActive() {
    final active = widget.enabled;
    _field.active = active;
    if (active && !_ticker.isActive) {
      _ticker.start();
    } else if (!active && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appBarTheme = AppBarTheme.of(context);
    final color = theme.brightness == Brightness.light
        ? _lightSnowColor
        : _darkSnowColor;
    // 눈을 그리지 않을 때는 원래 테마를 그대로 쓴다.
    final active = _field.active;
    if (active &&
        (!identical(theme, _sourceTheme) ||
            !identical(appBarTheme, _sourceAppBarTheme))) {
      // 상태 표시줄 스타일은 두 테마 모두에 의존하므로 함께 다시 만든다.
      _sourceTheme = theme;
      _sourceAppBarTheme = appBarTheme;
      _sceneTheme = theme.copyWith(scaffoldBackgroundColor: Colors.transparent);
      _sceneAppBarTheme = appBarTheme.copyWith(
        backgroundColor: Colors.transparent,
        // AppBar는 상태 표시줄 아이콘 색을 배경색 밝기로 정하는데, 투명색은 검정으로
        // 계산되어 라이트 테마에서 아이콘이 흰색이 된다. 원래 배경색 기준으로 고정한다.
        systemOverlayStyle:
            appBarTheme.systemOverlayStyle ??
            _statusBarStyleFor(
              appBarTheme.backgroundColor ?? theme.colorScheme.surface,
            ),
      );
    }
    return _SnowfallScope(
      field: _field,
      color: color,
      child: _SnowfallAnchor(
        field: _field,
        child: ColoredBox(
          color: theme.scaffoldBackgroundColor,
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned.fill(
                child: _SnowLayer(field: _field, color: color, opacity: 1),
              ),
              Theme(
                data: active ? _sceneTheme! : theme,
                child: AppBarTheme(
                  data: active ? _sceneAppBarTheme! : appBarTheme,
                  child: widget.child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// AppBar가 불투명 배경일 때 정하는 상태 표시줄 스타일과 같게 만든다.
SystemUiOverlayStyle _statusBarStyleFor(Color background) {
  final style =
      ThemeData.estimateBrightnessForColor(background) == Brightness.dark
      ? SystemUiOverlayStyle.light
      : SystemUiOverlayStyle.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarBrightness: style.statusBarBrightness,
    statusBarIconBrightness: style.statusBarIconBrightness,
    systemStatusBarContrastEnforced: style.systemStatusBarContrastEnforced,
  );
}

/// AppBar 위에 [SnowfallOverlay]를 씌운다. Scaffold.appBar 자리에 그대로 쓸 수 있다.
class SnowfallAppBarOverlay extends StatelessWidget
    implements PreferredSizeWidget {
  const SnowfallAppBarOverlay({super.key, required this.appBar});

  final PreferredSizeWidget appBar;

  // AppBar의 크기 객체를 그대로 넘겨 Scaffold가 AppBar 높이를 똑같이 계산하게 한다.
  @override
  Size get preferredSize => appBar.preferredSize;

  @override
  Widget build(BuildContext context) => SnowfallOverlay(child: appBar);
}

/// 상위 [SnowfallScene]의 눈을 [child] 위에 흐릿하게 덧그린다.
///
/// [SnowfallScene] 안에서만 동작하며, 바깥에서는 [child]를 그대로 반환한다.
/// 터치와 시맨틱에는 관여하지 않는다.
class SnowfallOverlay extends StatelessWidget {
  const SnowfallOverlay({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_SnowfallScope>();
    if (scope == null) return child;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned.fill(
          child: _SnowLayer(
            field: scope.field,
            color: scope.color,
            opacity: Theme.of(context).brightness == Brightness.light
                ? _lightOverlayOpacity
                : _darkOverlayOpacity,
          ),
        ),
      ],
    );
  }
}

class _SnowfallScope extends InheritedWidget {
  const _SnowfallScope({
    required this.field,
    required this.color,
    required super.child,
  });

  final _SnowField field;
  final Color color;

  @override
  bool updateShouldNotify(_SnowfallScope oldWidget) =>
      field != oldWidget.field || color != oldWidget.color;
}

class _Flake {
  const _Flake({
    required this.x,
    required this.y,
    required this.level,
    required this.diameter,
    required this.speed,
    required this.windResponse,
    required this.swayAmplitude,
    required this.swayFrequency,
    required this.swayPhase,
    required this.flutterAmplitude,
    required this.flutterFrequency,
    required this.flutterPhase,
    required this.meltDuration,
  });

  /// 장면 폭과 (높이 + 여백)에 대한 시작 위치 비율.
  final double x;
  final double y;

  /// 그릴 때 묶는 깊이 구간. 같은 구간은 크기와 불투명도가 같다.
  final int level;
  final double diameter;

  /// 기본 낙하 속도(dp/s).
  final double speed;

  /// 공통 바람에 밀리는 정도. 가까운 눈일수록 화면에서 더 크게 움직인다.
  final double windResponse;
  final double swayAmplitude;
  final double swayFrequency;
  final double swayPhase;

  /// 낙하 속도를 조금씩 바꾸는 세로 흔들림. 진폭 × 주파수가 기본 속도보다 작아
  /// 눈송이가 거꾸로 올라가지 않는다.
  final double flutterAmplitude;
  final double flutterFrequency;
  final double flutterPhase;

  /// 바닥에 닿은 뒤 녹아 사라지기까지 걸리는 시간(초).
  final double meltDuration;
}

/// 눈송이 위치를 경과 시간만의 함수로 계산한다. 프레임마다 위치를 누적하지 않으므로
/// 앱 복귀 등으로 시간이 건너뛰어도 순간이동이 어색하게 보이지 않는다.
///
/// 바닥에 닿은 눈송이는 그 자리에서 작아지며 녹아 사라진 뒤 위에서 다시 내린다.
/// 위치는 Ticker마다 한 번만 계산하고, 여러 레이어는 같은 결과를 자기 영역만큼 잘라
/// 그린다.
class _SnowField extends ChangeNotifier {
  // 깊이(0 = 가장 멂, 1 = 가장 가까움)에 따라 크기, 불투명도, 속도, 흔들림, 바람에
  // 밀리는 정도가 함께 커진다. 크기와 불투명도는 그리기 호출을 줄이기 위해 깊이를
  // [_levels]개 구간으로 나눠 구간마다 한 번에 그린다.
  static const _levels = 8;
  static const _nearestDiameter = 5.0;
  static const _farthestDiameter = 2.2;
  static const _nearestAlpha = 0.88;
  static const _farthestAlpha = 0.42;
  static const _maxFlakes = 300;
  static const _minFlakes = 24;
  // 추가 밀도를 적용하기 전 눈송이 1개당 화면 면적(dp²).
  static const _compactAreaPerFlake = 7000.0;
  static const _wideAreaPerFlake = 4500.0;
  static const _compactWidth = 600.0;
  static const _wideWidth = 1400.0;
  static const _edgeMargin = 8.0;

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  static double _levelDiameter(int level) =>
      _lerp(_farthestDiameter, _nearestDiameter, (level + 0.5) / _levels);

  static double _levelAlpha(int level) =>
      _lerp(_farthestAlpha, _nearestAlpha, (level + 0.5) / _levels);

  // 고정 시드로 만들어 실행마다 같은 분포를 쓴다.
  static final List<_Flake> _flakes = () {
    final random = math.Random(1225);
    double between(double min, double max) =>
        min + random.nextDouble() * (max - min);
    return List.generate(_maxFlakes, (_) {
      // 먼 눈이 더 많도록 깊이를 0 쪽으로 치우치게 뽑는다.
      final depth = math.pow(random.nextDouble(), 1.6).toDouble();
      final level = math.min((depth * _levels).floor(), _levels - 1);
      final speed = _lerp(16, 58, depth) * between(0.9, 1.1);
      final flutterFrequency = between(0.3, 0.8);
      return _Flake(
        x: random.nextDouble(),
        y: random.nextDouble(),
        level: level,
        diameter: _levelDiameter(level),
        speed: speed,
        windResponse: _lerp(0.5, 1.2, depth) * between(0.85, 1.15),
        swayAmplitude: _lerp(4, 16, depth) * between(0.7, 1.3),
        swayFrequency: between(0.4, 1.0),
        swayPhase: between(0, 2 * math.pi),
        flutterAmplitude: math.min(
          between(3, 8),
          0.5 * speed / flutterFrequency,
        ),
        flutterFrequency: flutterFrequency,
        flutterPhase: between(0, 2 * math.pi),
        meltDuration: between(0.8, 1.6),
      );
    });
  }();

  // 모든 눈송이를 함께 미는 바람(dp/s)을 주기가 서로 다른 사인파의 합으로 만든다.
  // 첫 항은 약 3분 반 주기로 바뀌는 주된 바람으로, 오른쪽 → 잔잔함 → 왼쪽으로 방향이
  // 서서히 돈다. 주된 바람보다 약한 짧은 주기의 돌풍이 겹쳐 세기가 계속 출렁이고,
  // 주된 바람이 잔잔해지는 때에만 방향이 잠깐씩 뒤집힌다.
  static const _gusts = [
    (amplitude: 12.0, frequency: 0.03, phase: 0.41),
    (amplitude: 4.0, frequency: 0.11, phase: 0.7),
    (amplitude: 2.5, frequency: 0.27, phase: 2.1),
    (amplitude: 1.2, frequency: 0.63, phase: 4.0),
  ];

  /// 0초부터 [time]초까지 바람에 밀린 거리(dp). 바람 속도를 시간에 대해 적분한 값이다.
  static double _windOffset(double time) {
    var offset = 0.0;
    for (final gust in _gusts) {
      offset -=
          gust.amplitude /
          gust.frequency *
          (math.cos(gust.frequency * time + gust.phase) - math.cos(gust.phase));
    }
    return offset;
  }

  final _xs = Float32List(_maxFlakes);
  final _ys = Float32List(_maxFlakes);
  // 0이면 떨어지는 중이고, 0보다 크면 바닥에서 녹는 진행률(0~1)이다.
  final _melts = Float32List(_maxFlakes);
  int _count = 0;
  Size _size = Size.zero;
  Brightness? _brightness;

  final _points = List.generate(_levels, (_) => Float32List(_maxFlakes * 2));
  final _counts = List.filled(_levels, 0);
  final _flakePaint = Paint()..strokeCap = StrokeCap.round;
  final _meltPaint = Paint();

  /// 모든 레이어의 좌표 기준이 되는 장면의 RenderBox.
  RenderBox? anchor;

  bool _active = false;
  bool get active => _active;
  set active(bool value) {
    if (_active == value) return;
    _active = value;
    if (!value) {
      // 다시 켜질 때 Ticker가 0초부터 새로 시작하므로, 첫 틱 전에 이전 위치가
      // 한 프레임 그려지지 않게 비운다.
      _count = 0;
      _size = Size.zero;
    }
    notifyListeners();
  }

  /// 장면 시작 후 [time]초 시점의 눈송이 위치를 계산한다.
  void advance(double time, Brightness brightness) {
    final anchor = this.anchor;
    if (anchor == null || !anchor.attached || !anchor.hasSize) return;
    final size = anchor.size;
    if (size.isEmpty) return;
    if (size != _size || brightness != _brightness) {
      _resize(size, brightness);
    }

    final width = size.width;
    final height = size.height;
    // 바람에 밀려 화면 밖으로 나간 눈은 반대편에서 다시 들어온다.
    final wrapWidth = width + 2 * _edgeMargin;
    final wind = _windOffset(time);
    for (var i = 0; i < _count; i++) {
      final flake = _flakes[i];
      // 한 회차는 화면 위 여백에서 바닥까지 떨어지는 구간과, 바닥에서 녹는 동안 같은
      // 속도로 흘려보내는 구간으로 이뤄진다.
      final floor = height - flake.diameter / 2;
      final fallSpan = floor + _edgeMargin;
      final meltSpan = flake.speed * flake.meltDuration;
      final span = fallSpan + meltSpan;
      final travel = _travel(flake, span, time);
      final position = travel % span;
      if (position < fallSpan) {
        _xs[i] = _xAt(flake, time, wind, width, wrapWidth);
        _ys[i] = position - _edgeMargin;
        _melts[i] = 0;
      } else {
        // 녹는 동안에는 바닥에 닿은 순간의 가로 위치에 머문다. 낙하 속도가 조금씩
        // 바뀌므로 착지 시각을 뉴턴법으로 구해 프레임마다 같은 값을 얻는다.
        // travel의 기울기는 기본 속도의 절반 이상이라 몇 번 만에 수렴한다.
        final landingTravel = travel - (position - fallSpan);
        var landedAt = time - (position - fallSpan) / flake.speed;
        for (var step = 0; step < 3; step++) {
          final error = _travel(flake, span, landedAt) - landingTravel;
          final slope =
              flake.speed +
              flake.flutterAmplitude *
                  flake.flutterFrequency *
                  math.cos(
                    flake.flutterFrequency * landedAt + flake.flutterPhase,
                  );
          landedAt -= error / slope;
        }
        _xs[i] = _xAt(flake, landedAt, _windOffset(landedAt), width, wrapWidth);
        _ys[i] = floor;
        // 부동소수점 오차로 position이 span과 같아져도 1을 넘지 않게 한다.
        _melts[i] = ((position - fallSpan) / meltSpan).clamp(1e-6, 1.0);
      }
    }
    notifyListeners();
  }

  /// [time]초까지 떨어진 누적 거리. 기본 속도에 세로 흔들림이 더해진다.
  static double _travel(_Flake flake, double span, double time) =>
      flake.y * span +
      flake.speed * time +
      flake.flutterAmplitude *
          math.sin(flake.flutterFrequency * time + flake.flutterPhase);

  static double _xAt(
    _Flake flake,
    double time,
    double wind,
    double width,
    double wrapWidth,
  ) {
    final drifted =
        flake.x * width +
        flake.windResponse * wind +
        flake.swayAmplitude *
            math.sin(flake.swayFrequency * time + flake.swayPhase);
    return (drifted + _edgeMargin) % wrapWidth - _edgeMargin;
  }

  void _resize(Size size, Brightness brightness) {
    final width = size.width;
    final wideness = ((width - _compactWidth) / (_wideWidth - _compactWidth))
        .clamp(0.0, 1.0);
    final areaPerFlake =
        _compactAreaPerFlake +
        (_wideAreaPerFlake - _compactAreaPerFlake) * wideness;
    // 450dp 이하에서 최대 밀도를 적용하고 900dp까지 추가분을 선형으로 줄인다.
    final maxExtraDensity = brightness == Brightness.dark ? 0.0 : 0.4;
    final extraDensity =
        maxExtraDensity * ((900.0 - width) / 450.0).clamp(0.0, 1.0);
    final baseCount = width * size.height / areaPerFlake;
    _count = (baseCount * (1 + extraDensity)).round().clamp(
      _minFlakes,
      _maxFlakes,
    );
    _size = size;
    _brightness = brightness;
  }

  /// [layerRect]는 장면 좌표계에서 레이어가 차지하는 영역이고, [canvasShift]는
  /// 장면 좌표를 캔버스 좌표로 옮기는 이동량이다.
  void paint(
    Canvas canvas, {
    required Rect layerRect,
    required Offset canvasShift,
    required Color color,
    required double opacity,
  }) {
    if (_count == 0) return;
    final bounds = layerRect.inflate(_nearestDiameter * 2);
    _counts.fillRange(0, _counts.length, 0);

    canvas.save();
    canvas.clipRect(layerRect.shift(canvasShift));

    final ground = _size.height + canvasShift.dy;
    for (var i = 0; i < _count; i++) {
      final x = _xs[i];
      final y = _ys[i];
      if (!bounds.contains(Offset(x, y))) continue;
      final flake = _flakes[i];
      final melt = _melts[i];
      if (melt > 0) {
        // 녹는 눈은 몇 개뿐이라 하나씩 그린다. 둥근 모양 그대로 바닥에 붙은 채
        // 작아지며 옅어진다.
        final radius = flake.diameter / 2 * (1 - 0.6 * melt);
        final fade = math.pow(1 - melt, 1.5).toDouble();
        _meltPaint.color = color.withValues(
          alpha: color.a * _levelAlpha(flake.level) * opacity * fade,
        );
        canvas.drawCircle(
          Offset(x + canvasShift.dx, ground - radius),
          radius,
          _meltPaint,
        );
        continue;
      }
      final level = flake.level;
      final points = _points[level];
      final n = _counts[level]++;
      points[n * 2] = x + canvasShift.dx;
      points[n * 2 + 1] = y + canvasShift.dy;
    }

    for (var level = 0; level < _levels; level++) {
      final n = _counts[level];
      if (n == 0) continue;
      _flakePaint
        ..color = color.withValues(
          alpha: color.a * _levelAlpha(level) * opacity,
        )
        ..strokeWidth = _levelDiameter(level);
      canvas.drawRawPoints(
        PointMode.points,
        Float32List.sublistView(_points[level], 0, n * 2),
        _flakePaint,
      );
    }
    canvas.restore();
  }
}

class _SnowfallAnchor extends SingleChildRenderObjectWidget {
  const _SnowfallAnchor({required this.field, required super.child});

  final _SnowField field;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSnowfallAnchor(field);
}

class _RenderSnowfallAnchor extends RenderProxyBox {
  _RenderSnowfallAnchor(this._field);

  final _SnowField _field;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _field.anchor = this;
  }

  @override
  void detach() {
    if (identical(_field.anchor, this)) _field.anchor = null;
    super.detach();
  }
}

class _SnowLayer extends LeafRenderObjectWidget {
  const _SnowLayer({
    required this.field,
    required this.color,
    required this.opacity,
  });

  final _SnowField field;
  final Color color;
  final double opacity;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSnowLayer(field: field, color: color, opacity: opacity);

  @override
  void updateRenderObject(BuildContext context, _RenderSnowLayer renderObject) {
    renderObject
      ..field = field
      ..color = color
      ..opacity = opacity;
  }
}

class _RenderSnowLayer extends RenderBox {
  _RenderSnowLayer({
    required this._field,
    required this._color,
    required this._opacity,
  });

  _SnowField _field;
  set field(_SnowField value) {
    if (identical(_field, value)) return;
    if (attached) {
      _field.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _field = value;
    markNeedsPaint();
  }

  Color _color;
  set color(Color value) {
    if (_color == value) return;
    _color = value;
    markNeedsPaint();
  }

  double _opacity;
  set opacity(double value) {
    if (_opacity == value) return;
    _opacity = value;
    markNeedsPaint();
  }

  // 매 프레임 이 레이어만 다시 그리고 아래 식단 화면은 다시 그리지 않는다.
  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  // hitTestSelf 기본값(false)과 자식 없음으로 터치는 아래 위젯에 그대로 전달된다.

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _field.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _field.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final anchor = _field.anchor;
    if (!_field.active ||
        anchor == null ||
        !anchor.attached ||
        !anchor.hasSize) {
      return;
    }
    // 레이어가 장면 안 어디에 있든 같은 장면 좌표로 그려야 앞뒤 눈송이가 겹친다.
    final origin = localToGlobal(Offset.zero, ancestor: anchor);
    _field.paint(
      context.canvas,
      layerRect: origin & size,
      canvasShift: offset - origin,
      color: _color,
      opacity: _opacity,
    );
  }
}
