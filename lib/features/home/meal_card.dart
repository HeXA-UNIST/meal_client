import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, visibleForTesting;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'package:meal_client/domain/meal.dart';
import 'package:meal_client/features/settings/allergy/allergy_settings.dart';
import 'package:meal_client/l10n/app_localizations.dart';

// Pretendard w700에서 가장 넓은 숫자('0')와 실사용 최대 자릿수 기준 최악의 경우 문자열.
// 실제 라벨 대신 이걸 측정해야 카드마다 내용이 달라도 항상 같은 축소 배율이 나온다.
const _worstCaseTimeLabel = '06:00 - 08:00';
// Pretendard w600, w500에서는 '4'가 가장 넓음
const _worstCaseKcalText = '1444 kcal';
// cardWidth는 TableCell 전체 폭이므로 Card 바깥 margin과 하단 메타데이터 영역의
// 좌우 padding을 제외해야 Row가 실제로 사용할 수 있는 폭을 얻을 수 있다.
const _cardMargin = 8.0;
const _copyButtonSize = Size(29, 32);
const _metadataHorizontalPadding = 16.0;
// 아래 세 값은 폭 측정과 실제 렌더링에서 반드시 같은 값을 써야 한다. 한쪽만
// 바꾸면 계산상으로는 들어맞아도 실제 Row가 넘치거나 필요 이상으로 작아진다.
const _metadataIconSize = 13.0;
const _metadataIconGap = 3.0;
const _metadataKcalGap = 3.0;
const _allergenIconGap = 4.0;
const _allergenTooltipEdgeGap = 10.0;
const _allergenTooltipHorizontalOffset = 8.5;

// 기본 Tooltip은 대상 위젯의 중앙을 기준으로 삼기 때문에,
// - 세로: 대상 높이의 절반을 더해 줄 수와 무관하게 경계 기준 10dp를 유지한다.
// - 가로: 앞쪽 아이콘+간격 및 인라인 칼로리 행 여백을 보정해 메뉴 글자 영역 중앙에 맞춘다.
Offset _allergenTooltipPosition(
  TooltipPositionContext context, {
  double horizontalOffset = 0.0,
}) {
  return positionDependentBox(
    size: context.overlaySize,
    childSize: context.tooltipSize,
    target: context.target.translate(horizontalOffset, 0),
    verticalOffset: context.targetSize.height / 2 + _allergenTooltipEdgeGap,
    preferBelow: context.preferBelow,
  );
}

Color _metadataColor(ThemeData theme) {
  // APCA: 라이트 #5E6B61/#FAFAFA = Lc 75.00,
  // 다크 #CCCCCC/#121212 = Lc -75.10.
  return theme.brightness == Brightness.light
      ? const Color(0xFF5E6B61)
      : const Color(0xFFCCCCCC);
}

Color _activeOperatingTimeColor(ThemeData theme) {
  // 브랜드 hue를 유지하고 OKLCH lightness를 조절했다.
  // APCA: 라이트 #147549/#FAFAFA = Lc 75.19,
  // 다크 #3BE696/#121212 = Lc -75.05.
  return theme.brightness == Brightness.light
      ? const Color(0xFF147549)
      : const Color(0xFF3BE696);
}

Color _sectionTitleColor(ThemeData theme) {
  // 메타데이터보다 초록 기운만 살짝 높이고 작은 제목에 필요한 대비는 유지한다.
  // APCA: 라이트 #506D59/#FAFAFA = Lc 75.58,
  // 다크 #BBD4BE/#121212 = Lc -76.00.
  return theme.brightness == Brightness.light
      ? const Color(0xFF506D59)
      : const Color(0xFFBBD4BE);
}

Color _allergenWarningColor(ThemeData theme) => theme.colorScheme.error;

enum _AllergenMarkKind { warning, unknown }

typedef _AllergenMark = ({_AllergenMarkKind kind, String detail});

// 선택한 알레르기가 없거나 휴무 문구이면 표시하지 않는다.
_AllergenMark? _allergenMarkFor(
  MealMenuItem item, {
  required bool isClosed,
  required Set<int> selected,
  required AppLocalizations l10n,
}) {
  if (isClosed || selected.isEmpty) return null;
  final allergens = item.allergens;
  if (allergens == null) {
    return (
      kind: _AllergenMarkKind.unknown,
      detail: l10n.allergenInfoUnavailable,
    );
  }
  final matched = allergens.intersection(selected);
  if (matched.isEmpty) return null;
  final names = allergenNames(l10n, matched, short: true);
  return (
    kind: _AllergenMarkKind.warning,
    detail: item.isSectionAllergens
        ? l10n.allergenSectionWarningLabel(names)
        : l10n.allergenWarningLabel(names),
  );
}

// MaterialIcons 글리프의 베이스라인은 Pretendard 한글 시각적 중심보다 높아
// 단순 텍스트 글리프로 넣으면 위쪽으로 어긋난다. WidgetSpan의 middle 정렬을
// 사용하고, _MenuWithKcal의 TextPainter에는 같은 PlaceholderDimensions를 넘긴다.
// 기본 메뉴 스타일은 바깥 Text.rich / TextPainter가 소유하도록 루트에는
// 스타일을 두지 않는다. 자식에 w500 등이 들어가면 boldText 설정이 덮인다.
TextSpan _menuSpan(
  String text,
  _AllergenMark? mark,
  ThemeData theme, {
  required double iconSize,
  required double iconGap,
}) {
  if (mark == null) return TextSpan(text: text);
  final isWarning = mark.kind == _AllergenMarkKind.warning;
  final icon = isWarning ? Icons.warning_amber_rounded : Icons.help_outline;
  final iconColor = isWarning
      ? _allergenWarningColor(theme)
      : theme.colorScheme.onSurfaceVariant;
  return TextSpan(
    children: [
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Padding(
          padding: EdgeInsetsDirectional.only(end: iconGap),
          child: Icon(
            icon,
            size: iconSize,
            color: iconColor,
            applyTextScaling: false,
          ),
        ),
      ),
      // 아이콘과 메뉴 첫 단어가 다른 줄로 갈라지지 않게 줄바꿈 방지 문자(WJ)를 둔다.
      TextSpan(
        text: '\u2060$text',
        style: isWarning
            ? TextStyle(color: _allergenWarningColor(theme))
            : null,
      ),
    ],
  );
}

// 시스템 글자 크기 설정까지 반영한 실제 렌더링 폭을 얻는다. 고정된 글자 수나
// fontSize만으로 추정하면 접근성 글자 크기에서 계산값과 화면 폭이 달라질 수 있다.
// Text가 적용하는 접근성 설정을 측정에도 동일하게 반영한다.
TextStyle _effectiveTextStyle(BuildContext context, TextStyle style) {
  return DefaultTextStyle.of(context).style
      .merge(style)
      .copyWith(
        fontWeight: MediaQuery.boldTextOf(context) ? FontWeight.bold : null,
        height: MediaQuery.maybeLineHeightScaleFactorOverrideOf(context),
        letterSpacing: MediaQuery.maybeLetterSpacingOverrideOf(context),
        wordSpacing: MediaQuery.maybeWordSpacingOverrideOf(context),
      );
}

typedef _MetadataWidthKey = (
  TextStyle operatingTimeStyle,
  TextStyle kcalStyle,
  TextDirection textDirection,
  Locale locale,
  TextScaler textScaler,
);

// 화면의 모든 식단 페이지가 같은 worst-case 문자열 폭을 공유하므로,
// 스타일·접근성 설정별 측정 결과를 재사용해 TextPainter.layout 반복을 줄인다.
final _metadataNaturalWidthCache = <_MetadataWidthKey, double>{};
const _maxMetadataWidthCacheEntries = 16;
bool _metadataWidthCacheFontListenerRegistered = false;

@visibleForTesting
int get mealCardMetadataWidthCacheLengthForTest =>
    _metadataNaturalWidthCache.length;

@visibleForTesting
void clearMealCardMetadataWidthCacheForTest() {
  _metadataNaturalWidthCache.clear();
}

void _clearMetadataNaturalWidthCache() {
  _metadataNaturalWidthCache.clear();
}

void _ensureMetadataWidthCacheFontListener() {
  if (_metadataWidthCacheFontListenerRegistered) return;
  _metadataWidthCacheFontListenerRegistered = true;
  // OS 폰트 변경이나 동적 폰트 로드 후에는 기존 측정 폭이 달라질 수 있으므로 캐시를 비운다.
  PaintingBinding.instance.systemFonts.addListener(
    _clearMetadataNaturalWidthCache,
  );
}

double _measureEffectiveTextWidth({
  required String text,
  required TextStyle style,
  required TextDirection textDirection,
  required Locale locale,
  required TextScaler textScaler,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: textDirection,
    locale: locale,
    textScaler: textScaler,
  );
  try {
    painter.layout();
    return painter.width;
  } finally {
    painter.dispose();
  }
}

TextStyle _operatingTimeTextStyle(ThemeData theme, Color color) {
  return theme.textTheme.labelMedium!.copyWith(
    color: color,
    fontSize: 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
    height: 1,
  );
}

TextStyle _kcalTextStyle(ThemeData theme) {
  // 칼로리는 메뉴 본문보다 낮은 위계의 보조 정보이므로, 운영시간 라벨의 기본
  // 색상과 동일한 metadataColor를 사용해 낮은 강조로 표시한다.
  return theme.textTheme.labelMedium!.copyWith(
    color: _metadataColor(theme),
    fontSize: 11,
    letterSpacing: 0,
    height: 1,
  );
}

double _calculateMetadataScale(
  BuildContext context, {
  required double availableWidth,
}) {
  final theme = Theme.of(context);
  final operatingTimeStyle = _effectiveTextStyle(
    context,
    _operatingTimeTextStyle(theme, _metadataColor(theme)),
  );
  final kcalStyle = _effectiveTextStyle(context, _kcalTextStyle(theme));
  final textDirection = Directionality.of(context);
  final locale = Localizations.localeOf(context);
  final textScaler = MediaQuery.textScalerOf(context);
  final key = (
    operatingTimeStyle,
    kcalStyle,
    textDirection,
    locale,
    textScaler,
  );
  // 실제 카드에 운영시간이나 kcal가 없더라도 둘 다 있는 최악의 경우를 기준으로
  // 계산한다. 그래야 데이터 유무에 따라 카드마다 글자 크기가 달라지지 않는다.
  // 색상은 글자 폭에 영향을 주지 않으므로 운영 중이 아닌 기본 색상을 사용한다.
  _ensureMetadataWidthCacheFontListener();
  var naturalWidth = _metadataNaturalWidthCache[key];
  if (naturalWidth == null) {
    naturalWidth =
        _metadataIconSize +
        _metadataIconGap +
        _measureEffectiveTextWidth(
          text: _worstCaseTimeLabel,
          style: operatingTimeStyle,
          textDirection: textDirection,
          locale: locale,
          textScaler: textScaler,
        ) +
        _metadataKcalGap +
        _measureEffectiveTextWidth(
          text: _worstCaseKcalText,
          style: kcalStyle,
          textDirection: textDirection,
          locale: locale,
          textScaler: textScaler,
        );
    if (_metadataNaturalWidthCache.length >= _maxMetadataWidthCacheEntries) {
      _metadataNaturalWidthCache.remove(_metadataNaturalWidthCache.keys.first);
    }
    _metadataNaturalWidthCache[key] = naturalWidth;
  }
  return availableWidth >= naturalWidth ? 1.0 : availableWidth / naturalWidth;
}

/// 동일한 폭의 식단 카드들이 공유할 운영시간/칼로리 표시 배율을 계산한다.
///
/// [cardWidth]에는 카드의 외부 margin까지 포함되어 있다. 따라서 실제
/// [horizontalMargin]과 하단 영역의 좌우 padding을 뺀 가용 폭으로 worst-case
/// 조합을 측정한다. 결과는 원래 크기보다 확대되지 않도록 최대 1.0이며, 화면
/// 폭이나 시스템 글자 크기가 바뀌어 상위 위젯이 다시 빌드되면 함께 다시 계산된다.
double calculateMealCardMetadataScale(
  BuildContext context, {
  required double cardWidth,
  double horizontalMargin = 2 * _cardMargin,
}) {
  final availableWidth =
      cardWidth - horizontalMargin - 2 * _metadataHorizontalPadding;
  return _calculateMetadataScale(
    context,
    availableWidth: availableWidth.clamp(0.0, double.infinity),
  );
}

/// 같은 레이아웃에 놓인 모든 식단 카드에 공통 메타데이터 배율을 제공한다.
///
/// 개별 [MealCard]에 값을 반복 전달하지 않고 Table 전체를 감싸는 이유는 카드가
/// 생성되는 위치와 실제 레이아웃 위치를 분리하면서도 모든 카드가 정확히 같은
/// 배율에 의존하게 하기 위해서다. 화면 폭 변경으로 [scale]이 달라질 때만 이를
/// 구독한 카드의 메타데이터 영역이 새 값으로 다시 빌드된다.
class MealCardMetadataScaleScope extends InheritedWidget {
  const MealCardMetadataScaleScope({
    super.key,
    required this.scale,
    required super.child,
  });

  final double scale;

  static double? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<MealCardMetadataScaleScope>()
        ?.scale;
  }

  @override
  bool updateShouldNotify(MealCardMetadataScaleScope oldWidget) {
    return scale != oldWidget.scale;
  }
}

// 메뉴는 전체 폭을 사용하고, 칼로리는 마지막 시각적 줄의 남는 공간에 배치한다.
class _MenuWithKcal extends StatelessWidget {
  const _MenuWithKcal({
    required this.menuSpan,
    required this.semanticsMenuLabel,
    required this.kcal,
    required this.menuStyle,
    required this.kcalStyle,
    this.placeholderDimensions,
    this.tooltipMessage,
    this.tooltipHorizontalOffset = 0.0,
  });

  final InlineSpan menuSpan;
  final String semanticsMenuLabel;
  final String kcal;
  final TextStyle menuStyle;
  final TextStyle kcalStyle;
  final List<PlaceholderDimensions>? placeholderDimensions;
  final String? tooltipMessage;
  final double tooltipHorizontalOffset;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final scale =
            MealCardMetadataScaleScope.maybeOf(context) ??
            _calculateMetadataScale(context, availableWidth: width);
        final defaults = DefaultTextStyle.of(context);
        final effectiveMenuStyle = _effectiveTextStyle(context, menuStyle);
        final effectiveKcalStyle = _effectiveTextStyle(
          context,
          kcalStyle.copyWith(fontSize: kcalStyle.fontSize! * scale),
        );
        final direction = Directionality.of(context);
        final locale = Localizations.localeOf(context);
        final textScaler = MediaQuery.textScalerOf(context);
        final heightBehavior =
            defaults.textHeightBehavior ??
            DefaultTextHeightBehavior.maybeOf(context);
        final menuText = Text.rich(
          menuSpan,
          style: effectiveMenuStyle,
          textAlign: TextAlign.start,
          textWidthBasis: TextWidthBasis.parent,
          textHeightBehavior: heightBehavior,
        );
        final kcalText = Text(
          kcal,
          style: effectiveKcalStyle,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.start,
          textWidthBasis: TextWidthBasis.parent,
          textHeightBehavior: heightBehavior,
        );
        final nextLine = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            menuText,
            Align(alignment: Alignment.centerRight, child: kcalText),
          ],
        );
        Widget content = nextLine;
        double? menuMaxLineWidth;
        if (width.isFinite && width > 0) {
          final menuPainter = TextPainter(
            text: TextSpan(style: effectiveMenuStyle, children: [menuSpan]),
            textDirection: direction,
            locale: locale,
            textScaler: textScaler,
            textHeightBehavior: heightBehavior,
          );
          final kcalPainter = TextPainter(
            text: TextSpan(text: kcal, style: effectiveKcalStyle),
            textDirection: direction,
            locale: locale,
            textScaler: textScaler,
            maxLines: 1,
            textHeightBehavior: heightBehavior,
          );
          try {
            if (placeholderDimensions != null) {
              menuPainter.setPlaceholderDimensions(placeholderDimensions);
            }
            menuPainter.layout(minWidth: width, maxWidth: width);
            kcalPainter.layout();
            final lines = menuPainter.computeLineMetrics();
            final kcalLines = kcalPainter.computeLineMetrics();
            if (lines.isNotEmpty) {
              var maxLineWidth = 0.0;
              for (final line in lines) {
                if (line.width > maxLineWidth) {
                  maxLineWidth = line.width;
                }
              }
              menuMaxLineWidth = maxLineWidth;
            }
            if (lines.isNotEmpty && kcalLines.isNotEmpty) {
              final lastLine = lines.last;
              final kcalTop = lastLine.baseline - kcalLines.single.baseline;
              // 기존 8dp 간격을 유지하고, 공간이 부족하면 다음 줄로 보낸다.
              final fits =
                  lastLine.left + lastLine.width + 8 + kcalPainter.width <=
                  width;
              if (fits && kcalTop >= 0) {
                final kcalBottom = kcalTop + kcalPainter.height;
                content = SizedBox(
                  width: width,
                  height: kcalBottom > menuPainter.height
                      ? kcalBottom
                      : menuPainter.height,
                  child: Stack(
                    children: [
                      Positioned(left: 0, right: 0, top: 0, child: menuText),
                      Positioned(right: 0, top: kcalTop, child: kcalText),
                    ],
                  ),
                );
              }
            }
          } finally {
            menuPainter.dispose();
            kcalPainter.dispose();
          }
        }
        // 배치 분기와 무관하게 메뉴 다음에 칼로리를 한 번만 읽도록 한다.
        Widget result = Semantics(
          container: true,
          label: '$semanticsMenuLabel, $kcal',
          child: ExcludeSemantics(child: content),
        );
        if (tooltipMessage != null) {
          // 전체 폭(width)의 중앙 기준을 실제 메뉴 최대 줄 폭 중앙 + 아이콘 보정치로 옮긴다.
          final effectiveHorizontalOffset = menuMaxLineWidth == null
              ? 0.0
              : (menuMaxLineWidth / 2 + tooltipHorizontalOffset) - width / 2;
          result = Tooltip(
            message: tooltipMessage,
            preferBelow: false,
            positionDelegate: (context) => _allergenTooltipPosition(
              context,
              horizontalOffset: effectiveHorizontalOffset,
            ),
            triggerMode: TooltipTriggerMode.tap,
            excludeFromSemantics: true,
            child: result,
          );
        }
        return result;
      },
    );
  }
}

// 기본 InkWell은 onLongPress만 넘겨도 손을 대는 즉시(터치 다운) 스플래시가 시작된다.
// 카드 공유는 롱프레스가 실제로 인식된 순간에만 잉크 이펙트가 보이길 원하므로,
// Material의 잉크 컨트롤러에 스플래시를 직접 추가하고 인식 즉시 확정하는 방식으로 구현한다.
// 공유 요청은 OS 팝업 준비를 최대한 빨리 시작하도록 먼저 호출하고, 햅틱은 ink가
// 최초로 그려진 프레임 직후 실행해 시각·촉각 피드백이 함께 느껴지도록 한다.
class _LongPressSplash extends StatefulWidget {
  const _LongPressSplash({required this.onLongPress, required this.child});

  final ValueChanged<Rect>? onLongPress;
  final Widget child;

  @override
  State<_LongPressSplash> createState() => _LongPressSplashState();
}

class _LongPressSplashState extends State<_LongPressSplash> {
  final _splashes = <InteractiveInkFeature>{};

  void _handleLongPressStart(LongPressStartDetails details) {
    // 공유 시트는 플랫폼에서 준비하는 시간이 필요하므로 다른 피드백보다 먼저
    // 요청한다. 이 콜백은 Future를 기다리지 않아 이후 ink 생성은 즉시 이어진다.
    final referenceBox = context.findRenderObject()! as RenderBox;
    widget.onLongPress!(
      referenceBox.localToGlobal(Offset.zero) & referenceBox.size,
    );

    final theme = Theme.of(context);
    late final InteractiveInkFeature splash;
    splash = theme.splashFactory.create(
      controller: Material.of(context),
      referenceBox: referenceBox,
      position: details.localPosition,
      color: theme.splashColor,
      textDirection: Directionality.of(context),
      containedInkWell: true,
      rectCallback: () => Offset.zero & referenceBox.size,
      onRemoved: () => _splashes.remove(splash),
    );
    _splashes.add(splash);
    // 공유 창이 포인터 종료 이벤트를 가져가도 효과가 스스로 사라지도록 한다.
    splash.confirm();

    // ink feature가 등록된 프레임의 페인팅이 끝난 뒤 햅틱을 요청한다. 공유 요청은
    // 이미 시작된 상태이므로 OS 팝업 표시를 인위적으로 늦추지는 않는다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        HapticFeedback.lightImpact();
      }
    });
  }

  @override
  void deactivate() {
    // dispose의 onRemoved가 목록을 변경하므로 복사본을 순회한다.
    for (final splash in _splashes.toList()) {
      splash.dispose();
    }
    _splashes.clear();
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) {
    final onLongPress = widget.onLongPress;
    return GestureDetector(
      // deferToChild(기본값)로는 Column 내부의 빈 여백·패딩 영역이 히트 테스트를
      // 통과하지 못해 롱프레스 자체가 인식되지 않는다. InkWell도 내부적으로
      // opaque를 사용하므로 카드 전체 영역에서 반응하도록 맞춘다.
      behavior: HitTestBehavior.opaque,
      // 스크린 리더 공유는 카드 헤더의 CustomSemanticsAction으로만 노출해
      // 중복 longPress 액션 생성과 상위 explicitChildNodes 전파 차단을 막는다.
      excludeFromSemantics: true,
      onLongPressStart: onLongPress == null ? null : _handleLongPressStart,
      child: widget.child,
    );
  }
}

class MealCard extends StatelessWidget {
  const MealCard({
    super.key,
    required this.title,
    required this.meal,
    this.selectedAllergens = const <int>{},
    this.operatingTimeLabel,
    this.isOperating = false,
    this.onLongPress,
    this.copyText,
    this.margin = const EdgeInsets.all(_cardMargin),
  });

  final String title;
  final Meal meal;
  final Set<int> selectedAllergens;
  final String? operatingTimeLabel;
  final bool isOperating;
  final ValueChanged<Rect>? onLongPress;
  final String Function()? copyText;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final languageCode = Localizations.localeOf(context).languageCode;

    // primaryContainer의 HSL 변환을 한 번만 수행하여 중복 계산 방지
    final primaryHsl = HSLColor.fromColor(theme.colorScheme.primaryContainer);
    final isLight = theme.brightness == Brightness.light;
    final metadataColor = _metadataColor(theme);
    // 다크 메뉴 본문: #F5F5F5/#121212 = APCA Lc -100.72.
    final menuTextStyle = theme.textTheme.bodyMedium!.copyWith(
      color: isLight ? null : const Color(0xFFF5F5F5),
      height: 1.135,
    );
    final menuLineGap = (menuTextStyle.fontSize ?? 14.0) * 0.72;
    // 제목이 실제로 있는 첫 섹션에서만 만들고 이후 섹션은 같은 스타일을 재사용한다.
    late final sectionTitleStyle = theme.textTheme.labelSmall!.copyWith(
      fontSize: 10.5,
      color: _sectionTitleColor(theme),
      fontWeight: FontWeight.w600,
      height: 1.1,
    );
    final operatingTimeColor = isOperating
        ? _activeOperatingTimeColor(theme)
        : metadataColor;
    final operatingTimeStyle = _operatingTimeTextStyle(
      theme,
      operatingTimeColor,
    );
    final kcalStyle = _kcalTextStyle(theme);
    final lastSectionKcal = meal.sections.last.kcal;
    final kcalText = lastSectionKcal == null ? null : "$lastSectionKcal kcal";
    final allergenIconSize = menuTextStyle.fontSize ?? 14.0;
    final allergenScale = allergenIconSize == 0
        ? 0.0
        : MediaQuery.textScalerOf(context).scale(allergenIconSize) /
              allergenIconSize;
    final allergenLeadingWidth =
        (allergenIconSize + _allergenIconGap) * allergenScale;
    final tooltipHorizontalOffset =
        _allergenTooltipHorizontalOffset * allergenScale;
    // WidgetSpan.extractFromInlineSpan은 자식 위젯을 fontSize 기준 배율로
    // 자동 확대하므로 자식에는 미스케일 크기를, TextPainter에는 스케일된 크기를 넘긴다.
    late final allergenPlaceholderDimensions = [
      PlaceholderDimensions(
        size: Size(allergenLeadingWidth, allergenIconSize * allergenScale),
        alignment: PlaceholderAlignment.middle,
      ),
    ];

    final menuWidgets = <Widget>[];
    for (
      var sectionIndex = 0;
      sectionIndex < meal.sections.length;
      sectionIndex++
    ) {
      final section = meal.sections[sectionIndex];
      if (sectionIndex > 0) {
        menuWidgets.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Divider(
              height: 1,
              thickness: 1,
              color: theme.colorScheme.outlineVariant,
            ),
          ),
        );
      }

      final sectionTitle = section.titleFor(
        languageCode,
        convenienceLabel: l10n.menuSectionConvenience,
        specialLabel: l10n.menuSectionSpecial,
      );
      if (sectionTitle != null) {
        menuWidgets.add(
          Padding(
            padding: EdgeInsets.fromLTRB(16, sectionIndex == 0 ? 8 : 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(sectionTitle, style: sectionTitleStyle),
            ),
          ),
        );
      } else if (sectionIndex == 0) {
        menuWidgets.add(const SizedBox(height: 8));
      }

      // 마지막 섹션의 칼로리는 카드 하단에 표시하므로 인라인 대상에서 제외한다.
      final isLastSection = sectionIndex == meal.sections.length - 1;
      final inlineKcalText = isLastSection || section.kcal == null
          ? null
          : "${section.kcal} kcal";

      for (var menuIndex = 0; menuIndex < section.menu.length; menuIndex++) {
        // Flutter Text는 자동 줄 바꿈과 강제 줄 바꿈의 줄 간격(height)을
        // 구분하지 않아서, 메뉴 항목 간 여백은 SizedBox로 분리해 넣는다.
        if (menuIndex > 0) {
          menuWidgets.add(SizedBox(height: menuLineGap));
        }
        final menuItem = section.menu[menuIndex];
        final menuLabel = menuItem.textFor(languageCode);
        final mark = _allergenMarkFor(
          menuItem,
          isClosed: meal.isClosed,
          selected: selectedAllergens,
          l10n: l10n,
        );
        final menuSpan = _menuSpan(
          menuLabel,
          mark,
          theme,
          iconSize: allergenIconSize,
          iconGap: _allergenIconGap,
        );
        final semanticsMenuLabel = mark == null
            ? menuLabel
            : '$menuLabel, ${mark.detail}';
        final isInlineKcalRow =
            menuIndex == section.menu.length - 1 && inlineKcalText != null;
        Widget rowContent;
        if (isInlineKcalRow) {
          rowContent = _MenuWithKcal(
            menuSpan: menuSpan,
            semanticsMenuLabel: semanticsMenuLabel,
            kcal: inlineKcalText,
            menuStyle: menuTextStyle,
            kcalStyle: kcalStyle,
            placeholderDimensions: mark == null
                ? null
                : allergenPlaceholderDimensions,
            tooltipMessage: mark?.detail,
            tooltipHorizontalOffset: tooltipHorizontalOffset,
          );
        } else {
          rowContent = Text.rich(menuSpan, style: menuTextStyle);
          if (mark != null) {
            rowContent = Semantics(
              container: true,
              label: semanticsMenuLabel,
              child: ExcludeSemantics(child: rowContent),
            );
          }
        }
        Widget row = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: rowContent,
        );
        if (!isInlineKcalRow && mark != null) {
          row = Tooltip(
            message: mark.detail,
            preferBelow: false,
            positionDelegate: (context) => _allergenTooltipPosition(
              context,
              horizontalOffset: tooltipHorizontalOffset,
            ),
            triggerMode: TooltipTriggerMode.tap,
            excludeFromSemantics: true,
            child: row,
          );
        }
        menuWidgets.add(row);
      }
    }

    final scopedScale = MealCardMetadataScaleScope.maybeOf(context);
    Widget buildMetadataRow(double scale) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: operatingTimeLabel == null
                ? const SizedBox()
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Icon(
                        // 운영 여부를 색상뿐 아니라 아이콘 모양으로도
                        // 구분해 색각 이상 사용자도 상태를 알 수 있게 한다.
                        isOperating ? Icons.restaurant : Icons.access_time,
                        size: _metadataIconSize * scale,
                        color: operatingTimeColor,
                      ),
                      SizedBox(width: _metadataIconGap * scale),
                      Flexible(
                        child: Semantics(
                          container: true,
                          child: Text(
                            operatingTimeLabel!,
                            semanticsLabel:
                                '$operatingTimeLabel, ${isOperating ? l10n.cafeteriaOperating : l10n.cafeteriaNotOperating}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: operatingTimeStyle.copyWith(
                              fontSize: operatingTimeStyle.fontSize! * scale,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          if (kcalText != null) SizedBox(width: _metadataKcalGap * scale),
          if (kcalText != null)
            Text(
              kcalText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: kcalStyle.copyWith(fontSize: kcalStyle.fontSize! * scale),
            ),
        ],
      );
    }

    final shareOnLongPress = copyText == null ? onLongPress : null;
    // Card.filled의 컨테이너 경계는 유지해 2열 Table에서 좌우 카드가
    // 행 단위로 지그재그 탐색되지 않게 하고, explicitChildNodes로 일반 메뉴·
    // 섹션 제목·하단 칼로리가 부모 Card에 병합돼 헤더보다 먼저 읽히지 않게 한다.
    final cardContent = Semantics(
      explicitChildNodes: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ColoredBox 대신 Ink를 사용: ColoredBox는 일반 자식으로 그려져
          // Material의 잉크 스플래시보다 항상 위에 칠해지므로 타이틀 바
          // 영역에서 롱프레스 효과가 가려진다. Ink는 배경을 Material의
          // 잉크 피처로 등록해 스플래시와 같은 레이어에서 그려지게 한다.
          // 참고: 웹처럼 onLongPress == null이라 스플래시가 없는 경로는
          // ColoredBox로 분기하면 InkDecoration 등록·변환 비용을 줄일 수 있다.
          Builder(
            builder: (headerContext) {
              // 헤더 바 전체를 탐색·공유 기준 영역으로 삼고, 카드 전체를 병합하지
              // 않아 개별 메뉴와 알레르기 툴팁 탐색을 유지한 채 공유 액션을 노출한다.
              return Semantics(
                container: true,
                header: true,
                customSemanticsActions: shareOnLongPress == null
                    ? null
                    : {
                        CustomSemanticsAction(label: l10n.shareMenu): () {
                          if (!headerContext.mounted) return;
                          final renderObject = headerContext.findRenderObject();
                          if (renderObject is RenderBox &&
                              renderObject.attached &&
                              renderObject.hasSize) {
                            shareOnLongPress(
                              renderObject.localToGlobal(Offset.zero) &
                                  renderObject.size,
                            );
                          }
                        },
                      },
                child: Ink(
                  color: primaryHsl
                      .withSaturation(0.5)
                      .withLightness(isLight ? 0.94 : 0.06)
                      .toColor(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 16,
                    ),
                    child: Center(
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleSmall!.copyWith(
                          // #006B42 = oklch(0.465091 0.107810 158.53).
                          // sRGB 최대 채도에 가깝고 #E8F7F2에서 APCA Lc 75.26이다.
                          color: isLight
                              ? const Color(0xFF006B42)
                              : primaryHsl
                                    .withSaturation(0.8)
                                    .withLightness(0.7)
                                    .toColor(),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          ...menuWidgets,
          const SizedBox(height: 8),
          Flexible(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: _metadataHorizontalPadding,
                  vertical: 4,
                ),
                // 일반 식단 화면에서는 상위 Table이 모든 카드에 같은 배율을
                // 제공하므로 LayoutBuilder 없이 바로 배치해 Table의 2패스
                // intrinsicHeight 레이아웃 중 중복 빌드를 피한다.
                // 단독으로 사용할 때만 현재 카드의 가용 폭으로 계산한다.
                child: scopedScale != null
                    ? buildMetadataRow(scopedScale)
                    : LayoutBuilder(
                        builder: (context, constraints) => buildMetadataRow(
                          _calculateMetadataScale(
                            context,
                            availableWidth: constraints.maxWidth,
                          ),
                        ),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );

    return Card.filled(
      color: theme.colorScheme.surfaceContainer,
      margin: margin,
      shape: defaultTargetPlatform == TargetPlatform.iOS
          ? RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(24))
          : RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      elevation: 1,
      shadowColor: theme.colorScheme.shadow.withValues(alpha: 0.16667),
      surfaceTintColor: Colors.transparent,
      child: switch (copyText) {
        final getText? => _CopyableMealContent(
          getText: getText,
          child: cardContent,
        ),
        null when shareOnLongPress != null => _LongPressSplash(
          onLongPress: shareOnLongPress,
          child: cardContent,
        ),
        _ => cardContent,
      },
    );
  }
}

class _CopyableMealContent extends StatefulWidget {
  const _CopyableMealContent({required this.getText, required this.child});

  final String Function() getText;
  final Widget child;

  @override
  State<_CopyableMealContent> createState() => _CopyableMealContentState();
}

class _CopyableMealContentState extends State<_CopyableMealContent> {
  bool _hovered = false;
  bool _focused = false;
  bool _copied = false;
  Timer? _reset;

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.getText()));
    } on PlatformException {
      if (!mounted) return;
      _reset?.cancel();
      setState(() => _copied = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.mealCopyFailed)),
      );
      return;
    }
    if (!mounted) return;
    setState(() => _copied = true);
    _reset?.cancel();
    _reset = Timer(
      const Duration(milliseconds: 1500),
      () => setState(() => _copied = false),
    );
  }

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final visible = _hovered || _focused;
    final transitionDuration =
        MediaQuery.disableAnimationsOf(context) ||
            MediaQuery.reduceMotionOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 120);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          Positioned(
            top: 2,
            right: 0,
            width: _copyButtonSize.width,
            height: _copyButtonSize.height,
            child: Focus(
              canRequestFocus: false,
              onFocusChange: (focused) => setState(() => _focused = focused),
              child: IgnorePointer(
                ignoring: !visible,
                child: AnimatedOpacity(
                  duration: transitionDuration,
                  curve: Curves.easeOut,
                  opacity: visible ? 0.75 : 0,
                  child: IconButton(
                    tooltip: _copied
                        ? AppLocalizations.of(context)!.mealCopied
                        : AppLocalizations.of(context)!.copyMenu,
                    style: IconButton.styleFrom(
                      minimumSize: _copyButtonSize,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: EdgeInsets.zero,
                      alignment: Alignment.center,
                      hoverColor: Colors.transparent,
                      foregroundColor: colors.onSurfaceVariant,
                    ),
                    iconSize: 13.5,
                    icon: AnimatedSwitcher(
                      duration: transitionDuration,
                      child: Icon(
                        _copied ? Icons.check : Icons.content_copy,
                        key: ValueKey(_copied),
                        shadows: [
                          for (final offset in const [
                            Offset(-0.2, 0),
                            Offset(0.2, 0),
                            Offset(0, -0.2),
                            Offset(0, 0.2),
                          ])
                            Shadow(
                              color: colors.onSurfaceVariant,
                              offset: offset,
                            ),
                        ],
                      ),
                    ),
                    onPressed: _copy,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
