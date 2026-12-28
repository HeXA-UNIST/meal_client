import 'dart:async' show unawaited;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'package:meal_client/domain/meal.dart';
import 'package:meal_client/features/notification/meal_notification_period.dart';
import 'package:meal_client/features/settings/notification/notification_settings.dart';
import 'package:meal_client/features/widget/widget_service.dart';

import 'telemetry.dart';

const _maxGa4UserPropertyValueLength = 36;

enum UiClickTarget {
  dayTab('day_tab'),
  mealSwitch('meal_switch'),
  nextWeek('next_week'),
  operationHours('operation_hours'),
  settings('settings'),
  notificationSettings('notification_settings');

  const UiClickTarget(this.code);
  final String code;
}

enum AnalyticsScreen {
  home('home'),
  nextWeek('next_week'),
  settings('settings');

  const AnalyticsScreen(this.code);
  final String code;
}

// 정해진 항목 코드만 보내고, 전송 실패가 화면 동작에 영향을 주지 않게 한다.
void logUiClick(
  UiClickTarget target, {
  required AnalyticsScreen screen,
  DayOfWeek? dayOfWeek,
  MealOfDay? mealOfDay,
}) {
  unawaited(
    recordUiClick(
      target,
      screen: screen,
      dayOfWeek: dayOfWeek,
      mealOfDay: mealOfDay,
    ),
  );
}

@visibleForTesting
Future<void> recordUiClick(
  UiClickTarget target, {
  required AnalyticsScreen screen,
  DayOfWeek? dayOfWeek,
  MealOfDay? mealOfDay,
  bool isWeb = kIsWeb,
  bool isReleaseMode = kReleaseMode,
  bool Function()? hasInitializedApp,
  bool Function()? hasInitializedWebAnalytics,
  Future<bool> Function()? isAnalyticsSupported,
  Future<void> Function(String name, Map<String, Object> parameters)? logEvent,
}) async {
  try {
    // 사용자 거부, 비릴리스 빌드, Firebase 초기화 이전에는 기록하지 않는다.
    if (!isTelemetryCollectionEnabled ||
        !isReleaseMode ||
        !(hasInitializedApp ?? () => Firebase.apps.isNotEmpty)()) {
      return;
    }
    if (isWeb) {
      // Analytics 초기화 전에 logEvent를 호출하면 인스턴스가 지연 생성된다.
      if (!(hasInitializedWebAnalytics ?? () => isWebAnalyticsInitialized)()) {
        return;
      }
      final supported =
          await (isAnalyticsSupported ??
              () => firebaseAnalyticsInstance().isSupported())();
      // 비동기 지원 확인 도중 다른 탭이나 설정 화면에서 수집을 끌 수 있다.
      if (!supported || !isTelemetryCollectionEnabled) return;
    }
    final parameters = <String, Object>{
      'target': target.code,
      'screen': screen.code,
      if (dayOfWeek != null) 'day_of_week': dayOfWeek.name,
      if (mealOfDay != null) 'meal_of_day': mealOfDay.name,
    };
    if (logEvent != null) {
      await logEvent('ui_click', parameters);
    } else {
      await firebaseAnalyticsInstance().logEvent(
        name: 'ui_click',
        parameters: parameters,
      );
    }
  } catch (error, stack) {
    debugPrint('클릭 이벤트를 전송하지 못했습니다: $error');
    debugPrintStack(stackTrace: stack);
  }
}

/// 알림 설정을 GA4 사용자 속성 맵(`notif_enabled`, `notif_periods`, `notif_cafeterias`)으로 변환한다.
Map<String, String> buildNotificationAnalyticsUserProperties(
  NotificationSettings notification,
) {
  if (!notification.enabled) {
    return const {
      'notif_enabled': 'false',
      'notif_periods': 'none',
      'notif_cafeterias': 'none',
    };
  }
  final periods = [
    for (final period in MealNotificationPeriod.values)
      if (notification.isPeriodEnabled(period)) period.name,
  ];
  final cafeterias = [
    if (notification.dormMenuTypes.contains(DormMenuType.korean)) 'dorm_ko',
    if (notification.dormMenuTypes.contains(DormMenuType.halal)) 'dorm_halal',
    if (notification.cafeterias.contains(Cafeteria.student)) 'student',
    if (notification.cafeterias.contains(Cafeteria.faculty)) 'faculty',
  ];
  return {
    'notif_enabled': 'true',
    'notif_periods': _formatBoundedCsv(periods),
    'notif_cafeterias': _formatBoundedCsv(cafeterias),
  };
}

/// 홈 화면 위젯 스냅샷을 GA4 사용자 속성 맵(`has_home_widget`, Android 전용 `android_widget_sizes`)으로 변환한다.
Map<String, String> buildWidgetAnalyticsUserProperties(
  WidgetTelemetrySnapshot snapshot,
) => {
  'has_home_widget': '${snapshot.hasWidget}',
  if (snapshot.androidSizes != null)
    'android_widget_sizes': !snapshot.hasWidget
        ? 'none'
        : snapshot.androidSizes!.isEmpty
        ? 'unknown'
        : _formatBoundedCsv(snapshot.androidSizes!),
};

/// 현재 앱 설정 상태를 GA4 사용자 속성 맵으로 직렬화한다.
/// 알레르기는 건강 정보 노출을 피하기 위해 사용 여부와 개수만 포함한다.
Map<String, String> buildSettingsAnalyticsUserProperties({
  required String themeMode,
  required String languageCode,
  required Set<int> allergyEnabledIds,
  required NotificationSettings notification,
  required bool includeMobileFeatures,
  WidgetTelemetrySnapshot? widgetSnapshot,
}) => {
  'theme_mode': themeMode,
  'app_locale': languageCode,
  'allergy_enabled': '${allergyEnabledIds.isNotEmpty}',
  'allergy_count': '${allergyEnabledIds.length}',
  if (includeMobileFeatures)
    ...buildNotificationAnalyticsUserProperties(notification),
  if (includeMobileFeatures && widgetSnapshot != null)
    ...buildWidgetAnalyticsUserProperties(widgetSnapshot),
};

String _formatBoundedCsv(
  Iterable<String> values, {
  int maxLength = _maxGa4UserPropertyValueLength,
}) {
  final buffer = StringBuffer();
  final seen = <String>{};
  for (final raw in values) {
    final token = raw.trim();
    if (token.isEmpty || !seen.add(token)) continue;
    final nextLength = buffer.isEmpty
        ? token.length
        : buffer.length + 1 + token.length;
    if (nextLength > maxLength) break;
    if (buffer.isNotEmpty) buffer.write(',');
    buffer.write(token);
  }
  return buffer.isEmpty ? 'none' : buffer.toString();
}

typedef AnalyticsUserPropertiesRecorder = Future<void> Function(
  Map<String, String> properties,
);

/// 수집 허용 및 Release 빌드일 때만 GA4 사용자 속성을 기록한다.
Future<void> recordAnalyticsUserProperties(
  Map<String, String> properties, {
  bool isWeb = kIsWeb,
  bool isReleaseMode = kReleaseMode,
  bool Function()? hasInitializedApp,
  bool Function()? hasInitializedWebAnalytics,
  Future<bool> Function()? isAnalyticsSupported,
  Future<void> Function(String name, String? value)? setUserProperty,
}) async {
  if (properties.isEmpty) return;
  try {
    if (!isTelemetryCollectionEnabled ||
        !isReleaseMode ||
        !(hasInitializedApp ?? () => Firebase.apps.isNotEmpty)()) {
      return;
    }
    if (isWeb) {
      if (!(hasInitializedWebAnalytics ?? () => isWebAnalyticsInitialized)()) {
        return;
      }
      final supported =
          await (isAnalyticsSupported ??
              () => firebaseAnalyticsInstance().isSupported())();
      if (!supported || !isTelemetryCollectionEnabled) return;
    }
    final writer =
        setUserProperty ??
        (String name, String? value) => firebaseAnalyticsInstance()
            .setUserProperty(name: name, value: value);
    for (final entry in properties.entries) {
      if (!isTelemetryCollectionEnabled) return;
      await writer(entry.key, entry.value);
    }
  } catch (error, stack) {
    debugPrint('사용자 속성을 전송하지 못했습니다: $error');
    debugPrintStack(stackTrace: stack);
  }
}
