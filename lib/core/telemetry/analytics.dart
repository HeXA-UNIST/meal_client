import 'dart:async' show unawaited;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'package:meal_client/domain/meal.dart';

import 'telemetry.dart';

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
