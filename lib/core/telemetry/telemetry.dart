import 'dart:async' show unawaited;
import 'dart:ui' show ErrorCallback, PlatformDispatcher;

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:meal_client/core/constants.dart';
import 'package:meal_client/firebase_options.dart';

import 'web_cleanup.dart';

// ---------------------------------------------------------------------------
// 1. 수집 설정 저장소 및 메모리 상태
// ---------------------------------------------------------------------------

/// BapU 웹 Analytics가 .hexa.pro 하위 다른 서비스의 쿠키와 충돌하지 않도록 쓰는 접두사.
const webAnalyticsCookiePrefix = 'bapu';

const _webAnalyticsOptions = <String, dynamic>{
  'config': {
    'cookie_domain': 'none',
    'cookie_prefix': webAnalyticsCookiePrefix,
  },
};

/// Web에서 쿠키 접두사·도메인 옵션(`webOptions`)이 항상 일관되게 적용되도록
/// 단일 `FirebaseAnalytics` 인스턴스 접근자를 제공한다.
FirebaseAnalytics firebaseAnalyticsInstance() => kIsWeb
    ? FirebaseAnalytics.instanceFor(
        app: Firebase.app(),
        webOptions: _webAnalyticsOptions,
      )
    : FirebaseAnalytics.instance;

/// 측정 ID 기준으로 BapU가 만료시켜야 하는 쿠키 이름만 계산한다.
/// - `hostOnlyNames`: 현재 호스트(`cookie_domain: 'none'`)에만 설정되는 신규 쿠키.
/// - `legacyDomainNames`: 전환 이전 상위 도메인에 생성됐을 수 있는 BapU 측정 ID 전용 쿠키.
@visibleForTesting
({Set<String> hostOnlyNames, Set<String> legacyDomainNames})
bapuAnalyticsCookieNames({
  required String? measurementId,
  String cookiePrefix = webAnalyticsCookiePrefix,
}) {
  final raw = measurementId?.trim() ?? '';
  final containerId = raw.startsWith('G-') ? raw.substring(2) : raw;
  final hostOnlyNames = <String>{'${cookiePrefix}_ga', '${cookiePrefix}__ga'};
  final legacyDomainNames = <String>{};
  if (containerId.isNotEmpty) {
    hostOnlyNames.add('${cookiePrefix}_ga_$containerId');
    hostOnlyNames.add('${cookiePrefix}__ga_$containerId');
    legacyDomainNames.add('_ga_$containerId');
  }
  return (hostOnlyNames: hostOnlyNames, legacyDomainNames: legacyDomainNames);
}

bool _telemetryCollectionEnabled = true;
bool _webAnalyticsInitialized = false;

/// 현재 앱 세션에서 사용자 설정상 사용 통계·오류 보고 수집이 허용되었는지 여부.
bool get isTelemetryCollectionEnabled => _telemetryCollectionEnabled;

/// 현재 Web 세션에서 Firebase Analytics 인스턴스가 실제로 초기화되었는지 여부.
bool get isWebAnalyticsInitialized => _webAnalyticsInitialized;

/// 메모리 내 수집 허용 상태를 즉시 갱신한다.
void setTelemetryCollectionPreference(bool enabled) {
  _telemetryCollectionEnabled = enabled;
}

/// 테스트 간 프로세스 전역 텔레메트리 세션 상태를 초기화한다.
@visibleForTesting
void resetTelemetrySessionState() {
  _telemetryCollectionEnabled = true;
  _webAnalyticsInitialized = false;
}

/// 저장된 사용 통계·오류 보고 수집 허용 여부를 읽는다. 기본값은 true(허용).
bool loadTelemetryEnabled(SharedPreferences prefs) =>
    prefs.getBool(StorageKeys.telemetryEnabled) ?? true;

/// 사용 통계·오류 보고 수집 허용 여부를 저장한다.
Future<bool> saveTelemetryEnabled(SharedPreferences prefs, bool enabled) =>
    prefs.setBool(StorageKeys.telemetryEnabled, enabled);

// ---------------------------------------------------------------------------
// 2. Crashlytics 전역·백그라운드 오류 보고
// ---------------------------------------------------------------------------

typedef BackgroundErrorReporter = Future<void> Function(
  String stage,
  Object error,
  StackTrace stackTrace,
);

bool _crashlyticsHandlersInstalled = false;
FlutterExceptionHandler? _previousFlutterErrorHandler;
ErrorCallback? _previousPlatformErrorHandler;
FlutterExceptionHandler? _installedFlutterErrorHandler;
ErrorCallback? _installedPlatformErrorHandler;

/// Crashlytics 전역 오류 처리기를 동적으로 등록한다(중복 등록 방지).
void installCrashlyticsErrorHandlers() {
  if (_crashlyticsHandlersInstalled) return;
  _previousFlutterErrorHandler = FlutterError.onError;
  _previousPlatformErrorHandler = PlatformDispatcher.instance.onError;
  _crashlyticsHandlersInstalled = true;

  // 프레임워크가 포착해 처리한 오류는 non-fatal로 기록한다.
  _installedFlutterErrorHandler = (errorDetails) {
    unawaited(
      _observeCrashReport(
        FirebaseCrashlytics.instance.recordFlutterError(
          errorDetails,
          fatal: false,
        ),
      ),
    );
  };
  FlutterError.onError = _installedFlutterErrorHandler;

  // 처리되지 않은 최상위 비동기 오류는 fatal로 분류한다.
  // 실제 프로세스 종료 여부를 판별하는 것은 아니다.
  _installedPlatformErrorHandler = (error, stack) {
    unawaited(
      _observeCrashReport(
        FirebaseCrashlytics.instance.recordError(error, stack, fatal: true),
      ),
    );
    return true;
  };
  PlatformDispatcher.instance.onError = _installedPlatformErrorHandler;
}

/// Crashlytics 전역 오류 처리기를 해제하고 이전 처리기를 복원한다.
/// 등록 이후 다른 코드가 핸들러를 교체한 경우에는 덮어쓰지 않는다.
void uninstallCrashlyticsErrorHandlers() {
  if (!_crashlyticsHandlersInstalled) return;
  if (identical(FlutterError.onError, _installedFlutterErrorHandler)) {
    FlutterError.onError = _previousFlutterErrorHandler;
  }
  if (identical(
    PlatformDispatcher.instance.onError,
    _installedPlatformErrorHandler,
  )) {
    PlatformDispatcher.instance.onError = _previousPlatformErrorHandler;
  }
  _previousFlutterErrorHandler = null;
  _previousPlatformErrorHandler = null;
  _installedFlutterErrorHandler = null;
  _installedPlatformErrorHandler = null;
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

/// JSON 파싱 예외의 `source`에 응답 원문 조각이 포함될 수 있어
/// `source`/`offset`만 제거하고 실제 파싱·스키마 오류 메시지는 보존한다.
Object sanitizeErrorForCrashReporting(Object error) {
  if (error is FormatException && error.source != null) {
    return FormatException(error.message);
  }
  return error;
}

/// 오류 보고 직전에 사용자 수집 동의를 다시 확인하고 원문이 포함된 예외를 마스킹한다.
@visibleForTesting
BackgroundErrorReporter createConsentCheckedBackgroundErrorReporter({
  required Future<bool> Function() isTelemetryAllowed,
  required BackgroundErrorReporter recordError,
  Object Function(Object error)? sanitizeError,
}) => (stage, error, stack) async {
  if (!await isTelemetryAllowed()) return;
  final sanitized = (sanitizeError ?? sanitizeErrorForCrashReporting)(error);
  await recordError(stage, sanitized, stack);
};

/// 백그라운드 격리체용 Crashlytics 오류 보고기를 생성한다.
/// Release 빌드이고 사용자 동의가 허용된 경우에만 Firebase를 초기화하고 보고기를 반환한다.
Future<BackgroundErrorReporter?> createBackgroundCrashlyticsReporter({
  required bool isSupportedPlatform,
  Object Function(Object error)? sanitizeError,
}) async {
  if (!kReleaseMode || !isSupportedPlatform) {
    return null;
  }
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    // 사용자가 수집을 끈 경우 백그라운드 격리체에서도 초기화·보고하지 않는다.
    if (!loadTelemetryEnabled(prefs)) return null;
    // Workmanager 격리체는 재사용될 수 있으므로 미초기화 상태에서만 초기화한다.
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    return createConsentCheckedBackgroundErrorReporter(
      isTelemetryAllowed: () async {
        await prefs.reload();
        return loadTelemetryEnabled(prefs);
      },
      sanitizeError: sanitizeError,
      recordError: (stage, error, stack) => FirebaseCrashlytics.instance
          .recordError(error, stack, reason: 'background_$stage', fatal: false),
    );
  } catch (error, stack) {
    // 진단 초기화 실패와 무관하게 실제 갱신 작업은 수행한다.
    debugPrint('[BapU] background Firebase initialization failed: $error');
    debugPrintStack(stackTrace: stack);
    return null;
  }
}

// ---------------------------------------------------------------------------
// 3. 플랫폼 어댑터 및 서비스
// ---------------------------------------------------------------------------

typedef TelemetryPreferenceApplier = Future<bool> Function({
  required bool enabled,
  required bool clearData,
});

/// 플랫폼별 Firebase SDK 호출을 감싸 테스트와 실제 구현을 분리한다.
abstract class TelemetryPlatformAdapter {
  const TelemetryPlatformAdapter();

  String? get webMeasurementId;

  bool hasInitializedApp();

  Future<Object?> initializeApp();

  bool hasInitializedWebAnalytics();

  void markWebAnalyticsInitialized();

  Future<bool> isAnalyticsSupported();

  Future<void> setAnalyticsConsent({required bool analyticsStorageGranted});

  Future<void> setAnalyticsCollectionEnabled(bool enabled);

  Future<void> resetAnalyticsData();

  Future<void> setCrashlyticsCollectionEnabled(bool enabled);

  Future<void> deleteUnsentCrashlyticsReports();

  void installCrashlyticsHandlers();

  void uninstallCrashlyticsHandlers();

  void setWebDisabledFlag(String? measurementId, {required bool disabled});

  Future<void> clearWebData();
}

/// 실제 FlutterFire SDK 및 Web 정리 유틸리티를 호출하는 기본 어댑터.
class FirebaseTelemetryPlatformAdapter extends TelemetryPlatformAdapter {
  const FirebaseTelemetryPlatformAdapter();

  FirebaseAnalytics get _analytics => firebaseAnalyticsInstance();

  @override
  String? get webMeasurementId => DefaultFirebaseOptions.web.measurementId;

  @override
  bool hasInitializedApp() => Firebase.apps.isNotEmpty;

  @override
  Future<Object?> initializeApp() =>
      Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  @override
  bool hasInitializedWebAnalytics() => _webAnalyticsInitialized;

  @override
  void markWebAnalyticsInitialized() {
    _webAnalyticsInitialized = true;
  }

  @override
  Future<bool> isAnalyticsSupported() => _analytics.isSupported();

  @override
  Future<void> setAnalyticsConsent({required bool analyticsStorageGranted}) =>
      _analytics.setConsent(
        analyticsStorageConsentGranted: analyticsStorageGranted,
        adStorageConsentGranted: false,
        adUserDataConsentGranted: false,
        adPersonalizationSignalsConsentGranted: false,
      );

  @override
  Future<void> setAnalyticsCollectionEnabled(bool enabled) =>
      _analytics.setAnalyticsCollectionEnabled(enabled);

  @override
  Future<void> resetAnalyticsData() => _analytics.resetAnalyticsData();

  @override
  Future<void> setCrashlyticsCollectionEnabled(bool enabled) =>
      FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(enabled);

  @override
  Future<void> deleteUnsentCrashlyticsReports() =>
      FirebaseCrashlytics.instance.deleteUnsentReports();

  @override
  void installCrashlyticsHandlers() => installCrashlyticsErrorHandlers();

  @override
  void uninstallCrashlyticsHandlers() => uninstallCrashlyticsErrorHandlers();

  @override
  void setWebDisabledFlag(String? measurementId, {required bool disabled}) =>
      setWebAnalyticsDisabledFlag(measurementId, disabled: disabled);

  @override
  Future<void> clearWebData() {
    final cookies = bapuAnalyticsCookieNames(measurementId: webMeasurementId);
    return clearWebAnalyticsData(
      hostOnlyCookieNames: cookies.hostOnlyNames,
      legacyDomainCookieNames: cookies.legacyDomainNames,
    );
  }
}

const TelemetryPlatformAdapter defaultTelemetryPlatformAdapter =
    FirebaseTelemetryPlatformAdapter();

class _TelemetryRunState {
  _TelemetryRunState(this.sdk);

  final TelemetryPlatformAdapter sdk;
  bool ok = true;

  Future<bool> runGuarded(String label, Future<void> Function() action) async {
    try {
      await action();
      return true;
    } catch (error, stack) {
      ok = false;
      debugPrint('Telemetry $label failed: $error');
      debugPrintStack(stackTrace: stack);
      return false;
    }
  }

  Future<bool> ensureInitialized(String label) async {
    if (sdk.hasInitializedApp()) return true;
    await runGuarded(label, sdk.initializeApp);
    if (!sdk.hasInitializedApp()) {
      ok = false;
      return false;
    }
    return true;
  }

  Future<bool> checkWebAnalyticsSupported() async {
    var supported = false;
    final checked = await runGuarded('web analytics support check', () async {
      supported = await sdk.isAnalyticsSupported();
    });
    return checked && supported;
  }
}

/// 사용 통계(Analytics)와 오류 보고(Crashlytics) 수집 상태를 플랫폼 SDK에 일괄 적용한다.
///
/// - 끄기 시 Firebase가 미초기화 상태면 재초기화를 시도하고, 끝내 사용 불가하면
///   성공(`true`)으로 보고하지 않는다.
/// - 끄기 시 Analytics 동의·수집 중단·데이터 삭제는 각각 독립적으로 실행해
///   한 단계의 실패가 나머지 차단·삭제를 막지 않게 한다.
/// - Crashlytics는 반드시 `setCrashlyticsCollectionEnabled(false)`가 성공한 뒤에만
///   `deleteUnsentReports()`를 호출한다. iOS에서 자동 업로드가 켜진 상태로 시작된
///   세션은 다음 앱 실행 시 `!telemetryEnabled` 재조정에서 다시 삭제가 실행된다.
/// - Debug/Profile(`!isReleaseMode`)에서는 켜더라도 Analytics·Crashlytics 수집을
///   활성화하지 않고 명시적으로 비활성화한다.
/// - Web은 Analytics가 아직 초기화되지 않았을 때 opt-out 과정에서 지연 생성하지 않는다.
class TelemetryService {
  const TelemetryService({this._adapter = defaultTelemetryPlatformAdapter});

  final TelemetryPlatformAdapter _adapter;

  Future<bool> applyPreference({
    required bool enabled,
    required bool clearData,
    bool isWeb = kIsWeb,
    bool isReleaseMode = kReleaseMode,
  }) async {
    setTelemetryCollectionPreference(enabled);
    final state = _TelemetryRunState(_adapter);

    if (!enabled) {
      if (isWeb) {
        await _disableWeb(state, clearData: clearData);
      } else {
        await _disableMobile(state, clearData: clearData);
      }
      return state.ok;
    }

    if (isWeb) {
      await _enableWeb(state, isReleaseMode: isReleaseMode);
    } else {
      await _enableMobile(state, isReleaseMode: isReleaseMode);
    }
    return state.ok;
  }

  Future<void> _disableMobile(
    _TelemetryRunState state, {
    required bool clearData,
  }) async {
    final sdk = state.sdk;
    sdk.uninstallCrashlyticsHandlers();
    if (!await state.ensureInitialized('mobile firebase initialize')) {
      return;
    }
    await state.runGuarded(
      'analytics consent disable',
      () => sdk.setAnalyticsConsent(analyticsStorageGranted: false),
    );
    await state.runGuarded(
      'analytics collection disable',
      () => sdk.setAnalyticsCollectionEnabled(false),
    );
    if (clearData) {
      await state.runGuarded('analytics data reset', sdk.resetAnalyticsData);
    }
    // 수집이 켜져 있으면 deleteUnsentReports()는 무시되므로 비활성화 성공 후 호출한다.
    final disabled = await state.runGuarded(
      'crashlytics collection disable',
      () => sdk.setCrashlyticsCollectionEnabled(false),
    );
    if (!disabled) return;
    await state.runGuarded(
      'crashlytics delete unsent reports',
      sdk.deleteUnsentCrashlyticsReports,
    );
  }

  Future<void> _enableMobile(
    _TelemetryRunState state, {
    required bool isReleaseMode,
  }) async {
    final sdk = state.sdk;
    if (!await state.ensureInitialized('mobile firebase initialize')) {
      return;
    }
    if (isReleaseMode) {
      final consentEnabled = await state.runGuarded(
        'analytics consent enable',
        () => sdk.setAnalyticsConsent(analyticsStorageGranted: true),
      );
      if (consentEnabled) {
        await state.runGuarded(
          'analytics collection enable',
          () => sdk.setAnalyticsCollectionEnabled(true),
        );
      }
      final crashlyticsEnabled = await state.runGuarded(
        'crashlytics collection enable',
        () => sdk.setCrashlyticsCollectionEnabled(true),
      );
      if (crashlyticsEnabled) {
        sdk.installCrashlyticsHandlers();
      }
      return;
    }
    // Debug/Profile에서는 이전 Release 설치가 남긴 영속 플래그가 있더라도
    // 수집을 명시적으로 비활성화하고, Release 시작 시 사용자 설정에 맞춰 다시 동기화한다.
    sdk.uninstallCrashlyticsHandlers();
    await state.runGuarded(
      'analytics consent disable',
      () => sdk.setAnalyticsConsent(analyticsStorageGranted: false),
    );
    await state.runGuarded(
      'analytics collection disable',
      () => sdk.setAnalyticsCollectionEnabled(false),
    );
    await state.runGuarded(
      'crashlytics collection disable',
      () => sdk.setCrashlyticsCollectionEnabled(false),
    );
  }

  Future<void> _disableWeb(
    _TelemetryRunState state, {
    required bool clearData,
  }) async {
    final sdk = state.sdk;
    sdk.setWebDisabledFlag(sdk.webMeasurementId, disabled: true);
    // Core만 초기화된 상태에서 setConsent()를 호출하면 Analytics 인스턴스가
    // 지연 생성되어 측정 설정 요청·설치 등록이 발생할 수 있다.
    if (sdk.hasInitializedApp() &&
        sdk.hasInitializedWebAnalytics() &&
        await state.checkWebAnalyticsSupported()) {
      await state.runGuarded(
        'web analytics consent disable',
        () => sdk.setAnalyticsConsent(analyticsStorageGranted: false),
      );
      await state.runGuarded(
        'web analytics collection disable',
        () => sdk.setAnalyticsCollectionEnabled(false),
      );
    }
    if (clearData) {
      await state.runGuarded('web analytics cleanup', sdk.clearWebData);
    }
  }

  Future<void> _enableWeb(
    _TelemetryRunState state, {
    required bool isReleaseMode,
  }) async {
    final sdk = state.sdk;
    sdk.setWebDisabledFlag(sdk.webMeasurementId, disabled: false);
    if (!isReleaseMode) return;
    if (!await state.ensureInitialized('web firebase initialize')) {
      sdk.setWebDisabledFlag(sdk.webMeasurementId, disabled: true);
      return;
    }
    if (await state.checkWebAnalyticsSupported()) {
      if (!isTelemetryCollectionEnabled) return;
      final consentEnabled = await state.runGuarded(
        'web analytics consent enable',
        () => sdk.setAnalyticsConsent(analyticsStorageGranted: true),
      );
      if (!isTelemetryCollectionEnabled) return;
      var collectionEnabled = false;
      if (consentEnabled) {
        collectionEnabled = await state.runGuarded(
          'web analytics collection enable',
          () => sdk.setAnalyticsCollectionEnabled(true),
        );
      }
      if (consentEnabled && collectionEnabled) {
        sdk.markWebAnalyticsInitialized();
      }
    }
    if (!state.ok) {
      sdk.setWebDisabledFlag(sdk.webMeasurementId, disabled: true);
    }
  }
}

/// 현재 실행 플랫폼의 실제 Firebase SDK에 수집 설정·기기 데이터 정리를 적용한다.
Future<bool> applyDefaultTelemetryPreference({
  required bool enabled,
  required bool clearData,
}) => const TelemetryService().applyPreference(
  enabled: enabled,
  clearData: clearData,
);

/// 지정한 플랫폼·빌드 모드·어댑터로 수집 설정을 적용한다.
Future<bool> applyTelemetryPreference({
  required bool enabled,
  required bool clearData,
  bool isWeb = kIsWeb,
  bool isReleaseMode = kReleaseMode,
  TelemetryPlatformAdapter? adapter,
}) => TelemetryService(adapter: adapter ?? defaultTelemetryPlatformAdapter)
    .applyPreference(
      enabled: enabled,
      clearData: clearData,
      isWeb: isWeb,
      isReleaseMode: isReleaseMode,
    );

// ---------------------------------------------------------------------------
// 4. 앱 시작 부트스트랩
// ---------------------------------------------------------------------------

/// 모바일 Firebase 초기화 실패가 앱 시작을 막지 않도록 격리하고,
/// 저장된 사용자 설정과 빌드 모드에 맞춰 네이티브 SDK와 Dart 오류 처리기를 재조정한다.
Future<bool> initializeMobileFirebaseAndCrashlytics({
  bool isWeb = kIsWeb,
  bool isReleaseMode = kReleaseMode,
  bool telemetryEnabled = true,
  required Future<Object?> Function() initializeApp,
  required bool Function() hasInitializedApp,
  TelemetryPreferenceApplier? reconcileTelemetry,
}) async {
  setTelemetryCollectionPreference(telemetryEnabled);
  if (isWeb) return false;
  try {
    await initializeApp();
  } catch (error, stack) {
    // 초기화 실패 시에도 식단 화면 진입을 유지한다.
    debugPrint('Mobile Firebase initialization failed: $error');
    debugPrintStack(stackTrace: stack);
    return false;
  }
  if (!hasInitializedApp()) {
    return false;
  }

  final reconcile =
      reconcileTelemetry ??
      ({required enabled, required clearData}) => applyTelemetryPreference(
        enabled: enabled,
        clearData: clearData,
        isWeb: isWeb,
        isReleaseMode: isReleaseMode,
      );
  await reconcile(enabled: telemetryEnabled, clearData: false);
  return true;
}

/// Web Firebase Analytics를 초기화하고 수집을 활성화한다.
/// 사용자 토글과의 경합을 막기 위해 `BapuSettings`의 텔레메트리 직렬화 큐 안에서 호출한다.
Future<void> initializeWebAnalytics({
  TelemetryPlatformAdapter adapter = defaultTelemetryPlatformAdapter,
}) async {
  try {
    if (!isTelemetryCollectionEnabled) return;
    await adapter.initializeApp();
    if (!isTelemetryCollectionEnabled) return;
    if (await adapter.isAnalyticsSupported()) {
      if (!isTelemetryCollectionEnabled) return;
      // Web은 Core 초기화만으로 측정이 시작되지 않는다.
      // 광고 관련 기본값과 쿠키 접두사는 SDK가 로드되기 전에 index.html에서 설정한다.
      await adapter.setAnalyticsConsent(analyticsStorageGranted: true);
      if (!isTelemetryCollectionEnabled) return;
      await adapter.setAnalyticsCollectionEnabled(true);
      adapter.markWebAnalyticsInitialized();
    }
  } catch (error, stack) {
    // 측정 차단이나 초기화 실패가 식단 조회까지 막지 않도록 한다.
    debugPrint('Web Analytics initialization failed: $error');
    debugPrintStack(stackTrace: stack);
  }
}
