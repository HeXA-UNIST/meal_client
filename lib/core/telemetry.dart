import 'dart:async' show unawaited;
import 'dart:ui' show ErrorCallback, PlatformDispatcher;

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:meal_client/core/constants.dart';
import 'package:meal_client/core/telemetry_web_cleanup.dart';
import 'package:meal_client/firebase_options.dart';

typedef TelemetryPreferenceApplier = Future<bool> Function({
  required bool enabled,
  required bool clearData,
});

bool _telemetryCollectionEnabled = true;

/// 현재 앱 세션에서 사용자 설정상 사용 통계·오류 보고 수집이 허용되었는지 여부.
bool get isTelemetryCollectionEnabled => _telemetryCollectionEnabled;

/// 메모리 내 수집 허용 상태를 즉시 갱신한다.
void setTelemetryCollectionPreference(bool enabled) {
  _telemetryCollectionEnabled = enabled;
}

/// 저장된 사용 통계·오류 보고 수집 허용 여부를 읽는다. 기본값은 true(허용).
bool loadTelemetryEnabled(SharedPreferences prefs) =>
    prefs.getBool(StorageKeys.telemetryEnabled) ?? true;

bool _crashlyticsHandlersInstalled = false;
FlutterExceptionHandler? _previousFlutterErrorHandler;
ErrorCallback? _previousPlatformErrorHandler;

/// Crashlytics 전역 오류 처리기를 동적으로 등록한다(중복 등록 방지).
void installCrashlyticsErrorHandlers() {
  if (_crashlyticsHandlersInstalled) return;
  _previousFlutterErrorHandler = FlutterError.onError;
  _previousPlatformErrorHandler = PlatformDispatcher.instance.onError;
  _crashlyticsHandlersInstalled = true;

  // 프레임워크가 포착해 처리한 오류는 non-fatal로 기록한다.
  FlutterError.onError = (errorDetails) {
    unawaited(
      _observeCrashReport(
        FirebaseCrashlytics.instance.recordFlutterError(
          errorDetails,
          fatal: false,
        ),
      ),
    );
  };

  // 처리되지 않은 최상위 비동기 오류는 fatal로 분류한다.
  // 실제 프로세스 종료 여부를 판별하는 것은 아니다.
  PlatformDispatcher.instance.onError = (error, stack) {
    unawaited(
      _observeCrashReport(
        FirebaseCrashlytics.instance.recordError(error, stack, fatal: true),
      ),
    );
    return true;
  };
}

/// Crashlytics 전역 오류 처리기를 해제하고 이전 처리기를 복원한다.
void uninstallCrashlyticsErrorHandlers() {
  if (!_crashlyticsHandlersInstalled) return;
  FlutterError.onError = _previousFlutterErrorHandler;
  PlatformDispatcher.instance.onError = _previousPlatformErrorHandler;
  _previousFlutterErrorHandler = null;
  _previousPlatformErrorHandler = null;
  _crashlyticsHandlersInstalled = false;
}

Future<void> _observeCrashReport(Future<void> report) async {
  try {
    await report;
  } catch (error, stack) {
    // 보고 실패가 전역 오류 처리기로 재진입하여 보고를 반복하지 않도록 한다.
    debugPrint('Crashlytics reporting failed: $error');
    debugPrintStack(stackTrace: stack);
  }
}

/// 현재 실행 플랫폼의 실제 Firebase SDK에 수집 설정·기기 데이터 정리를 적용한다.
Future<bool> applyDefaultTelemetryPreference({
  required bool enabled,
  required bool clearData,
}) => applyTelemetryPreference(
  enabled: enabled,
  clearData: clearData,
  isWeb: kIsWeb,
  isReleaseMode: kReleaseMode,
  hasInitializedApp: () => Firebase.apps.isNotEmpty,
  initializeApp: () =>
      Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform),
  isAnalyticsSupported: () => FirebaseAnalytics.instance.isSupported(),
  setAnalyticsConsent: ({required analyticsStorageGranted}) =>
      FirebaseAnalytics.instance.setConsent(
        analyticsStorageConsentGranted: analyticsStorageGranted,
        adStorageConsentGranted: false,
        adUserDataConsentGranted: false,
        adPersonalizationSignalsConsentGranted: false,
      ),
  setAnalyticsCollectionEnabled: (value) =>
      FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(value),
  resetAnalyticsData: () => FirebaseAnalytics.instance.resetAnalyticsData(),
  setCrashlyticsCollectionEnabled: (value) =>
      FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(value),
  deleteUnsentCrashlyticsReports: () =>
      FirebaseCrashlytics.instance.deleteUnsentReports(),
  installCrashlyticsHandlers: installCrashlyticsErrorHandlers,
  uninstallCrashlyticsHandlers: uninstallCrashlyticsErrorHandlers,
  setWebDisabledFlag: setWebAnalyticsDisabledFlag,
  clearWebData: clearWebAnalyticsData,
  webMeasurementId: DefaultFirebaseOptions.web.measurementId,
);

/// 사용 통계(Analytics)와 오류 보고(Crashlytics) 수집 상태를 일괄 적용한다.
///
/// - 끄기 시 Crashlytics는 반드시 `setCrashlyticsCollectionEnabled(false)` 이후에
///   `deleteUnsentReports()`를 호출한다(수집이 켜져 있으면 no-op).
/// - Debug/Profile(`!isReleaseMode`)에서는 켜더라도 Crashlytics 수집을 절대 활성화하지 않는다.
/// - Web은 `resetAnalyticsData()`가 미지원(`UnimplementedError`)이므로 쿠키·IndexedDB·전역 플래그로 정리한다.
@visibleForTesting
Future<bool> applyTelemetryPreference({
  required bool enabled,
  required bool clearData,
  required bool isWeb,
  required bool isReleaseMode,
  required bool Function() hasInitializedApp,
  required Future<Object?> Function() initializeApp,
  required Future<bool> Function() isAnalyticsSupported,
  required Future<void> Function({required bool analyticsStorageGranted})
  setAnalyticsConsent,
  required Future<void> Function(bool enabled) setAnalyticsCollectionEnabled,
  required Future<void> Function() resetAnalyticsData,
  required Future<void> Function(bool enabled) setCrashlyticsCollectionEnabled,
  required Future<void> Function() deleteUnsentCrashlyticsReports,
  required void Function() installCrashlyticsHandlers,
  required void Function() uninstallCrashlyticsHandlers,
  required void Function(String? measurementId, {required bool disabled})
  setWebDisabledFlag,
  required Future<void> Function() clearWebData,
  required String? webMeasurementId,
}) async {
  setTelemetryCollectionPreference(enabled);
  var ok = true;

  Future<void> runGuarded(String label, Future<void> Function() action) async {
    try {
      await action();
    } catch (error, stack) {
      ok = false;
      debugPrint('Telemetry $label failed: $error');
      debugPrintStack(stackTrace: stack);
    }
  }

  if (!enabled) {
    if (!isWeb) {
      uninstallCrashlyticsHandlers();
      if (hasInitializedApp()) {
        await runGuarded('analytics disable', () async {
          await setAnalyticsConsent(analyticsStorageGranted: false);
          await setAnalyticsCollectionEnabled(false);
          if (clearData) {
            await resetAnalyticsData();
          }
        });
        await runGuarded('crashlytics disable', () async {
          // 수집이 켜져 있으면 deleteUnsentReports()는 무시되므로 반드시 비활성화 후 호출한다.
          await setCrashlyticsCollectionEnabled(false);
          await deleteUnsentCrashlyticsReports();
        });
      }
    } else {
      setWebDisabledFlag(webMeasurementId, disabled: true);
      if (hasInitializedApp()) {
        await runGuarded('web analytics disable', () async {
          if (await isAnalyticsSupported()) {
            await setAnalyticsConsent(analyticsStorageGranted: false);
            await setAnalyticsCollectionEnabled(false);
          }
        });
      }
      if (clearData) {
        await runGuarded('web analytics cleanup', clearWebData);
      }
    }
    return ok;
  }

  if (!isWeb) {
    if (!hasInitializedApp()) {
      await runGuarded('mobile firebase initialize', initializeApp);
    }
    if (hasInitializedApp()) {
      await runGuarded('analytics enable', () async {
        await setAnalyticsConsent(analyticsStorageGranted: true);
        await setAnalyticsCollectionEnabled(true);
      });
      await runGuarded('crashlytics enable', () async {
        if (isReleaseMode) {
          await setCrashlyticsCollectionEnabled(true);
          installCrashlyticsHandlers();
        } else {
          // Debug/Profile Manifest·Info.plist의 비활성화 정책을 덮어쓰지 않는다.
          await setCrashlyticsCollectionEnabled(false);
          uninstallCrashlyticsHandlers();
        }
      });
    }
  } else {
    setWebDisabledFlag(webMeasurementId, disabled: false);
    if (isReleaseMode) {
      if (!hasInitializedApp()) {
        await runGuarded('web firebase initialize', initializeApp);
      }
      if (hasInitializedApp()) {
        await runGuarded('web analytics enable', () async {
          if (await isAnalyticsSupported()) {
            await setAnalyticsConsent(analyticsStorageGranted: true);
            await setAnalyticsCollectionEnabled(true);
          }
        });
      }
    }
  }

  return ok;
}
